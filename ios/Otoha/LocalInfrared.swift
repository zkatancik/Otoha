import Darwin
import Foundation

struct LocalBlaster: Codable, Identifiable, Equatable {
  enum Kind: String, Codable { case broadlink, irkit, remo, tasmota, itach, esphome }
  let id, label: String
  let kind: Kind
  let host: String
  let port: UInt16
  var type: Int?
  var mac: [UInt8]?
  var locked: Bool?
  var learnedOn: Data?
  var learnedForModel: String?
  // Older saved iTach and Flex bindings use module 1. GC-100 IR starts on module 2 or 4.
  var irModule: Int?

  var canLearnPowerOn: Bool {
    switch kind {
    case .broadlink, .irkit, .remo: true
    case .itach: (irModule ?? 1) == 1
    case .esphome, .tasmota: false
    }
  }

  var validLearnedOn: Bool {
    guard let learnedOn else { return false }
    return DirectInfrared.validLearnedSignal(learnedOn, for: kind)
  }
}

enum InfraredSignal {
  // HK 3700/3770 discrete On (NEC1 128/112/192), in transmission order, first bit at bit 31.
  static let powerOnFrame: UInt32 = 0x010E_03FC
  static let carrierKHz = 38
  static let pulsesMicroseconds: [Int] = {
    var result = [9024, 4512]
    for bit in (0..<32).reversed() {
      result += [564, powerOnFrame & (1 << bit) == 0 ? 564 : 1692]
    }
    result.append(564)
    result.append(108000 - result.reduce(0, +))
    return result
  }()
  static let broadLink: [UInt8] = {
    var wave: [UInt8] = []
    // BroadLink IR durations are measured in 1/32768-second ticks.
    for pulse in pulsesMicroseconds {
      let ticks = Int((Double(pulse) * 32_768 / 1_000_000).rounded())
      if ticks > 255 { wave += [0, UInt8(ticks >> 8)] }
      wave.append(UInt8(truncatingIfNeeded: ticks))
    }
    return [0x26, 0, UInt8(truncatingIfNeeded: wave.count), UInt8(wave.count >> 8)] + wave
  }()
}

@MainActor private final class BonjourBlasters: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
  private static let services: [String: LocalBlaster.Kind] = ["_irkit._tcp.": .irkit, "_remo._tcp.": .remo, "_http._tcp.": .tasmota,
                                                            "_otoha-ir._tcp.": .esphome]
  private var browsers: [NetServiceBrowser] = []
  private var services: [NetService] = []
  private var results: [String: LocalBlaster] = [:]

  func search(matching id: String? = nil, kind: LocalBlaster.Kind? = nil) async throws -> [LocalBlaster] {
    for (type, family) in Self.services where kind == nil || kind == family {
      let browser = NetServiceBrowser()
      browsers.append(browser)
      browser.delegate = self
      browser.searchForServices(ofType: type, inDomain: "local.")
    }
    defer {
      browsers.forEach { $0.stop() }
      services.forEach { $0.stop() }
    }
    if let id {
      let deadline = ContinuousClock.now.advanced(by: .seconds(3))
      while ContinuousClock.now < deadline {
        if let device = results[id] { return [device] }
        try await Task.sleep(for: .milliseconds(50))
      }
    } else { try await Task.sleep(for: .seconds(3)) }
    return Array(results.values)
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
    guard services.count < 96 else { return }
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 2)
  }
  func netServiceDidResolveAddress(_ sender: NetService) {
    guard let kind = Self.services[sender.type], let port = UInt16(exactly: sender.port), port > 0 else { return }
    if kind == .tasmota {
      guard let txt = sender.txtRecordData(), NetService.dictionary(fromTXTRecord: txt)["devicetype"] == Data("tasmota".utf8) else { return }
    }
    for data in sender.addresses ?? [] where data.count >= MemoryLayout<sockaddr_in>.size {
      let address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
      guard address.sin_family == UInt8(AF_INET) else { continue }
      let host = dotted(address.sin_addr)
      guard HomeInterface.all.contains(where: { $0.contains(host) }) else { continue }
      let id = kind.rawValue + ":" + sender.name
      let family: String
      switch kind {
      case .irkit: family = "IRKit"
      case .remo: family = "Nature Remo"
      case .tasmota: family = "Tasmota IR"
      case .esphome: family = "ESPHome IR"
      default: return
      }
      results[id] = LocalBlaster(id: id, label: family + " · " + sender.name, kind: kind, host: host, port: port)
      break
    }
  }
}

