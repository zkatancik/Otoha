import Darwin
import Foundation

enum BluOSPlayer {
  static func identify(_ url: URL) async throws -> ReceiverDevice {
    let node = try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: url)))
    guard node.name == "SyncStatus", let host = url.host,
          node.attributes["initialized"] != "false",
          let mac = node.attributes["mac"], !mac.isEmpty, mac.count <= 96,
          let model = node.attributes["modelName"] ?? node.attributes["model"], !model.isEmpty, model.count <= 96,
          let level = node.attributes["volume"].flatMap(Int.init), (-1...100).contains(level) else {
      throw RemoteError("This device did not identify itself as a BluOS player.")
    }
    let name = node.attributes["name"] ?? model
    var actions = ["play", "pause", "previous", "next"]
    if level >= 0 { actions += ["louder", "quieter", "mute"] }
    // Installation players can share one chassis and MAC address across several listening rooms.
    return ReceiverDevice(id: "bluos.\(mac.uppercased()).\(url.port ?? 80)", host: host, model: model,
                          name: String(name.prefix(96)), profile: "bluos", descriptionURL: url,
                          networkControls: NetworkAudioControls(actions: actions, temporarilyRestricted: level < 0 ? true : nil),
                          artworkManufacturer: node.attributes["brand"].map { String($0.prefix(96)) },
                          artworkModelNumber: node.attributes["model"].map { String($0.prefix(96)) })
  }

  static func status(_ identity: URL) async throws -> AudioXML {
    let url = identity.deletingLastPathComponent().appendingPathComponent("Status")
    let node = try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: url)))
    guard node.name == "status", node.value("state") != nil else { throw RemoteError("Otoha couldn’t tell what’s playing. Try again.") }
    return node
  }

  static func send(_ action: String, to device: ReceiverDevice) async throws {
    guard let url = device.descriptionURL else { throw RemoteError("Reconnect the BluOS player.") }
    // /Status can be proxied to a group's primary. /SyncStatus identifies this output and its volume mode.
    let currentPlayer = try await identify(url)
    guard currentPlayer.id == device.id, currentPlayer.model == device.model else {
      throw RemoteError("The BluOS player at this address changed. Link your player again.")
    }
    guard currentPlayer.networkControls?.actions.contains(action) == true else {
      throw RemoteError("This control is unavailable with the player’s current output settings.")
    }
    let base = url.deletingLastPathComponent()
    func request(_ path: String, _ parameters: [URLQueryItem] = []) async throws -> AudioXML {
      var endpoint = base.appendingPathComponent(path)
      if !parameters.isEmpty { endpoint = endpoint.appending(queryItems: parameters) }
      try Task.checkCancellation()
      return try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: endpoint)))
    }
    let reply: AudioXML
    switch action {
    case "louder", "quieter", "mute":
      var query = [URLQueryItem(name: "tell_slaves", value: "0")]
      var requestedMute: String?
      if action == "mute" {
        let current = try await request("Volume")
        guard current.name == "volume", let mute = current.attributes["mute"], ["0","1"].contains(mute) else {
          throw RemoteError("The player did not report its mute setting.")
        }
        requestedMute = mute == "1" ? "0" : "1"
        query.append(.init(name: "mute", value: requestedMute))
      } else {
        query.append(.init(name: "db", value: action == "louder" ? "1" : "-1"))
      }
      reply = try await request("Volume", query)
      if reply.name == "volume", let level = Int(reply.text), (0...100).contains(level),
         requestedMute == nil || requestedMute == reply.attributes["mute"] { return }
    case "play", "pause":
      reply = try await request(action == "play" ? "Play" : "Pause")
      if reply.name == "state", reply.text == action || (action == "play" && reply.text == "stream") { return }
    case "previous", "next":
      let state = try await status(url)
      guard state["streamUrl"] == nil && state["streamURL"] == nil else { throw RemoteError("To skip songs, play music from your BluOS queue.") }
      reply = try await request(action == "next" ? "Skip" : "Back")
      if reply.name == "id", Int(reply.text) != nil { return }
    default: throw RemoteError("This control is unavailable on BluOS.")
    }
    throw RemoteError("The BluOS player did not confirm the command.")
  }

  static func discover() async throws -> [ReceiverDevice] {
    let urls = try await LANServiceBrowser().search(types: ["_musc._tcp.", "_musp._tcp."], path: "/SyncStatus")
    return await withTaskGroup(of: ReceiverDevice?.self) { group in
      for url in urls { group.addTask { try? await identify(url) } }
      var devices: [ReceiverDevice] = []
      for await device in group { if let device { devices.append(device) } }
      return devices
    }
  }
}

@MainActor final class LANServiceBrowser: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
  private var browsers: [NetServiceBrowser] = []
  private var services: [NetService] = []
  private var urls = Set<URL>()

  private var path = ""

  func search(types: [String], path: String) async throws -> Set<URL> {
    self.path = path
    for type in types {
      let browser = NetServiceBrowser()
      browsers.append(browser)
      browser.delegate = self
      browser.searchForServices(ofType: type, inDomain: "local.")
    }
    defer { browsers.forEach { $0.stop() }; services.forEach { $0.stop() } }
    try await Task.sleep(for: .seconds(3))
    return urls
  }

  func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
    guard services.count < 64 else { return }
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 2)
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard let port = UInt16(exactly: sender.port), port > 0 else { return }
    for data in sender.addresses ?? [] where data.count >= MemoryLayout<sockaddr_in>.size {
      let address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
      let host = dotted(address.sin_addr)
      guard address.sin_family == UInt8(AF_INET), let url = URL(string: "http://\(host):\(port)" + path),
            LocalHTTP.allowed(url, host: host) else { continue }
      urls.insert(url)
      return
    }
  }
}
