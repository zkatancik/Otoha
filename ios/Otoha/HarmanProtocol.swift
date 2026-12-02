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

  var infraredWake: InfraredWakeMethod? {
    guard let entry = HarmanCatalog.shared.model(model), entry.profile == profile else { return nil }
    return entry.infraredWake
  }
}

enum LinkedStereo {
  static let key = "directReceiver.v1"
  static var controlDefaults: UserDefaults? { UserDefaults(suiteName: "group.com.zkatancik.otoha") }

  static func device(in defaults: UserDefaults?) -> ReceiverDevice? {
    defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(ReceiverDevice.self, from: $0) }
  }

  static func share(_ device: ReceiverDevice?, with defaults: UserDefaults?) {
    guard let defaults, device != self.device(in: defaults) else { return }
    if let device {
      defaults.set(try? JSONEncoder().encode(device), forKey: key)
    } else {
      defaults.removeObject(forKey: key)
    }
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
}

struct HarmanProfile: Decodable {
  let target, tag, agent: String
  let keys: [String: String]
  let sources: [ReceiverInput]

  func packet(_ key: String, value: String = "", zone: String = "Main Zone") -> Data {
    // All three fields come from the bundled catalogue or validated numeric speaker levels.
    let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><harman><\(tag)><common><control><name>\(key)</name><zone>\(zone)</zone><para>\(value)</para></control></common></\(tag)></harman>"
    return Data("POST \(target) HTTP/1.1\r\nHost: :10025\r\nUser-Agent: \(agent)\r\nContent-Length: \(xml.utf8.count)\r\n\r\n".utf8) + Data(xml.utf8)
  }

  func heartbeatReceived(_ bytes: Data) -> Bool {
    let xml = String(decoding: bytes, as: UTF8.self)
    let pattern = "<harman>\\s*<\(tag)>\\s*<common>\\s*<(status|control)>(.*?)</\\1>"
    guard let match = xml.captures(pattern), match[2].xmlValue("name") == "heart-alive" else { return false }
    return match[1].lowercased() == "status" ||
      (target == "AVR" && ["Main Zone", "Zone 2"].contains(match[2].xmlValue("zone")))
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
