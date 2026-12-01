import Foundation

enum UPnPPlayer {
  struct Service: Codable, Equatable {
    let type: String
    let endpoint: URL
    let actions: [String]
  }
  struct Services: Codable, Equatable {
    var rendering, transport, openVolume, playlist: Service?
  }

  private static let unsupported = RemoteError("The device did not report controllable media-renderer services.")
  private static let badReply = RemoteError("The media renderer did not confirm the request.")

  static func identify(_ url: URL, bytes: Data? = nil) async throws -> ReceiverDevice {
    let data: Data
    if let bytes { data = bytes } else { data = try await LocalHTTP.fetch(URLRequest(url: url)) }
    let root = try AudioXML.parse(data)
    guard let host = url.host, let outer = root["device"] else { throw unsupported }
    let base = root.value("URLBase").flatMap(URL.init(string:)).flatMap { LocalHTTP.allowed($0, host: host) ? $0 : nil } ?? url
    // Sonos and some AV systems embed the renderer under a chassis or zone-player descriptor.
    func renderer(_ device: AudioXML) -> AudioXML? {
      if device["serviceList"]?.children.contains(where: {
        $0.value("serviceType")?.range(of: #"^urn:av-openhome-org:service:(Volume|Playlist):[1-9][0-9]*$"#, options: .regularExpression) != nil
      }) == true { return device }
      if device.value("deviceType")?.range(of: #"^urn:schemas-upnp-org:device:MediaRenderer:[1-9][0-9]*$"#, options: .regularExpression) != nil { return device }
      return device["deviceList"]?.children.lazy.filter { $0.name == "device" }.compactMap(renderer).first
    }
    guard let player = renderer(outer), let id = player.value("UDN"), id.lowercased().hasPrefix("uuid:"),
          id.count > 5, id.count <= 200, let list = player["serviceList"] else { throw unsupported }
    let model = outer.value("modelName") ?? player.value("modelName") ?? "UPnP media renderer"
    let name = outer.value("roomName") ?? player.value("friendlyName") ?? outer.value("friendlyName") ?? model
    var controls = NetworkAudioControls()
    var services = Services()
    for descriptor in list.children where descriptor.name == "service" {
      guard let type = descriptor.value("serviceType"),
            type.range(of: #"^urn:(schemas-upnp-org:service:(RenderingControl|AVTransport)|av-openhome-org:service:(Volume|Playlist)):[1-9][0-9]*$"#, options: .regularExpression) != nil,
            let path = descriptor.value("controlURL"), let endpoint = URL(string: path, relativeTo: base)?.absoluteURL,
            LocalHTTP.allowed(endpoint, host: host),
            let scpd = descriptor.value("SCPDURL"), let definition = URL(string: scpd, relativeTo: base)?.absoluteURL,
            LocalHTTP.allowed(definition, host: host),
            let data = try? await LocalHTTP.fetch(URLRequest(url: definition), limit: 262144),
            let spec = try? AudioXML.parse(data), spec.name == "scpd",
            let actionList = spec["actionList"] else { continue }
      let actions = actionList.children.filter { $0.name == "action" }.compactMap { $0.value("name") }
      let service = Service(type: type, endpoint: endpoint, actions: actions)
      if type.contains(":Volume:"), services.openVolume == nil {
        var keys: [String] = []
        if actions.contains("VolumeInc"), actions.contains("VolumeDec"),
           let reply = try? await call("Volume", service), let level = reply.value("Value").flatMap(UInt32.init) {
          if !actions.contains("VolumeLimit") { keys += ["louder", "quieter"] }
          else if let limit = try? await call("VolumeLimit", service), let max = limit.value("Value").flatMap(UInt32.init), max > 0, level <= max { keys += ["louder", "quieter"] }
        }
        if actions.contains("SetMute"), let reply = try? await call("Mute", service), muteValue(reply, key: "Value") != nil {
          keys.append("mute")
        }
        if !keys.isEmpty {
          let enabled = actions.filter {
            switch $0 {
            case "VolumeInc", "VolumeDec", "Volume": keys.contains("louder")
            case "Mute", "SetMute": keys.contains("mute")
            default: false
            }
          }
          services.openVolume = Service(type: type, endpoint: endpoint, actions: enabled)
          controls.actions += keys
        }
      } else if type.contains(":Playlist:"), services.playlist == nil,
                let reply = try? await call("TransportState", service), reply.value("Value") != nil {
        let keys = playback.filter { actions.contains($0.value) }.map(\.key).sorted()
        if !keys.isEmpty { services.playlist = service; controls.actions += keys }
      } else if type.contains(":RenderingControl:"), services.rendering == nil {
        var keys: [String] = []
        let variable = spec["serviceStateTable"]?.children.first { $0.value("name") == "Volume" }
        if actions.contains("GetVolume"), actions.contains("SetVolume"), let r = variable?["allowedValueRange"],
           let min = r.value("minimum").flatMap(Int.init), let max = r.value("maximum").flatMap(Int.init),
           let step = Int(r.value("step") ?? "1"), min >= 0, max <= 65535, max > min, (1...(max - min)).contains(step),
           let reply = try? await call("GetVolume", service, master),
           let volume = reply.value("CurrentVolume").flatMap(Int.init), (min...max).contains(volume) {
          controls.volumeRange = .init(min: min, max: max, step: step)
          keys += ["louder", "quieter"]
        }
        if actions.contains("GetMute"), actions.contains("SetMute"),
           let reply = try? await call("GetMute", service, master), muteValue(reply) != nil { keys.append("mute") }
        if !keys.isEmpty { services.rendering = service; controls.actions += keys }
      } else if type.contains(":AVTransport:"), services.transport == nil, actions.contains("GetTransportInfo"),
                let reply = try? await call("GetTransportInfo", service), reply.value("CurrentTransportState") != nil {
        let keys = playback.filter { actions.contains($0.value) }.map(\.key).sorted()
        if !keys.isEmpty { services.transport = service; controls.actions += keys }
      }
    }
    controls.actions = Set(controls.actions).sorted()
    guard !controls.actions.isEmpty else { throw unsupported }
    return ReceiverDevice(id: "upnp." + id, host: host, model: String(model.prefix(96)), name: String(name.prefix(96)),
                          profile: "upnp", descriptionURL: url, networkControls: controls, upnpServices: services,
                          artworkManufacturer: (outer.value("manufacturer") ?? player.value("manufacturer")).map { String($0.prefix(96)) },
                          artworkModelNumber: (outer.value("modelNumber") ?? player.value("modelNumber")).map { String($0.prefix(96)) })
  }

  private static let playback = ["play": "Play", "pause": "Pause", "next": "Next", "previous": "Previous"]
  private static let master = "<Channel>Master</Channel>"

  private static func call(_ name: String, _ service: Service, _ fields: String = "") async throws -> AudioXML {
    guard service.actions.contains(name) else { throw unsupported }
    var request = URLRequest(url: service.endpoint)
    request.httpMethod = "POST"
    request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
    request.setValue("\"\(service.type)#\(name)\"", forHTTPHeaderField: "SOAPAction")
    let instance = service.type.hasPrefix("urn:av-openhome-org:") ? "" : "<InstanceID>0</InstanceID>"
    request.httpBody = Data("""
    <?xml version="1.0"?>
    <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:\(name) xmlns:u="\(service.type)">\(instance)\(fields)</u:\(name)></s:Body></s:Envelope>
    """.utf8)
    try Task.checkCancellation()
    let root = try AudioXML.parse(await LocalHTTP.fetch(request))
    guard root.name == "Envelope", let result = root["Body"]?[name + "Response"] else { throw badReply }
    return result
  }

  private static func muteValue(_ reply: AudioXML, key: String = "CurrentMute") -> Bool? {
    switch reply.value(key)?.lowercased() {
    case "true", "1", "yes": true
    case "false", "0", "no": false
    default: nil
    }
  }

  static func online(_ device: ReceiverDevice) async -> Bool {
    if let service = device.upnpServices?.playlist,
       let state = try? await call("TransportState", service), state.value("Value") != nil { return true }
    if let service = device.upnpServices?.openVolume {
      if let reply = try? await call("Volume", service), reply.value("Value").flatMap(UInt32.init) != nil { return true }
      if let reply = try? await call("Mute", service), muteValue(reply, key: "Value") != nil { return true }
    }
    if let service = device.upnpServices?.transport,
       let reply = try? await call("GetTransportInfo", service), reply.value("CurrentTransportState") != nil { return true }
    guard let service = device.upnpServices?.rendering else { return false }
    if let range = device.networkControls?.volumeRange, let reply = try? await call("GetVolume", service, master),
       let level = reply.value("CurrentVolume").flatMap(Int.init), (range.min...range.max).contains(level) { return true }
    if let reply = try? await call("GetMute", service, master) { return muteValue(reply) != nil }
    return false
  }

  static func send(_ action: String, to device: ReceiverDevice) async throws {
    if let command = playback[action], let playlist = device.upnpServices?.playlist, playlist.actions.contains(command) {
      _ = try await call(command, playlist)
      return
    }
    if let service = device.upnpServices?.openVolume {
      if ["louder", "quieter"].contains(action), service.actions.contains("VolumeInc") {
        _ = try await call(action == "louder" ? "VolumeInc" : "VolumeDec", service)
        return
      }
      if action == "mute", service.actions.contains("SetMute") {
        guard let muted = muteValue(try await call("Mute", service), key: "Value") else { throw badReply }
        _ = try await call("SetMute", service, "<Value>\(muted ? 0 : 1)</Value>")
        return
      }
    }
    if let command = playback[action], let service = device.upnpServices?.transport {
      _ = try await call(command, service, action == "play" ? "<Speed>1</Speed>" : "")
      return
    }
    guard let service = device.upnpServices?.rendering else { throw unsupported }
    switch action {
    case "louder", "quieter":
      let reply = try await call("GetVolume", service, master)
      guard let range = device.networkControls?.volumeRange, let current = reply.value("CurrentVolume").flatMap(Int.init),
            (range.min...range.max).contains(current) else { throw badReply }
      let level = min(range.max, max(range.min, current + (action == "louder" ? range.step : -range.step)))
      if level != current { _ = try await call("SetVolume", service, master + "<DesiredVolume>\(level)</DesiredVolume>") }
    case "mute":
      guard let mute = muteValue(try await call("GetMute", service, master)) else { throw badReply }
      _ = try await call("SetMute", service, master + "<DesiredMute>\(mute ? 0 : 1)</DesiredMute>")
    default: throw unsupported
    }
  }
}
