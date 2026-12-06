import Combine
import Foundation
import Network
#if canImport(UIKit)
import UIKit
#endif

struct InfraredStatus {
  let receiverId, phase: String
  var label: String?
  var devices: [LocalBlaster]?
}

/// Transient cues for the illustrated room.
struct ListeningActivity {
  var muted = false
  var paused = false
  var standby = false
  private(set) var commandChanged = Date.distantPast
  var inputChanged = Date.distantPast
  struct VolumeNote {
    let date: Date
    let louder: Bool
  }
  private(set) var notes: [VolumeNote] = []
  var track = 0
  private var requestedLevel: Int?

  mutating func sent(_ action: String, value: String?, at time: Date = .now) {
    commandChanged = time
    switch action {
    case "source":
      inputChanged = time
      paused = false
    case "next": track = (track + 1) % 6
    case "previous": track = (track + 5) % 6
    case "wake": standby = false
    case "standby": standby = true
    case "pause", "stop": paused = true
    case "play": paused = false
    case "mute": muted.toggle()
    case "mute-on": muted = true
    case "mute-off": muted = false
    case "louder", "quieter":
      note(louder: action == "louder", at: time)
    case "speaker-volume", "setVolume":
      if let value, let level = Int(value) {
        note(louder: level >= (requestedLevel ?? 0), at: time)
        requestedLevel = level
      }
    default: break
    }
  }

  private mutating func note(louder: Bool, at time: Date) {
    notes = Array(notes.filter { time.timeIntervalSince($0.date) < 1.4 }.suffix(3))
    notes.append(VolumeNote(date: time, louder: louder))
  }

}

struct SpeakerPair: Codable, Equatable {
  var enabled: Bool
  var model = ""

  init(device: ReceiverDevice) {
    enabled = Self.showsPairByDefault(for: device)
  }

