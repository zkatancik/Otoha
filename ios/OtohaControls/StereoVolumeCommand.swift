import Foundation

enum VolumeSteps: Int, CaseIterable, Sendable {
  case one = 1, three = 3, five = 5
}

// Order presses across widgets, including read-then-write power and volume commands.
@MainActor enum StereoControlQueue {
  private static var last: Task<Void, Error>?

  static func run(_ operation: @escaping @MainActor () async throws -> Void) async throws {
    let previous = last
    let next = Task {
      _ = await previous?.result
      try Task.checkCancellation()
      try await operation()
    }
    last = next
    try await withTaskCancellationHandler { try await next.value } onCancel: { next.cancel() }
  }
}

enum StereoVolumeCommand: String, CaseIterable, Sendable {
  case up, down, mute

  func send(using defaults: UserDefaults?, steps: VolumeSteps = .one,
            expectedDeviceID: String? = nil,
            discover: @escaping () async throws -> [ReceiverDevice] = ReceiverNetwork.discover) async throws {
    let link = try StereoControlTarget(using: defaults, expectedDeviceID: expectedDeviceID)
    try await StereoControlQueue.run {
      try link.checkSelection()
      let sendStep = try await prepare(for: link, discover: discover)
      for index in 0..<(self == .mute ? 1 : steps.rawValue) {
        // Match the held rocker's fastest cadence and send the first step immediately.
        if index > 0 { try await Task.sleep(for: .milliseconds(190)) }
        try link.checkSelection()
        try await sendStep()
      }
    }
  }

  private func prepare(for link: StereoControlTarget,
                       discover: @escaping () async throws -> [ReceiverDevice]) async throws -> () async throws -> Void {
    let saved = link.device
    let action: String
    switch self {
    case .up: action = "louder"
    case .down: action = "quieter"
    case .mute: action = "mute"
    }
    if saved.profile == IRHandset.profile, let handset = saved.handset {
      let blaster = try await handset.resolve()
      return { try await handset.send(action, through: blaster) }
    }
    let target = try await link.resolve(discover: discover)
    if let api = NetworkAudioAPI(rawValue: target.profile) {
      return { try await api.send(action, value: nil, to: target) }
    }
    guard let profile = HarmanCatalog.shared.profiles[target.profile] else {
      throw RemoteError("Open Otoha Remote and reconnect your stereo.", diagnosticCode: "catalog.profileMissing")
    }
    guard let key = profile.keys[action] ?? (self == .mute ? profile.keys["mute-on"] : nil) else {
      throw RemoteError("Use Open Volume to set the level on your " + target.model + ".")
    }
    let packet = profile.packet(key)
    return { try await ReceiverNetwork.transmit(target, packets: [packet]) }
  }
}

struct StereoControlTarget {
  let device: ReceiverDevice
  let defaults: UserDefaults?

  init(using defaults: UserDefaults?, expectedDeviceID: String? = nil) throws {
    guard let device = LinkedStereo.device(in: defaults) else {
      throw RemoteError("Open Otoha Remote and choose a stereo to control.")
    }
    guard expectedDeviceID == nil || expectedDeviceID == device.id else {
      throw RemoteError("The linked stereo changed. Open Otoha Remote to check your selection.")
    }
    self.device = device
    self.defaults = defaults
  }

  func checkSelection() throws {
    try Task.checkCancellation()
    guard LinkedStereo.device(in: defaults) == device else {
      throw RemoteError("The linked stereo changed. Tap the control again.")
    }
  }

  func resolve(discover: @escaping () async throws -> [ReceiverDevice]) async throws -> ReceiverDevice {
    let saved = device
    // The app owns the selection. Keep a recovered endpoint as a hint for that link
    // and verify its identity on every tap, including after another address change.
    let key = "controlCenter.relocatedAddress." + saved.id
    let original = saved.descriptionURL?.absoluteString ?? saved.host
    var lastAddress = saved
    if let hint = defaults?.dictionary(forKey: key)?[original] as? String,
       let url = URL(string: hint), let host = url.host {
      lastAddress.host = host
      lastAddress.descriptionURL = url
      if let target = await ReceiverNetwork.identifyAtSavedAddress(lastAddress) { return target }
      try Task.checkCancellation()
      defaults?.removeObject(forKey: key)
    }
    if let target = await ReceiverNetwork.identifyAtSavedAddress(saved) { return target }
    try Task.checkCancellation()

    let retryAddress = lastAddress.descriptionURL == nil ? nil : lastAddress
    let target = try await withThrowingTaskGroup(of: ReceiverDevice?.self) { group in
      group.addTask {
        // Avoid starting a LAN-wide scan if the saved endpoint recovers promptly.
        if retryAddress != nil { try await Task.sleep(for: .milliseconds(350)) }
        return try await discover().first { $0.matchesLink(saved) }
      }
      if let retryAddress {
        group.addTask {
          try await Task.sleep(for: .milliseconds(150))
          return await ReceiverNetwork.identifyAtSavedAddress(retryAddress)
        }
      }
      defer { group.cancelAll() }
      var searchError: Error?
      while let result = await group.nextResult() {
        try Task.checkCancellation()
        switch result {
        case .success(let target?):
          return target
        case .success(nil): break
        case .failure(let error): searchError = error
        }
      }
      if let searchError { throw searchError }
      throw RemoteError("Check that your stereo is on and your iPhone is on its Wi-Fi.")
    }
    if target.profile == saved.profile, let url = target.descriptionURL, url != saved.descriptionURL {
      defaults?.set([original: url.absoluteString], forKey: key)
    }
    return target
  }
}
