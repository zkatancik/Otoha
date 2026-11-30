import Foundation

enum StereoVolumeCommand: String, CaseIterable, Sendable {
  case up, down, mute

  func send(using defaults: UserDefaults?,
            discover: () async throws -> [HKDevice] = HarmanNetwork.discover) async throws {
    guard let saved = LinkedStereo.device(in: defaults) else {
      throw RemoteError("Open Otoha Remote and link your stereo first.")
    }
    guard let profile = HarmanCatalog.shared.profiles[saved.profile] else {
      throw RemoteError("Open Otoha Remote and reconnect your stereo.", diagnosticCode: "catalog.profileMissing")
    }
    let key: String?
    switch self {
    case .up: key = profile.keys["louder"]
    case .down: key = profile.keys["quieter"]
    case .mute: key = profile.keys["mute"] ?? profile.keys["mute-on"]
    }
    guard let key else {
      throw RemoteError("Use Open Volume to set the level on your " + saved.model + ".")
    }

    // A saved IP can belong to a different receiver after a network change.
    let target: HKDevice?
    if let device = await HarmanNetwork.identifyAtSavedAddress(saved) {
      target = device
    } else {
      try Task.checkCancellation()
      target = try await discover().first { $0.id == saved.id && $0.model == saved.model }
    }
    guard let target, target.profile == saved.profile, await HarmanNetwork.online(target) else {
      throw RemoteError("Check that your stereo is on and your iPhone is on its Wi-Fi.")
    }
    try Task.checkCancellation()
    guard LinkedStereo.device(in: defaults)?.id == saved.id else {
      throw RemoteError("The linked stereo changed. Tap the control again.")
    }
    _ = try await HarmanNetwork.transmit(target, packets: [profile.packet(key)])
  }
}
