import SwiftUI

struct ReceiverSheet: View {
  let panel: Panel
  let equipment: Receiver?
  let arrangement: RemoteArrangement
  let editPage: () -> Void
  let saveControls: (RemoteModule, Set<String>) -> Void
  @EnvironmentObject private var remote: Remote
  @EnvironmentObject private var purchase: LifetimePurchase
  @Environment(\.dismiss) private var dismiss
  @Environment(\.usesSideToolbar) private var usesSideToolbar
  @Binding var addingDevice: Bool
  @State private var removingDevice: ReceiverDevice?
  @State private var selectedControls: Set<String>
  @State private var nameDraft = ""
  @State private var renaming = false
  @State private var showingAdFreeOffer = false
  @State private var modeCycle: HarmanVolume.Cycle

  init(
    panel: Panel, arrangement: RemoteArrangement, equipment: Receiver?, addingDevice: Binding<Bool>,
    editPage: @escaping () -> Void, saveControls: @escaping (RemoteModule, Set<String>) -> Void
  ) {
    self.panel = panel
    self.equipment = equipment
    _addingDevice = addingDevice
    self.arrangement = arrangement
    self.editPage = editPage
    self.saveControls = saveControls
    if let equipment, let module = panel.editedModule {
      let selected = arrangement.selectedControls(for: module, options: module.controlOptions(for: equipment))
      _selectedControls = State(initialValue: Set(selected.map(\.id)))
    } else {
      _selectedControls = State(initialValue: [])
    }
    _modeCycle = State(initialValue: equipment?.harmanVolume.cycle ?? .standard)
  }

