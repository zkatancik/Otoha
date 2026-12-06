import Foundation

@MainActor func verifyPlayer(_ url: URL, family: String) async throws {
  let suite = "OtohaRemoteTest." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let remote = Remote(defaults: defaults, controlDefaults: defaults, discover: { [] })
  let bluos = family.hasPrefix("bluos")
  let address = bluos ? "\(url.host!):\(url.port!)" : url.absoluteString
  let players = try await remote.locateDevices(at: address)
  let player = players[0]
  precondition(player.profile == (bluos ? "bluos" : "upnp"))
  try await remote.linkDevice(player.id)
  let keys = remote.receiver!.actions
  precondition(keys.contains("play") && !keys.contains("wake"))
  if family == "bluos-fixed" {
    precondition(!keys.contains("louder") && !keys.contains("mute"))
    let rejected = await remote.send("louder")
    precondition(!rejected)
  } else {
    for action in ["louder", "quieter", "mute"] {
      let success = await remote.send(action)
      precondition(success)
    }
    try await StereoVolumeCommand.mute.send(using: defaults, discover: { [] })
  }
  for action in ["play", "pause", "next", "previous"] {
    let success = await remote.send(action)
    precondition(success)
  }
  func select(_ mode: String) async throws {
    _ = try await LocalHTTP.fetch(URLRequest(url: url.deletingLastPathComponent().appendingPathComponent(mode)))
  }
  if family == "sonos" {
    try await select("tv")
    let tvVolume = await remote.send("louder")
    let tvSkip = await remote.send("next")
    precondition(tvVolume && !tvSkip, "TV has volume but no next track")
    try await select("fixed")
    let fixedVolume = await remote.send("quieter")
    let fixedMute = await remote.send("mute")
    let fixed = try await UPnPPlayer.identify(url)
    precondition(!fixedVolume && fixedMute && fixed.networkControls?.actions.contains("louder") == false)
    try await select("music")
    let musicSkip = await remote.send("next")
    precondition(musicSkip)
  }
  if family == "upnp" {
    try await select("fixed")
    let changed = await remote.send("quieter")
    precondition(!changed, "The renderer acknowledged a write but reported the same level")
  }
  if family == "openhome" || family == "openhome-mixed" {
    try await select("zero-limit")
    let limited = await remote.send("louder")
    let atZero = try await UPnPPlayer.identify(url)
    precondition(!limited && atZero.networkControls?.temporarilyRestricted == true)
    precondition(atZero.networkControls?.actions.contains("louder") == false)
    try await select("music")
  }
  if family == "openhome-mixed" {
    try await select("fixed")
    let fixedVolume = await remote.send("louder")
    let fixedMute = await remote.send("mute")
    let fixed = try await UPnPPlayer.identify(url)
    precondition(!fixedVolume && fixedMute && fixed.networkControls?.actions.contains("louder") == false,
                 "The source has unity gain even though the renderer reports an adjustable level")
    let reopened = Remote(defaults: defaults, controlDefaults: defaults, discover: { [] })
    await reopened.refresh()
    precondition(reopened.receiver?.actions.contains("louder") == false)
    try await select("music")
    await reopened.refresh()
    precondition(reopened.receiver?.actions.contains("louder") == true, "Restore the rocker when the source leaves unity gain")
    let musicVolume = await remote.send("louder")
    precondition(musicVolume)
  }
  if family == "bluos" {
    let base = url.deletingLastPathComponent()
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/tv")))
    let louder = await remote.send("louder")
    precondition(louder)
    try await StereoVolumeCommand.down.send(using: defaults, discover: { [] })
    let streaming = await remote.send("play")
    precondition(streaming)
    for action in ["next", "pause", "mute"] {
      let accepted = await remote.send(action)
      precondition(!accepted, "The optical input did not acknowledge \(action)")
    }
    _ = try await LocalHTTP.fetch(URLRequest(url: base.appendingPathComponent("fixture/fixed")))
    let adjustedFixed = await remote.send("louder")
    precondition(!adjustedFixed)
  }
  if !bluos {
    let reportingOnly = try? await UPnPPlayer.identify(url.deletingLastPathComponent().appendingPathComponent("server"))
    precondition(reportingOnly == nil)
    let foreign = try? await UPnPPlayer.identify(url.deletingLastPathComponent().appendingPathComponent("foreign"))
    precondition(foreign == nil)
  }
  _ = try await LocalHTTP.fetch(URLRequest(url: url.deletingLastPathComponent().appendingPathComponent("replace")))
  let replacement = await ReceiverNetwork.identifyAtSavedAddress(player)
  precondition(replacement == nil)
  let accepted = await remote.send("play")
  precondition(!accepted, "A replacement player received a playback command")
}
