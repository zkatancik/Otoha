import Foundation

struct RemoteError: LocalizedError {
  let message: String
  let diagnosticCode: StaticString?
  init(_ message: String, diagnosticCode: StaticString? = nil) {
    self.message = message
    self.diagnosticCode = diagnosticCode
  }
  var errorDescription: String? { message }

  static func forListener(_ error: Error) -> RemoteError {
    if let error = error as? RemoteError { return error }
    return RemoteError("Otoha couldn’t finish. Check that your device is on and your iPhone is on your home Wi-Fi, then try again.")
  }
}

struct DeviceDirectory: Decodable {
  struct Family: Decodable, Identifiable {
    var id: String { name }
    let name, displayName, category, controls: String
  }
  struct Group: Decodable {
    let brand, family, evidence, note, source: String
    let models: [String]
  }
  let families: [Family]
  let groups: [Group]
  static let bundled: Self? = {
    guard let url = Bundle.main.url(forResource: "supported-devices", withExtension: "json"),
          let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }()

}

struct ReceiverDevice: Codable, Identifiable, Equatable {
  let id: String
  var host: String
  let model, name, profile: String
  var descriptionURL: URL?
  var renderer: URL?
  var advertised: Bool?
  var networkControls: NetworkAudioControls?
  var upnpServices: UPnPPlayer.Services?
  var handset: IRHandset?
  var artworkManufacturer: String?
  var artworkModelNumber: String?

  // A receiver description can identify both a legacy renderer link and the native remote.
  struct RendererLink: Codable, Equatable {
    let id, model: String
  }
  var rendererLink: RendererLink?

  func matchesLink(_ saved: ReceiverDevice) -> Bool {
    (id == saved.id && profile == saved.profile && model == saved.model) ||
      (saved.profile == "upnp" && rendererLink == RendererLink(id: saved.id, model: saved.model))
  }

  // The HK 3700/3770 control service drops offline in full standby.
  var usesReachabilityForPower: Bool { profile == "stereo" }

  var defaultDisplayName: String {
    let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !label.isEmpty else { return model }
    // Factory names can append a serial or MAC directly to the model, or after a separator.
    let tokens = model.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
    let pattern = tokens.map(NSRegularExpression.escapedPattern(for:)).joined(separator: #"[\s_-]*"#)
    guard !pattern.isEmpty, let match = label.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return label }
    let tail = String(label[match.upperBound...])
    let serial = tail.components(separatedBy: CharacterSet(charactersIn: " -_:().[]")).joined()
    guard serial.count >= 6, serial.allSatisfy(\.isHexDigit), serial.contains(where: \.isNumber) else { return label }
    return match.lowerBound == label.startIndex ? model : String(label[..<match.upperBound])
  }

  var harmanControlModel: String {
    // Regional and paired designations can identify the same stock AVR 161 handset.
    let base = model.components(separatedBy: "/")[0]
    if profile == "avr" && ["AVR 161", "AVR 1610"].contains(base) { return "AVR 161" }
    return model
  }

  func supports(only: [String]?, excluding: [String]?) -> Bool {
    (only?.contains(harmanControlModel) ?? true) && excluding?.contains(harmanControlModel) != true
  }

  var infraredWake: InfraredWakeMethod? {
    guard let entry = HarmanCatalog.shared.model(model), entry.profile == profile else { return nil }
    return entry.infraredWake
  }
}

enum StereoPowerCommand: String, CaseIterable, Sendable {
  case toggle, wake, standby

  var label: String {
    switch self {
    case .toggle: "On / standby"
    case .wake: "Turn on"
    case .standby: "Standby"
    }
  }
}

enum LinkedStereo {
  static let key = "directReceiver.v1"
  static let widgetKind = "com.zkatancik.otoha.remote"
  static let widgetURL = URL(string: "otoha://remote")!

  static var controlDefaults: UserDefaults? { UserDefaults(suiteName: "group.com.zkatancik.otoha") }

  static func device(in defaults: UserDefaults?) -> ReceiverDevice? {
    defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(ReceiverDevice.self, from: $0) }
  }

  static func displayName(for device: ReceiverDevice, in defaults: UserDefaults?) -> String {
    defaults?.dictionary(forKey: "stereoNames.v1")?[device.id] as? String ?? device.defaultDisplayName
  }

  static func wakeBlaster(for device: ReceiverDevice, in defaults: UserDefaults?) -> LocalBlaster? {
    guard let method = device.infraredWake, let bytes = defaults?.data(forKey: "directIR." + device.id),
          let saved = try? JSONDecoder().decode(LocalBlaster.self, from: bytes) else { return nil }
    switch method {
    case .hk37xx:
      guard saved.learnedOn == nil, saved.learnedForModel == nil else { return nil }
    case .learnOn:
      guard saved.canLearnPowerOn, saved.learnedForModel == device.model, saved.validLearnedOn else { return nil }
    }
    return saved
  }

  @discardableResult static func share(_ device: ReceiverDevice?, with defaults: UserDefaults?) -> Bool {
    guard let defaults, device != self.device(in: defaults) else { return false }
    if let device {
      defaults.set(try? JSONEncoder().encode(device), forKey: key)
    } else {
      defaults.removeObject(forKey: key)
    }
    return true
  }
}

enum InfraredWakeMethod: String, Decodable { case hk37xx, learnOn }

struct HarmanVolume {
  enum Mode: String {
    case high = "High", low = "Low", off = "Off"
  }
  enum Cycle: String, CaseIterable {
    case lowFirst, highFirst
    static let standard: Self = .lowFirst

