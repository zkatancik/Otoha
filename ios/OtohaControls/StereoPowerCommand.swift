import Foundation

extension StereoPowerCommand {
  func send(using defaults: UserDefaults?,
            discover: @escaping () async throws -> [ReceiverDevice] = ReceiverNetwork.discover) async throws {
    let link = try StereoControlTarget(using: defaults)
    try await StereoControlQueue.run {
      try link.checkSelection()
      if let handset = link.device.handset, link.device.profile == IRHandset.profile {
        let supported = try supportedCommand(wake: handset.actions.contains("wake"), standby: handset.actions.contains("standby"))
        // The handset sees only the blaster. Start with On, then follow the last sent key.
        let lastRequest = defaults?.string(forKey: "lastPowerRequest." + link.device.id)
        let command = supported == .toggle ? (lastRequest == Self.wake.rawValue ? .standby : .wake) : supported
        let blaster = try await handset.resolve()
        try link.checkSelection()
        try await handset.send(command.rawValue, through: blaster)
        link.recordPower(command, for: link.device)
        return
      }

      let linkedBlaster = LinkedStereo.wakeBlaster(for: link.device, in: defaults)
      var target: ReceiverDevice?
      if self != .wake || linkedBlaster == nil {
        do {
          target = try await link.resolve(discover: discover)
        } catch {
          try link.checkSelection()
          // A paired emitter can wake a receiver whose network port is off.
          guard self == .toggle, linkedBlaster != nil else { throw error }
        }
      }
      if let target, let api = NetworkAudioAPI(rawValue: target.profile) {
        let actions = target.networkControls?.actions ?? []
        let supported = try supportedCommand(wake: actions.contains("wake"), standby: actions.contains("standby"))
        let command = supported == .toggle ? (try await api.powerIsOn(target) ? Self.standby : .wake) : supported
        try link.checkSelection()
        try await api.send(command.rawValue, value: nil, to: target)
      } else {
        let device = target ?? link.device
        let blaster = device.id == link.device.id ? linkedBlaster : LinkedStereo.wakeBlaster(for: device, in: defaults)
        let command = try await sendHarman(to: target, link: link, blaster: blaster)
        link.recordPower(command, for: device)
      }
    }
  }

  private func supportedCommand(wake: Bool, standby: Bool) throws -> Self {
    switch self {
    case .toggle where wake && standby: return .toggle
    case .wake where wake, .toggle where wake: return .wake
    case .standby where standby, .toggle where standby: return .standby
    default: throw RemoteError("Your linked stereo doesn’t support this power command.")
    }
  }

  private func sendHarman(to target: ReceiverDevice?, link: StereoControlTarget, blaster: LocalBlaster?) async throws -> Self {
    let device = target ?? link.device
    guard let profile = HarmanCatalog.shared.profiles[device.profile] else {
      throw RemoteError("Open Otoha Remote and reconnect your stereo.", diagnosticCode: "catalog.profileMissing")
    }
    var command = try supportedCommand(wake: blaster != nil || profile.keys["wake"] != nil,
                                       standby: profile.keys["standby"] != nil)
    if target == nil { command = .wake }
    if command == .toggle, let target {
      var online = await ReceiverNetwork.online(target)
      if !online {
        try link.checkSelection()
        try await Task.sleep(for: .milliseconds(300))
        online = await ReceiverNetwork.online(target)
      }
      // HK 3700/3770 drop the control service in standby. Other Harman models
      // can stay reachable, so the app remembers the last power key it sent.
      let lastRequest = link.defaults?.string(forKey: "lastPowerRequest." + device.id)
      command = online && (device.usesReachabilityForPower || lastRequest != Self.standby.rawValue) ? .standby : .wake
    }
    try link.checkSelection()
    if command == .wake, let blaster {
      let current = try await DirectInfrared.resolve(blaster)
      try link.checkSelection()
      guard LinkedStereo.wakeBlaster(for: device, in: link.defaults) == blaster else {
        throw RemoteError("The linked infrared blaster changed. Tap the control again.")
      }
      try await DirectInfrared.operate(current, send: true)
    } else if let target, let key = profile.keys[command.rawValue] {
      try await ReceiverNetwork.transmit(target, packets: [profile.packet(key)])
    } else {
      throw RemoteError("Couldn’t find this stereo on Wi-Fi to send the power command.")
    }
    return command
  }
}

private extension StereoControlTarget {
  func recordPower(_ command: StereoPowerCommand, for target: ReceiverDevice) {
    guard !target.usesReachabilityForPower, LinkedStereo.device(in: defaults) == device else { return }
    defaults?.set(command.rawValue, forKey: "lastPowerRequest." + target.id)
  }
}
