import Darwin
import Foundation

enum ISCPReceiver {
  static let profile = "eiscp"
  #if OTOHA_TEST_FIXTURES
  static let defaultPort = ProcessInfo.processInfo.environment["OTOHA_FIXTURE_ISCP_PORT"].flatMap(UInt16.init) ?? 60128
  #else
  static let defaultPort: UInt16 = 60128
  #endif
  private static let maximumVolumeCode = 0xC8
  private static let unsupported = RemoteError("Otoha couldn’t find any controls on this stereo.")
  private static let unconfirmed = RemoteError("The receiver didn’t confirm the command.", diagnosticCode: "iscp.noReply")

  private struct Identity {
    let model, mac: String
    let port: UInt16
    var id: String { ISCPReceiver.profile + "." + mac }
  }

  // Discovery uses different destination bytes on Pioneer and Onkyo/Integra.
  private static let searches = ["!xECNQSTN", "!pECNQSTN"].map { wrap(Data($0.utf8)) }

  static func discover() async throws -> [ReceiverDevice] {
    let packets = try await localNetworkTask {
      if LocalDiscovery.usesAnnouncements {
        return try LocalDiscovery.collect(port: defaultPort) { _, _ in searches }
      }
      return try LocalDiscovery.addressed(port: defaultPort) { _, _, _ in searches }
    }
    // Discovery results also feed the app and Control Center when a saved IP changes.
    // Resolve capabilities here so those paths receive the same device as manual linking.
    var seen = Set<String>()
    let peers = packets.compactMap { packet -> (String, Identity)? in
      guard let peer = announcement(packet.bytes), seen.insert(peer.id).inserted else { return nil }
      return (packet.host, peer)
    }
    return await withTaskGroup(of: ReceiverDevice?.self) { group in
      var pending = peers.makeIterator()
      func add(_ host: String, _ peer: Identity) {
        group.addTask {
          guard let device = try? await identify(host: host, port: peer.port), device.id == peer.id,
                device.model.caseInsensitiveCompare(peer.model) == .orderedSame else { return nil }
          return device
        }
      }
      for _ in 0..<4 {
        if let (host, peer) = pending.next() { add(host, peer) }
      }
      var devices: [ReceiverDevice] = []
      for await device in group {
        if let device { devices.append(device) }
        if let (host, peer) = pending.next() { add(host, peer) }
      }
      return devices
    }
  }

  static func identify(host: String, port: UInt16 = defaultPort) async throws -> ReceiverDevice {
    try await localNetworkTask {
      let connection = try Session(host: host, port: port)
      let info = try? information(connection)
      // Some older firmware only supplies a stable identifier through UDP discovery.
      let broadcastIdentity = info?.mac == nil ? try targetedIdentity(host: host, port: port) : nil
      guard let model = info?.model ?? broadcastIdentity?.model,
            let mac = info?.mac ?? broadcastIdentity?.mac,
            broadcastIdentity.map({ $0.model.caseInsensitiveCompare(model) == .orderedSame }) ?? true else { throw unsupported }
      let identity = Identity(model: model, mac: mac, port: port)
      // Open a fresh stream when NRI was unsupported or incomplete.
      let commands = info == nil ? try Session(host: host, port: port) : connection
      let power = try commands.reply("PWRQSTN")
      guard binaryState(power) else { throw unsupported }
      var controls = NetworkAudioControls(actions: ["wake", "standby"], sources: info?.sources ?? [])
      if let maximum = info?.volumeMaximum { controls.volumeRange = .init(min: 0, max: maximum, step: 1) }
      // With no NRI data, let the amplifier itself confirm each optional capability.
      if let hasVolume = info?.hasVolume {
        if hasVolume { controls.actions += ["quieter", "louder"] }
      } else if let volume = try? commands.reply("MVLQSTN"), volumeLevel(volume) != nil {
        controls.actions += ["quieter", "louder"]
      }
      if let mute = try? commands.reply("AMTQSTN"), binaryState(mute) { controls.actions.append("mute") }
      guard let url = URL(string: "eiscp://\(host):\(port)/") else { throw unsupported }
      return ReceiverDevice(id: identity.id, host: host, model: model, name: info?.name ?? model, profile: profile,
                            descriptionURL: url, advertised: broadcastIdentity != nil, networkControls: controls)
    }
  }

  static func powerIsOn(_ device: ReceiverDevice) async throws -> Bool {
    guard let port = port(of: device) else { throw unsupported }
    return try await localNetworkTask {
      let connection = try Session(host: device.host, port: port)
      let power = try connection.reply("PWRQSTN")
      guard binaryState(power) else { throw unconfirmed }
      return power == "01"
    }
  }

