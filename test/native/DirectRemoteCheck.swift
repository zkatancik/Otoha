import CoreGraphics
import Foundation

@main struct DirectRemoteCheck {
  @MainActor private static func verifyVolumeSteps(device: ReceiverDevice, controls: UserDefaults, powerState: URL) async throws {
    try await StereoVolumeCommand.up.send(using: controls, steps: .five)
    try await StereoVolumeCommand.mute.send(using: controls, steps: .five)

    // Wait until the receiver got the first step, then interrupt the remaining steps.
    let firstStep = powerState.appendingPathExtension("volume")
    try Data("watch-volume".utf8).write(to: powerState, options: .atomic)
    for removeLink in [false, true] {
      let batch = Task { try await StereoVolumeCommand.down.send(using: controls, steps: .five) }
      let deadline = ContinuousClock.now.advanced(by: .seconds(2))
      while !FileManager.default.fileExists(atPath: firstStep.path) {
        precondition(ContinuousClock.now < deadline, "The first step of the adjustment never arrived")
        try await Task.sleep(for: .milliseconds(5))
      }
      if removeLink { LinkedStereo.share(nil, with: controls) } else { batch.cancel() }
      do {
        try await batch.value
        fatalError("An interrupted adjustment completed")
      } catch is CancellationError where !removeLink {} catch is RemoteError where removeLink {}
      try FileManager.default.removeItem(at: firstStep)
      LinkedStereo.share(device, with: controls)
    }
    try Data("on".utf8).write(to: powerState, options: .atomic)
  }

  private static func verifyHandset(_ receiver: Receiver) {
    let profile = HarmanCatalog.shared.profiles[receiver.device.profile]!
    let controls = Dictionary(uniqueKeysWithValues: receiver.handsetControls.map { ($0.id, $0) })
    let modules = RemoteModule.available(for: receiver)
    let inputs = Set(receiver.sources.map(\.id))
    func checkPacket(_ key: String, _ value: String?, _ name: String, _ parameter: String = "") {
      let packet = controls[key]!.packet(for: profile, value: value)!
      precondition(packet == profile.packet(name, value: parameter), receiver.model + " " + key)
    }
    precondition(modules.contains(.sound))
    precondition(modules.contains(.disc) == receiver.device.profile.hasPrefix("bds"))
    precondition(modules.contains(.tuner) == !receiver.speaker)
    switch receiver.device.profile {
    case "stereo":
      precondition(inputs.contains("bluetooth") == (receiver.model == "HK 3770"))
      precondition((controls["assignDigitalInput"] != nil) == (receiver.model == "HK 3770"))
      checkPacket("speakerA", nil, "speaker_switch", "A")
      precondition(controls["speakerA"]!.packet(for: profile, value: "B") == nil)
      precondition(controls["autoPreset"]?.confirmation != nil)
    case "avr":
      let base = receiver.model.components(separatedBy: "/")[0]
      let hasExtendedKeys = base != "AVR 161" && base != "AVR 1610"
      precondition((controls["info"] != nil) == hasExtendedKeys && inputs.contains("sourceD") == hasExtendedKeys)
    case "bds3":
      precondition(receiver.actions.contains("mute-on") && receiver.actions.contains("mute-off") && !receiver.actions.contains("mute"))
      checkPacket("topMenu", nil, "Top_menu")
      checkPacket("repeatAB", nil, "Repeat_AB")
      precondition(controls["setBass"] == nil && inputs.contains("component"))
    case "bds4":
      checkPacket("topMenu", nil, "top-menu")
      checkPacket("repeatAB", nil, "repeat AB")
      checkPacket("setBass", "20", "set_bass_level", "20")
      precondition(controls["setBass"]!.packet(for: profile, value: "21") == nil)
      precondition(receiver.sources.first { $0.id == "coaxial" }?.wire == "COXAIL1")
      precondition(receiver.actions.contains("mute-off") && !receiver.actions.contains("mute"))
    case "mm" where receiver.model == "Onyx":
      precondition(Set(controls.keys) == ["stereoWidening"])
      checkPacket("stereoWidening", nil, "set_EQ_mode", "Stereo Widening")
    case "mm":
      checkPacket("setEQ", "Basic", "set_EQ_mode", "Basic")
      checkPacket("setEQPreset", "Jazz", "set_eq_mode", "Jazz")
      checkPacket("setBass", "100", "set_bass_level", "100")
      precondition(controls["setEQ"]!.packet(for: profile, value: "Jazz") == nil)
      precondition(controls["setBass"]!.packet(for: profile, value: "-1") == nil)
    default: preconditionFailure(receiver.device.profile)
    }
  }

