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

  private static let unsupported = RemoteError("Otoha couldn’t find any music controls on this player.")
  private static let badReply = RemoteError("The player didn’t respond. Check that it’s on and try again.")
  private static let unconfirmedVolume = RemoteError("The player didn’t confirm the requested volume. Check the active input, fixed output or volume limit.")

  // Sonos and some AV systems embed the renderer under a chassis or zone-player descriptor.
  static func renderer(in device: AudioXML) -> AudioXML? {
    if device["serviceList"]?.children.contains(where: {
      $0.value("serviceType")?.range(of: #"^urn:av-openhome-org:service:(Volume|Playlist):[1-9][0-9]*$"#, options: .regularExpression) != nil
    }) == true { return device }
    if device.value("deviceType")?.range(of: #"^urn:schemas-upnp-org:device:MediaRenderer:[1-9][0-9]*$"#, options: .regularExpression) != nil { return device }
    return device["deviceList"]?.children.lazy.filter { $0.name == "device" }.compactMap { renderer(in: $0) }.first
  }

  static func identify(_ url: URL, bytes: Data? = nil) async throws -> ReceiverDevice {
    let data: Data
    if let bytes { data = bytes } else { data = try await LocalHTTP.fetch(URLRequest(url: url)) }
    let root = try AudioXML.parse(data)
    guard let host = url.host, let outer = root["device"] else { throw unsupported }
    let base = root.value("URLBase").flatMap(URL.init(string:)).flatMap { LocalHTTP.allowed($0, host: host) ? $0 : nil } ?? url
    guard let player = renderer(in: outer), let id = player.value("UDN"), id.lowercased().hasPrefix("uuid:"),
          id.count > 5, id.count <= 200, let list = player["serviceList"] else { throw unsupported }
    let model = outer.value("modelName") ?? player.value("modelName") ?? "Music player"
    let name = outer.value("roomName") ?? player.value("friendlyName") ?? outer.value("friendlyName") ?? model
    let manufacturer = outer.value("manufacturer") ?? player.value("manufacturer")
    var controls = NetworkAudioControls()
    var services = Services()
    var sourceBlocksVolume = false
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
        let ceiling = try? await volumeCeiling(service)
        sourceBlocksVolume = ceiling == nil
        if let ceiling, actions.contains("VolumeInc"), actions.contains("VolumeDec"),
           let reply = try? await call("Volume", service),
           let level = reply.value("Value").flatMap(UInt32.init), level <= ceiling {
          keys += ["louder", "quieter"]
        }
        if actions.contains("SetMute"), let reply = try? await call("Mute", service), muteValue(reply, key: "Value") != nil {
          keys.append("mute")
        }
        if !keys.isEmpty || actions.contains("UnityGain") || actions.contains("VolumeLimit") {
          let enabled = actions.filter {
            switch $0 {
            case "VolumeInc", "VolumeDec", "Volume": keys.contains("louder")
            case "Mute", "SetMute": keys.contains("mute")
            case "UnityGain", "VolumeLimit": true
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
        let sonos = isSonos(manufacturer)
        if let range = volumeRange(service, spec: spec, sonos: sonos),
           let level = try? await volume(service), (range.min...range.max).contains(level) {
          if (try? await volumeCeiling(service, sonos: sonos)) != nil {
            controls.volumeRange = range
            keys += ["louder", "quieter"]
          } else { controls.temporarilyRestricted = true }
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
    // Source unity gain fixes the product output even when another renderer service has a volume scale.
    if sourceBlocksVolume {
      controls.temporarilyRestricted = true
      controls.actions.removeAll { $0 == "louder" || $0 == "quieter" }
      controls.volumeRange = nil
    }
    controls.actions = Set(controls.actions).sorted()
    guard !controls.actions.isEmpty else { throw unsupported }
    return ReceiverDevice(id: "upnp." + id, host: host, model: String(model.prefix(96)), name: String(name.prefix(96)),
                          profile: "upnp", descriptionURL: url, networkControls: controls, upnpServices: services,
                          artworkManufacturer: manufacturer.map { String($0.prefix(96)) },
                          artworkModelNumber: (outer.value("modelNumber") ?? player.value("modelNumber")).map { String($0.prefix(96)) })
  }

  private static let playback = ["play": "Play", "pause": "Pause", "next": "Next", "previous": "Previous"]
  private static let master = "<Channel>Master</Channel>"

  private static func isSonos(_ manufacturer: String?) -> Bool {
    ["sonos", "sonos, inc.", "sonos, inc"].contains(manufacturer?.lowercased())
  }

  private static func volumeRange(_ service: Service, spec: AudioXML, sonos: Bool) -> NetworkAudioControls.VolumeRange? {
    if sonos, service.actions.contains("SetRelativeVolume") { return .init(min: 0, max: 100, step: 1) }
    let variable = spec["serviceStateTable"]?.children.first { $0.value("name") == "Volume" }
    guard service.actions.contains("SetVolume"), let range = variable?["allowedValueRange"],
          let min = range.value("minimum").flatMap(Int.init), let max = range.value("maximum").flatMap(Int.init),
          let step = Int(range.value("step") ?? "1"), min >= 0, max <= 65535, max > min, (1...(max - min)).contains(step)
    else { return nil }
    return .init(min: min, max: max, step: step)
  }

  @discardableResult private static func volumeCeiling(_ service: Service, sonos: Bool = false) async throws -> UInt32 {
    let fixed: (action: String, field: String)?
    if service.type.contains(":Volume:"), service.actions.contains("UnityGain") { fixed = ("UnityGain", "Value") }
    else if sonos, service.actions.contains("GetOutputFixed") { fixed = ("GetOutputFixed", "CurrentFixed") }
    else { fixed = nil }
    if let fixed {
      let reply = try await call(fixed.action, service)
      guard let enabled = muteValue(reply, key: fixed.field) else { throw badReply }
      if enabled { throw RemoteError("This player has fixed volume. Adjust the connected amplifier.") }
    }
    guard service.actions.contains("VolumeLimit") else { return .max }
    let reply = try await call("VolumeLimit", service)
    guard let maximum = reply.value("Value").flatMap(UInt32.init) else { throw badReply }
    guard maximum > 0 else { throw RemoteError("This player’s volume limit is set to zero.") }
    return maximum
  }

  private static func volume(_ service: Service) async throws -> Int {
    let reply = try await call("GetVolume", service, master)
    guard let level = reply.value("CurrentVolume").flatMap(UInt16.init) else { throw badReply }
    return Int(level)
  }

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
    // A renderer's control URL can still answer after DHCP assigns the address to another unit.
    guard let url = device.descriptionURL else { throw unsupported }
    let root = try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: url)))
    guard let outer = root["device"], let player = renderer(in: outer), let udn = player.value("UDN"),
          device.id == "upnp." + udn,
          device.model == String((outer.value("modelName") ?? player.value("modelName") ?? "Music player").prefix(96)) else {
      throw RemoteError("The music player at this address changed. Find your player again.")
    }
    if let command = playback[action], let playlist = device.upnpServices?.playlist, playlist.actions.contains(command) {
      _ = try await call(command, playlist)
      return
    }
    if let service = device.upnpServices?.openVolume {
      if ["louder", "quieter"].contains(action) {
        try await volumeCeiling(service)
        if service.actions.contains("VolumeInc") {
          _ = try await call(action == "louder" ? "VolumeInc" : "VolumeDec", service)
          return
        }
      }
      if action == "mute", service.actions.contains("SetMute") {
        guard let muted = muteValue(try await call("Mute", service), key: "Value") else { throw badReply }
        _ = try await call("SetMute", service, "<Value>\(muted ? 0 : 1)</Value>")
        return
      }
    }
    if let command = playback[action], let service = device.upnpServices?.transport {
      if service.actions.contains("GetCurrentTransportActions") {
        let reply = try await call("GetCurrentTransportActions", service)
        guard let actions = reply["Actions"] else { throw badReply }
        let available = actions.text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard available.contains(command) else {
          throw RemoteError("The player can’t use this playback control with the current source or track.")
        }
      }
      _ = try await call(command, service, action == "play" ? "<Speed>1</Speed>" : "")
      return
    }
    guard let service = device.upnpServices?.rendering else { throw unsupported }
    switch action {
    case "louder", "quieter":
      let sonos = isSonos(outer.value("manufacturer") ?? player.value("manufacturer") ?? device.artworkManufacturer)
      try await volumeCeiling(service, sonos: sonos)
      let current = try await volume(service)
      guard let range = device.networkControls?.volumeRange,
            (range.min...range.max).contains(current) else { throw badReply }
      let adjustment = action == "louder" ? range.step : -range.step
      let target = min(range.max, max(range.min, current + adjustment))
      if target == current { return }
      let expected: Int
      if sonos, service.actions.contains("SetRelativeVolume") {
        let reply = try await call("SetRelativeVolume", service, master + "<Adjustment>\(adjustment)</Adjustment>")
        // The physical remote can adjust the room between our read and relative write.
        guard let reported = reply.value("NewVolume").flatMap(Int.init), (range.min...range.max).contains(reported),
              adjustment > 0 ? reported > current : reported < current else { throw unconfirmedVolume }
        expected = reported
      } else {
        _ = try await call("SetVolume", service, master + "<DesiredVolume>\(target)</DesiredVolume>")
        expected = target
      }
      if try await volume(service) != expected {
        // Some renderers acknowledge before their level changes. Re-read without repeating the write.
        try await Task.sleep(for: .milliseconds(200))
        if try await volume(service) != expected { throw unconfirmedVolume }
      }
    case "mute":
      guard let mute = muteValue(try await call("GetMute", service, master)) else { throw badReply }
      _ = try await call("SetMute", service, master + "<DesiredMute>\(mute ? 0 : 1)</DesiredMute>")
    default: throw unsupported
    }
  }
}
