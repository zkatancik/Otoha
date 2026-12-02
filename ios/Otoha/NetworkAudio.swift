import Foundation

struct NetworkAudioControls: Codable, Equatable {
  struct VolumeRange: Codable, Equatable {
    let min, max, step: Int
  }

  var actions: [String] = []
  var sources: [ReceiverInput] = []
  // MusicCast before API 1.17 requires an absolute value for a volume step.
  var volumeRange: VolumeRange?
}

enum NetworkAudioAPI: String, CaseIterable {
  case musicCast, denon, bluos, eiscp, upnp, soundTouch, heos

  private static let unsupported = RemoteError("This device didn’t report compatible stereo controls.")
  private static let invalidResponse = RemoteError("The stereo returned an unexpected response.", diagnosticCode: "audio.invalidResponse")

  var defaultPorts: [Int] {
    switch self {
    case .musicCast: [80]
    case .denon: [8080, 80]
    case .bluos: [11000]
    case .soundTouch: [8090]
    case .heos: [1255]
    case .eiscp: [60128]
    case .upnp: []
    }
  }

  var identityPath: String {
    switch self {
    case .bluos: "/SyncStatus"
    case .soundTouch: "/info"
    case .eiscp, .heos, .upnp: ""
    case .musicCast: "/YamahaExtendedControl/v1/system/getDeviceInfo"
    case .denon: "/goform/Deviceinfo.xml"
    }
  }

