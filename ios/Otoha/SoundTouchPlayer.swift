import Foundation

enum SoundTouchPlayer {
  private static let unavailable = RemoteError("This SoundTouch control is unavailable.", diagnosticCode: "soundtouch.unavailable")
  private static let unexpected = RemoteError("The SoundTouch system returned an unexpected reply.", diagnosticCode: "soundtouch.invalidResponse")

  private static func read(_ url: URL, path: String) async throws -> AudioXML {
    let endpoint = url.deletingLastPathComponent().appendingPathComponent(path)
    return try AudioXML.parse(await LocalHTTP.fetch(URLRequest(url: endpoint)))
  }

  private static func identifier(_ xml: AudioXML) -> String? {
    guard let raw = xml.attributes["deviceID"] else { return nil }
    let mac = raw.replacingOccurrences(of: ":", with: "").uppercased()
    guard mac.range(of: #"^[A-F0-9]{12}$"#, options: .regularExpression) != nil,
          mac != "000000000000", mac != "FFFFFFFFFFFF" else { return nil }
    return "soundTouch." + mac
  }

  private static func state(_ url: URL, path: String, root: String, id: String) async throws -> AudioXML {
    let reply = try await read(url, path: path)
    guard reply.name == root, identifier(reply) == id else { throw unexpected }
    return reply
  }

  private static func level(_ xml: AudioXML) -> Int? {
    guard let target = xml.value("targetvolume").flatMap(Int.init), (0...100).contains(target) else { return nil }
    return target
  }

  private static func isMuted(_ xml: AudioXML) -> Bool? {
    switch xml.value("muteenabled")?.lowercased() {
    case "true": true
    case "false": false
    default: nil
    }
  }

  static func playingSource(_ url: URL, id: String) async throws -> String {
    for path in ["now_playing", "nowPlaying"] {
      try Task.checkCancellation()
      guard let reply = try? await read(url, path: path), reply.name == "nowPlaying" else { continue }
      guard identifier(reply) == id else { throw unexpected }
      if let source = reply.attributes["source"], !source.isEmpty, source != "INVALID_SOURCE" { return source }
    }
    try Task.checkCancellation()
    throw unexpected
  }

  private struct Input {
    let kind, account, name: String
    var id: String { kind + ":" + account }
  }

  private static func inputs(_ url: URL, id: String) async throws -> [Input] {
    let reply = try await state(url, path: "sources", root: "sources", id: id)
    var seen = Set<String>()
    return reply.children.compactMap { item in
      guard item.name == "sourceItem", item.attributes["status"] == "READY",
            let kind = item.attributes["source"], ["AUX", "BLUETOOTH", "PRODUCT"].contains(kind) else { return nil }
      let account = item.attributes["sourceAccount"] ?? ""
      // Physical input IDs such as AUX, AUX3, TV and HDMI_1 are echoed in /select.
      guard account.range(of: #"^[A-Za-z0-9 ._-]{0,64}$"#, options: .regularExpression) != nil else { return nil }
      let label = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
      let fallback = kind == "BLUETOOTH" ? "Bluetooth" : (account.isEmpty ? kind : account)
      let input = Input(kind: kind, account: account, name: label.isEmpty ? fallback : String(label.prefix(96)))
      return seen.insert(input.id).inserted ? input : nil
    }
  }

  static func identify(_ url: URL) async throws -> ReceiverDevice {
    guard url.path == "/info", let host = url.host else { throw unexpected }
    let info = try await read(url, path: "info")
    guard info.name == "info", let id = identifier(info), let model = info.value("type"), model.count <= 96 else {
      throw unexpected
    }
    async let volumeReply = try? state(url, path: "volume", root: "volume", id: id)
    async let source = try? playingSource(url, id: id)
    async let listedInputs = try? inputs(url, id: id)
    var controls = NetworkAudioControls()
    if let volume = await volumeReply {
      if level(volume) != nil { controls.actions += ["quieter", "louder"] }
      if isMuted(volume) != nil { controls.actions.append("mute") }
    }
    if await source != nil { controls.actions += ["wake", "standby"] }
    controls.sources = (await listedInputs ?? []).map { ReceiverInput(id: $0.id, name: $0.name, detail: "SoundTouch input") }
    try Task.checkCancellation()
    guard !controls.actions.isEmpty || !controls.sources.isEmpty else { throw unavailable }
    return ReceiverDevice(id: id, host: host, model: model, name: String((info.value("name") ?? model).prefix(96)),
                          profile: "soundTouch", descriptionURL: url, networkControls: controls)
  }

  static func online(_ device: ReceiverDevice) async -> Bool {
    guard let url = device.descriptionURL, let info = try? await state(url, path: "info", root: "info", id: device.id) else { return false }
    return info.value("type") == device.model
  }

  private static func post(_ url: URL, path: String, body: String) async throws {
    let endpoint = url.deletingLastPathComponent().appendingPathComponent(path)
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(body.utf8)
    let reply = try AudioXML.parse(await LocalHTTP.fetch(request))
    let acknowledgement = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard reply.name == "status", acknowledgement == "/" + path || acknowledgement.uppercased() == "OK" else { throw unexpected }
  }

  private static func press(_ key: String, at url: URL) async throws {
    let release = "<key state=\"release\" sender=\"Gabbo\">\(key)</key>"
    try Task.checkCancellation()
    do {
      try await post(url, path: "key", body: "<key state=\"press\" sender=\"Gabbo\">\(key)</key>")
    } catch {
      // A lost acknowledgement can leave the receiver holding the key.
      _ = await Task { try? await post(url, path: "key", body: release) }.value
      throw error
    }
    try await Task { try await post(url, path: "key", body: release) }.value
  }

  private static func confirmVolume(_ url: URL, id: String, matches: (AudioXML) -> Bool) async throws {
    // A successful write can precede the target or mute setting becoming visible.
    if matches(try await state(url, path: "volume", root: "volume", id: id)) { return }
    try await Task.sleep(for: .milliseconds(200))
    guard matches(try await state(url, path: "volume", root: "volume", id: id)) else {
      throw RemoteError("The SoundTouch system didn’t confirm the new setting.", diagnosticCode: "soundtouch.unconfirmedVolume")
    }
  }

  static func send(_ action: String, value: String?, to device: ReceiverDevice) async throws {
    guard let url = device.descriptionURL, let controls = device.networkControls else { throw unavailable }
    guard action == "source" ? controls.sources.contains(where: { $0.id == value }) : controls.actions.contains(action) else {
      throw unavailable
    }
    switch action {
    case "wake", "standby":
      let standby = try await playingSource(url, id: device.id) == "STANDBY"
      if standby == (action == "wake") { try await press("POWER", at: url) }
    case "louder", "quieter":
      let volume = try await state(url, path: "volume", root: "volume", id: device.id)
      guard let target = level(volume) else { throw unavailable }
      let next = max(0, min(100, target + (action == "louder" ? 1 : -1)))
      if next != target {
        try Task.checkCancellation()
        try await post(url, path: "volume", body: "<volume>\(next)</volume>")
        try await confirmVolume(url, id: device.id) { level($0) == next }
      }
    case "mute":
      let volume = try await state(url, path: "volume", root: "volume", id: device.id)
      guard let muted = isMuted(volume) else { throw unavailable }
      try await press("MUTE", at: url)
      try await confirmVolume(url, id: device.id) { isMuted($0) == !muted }
    case "source":
      let available = try await inputs(url, id: device.id)
      guard let input = available.first(where: { $0.id == value }) else { throw unavailable }
      let account = input.account.isEmpty ? "" : " sourceAccount=\"\(input.account)\""
      try Task.checkCancellation()
      try await post(url, path: "select", body: "<ContentItem source=\"\(input.kind)\"\(account)></ContentItem>")
    default: throw unavailable
    }
  }
}