  var body: some View {
    NavigationStack {
      Group {
        if panel == .addDevice {
          AddDeviceView(isRoot: true, onAdded: { dismiss() })
        } else if panel == .speakers, let equipment {
          SpeakerSettings(device: equipment.device)
        } else if isSetupPanel {
          ScrollView {
            VStack(alignment: .leading, spacing: 18) {
              switch panel {
              case .connection: connections
              case .infraredOffer: infraredOffer
              default: EmptyView()
              }
            }.padding(20).frame(maxWidth: 660).frame(maxWidth: .infinity)
          }.background(Palette.paper)
        } else {
          List {
            controlRows
            if panel.editedModule == nil, let note = remote.feedback {
              Text(note).contentTransition(.opacity).font(.footnote).foregroundStyle(.secondary)
            }
          }.animateChange(of: selectedControls).animateChange(of: remote.feedback)
            .scrollContentBackground(.hidden).background(Palette.paper)
        }
      }
      .foregroundStyle(Palette.ink)
      .safeAreaInset(edge: .bottom) { footer }
      .navigationTitle(panel == .connection && usesSideToolbar ? "" : title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if panel == .connection {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
              .accessibilityIdentifier("settings-close")
          }
          if usesSideToolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Add device", systemImage: "plus") { addingDevice = true }
            }
          }
        } else if panel == .infraredOffer && usesSideToolbar {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Continue without a blaster", systemImage: "forward.end", action: skipInfrared)
          }
        } else if !isSetupPanel {
          ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") {
              if let module = panel.editedModule { saveControls(module, selectedControls) }
              dismiss()
            } }
        }
      }
      .navigationDestination(isPresented: $addingDevice) {
        AddDeviceView(onAdded: { dismiss() })
      }
      .navigationDestination(isPresented: $showingAdFreeOffer) { AdSettings() }
      .alert("Rename stereo", isPresented: $renaming) {
        if let equipment {
          TextField(equipment.device.defaultDisplayName, text: $nameDraft)
          Button("Save") { remote.rename(equipment.device, to: nameDraft) }
          Button("Use default name") { remote.rename(equipment.device, to: "") }
        }
        Button("Cancel", role: .cancel) {}
      }
      .tint(Palette.controlTint)
    }
    .sensoryFeedback(.selection, trigger: selectedControls)
    .onChange(of: remote.receiver?.irWake) { _, linked in
      if panel == .infraredOffer && linked == true {
        remote.notify("Your blaster is ready to turn on your stereo.")
        dismiss()
      }
    }
    .interactiveDismissDisabled(panel == .infraredOffer)
    .alert("Remove device?", isPresented: Binding(
      get: { removingDevice != nil }, set: { if !$0 { removingDevice = nil } }
    ), presenting: removingDevice) { device in
      Button("Remove", role: .destructive) {
        do {
          try remote.removeDevice(device.id)
          dismiss()
        } catch { remote.notify(RemoteError.forListener(error).message) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { device in
      Text("This removes " + remote.displayName(for: device) + " and its saved remote from this iPhone.")
    }
  }

  private var isSetupPanel: Bool { [.connection, .addDevice, .infraredOffer].contains(panel) }

  @ViewBuilder private var controlRows: some View {
    switch panel {
    case .connection, .addDevice, .infraredOffer, .speakers: EmptyView()
    case .handset(let group):
      if let state = remote.receiver {
        if let module = RemoteModule.allCases.first(where: { $0.controlGroup == group }),
           module == .playback || module == .navigation {
          Section {
            ForEach(module.controlOptions(for: state).filter { module.commands.contains($0.id) }) { key in
              actionRow(key.title, nil, key.symbol, key.id)
            }
          }
        }
        if state.handsetControls.contains(where: { $0.group == group }) {
          HarmanControlRows(group: group, receiver: state).id(state.device.id)
        }
      }
    case .favorites(let module):
      if let equipment {
        Section {
          ForEach(module.controlOptions(for: equipment)) { option in
            let selected = selectedControls.contains(option.id)
            Button {
              if selected { selectedControls.remove(option.id) }
              else { selectedControls.insert(option.id) }
            } label: {
              HStack {
                Label(option.title, systemImage: option.symbol)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(selected ? Palette.controlTint : Palette.secondaryInk)
              }.contentShape(Rectangle())
            }
            .accessibilityLabel(option.title).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier((module == .inputs ? "quick-input-" : "pin-" + module.rawValue + "-") + option.id)
          }
        } header: {
          Text("\(selectedControls.count) selected").monospacedDigit().contentTransition(.opacity)
        } footer: {
          Text("Choose the controls to show on the " + module.name + " panel.")
        }
      }
    case .inputs:
      let sources = Source.available(equipment)
      let other = sources.filter { !arrangement.inputs.contains($0.id) }
      ForEach(other.isEmpty ? sources : other) { source in
        actionRow(source.name, source.detail, source.icon, "source", source.id)
      }
    case .mode:
      Section {
        Picker("Sound mode after Off", selection: $modeCycle) {
          ForEach(HarmanVolume.Cycle.allCases, id: \.self) { cycle in
            Text(cycle.afterOff.rawValue).tag(cycle)
          }
        }
      } footer: {
        Text(
          "Starting at Off, press Harman Volume once on your stereo’s remote. Choose the mode you see."
        )
      }
      Section {
        ForEach(modeCycle.modes, id: \.self) { mode in
          Button(mode.rawValue) {
            if let id = equipment?.device.id,
              remote.syncHarmanVolume(mode, cycle: modeCycle, for: id)
            {
              UISelectionFeedbackGenerator().selectionChanged()
              dismiss()
            }
          }.disabled(remote.busy || remote.receiver?.online != true)
        }
      } header: {
        Text("Mode on the front display")
      } footer: {
        Text(
          "Tap the mode shown on your stereo now. Repeat this step if you change modes with another remote."
        )
      }
    case .power:
      Section {
        if remote.canWake {
          actionRow(
            "Power on",
            remote.receiver?.irWake == true || remote.receiver?.device.handset != nil ? "Infrared blaster" : "Over home Wi-Fi",
            "power", "wake")
        }
        if remote.receiver?.actions.contains("standby") == true { actionRow("Standby", nil, "moon", "standby") }
        if remote.receiver?.actions.contains("sleep") == true {
          actionRow("Sleep timer", "Switch to the next timer setting", "timer", "sleep")
        }
      }
      if let setup = remote.receiver?.infrared {
        NavigationLink {
          InfraredSettings(receiverId: setup.receiverId)
        } label: {
          Label("Power on with a blaster", systemImage: "dot.radiowaves.left.and.right")
        }
      }
    }
  }

  private func skipInfrared() {
    guard let id = equipment?.device.id else { return }
    remote.finishInfraredOffer(for: id)
    dismiss()
  }

  @ViewBuilder private var infraredOffer: some View {
    if let equipment {
      InstrumentLabel("Optional · Power on")
      SetupTitle(
        title: "Turn on your stereo from Otoha.",
        detail: "If your " + equipment.model
          + " stops responding on Wi-Fi when it’s asleep, an infrared blaster can turn it on like your handheld remote.")
      BlasterPath(model: equipment.model, blaster: "BroadLink RM mini 3")
      PreparationRow(
        symbol: "dot.radiowaves.left.and.right", title: "Have a compatible blaster?",
        detail:
          "Place it facing your stereo. You can also add it later in Power settings.")
      NavigationLink {
        InfraredSettings(receiverId: equipment.device.id, skip: skipInfrared)
      } label: {
        Label("Connect a blaster", systemImage: "plus.circle").font(.headline).frame(
          minHeight: 44)
      }
    }
  }

  @ViewBuilder private var footer: some View {
    switch panel {
    case .infraredOffer where !usesSideToolbar:
      SetupFooter { SetupAction(title: "Continue without a blaster", action: skipInfrared) }
    default: EmptyView()
    }
  }

  private var title: String {
    switch panel {
    case .handset(let group): group.title
    case .speakers: "Speakers"
    case .power: "Power"
    case .mode: "Match the sound mode"
    case .inputs: "More inputs"
    case .favorites(let module): module.pickerTitle
    case .connection: "Settings"
    case .addDevice: remote.savedDevices.isEmpty ? "Remote setup" : "Add device"
    case .infraredOffer: "Power on with a blaster"
    }
  }

  private func beginRename(_ equipment: Receiver) {
    nameDraft = remote.displayName(for: equipment.device)
    renaming = true
  }

  @ViewBuilder private var connections: some View {
    if purchase.access == .free {
      Button { showingAdFreeOffer = true } label: {
        HStack(spacing: 14) {
          Image(systemName: "sparkles").font(.title2).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text("Go ad-free").font(RemoteType.display(24))
            Text("Remove banner ads for life").font(.subheadline)
          }
          Spacer(minLength: 4)
          Image(systemName: "chevron.right").font(.headline).accessibilityHidden(true)
        }
        .padding(16).foregroundStyle(Palette.face)
        .background(Palette.signal, in: RoundedRectangle(cornerRadius: 14))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("settings-go-ad-free")
    }
    if let equipment {
      ConnectionPlate(receiver: equipment, name: remote.displayName(for: equipment.device)).id(equipment.device.id)
      Button("Rename stereo", systemImage: "pencil") { beginRename(equipment) }.frame(minHeight: 44)
      NavigationLink {
        SpeakerSettings(device: equipment.device).navigationTitle("Speakers")
      } label: {
        Label("Speakers", systemImage: "hifispeaker.2").font(.headline).frame(minHeight: 44)
      }
      if let ir = equipment.infrared {
        NavigationLink {
          InfraredSettings(receiverId: ir.receiverId)
        } label: {
          Label("Power on with a blaster", systemImage: "dot.radiowaves.left.and.right")
            .font(.headline).frame(minHeight: 44)
        }
      }
      Button(action: editPage) {
        HStack {
          Label("Customize remote", systemImage: "slider.horizontal.3")
          Spacer()
          Image(systemName: "chevron.right")
        }.font(.headline).padding(15).background(
          Palette.card, in: RoundedRectangle(cornerRadius: 14))
      }.buttonStyle(.plain).accessibilityIdentifier("settings-customize-remote")
    }
    VStack(alignment: .leading, spacing: 8) {
      Text("Saved devices").font(.headline).accessibilityAddTraits(.isHeader)
      ForEach(remote.savedDevices) { device in
        HStack(spacing: 12) {
          StereoLabel(device: device, devices: remote.savedDevices)
          Spacer()
          Button(role: .destructive) { removingDevice = device } label: {
            Image(systemName: "minus.circle").frame(width: 44, height: 44)
          }.accessibilityLabel("Remove " + remote.displayName(for: device))
            .disabled(remote.busy)
        }.padding(.horizontal, 12).padding(.vertical, 5)
          .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
      }
      SetupAction(title: remote.savedDevices.isEmpty ? "Add a device" : "Add another device", symbol: "plus") {
        addingDevice = true
      }.accessibilityIdentifier("settings-add-device")
    }
    NavigationLink {
      AdSettings()
    } label: {
      Label("Ads & purchases", systemImage: "storefront").font(.headline).frame(minHeight: 44)
    }
    DiagnosticSharingSetting()
  }

  private func actionRow(
    _ title: String, _ detail: String?, _ icon: String, _ name: String, _ value: String? = nil
  ) -> some View {
    Button {
      Task {
        if await remote.send(name, value) { dismiss() }
      }
    } label: {
      HStack(spacing: 14) {
        Image(systemName: icon).frame(width: 24)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).foregroundStyle(.primary)
          if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
        Spacer()
      }.frame(minHeight: 44)
    }.disabled(
      remote.busy || (name == "wake" ? !remote.canWake : remote.receiver?.online != true))
  }
}

