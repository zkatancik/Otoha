import Foundation

func verifyISCPFixture(host: String, port: UInt16) async throws {
  let device = try await ISCPReceiver.identify(host: host, port: port)
  guard let controls = device.networkControls else { fatalError("Missing main-zone capabilities") }
  if !["Fixture-Modern", "Fixture-Legacy"].contains(device.model) {
    // Optional local replay of a published NRI file, paired with a synthetic ECN identity.
    print("NRI\t" + device.model + "\t" + controls.sources.map(\.id).joined(separator: ","))
    return
  }
  let legacy = device.model == "Fixture-Legacy"
  precondition(device.id == "eiscp.020000000052" && device.descriptionURL?.port == Int(port))
  precondition(Set(controls.actions) == ["wake", "standby", "quieter", "louder", "mute"])
  precondition(controls.sources.map(\.id) == (legacy ? [] : ["10", "2B"]))
  if !legacy { precondition(controls.sources.first?.name == "Blu-ray & DVD") }
  let stored = try JSONDecoder().decode(ReceiverDevice.self, from: JSONEncoder().encode(device))
  let online = await NetworkAudioAPI.eiscp.online(stored)
  precondition(online && stored == device)
  for action in ["louder", "quieter", "mute", "standby", "wake"] {
    try await ISCPReceiver.send(action, value: nil, to: stored)
  }
  if !legacy { try await ISCPReceiver.send("source", value: "10", to: stored) }
  do {
    try await ISCPReceiver.send("source", value: "01", to: stored)
    fatalError("Only enabled sources in the main zone can be selected.")
  } catch is RemoteError {}
  let stale = ReceiverDevice(id: "eiscp.020000000053", host: host, model: device.model, name: device.name,
                             profile: device.profile, descriptionURL: device.descriptionURL,
                             advertised: device.advertised, networkControls: controls)
  do {
    try await ISCPReceiver.send("louder", value: nil, to: stale)
    fatalError("A receiver at a reassigned address must not receive volume commands.")
  } catch is RemoteError {}
}
