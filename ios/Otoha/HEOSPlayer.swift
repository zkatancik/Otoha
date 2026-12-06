import Darwin
import Foundation

enum HEOSPlayer {
  static let profile = "heos"
  #if OTOHA_TEST_FIXTURES
  static let defaultPort = ProcessInfo.processInfo.environment["OTOHA_FIXTURE_HEOS_PORT"].flatMap(UInt16.init) ?? 1255
  #else
  static let defaultPort: UInt16 = 1255
  #endif
  private static let unavailable = RemoteError("This button is unavailable on your HEOS player.")
  private static let notFound = RemoteError("This HEOS player is unavailable. Check its network settings and search again.")
  private static let invalidReply = RemoteError("The HEOS player didn’t confirm the request.", diagnosticCode: "heos.invalidResponse")

  struct LocalZones {
    let devices: [ReceiverDevice]
    let reportedCount: Int
    var singleZone: ReceiverDevice? { reportedCount == 1 ? devices.first : nil }
  }

  static func players(host: String, port: UInt16 = defaultPort, serial: String? = nil) async throws -> LocalZones {
    try await localNetworkTask {
      let session = try Session(host: host, port: port)
      var local = try session.localPlayers(host: host, serial: serial)
      // A dormant CLI starts discovering its household after the first connection.
      if local.players.isEmpty {
        Thread.sleep(forTimeInterval: 0.35)
        local = try session.localPlayers(host: host, serial: serial)
      }
      let devices = local.players.prefix(32).compactMap { try? device($0, host: host, port: port, session: session) }
      return LocalZones(devices: devices, reportedCount: local.reportedCount)
    }
  }

  static func identify(host: String, port: UInt16 = defaultPort, id: String? = nil) async throws -> ReceiverDevice {
    let serial = id.flatMap(serialFromID)
    let found = try await players(host: host, port: port, serial: serial)
    if let id, let match = found.devices.first(where: { $0.id == id }) { return match }
    if id == nil, let only = found.singleZone { return only }
    throw notFound
  }

  static func online(_ device: ReceiverDevice) async -> Bool {
    (try? await localNetworkTask {
      let session = try Session(device)
      _ = try session.current(device)
      return true
    }) == true
  }

  static func send(_ action: String, value: String?, to device: ReceiverDevice) async throws {
    guard device.networkControls?.actions.contains(action) == true else { throw unavailable }
    try await localNetworkTask {
      let session = try Session(device)
      let player = try session.current(device)
      let endpoint: String, args: String
      switch action {
      case "louder", "quieter", "mute":
        guard !player.fixed else { throw RemoteError("Use your amplifier to change the volume for this player.") }
        switch action {
        case "mute": endpoint = "toggle_mute"; args = ""
        case "louder": endpoint = "volume_up"; args = "&step=1"
        default: endpoint = "volume_down"; args = "&step=1"
        }
      case "play", "pause", "next", "previous":
        guard !player.grouped else { throw RemoteError("Ungroup this HEOS player in the HEOS app to control its playback individually.") }
        if action != "play", try !session.sourceAllows(action, pid: player.pid) {
          throw RemoteError("This HEOS input or radio station doesn’t support that playback button.")
        }
        switch action {
        case "play", "pause": endpoint = "set_play_state"; args = "&state=" + action
        case "next": endpoint = "play_next"; args = ""
        default: endpoint = "play_previous"; args = ""
        }
      default: throw unavailable
      }
      try Task.checkCancellation()
      let response = try session.request(endpoint, pid: player.pid, arguments: args)
      if endpoint == "set_play_state", response.fields["state"] != action { throw invalidReply }
      if endpoint.hasPrefix("volume_"), response.fields["step"] != "1" { throw invalidReply }
    }
  }

  private static func device(_ player: Player, host: String, port: UInt16, session: Session) throws -> ReceiverDevice {
    let controls = try session.controls(player)
    guard !controls.actions.isEmpty, let url = URL(string: "heos://\(host):\(port)/\(player.id)") else { throw unavailable }
    return ReceiverDevice(id: player.id, host: host, model: player.model, name: player.name, profile: profile,
                          descriptionURL: url, networkControls: controls)
  }

  private static func serialFromID(_ id: String) -> String? {
    let components = id.components(separatedBy: ".")
    guard components.count == 3, components[0] == profile, components[1] != "-", !components[1].isEmpty else { return nil }
    return components[1]
  }