  func identify(at url: URL, name: String = "") async throws -> ReceiverDevice {
    guard let host = url.host else { throw Self.unsupported }
    switch self {
    case .upnp: return try await UPnPPlayer.identify(url)
    case .heos:
      guard url.scheme == "heos", let port = UInt16(exactly: url.port ?? 1255) else { throw Self.unsupported }
      return try await HEOSPlayer.identify(host: host, port: port, id: url.lastPathComponent)
    case .eiscp:
      guard url.scheme == "eiscp", let port = UInt16(exactly: url.port ?? 60128) else { throw Self.unsupported }
      return try await ISCPReceiver.identify(host: host, port: port)
    default: break
    }
    guard url.path == identityPath else { throw Self.unsupported }
    let model: String, identifier: String, controls: NetworkAudioControls
    switch self {
    case .upnp, .eiscp, .heos: throw Self.unsupported
    case .soundTouch: return try await SoundTouchPlayer.identify(url)
    case .bluos: return try await BluOSPlayer.identify(url)
    case .musicCast:
      let info: YamahaIdentity = try await yamaha(url, path: "system/getDeviceInfo")
      guard !info.device_id.isEmpty else { throw Self.unsupported }
      let features: YamahaFeatures = try await yamaha(url, path: "system/getFeatures")
      guard let main = features.zone.first(where: { $0.id == "main" }) else { throw Self.unsupported }
      model = info.model_name
      identifier = info.device_id
      controls = main.controls(relativeVolume: info.api_version >= 1.17)
    case .denon:
      let info = try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: url), limit: 524288))
      guard info.name == "Device_Info", let code = info.value("BrandCode"), ["0", "1"].contains(code),
            let mac = info.value("MacAddress")?.filter({ $0 != ":" && $0 != "-" }),
            mac != "000000000000", mac.range(of: #"^[a-fA-F0-9]{12}$"#, options: .regularExpression) != nil,
            let label = info.value("ModelName"),
            let zone = info.children.first(where: { $0.name == "DeviceZoneCapabilities" && $0["Zone"]?.value("No") == "0" })
      else { throw Self.unsupported }
      model = label.trimmingCharacters(in: CharacterSet(charactersIn: "* "))
      identifier = mac.uppercased()
      controls = Self.denonControls(zone, model: model)
    }
    guard !model.isEmpty, model.count <= 96, identifier.count <= 128,
          !controls.actions.isEmpty || !controls.sources.isEmpty else { throw Self.unsupported }
    return ReceiverDevice(id: rawValue + "." + identifier, host: host, model: model,
                          name: name.isEmpty ? model : String(name.prefix(96)), profile: rawValue,
                          descriptionURL: url, networkControls: controls)
  }

  func online(_ device: ReceiverDevice) async -> Bool {
    guard let url = device.descriptionURL else { return false }
    do {
      switch self {
      case .upnp: return await UPnPPlayer.online(device)
      case .heos: return await HEOSPlayer.online(device)
      case .soundTouch: return await SoundTouchPlayer.online(device)
      case .eiscp, .denon:
        _ = try await powerIsOn(device)
        return true
      case .bluos: return try await BluOSPlayer.status(url).name == "status"
      case .musicCast:
        let status: YamahaStatus = try await yamaha(url, path: "main/getStatus")
        return ["on", "standby"].contains(status.power ?? "") || status.volume != nil || status.input != nil
      }
    } catch { return false }
  }

  func powerIsOn(_ device: ReceiverDevice) async throws -> Bool {
    guard let url = device.descriptionURL else { throw Self.unsupported }
    switch self {
    case .soundTouch: return try await SoundTouchPlayer.playingSource(url, id: device.id) != "STANDBY"
    case .eiscp: return try await ISCPReceiver.powerIsOn(device)
    case .musicCast:
      let status: YamahaStatus = try await yamaha(url, path: "main/getStatus")
      switch status.power {
      case "on": return true
      case "standby": return false
      default: throw Self.invalidResponse
      }
    case .denon:
      switch try await denonState(url, mute: false) {
      case "ON": return true
      case "OFF", "STANDBY": return false
      default: throw Self.invalidResponse
      }
    default: throw Self.unsupported
    }
  }

  func send(_ action: String, value: String?, to device: ReceiverDevice) async throws {
    guard let url = device.descriptionURL, let controls = device.networkControls else { throw Self.unsupported }
    let input = controls.sources.first { $0.id == value }
    guard action == "source" ? input != nil : controls.actions.contains(action) else { throw Self.unsupported }
    switch self {
    case .upnp: try await UPnPPlayer.send(action, to: device)
    case .heos: try await HEOSPlayer.send(action, value: value, to: device)
    case .soundTouch: try await SoundTouchPlayer.send(action, value: value, to: device)
    case .eiscp: try await ISCPReceiver.send(action, value: value, to: device)
    case .bluos: try await BluOSPlayer.send(action, to: device)
    case .musicCast:
      let command: String
      let parameter: URLQueryItem
      switch action {
      case "wake", "standby":
        command = "setPower"
        parameter = URLQueryItem(name: "power", value: action == "wake" ? "on" : "standby")
      case "louder", "quieter":
        command = "setVolume"
        var volume = action == "louder" ? "up" : "down"
        if let range = controls.volumeRange {
          let status: YamahaStatus = try await yamaha(url, path: "main/getStatus")
          let ceiling = min(status.max_volume ?? range.max, range.max)
          guard let current = status.volume, current >= range.min, current <= ceiling else { throw Self.invalidResponse }
          let delta = action == "louder" ? range.step : -range.step
          volume = String(min(ceiling, max(range.min, current + delta)))
        }
        parameter = URLQueryItem(name: "volume", value: volume)
      case "mute":
        let status: YamahaStatus = try await yamaha(url, path: "main/getStatus")
        guard let muted = status.mute else { throw Self.invalidResponse }
        command = "setMute"
        parameter = URLQueryItem(name: "enable", value: muted ? "false" : "true")
      case "source":
        command = "setInput"
        parameter = URLQueryItem(name: "input", value: input?.id)
      default: throw Self.unsupported
      }
      let _: YamahaReply = try await yamaha(url, path: "main/" + command, query: [parameter])
    case .denon:
      let command: String
      switch action {
      case "wake": command = "ZMON"
      case "standby": command = "ZMOFF"
      case "louder": command = "MVUP"
      case "quieter": command = "MVDOWN"
      case "mute":
        let muted = try await denonState(url, mute: true)
        guard ["ON", "OFF"].contains(muted) else { throw Self.invalidResponse }
        command = muted == "ON" ? "MUOFF" : "MUON"
      case "source":
        guard let wire = input?.wire, Self.denonInputMap(for: device.model).values.contains(wire) else { throw Self.unsupported }
        command = "SI" + wire
      default: throw Self.unsupported
      }
      let endpoint = url.deletingLastPathComponent().appendingPathComponent("formiPhoneAppDirect.xml")
        .appending(queryItems: [URLQueryItem(name: command, value: nil)])
      try Task.checkCancellation()
      let reply = try await LocalHTTP.fetch(URLRequest(url: endpoint))
      // Some generations return an empty body, others return an XML acknowledgement.
      let body = String(decoding: reply, as: UTF8.self).lowercased()
      guard !body.contains("<html"), !body.contains("<!doctype html"), !body.contains("<error") else { throw Self.invalidResponse }
    }
  }

  private func denonState(_ url: URL, mute: Bool) async throws -> String {
    let base = url.deletingLastPathComponent()
    var request = URLRequest(url: base.appendingPathComponent("AppCommand.xml"))
    request.httpMethod = "POST"
    request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
    let command = mute ? "GetAllZoneMuteStatus" : "GetAllZonePowerStatus"
    request.httpBody = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?><tx><cmd id=\"1\">\(command)</cmd></tx>".utf8)
    if let root = try? AudioXML.parse(await LocalHTTP.fetch(request)), root.name == "rx",
       let state = root["cmd"]?.value("zone1") { return state.uppercased() }
    try Task.checkCancellation()
    let legacy = base.appendingPathComponent("formMainZone_MainZoneXmlStatus.xml")
    let root = try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: legacy)))
    guard root.name == "item", let state = root[mute ? "Mute" : "Power"]?.value("value") else { throw Self.invalidResponse }
    return state.uppercased()
  }

  private static let denonInputs = [
    "CD": "CD", "PHONO": "PHONO", "DVD": "DVD", "BLU-RAY": "BD", "BD": "BD", "GAME": "GAME",
    "TV AUDIO": "TV", "TV": "TV", "CBL/SAT": "SAT/CBL", "SAT/CBL": "SAT/CBL", "MEDIA PLAYER": "MPLAY",
    "TUNER": "TUNER", "FM": "TUNER", "NETWORK": "NET", "BLUETOOTH": "BT", "IPOD/USB": "USB/IPOD",
    "AUX": "AUX1", "AUX1": "AUX1", "AUX2": "AUX2", "AUX3": "AUX3", "AUX4": "AUX4",
    "AUX5": "AUX5", "AUX6": "AUX6", "AUX7": "AUX7"
  ]

  private static func denonInputMap(for model: String) -> [String: String] {
    switch model.uppercased() {
    case "DRA-N4":
      return ["BLUETOOTH": "BLUETOOTH", "USB": "USB", "ANALOGIN": "ANALOGIN",
              "DIGITALIN1": "DIGITALIN1", "INTERNET RADIO": "IRADIO", "MUSIC SERVER": "SERVER",
              "SPOTIFYCONNECT": "SPOTIFY"]
    case "AVC-A10H":
      return denonInputs.merging(["GAME1": "GAME1", "GAME2": "GAME2"]) { _, new in new }
    case "AVR-X1100W", "AVR-X2000", "AVR-X2100W", "AVR-X4000", "AVR-X4100W":
      return denonInputs.merging(["FAVORITES": "FAVORITES", "INTERNET RADIO": "IRADIO",
                                  "MEDIA SERVER": "SERVER"]) { _, new in new }
    default:
      return denonInputs
    }
  }

  private static func denonControls(_ zone: AudioXML, model: String) -> NetworkAudioControls {
    var result = NetworkAudioControls()
    if zone["Power"]?.value("Control") == "1" { result.actions += ["wake", "standby"] }
    if zone["Volume"]?.value("Control") == "1" { result.actions += ["louder", "quieter"] }
    if zone["Mute"]?.value("Control") == "1" { result.actions.append("mute") }
    if let inputs = zone["InputSource"], inputs.value("Control") == "1" {
      let mapping = denonInputMap(for: model)
      var seen = Set<String>()
      for source in inputs["List"]?.children ?? [] where source.name == "Source" {
        guard let name = source.value("FuncName"), let wire = mapping[name.uppercased()],
              seen.insert(wire).inserted else { continue }
        // Preserve existing DRA-N4 Bluetooth favorites when correcting its wire command.
        let id = model.uppercased() == "DRA-N4" && wire == "BLUETOOTH" ? "bt" : wire.lowercased()
        result.sources.append(ReceiverInput(id: id, name: source.value("DefaultName") ?? name,
                                            detail: "Main room", wire: wire))
      }
    }
    return result
  }

  private struct YamahaIdentity: Decodable {
    let device_id, model_name: String
    let api_version: Double
  }
  private struct YamahaStatus: Decodable {
    let power, input: String?
    let volume, max_volume: Int?
    let mute: Bool?
  }
  private struct YamahaReply: Decodable { let response_code: Int }
  private struct YamahaFeatures: Decodable {
    let zone: [Zone]
    struct Zone: Decodable {
      let id: String
      let func_list: [String]
      let input_list: [String]?
      let range_step: [RangeStep]?
      struct RangeStep: Decodable {
        let id: String
        let min, max, step: Double
      }
      func controls(relativeVolume: Bool) -> NetworkAudioControls {
        var result = NetworkAudioControls()
        if func_list.contains("power") { result.actions += ["wake", "standby"] }
        if func_list.contains("mute") { result.actions.append("mute") }
        if func_list.contains("volume") {
          if let range = range_step?.first(where: { $0.id == "volume" }),
             let min = Int(exactly: range.min), let max = Int(exactly: range.max), let step = Int(exactly: range.step),
             min >= 0, max <= 65535, max > min, (1...(max - min)).contains(step), !relativeVolume {
            result.volumeRange = .init(min: min, max: max, step: step)
          }
          if relativeVolume || result.volumeRange != nil { result.actions += ["louder", "quieter"] }
        }
        var seen = Set<String>()
        for input in input_list ?? [] where seen.insert(input).inserted {
          guard input.range(of: #"^[a-z0-9_]{1,48}$"#, options: .regularExpression) != nil else { continue }
          let name = input.replacingOccurrences(of: "_", with: " ").capitalized
            .replacingOccurrences(of: "Hdmi", with: "HDMI ").replacingOccurrences(of: "Usb", with: "USB")
          result.sources.append(ReceiverInput(id: input, name: name, detail: "Main room"))
        }
        return result
      }
    }
  }

  private func yamaha<T: Decodable>(_ url: URL, path: String, query: [URLQueryItem] = []) async throws -> T {
    let base = url.deletingLastPathComponent().deletingLastPathComponent()
    var endpoint = base.appendingPathComponent(path)
    if !query.isEmpty { endpoint = endpoint.appending(queryItems: query) }
    try Task.checkCancellation()
    let bytes = try await LocalHTTP.fetch(URLRequest(url: endpoint))
    let decoder = JSONDecoder()
    guard (try? decoder.decode(YamahaReply.self, from: bytes).response_code) == 0,
          let result = try? decoder.decode(T.self, from: bytes) else { throw Self.invalidResponse }
    return result
  }
}

// Keep nesting when reading Denon's capabilities. Several zones use identical element names.
final class AudioXML {
  let name: String
  var text = ""
  var children: [AudioXML] = []
  let attributes: [String: String]
  init(_ name: String, attributes: [String: String]) { self.name = name; self.attributes = attributes }
  subscript(_ name: String) -> AudioXML? { children.first { $0.name == name } }
  func value(_ name: String) -> String? {
    guard let value = self[name]?.text.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    return value
  }

  static func parse(_ bytes: Data) throws -> AudioXML {
    let parser = XMLParser(data: bytes)
    let reader = Reader()
    parser.shouldProcessNamespaces = true
    parser.delegate = reader
    parser.shouldResolveExternalEntities = false
    guard parser.parse(), let root = reader.root else { throw RemoteError("Otoha couldn’t read the stereo’s settings. Try connecting again.") }
    return root
  }

  private final class Reader: NSObject, XMLParserDelegate {
    var root: AudioXML?
    var stack: [AudioXML] = []
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
      guard stack.count < 40 else { parser.abortParsing(); return }
      let child = AudioXML(name, attributes: attributes)
      if let parent = stack.last { parent.children.append(child) } else { root = child }
      stack.append(child)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { _ = stack.popLast() }
  }
}