  static func send(_ action: String, value: String?, to device: ReceiverDevice) async throws {
    guard let port = port(of: device), let controls = device.networkControls,
          action == "source" || controls.actions.contains(action) else { throw unsupported }
    let command: String
    switch action {
    case "wake": command = "PWR01"
    case "standby": command = "PWR00"
    case "louder": command = "MVLUP"
    case "quieter": command = "MVLDOWN"
    case "mute": command = "AMTTG"
    case "source":
      guard let source = controls.sources.first(where: { $0.id == value }), let wire = source.wire,
            wire.count == 2, UInt8(wire, radix: 16) != nil, wire.allSatisfy(\.isHexDigit) else { throw unsupported }
      command = "SLI" + wire
    default: throw unsupported
    }
    try await localNetworkTask {
      var connection = try verifiedSession(for: device, port: port)
      func currentState(_ query: String) throws -> String? {
        do { return try connection.reply(query) }
        catch {
          // A timed-out query can leave a partial or late reply on this stream.
          // Revalidate a fresh connection before issuing the single write.
          connection = try verifiedSession(for: device, port: port)
          return nil
        }
      }
      switch action {
      case "wake", "standby", "source":
        let target = String(command.dropFirst(3))
        _ = try connection.reply(command) { $0 == target }
      case "louder", "quieter":
        let baseline = try currentState("MVLQSTN").flatMap(volumeLevel)
        let up = action == "louder"
        let maximum = (controls.volumeRange?.max ?? maximumVolumeCode) * 16
        _ = try connection.reply(command) { status in
          guard let level = volumeLevel(status), level <= maximum else { throw unconfirmed }
          guard let baseline else { return true }
          if level == baseline { return level == (up ? maximum : 0) }
          return up ? level > baseline : level < baseline
        }
      case "mute":
        let baseline = try currentState("AMTQSTN")
        _ = try connection.reply(command) { status in
          guard binaryState(status) else { throw unconfirmed }
          return status != baseline
        }
      default: throw unsupported
      }
    }
  }

  private static func verifiedSession(for device: ReceiverDevice, port: UInt16) throws -> Session {
    try Task.checkCancellation()
    let connection = try Session(host: device.host, port: port)
    let mac: String?, model: String?
    if device.advertised == true {
      let peer = try targetedIdentity(host: device.host, port: port)
      mac = peer.mac
      model = peer.model
    } else {
      let info = try information(connection)
      mac = info.mac
      model = info.model
    }
    guard let mac, device.id == profile + "." + mac, model?.caseInsensitiveCompare(device.model) == .orderedSame else {
      throw RemoteError("The stereo at this address changed. Search for your stereo again.")
    }
    try Task.checkCancellation()
    return connection
  }

  private static func port(of device: ReceiverDevice) -> UInt16? {
    guard device.profile == profile, let url = device.descriptionURL, url.scheme == "eiscp", url.host == device.host,
          let port = url.port.flatMap(UInt16.init(exactly:)), port > 0 else { return nil }
    return port
  }

  private static func binaryState(_ value: String) -> Bool { value == "00" || value == "01" }
  private static func volumeLevel(_ value: String) -> Int? {
    let length = value.utf8.count
    guard (2...3).contains(length), value.allSatisfy(\.isHexDigit), let raw = Int(value, radix: 16) else { return nil }
    // Use a common ordering for the fine-step form (28 < 285 < 29).
    let level = length == 2 ? raw * 16 : raw
    return level <= maximumVolumeCode * 16 ? level : nil
  }

  private static func normalizedMAC(_ raw: String) -> String? {
    let mac = raw.filter { $0 != ":" && $0 != "-" }.uppercased()
    guard mac.utf8.count == 12, mac.allSatisfy(\.isHexDigit), mac != "000000000000", mac != "FFFFFFFFFFFF" else { return nil }
    return mac
  }

  private static func targetedIdentity(host: String, port: UInt16) throws -> Identity {
    guard let iface = HomeInterface.all.first(where: { $0.contains(host) }) else { throw unsupported }
    let socket = try LocalSocket(type: SOCK_DGRAM, interface: iface)
    try socket.bind(iface.host)
    // The UDP discovery port stays at 60128 even when ECN advertises a different TCP port.
    for udpPort in Set([port, defaultPort]) {
      for query in searches { try socket.datagram(query, to: host, port: udpPort) }
    }
    let end = LocalSocket.now + 0.9
    while socket.ready(POLLIN, until: end) {
      try Task.checkCancellation()
      if let packet = socket.readDatagram(), packet.host == host, let peer = announcement(packet.bytes), peer.port == port { return peer }
    }
    throw unsupported
  }

  private static func announcement(_ bytes: Data) -> Identity? {
    guard let count = try? payloadLength(bytes), bytes.count == 16 + count else { return nil }
    let text = String(decoding: bytes.dropFirst(16), as: UTF8.self).trimmingCharacters(in: terminators)
    guard text.hasPrefix("!1ECN") else { return nil }
    let fields = text.dropFirst(5).components(separatedBy: "/")
    guard fields.count >= 4, !fields[0].isEmpty, fields[0].count <= 96,
          let port = UInt16(fields[1]), port > 0, let mac = normalizedMAC(fields[3]) else { return nil }
    return Identity(model: fields[0], mac: mac, port: port)
  }

