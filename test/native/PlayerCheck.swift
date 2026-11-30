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
  if !bluos {
    let reportingOnly = try? await UPnPPlayer.identify(url.deletingLastPathComponent().appendingPathComponent("server"))
    precondition(reportingOnly == nil)
    let foreign = try? await UPnPPlayer.identify(url.deletingLastPathComponent().appendingPathComponent("foreign"))
    precondition(foreign == nil)
  }
  _ = try await LocalHTTP.fetch(URLRequest(url: url.deletingLastPathComponent().appendingPathComponent("replace")))
  let replacement = await ReceiverNetwork.identifyAtSavedAddress(player)
  precondition(replacement == nil)
}
