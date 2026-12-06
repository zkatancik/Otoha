import Foundation

@MainActor func checkReceiverRouting(_ url: URL) async throws {
  let base = url.deletingLastPathComponent()
  let suite = "Otoha.ReceiverRouting." + UUID().uuidString
  let app = UserDefaults(suiteName: suite)!
  let shared = UserDefaults(suiteName: suite + ".controls")!
  defer {
    app.removePersistentDomain(forName: suite)
    shared.removePersistentDomain(forName: suite + ".controls")
  }
  // This is the link a previous build could save from the TX-8270's renderer.
  let old = try await UPnPPlayer.identify(url)
  app.set(try JSONEncoder().encode([old]), forKey: Remote.devicesKey)
  app.set([old.id: "Living room"], forKey: "stereoNames.v1")
  var speakers = SpeakerPair(device: old)
  speakers.model = "Bookshelf"
  app.set(try JSONEncoder().encode([old.id: speakers]), forKey: "speakerPairs.v1")
  RemoteArrangement(modules: [.volume], inputs: []).save(old.id, defaults: app)
  LinkedStereo.share(old, with: shared)
  func fixture(_ path: String) async throws -> String {
    let bytes = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent(path)))
    return String(decoding: bytes, as: UTF8.self)
  }

  // A Control Center tile may be the first process started after an update.
  try await StereoVolumeCommand.up.send(using: shared, discover: { [] })
  let levels = try await fixture("levels")
  precondition(levels == "21,60", "TV amplifier,renderer levels after one tap: \(levels)")
  let remote = Remote(defaults: app, controlDefaults: shared, discover: { [] })
  await remote.refresh()
  guard let linked = remote.receiver?.device else { fatalError("Lost the existing stereo") }
  precondition(linked.profile == "eiscp" && linked.model == "TX-8270")
  precondition(remote.savedDevices.count == 1 && remote.displayName(for: linked) == "Living room")
  precondition(LinkedStereo.device(in: shared)?.id == linked.id)
  precondition(remote.speakerPair(for: linked) == speakers)
  precondition(RemoteArrangement.load(linked.id, receiver: remote.receiver!, defaults: app)?.modules == [.volume])
  let onTV = await remote.send("quieter")
  let onNetwork = await remote.send("source", "2B")
  let louder = await remote.send("louder")
  let toTV = await remote.send("source", "20")
  precondition(onTV && onNetwork && louder && toTV)
  try await StereoVolumeCommand.down.send(using: shared, discover: { [] })
  let finalLevels = try await fixture("levels")
  precondition(finalLevels == "20,60")
  let direct = try await ReceiverNetwork.find(at: url.host!)
  precondition(direct.map(\.id) == [linked.id], "IP lookup must find the amplifier")
  let found = try await remote.locateDevices(at: url.absoluteString, waitForAccess: {})
  precondition(found.map(\.id) == [linked.id])
  try await remote.linkDevice(linked.id)
  // A user may find the receiver by plain IP before ever opening the old room.
  let other = ReceiverDevice(id: "other", host: old.host, model: "HK 3770", name: "Other", profile: "stereo")
  app.set(try JSONEncoder().encode([old, other]), forKey: Remote.devicesKey)
  let repaired = Remote(defaults: app, discover: { [] })
  _ = try await repaired.locateDevices(at: url.host!, waitForAccess: {})
  try await repaired.linkDevice(linked.id)
  precondition(Set(repaired.savedDevices.map(\.id)) == [linked.id, other.id])
  let advertised = ReceiverNetwork.preferredDevices([old] + direct + found)
  precondition(advertised.count == 1 && advertised[0].matchesLink(old))
  var relocated = old
  relocated.descriptionURL = base.appendingPathComponent("retired-address")
  LinkedStereo.share(relocated, with: shared)
  try await StereoVolumeCommand.up.send(using: shared, discover: { advertised })
  _ = try await fixture("native-mismatch")
  let wrongModel = await ReceiverNetwork.identifyAtSavedAddress(old)
  precondition(wrongModel == nil, "A different native model must not inherit the renderer link")
  _ = try await fixture("replace-renderer")
  let replaced = await ReceiverNetwork.identifyAtSavedAddress(old)
  precondition(replaced == nil, "A new renderer UDN at the old address cannot upgrade an old link")
  _ = try await fixture("unlisted-renderer")
  let separate = try await UPnPPlayer.identify(url)
  let cohosted = try await ReceiverNetwork.find(at: url.absoluteString)
  precondition(Set(ReceiverNetwork.preferredDevices(cohosted).map(\.id)) == [separate.id, linked.id])
  let restored = await ReceiverNetwork.identifyAtSavedAddress(separate)
  precondition(restored?.id == separate.id && restored?.profile == "upnp")
  _ = try await fixture("native-offline")
  let fallback = try? await ReceiverNetwork.find(at: url.absoluteString)
  precondition(fallback?.isEmpty != false, "A known TX-8270 with unavailable amplifier control must not appear as a volume-capable receiver")
}
