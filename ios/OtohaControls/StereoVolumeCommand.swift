import Foundation

enum StereoVolumeCommand: String, CaseIterable, Sendable {
  case up, down, mute

  func send(using defaults: UserDefaults?,
            discover: () async throws -> [ReceiverDevice] = ReceiverNetwork.discover) async throws {
    guard let saved = LinkedStereo.device(in: defaults) else {
      throw RemoteError("Open Otoha Remote and choose a stereo to control.")
    }
    let action: String
    switch self {
    case .up: action = "louder"
    case .down: action = "quieter"
    case .mute: action = "mute"
    }
    if saved.profile == IRHandset.profile, let handset = saved.handset {
      let blaster = try await handset.resolve()
      guard LinkedStereo.device(in: defaults) == saved else { throw RemoteError("The linked stereo changed. Tap the control again.") }
      try await handset.send(action, through: blaster)
      return
    }
    let api = NetworkAudioAPI(rawValue: saved.profile)
    let profile = HarmanCatalog.shared.profiles[saved.profile]
    let key = profile?.keys[action] ?? (self == .mute ? profile?.keys["mute-on"] : nil)
    if api == nil {
      guard profile != nil else { throw RemoteError("Open Otoha Remote and reconnect your stereo.", diagnosticCode: "catalog.profileMissing") }
      guard key != nil else { throw RemoteError("Use Open Volume to set the level on your " + saved.model + ".") }
    }
    // A saved IP can belong to a different receiver after a network change.
    let target: ReceiverDevice?
    if let device = await ReceiverNetwork.identifyAtSavedAddress(saved) {
      target = device
    } else {
      try Task.checkCancellation()
      target = try await discover().first { $0.id == saved.id && $0.model == saved.model }
    }
    guard let target, target.profile == saved.profile, await ReceiverNetwork.online(target) else {
      throw RemoteError("Check that your stereo is on and your iPhone is on its Wi-Fi.")
    }
    try Task.checkCancellation()
    guard LinkedStereo.device(in: defaults)?.id == saved.id else {
      throw RemoteError("The linked stereo changed. Tap the control again.")
    }
    if let api {
      try await api.send(action, value: nil, to: target)
    } else if let profile, let key {
      _ = try await ReceiverNetwork.transmit(target, packets: [profile.packet(key)])
    }
  }
}
