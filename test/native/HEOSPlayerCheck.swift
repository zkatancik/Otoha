import Foundation

func verifyHEOSFixture(host: String, port: UInt16) async throws {
  let players = try await HEOSPlayer.players(host: host, port: port)
  precondition(Set(players.map(\.name)) == ["Listening room", "Line out"])
  let stereo = players.first { $0.name == "Listening room" }!
  let fixed = players.first { $0.name == "Line out" }!
  precondition(stereo.id == "heos.DRIVE001.-42" && fixed.id == "heos.DRIVE001.18")
  precondition(Set(fixed.networkControls!.actions) == ["play", "pause", "previous", "next"])
  do {
    _ = try await HEOSPlayer.identify(host: host, port: port)
    fatalError("An ambiguous chassis must not select a zone implicitly.")
  } catch is RemoteError {}
  let withSerial = try await HEOSPlayer.players(host: host, port: port, serial: "OTHERANCHOR")
  precondition(withSerial.contains { $0.id == "heos.OTHERANCHOR.7" })
  let restored = try await HEOSPlayer.identify(host: host, port: port, id: stereo.id)
  precondition(restored == stereo)
  let online = await HEOSPlayer.online(stereo)
  precondition(online)
  for action in ["louder", "quieter", "mute", "play", "pause", "next", "previous"] {
    try await HEOSPlayer.send(action, value: nil, to: stereo)
  }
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
}