  private static func normalizedSerial(_ serial: String?) -> String? {
    guard let serial = serial?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
          serial.range(of: #"^[A-Z0-9][A-Z0-9_-]{2,63}$"#, options: .regularExpression) != nil,
          !serial.allSatisfy({ $0 == "0" }) else { return nil }
    return serial
  }

  private struct Player {
    let pid: Int64
    let name, model: String
    let serial: String?
    let grouped, fixed: Bool
    // Drive zones can share a chassis IP and serial. Retain the signed per-player ID.
    var id: String { "\(profile).\(serial ?? "-").\(pid)" }

    init?(_ row: [String: Any]) {
      guard let pid = Self.integer(row["pid"]), let model = row["model"] as? String,
            !model.isEmpty, model.count <= 100 else { return nil }
      self.pid = pid
      self.model = model
      let label = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      name = label.isEmpty ? model : String(label.prefix(96))
      serial = normalizedSerial(row["serial"] as? String)
      grouped = (Self.integer(row["gid"]) ?? 0) != 0
      fixed = Self.integer(row["lineout"]) == 2
    }

    static func integer(_ value: Any?) -> Int64? {
      if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { return Int64(number.stringValue) }
      return (value as? String).flatMap(Int64.init)
    }
  }

  private final class Session {
    let socket: LocalSocket
    var pending = Data()

    init(host: String, port: UInt16) throws {
      socket = try LocalSocket.connect(to: host, port: port, until: LocalSocket.now + 1.4)
    }

    convenience init(_ device: ReceiverDevice) throws {
      guard device.profile == profile, let url = device.descriptionURL, url.scheme == "heos", url.host == device.host,
            url.lastPathComponent == device.id, let port = url.port.flatMap(UInt16.init(exactly:)), port > 0 else { throw notFound }
      try self.init(host: device.host, port: port)
    }

    func localPlayers(host: String, serial: String?) throws -> (players: [Player], reportedCount: Int) {
      let response = try request("get_players")
      guard let rows = response.payload as? [[String: Any]], rows.count <= 256 else { throw invalidReply }
      let ids = rows.compactMap { Player.integer($0["pid"]) }
      let byPID = Dictionary(grouping: ids, by: { $0 })
      let verifiedSerial = normalizedSerial(serial)
      let local = rows.filter { row in
        if let address = row["ip"] as? String, !address.isEmpty { return address == host }
        return verifiedSerial != nil && normalizedSerial(row["serial"] as? String) == verifiedSerial
      }
      // A malformed or currently unusable sibling is still a zone on this chassis.
      let players = local.compactMap(Player.init).filter { byPID[$0.pid]?.count == 1 }
      return (players, local.count)
    }

    func current(_ device: ReceiverDevice) throws -> Player {
      let candidates = try localPlayers(host: device.host, serial: serialFromID(device.id)).players
      guard let match = candidates.first(where: { $0.id == device.id && $0.model == device.model }) else { throw notFound }
      return match
    }

    func controls(_ player: Player) throws -> NetworkAudioControls {
      var controls = NetworkAudioControls(temporarilyRestricted: player.fixed || player.grouped ? true : nil)
      if !player.fixed {
        let volume = try? request("get_volume", pid: player.pid).fields["level"].flatMap(Int.init)
        if let volume, (0...100).contains(volume) { controls.actions += ["quieter", "louder"] }
        let mute = try? request("get_mute", pid: player.pid).fields["state"]
        if mute == "on" || mute == "off" { controls.actions.append("mute") }
      }
      if !player.grouped {
        let state = try? request("get_play_state", pid: player.pid).fields["state"]
        if ["play", "pause", "stop"].contains(state ?? "") { controls.actions += ["play", "pause", "previous", "next"] }
      }
      try Task.checkCancellation()
      return controls
    }

    func sourceAllows(_ action: String, pid: Int64) throws -> Bool {
      // The source may change on the physical receiver while the remote is open.
      // For other services or an idle queue, the player's command reply decides.
      let reply = try request("get_now_playing_media", pid: pid)
      guard let payload = reply.payload else { return true }
      guard let media = payload as? [String: Any] else { throw invalidReply }
      let source = (media["sid"] as? NSNumber)?.intValue ?? (media["sid"] as? String).flatMap(Int.init)
      if source == 1027 { return false } // Physical inputs support Play and Stop.
      guard media["type"] as? String == "station" else { return true }
      switch source {
      case 3, 7, 8: return false // TuneIn, iHeartRadio and SiriusXM
      case 1, 2, 5, 6: return action != "previous" // Pandora, Rhapsody, Deezer and Napster
      default: return true
      }
    }

    struct Reply {
      let fields: [String: String]
      let payload: Any?
    }

    func request(_ endpoint: String, pid: Int64? = nil, arguments: String = "") throws -> Reply {
      try Task.checkCancellation()
      let command = "player/" + endpoint
      let query = pid.map { "?pid=\($0)" + arguments } ?? ""
      let end = LocalSocket.now + 1.8
      try socket.write(Data(("heos://" + command + query + "\r\n").utf8), until: end)
      for _ in 0..<64 {
        let line = try readLine(until: end)
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let header = json["heos"] as? [String: Any], let received = header["command"] as? String else { throw invalidReply }
        guard received == command else { continue }
        let message = header["message"] as? String ?? ""
        if message.lowercased() == "command under process" { continue }
        guard header["result"] as? String == "success" else { throw RemoteError("HEOS declined this command for the selected player or source.") }
        var fields: [String: String] = [:]
        for field in message.components(separatedBy: "&") {
          let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
          if pair.count == 2 { fields[String(pair[0])] = String(pair[1]).removingPercentEncoding }
        }
        if let pid, fields["pid"].flatMap(Int64.init) != pid { throw invalidReply }
        return Reply(fields: fields, payload: json["payload"])
      }
      throw invalidReply
    }

    private func readLine(until end: TimeInterval) throws -> Data {
      var block = [UInt8](repeating: 0, count: 4096)
      while pending.count <= 131072 {
        try Task.checkCancellation()
        if let newline = pending.firstIndex(of: 10) {
          let line = Data(pending[..<newline])
          pending.removeSubrange(...newline)
          return line
        }
        guard socket.ready(POLLIN, until: end) else { throw invalidReply }
        let n = recv(socket.fd, &block, block.count, 0)
        if n < 0 && [EINTR, EAGAIN].contains(errno) { continue }
        guard n > 0 else { throw invalidReply }
        pending.append(contentsOf: block.prefix(n))
      }
      throw invalidReply
    }
  }
}
