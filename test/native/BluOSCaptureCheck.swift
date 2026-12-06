import Foundation

@MainActor func verifyBluOSCapture(_ args: [String]) async throws {
  let suite = "Otoha.BluOSCapture." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let remote = Remote(defaults: defaults, controlDefaults: defaults, discover: { [] })
  let found = try await remote.locateDevices(at: args[2], waitForAccess: {})
  precondition(found.count == 1 && found[0].profile == "bluos", "Setup did not find the captured BluOS player")
  try await remote.linkDevice(found[0].id)
  guard let state = remote.receiver, state.online, LinkedStereo.device(in: defaults) == state.device else {
    fatalError("The linked player was not ready to control")
  }
  if args.count == 5 {
    let accepted = await remote.send(args[3])
    precondition(accepted == (args[4] == "accepted"), "Unexpected confirmation for \(state.device.model) / \(args[3])")
  }
  print(String(decoding: try JSONEncoder().encode(state.device), as: UTF8.self))
}