  private static func verifyWidgetLayout(_ receiver: Receiver, defaults: UserDefaults) {
    let available = RemoteModule.available(for: receiver)
    precondition(Set(available) == Set(RemoteModule.allCases).subtracting([.disc]))
    let phone = FaceGeometry(size: CGSize(width: 390, height: 710), fold: nil,
                             wide: false, accessibility: false, speaker: false, footer: 44)
    var draft = RemoteArrangement.standard(receiver)
    let original = draft
    let customized = RemoteArrangement(modules: [.volume, .inputs, .power], inputs: [],
                                       order: [.inputs, .volume, .power])
    let closed = phone.pages(for: customized, available: available)
    for size in [CGSize(width: 382, height: 600), CGSize(width: 405, height: 245)] {
      let alongside = FaceGeometry(size: size, fold: nil, wide: false, accessibility: false,
                                   speaker: false, footer: 44, alongsideScene: true)
      let opened = alongside.pages(for: customized, available: available)
      precondition(opened.map(\.widgets) == closed.map(\.widgets))
      precondition(opened.first?.columns == [[.inputs, .volume, .power]])
    }
    let duo = FaceGeometry(size: CGSize(width: 867, height: 635), fold: nil, wide: true,
                           accessibility: false, speaker: false, footer: 44, book: true, rightToolbarHeight: 68)
    let open = duo.pages(for: draft, available: available)[0]
    precondition(open.side == [.volume] && open.columns == [[.inputs, .harman, .power]])
    var sideToolbar = duo
    sideToolbar.rightToolbarHeight = 0
    let openWithSideToolbar = sideToolbar.pages(for: draft, available: available)[0]
    precondition(openWithSideToolbar.columns == open.columns && openWithSideToolbar.side == open.side)
    var solo = draft
    solo.modules = [.power]
    let column = CGRect(x: 8, y: 80, width: 350, height: 500)
    let columns = [0: column]
    let placements = phone.placements(for: .harman, in: solo, available: available, extra: false, columns: columns)
    precondition(placements.count == 4) // Before, after, and either half of Power.
    let powerRow = phone.frames(for: [.power], arrangement: solo, bounds: column, scrolling: false)[.power]!
    for placement in placements {
      let page = phone.pages(for: placement.arrangement, available: available, keepLibrary: true)[0]
      let frame = phone.frames(for: page.widgets, arrangement: placement.arrangement, bounds: column, scrolling: false)[.harman]
      precondition(placement.frame == frame)
      let y = placement.paired ? placement.frame.midY : placement.frame.minY + 4
      let hovered = WidgetPlacement.nearest(to: CGPoint(x: placement.frame.midX, y: y), in: placements, columns: columns, partnerRows: [powerRow])
      precondition(hovered?.arrangement == placement.arrangement)
      placement.arrangement.save("dropped-layout", defaults: defaults)
      precondition(RemoteArrangement.load("dropped-layout", receiver: receiver, defaults: defaults) == placement.arrangement)
    }
    precondition(WidgetPlacement.nearest(to: .zero, in: placements, columns: columns, partnerRows: [powerRow]) == nil)
    precondition(phone.placements(for: .harman, in: solo, available: [.power, .volume], extra: false, columns: columns).isEmpty)
    let separate = RemoteArrangement(modules: [.power, .volume, .harman], inputs: ["phono"],
                                     order: [.power, .volume, .harman], fullRows: [.power, .harman])
    let separateFace = phone.pages(for: separate, available: available, keepLibrary: true)[0]
    let visiblePartner = phone.frames(for: separateFace.widgets, arrangement: separate, bounds: column, scrolling: false)[.harman]!
    let drops = phone.placements(for: .power, in: separate, available: available, extra: false, columns: columns)
    for leading in [true, false] {
      let point = CGPoint(x: visiblePartner.midX + (leading ? -1 : 1), y: visiblePartner.maxY - 12)
      let drop = WidgetPlacement.nearest(to: point, in: drops, columns: columns, partnerRows: [visiblePartner])!
      precondition(drop.paired && (drop.frame.midX < column.midX) == leading)
    }
    let paired = phone.rowEdit(for: .harman, in: separate, available: available, extra: false)!
    precondition(paired.join && paired.arrangement.inputs == separate.inputs)
    let pairedFace = phone.pages(for: paired.arrangement, available: available, keepLibrary: true)[0]
    precondition(paired.arrangement.bands(pairedFace.widgets, paired: true) == [[.volume], [.power, .harman]])
    let split = phone.rowEdit(for: .power, in: paired.arrangement, available: available, extra: false)!
    precondition(!split.join && split.arrangement.bands(pairedFace.widgets, paired: true) == [[.volume], [.power], [.harman]])
    precondition(phone.rowEdit(for: .power, in: solo, available: available, extra: false)?.arrangement.modules == [.power, .harman])
    precondition(phone.rowEdit(for: .power, in: solo, available: [.power, .volume], extra: false) == nil)
    precondition(phone.rowEdit(for: .harman, in: solo, available: available, extra: true) == nil)
    let emptyFront = RemoteArrangement(modules: [], inputs: [])
    let firstDrop = phone.placements(for: .volume, in: emptyFront, available: available, extra: false, columns: columns)
    precondition(firstDrop.count == 1 && firstDrop[0].arrangement.modules == [.volume])
    let toLibrary = phone.placements(for: .power, in: solo, available: available, extra: true, columns: columns)
    precondition(!toLibrary.isEmpty && toLibrary.allSatisfy { !$0.arrangement.modules.contains(.power) })
    let pastPair = phone.insertions(for: .volume, in: original, available: available, extra: false)
    precondition(pastPair.allSatisfy { $0.arrangement.bands($0.modules, paired: true).contains([.harman, .power]) })
    precondition(pastPair.contains { $0.modules.last == .volume })

    let sources = Source.available(receiver).map(\.id)
    let legacy: [String: Any] = ["inputs": sources + ["retired-input"], "modules": ["inputs", "tuner"]]
    var records = defaults.dictionary(forKey: RemoteArrangement.storageKey) ?? [:]
    records["legacy-pins"] = try! JSONSerialization.data(withJSONObject: legacy)
    defaults.set(records, forKey: RemoteArrangement.storageKey)
    var favorites = RemoteArrangement.load("legacy-pins", receiver: receiver, defaults: defaults)!
    precondition(favorites.inputs == Set(sources.prefix(3)))
    let tuner = RemoteModule.tuner.controlOptions(for: receiver)
    precondition(favorites.selectedControls(for: .tuner, options: tuner).map(\.id) == ["tuneDown", "tuneUp"])
    favorites.selectControls(Set(tuner.map(\.id)), for: .tuner)
    favorites.selectControls(Set(sources), for: .inputs)
    favorites.selectControls(["play", "stop", "retired-key"], for: .playback)
    let playback = RemoteModule.playback.controlOptions(for: receiver)
    precondition(favorites.selectedControls(for: .playback, options: playback).map(\.id) == ["play", "stop"])
    favorites.selectControls([], for: .sound)
    precondition(favorites.selectedControls(for: .sound, options: RemoteModule.sound.controlOptions(for: receiver)).isEmpty)
    favorites.save("expanded-panels", defaults: defaults)
    precondition(RemoteArrangement.load("expanded-panels", receiver: receiver, defaults: defaults) == favorites)
    let tunerPanel = WidgetPanel(.tuner, receiver: receiver, arrangement: favorites)
    precondition(tunerPanel.rows.contains { if case .keypad = $0 { return true }; return false })
    for geometry in [phone, duo] {
      let layout = geometry.sized(for: favorites, receiver: receiver, available: available)
      let front = layout.pages(for: favorites, available: available)[0]
      precondition(Set(front.widgets) == [.inputs, .tuner])
      let column = front.columns.first(where: { $0.contains(.tuner) })!
      let frames = layout.frames(for: column, arrangement: favorites, bounds: CGRect(x: 0, y: 0, width: 355, height: 300),
                                 scrolling: true)
      precondition(frames[.tuner]!.height >= 4 * 44 + 5 * 44)
      if let inputs = frames[.inputs] { precondition(inputs.maxY < frames[.tuner]!.minY) }
      if !geometry.wide { precondition(front.scrollingColumn == 0) }
    }
    let first = phone.pages(for: draft, available: available)[0].widgets
    precondition(!first.contains(.tuner) && !first.contains(.sound))
    for module in [RemoteModule.tuner, .sound] {
      let pinned = phone.adding(module, to: draft, available: available)!
      pinned.save("handset-pins", defaults: defaults)
      precondition(RemoteArrangement.load("handset-pins", receiver: receiver, defaults: defaults) == pinned)
    }
    let added = phone.adding(.playback, to: draft, available: available)!
    precondition(phone.pages(for: added, available: available)[0].widgets == first + [.playback])
    precondition(phone.adding(.navigation, to: draft, available: [.volume, .power]) == nil)
    draft.place(.playback, at: first.first, front: first)
    precondition(phone.pages(for: draft, available: available)[0].widgets.first == .playback)
    draft.save(receiver.device.id, defaults: defaults)
    precondition(RemoteArrangement.load(receiver.device.id, receiver: receiver, defaults: defaults) == draft)
    precondition(RemoteArrangement.load("other-device", receiver: receiver, defaults: defaults) == nil)
    draft.modules = []
    let empty = phone.pages(for: draft, available: available)
    precondition(empty.count == 2 && empty[0].widgets.isEmpty && Set(empty[1].widgets) == Set(available))

    let layouts = [phone, duo,
      FaceGeometry(size: CGSize(width: 320, height: 420), fold: nil, wide: false, accessibility: true, speaker: false, footer: 44),
      FaceGeometry(size: CGSize(width: 800, height: 310), fold: nil, wide: true, accessibility: false, speaker: false, footer: 44),
      FaceGeometry(size: CGSize(width: 700, height: 670), fold: CGRect(x: 0, y: 285, width: 700, height: 12),
                   wide: true, accessibility: false, speaker: false, footer: 44)]
    for layout in layouts {
      for mask in 0..<(1 << available.count) {
        draft.modules = Set(available.enumerated().compactMap { mask & (1 << $0.offset) == 0 ? nil : $0.element })
        let pages = layout.pages(for: draft, available: available)
        let widgets = pages.flatMap(\.widgets)
        precondition((1...2).contains(pages.count) && Set(widgets) == Set(available) && widgets.count == available.count)
        precondition(Set(pages[0].widgets).isSubset(of: draft.modules))
        precondition(pages[0].widgets == draft.ordered(available).filter(pages[0].widgets.contains))
        precondition(pages.count == 1 || (pages[1].extra && !pages[1].widgets.isEmpty))
        for widget in pages.dropFirst().flatMap(\.widgets) {
          let fitsAlone = layout.pages(for: RemoteArrangement(modules: [widget], inputs: []),
                                       available: available)[0].widgets.contains(widget)
          let added = layout.adding(widget, to: draft, available: available)
          precondition((added != nil) == fitsAlone)
          if let added {
            precondition(layout.pages(for: added, available: available)[0].widgets.contains(widget))
            precondition(added.inputs == draft.inputs)
          }
        }
      }
    }
    let speakerControls: [RemoteModule] = [.volume, .power]
    precondition(phone.pages(for: original, available: speakerControls).map(\.widgets) == [speakerControls])
  }