private struct AddDeviceView: View {
  var isRoot = false
  let onAdded: () -> Void
  @EnvironmentObject private var remote: Remote
  @Environment(\.dismiss) private var dismiss
  @Environment(\.sideToolbarEdge) private var sideToolbarEdge
  @Environment(\.scenePhase) private var scene
  private enum SearchPhase { case checkingAccess, searching, results, denied }
  @State private var phase = SearchPhase.checkingAccess
  @State private var searchTask: Task<Void, Never>?
  @State private var searchAddress: String?
  @State private var resumeSearch = false
  @State private var openedSettings = false
  @State private var teachingHandset = false
  @State private var savedNewHandset = false
  private var findingReceiver: Bool { phase == .checkingAccess || phase == .searching }
  @State private var address = ""
  @State private var receiverMessage = ""
  @State private var devices: [ReceiverDevice] = []
  @State private var selectedDeviceID: String?
  @State private var working = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) { searchResults }
        .padding(20).frame(maxWidth: 660).frame(maxWidth: .infinity)
    }
    .background(Palette.paper)
    .navigationTitle(remote.savedDevices.isEmpty ? "Remote setup" : "Add device")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(working)
    .toolbar {
      if isRoot {
        ToolbarItem(placement: .cancellationAction) {
          Button("Back", systemImage: "chevron.backward") { dismiss() }.disabled(working)
        }
      }
    }
    .animateChange(of: phase)
    .animateChange(of: selectedDeviceID)
    .animateChange(of: receiverMessage)
    .onAppear { startSearch() }
    .onDisappear { searchTask?.cancel() }
    .onChange(of: scene) { _, next in
      if next == .background {
        resumeSearch = phase == .denied || findingReceiver
        searchTask?.cancel()
      } else if next == .active, resumeSearch {
        resumeSearch = false
        startSearch(at: searchAddress)
      }
    }
    .onChange(of: phase == .denied && scene == .active) { _, deniedWhileActive in
      if deniedWhileActive && !openedSettings { openSettings() }
    }
    .interactiveDismissDisabled(working)
    .sensoryFeedback(.selection, trigger: selectedDeviceID) { _, selected in selected != nil }
    .sheet(isPresented: $teachingHandset, onDismiss: {
      if savedNewHandset { onAdded() }
    }) {
      IRHandsetSetup { device in
        try await remote.linkHandset(device)
        savedNewHandset = true
      }.sheetAtToolbarEdge(sideToolbarEdge)
    }
  }

  @ViewBuilder private var searchResults: some View {
    if remote.savedDevices.isEmpty { SetupProgress(step: 1) }
    SetupTitle(title: "Find your stereo.", detail: "Turn on your stereo and connect it to the same home network as your iPhone.")
    if devices.isEmpty { NetworkDiagram(searching: phase == .searching) }
    if findingReceiver {
      HStack(spacing: 14) {
        ProgressView().tint(Palette.controlTint)
        Text(phase == .checkingAccess ? "Tap Allow if iPhone asks for Local Network access." : "Searching your Wi-Fi…")
          .font(.headline)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
    } else if phase == .denied {
      VStack(alignment: .leading, spacing: 8) {
        Label("Local Network access is off", systemImage: "wifi.slash").font(.headline)
        Text("In Settings, turn on Local Network for Otoha Remote. Return here to find your stereo.")
          .font(.subheadline)
        Button("Open Otoha Remote settings", systemImage: "gearshape", action: openSettings)
          .font(.subheadline.bold()).frame(minHeight: 44)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
    } else if !devices.isEmpty {
      Text("Tap your stereo to connect.").font(.headline)
      ForEach(devices) { device in
        let selected = selectedDeviceID == device.id
        Button {
          connect(device.id)
        } label: {
          HStack(spacing: 12) {
            StereoLabel(device: device, devices: devices)
            Spacer(minLength: 2)
            if selected && working {
              ProgressView().accessibilityLabel("Connecting")
            } else {
              Image(systemName: "chevron.forward").foregroundStyle(Palette.ember)
            }
          }.padding(12).background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
              RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Palette.ember : .clear))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
          .disabled(working || remote.busy)
      }
    } else if receiverMessage.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Label("No stereos found", systemImage: "wifi.exclamationmark").font(.headline)
        Text("Check the stereo’s Wi-Fi or Ethernet connection, then search again.")
          .font(.subheadline)
      }
    }
    if !receiverMessage.isEmpty {
      Label(receiverMessage, systemImage: "exclamationmark.circle").font(.subheadline).contentTransition(.opacity)
        .accessibilityIdentifier("connectionError")
    }
    if !findingReceiver {
      SetupAction(title: "Search for my stereo again", symbol: "arrow.clockwise") {
        startSearch()
      }.disabled(working || remote.busy)
      Button("Copy my remote’s buttons", systemImage: "wave.3.right") { teachingHandset = true }
        .frame(minHeight: 44).disabled(working || remote.busy)
      NavigationLink("Supported devices") { CompatibilityView() }
      DisclosureGroup("Enter a stereo address") {
        HStack {
          TextField("Stereo address (e.g. 192.168.1.20)", text: $address)
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
          Button("Find") { startSearch(at: address) }
            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
        }.frame(minHeight: 44)
      }.disabled(working || remote.busy)
    }
  }

  private func connect(_ deviceID: String) {
    guard !working else { return }
    selectedDeviceID = deviceID
    working = true
    receiverMessage = ""
    Task {
      defer { working = false }
      do {
        try await remote.linkDevice(deviceID)
        onAdded()
      } catch {
        Diagnostics.report(error, during: .linking)
        receiverMessage = RemoteError.forListener(error).message
      }
    }
  }

  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    openedSettings = true
    UIApplication.shared.open(url, options: [:]) { opened in
      if !opened { receiverMessage = "Open Settings → Privacy & Security → Local Network and turn on Otoha Remote." }
    }
  }

  private func startSearch(at address: String? = nil) {
    guard !working else { return }
    searchAddress = address
    let previous = searchTask
    previous?.cancel()
    searchTask = Task {
      await previous?.value
      guard !Task.isCancelled else { return }
      await locate(at: address)
    }
  }

  private func locate(at address: String?) async {
    phase = .checkingAccess
    devices = []
    selectedDeviceID = nil
    receiverMessage = ""
    do {
      let found = try await remote.locateDevices(at: address) {
        try await LocalNetworkAccess.waitForDecision()
        try Task.checkCancellation()
        phase = .searching
      }
      phase = .results
      let saved = Set(remote.savedDevices.map(\.id))
      devices = found.filter { !saved.contains($0.id) }
      if devices.isEmpty, !found.isEmpty { receiverMessage = "All stereos found are already saved." }
      if UIAccessibility.isVoiceOverRunning {
        let summary = !receiverMessage.isEmpty ? receiverMessage : devices.isEmpty ? "No stereos found." : "Choose a stereo from the results."
        UIAccessibility.post(notification: .announcement, argument: summary)
      }
    } catch is CancellationError { return } catch is LocalNetworkAccess.Denied {
      guard !Task.isCancelled else { return }
      phase = .denied
    } catch {
      guard !Task.isCancelled else { return }
      phase = .results
      Diagnostics.report(error, during: .discovery)
      receiverMessage = RemoteError.forListener(error).message
    }
  }
}