enum DirectInfrared {
  static func discover(itach: Bool = false, learning: Bool = false) async throws -> [LocalBlaster] {
    if itach {
      guard LocalDiscovery.usesAnnouncements else {
        throw RemoteError("This version can’t discover an iTach. Choose another blaster in Power settings.")
      }
      return try await localNetworkTask {
        let packets = try LocalDiscovery.collect(group: "239.255.250.250", port: 9131, duration: 63) { _, _ in [] }
        return unique(packets.compactMap(beacon).filter { !learning || $0.canLearnPowerOn })
      }
    }
    async let rm = BroadLink.discover()
    async let bonjour = BonjourBlasters().search()
    let advertised = try await bonjour
    var devices: [LocalBlaster] = []
    for device in advertised where !learning || device.canLearnPowerOn {
      if [.tasmota, .esphome].contains(device.kind) {
        if (try? await http(device, send: false)) != nil { devices.append(device) }
      } else { devices.append(device) }
    }
    do { devices += try await rm } catch { if devices.isEmpty { throw error } }
    return unique(devices)
  }

  private static func unique(_ devices: [LocalBlaster]) -> [LocalBlaster] {
    var ids = Set<String>()
    return devices.sorted { ($0.label, $0.id) < ($1.label, $1.id) }.filter { ids.insert($0.id).inserted }
  }
  static func beacon(_ packet: Datagram) -> LocalBlaster? {
    let text = String(decoding: packet.bytes, as: UTF8.self)
    guard text.hasPrefix("AMXB"), text.contains("<-Make=GlobalCache>"),
          let model = text.captures(#"<-Model=([^>]+)>"#)?[1] else { return nil }
    let module: Int
    let pattern: String
    switch model.lowercased() {
    case "gc-100-06", "gc-100-12":
      module = model.lowercased() == "gc-100-06" ? 2 : 4
      pattern = #"<-UUID=GC100_([0-9a-f]{12})_GlobalCache>"#
    case "itachip2ir", "itachwf2ir", "itachflexethernet", "itachflexethernetpoe", "itachflexwifi", "ir3", "ir":
      module = 1
      pattern = #"<-UUID=GlobalCache_([0-9a-f]{12})>"#
    default: return nil
    }
    guard let mac = text.captures(pattern)?[1] else { return nil }
    return LocalBlaster(id: "itach-" + mac.lowercased(), label: "Global Caché " + model, kind: .itach,
                        host: packet.host, port: 4998, irModule: module)
  }

  static func operate(_ device: LocalBlaster, send: Bool) async throws {
    if let learned = device.learnedOn, send { try await sendLearned(learned, through: device); return }
    try await operate(device, send: send, learned: nil)
  }

  static func sendLearned(_ signal: Data, through device: LocalBlaster) async throws {
    guard validLearnedSignal(signal, for: device.kind) else { throw RemoteError("Learn the infrared button again.") }
    try await operate(device, send: true, learned: signal)
  }

  static func validLearnedSignal(_ signal: Data, for kind: LocalBlaster.Kind) -> Bool {
    switch kind {
    case .broadlink: BroadLink.validLearnedSignal(signal)
    case .irkit, .remo: CapturedMessage.decode(signal, for: kind) != nil
    case .itach: GlobalCacheSignal(capture: signal) != nil
    default: false
    }
  }

  static func learnSignal(_ device: LocalBlaster, listening: @escaping @Sendable () -> Void) async throws -> Data {
    guard device.canLearnPowerOn else { throw RemoteError("Choose a blaster that can copy remote buttons.") }
    switch device.kind {
    case .broadlink: return try await BroadLink.learnSignal(device, listening: listening)
    case .itach:
      try await operate(device, send: false)
      return try await GlobalCacheSignal.learn(device, listening: listening)
    case .irkit, .remo: return try await CapturedMessage.learn(device, listening: listening)
    default: throw RemoteError("This blaster cannot learn a signal.")
    }
  }

  private static func operate(_ device: LocalBlaster, send: Bool, learned: Data?) async throws {
    switch device.kind {
    case .broadlink:
      var target = device
      target.learnedOn = learned
      try await BroadLink.operate(target, send: send)
    case .itach:
      try await localNetworkTask {
        let socket = try LocalSocket.connect(to: device.host, port: device.port, until: LocalSocket.now + 2)
        func exchange(_ command: String) throws -> String {
          let end = LocalSocket.now + 2
          try socket.write(Data((command + "\r").utf8), until: end)
          return String(decoding: socket.read(until: end) { $0.contains(13) }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let module = device.irModule ?? 1
        guard [1, 2, 4].contains(module) else { throw RemoteError("Find the Global Caché IR output again.") }
        let output = "\(module):1"
        let mode = try exchange("get_IR," + output)
        guard ["IR","IR_BLASTER","IRTRIPORT","IRTRIPORT_BLASTER"].contains(where: { mode == "IR," + output + "," + $0 }) else {
          throw RemoteError("Connect the emitter to the first infrared output and set it to IR.")
        }
        if send {
          let signal = learned.flatMap(GlobalCacheSignal.init(capture:)) ?? GlobalCacheSignal.hkPowerOn
          try Task.checkCancellation()
          guard try exchange("sendir," + output + ",1," + signal.parameters) == "completeir," + output + ",1" else {
            throw RemoteError("The blaster didn’t confirm the infrared signal.", diagnosticCode: "itach.acknowledgment")
          }
        }
      }
    case .irkit, .remo, .tasmota, .esphome: try await http(device, send: send, learned: learned)
    }
  }

  // Resolve the saved identity on this Wi-Fi before sending any IR, even after a DHCP change.
  static func resolve(_ device: LocalBlaster) async throws -> LocalBlaster {
    let found: [LocalBlaster]
    switch device.kind {
    case .broadlink:
      if let current = try? await BroadLink.identifyAtSavedAddress(device) { found = [current] }
      else { try Task.checkCancellation(); found = try await BroadLink.discover() }
    case .itach: found = try await discover(itach: true)
    default: found = try await BonjourBlasters().search(matching: device.id, kind: device.kind)
    }
    guard var current = found.first(where: { $0.id == device.id }) else { throw RemoteError("Your linked blaster wasn’t found. Check its power and Wi-Fi.") }
    current.learnedOn = device.learnedOn
    current.learnedForModel = device.learnedForModel
    return current
  }

  private static func http(_ device: LocalBlaster, send: Bool, learned: Data? = nil) async throws {
    guard let base = URL(string: "http://\(device.host):\(device.port)") else { throw RemoteError("Find the blaster again.") }
    if device.kind == .esphome {
      struct Button: Decodable { let id: String }
      // ESPHome adopted name-based URLs in 2026.8. Older firmware uses the object ID.
      for (path, entityID) in [("Otoha HK Power On", "button/Otoha HK Power On"), ("otoha_hk_power_on", "button-otoha_hk_power_on")] {
        let button = base.appendingPathComponent("button").appendingPathComponent(path)
        guard let bytes = try? await LocalHTTP.fetch(URLRequest(url: button)),
              let object = try? JSONDecoder().decode(Button.self, from: bytes), object.id == entityID else { continue }
        if send {
          try Task.checkCancellation()
          var request = URLRequest(url: button.appendingPathComponent("press"))
          request.httpMethod = "POST"
          _ = try await LocalHTTP.fetch(request)
        }
        return
      }
      throw RemoteError("Set up the Otoha HK Power On button on your ESPHome device first.")
    }
    if device.kind == .tasmota {
      func command(_ text: String) async throws -> [String: Any] {
        var url = URLComponents(url: base.appendingPathComponent("cm"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "cmnd", value: text)]
        let bytes = try await LocalHTTP.fetch(URLRequest(url: url.url!))
        return try JSONSerialization.jsonObject(with: bytes) as? [String: Any] ?? [:]
      }
      let pins = try await command("GPIO 255")
      guard pins.contains(where: { key, value in
        key.range(of: #"^GPIO\d+$"#, options: .regularExpression) != nil &&
          String(describing: value).range(of: #"\bIRsend\b"#, options: [.regularExpression,.caseInsensitive]) != nil
      }) else { throw RemoteError("Set up your Tasmota device to send infrared signals first.") }
      if send {
        let frame = String(format: "0x%08X", InfraredSignal.powerOnFrame)
        let response = try await command(#"IRSend {"Protocol":"NEC","Bits":32,"Data":"\#(frame)","Repeat":0}"#)
        guard response.contains(where: { $0.key.lowercased() == "irsend" && ($0.value as? String)?.lowercased() == "done" }) else { throw RemoteError("Tasmota declined the On signal.", diagnosticCode: "tasmota.acknowledgment") }
      }
    } else if send {
      let pulses = InfraredSignal.pulsesMicroseconds.dropLast().map { device.kind == .irkit ? $0 * 2 : $0 }
      var request = URLRequest(url: base.appendingPathComponent("messages"))
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.setValue("Otoha", forHTTPHeaderField: "X-Requested-With")
      request.httpBody = try learned ?? JSONSerialization.data(withJSONObject: ["format": device.kind == .irkit ? "raw" : "us",
                                                                      "freq": InfraredSignal.carrierKHz, "data": pulses])
      _ = try await LocalHTTP.fetch(request)
    } else {
      // Reading /messages would consume a learned code. A TCP connection is sufficient here.
      _ = try await Task.detached { try LocalSocket.connect(to: device.host, port: device.port, until: LocalSocket.now + 2) }.value
    }
  }
}

private struct CapturedMessage: Codable, Equatable {
  let format: String
  let freq: Int
  let data: [Int]

  static func decode(_ bytes: Data, for kind: LocalBlaster.Kind) -> Self? {
    guard (kind == .remo || kind == .irkit), bytes.count <= 65536,
          let signal = try? JSONDecoder().decode(Self.self, from: bytes),
          signal.format == (kind == .irkit ? "raw" : "us"), (30...80).contains(signal.freq),
          (3...4096).contains(signal.data.count),
          signal.data.allSatisfy({ (0...(kind == .irkit ? 65535 : 1_000_000)).contains($0) }),
          signal.data.first != 0, signal.data.dropFirst().contains(where: { $0 > 0 }) else { return nil }
    return signal
  }

  static func learn(_ device: LocalBlaster, listening: @escaping @Sendable () -> Void) async throws -> Data {
    guard let url = URL(string: "http://\(device.host):\(device.port)/messages") else { throw RemoteError("Find the blaster again.") }
    var request = URLRequest(url: url)
    request.setValue("Otoha", forHTTPHeaderField: "X-Requested-With")
    func read() async throws -> Self? {
      let bytes = try await LocalHTTP.fetch(request, emptyOnNotFound: device.kind == .remo)
      if bytes.isEmpty { return nil }
      guard let signal = decode(bytes, for: device.kind) else { throw RemoteError("The blaster returned an unrecognized infrared signal.") }
      return signal
    }
    // IRKit consumes the buffered capture on GET. Remo specifies only “newest”, so
    // require a changed capture (or an intervening empty buffer) on that hardware.
    let initial = try await read()
    var previous = device.kind == .remo ? initial : nil
    try Task.checkCancellation()
    listening()
    let deadline = ContinuousClock.now.advanced(by: .seconds(25))
    while ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(350))
      if let signal = try await read() {
        if signal != previous { return try JSONEncoder().encode(signal) }
      } else { previous = nil }
    }
    throw RemoteError("No new infrared signal arrived. Aim the remote at the blaster and try again.")
  }
}

private struct GlobalCacheSignal {
  let frequency: Int
  let cycles: [Int]
  init(frequency: Int, cycles: [Int]) { self.frequency = frequency; self.cycles = cycles }

  static let hkPowerOn: Self = {
    let hz = InfraredSignal.carrierKHz * 1000
    let cycles = InfraredSignal.pulsesMicroseconds.map { Int((Double($0) * Double(hz) / 1_000_000).rounded()) }
    return Self(frequency: hz, cycles: cycles)
  }()

  // The learner supplies one uncompressed sendir frame. Only the carrier and
  // pulse pairs are retained. The destination always comes from the linked blaster.
  init?(capture: Data) {
    guard capture.count <= 16384, let text = String(data: capture, encoding: .ascii) else { return nil }
    let fields = text.split(separator: ",", omittingEmptySubsequences: false)
    guard fields.count >= 8, fields.count <= 2054, fields.count.isMultiple(of: 2),
          fields[0] == "sendir", fields[1] == "1:1", UInt16(fields[2]) != nil,
          let hz = Int(fields[3]), (15_000...500_000).contains(hz), fields[4] == "1", fields[5] == "1" else { return nil }
    let counts = fields.dropFirst(6).compactMap { UInt16($0) }
    guard counts.count == fields.count - 6, counts.allSatisfy({ $0 > 0 }) else { return nil }
    frequency = hz
    cycles = counts.map(Int.init)
  }

  var parameters: String { "\(frequency),1,1," + cycles.map(String.init).joined(separator: ",") }

  static func learn(_ device: LocalBlaster, listening: @escaping @Sendable () -> Void) async throws -> Data {
    try await localNetworkTask {
      let socket = try LocalSocket.connect(to: device.host, port: device.port, until: LocalSocket.now + 2)
      try socket.write(Data("get_IRL\r".utf8), until: LocalSocket.now + 2)
      // Closing this dedicated connection disables the learner on completion, cancellation or timeout.
      var buffer = Data()
      var listeningForSignal = false
      var deadline = LocalSocket.now + 2
      while LocalSocket.now < deadline {
        try Task.checkCancellation()
        guard socket.ready(POLLIN, until: min(deadline, LocalSocket.now + 0.3)) else { continue }
        let chunk = socket.read(until: min(deadline, LocalSocket.now + 0.3)) { !$0.isEmpty }
        guard !chunk.isEmpty, buffer.count + chunk.count <= 16384 else { break }
        buffer.append(chunk)
        while let end = buffer.firstIndex(of: 13) {
          let line = Data(buffer[..<end])
          buffer.removeSubrange(...end)
          if !listeningForSignal {
            guard line == Data("IR Learner Enabled".utf8) else { throw RemoteError("The Global Caché infrared learner is unavailable.") }
            listeningForSignal = true
            deadline = LocalSocket.now + 25
            listening()
          } else if Self(capture: line) != nil {
            return line
          } else {
            throw RemoteError("The Global Caché learner returned an unrecognized infrared signal.")
          }
        }
      }
      throw RemoteError("No infrared signal arrived. Point your remote at the blaster and try again.")
    }
  }
}