  @MainActor private static func verifyNetworkAudio(url: URL, brand: String) async throws {
    let suite = "OtohaAudioTest." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let shared = UserDefaults(suiteName: suite + ".controls")!
    defer {
      defaults.removePersistentDomain(forName: suite)
      shared.removePersistentDomain(forName: suite + ".controls")
    }
    let packet = Datagram(host: url.host!, port: 1900, bytes: Data("HTTP/1.1 200 OK\r\nLOCATION: \(url)\r\n\r\n".utf8))
    let remote = Remote(defaults: defaults, controlDefaults: shared, discover: {
      guard let (location, _) = ReceiverNetwork.advertisement(packet) else { fatalError("Missing descriptor") }
      return [try await ReceiverNetwork.describe(location)]
    })
    let devices = try await remote.locateDevices()
    let device = devices[0]
    precondition(device.name == "Listening room")
    let manual = try await remote.locateDevices(at: "\(url.host!):\(url.port!)")
    precondition(manual.map(\.id) == [device.id])
    do {
      _ = try await ReceiverNetwork.find(at: "example.org:80")
      fatalError("Only LAN addresses should be accepted.")
    } catch is RemoteError {}
    try await remote.linkDevice(device.id)
    let yamaha = brand.hasPrefix("Yamaha")
    let state = remote.receiver!
    precondition(state.online && state.infrared == nil && !remote.hasPendingInfraredOffer)
    precondition(Set(RemoteModule.available(for: state)) == [.volume, .power, .inputs])
    let expectedInputs: [String]
    switch state.device.model {
    case "AVC-A10H": expectedInputs = ["sat/cbl", "game1", "game2"]
    case "AVR-X4100W": expectedInputs = ["sat/cbl", "favorites", "server", "iradio"]
    case "DRA-N4": expectedInputs = ["bt", "usb", "digitalin1", "analogin", "iradio", "server", "spotify"]
    case "M-CR510": expectedInputs = ["aux4", "aux2"]
    case "M-CR610": expectedInputs = ["aux4", "aux2", "aux3", "cd", "tuner"]
    default: expectedInputs = yamaha ? ["hdmi1", "phono"] : ["sat/cbl"]
    }
    precondition(state.sources.map(\.id) == expectedInputs)
    if expectedInputs.first == "sat/cbl" { precondition(state.sources[0].name == "TV Box") }
    let invalid = await remote.send("source", "unknown-input")
    precondition(!invalid)
    let selected = await remote.send("source", state.sources[0].id)
    precondition(selected && remote.receiver?.lastSource == state.sources[0].id)
    let inputCue = remote.receiver!.listening.inputChanged
    precondition(inputCue > Date.distantPast)
    if yamaha {
      let rejected = await remote.send("source", "phono")
      precondition(!rejected && remote.receiver?.lastSource == "hdmi1")
      precondition(remote.receiver?.listening.inputChanged == inputCue)
      precondition(remote.receiver?.listening.commandChanged == inputCue)
      // The zone can change its output mode after the stereo has already been linked.
      func setDisableFlags(_ flags: Int) async throws {
        let endpoint = url.deletingLastPathComponent().appendingPathComponent("disable-flags")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.query = String(flags)
        _ = try await LocalHTTP.fetch(URLRequest(url: components.url!))
      }
      try await setDisableFlags(1)
      let volumeDisabled = await remote.send("louder")
      precondition(!volumeDisabled, "Yamaha disabled main-zone volume for this output.")
      try await setDisableFlags(2)
      do {
        try await StereoVolumeCommand.mute.send(using: shared, discover: { [] })
        fatalError("Control Center sent mute while the Yamaha zone disabled it.")
      } catch is RemoteError {}
      try await setDisableFlags(4) // Only link audio delay is disabled.
    }
    if !yamaha {
      for id in expectedInputs.dropFirst() {
        let revision = remote.networkRevision
        let sent = await remote.send("source", id)
        precondition(sent, "\(device.model) source \(id) failed. \(remote.feedback ?? "No feedback.") Network revision \(revision) → \(remote.networkRevision).")
      }
    }
    // A reachable main zone can already be in standby before the first tap.
    precondition(state.powerButtonAction == .toggle)
    for _ in 0..<2 {
      let sent = await remote.pressPower(for: device.id)
      precondition(sent)
    }
    for power in [StereoPowerCommand.toggle, .toggle, .wake, .standby] {
      try await power.send(using: shared, discover: { [] })
    }
    let louder = await remote.send("louder")
    precondition(louder)
    let reopened = Remote(defaults: defaults, controlDefaults: shared, discover: { [] })
    await reopened.refresh()
    precondition(reopened.receiver?.online == true && reopened.receiver?.sources == state.sources)
    for command in [StereoVolumeCommand.down, .mute, .mute] {
      try await command.send(using: shared, discover: { fatalError("Should reidentify at saved address") })
    }
    _ = try await LocalHTTP.fetch(URLRequest(url: url.deletingLastPathComponent().appendingPathComponent("replace")))
    let stale = await remote.send("louder")
    precondition(!stale, "A receiver that took this address while the remote was open must never receive a step.")
    do {
      try await StereoVolumeCommand.up.send(using: shared, discover: { [] })
      fatalError("A reassigned IP must never receive a volume command.")
    } catch is RemoteError {}
  }