private struct InfraredSettings: View {
  let receiverId: String
  @EnvironmentObject private var remote: Remote
  @Environment(\.usesSideToolbar) private var usesSideToolbar
  @State private var error = ""
  @State private var confirmForget = false
  var skip: (() -> Void)? = nil
  @State private var searchTask: Task<Void, Never>?

  private func submit(_ action: String, id: String? = nil) {
    error = ""
    searchTask = Task {
      do {
        try await remote.configureInfrared(action, receiverId: receiverId, id: id)
      } catch is CancellationError {
        return
      } catch {
        self.error = RemoteError.forListener(error).message
      }
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if let receiver = remote.receiver, let setup = receiver.infrared,
          setup.receiverId == receiverId
        {
          infraredSteps(setup, receiver: receiver)
        } else {
          Text("Infrared setup is unavailable for this device.")
        }
        if !error.isEmpty {
          Label(error, systemImage: "exclamationmark.circle").font(.subheadline)
        }
      }.padding(20).frame(maxWidth: 660).frame(maxWidth: .infinity)
    }
    .animateChange(of: remote.receiver?.infrared?.phase)
    .animateChange(of: error)
    .background(Palette.paper).disabled(remote.busy)
    .safeAreaInset(edge: .bottom) {
      if let skip, !usesSideToolbar {
        SetupFooter {
          Button("Continue without a blaster", action: skip).font(.headline).frame(minHeight: 44)
        }
      }
    }
    .onDisappear { searchTask?.cancel() }
    .navigationTitle("Power on with a blaster").navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if let skip, usesSideToolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Continue without a blaster", systemImage: "forward.end", action: skip)
        }
      }
    }
  }

  @ViewBuilder private func infraredSteps(_ setup: InfraredStatus, receiver: Receiver) -> some View
  {
    switch setup.phase {
    case "linked":
      SetupTitle(
        title: "Blaster connected.", detail: "Tap Power on in Otoha to turn on your stereo.")
      if let label = setup.label {
        BlasterPath(model: receiver.model, blaster: label)
        LabeledContent("Linked blaster", value: label)
      }
      Button("Forget blaster", role: .destructive) { confirmForget = true }
        .frame(minHeight: 44)
        .confirmationDialog("Forget this blaster?", isPresented: $confirmForget) {
          Button("Forget blaster", role: .destructive) { submit("forget") }
        } message: {
          Text("Otoha will try to turn on your stereo over Wi-Fi again.")
        }
    case "searching", "linking":
      SetupTitle(
        title: setup.phase == "searching" ? "Finding blasters…" : "Linking blaster…",
        detail: "Keep Otoha open while it checks your home network.")
      ProgressView()
    case "choose":
      SetupTitle(title: "Choose a blaster.", detail: "Select the one in sight of your stereo.")
      ForEach(setup.devices ?? []) { device in
        Button {
          submit("select", id: device.id)
        } label: {
          HStack(spacing: 12) {
            ModelPortrait(label: device.label).frame(width: 55, height: 50)
            VStack(alignment: .leading) {
              Text(device.label).font(.headline)
              if setup.devices?.filter({ $0.label == device.label }).count ?? 0 > 1 {
                Text("ID ending in " + String(device.id.suffix(6))).font(.caption)
              }
            }
            Spacer()
            Image(systemName: "chevron.right")
          }.padding(12).background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
      }
      Button("Search again") { submit("search") }.frame(minHeight: 44)
    case "readyToLearn":
      SetupTitle(
        title: "Teach it Power On.",
        detail:
          "Point your receiver’s remote at the blaster. Select AVR mode if your remote has it.")
      if let label = setup.devices?.first?.label {
        BlasterPath(model: receiver.model, blaster: label)
      }
      Text("Tap Learn Power On. Press On once when Otoha asks.")
      SetupAction(title: "Learn Power On", symbol: "waveform") { submit("learn") }
      Button("Choose another blaster") { submit("search") }.frame(minHeight: 44)
    case "preparing", "learning":
      SetupTitle(
        title: setup.phase == "preparing" ? "Getting ready…" : "Press Power On now.",
        detail: setup.phase == "preparing"
          ? "Keep the remote pointed at the blaster."
          : "Press the On button on your receiver’s remote once.")
      ProgressView(setup.phase == "preparing" ? "Preparing the blaster" : "Listening for Power On…")
    default:
      let learning = receiver.device.infraredWake == .learnOn
      SetupTitle(
        title: "Place your blaster.",
        detail: "Place it where it faces the front of your " + receiver.model + ".")
      BlasterPath(model: receiver.model, blaster: "BroadLink RM mini 3")
      PreparationRow(
        symbol: "wifi", title: "Connect the blaster to Wi-Fi",
        detail: "Use the manufacturer’s app to join the same network as your iPhone.")
      if learning {
        PreparationRow(
          symbol: "power", title: "Have the original remote ready",
          detail: "Your remote needs a separate On button for this step.")
      }
      Text("Using IRKit? Install offline-capable firmware before searching. Its original service has closed.").font(.footnote)
      DisclosureGroup("Compatible blasters and setup tips") {
        VStack(alignment: .leading, spacing: 8) {
          Text("For a BroadLink RM, turn off Lock device in the BroadLink app.")
          if !learning {
            Text(
              "Some IRKit, Nature Remo, Tasmota and ESPHome models can also turn on this stereo. See Supported devices for setup details."
            )
          }
        }.font(.subheadline).padding(.vertical, 8)
      }
      SetupAction(title: "Find a blaster", symbol: "magnifyingglass") { submit("search") }
      if LocalDiscovery.usesAnnouncements {
        Button("Find Global Caché blaster") { submit("itach") }.frame(minHeight: 44)
        Text("The search can take about a minute.").font(.footnote)
      }
    }
  }
}

private struct SpeakerSettings: View {
  let device: ReceiverDevice
  @EnvironmentObject private var remote: Remote
  @State private var model = ""

  var body: some View {
    let pair = remote.speakerPair(for: device)
    Form {
      Section {
        Toggle("Show a stereo pair", isOn: Binding(
          get: { pair.enabled },
          set: { enabled in
            var changed = remote.speakerPair(for: device)
            changed.enabled = enabled
            remote.saveSpeakerPair(changed, for: device)
          }))
      } footer: {
        Text("Show left and right speakers in this stereo’s illustrated listening room. This only changes the illustration.")
      }
      if pair.enabled {
        Section {
          TextField("Model name", text: $model)
            .onChange(of: model) { _, name in
              var changed = remote.speakerPair(for: device)
              changed.model = name
              remote.saveSpeakerPair(changed, for: device)
            }
        } header: {
          Text("Speaker model")
        } footer: {
          Text("Enter a model name for VoiceOver to use when you select either speaker. Leave it blank to use “speaker.”")
        }
      }
    }
    .onAppear { model = pair.model }
  }
}