    var afterOff: Mode { self == .highFirst ? .high : .low }

    var modes: [Mode] {
      let second = next(after: .high)
      return [.high, second, next(after: second)]
    }

    func next(after mode: Mode) -> Mode {
      switch mode {
      case .off: afterOff
      case .high: self == .highFirst ? .low : .off
      case .low: self == .lowFirst ? .high : .off
      }
    }
  }

  var mode: Mode?
  var cycle: Cycle = .standard

  static func saved(for id: String, in defaults: UserDefaults) -> Self {
    let fields = defaults.dictionary(forKey: "harmanVolume.v1." + id) as? [String: String]
    guard let cycle = fields?["cycle"].flatMap(Cycle.init(rawValue:)) else { return Self() }
    return Self(mode: fields?["mode"].flatMap(Mode.init(rawValue:)), cycle: cycle)
  }

  func save(for id: String, in defaults: UserDefaults) {
    var fields = ["cycle": cycle.rawValue]
    fields["mode"] = mode?.rawValue
    defaults.set(fields, forKey: "harmanVolume.v1." + id)
  }
}

struct ReceiverInput: Codable, Equatable {
  let id, name, detail: String
  var wire: String?
  var zone: String?
  var only, exclude: [String]?
}

enum HarmanControlGroup: String, Decodable, CaseIterable, Identifiable {
  case tuner, sound, disc, transport, receiverKeys
  var id: Self { self }

  var title: String {
    switch self {
    case .tuner: "Tuner"
    case .sound: "Sound & speakers"
    case .disc: "Disc controls"
    case .transport: "Playback options"
    case .receiverKeys: "Receiver options"
    }
  }

  var symbol: String {
    switch self {
    case .tuner: "radio"
    case .sound: "slider.horizontal.3"
    case .disc: "opticaldisc"
    case .transport: "playpause"
    case .receiverKeys: "menucard"
    }
  }
}

struct HarmanHandsetControl: Decodable, Identifiable {
  let id, title, symbol, wire: String
  let group: HarmanControlGroup
  let zone, fixed, confirmation: String?
  let choices, only, exclude: [String]?
  let maximum: Int?

  func packet(for profile: HarmanProfile, value: String?) -> Data? {
    let parameter: String
    if let maximum {
      guard let value, let number = Int(value), (0...maximum).contains(number),
            String(number) == value else { return nil }
      parameter = value
    } else if let choices {
      guard let value, choices.contains(value) else { return nil }
      parameter = value
    } else {
      guard value == nil else { return nil }
      parameter = fixed ?? ""
    }
    return profile.packet(wire, value: parameter, zone: zone ?? "Main Zone")
  }
}

struct HarmanProfile: Decodable {
  let target, tag, agent: String
  let keys: [String: String]
  let handsetControls: [HarmanHandsetControl]
  let sources: [ReceiverInput]

  func packet(_ key: String, value: String = "", zone: String = "Main Zone") -> Data {
    // All three fields come from the bundled catalogue or validated numeric speaker levels.
    let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><harman><\(tag)><common><control><name>\(key)</name><zone>\(zone)</zone><para>\(value)</para></control></common></\(tag)></harman>"
    return Data("POST \(target) HTTP/1.1\r\nHost: :10025\r\nUser-Agent: \(agent)\r\nContent-Length: \(xml.utf8.count)\r\n\r\n".utf8) + Data(xml.utf8)
  }

  func heartbeatReceived(_ bytes: Data) -> Bool {
    let xml = String(decoding: bytes, as: UTF8.self)
    let pattern = "<harman>\\s*<\(tag)>\\s*<common>\\s*<(status|control)>(.*?)</\\1>"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
      return false
    }
    // A source or volume update can precede the heartbeat on the same socket.
    return regex.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)).contains { frame in
      guard let kind = Range(frame.range(at: 1), in: xml), let body = Range(frame.range(at: 2), in: xml) else { return false }
      let fields = String(xml[body])
      return fields.xmlValue("name") == "heart-alive" && (xml[kind].lowercased() == "status" ||
        (target == "AVR" && ["Main Zone", "Zone 2"].contains(fields.xmlValue("zone"))))
    }
  }
}

struct HarmanCatalog: Decodable {
  struct Model: Decodable {
    let model, profile: String
    let infraredWake: InfraredWakeMethod?
  }
  let models: [String: Model]
  let profiles: [String: HarmanProfile]

  static let shared: Self = {
    // A missing catalogue is a build/packaging error.
    let url = Bundle.main.url(forResource: "receiver-profiles", withExtension: "json")!
    return try! JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
  }()

  func model(_ name: String) -> Model? {
    var key = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      .replacingOccurrences(of: #"^HARMAN[\s/.\-]*KARDON\s*"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"[\s-]"#, with: "", options: .regularExpression)
    if ["BDS280/80S","BDS580/80S"].contains(key) { key = String(key.prefix(6)) + "S" }
    if let exact = models[key] { return exact }
    if key.hasPrefix("HK"), let speaker = models[String(key.dropFirst(2))], speaker.profile == "mm" { return speaker }
    return nil
  }
}

extension String {
  func captures(_ pattern: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
      let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
    return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: self).map { String(self[$0]) } ?? "" }
  }
  func xmlValue(_ tag: String) -> String {
    (captures("<" + tag + ">([^<]*)</" + tag + ">")?[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