  private static let terminators = CharacterSet(charactersIn: "\r\n\u{1a}\u{0}")

  private static func wrap(_ message: Data) -> Data {
    let size = UInt32(message.count).bigEndian
    return Data([0x49, 0x53, 0x43, 0x50, 0, 0, 0, 16]) + withUnsafeBytes(of: size) { Data($0) } +
      Data([1, 0, 0, 0]) + message
  }

  private static func payloadLength(_ bytes: Data) throws -> Int {
    guard bytes.count >= 16, bytes.prefix(8).elementsEqual([0x49, 0x53, 0x43, 0x50, 0, 0, 0, 16]),
          bytes[12] == 1 else { throw unconfirmed }
    let count = bytes[8..<12].reduce(0) { $0 * 256 + Int($1) }
    guard (5...262144).contains(count) else { throw unconfirmed }
    return count
  }

  private struct Session {
    let socket: LocalSocket
    init(host: String, port: UInt16) throws {
      socket = try LocalSocket.connect(to: host, port: port, until: LocalSocket.now + 1.4)
    }

    func reply(_ command: String, accepting: (String) throws -> Bool = { _ in true }) throws -> String {
      try Task.checkCancellation()
      let end = LocalSocket.now + 1.5
      try socket.write(wrap(Data(("!1" + command + "\r").utf8)), until: end)
      let prefix = Data(("!1" + command.prefix(3)).utf8)
      // Unsolicited status can precede a reply, including the old state of the
      // same input or power control. An absolute write confirms its target value.
      for _ in 0..<64 {
        let header = try read(16, until: end)
        let payload = try read(payloadLength(header), until: end)
        if payload.starts(with: prefix), let body = String(data: payload.dropFirst(prefix.count), encoding: .utf8) {
          let value = body.trimmingCharacters(in: terminators)
          if try accepting(value) { return value }
          if value == "N/A" { throw unconfirmed }
        }
      }
      throw unconfirmed
    }

    private func read(_ count: Int, until end: TimeInterval) throws -> Data {
      var buffer = Data(count: count)
      try buffer.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
        var offset = 0
        while offset < count {
          try Task.checkCancellation()
          guard socket.ready(POLLIN, until: end) else { throw unconfirmed }
          let n = recv(socket.fd, bytes.baseAddress!.advanced(by: offset), count - offset, 0)
          if n < 0 && [EINTR, EAGAIN].contains(errno) { continue }
          guard n > 0 else { throw unconfirmed }
          offset += n
        }
      }
      return buffer
    }
  }

  private static func information(_ stream: Session) throws -> ReceiverInfo {
    let xml = try stream.reply("NRIQSTN")
    let reader = ReceiverInfo()
    let parser = XMLParser(data: Data(xml.utf8))
    parser.delegate = reader
    parser.shouldResolveExternalEntities = false
    guard parser.parse() || reader.readSelectors, reader.mainZone, reader.model != nil else { throw unsupported }
    return reader
  }

  private final class ReceiverInfo: NSObject, XMLParserDelegate {
    var model: String?
    var name: String?
    var mac: String?
    var hasVolume: Bool?
    var volumeMaximum: Int?
    var mainZone = false
    var readSelectors = false
    var sources: [ReceiverInput] = []
    private var stack: [String] = []
    private var text = ""
    private var seen = Set<String>()

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
      stack.append(name)
      text = ""
      if stack == ["response"], let status = attributes["status"], status != "ok" { parser.abortParsing() }
      if stack == ["response", "device", "zonelist", "zone"], attributes["id"] == "1", attributes["value"] == "1" {
        mainZone = true
        let maximum = attributes["volmax"].flatMap(Int.init)
        hasVolume = maximum.map { $0 > 0 }
        if let maximum, (1...100).contains(maximum) {
          switch attributes["volstep"] {
          case "0": volumeMaximum = maximum * 2
          case "1": volumeMaximum = maximum
          default: break
          }
        }
      }
      if stack == ["response", "device", "selectorlist", "selector"], attributes["value"] == "1",
         let zone = attributes["zone"].flatMap({ UInt32($0, radix: 16) }), zone & 1 == 1,
         let wire = attributes["id"]?.uppercased(), wire.count == 2, wire.allSatisfy(\.isHexDigit),
         let label = attributes["name"]?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
         seen.insert(wire).inserted {
        sources.append(ReceiverInput(id: wire, name: String(label.prefix(96)), detail: "Main room", wire: wire))
      }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
      let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if stack.count == 3, stack.starts(with: ["response", "device"]) {
        switch element {
        case "model": if !value.isEmpty, value.count <= 96 { model = value }
        case "friendlyname": if !value.isEmpty { name = String(value.prefix(96)) }
        case "macaddress": mac = normalizedMAC(value)
        case "selectorlist": readSelectors = true
        default: break
        }
      }
      _ = stack.popLast()
      text = ""
    }
  }
}
