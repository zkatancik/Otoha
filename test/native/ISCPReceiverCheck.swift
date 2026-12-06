import Foundation

@MainActor func verifyISCPFixture(host: String, port: UInt16) async throws {
  let device = try await ISCPReceiver.identify(host: host, port: port)
  guard let controls = device.networkControls else { fatalError("Missing main-zone capabilities") }
  if !["Fixture-Modern", "Fixture-Legacy"].contains(device.model) {
    // The fixture independently derives the expected writes from the original
    // main-zone selectors, volume range and manufacturer command tables.
    let suite = "Otoha.ISCPReplay." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let remote = Remote(defaults: defaults, discover: { [device] })
    _ = try await remote.locateDevices(waitForAccess: {})
    try await remote.linkDevice(device.id)
    if CommandLine.arguments.dropFirst(4).first == "--feedback" {
      for token in CommandLine.arguments.dropFirst(5) {
        let action = token.hasPrefix("mute") ? "mute" : token.hasPrefix("up") ? "louder" : "quieter"
        let sent = await remote.send(action)
        precondition(sent == token.hasSuffix("+"), "\(device.model) unexpectedly reported \(sent) for \(token)")
      }
      return
    }
    for _ in 0..<2 {
      let sent = await remote.pressPower(for: device.id)
      precondition(sent, "\(device.model) failed to toggle main-zone power")
    }
    let muted = await remote.send("mute")
    precondition(muted, "\(device.model) failed to mute")
    for source in controls.sources {
      let selected = await remote.send("source", source.id)
      precondition(selected, "\(device.model) could not select \(source.id)")
      for action in ["louder", "quieter"] {
        let sent = await remote.send(action)
        precondition(sent == controls.actions.contains(action), "\(device.model) / \(source.id) / \(action)")
      }
    }
    let invalidSources = CommandLine.arguments.dropFirst(4)
    for source in invalidSources {
      let selected = await remote.send("source", source)
      precondition(!selected, "\(device.model) accepted unsupported main-zone selector \(source)")
    }
    print(["NRI", device.model, controls.sources.map(\.id).joined(separator: ","), String(invalidSources.count)].joined(separator: "\t"))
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
  if !legacy {
    try await ISCPReceiver.send("source", value: "10", to: stored)
    do {
      try await ISCPReceiver.send("source", value: "2B", to: stored)
      fatalError("A status notice for the previous input cannot confirm a source change.")
    } catch is RemoteError {}
    try await ISCPReceiver.send("louder", value: nil, to: stored)  // Upper endpoint in the fine-step form.
    for invalid in ["C90", "FF0", "FF", "C9", "N/A"] {
      do {
        try await ISCPReceiver.send("louder", value: nil, to: stored)
        fatalError("Invalid master volume \(invalid) confirmed a rocker press.")
      } catch is RemoteError {}
    }
  }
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
