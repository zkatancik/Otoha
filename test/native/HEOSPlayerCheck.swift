import Foundation

@MainActor func verifyHEOSFixture(host: String, port: UInt16) async throws {
  let players = try await HEOSPlayer.players(host: host, port: port).devices
  precondition(Set(players.map(\.name)) == ["Listening room", "Line out"])
  let stereo = players.first { $0.name == "Listening room" }!
  let fixed = players.first { $0.name == "Line out" }!
  precondition(stereo.id == "heos.DRIVE001.-42" && fixed.id == "heos.DRIVE001.18")
  precondition(Set(fixed.networkControls!.actions) == ["play", "pause", "previous", "next"])
  do {
    _ = try await HEOSPlayer.identify(host: host, port: port)
    fatalError("An ambiguous chassis must not select a zone implicitly.")
  } catch is RemoteError {}
  let withSerial = try await HEOSPlayer.players(host: host, port: port, serial: "OTHERANCHOR").devices
  precondition(withSerial.contains { $0.id == "heos.OTHERANCHOR.7" })
  let restored = try await HEOSPlayer.identify(host: host, port: port, id: stereo.id)
  precondition(restored == stereo)
  let online = await HEOSPlayer.online(stereo)
  precondition(online)
  for _ in 0..<2 {
    do {
      try await HEOSPlayer.send("next", value: nil, to: fixed)
      fatalError("An invalid or wrong-room media response permitted a skip")
    } catch is RemoteError {}
  }
  // The other local zone is a Deezer radio station, which supports Next and lacks Previous.
  do {
    try await HEOSPlayer.send("previous", value: nil, to: fixed)
    fatalError("A station received an unsupported previous-track command")
  } catch is RemoteError {}
  try await HEOSPlayer.send("next", value: nil, to: fixed)
  let suite = "Otoha.HEOS." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let remote = Remote(defaults: defaults, controlDefaults: defaults, discover: { players })
  _ = try await remote.locateDevices(waitForAccess: {})
  try await remote.linkDevice(stereo.id)
  for action in ["louder", "quieter", "mute", "play", "pause", "next", "previous"] {
    let sent = await remote.send(action)
    precondition(sent)
  }
  // The user changed from a queue track to a physical input after pairing.
  try await StereoVolumeCommand.up.send(using: defaults, discover: { players })
  for action in ["pause", "previous", "next"] {
    let sent = await remote.send(action)
    precondition(!sent, "HEOS input source 1027 cannot \(action)")
  }
  try await HEOSPlayer.send("play", value: nil, to: stereo)
  do {
    // The fixture added this player to a group immediately after the preceding write.
    try await HEOSPlayer.send("play", value: nil, to: stereo)
    fatalError("Group changes must be checked before playback commands.")
  } catch is RemoteError {}
  do {
    try await HEOSPlayer.send("louder", value: nil, to: fixed)
    fatalError("Fixed-output players must use the downstream amplifier.")
  } catch is RemoteError {}
  do {
    // A wrong-player acknowledgement for a valid write must fail without replay.
    try await HEOSPlayer.send("mute", value: nil, to: stereo)
    fatalError("The acknowledged PID must match.")
  } catch is RemoteError {}
  let stale = ReceiverDevice(id: "heos.DRIVE001.99", host: host, model: stereo.model,
                             name: stereo.name, profile: stereo.profile,
                             descriptionURL: URL(string: "heos://\(host):\(port)/heos.DRIVE001.99"),
                             networkControls: stereo.networkControls)
  do {
    try await HEOSPlayer.send("louder", value: nil, to: stale)
    fatalError("Missing players must not receive commands.")
  } catch is RemoteError {}
  let chassis = URL(string: ProcessInfo.processInfo.environment["OTOHA_FIXTURE_HEOS_DESCRIPTOR"]!)!
  let one = try await ReceiverNetwork.find(at: chassis.appendingPathComponent("one-usable").absoluteString)
  precondition(one.map(\.id) == [stereo.id] && one[0].rendererLink == nil,
               "A second local PID must prevent automatic room selection even when it has no controls")
  do {
    _ = try await HEOSPlayer.identify(host: host, port: port)
    fatalError("An unusable sibling does not make the chassis unambiguous.")
  } catch is RemoteError {}
  let none = try await ReceiverNetwork.find(at: chassis.appendingPathComponent("none-usable").absoluteString)
  precondition(none.isEmpty, "A confirmed HEOS chassis with no usable zones must not fall back to its shared renderer")
  let single = try await ReceiverNetwork.find(at: chassis.appendingPathComponent("single").absoluteString)
  precondition(single.map(\.id) == [stereo.id] && single[0].rendererLink?.id == "upnp.uuid:drive")
  let offline = try? await ReceiverNetwork.find(at: chassis.appendingPathComponent("offline").absoluteString)
  precondition(offline?.isEmpty != false, "An unavailable HEOS CLI cannot expose its shared renderer as a room")
}
