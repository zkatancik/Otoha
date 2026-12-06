import Foundation

enum InfraredExpansionCheck {
  @MainActor static func run(_ args: ArraySlice<String>) async throws {
    let args = Array(args)
    let host = args[0]
    var learners: [LocalBlaster.Kind: (LocalBlaster, Data)] = [:]
    for (index, kind) in [LocalBlaster.Kind.irkit, .remo].enumerated() {
      let device = LocalBlaster(id: kind.rawValue + ":room", label: "Test blaster", kind: kind, host: host, port: UInt16(args[index + 1])!)
      let captured = try await DirectInfrared.learnSignal(device) {}
      precondition(DirectInfrared.validLearnedSignal(captured, for: kind))
      precondition(!DirectInfrared.validLearnedSignal(captured, for: .broadlink))
      try await DirectInfrared.sendLearned(captured, through: device)
      learners[kind] = (device, captured)
    }
    let (blaster, captured) = learners[.irkit]!
    let handset = IRHandset(blaster: blaster, signals: ["louder": captured, "quieter": captured, "mute": captured])
    let device = try handset.device(named: " Vintage amp ")
    precondition(device.name == "Vintage amp" && device.profile == IRHandset.profile && handset.actions == IRHandset.required)
    let persisted = try JSONDecoder().decode(ReceiverDevice.self, from: JSONEncoder().encode(device))
    precondition(persisted.handset == handset && !IRHandset(blaster: blaster, signals: ["mute": captured]).valid)
    try await handset.send("quieter", through: blaster)
    for (action, target) in [("mute", learners[.remo]!.0), ("wake", blaster)] {
      do { try await handset.send(action, through: target); fatalError("Invalid target or button") } catch is RemoteError {}
    }

    for port in args[3...4] {
      let device = LocalBlaster(id: "esp:test", label: "ESPHome IR", kind: .esphome, host: host, port: UInt16(port)!)
      try await DirectInfrared.operate(device, send: false)
      try await DirectInfrared.operate(device, send: true)
      precondition(!device.canLearnPowerOn)
    }

    let gcPort = UInt16(args[5])!
    for (model, uuid, module) in [
      ("GC-100-06", "GC100_000C1E0AF4E1_GlobalCache", 2),
      ("GC-100-12", "GC100_000C1E0AF4E1_GlobalCache", 4),
      ("IR3", "GlobalCache_000C1E0AF4E1", 1), ("IR", "GlobalCache_000C1E0AF4E1", 1)
    ] {
      let beacon = Data("AMXB<-UUID=\(uuid)><-Make=GlobalCache><-Model=\(model)>".utf8)
      let discovered = DirectInfrared.beacon(Datagram(host: host, port: 9131, bytes: beacon))!
      precondition(discovered.irModule == module && discovered.canLearnPowerOn == (module == 1))
      let fixture = LocalBlaster(id: discovered.id, label: discovered.label, kind: .itach, host: host, port: gcPort, irModule: module)
      if model == "IR3" {
        let captured = try await DirectInfrared.learnSignal(fixture) {}
        try await DirectInfrared.sendLearned(captured, through: fixture)
      } else { try await DirectInfrared.operate(fixture, send: true) }
    }
    // Link an infrared-only stereo, reopen it on another Remote instance and issue an
    // app / Control Center command without any network receiver discovery.
    let rm = LocalBlaster(id: "rm-001122334455", label: "BroadLink RM mini 3", kind: .broadlink,
                          host: host, port: UInt16(args[6])!, type: 0x2737, mac: [0,17,34,51,68,85])
    let perKey = Dictionary(uniqueKeysWithValues: zip(IRHandset.required, [UInt8(0x11),0x12,0x13]).map { key, first in
      (key, Data([0x26,0,4,0,first,4,5,6]))
    })
    let irOnly = try IRHandset(blaster: rm, signals: perKey).device(named: "Phono amp")
    let suite = "Otoha.IR.fixture." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!, controls = UserDefaults(suiteName: suite + ".cc")!
    defer { prefs.removePersistentDomain(forName: suite); controls.removePersistentDomain(forName: suite + ".cc") }
    let remote = Remote(defaults: prefs, controlDefaults: controls, discover: { [] })
    try await remote.linkHandset(irOnly)
    precondition(remote.receiver?.online == true && !remote.canWake && remote.receiver?.infrared == nil)
    let louder = await remote.send("louder")
    precondition(louder)
    let reopened = Remote(defaults: prefs, controlDefaults: controls, discover: { [] })
    await reopened.refresh()
    precondition(reopened.receiver?.device.id == irOnly.id && reopened.receiver?.online == true)
    try await StereoVolumeCommand.down.send(using: controls, steps: .three, discover: { fatalError("Infrared uses its linked blaster.") })
    try await StereoVolumeCommand.mute.send(using: controls, discover: { [] })

    do {
      try await StereoPowerCommand.toggle.send(using: controls, discover: { fatalError("Infrared uses its linked blaster.") })
      fatalError("An infrared handset without a learned power key must reject power.")
    } catch is RemoteError {}

    // Migrate an installation that already has a network receiver and learned remotes.
    let network = ReceiverDevice(id: "uuid:living-room", host: host, model: "HK 3770", name: "Living room", profile: "stereo")
    let secondIR = try handset.device(named: "Bedroom")
    prefs.removeObject(forKey: Remote.devicesKey)
    LinkedStereo.share(network, with: prefs)
    prefs.set(try JSONEncoder().encode([irOnly, irOnly, secondIR]), forKey: "infraredHandsets.v1")
    prefs.set(network.id, forKey: "pendingInfraredOffer.v1")
    let library = Remote(defaults: prefs, controlDefaults: controls, discover: { [] })
    precondition(library.receiver == nil && library.savedDevices.map(\.id) == [network.id, irOnly.id, secondIR.id])
    precondition(LinkedStereo.device(in: controls) == network)
    library.openDevice(network.id)
    precondition(library.hasPendingInfraredOffer)
    library.showDevices()
    library.openDevice(irOnly.id)
    precondition(library.receiver?.actions == IRHandset.required && LinkedStereo.device(in: controls) == irOnly)
    library.rename(irOnly, to: "Studio")
    try library.removeDevice(irOnly.id)
    precondition(library.receiver == nil && LinkedStereo.device(in: controls) == nil)
    precondition(library.displayName(for: irOnly) == irOnly.defaultDisplayName)
    try library.removeDevice(secondIR.id)
    precondition(library.receiver?.device == network && LinkedStereo.device(in: controls) == network)
    let single = Remote(defaults: prefs, controlDefaults: controls)
    precondition(single.savedDevices == [network] && single.receiver?.device == network && single.hasPendingInfraredOffer)
    try single.removeDevice(network.id)
    let empty = Remote(defaults: prefs, controlDefaults: controls)
    precondition(empty.savedDevices.isEmpty && empty.receiver == nil && LinkedStereo.device(in: controls) == nil)

    let malicious = Data("sendir,1:1,1,38000,1,1,32,12\rset_IR,1:1,SENSOR".utf8)
    precondition(!DirectInfrared.validLearnedSignal(malicious, for: .itach))
    precondition(!DirectInfrared.validLearnedSignal(Data(#"{"format":"raw","freq":38,"data":[1,-1,3]}"#.utf8), for: .irkit))
  }
}