  @MainActor private static func verifyFirstDiscovery(defaults: UserDefaults, search: @escaping () async throws -> [ReceiverDevice]) async throws {
    // Depending on when iOS grants Local Network access, the first pass can either
    // miss the HK advertisement or fail to send any requests at all.
    for accessError in [false, true] {
      var passes = 0
      let remote = Remote(defaults: defaults, discover: {
        passes += 1
        if passes == 1 {
          if accessError { throw RemoteError("Local Network access is pending.") }
          return []
        }
        return try await search()
      })
      let devices = try await remote.locateDevices()
      precondition(passes == 2 && devices.map(\.model) == ["HK 3770"], "First search missed the stereo after access was granted")
    }

    var passes = 0
    let empty = Remote(defaults: defaults, discover: { passes += 1; return [] })
    let initial = try await empty.locateDevices()
    precondition(initial.isEmpty && passes == 2, "A genuinely empty search must finish")
    let manual = try await empty.locateDevices()
    precondition(manual.isEmpty && passes == 3, "Search again should run a single fresh pass")
  }

  @MainActor static func main() async throws {
    if CommandLine.arguments[1] == "--bluos-capture" {
      try await verifyBluOSCapture(CommandLine.arguments)
      return
    }
    if CommandLine.arguments[1] == "--broadlink-product" {
      let saved = LocalBlaster(id: "rm-001122334455", label: "", kind: .broadlink,
                               host: CommandLine.arguments[2], port: UInt16(CommandLine.arguments[3])!)
      guard let found = try await BroadLink.identifyAtSavedAddress(saved) else {
        print("unsupported")
        return
      }
      let signal = Data([0x26, 0, 6, 0, 0x10, 0x11, 0x20, 0x21, 0x40, 0x41])
      try await DirectInfrared.sendLearned(signal, through: found)
      print(found.label)
      return
    }
    if CommandLine.arguments[1] == "--receiver-routing" {
      try await checkReceiverRouting(URL(string: CommandLine.arguments[2])!)
      return
    }
    if CommandLine.arguments[1] == "--connection" {
      try await checkConnection(url: URL(string: CommandLine.arguments[2])!, power: URL(fileURLWithPath: CommandLine.arguments[3]))
      return
    }
    if CommandLine.arguments[1] == "--ir-expansion" {
      try await InfraredExpansionCheck.run(CommandLine.arguments.dropFirst(2))
      return
    }
    let sensitive = "Living Room 192.168.1.10"
    precondition(Diagnostics.reason(for: RemoteError(sensitive)) == nil)
    precondition(Diagnostics.reason(for: RemoteError(sensitive, diagnosticCode: "protocol.invalid")) == "protocol.invalid")
    precondition(Diagnostics.reason(for: URLError(.timedOut)) == nil)
    precondition(Diagnostics.reason(for: CancellationError()) == nil)
    precondition(Diagnostics.reason(for: URLError(.badServerResponse)) == "url.-1011")
    if CommandLine.arguments[1] == "--heos" {
      try await verifyHEOSFixture(host: CommandLine.arguments[2], port: UInt16(CommandLine.arguments[3])!)
      return
    }
    if CommandLine.arguments[1] == "--iscp" {
      try await verifyISCPFixture(host: CommandLine.arguments[2], port: UInt16(CommandLine.arguments[3])!)
      return
    }
    if CommandLine.arguments[1] == "--soundtouch" {
      try await SoundTouchCheck.run(URL(string: CommandLine.arguments[2])!)
      return
    }
    if CommandLine.arguments[1] == "--player" {
      try await verifyPlayer(URL(string: CommandLine.arguments[2])!, family: CommandLine.arguments[3])
      return
    }
    if CommandLine.arguments[1] == "--harman-handset" {
      let profile = CommandLine.arguments[3]
      let device = ReceiverDevice(id: "fixture." + profile, host: CommandLine.arguments[2],
                                  model: profile == "avr" ? "AVR 161/1610" : "BDS G3",
                                  name: "Listening room", profile: profile)
      let suite = "HandsetFixture." + UUID().uuidString
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      let remote = Remote(defaults: defaults, controlDefaults: defaults, discover: { [device] })
      _ = try await remote.locateDevices()
      try await remote.linkDevice(device.id)
      let actions = profile == "avr" ? ["louder", "louder"] : RemoteModule.volume.controlOptions(for: remote.receiver!).map(\.id)
      for action in actions {
        let sent = await remote.send(action)
        precondition(sent)
      }
      if profile == "bds3" {
        try await StereoVolumeCommand.mute.send(using: defaults, discover: { [device] })
      } else {
        let firstPress = CommandLine.arguments[4]
        let batch = Task { try await StereoVolumeCommand.up.send(using: defaults, steps: .three, discover: { [device] }) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !FileManager.default.fileExists(atPath: firstPress) {
          precondition(ContinuousClock.now < deadline)
          try await Task.sleep(for: .milliseconds(5))
        }
        // Change rooms after Control Center's normal 190 ms repeat interval but during the stock cooldown.
        try await Task.sleep(for: .milliseconds(300))
        LinkedStereo.share(nil, with: defaults)
        do {
          try await batch.value
          fatalError("A queued volume adjustment continued after changing the selected stereo.")
        } catch is RemoteError {}
      }
      return
    }
    if CommandLine.arguments[1] == "--denon-capture" {
      let url = URL(string: CommandLine.arguments[2])!
      do {
        let device = try await NetworkAudioAPI.denon.identify(at: url)
        let data = try JSONEncoder().encode(device.networkControls)
        print(device.model + "\t" + String(decoding: data, as: UTF8.self))
      } catch is RemoteError { print("unsupported") }
      return
    }
    if CommandLine.arguments[1] == "--network-audio" {
      try await verifyNetworkAudio(url: URL(string: CommandLine.arguments[2])!, brand: CommandLine.arguments[3])
      return
    }
    if CommandLine.arguments[1] == "--read-saved-mode" {
      let prefs = UserDefaults(suiteName: CommandLine.arguments[2])!
      let reopened = Remote(defaults: prefs)
      reopened.openDevice(CommandLine.arguments[3])
      precondition(reopened.receiver?.device.id == CommandLine.arguments[3])
      precondition(reopened.receiver?.harmanVolume.mode?.rawValue == CommandLine.arguments[4])
      return
    }
    let host = CommandLine.arguments[1], port = UInt16(CommandLine.arguments[2])!
    let location = URL(string: "http://\(host):\(port)/device.xml")!
    let packet = Datagram(host: host, port: 1900, bytes: Data("HTTP/1.1 200 OK\r\nLOCATION: \(location)\r\n\r\n".utf8))
    let suite = "OtohaTest." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let controlsSuite = suite + ".controls"
    let controls = UserDefaults(suiteName: controlsSuite)!
    defer { controls.removePersistentDomain(forName: controlsSuite) }
    let search: () async throws -> [ReceiverDevice] = {
      guard let (url, _) = ReceiverNetwork.advertisement(packet) else { fatalError("Missing advertisement") }
      return [try await ReceiverNetwork.describe(url)]
    }
    try await verifyFirstDiscovery(defaults: prefs, search: search)
    var interruptNextSearch: (() -> Void)?
    var searches = 0
    var sentCommands: [String] = []
    let remote = Remote(defaults: prefs, controlDefaults: controls, discover: {
      searches += 1
      if let interrupt = interruptNextSearch {
        interruptNextSearch = nil
        interrupt()
        return [ReceiverDevice(id: "uuid:old-network", host: host, model: "HK 3770", name: "Old stereo", profile: "stereo")]
      }
      return try await search()
    }, commandSent: { sentCommands.append($0) })
    interruptNextSearch = { remote.networkPathChanged() }
    let devices = try await remote.locateDevices()
    precondition(devices.count == 1 && devices[0].name == "Test & Stereo")
    precondition(remote.receiver == nil && !remote.hasPendingInfraredOffer)
    do {
      try await StereoVolumeCommand.up.send(using: controls)
      fatalError("Unlinked control should require setup")
    } catch is RemoteError {}
    do {
      try await StereoPowerCommand.toggle.send(using: controls)
      fatalError("An unlinked power button must ask to choose a stereo.")
    } catch is RemoteError {}
    do {
      try await remote.linkDevice("unselected-id")
      fatalError("Unexpected connection")
    } catch is RemoteError { }
    precondition(remote.receiver == nil && !remote.hasPendingInfraredOffer)
    try await remote.linkDevice(devices[0].id)
    var namedDevice = remote.receiver!.device
    for (advertised, expected) in [("HK 3770-001234567891", "HK 3770"), ("HK3770001234567891", "HK 3770"),
                                   ("HK 3770 (00:12:AB:CD:34:FF)", "HK 3770"),
                                   ("Listening Room 2026", "Listening Room 2026"), ("HK 3770 Studio", "HK 3770 Studio")] {
      namedDevice = ReceiverDevice(id: namedDevice.id, host: namedDevice.host, model: namedDevice.model, name: advertised, profile: namedDevice.profile)
      precondition(namedDevice.defaultDisplayName == expected)
    }
    remote.rename(namedDevice, to: "  Studio  ")
    precondition(remote.displayName(for: namedDevice) == "Studio")
    precondition(LinkedStereo.displayName(for: namedDevice, in: controls) == "Studio")
    precondition(LinkedStereo.device(in: controls) == remote.receiver?.device)
    do {
      try await StereoVolumeCommand.up.send(using: controls, expectedDeviceID: "previous-stereo")
      fatalError("A button from an old widget timeline must not operate the new stereo.")
    } catch is RemoteError {}
    precondition(Remote(defaults: prefs).displayName(for: namedDevice) == "Studio")
    remote.rename(namedDevice, to: "")
    precondition(remote.displayName(for: namedDevice) == namedDevice.defaultDisplayName)
    var pair = remote.speakerPair(for: namedDevice)
    precondition(pair.enabled && pair.model.isEmpty)
    pair.model = "  Bookshelf monitors  "
    remote.saveSpeakerPair(pair, for: namedDevice)
    precondition(Remote(defaults: prefs).speakerPair(for: namedDevice).model == "Bookshelf monitors")
    let standalone = ReceiverDevice(id: "test-speaker", host: "localhost", model: "Aura", name: "Aura", profile: "mm")
    precondition(!remote.speakerPair(for: standalone).enabled)
    for (profile, model, expected) in [
      ("musicCast", "HTR-5072", true), ("musicCast", "MusicCast 50", false),
      ("eiscp", "CR-N775", true), ("eiscp", "NCP-302", false),
      ("bluos", "POWERNODE EDGE", true), ("bluos", "PULSE FLEX", false),
      ("heos", "Denon Home Amp", true), ("heos", "Denon Home 150", false),
      ("soundTouch", "SoundTouch SA-5", true), ("soundTouch", "Wave SoundTouch Music System", false),
      ("upnp", "WiiM Amp", true), ("upnp", "WiiM Sound", false), ("upnp", "Unknown", false)
    ] {
      let device = ReceiverDevice(id: model, host: "localhost", model: model, name: model, profile: profile)
      precondition(remote.speakerPair(for: device).enabled == expected, model)
    }
    remote.saveSpeakerPair(pair, for: standalone)
    precondition(remote.speakerPair(for: standalone).model.isEmpty)
    verifyWidgetLayout(remote.receiver!, defaults: prefs)
    precondition(LinkedStereo.device(in: controls) == remote.receiver?.device)
    let powerState = URL(fileURLWithPath: CommandLine.arguments[5])
    func setPowerState(_ state: String) throws {
      try Data(state.utf8).write(to: powerState, options: .atomic)
    }
    for power in [StereoPowerCommand.standby, .toggle, .wake] {
      try await power.send(using: controls, discover: { [] })
    }
    // The receiver accepts keys immediately even when its status reply is slow.
    let probe = powerState.deletingPathExtension().appendingPathExtension("probe")
    if FileManager.default.fileExists(atPath: probe.path) { try FileManager.default.removeItem(at: probe) }
    try setPowerState("late")
    let start = ContinuousClock.now
    for command in [StereoVolumeCommand.up, .down, .mute] {
      try await command.send(using: controls, discover: { fatalError("The saved address is valid") })
    }
    let elapsed = start.duration(to: .now)
    precondition(!FileManager.default.fileExists(atPath: probe.path),
                 "Three Control Center taps waited for a heartbeat (\(elapsed))")
    print("Three Control Center commands completed in \(elapsed).")
    try setPowerState("miss-description")
    let recovery = ContinuousClock.now
    try await StereoVolumeCommand.up.send(using: controls) {
      fatalError("A recovered local stereo must not trigger a full network search")
    }
    print("Control Center recovered from a missed descriptor in \(recovery.duration(to: .now)).")
    try setPowerState("miss-then-slow")
    var searched = false
    try await StereoVolumeCommand.up.send(using: controls) {
      searched = true
      throw RemoteError("Discovery unavailable")
    }
    precondition(searched, "A slow saved endpoint must allow discovery to run")
    try await verifyVolumeSteps(device: devices[0], controls: controls, powerState: powerState)
    // The app still holds the old endpoint after a move. The next tap can verify
    // the new address directly, even if the extension has been relaunched.
    var moved = devices[0]
    moved.descriptionURL = location.deletingLastPathComponent().appendingPathComponent("avr.xml")
    LinkedStereo.share(moved, with: controls)
    var relocations = 0
    for command in [StereoVolumeCommand.up, .down] {
      try await command.send(using: UserDefaults(suiteName: controlsSuite)) {
        relocations += 1
        return try await search()
      }
    }
    precondition(relocations == 1 && LinkedStereo.device(in: controls) == moved)
    try setPowerState("other")
    do {
      try await StereoVolumeCommand.mute.send(using: controls, discover: { [] })
      fatalError("A second reassignment must invalidate the recovered endpoint")
    } catch is RemoteError {}
    try setPowerState("on")
    do {
      try await StereoVolumeCommand.up.send(using: controls) {
        LinkedStereo.share(nil, with: controls)
        return devices
      }
      fatalError("A control sent after the selected stereo was removed")
    } catch is RemoteError {}
    let speakerURL = location.deletingLastPathComponent().appendingPathComponent("speaker.xml")
    let speaker = try await ReceiverNetwork.describe(speakerURL)
    LinkedStereo.share(speaker, with: controls)
    try await StereoVolumeCommand.mute.send(using: controls)
    for command in [StereoVolumeCommand.up, .down] {
      do {
        try await command.send(using: controls)
        fatalError("An absolute-volume speaker needs an explicit level")
      } catch let error as RemoteError {
        precondition(error.message.contains("Open Volume"))
      }
    }
    controls.removeObject(forKey: LinkedStereo.key)
    _ = Remote(defaults: prefs, controlDefaults: controls)
    precondition(LinkedStereo.device(in: controls) == remote.receiver?.device, "Migrate an existing link on launch")
    precondition(remote.hasPendingInfraredOffer)
    precondition(remote.receiver?.online == true && remote.receiver?.infrared?.phase == "idle")
    precondition(remote.receiver?.harmanVolume.mode == nil)
    precondition(remote.receiver?.powerButtonAction == .standby)
    let unsupported = await remote.send("unknown")
    precondition(!unsupported && sentCommands.isEmpty)
    let wrongReceiver = await remote.send("speakerB", for: "some other receiver")
    let invalidDigit = await remote.send("digit", "10")
    precondition(!wrongReceiver && !invalidDigit && sentCommands.isEmpty)
    for (key, value) in [("direct", nil), ("digit", "0"), ("speakerB", nil), ("tone", nil)] {
      let sent = await remote.send(key, value, for: devices[0].id)
      precondition(sent, key)
    }
    precondition(sentCommands == ["direct", "digit", "speakerB", "tone"])
    sentCommands.removeAll()
    let standby = await remote.send("standby")
    precondition(standby && remote.receiver?.powerButtonAction == .wake)
    // The owner wakes the HK 3770 with its handset while Otoha is closed.
    try setPowerState("off")
    prefs.set("standby", forKey: "lastPowerRequest." + devices[0].id)
    let afterExternalWake = Remote(defaults: prefs, discover: search)
    try setPowerState("on")
    await afterExternalWake.refresh()
    precondition(afterExternalWake.receiver?.powerButtonAction == .standby,
                 "The HK 3770 is awake, but the reopened power button still says Turn on")
    // The original screen has not polled since standby. Tap before it can refresh.
    let tappedWhileStale = await remote.pressPower(for: devices[0].id)
    precondition(tappedWhileStale && sentCommands.last == "standby", "Sent Power on to an awake HK 3770")
    await remote.refresh()
    precondition(remote.receiver?.powerButtonAction == .standby && remote.receiver?.listening.standby == false)
    // A matching descriptor alone can accept Wi-Fi wake while the heartbeat is unavailable.
    try setPowerState("booting")
    let wake = await remote.pressPower(for: devices[0].id)
    precondition(wake && sentCommands.last == "wake")
    try setPowerState("on")
    await remote.refresh()
    precondition(remote.receiver?.powerButtonAction == .standby)
    precondition(remote.syncHarmanVolume(.off, cycle: .highFirst, for: devices[0].id))
    let steps = [("louder", nil), ("source", "usb"), ("set-mode", "Off"), ("set-mode", "Low")]
    for (action, value) in steps {
      let sent = await remote.send(action, value)
      precondition(sent, "Failed to send " + action)
    }
    precondition(remote.receiver?.harmanVolume.mode == .low && remote.receiver?.lastSource == "usb")
    remote.enteredBackground()
    remote.becameActive()
    await remote.refresh()
    precondition(remote.receiver?.online == true && remote.receiver?.lastSource == "usb")
    precondition(remote.receiver!.listening.commandChanged > remote.receiver!.listening.inputChanged,
                 "Each transmitted sound-mode key also lights the equipment in the scene")
    precondition(remote.receiver?.listening.notes.last?.louder == true)
    precondition(remote.receiver?.listening.standby == false)
    let tappedAgain = await remote.send("set-mode", "Off")
    precondition(tappedAgain)
    precondition(sentCommands == ["standby", "standby", "wake", "louder", "source", "harman", "harman", "harman"],
                 "Give feedback once per remote press, including each press used to reach a mode")
    func waitForDisplay(_ mode: String, at name: String = "display") async throws {
      let display = powerState.deletingLastPathComponent().appendingPathComponent(name)
      let deadline = ContinuousClock.now.advanced(by: .seconds(1))
      while try String(contentsOf: display, encoding: .utf8) != mode {
        precondition(ContinuousClock.now < deadline, "Receiver missed a Harman Volume press; expected " + mode)
        try await Task.sleep(for: .milliseconds(10))
      }
    }
    try await waitForDisplay("Off")
    precondition(Remote(defaults: prefs, discover: search).receiver?.harmanVolume.mode == .off,
                 "Reopening the app lost the synced Harman Volume mode")
    try setPowerState("off")
    await remote.refresh()
    precondition(remote.receiver?.connection == .offline)
    precondition(remote.receiver?.powerButtonAction == .wake)
    remote.becameActive()
    precondition(remote.receiver?.connection == .connecting)
    interruptNextSearch = {
      remote.enteredBackground()
      remote.becameActive()
    }
    await remote.refresh()
    precondition(remote.receiver?.connection == .connecting, "A stale check finished the new foreground check")
    await remote.refresh()
    precondition(remote.receiver?.connection == .offline, "An unsuccessful search left the spinner running")
    let searchesWhileOff = searches
    await remote.refresh()
    precondition(searches == searchesWhileOff, "Repeated a network-wide search during standby")
    try setPowerState("other")
    do {
      try await StereoVolumeCommand.mute.send(using: controls, discover: search)
      fatalError("Control must reject another receiver at the saved address")
    } catch is RemoteError {}
    await remote.refresh()
    precondition(remote.receiver?.online == false, "Reconnected to another stereo at the saved address")
    try setPowerState("booting")
    remote.becameActive()
    await remote.refresh()
    precondition(remote.receiver?.connection == .offline, "A matching descriptor alone did not settle as offline")
    try setPowerState("on")
    await remote.refresh()
    precondition(remote.receiver?.online == true, "The open remote stayed offline after the receiver powered back on")
    precondition(searches == searchesWhileOff && remote.receiver?.device.id == devices[0].id)
    let controlsRestored = await remote.send("quieter")
    precondition(controlsRestored)
    let restarted = Remote(defaults: prefs, discover: search)
    precondition(restarted.receiver?.connection == .connecting && restarted.receiver?.harmanVolume.mode == .off)
    precondition(restarted.canWake)
    let woke = await restarted.send("wake")
    precondition(woke && restarted.receiver?.online == false)
    await restarted.refresh()
    precondition(restarted.receiver?.online == true && restarted.receiver?.device.id == devices[0].id)
    restarted.becameActive()
    precondition(restarted.receiver?.connection == .connected)
    precondition(restarted.receiver?.harmanVolume.mode == .off)

    let fixture = LocalBlaster(id: "rm-001122334455", label: "BroadLink RM mini 3", kind: .broadlink,
                              host: host, port: UInt16(CommandLine.arguments[3])!, type: 0x2737,
                              mac: [0,17,34,51,68,85], locked: false)
    try await BroadLink.operate(fixture, send: false)
    let bindingKey = "directIR." + devices[0].id
    prefs.set(try JSONEncoder().encode(fixture), forKey: bindingKey)
    let withBlaster = Remote(defaults: prefs, controlDefaults: controls, discover: search)
    try setPowerState("off")
    await withBlaster.refresh()
    try await StereoPowerCommand.toggle.send(using: controls, discover: { [] })
    let infraredWake = await withBlaster.pressPower(for: devices[0].id)
    precondition(infraredWake, withBlaster.feedback ?? "The linked infrared blaster did not confirm Power On")
    precondition(withBlaster.receiver?.connection == .offline, "An infrared request cannot confirm the receiver is online")
    try setPowerState("on")
    let poweredOff = await withBlaster.pressPower(for: devices[0].id)
    precondition(poweredOff && withBlaster.receiver?.listening.standby == true,
                 "Sent infrared On again after the HK 3770 came online")
    try await withBlaster.configureInfrared("forget", receiverId: devices[0].id)
    precondition(LinkedStereo.wakeBlaster(for: devices[0], in: controls) == nil)

    restarted.finishInfraredOffer(for: devices[0].id)
    _ = try await restarted.locateDevices()
    try await restarted.linkDevice(devices[0].id)
    precondition(!restarted.hasPendingInfraredOffer)
    precondition(restarted.receiver?.harmanVolume.mode == .off)

    // On the owner's HK 3770, one press from High goes to Off, then Low, then High.
    try setPowerState("other")
    let other = try await restarted.locateDevices()[0]
    try await restarted.linkDevice(other.id)
    precondition(restarted.receiver == nil && restarted.savedDevices.map(\.id) == [devices[0].id, other.id])
    restarted.openDevice(other.id)
    await restarted.refresh()
    precondition(other.id != devices[0].id && restarted.receiver?.harmanVolume.mode == nil)
    guard let defaultCycle = restarted.receiver?.harmanVolume.cycle else { fatalError("Missing linked receiver") }
    precondition(defaultCycle.modes == [.high, .off, .low], "Buttons must follow the observed HK 3770 cycle")
    precondition(restarted.syncHarmanVolume(.high, cycle: defaultCycle, for: other.id))
    let selectedOff = await restarted.send("set-mode", "Off")
    precondition(selectedOff && restarted.receiver?.harmanVolume.mode == .off)
    try await waitForDisplay("Off", at: "other-display")
    let cycled = await restarted.send("harman")
    precondition(cycled && restarted.receiver?.harmanVolume.mode == .low)
    try await waitForDisplay("Low", at: "other-display")
    let cycledBack = await restarted.send("set-mode", "High")
    precondition(cycledBack)
    try await waitForDisplay("High", at: "other-display")
    let otherReopened = Remote(defaults: prefs, discover: search)
    precondition(otherReopened.receiver == nil)
    otherReopened.openLinkedStereo()
    precondition(otherReopened.receiver?.harmanVolume.mode == .high && otherReopened.receiver?.harmanVolume.cycle == .lowFirst)
    try setPowerState("on")
    _ = try await restarted.locateDevices()
    try await restarted.linkDevice(devices[0].id)
    precondition(restarted.receiver?.harmanVolume.mode == .off && restarted.receiver?.harmanVolume.cycle == .highFirst)

    // Background between two writes. The first press is the last completed step.
    let changing = Task { await restarted.send("set-mode", "Low") }
    for _ in 0..<200 where restarted.receiver?.harmanVolume.mode != .high {
      try await Task.sleep(for: .milliseconds(10))
    }
    restarted.enteredBackground()
    let completed = await changing.value
    precondition(!completed && restarted.receiver?.harmanVolume.mode == .high)
    try await waitForDisplay("High")
    let freshProcess = Process()
    freshProcess.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    freshProcess.arguments = ["--read-saved-mode", suite, devices[0].id, "High"]
    try freshProcess.run()
    freshProcess.waitUntilExit()
    precondition(freshProcess.terminationStatus == 0, "A fresh process lost the completed press")
    restarted.becameActive()
    await restarted.refresh()
    precondition(restarted.receiver?.online == true && restarted.receiver?.harmanVolume.mode == .high)

    let signal = Data([0x26, 0, 6, 0, 0x10, 0x11, 0x20, 0x21, 0x40, 0x41])
    var mini = fixture
    mini.learnedOn = try await BroadLink.learnSignal(fixture) {}
    precondition(mini.learnedOn == signal)
    try await BroadLink.operate(mini, send: true)

    let rm4 = LocalBlaster(id: "rm-0123456789ab", label: "BroadLink RM4 mini", kind: .broadlink,
                           host: host, port: UInt16(CommandLine.arguments[4])!, type: 0x51da,
                           mac: [1,35,69,103,137,171], locked: false)
    try await DirectInfrared.operate(rm4, send: true)
    for kind in [LocalBlaster.Kind.irkit, .remo, .tasmota, .itach] {
      let blaster = LocalBlaster(id: kind.rawValue, label: kind.rawValue, kind: kind, host: host,
                                 port: kind == .itach ? UInt16(CommandLine.arguments[6])! : port)
      try await DirectInfrared.operate(blaster, send: false)
      try await DirectInfrared.operate(blaster, send: true)
    }
    let avrURL = location.deletingLastPathComponent().appendingPathComponent("avr.xml")
    let avr = Remote(defaults: prefs, controlDefaults: controls, discover: { [try await ReceiverNetwork.describe(avrURL)] },
                     discoverBlasters: { itach, learning in
                       precondition(!itach && learning)
                       return [fixture, rm4]
                     })
    let avrID = try await avr.locateDevices()[0].id
    try await avr.linkDevice(avrID)
    avr.openDevice(avrID)
    precondition(avr.hasPendingInfraredOffer)
    await avr.refresh()
    let lastAVRPower = "lastPowerRequest." + avrID
    try await StereoPowerCommand.standby.send(using: controls, discover: { [] })
    avr.becameActive()
    precondition(avr.receiver?.lastPowerRequest == .standby)
    try setPowerState("off")
    // The fixture still accepts TCP, which alone can keep an AVR 170 reachable.
    // Revalidate the descriptor, as Otoha does on a Wi-Fi change.
    avr.networkPathChanged()
    await avr.refresh()
    precondition(avr.receiver?.online == false && controls.string(forKey: lastAVRPower) == nil)
    try setPowerState("on")
    await avr.refresh()
    precondition(avr.receiver?.powerButtonAction == .standby)
    try await avr.configureInfrared("search", receiverId: avrID)
    precondition(avr.receiver?.infrared?.phase == "choose")
    try await avr.configureInfrared("select", receiverId: avrID, id: rm4.id)
    precondition(avr.receiver?.infrared?.phase == "readyToLearn")
    do {
      try await avr.configureInfrared("learn", receiverId: avrID)
      fatalError("Saved a non-IR capture")
    } catch is RemoteError { }
    precondition(avr.receiver?.infrared?.phase == "readyToLearn" && prefs.data(forKey: "directIR." + avrID) == nil)
    try await avr.configureInfrared("learn", receiverId: avrID)
    precondition(avr.receiver?.irWake == true && !avr.hasPendingInfraredOffer)
    let restored = Remote(defaults: prefs, discover: search)
    restored.openDevice(avrID)
    precondition(restored.receiver?.irWake == true && restored.receiver?.online == false)
    let binding = try JSONDecoder().decode(LocalBlaster.self, from: prefs.data(forKey: "directIR." + avrID)!)
    precondition(binding.id == rm4.id && binding.learnedOn == signal && binding.learnedForModel == "AVR 170")
    try await BroadLink.operate(binding, send: true)
    try await restored.configureInfrared("forget", receiverId: avrID)
    precondition(restored.receiver?.irWake == false && !restored.hasPendingInfraredOffer)

    let storedID = "uuid:saved-receiver"
    let modelSuite = suite + ".legacyModels"
    let modelPrefs = UserDefaults(suiteName: modelSuite)!
    defer { modelPrefs.removePersistentDomain(forName: modelSuite) }
    let presetModels = ["HK 3700", "HK 3770"]
    let learnModels = ["AVR 151S", "AVR 1510S", "AVR 170", "AVR 1700", "AVR 370", "AVR 3700"]
    for (key, model) in HarmanCatalog.shared.models {
      let saved = ReceiverDevice(id: storedID, host: host, model: model.model, name: "Saved receiver",
                           profile: model.profile, descriptionURL: location)
      modelPrefs.removeObject(forKey: Remote.devicesKey)
      modelPrefs.set(try JSONEncoder().encode(saved), forKey: LinkedStereo.key)
      let family = String(model.model.split(separator: "/")[0])
      let preset = presetModels.contains(family)
      let learning = learnModels.contains(family)
      precondition(HarmanCatalog.shared.model(key)?.infraredWake == saved.infraredWake, key)
      for candidate in [fixture, binding] {
        modelPrefs.set(try JSONEncoder().encode(candidate), forKey: "directIR." + storedID)
        let savedRemote = Remote(defaults: modelPrefs, discover: search)
        verifyHandset(savedRemote.receiver!)
        precondition((savedRemote.receiver?.infrared != nil) == (preset || learning), key)
        let linked = (preset && candidate.learnedOn == nil) || (learning && candidate.learnedForModel == saved.model)
        precondition(savedRemote.receiver?.irWake == linked && !savedRemote.hasPendingInfraredOffer, key)
        precondition(savedRemote.canWake == (model.profile != "mm"), key)
        if !preset && !learning {
          do {
            try await savedRemote.configureInfrared("forget", receiverId: storedID)
            fatalError("Unexpected infrared setup for " + key)
          } catch is RemoteError { }
        }
        if saved.model == "AVR 270", candidate.learnedOn == nil {
          let sent = await savedRemote.send("wake")
          precondition(!sent, "The receiver at the saved address has a different identity.")
        }
      }
    }
    _ = try await restarted.locateDevices()
    try await restarted.linkDevice(devices[0].id)
    let unplug = location.deletingLastPathComponent().appendingPathComponent("unplug-control")
    _ = try await LocalHTTP.fetch(URLRequest(url: unplug))
    LinkedStereo.share(devices[0], with: controls)
    do {
      try await StereoVolumeCommand.up.send(using: controls, discover: { [] })
      fatalError("A closed command port must fail the control")
    } catch is RemoteError {}
    let failed = await restarted.send("set-mode", "Low")
    precondition(!failed && restarted.receiver?.harmanVolume.mode == nil)
    let afterFailure = Remote(defaults: prefs)
    afterFailure.openDevice(devices[0].id)
    precondition(afterFailure.receiver?.device.id == devices[0].id && afterFailure.receiver?.harmanVolume.mode == nil)
    print("Verified Harman Volume pacing, sync, relaunch, interrupted writes, receiver reconnection and BroadLink control.")
  }
}
