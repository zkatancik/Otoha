import Foundation

enum SoundTouchCheck {
  @MainActor static func run(_ url: URL) async throws {
    let suite = "Otoha.SoundTouch." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let shared = UserDefaults(suiteName: suite + ".controls")!
    defer {
      defaults.removePersistentDomain(forName: suite)
      shared.removePersistentDomain(forName: suite + ".controls")
    }
    let remote = Remote(defaults: defaults, controlDefaults: shared, discover: { [] })
    let results = try await remote.locateDevices(at: "\(url.host!):\(url.port!)")
    precondition(results.count == 1)
    let player = results[0]
    precondition(player.id == "soundTouch.001122334455" && player.model == "Lifestyle 650" && player.name == "Kitchen")
    try await remote.linkDevice(player.id)
    precondition(remote.receiver?.online == true)
    precondition(remote.receiver?.sources.map(\.id) == ["AUX:AUX", "BLUETOOTH:", "PRODUCT:TV"])
    for action in ["louder", "standby", "standby", "wake", "wake"] {
      let sent = await remote.send(action)
      precondition(sent)
    }
    // Absolute adjustments must read the level written by the previous step,
    // including when another tile invocation is already in flight.
    async let threeSteps: Void = StereoVolumeCommand.down.send(using: shared, steps: .three, discover: { [] })
    async let oneStep: Void = StereoVolumeCommand.down.send(using: shared, discover: { [] })
    _ = try await (threeSteps, oneStep)
    try await StereoVolumeCommand.mute.send(using: shared, discover: { [] })
    let selected = await remote.send("source", "AUX:AUX")
    precondition(selected)
    let television = await remote.send("source", "PRODUCT:TV")
    precondition(television)
    let tvVolume = await remote.send("louder")
    precondition(tvVolume)
    let disabled = await remote.send("source", "PRODUCT:HDMI_1")
    precondition(!disabled)
    let rejected = await remote.send("source", "BLUETOOTH:")
    precondition(!rejected && remote.receiver?.lastSource == "PRODUCT:TV")
    let base = url.deletingLastPathComponent()
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/ignore-volume")))
    let ignored = await remote.send("louder")
    precondition(!ignored, "An acknowledged volume write left the TV target unchanged")
    let ignoredMute = await remote.send("mute")
    precondition(!ignoredMute, "Both MUTE key messages were acknowledged but mute did not change")
    do {
      try await StereoVolumeCommand.down.send(using: shared, discover: { [] })
      fatalError("Control Center accepted an unchanged TV volume")
    } catch let error as RemoteError {
      precondition(error.diagnosticCode.map(String.init(describing:)) == "soundtouch.unconfirmedVolume")
    }
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/lag-volume")))
    let recovered = await remote.send("quieter")
    precondition(recovered, "The TV volume target advanced on the second read")
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/wrong-state-id")))
    let limited = try await SoundTouchPlayer.identify(url)
    precondition(limited.networkControls?.actions.contains("wake") == false)
    precondition(limited.networkControls?.actions.contains("louder") == true)
    do {
      try await SoundTouchPlayer.send("standby", value: nil, to: player)
      fatalError("Accepted another player’s power state")
    } catch is RemoteError {}
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/replaced")))
    do {
      try await StereoVolumeCommand.up.send(using: shared, discover: { [] })
      fatalError("Accepted a reassigned address")
    } catch is RemoteError {}
  }
}