  private static func showsPairByDefault(for device: ReceiverDevice) -> Bool {
    switch device.profile {
    case "stereo", "avr", "bds3", "bds4", "infrared", "denon": return true
    case "mm": return false
    default: break
    }

    // Shared network protocols can identify both a stereo component and an all-in-one speaker.
    let models = [device.model, device.artworkModelNumber].compactMap { $0 }
    func matches(_ pattern: String) -> Bool {
      models.contains { $0.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    }
    if matches(#"\b(AVR|AVC|RX-|R-N|TX-|STR-|VSX-|DTR-|DRX-|NR1|SR[0-9])"#) { return true }

    switch device.profile {
    case "musicCast":
      return matches(#"\b(TSR-|HTR-|CX-A|XDA-|NP-S|WX[AC]-|MCR-|CRX-|CD-NT|TT-N)"#)
    case "eiscp":
      return matches(#"\b(DSX-|DTM-|CR-N|HT-R|NS-6|HM[78]|SC-LX|SX-N|NT-5)"#)
    case "bluos":
      return matches(#"\b(POWERNODE|NODE|VAULT|N[0-9]{3}|V[0-9]{3}|B(100|160|170|400)S|40 ST|Classic STREAM|Stream-XR|SOUND HUB|IMS-4|C ?[0-9]{3}|M ?[0-9]{2}|CI[- ]|Streaming (Pre-)?Amplifier)"#)
    case "heos":
      return matches(#"\b(HEOS (Drive|Amp|Link|AVR)|Home Amp|PMA-|MODEL (M[14]|40n|60n))"#)
    case "soundTouch":
      return matches(#"\b(SA-[45]|Stereo JC|Wireless Link|Acoustimass|Lifestyle (550|600|650)|(?:Lifestyle |CineMate |SoundTouch )(?:SoundTouch )?(220|235|520|525|535))"#)
    case "upnp":
      let brand = device.artworkManufacturer?.lowercased() ?? ""
      if brand.contains("wiim") || brand.contains("linkplay") || matches(#"\bWiiM\b"#) {
        return matches(#"\b(Amp|Mini|Pro|Ultra)\b"#)
      }
      return matches(#"\b(Amp|Connect|Sneaky DS|Akurate DSM)\b"#)
        || brand.contains("lumin")
    default: return false
    }
  }
}

struct Receiver {
  enum Connection: String {
    case connecting = "Connecting…"
    case connected = "Connected"
    case offline = "Stereo offline"
  }

  let device: ReceiverDevice
  let sources: [ReceiverInput]
  let actions: [String]
  var handsetControls: [HarmanHandsetControl] = []
  var connection: Connection = .connecting
  var online: Bool { connection == .connected }
  var infrared: InfraredStatus?
  var harmanVolume = HarmanVolume()
  var lastSource: String?
  var listening = ListeningActivity()
  var model: String { device.model }
  var speaker: Bool { device.profile == "mm" }
  var irWake: Bool { infrared?.phase == "linked" }
  var emitterLabel: String? { irWake ? infrared?.label : nil }
  var canWake: Bool { actions.contains("wake") || irWake }
  var lastPowerRequest: StereoPowerCommand?

  var powerButtonAction: StereoPowerCommand? {
    guard connection != .connecting else { return nil }
    guard online, actions.contains("standby") else { return canWake ? .wake : nil }
    guard canWake else { return .standby }
    if NetworkAudioAPI(rawValue: device.profile) != nil { return .toggle }
    // The IR handset can see only its blaster. Start with On until a power key has been sent.
    if let lastPowerRequest { return lastPowerRequest == .standby ? .wake : .standby }
    return device.handset == nil ? .standby : .wake
  }
}

@MainActor final class Remote: ObservableObject {
  @Published private(set) var receiver: Receiver?
  @Published private(set) var busy = false
  @Published private(set) var feedback: String?
  @Published private(set) var savedDevices: [ReceiverDevice] = []
  @Published private var stereoNames: [String: String]

  func displayName(for device: ReceiverDevice) -> String { stereoNames[device.id] ?? device.defaultDisplayName }

  @Published private var speakerPairs: [String: SpeakerPair]

  func speakerPair(for device: ReceiverDevice) -> SpeakerPair {
    speakerPairs[device.id] ?? SpeakerPair(device: device)
  }

  func saveSpeakerPair(_ settings: SpeakerPair, for device: ReceiverDevice) {
    guard receiver?.device.id == device.id else { return }
    var pair = settings
    pair.model = String(pair.model.trimmingCharacters(in: .whitespacesAndNewlines).prefix(96))
    speakerPairs[device.id] = pair == SpeakerPair(device: device) ? nil : pair
    defaults.set(try? JSONEncoder().encode(speakerPairs), forKey: "speakerPairs.v1")
  }

  func rename(_ device: ReceiverDevice, to name: String) {
    guard let current = receiver?.device, current.id == device.id else { return }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    stereoNames[device.id] = trimmed.isEmpty || trimmed == device.defaultDisplayName ? nil : trimmed
    defaults.set(stereoNames, forKey: "stereoNames.v1")
    setControlTarget(current)
  }
  var canWake: Bool { receiver?.canWake == true }

  private let discover: () async throws -> [ReceiverDevice]
  private let discoverBlasters: (Bool, Bool) async throws -> [LocalBlaster]
  private let defaults: UserDefaults
  private let widgetChanged: () -> Void
  private let commandSent: (String) -> Void
  private let controlDefaults: UserDefaults?
  private let monitor = NWPathMonitor()
  private var lastPath: NWPath?
  private struct ConnectionEpoch: Equatable {
    var operation = 0
    var path = 0
  }
  @Published private(set) var networkRevision = 0
  private var operation = 0
  private var epoch: ConnectionEpoch { ConnectionEpoch(operation: operation, path: networkRevision) }
  private var backgroundedAt: ContinuousClock.Instant?
  private var needsIdentityCheck = false
  private var nextPoll: ContinuousClock.Instant = .now
  private var nextCapabilityCheck: ContinuousClock.Instant = .now
  private static let resumeWindow: Duration = .seconds(15 * 60)
  private static let offlinePollInterval: Duration = .seconds(2)
  private var nextRediscovery = ContinuousClock.Instant.now
  private var hasStartedSetupDiscovery = false
  private var found: [ReceiverDevice] = []
  private var foundAt = Date.distantPast
  private var volumeStep: Task<Bool, Never>?
  private var feedbackTask: Task<Void, Never>?
  private static let harmanPressInterval = Duration.milliseconds(600)
  private var nextHarmanPress = ContinuousClock.Instant.now.advanced(by: Remote.harmanPressInterval)
  static let devicesKey = "savedStereos.v1"

  var hasPendingInfraredOffer: Bool {
    guard let state = receiver, state.infrared != nil, !state.irWake else { return false }
    return defaults.bool(forKey: "pendingInfraredOffer." + state.device.id)
  }

  func finishInfraredOffer(for id: String) {
    guard receiver?.device.id == id else { return }
    defaults.set(true, forKey: "infraredOfferSeen." + id)
    defaults.removeObject(forKey: "pendingInfraredOffer." + id)
  }

  init(defaults: UserDefaults = .standard, controlDefaults: UserDefaults? = nil,
       discover: @escaping () async throws -> [ReceiverDevice] = ReceiverNetwork.discover,
       discoverBlasters: @escaping (Bool, Bool) async throws -> [LocalBlaster] = DirectInfrared.discover,
       widgetChanged: @escaping () -> Void = {},
       commandSent: @escaping (String) -> Void = { _ in }) {
    self.discover = discover
    self.discoverBlasters = discoverBlasters
    self.defaults = defaults
    self.commandSent = commandSent
    self.widgetChanged = widgetChanged
    stereoNames = defaults.dictionary(forKey: "stereoNames.v1") as? [String: String] ?? [:]
    speakerPairs = defaults.data(forKey: "speakerPairs.v1").flatMap {
      try? JSONDecoder().decode([String: SpeakerPair].self, from: $0)
    } ?? [:]
    self.controlDefaults = controlDefaults
    restoreDevices()
    #if OTOHA_TEST_FIXTURES
    // The loopback fixtures drive path changes explicitly, independent of the Mac's Wi-Fi.
    if ProcessInfo.processInfo.environment["OTOHA_CONFORMANCE"] == "1" { return }
    #endif
    monitor.pathUpdateHandler = { [weak self] path in
      Task { @MainActor in
        guard let self else { return }
        if let lastPath = self.lastPath, lastPath != path {
          self.networkPathChanged(available: path.status == .satisfied)
        }
        self.lastPath = path
      }
    }
    monitor.start(queue: DispatchQueue(label: "otoha.wifi"))
  }
  deinit { monitor.cancel() }

  private func restoreDevices() {
    let last = LinkedStereo.device(in: defaults)
    if let data = defaults.data(forKey: Self.devicesKey) {
      savedDevices = (try? JSONDecoder().decode([ReceiverDevice].self, from: data)) ?? []
    } else {
      struct OldEquipment: Decodable { let device: ReceiverDevice? }
      let previous = defaults.data(forKey: "lastRemoteEquipment.v1").flatMap {
        try? JSONDecoder().decode(OldEquipment.self, from: $0)
      }
      let handsets = defaults.data(forKey: "infraredHandsets.v1").flatMap {
        try? JSONDecoder().decode([ReceiverDevice].self, from: $0)
      } ?? []
      let candidates = [last ?? previous?.device].compactMap { $0 } + handsets
      var ids = Set<String>()
      let devices = candidates.filter { snapshot($0) != nil && ids.insert($0.id).inserted }
      if !devices.isEmpty, (try? saveDevices(devices)) != nil {
        defaults.removeObject(forKey: "lastRemoteEquipment.v1")
        defaults.removeObject(forKey: "infraredHandsets.v1")
      }
      if let id = defaults.string(forKey: "pendingInfraredOffer.v1") {
        defaults.set(true, forKey: "pendingInfraredOffer." + id)
        defaults.removeObject(forKey: "pendingInfraredOffer.v1")
      }
    }
    if savedDevices.count == 1 { receiver = snapshot(savedDevices[0]) }
    setControlTarget(receiver?.device ?? savedDevices.first { $0.id == last?.id })
  }

  private func saveDevices(_ devices: [ReceiverDevice]) throws {
    guard devices != savedDevices else { return }
    defaults.set(try JSONEncoder().encode(devices), forKey: Self.devicesKey)
    savedDevices = devices
  }

  private func setControlTarget(_ device: ReceiverDevice?) {
    LinkedStereo.share(device, with: defaults)
    guard let controlDefaults else { return }
    let namesChanged = (controlDefaults.dictionary(forKey: "stereoNames.v1") as? [String: String] ?? [:]) != stereoNames
    if namesChanged { controlDefaults.set(stereoNames, forKey: "stereoNames.v1") }
    if let device {
      let irKey = "directIR." + device.id
      let binding = defaults.data(forKey: irKey)
      if controlDefaults.data(forKey: irKey) != binding { controlDefaults.set(binding, forKey: irKey) }
      let powerKey = "lastPowerRequest." + device.id
      if controlDefaults.string(forKey: powerKey) == nil, let legacyRequest = defaults.string(forKey: powerKey) {
        controlDefaults.set(legacyRequest, forKey: powerKey)
      }
    }
    let targetChanged = LinkedStereo.share(device, with: controlDefaults)
    if targetChanged || namesChanged { widgetChanged() }
  }

  func openDevice(_ id: String) {
    guard let device = savedDevices.first(where: { $0.id == id }), let state = snapshot(device) else { return }
    changeReceiver(to: state)
    setControlTarget(device)
  }

  func openLinkedStereo() {
    if receiver == nil, let last = LinkedStereo.device(in: defaults) { openDevice(last.id) }
  }

  func showDevices() {
    guard savedDevices.count > 1 else { return }
    changeReceiver(to: nil)
  }

  private func changeReceiver(to state: Receiver?) {
    nextCapabilityCheck = .now
    operation += 1
    nextRediscovery = .now
    nextPoll = .now
    needsIdentityCheck = false
    found = []
    feedbackTask?.cancel()
    feedback = nil
    receiver = state
  }

  func removeDevice(_ id: String) throws {
    guard savedDevices.contains(where: { $0.id == id }) else { return }
    try saveDevices(savedDevices.filter { $0.id != id })
    if savedDevices.isEmpty { hasStartedSetupDiscovery = false }
    for key in ["directIR.", "pendingInfraredOffer.", "infraredOfferSeen.", "lastPowerRequest.", "harmanVolume.v1."] {
      defaults.removeObject(forKey: key + id)
    }
    controlDefaults?.removeObject(forKey: "directIR." + id)
    controlDefaults?.removeObject(forKey: "lastPowerRequest." + id)
    if speakerPairs.removeValue(forKey: id) != nil {
      defaults.set(try? JSONEncoder().encode(speakerPairs), forKey: "speakerPairs.v1")
    }
    stereoNames[id] = nil
    defaults.set(stereoNames, forKey: "stereoNames.v1")
    controlDefaults?.set(stereoNames, forKey: "stereoNames.v1")
    RemoteArrangement.remove(id, defaults: defaults)
    if savedDevices.count == 1, let only = savedDevices.first {
      if receiver?.device.id != only.id { openDevice(only.id) }
    } else if receiver?.device.id == id {
      changeReceiver(to: nil)
    }
    if LinkedStereo.device(in: defaults)?.id == id { setControlTarget(nil) }
  }

  private func lastPowerRequest(for device: ReceiverDevice) -> StereoPowerCommand? {
    let key = "lastPowerRequest." + device.id
    return (controlDefaults?.string(forKey: key) ?? defaults.string(forKey: key)).flatMap(StereoPowerCommand.init(rawValue:))
  }

  private func snapshot(_ device: ReceiverDevice) -> Receiver? {
    let lastPower = lastPowerRequest(for: device)
    if device.profile == IRHandset.profile, let handset = device.handset, handset.valid {
      return Receiver(device: device, sources: [], actions: handset.actions, lastPowerRequest: lastPower)
    }
    if NetworkAudioAPI(rawValue: device.profile) != nil, let controls = device.networkControls {
      return Receiver(device: device, sources: controls.sources, actions: controls.actions)
    }
    guard let profile = HarmanCatalog.shared.profiles[device.profile] else { return nil }
    let sources = profile.sources.filter { device.supports(only: $0.only, excluding: $0.exclude) }
    let buttons = profile.handsetControls.filter { device.supports(only: $0.only, excluding: $0.exclude) }
    var result = Receiver(device: device, sources: sources,
                          actions: profile.keys.keys.filter { device.model == "HK 3770" || $0 != "harman" },
                          handsetControls: buttons, lastPowerRequest: device.usesReachabilityForPower ? nil : lastPower)
    if result.actions.contains("harman") { result.harmanVolume = .saved(for: device.id, in: defaults) }
    if device.infraredWake != nil {
      let ir = LinkedStereo.wakeBlaster(for: device, in: defaults)
      let label = ir?.label
      result.infrared = InfraredStatus(receiverId: device.id, phase: label == nil ? "idle" : "linked", label: label)
    }
    return result
  }

  func networkPathChanged(available: Bool = true) {
    networkRevision += 1
    nextRediscovery = .now
    if receiver?.online == true, available || backgroundedAt != nil {
      // iOS may update a usable route during a display or foreground transition.
      // Revalidate it immediately and gate writes on identity while that check runs.
      needsIdentityCheck = true
      clearDiscovery()
      nextPoll = .now
    } else { resetConnection() }
  }

  func enteredBackground(at now: ContinuousClock.Instant = .now) {
    guard backgroundedAt == nil else { return }
    backgroundedAt = now
    operation += 1 // Stop in-flight work, including any remaining presses in a multi-key command.
    needsIdentityCheck = receiver?.online == true
    clearDiscovery()
  }

  func becameActive(at now: ContinuousClock.Instant = .now) {
    if let backgroundedAt, backgroundedAt.duration(to: now) >= Self.resumeWindow || lastPath?.status == .unsatisfied {
      resetConnection()
      nextRediscovery = .now
    }
    backgroundedAt = nil
    if let device = receiver?.device, !device.usesReachabilityForPower, NetworkAudioAPI(rawValue: device.profile) == nil {
      receiver?.lastPowerRequest = lastPowerRequest(for: device)
    }
    if receiver?.online == false {
      receiver?.connection = .connecting
      nextPoll = .now
    }
  }

  private func resetConnection() {
    needsIdentityCheck = false
    nextPoll = .now
    if receiver?.online == true { receiver?.connection = .offline }
    receiver?.lastSource = nil
    clearDiscovery()
  }

  private func clearDiscovery() {
    found = []
    if let device = receiver?.device, receiver?.infrared != nil {
      receiver?.infrared = snapshot(device)?.infrared
    }
  }

  private func accept(_ device: ReceiverDevice) throws {
    guard var state = snapshot(device) else { throw RemoteError("This model isn’t supported.") }
    var devices = savedDevices
    if let legacy = devices.first(where: { $0.id != device.id && device.matchesLink($0) }) {
      // Reuse the saved room and its layout when its renderer is identified as a receiver.
      if let name = stereoNames.removeValue(forKey: legacy.id), stereoNames[device.id] == nil { stereoNames[device.id] = name }
      defaults.set(stereoNames, forKey: "stereoNames.v1")
      if let pair = speakerPairs.removeValue(forKey: legacy.id), speakerPairs[device.id] == nil { speakerPairs[device.id] = pair }
      defaults.set(try JSONEncoder().encode(speakerPairs), forKey: "speakerPairs.v1")
      RemoteArrangement.migrate(from: legacy.id, to: device.id, defaults: defaults)
      if devices.contains(where: { $0.id == device.id }) { devices.removeAll { $0.id == legacy.id } }
    }
    if let index = devices.firstIndex(where: { $0.id == device.id || device.matchesLink($0) }) {
      devices[index] = device
    } else {
      devices.append(device)
    }
    let addingAnother = devices.count > savedDevices.count && !savedDevices.isEmpty
    try saveDevices(devices)
    if addingAnother {
      showDevices()
      return
    }
    setControlTarget(device)
    state.connection = .connected
    needsIdentityCheck = false
    receiver = state
  }

  func linkHandset(_ device: ReceiverDevice) async throws {
    guard !busy, volumeStep == nil, device.profile == IRHandset.profile, let handset = device.handset, handset.valid else {
      throw RemoteError("Finish the current action, then choose the infrared remote.")
    }
    busy = true
    operation += 1
    let version = epoch
    defer { busy = false }
    let blaster = try await handset.resolve()
    try check(version)
    var linked = device
    linked.host = blaster.host
    linked.handset = IRHandset(blaster: blaster, signals: handset.signals)
    try accept(linked)
  }

  func locateDevices(at address: String? = nil,
                     waitForAccess: () async throws -> Void = LocalNetworkAccess.waitForDecision) async throws -> [ReceiverDevice] {
    guard !busy, volumeStep == nil else { throw RemoteError("Finish the current action and search again.") }
    busy = true
    operation += 1
    let searchOperation = operation
    defer { busy = false }
    found = []
    try await waitForAccess()
    try Task.checkCancellation()
    guard operation == searchOperation else { throw CancellationError() }
    let version = epoch
    let firstScan = address == nil && savedDevices.isEmpty && !hasStartedSetupDiscovery
    if firstScan { hasStartedSetupDiscovery = true }
    do {
      let devices = try await scanDevices(on: version, address: address)
      if !firstScan || !devices.isEmpty { return devices }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      guard operation == searchOperation, firstScan || epoch.path != version.path else { throw error }
    }
    // Some receivers miss the first request. Give them one more pass on the current route.
    return try await scanDevices(on: epoch, address: address)
  }

  private func scanDevices(on version: ConnectionEpoch, address: String?) async throws -> [ReceiverDevice] {
    try check(version)
    let devices: [ReceiverDevice]
    if let address { devices = try await ReceiverNetwork.find(at: address) } else { devices = try await discover() }
    try check(version)
    found = devices
    foundAt = Date()
    return devices
  }

  private func check(_ version: ConnectionEpoch) throws {
    try Task.checkCancellation()
    guard epoch == version else { throw RemoteError("The connection changed. Try again.") }
  }

  func linkDevice(_ id: String) async throws {
    guard !busy, volumeStep == nil, Date().timeIntervalSince(foundAt) < 120, let candidate = found.first(where: { $0.id == id }) else {
      throw RemoteError("Search again and choose your stereo.")
    }
    busy = true
    operation += 1
    let version = epoch
    defer { busy = false }
    let device: ReceiverDevice?
    if candidate.descriptionURL != nil {
      device = await ReceiverNetwork.identifyAtSavedAddress(candidate)
    } else {
      device = try await discover().first { $0.id == id }
    }
    guard var device, device.id == id, device.model == candidate.model, device.profile == candidate.profile, await ReceiverNetwork.online(device) else {
      throw RemoteError("Your stereo didn’t answer. Turn it on and search again.")
    }
    try check(version)
    device.rendererLink = candidate.rendererLink ?? device.rendererLink
    if device.rendererLink == nil && device.profile != "upnp" {
      // Manual native lookup has no SSDP descriptor. Verify an existing renderer
      // at this address before folding its saved room into the new native remote.
      for saved in savedDevices where saved.profile == "upnp" && saved.host == device.host {
        if let native = await ReceiverNetwork.identifyAtSavedAddress(saved),
           native.id == device.id, native.profile == device.profile, native.model == device.model {
          device.rendererLink = native.rendererLink
          break
        }
      }
      try check(version)
    }
    try accept(device)
    if device.infraredWake != nil, LinkedStereo.wakeBlaster(for: device, in: defaults) == nil, !defaults.bool(forKey: "infraredOfferSeen." + id) {
      defaults.set(true, forKey: "pendingInfraredOffer." + id)
    }
  }

  func pollWhileActive() async {
    while !Task.isCancelled {
      do { try await Task.sleep(until: nextPoll, clock: .continuous) } catch { return }
      let revision = networkRevision
      await refresh()
      guard !Task.isCancelled else { return }
      if networkRevision != revision { continue }
      let interval = receiver?.online == true ? .seconds(receiver?.device.profile == "bluos" ? 30 : 5) : Self.offlinePollInterval
      nextPoll = .now.advanced(by: interval)
    }
  }

  func refresh() async {
    let version = epoch
    guard backgroundedAt == nil, !Task.isCancelled, !busy, volumeStep == nil, let state = receiver else { return }
    defer {
      if version == epoch, !Task.isCancelled, receiver?.connection == .connecting {
        receiver?.connection = .offline
      }
    }
    if state.device.profile == IRHandset.profile, let handset = state.device.handset {
      let blaster = try? await handset.resolve()
      guard version == epoch, !Task.isCancelled else { return }
      if let blaster {
        var current = state.device
        current.host = blaster.host
        current.handset = IRHandset(blaster: blaster, signals: handset.signals)
        if current != state.device || !state.online { try? accept(current) }
      } else { receiver?.connection = .offline }
      return
    }
    // An output or group can become adjustable again while the remote stays open.
    let recheckControls = state.online && state.device.networkControls?.temporarilyRestricted == true && ContinuousClock.now >= nextCapabilityCheck
    if recheckControls { nextCapabilityCheck = .now.advanced(by: .seconds(30)) }
    let target: ReceiverDevice?
    if recheckControls && !needsIdentityCheck {
      target = await ReceiverNetwork.identifyAtSavedAddress(state.device)
    } else {
      target = state.online && !needsIdentityCheck ? state.device : await identify(state.device, throttleDiscovery: !state.online)
    }
    guard version == epoch, !Task.isCancelled else { return }
    let checkingPowerOnOpen = state.connection == .connecting && state.device.usesReachabilityForPower
    let retry = (state.online || checkingPowerOnOpen) && state.lastPowerRequest != .standby
    if let target, await probe(target, retry: retry, version: version) {
      guard version == epoch, !Task.isCancelled else { return }
      if !state.online || target != state.device { try? accept(target) }
      else {
        needsIdentityCheck = false
        if state.device.usesReachabilityForPower, state.lastPowerRequest == .standby {
          receiver?.lastPowerRequest = nil
          receiver?.listening.standby = false
        }
      }
      return
    }
    guard version == epoch, !Task.isCancelled, state.online else { return }
    if HarmanCatalog.shared.profiles[state.device.profile] != nil {
      defaults.removeObject(forKey: "lastPowerRequest." + state.device.id)
      controlDefaults?.removeObject(forKey: "lastPowerRequest." + state.device.id)
      receiver?.lastPowerRequest = nil
    }
    resetConnection()
  }

  private func probe(_ device: ReceiverDevice, retry: Bool, version: ConnectionEpoch) async -> Bool {
    if await ReceiverNetwork.online(device) { return true }
    guard retry, version == epoch, !Task.isCancelled else { return false }
    do { try await Task.sleep(for: .milliseconds(300)) } catch { return false }
    guard version == epoch else { return false }
    return await ReceiverNetwork.online(device)
  }

  private func identify(_ saved: ReceiverDevice, throttleDiscovery: Bool = false) async -> ReceiverDevice? {
    let version = epoch
    if let device = await ReceiverNetwork.identifyAtSavedAddress(saved) { return device }
    guard epoch == version, !Task.isCancelled else { return nil }
    // Check the saved address on every refresh. Only a search across the LAN needs a cooldown.
    if throttleDiscovery, ContinuousClock.now < nextRediscovery { return nil }
    let match = await withTaskGroup(of: ReceiverDevice?.self) { group in
      group.addTask { @MainActor in
        try? await self.discover().first { $0.matchesLink(saved) }
      }
      // Wi-Fi can recover after the first check, while discovery is still searching other hosts.
      if saved.descriptionURL != nil {
        group.addTask { @MainActor in
          while true {
            do { try await Task.sleep(for: Self.offlinePollInterval) } catch { return nil }
            guard self.epoch == version else { return nil }
            if let device = await ReceiverNetwork.identifyAtSavedAddress(saved) { return device }
          }
        }
      }
      let first = await group.next()
      group.cancelAll()
      return first ?? nil
    }
    guard epoch == version, !Task.isCancelled else { return nil }
    nextRediscovery = .now.advanced(by: .seconds(30))
    return match
  }

  @discardableResult func pressPower(for id: String) async -> Bool {
    guard let state = receiver, state.device.id == id, let action = state.powerButtonAction else { return false }
    return await send(state.device.usesReachabilityForPower ? "toggle" : action.rawValue)
  }

  @discardableResult func send(_ action: String, _ value: String? = nil, for deviceID: String? = nil) async -> Bool {
    guard backgroundedAt == nil, !busy, let state = receiver,
          deviceID == nil || deviceID == state.device.id else { return false }
    let canToggleOffline = state.device.usesReachabilityForPower && state.connection == .offline
    guard state.online || (state.canWake && (action == "wake" || (action == "toggle" && canToggleOffline))) else { return false }
    if action == "louder" || action == "quieter" {
      guard volumeStep == nil else { return false }
      let version = epoch
      let step = Task {
        guard epoch == version else { return false }
        return await perform(action, value, for: state.device.id)
      }
      volumeStep = step
      defer { volumeStep = nil }
      return await step.value
    }
    busy = true
    defer { busy = false }
    if let step = volumeStep {
      guard await step.value, !Task.isCancelled, receiver?.device.id == state.device.id, receiver?.online == true else { return false }
    }
    return await perform(action, value, for: state.device.id)
  }

  private func resolveHarmanPowerPress(_ state: Receiver, version: ConnectionEpoch) async throws -> (ReceiverDevice, StereoPowerCommand) {
    let match = await identify(state.device, throttleDiscovery: state.irWake)
    try check(version)
    if let match, await probe(match, retry: state.online && state.lastPowerRequest != .standby, version: version) {
      try check(version)
      if !state.online || match != state.device { try accept(match) }
      needsIdentityCheck = false
      return (match, .standby)
    }
    try check(version)
    receiver?.connection = .offline
    if let match { return (match, .wake) }
    guard state.irWake else { throw RemoteError("Couldn’t find this receiver on Wi-Fi to send Power on.") }
    return (state.device, .wake)
  }

  private func perform(_ requestedAction: String, _ value: String?, for id: String) async -> Bool {
    guard backgroundedAt == nil, var state = receiver, state.device.id == id, !Task.isCancelled else { return false }
    var action = requestedAction
    var device = state.device
    operation += 1
    let version = epoch
    var message = "Command sent."
    do {
      let checksHarmanPower = action == "toggle" && device.usesReachabilityForPower
      // Controls remain usable on a short return. Verify the identity before the first
      // write even if the user beats the next poll and DHCP has reassigned the IP.
      let infraredWake = action == "wake" && state.irWake
      if needsIdentityCheck, state.online, device.handset == nil, !infraredWake, !checksHarmanPower {
        let match = await identify(device)
        try check(version)
        guard let match else {
          resetConnection()
          throw RemoteError("Couldn’t find this stereo on Wi-Fi.")
        }
        if match != device {
          try accept(match)
          guard let updated = receiver else { return false }
          state = updated
        }
        needsIdentityCheck = false
        device = match
      }
      if checksHarmanPower {
        let (target, powerAction) = try await resolveHarmanPowerPress(state, version: version)
        try check(version)
        device = target
        action = powerAction.rawValue
      }
      let profile = HarmanCatalog.shared.profiles[device.profile]
      if device.profile == IRHandset.profile, let handset = device.handset {
        guard handset.actions.contains(action) else { return false }
        let blaster = try await handset.resolve()
        try check(version)
        try await handset.send(action, through: blaster)
        message = "Button press sent."
      } else if action == "wake", state.irWake, let ir = LinkedStereo.wakeBlaster(for: device, in: defaults) {
        if ir.kind == .itach { notify("Looking for your Global Caché blaster. This can take a minute.") }
        let current = try await DirectInfrared.resolve(ir)
        try check(version)
        try await DirectInfrared.operate(current, send: true)
        message = "Power on sent. Check your stereo."
      } else if let api = NetworkAudioAPI(rawValue: device.profile) {
        let target = state.online ? device : await identify(device)
        try check(version)
        guard let target else { throw RemoteError("Couldn’t find this stereo on Wi-Fi.") }
        if action == StereoPowerCommand.toggle.rawValue {
          action = try await api.powerIsOn(target) ? "standby" : "wake"
          try check(version)
        }
        try await api.send(action, value: value, to: target)
        try check(version)
        if action == "source" { receiver?.lastSource = value }
      } else if action == "wake", let profile, let key = profile.keys["wake"] {
        // A sleeping receiver may answer its descriptor before it answers a heartbeat.
        // Reidentify an offline target before sending to a potentially reassigned address.
        let target = state.online || checksHarmanPower ? device : await identify(device)
        try check(version)
        guard let target else { throw RemoteError("Couldn’t find this receiver on Wi-Fi to send Power on.") }
        _ = try await ReceiverNetwork.transmit(target, packets: [profile.packet(key)])
        message = "Power on sent over Wi-Fi. Check the receiver."
      } else if action == "harman" || action == "set-mode" {
        guard let profile, state.actions.contains("harman"), let key = profile.keys["harman"] else { return false }
        let target = value.flatMap(HarmanVolume.Mode.init(rawValue:))
        guard action != "set-mode" || target != nil else { return false }
        message = try await changeHarmanVolume(to: action == "set-mode" ? target : nil, state: state,
                                               packet: profile.packet(key), version: version)
        try check(version)
        notify(message)
        return true
      } else {
        guard let profile else { return false }
        var packets: [Data]
        if action == "source", let source = state.sources.first(where: { $0.id == value }), let wire = source.wire {
          packets = [profile.packet("source-selection", value: wire, zone: source.zone ?? "Main Zone")]
          if device.profile == "stereo" && source.id == "usb" { packets.append(profile.packet("source-selection", value: "iPod")) }
          message = source.name + " requested."
        } else if action == "speaker-volume", state.speaker, let level = value.flatMap(Int.init), (0...100).contains(level) {
          packets = [profile.packet("set_system_volume", value: String(level))]
          message = "Requested \(level)%."
        } else if let control = state.handsetControls.first(where: { $0.id == action }) {
          guard let packet = control.packet(for: profile, value: value) else { return false }
          packets = [packet]
          message = control.title + " requested."
        } else if state.actions.contains(action), let key = profile.keys[action] {
          packets = [profile.packet(key)]
          let name = ["mute-on": "Mute", "mute-off": "Unmute", "ok": "OK"][action] ?? action.capitalized
          message = name + " sent."
        } else { return false }
        _ = try await ReceiverNetwork.transmit(device, packets: packets)
        try check(version)
        if action == "source" { receiver?.lastSource = value }
      }
      try check(version)
      if action == "standby" || action == "wake" {
        if NetworkAudioAPI(rawValue: device.profile) == nil {
          if !device.usesReachabilityForPower {
            (controlDefaults ?? defaults).set(action, forKey: "lastPowerRequest." + device.id)
          }
          receiver?.lastPowerRequest = StereoPowerCommand(rawValue: action)
        }
        receiver?.lastSource = nil
        nextRediscovery = .now
      }
      receiver?.listening.sent(action, value: value)
      commandSent(action)
      if action != "louder" && action != "quieter" { notify(message) }
      return true
    } catch {
      guard receiver?.device.id == device.id else { return false }
      Diagnostics.report(error, during: .command, model: device.model)
      notify(RemoteError.forListener(error).message)
      return false
    }
  }

  func syncHarmanVolume(_ mode: HarmanVolume.Mode, cycle: HarmanVolume.Cycle, for id: String) -> Bool {
    guard !busy, let state = receiver, state.online, state.device.id == id, state.actions.contains("harman") else { return false }
    let volume = HarmanVolume(mode: mode, cycle: cycle)
    volume.save(for: id, in: defaults)
    receiver?.harmanVolume = volume
    // The owner may have just pressed the physical button to read the display.
    nextHarmanPress = .now.advanced(by: Self.harmanPressInterval)
    notify("Sound mode: " + mode.rawValue + ".")
    return true
  }

  private func changeHarmanVolume(to target: HarmanVolume.Mode?, state: Receiver, packet: Data,
                                  version: ConnectionEpoch) async throws -> String {
    let id = state.device.id
    var volume = state.harmanVolume
    var presses = 1
    if let target {
      guard let current = volume.mode else { throw RemoteError("Choose the sound mode shown on your stereo first.") }
      if current == target { return "Sound mode: " + current.rawValue + "." }
      presses = volume.cycle.next(after: current) == target ? 1 : 2
    }
    for _ in 0..<presses {
      try await Task.sleep(until: nextHarmanPress, clock: .continuous)
      try check(version)
      // A relaunch during the write must not restore the estimate from before this press.
      let pending = HarmanVolume(mode: nil, cycle: volume.cycle)
      pending.save(for: id, in: defaults)
      do {
        defer { nextHarmanPress = .now.advanced(by: Self.harmanPressInterval) }
        _ = try await ReceiverNetwork.transmit(state.device, packets: [packet])
        try check(version)
      } catch {
        Diagnostics.report(error, during: .command, model: state.model)
        if receiver?.device.id == id { receiver?.harmanVolume = pending }
        throw RemoteError("Check the mode on your stereo, then tap Match stereo display.")
      }
      volume.mode = volume.mode.map(volume.cycle.next)
      receiver?.listening.sent("harman", value: nil)
      commandSent("harman")
      volume.save(for: id, in: defaults)
      receiver?.harmanVolume = volume
    }
    return volume.mode.map { "Sound mode: " + $0.rawValue + "." } ?? "Next sound mode requested."
  }

  func configureInfrared(_ action: String, receiverId: String, id: String? = nil) async throws {
    guard !busy, volumeStep == nil, receiver?.infrared?.receiverId == receiverId,
          let device = receiver?.device, device.id == receiverId, let method = device.infraredWake else {
      throw RemoteError("Open infrared setup for the connected device again.")
    }
    busy = true
    defer { busy = false }
    operation += 1
    let version = epoch
    let key = "directIR." + device.id
    if action == "forget" {
      defaults.removeObject(forKey: key)
      controlDefaults?.removeObject(forKey: key)
      receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "idle")
      return
    }
    guard LinkedStereo.wakeBlaster(for: device, in: defaults) == nil else { throw RemoteError("Forget the linked blaster before adding another one.") }
    let previous = receiver?.infrared
    do {
      var choice: LocalBlaster
      if action == "search" || action == "itach" {
        receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "searching")
        let devices = try await discoverBlasters(action == "itach", method == .learnOn)
        try check(version)
        guard let first = devices.first else { throw RemoteError("No blasters found. Check the blaster’s power and Wi-Fi, then search again.") }
        if devices.count > 1 {
          receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "choose", devices: devices)
          return
        }
        choice = first
      } else if action == "select", previous?.phase == "choose", let candidate = previous?.devices?.first(where: { $0.id == id }) {
        choice = candidate
      } else if action == "learn", method == .learnOn, previous?.phase == "readyToLearn", let candidate = previous?.devices?.first {
        choice = candidate
      } else { throw RemoteError("Find your blaster again.") }
      if method == .learnOn {
        guard choice.canLearnPowerOn else { throw RemoteError("Choose a blaster that can learn infrared signals.") }
        if action != "learn" {
          receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "readyToLearn", devices: [choice])
          return
        }
        receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "preparing")
        choice.learnedOn = try await DirectInfrared.learnSignal(choice) {
          Task { @MainActor in
            guard self.epoch == version, self.receiver?.infrared?.phase == "preparing" else { return }
            self.receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "learning")
          }
        }
        choice.learnedForModel = device.model
      } else {
        receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "linking")
        try await DirectInfrared.operate(choice, send: false)
      }
      try check(version)
      let binding = try JSONEncoder().encode(choice)
      defaults.set(binding, forKey: key)
      controlDefaults?.set(binding, forKey: key)
      receiver?.infrared = InfraredStatus(receiverId: receiverId, phase: "linked", label: choice.label)
      finishInfraredOffer(for: receiverId)
    } catch {
      Diagnostics.report(error, during: .infrared, model: device.model)
      if version == epoch { receiver?.infrared = previous }
      throw error
    }
  }

  func notify(_ text: String) {
    feedbackTask?.cancel()
    feedback = text
    #if canImport(UIKit)
    UIAccessibility.post(notification: .announcement, argument: text)
    #endif
    feedbackTask = Task {
      try? await Task.sleep(for: .seconds(3))
      if !Task.isCancelled { feedback = nil }
    }
  }
}
