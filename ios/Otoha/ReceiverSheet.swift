import SwiftUI

struct ReceiverSheet: View {
  let panel: Panel
  let equipment: Receiver?
  let arrangement: RemoteArrangement
  let editPage: () -> Void
  let saveInputs: (Set<String>) -> Void
  @EnvironmentObject private var remote: Remote
  @Environment(\.dismiss) private var dismiss
  @State private var hasSearched = false
  @State private var teachingHandset = false
  @State private var savedNewHandset = false
  @State private var findingReceiver = false
  @State private var address = ""
  @State private var receiverMessage = ""
  @State private var devices: [ReceiverDevice] = []
  @State private var selectedDeviceID: String?
  @State private var working = false
  @State private var selectedInputs: Set<String>
  @State private var nameDraft = ""
  @State private var renaming = false
  @State private var modeCycle: HarmanVolume.Cycle

  init(
    panel: Panel, arrangement: RemoteArrangement, equipment: Receiver?, editPage: @escaping () -> Void, saveInputs: @escaping (Set<String>) -> Void
  ) {
    self.panel = panel
    self.equipment = equipment
    self.arrangement = arrangement
    self.editPage = editPage
    self.saveInputs = saveInputs
    _selectedInputs = State(initialValue: Set(arrangement.quickInputs(for: equipment).map(\.id)))
    _modeCycle = State(initialValue: equipment?.harmanVolume.cycle ?? .standard)
  }

  var body: some View {
    NavigationStack {
      Group {
        if isSetupPanel {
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
            if panel != .quickInputs, let note = remote.feedback {
              Text(note).font(.footnote).foregroundStyle(.secondary)
            }
          }.scrollContentBackground(.hidden).background(Palette.paper)
        }
      }
      .foregroundStyle(Palette.ink)
      .safeAreaInset(edge: .bottom) { footer }
      .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if panel == .connection {
          ToolbarItem(placement: .cancellationAction) {
            Button(panel == .connection && equipment == nil ? "Back" : "Close") { dismiss() }
              .disabled(working)
          }
        } else if !isSetupPanel {
          ToolbarItem(placement: .confirmationAction) { Button("Done") {
              if panel == .quickInputs { saveInputs(selectedInputs) }
              dismiss()
            } }
        }
      }
      .task {
        if panel == .connection && equipment == nil { await locate() }
      }
      .tint(Palette.controlTint)
    }
    .sensoryFeedback(.selection, trigger: selectedInputs)
    .sensoryFeedback(.selection, trigger: selectedDeviceID) { _, selected in selected != nil }
    .onChange(of: remote.receiver?.irWake) { _, linked in
      if panel == .infraredOffer && linked == true {
        remote.notify("IR blaster connected for Power On.")
        dismiss()
      }
    }
    .sheet(isPresented: $teachingHandset, onDismiss: {
      if savedNewHandset { dismiss() }
    }) {
      IRHandsetSetup { device in
        try await remote.linkHandset(device)
        savedNewHandset = true
      }
    }
    .interactiveDismissDisabled(working || panel == .infraredOffer)
  }

  private var isSetupPanel: Bool { [.connection, .infraredOffer].contains(panel) }

  @ViewBuilder private var controlRows: some View {
    switch panel {
    case .connection, .infraredOffer: EmptyView()
    case .quickInputs:
      Section {
        ForEach(Source.available(equipment)) { source in
          let selected = selectedInputs.contains(source.id)
          Button {
            if selected { selectedInputs.remove(source.id) }
            else if selectedInputs.count < RemoteArrangement.quickInputLimit { selectedInputs.insert(source.id) }
          } label: {
            HStack {
              Label(source.name, systemImage: source.icon)
              Spacer()
              Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? Palette.controlTint : Palette.secondaryInk)
            }.contentShape(Rectangle())
          }
          .disabled(!selected && selectedInputs.count >= RemoteArrangement.quickInputLimit)
          .accessibilityLabel(source.name).accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("quick-input-" + source.id)
        }
      } header: {
        Text("\(selectedInputs.count) of \(RemoteArrangement.quickInputLimit) selected")
      } footer: {
        Text("Other inputs stay in More.")
      }
    case .inputs:
      let sources = Source.available(equipment)
      let other = sources.filter { !arrangement.inputs.contains($0.id) }
      ForEach(other.isEmpty ? sources : other) { source in
        actionRow(source.name, source.detail, source.icon, "source", source.id)
      }
    case .mode:
      Section {
        Picker("Mode after Off", selection: $modeCycle) {
          ForEach(HarmanVolume.Cycle.allCases, id: \.self) { cycle in
            Text(cycle.afterOff.rawValue).tag(cycle)
          }
        }
      } footer: {
        Text(
          "If the modes advance in a different order on your receiver, choose the mode one press after Off."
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
          "Tap the mode you see to save it for this receiver. Otoha tracks its own presses. Sync again if the display changes with another remote."
        )
      }
    case .power:
      Section {
        if remote.canWake {
          actionRow(
            "Power on",
            remote.receiver?.irWake == true || remote.receiver?.device.handset != nil ? "Infrared blaster" : "Try network wake",
            "power", "wake")
        }
        if remote.receiver?.actions.contains("standby") == true { actionRow("Standby", nil, "moon", "standby") }
        if remote.receiver?.actions.contains("sleep") == true {
          actionRow("Sleep timer", "Advance the receiver timer", "timer", "sleep")
        }
      }
      if let setup = remote.receiver?.infrared {
        NavigationLink {
          InfraredSettings(receiverId: setup.receiverId)
        } label: {
          Label("Infrared wake", systemImage: "dot.radiowaves.left.and.right")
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
        title: "Wake it from standby.",
        detail: "If your " + equipment.model
          + " drops off Wi-Fi in standby, an IR blaster can send its Power On signal.")
      BlasterPath(model: equipment.model, blaster: "BroadLink RM mini 3")
      PreparationRow(
        symbol: "dot.radiowaves.left.and.right", title: "Have a compatible blaster?",
        detail:
          "Place it in sight of the stereo. You can also add it later under Power → Infrared wake.")
      NavigationLink {
        InfraredSettings(receiverId: equipment.device.id, skip: skipInfrared)
      } label: {
        Label("Connect an IR blaster", systemImage: "plus.circle").font(.headline).frame(
          minHeight: 44)
      }
    }
  }

  @ViewBuilder private var footer: some View {
    switch panel {
    case .connection:
      if selectedDeviceID != nil {
        SetupFooter {
          SetupAction(
            title: working ? "Connecting…" : "Connect to stereo", busy: working, action: connect
          )
          .disabled(findingReceiver || working || remote.busy)
        }
      }
    case .infraredOffer:
      SetupFooter { SetupAction(title: "Continue without a blaster", action: skipInfrared) }
    default: EmptyView()
    }
  }

  private var title: String {
    switch panel {
    case .power: "Power"
    case .mode: "Sync Harman Volume"
    case .inputs: "More inputs"
    case .quickInputs: "Select quick inputs"
    case .connection: equipment == nil ? "Remote setup" : "Settings"
    case .infraredOffer: "Infrared wake"
    }
  }
  @ViewBuilder private var connections: some View {
    if let equipment {
      ConnectionPlate(receiver: equipment, name: remote.displayName(for: equipment.device)).id(equipment.device.id)
      Button("Rename stereo", systemImage: "pencil") {
        nameDraft = remote.displayName(for: equipment.device)
        renaming = true
      }.frame(minHeight: 44)
        .alert("Rename stereo", isPresented: $renaming) {
          TextField(equipment.device.defaultDisplayName, text: $nameDraft)
          Button("Save") { remote.rename(equipment.device, to: nameDraft) }
          Button("Use default name") { remote.rename(equipment.device, to: "") }
          Button("Cancel", role: .cancel) {}
        }
      if let ir = equipment.infrared {
        NavigationLink {
          InfraredSettings(receiverId: ir.receiverId)
        } label: {
          Label("Infrared wake", systemImage: "dot.radiowaves.left.and.right")
            .font(.headline).frame(minHeight: 44)
        }
      }
      NavigationLink {
        AdSettings()
      } label: {
        Label("Ads & purchases", systemImage: "storefront").font(.headline).frame(minHeight: 44)
      }
      Button(action: editPage) {
        HStack {
          Label("Customize remote", systemImage: "slider.horizontal.3")
          Spacer()
          Image(systemName: "chevron.right")
        }.font(.headline).padding(15).background(
          Palette.card, in: RoundedRectangle(cornerRadius: 14))
      }.buttonStyle(.plain)
      SetupTitle(
        title: "Switch stereo.", detail: "Search your home network to link another device.")
    } else {
      SetupProgress(step: 1)
      SetupTitle(
        title: "Find your stereo.",
        detail: findingReceiver
          ? "Allow Local Network access if your iPhone asks."
          : devices.isEmpty
            ? "Your stereo and iPhone need to share a home network."
            : "Tap the stereo you want to control.")
    }

    if equipment == nil && devices.isEmpty {
      NetworkDiagram(searching: findingReceiver)
    }
    if findingReceiver {
      HStack(spacing: 14) {
        ProgressView().tint(Palette.controlTint)
        Text("Searching your Wi-Fi…").font(.headline)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
    } else if !devices.isEmpty {
      InstrumentLabel("On your network")
      ForEach(devices) { device in
        let selected = selectedDeviceID == device.id
        Button {
          selectedDeviceID = device.id
          receiverMessage = ""
        } label: {
          HStack(spacing: 12) {
            ModelPortrait(label: HardwareArt.label(for: device)).frame(width: 65, height: 48)
            VStack(alignment: .leading, spacing: 2) {
              Text(remote.displayName(for: device)).font(.headline)
              if device.model != remote.displayName(for: device) {
                Text(device.model).font(.subheadline).foregroundStyle(Palette.secondaryInk)
              }
              if devices.filter({ remote.displayName(for: $0) == remote.displayName(for: device) && $0.model == device.model }).count > 1 {
                Text("ID ending in " + String(device.id.suffix(6))).font(.caption)
              }
            }
            Spacer(minLength: 2)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(
              Palette.ember)
          }.padding(12).background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
              RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Palette.ember : .clear))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
          .disabled(working || remote.busy)
      }
    } else if hasSearched && receiverMessage.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Label("No stereos found", systemImage: "wifi.exclamationmark").font(.headline)
        Text(
          "Check that the stereo is on. In iPhone Settings, allow Otoha Remote under Privacy & Security → Local Network."
        )
        .font(.subheadline)
        if let url = URL(string: UIApplication.openSettingsURLString) {
          Link("Open Otoha Remote settings", destination: url).font(.subheadline.bold()).frame(
            minHeight: 44)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
    }
    if equipment != nil { DiagnosticSharingSetting() }
    if !receiverMessage.isEmpty {
      Label(receiverMessage, systemImage: "exclamationmark.circle").font(.subheadline)
        .accessibilityIdentifier("connectionError")
    }
    if !findingReceiver {
      if devices.isEmpty {
        SetupAction(
          title: hasSearched ? "Search again" : "Search for devices", symbol: "arrow.clockwise"
        ) {
          Task { await locate() }
        }.disabled(working || remote.busy)
      } else {
        Button("Search again", systemImage: "arrow.clockwise") { Task { await locate() } }
          .frame(minHeight: 44).disabled(working || remote.busy)
      }
      if !remote.savedHandsets.isEmpty {
        DisclosureGroup("Saved infrared stereos") {
          ForEach(remote.savedHandsets) { handset in
            Button(remote.displayName(for: handset)) {
              Task {
                do { try await remote.linkHandset(handset); dismiss() }
                catch { receiverMessage = error.localizedDescription }
              }
            }.frame(minHeight: 44)
          }
        }.disabled(working || remote.busy)
      }
      Button("Teach an infrared remote", systemImage: "wave.3.right") { teachingHandset = true }
        .frame(minHeight: 44).disabled(working || remote.busy)
      NavigationLink("Supported devices") { CompatibilityView() }
      DisclosureGroup("Find by IP address") {
        HStack {
          TextField("IPv4 address or device description URL", text: $address)
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
          Button("Find") { Task { await locate(at: address) } }
            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
        }.frame(minHeight: 44)
      }.disabled(working || remote.busy)
    }
  }

  private func connect() {
    guard let selectedDeviceID, !working else { return }
    working = true
    receiverMessage = ""
    Task {
      defer { working = false }
      do {
        try await remote.linkDevice(selectedDeviceID)
        dismiss()
      } catch {
        Diagnostics.report(error, during: .linking)
        receiverMessage = error.localizedDescription
      }
    }
  }

  private func locate(at address: String? = nil) async {
    guard !findingReceiver, !working else { return }
    hasSearched = true
    findingReceiver = true
    devices = []
    selectedDeviceID = nil
    receiverMessage = ""
    defer { findingReceiver = false }
    do {
      devices = try await remote.locateDevices(at: address)
      if UIAccessibility.isVoiceOverRunning {
        let summary = devices.isEmpty ? "No stereos found." : "Choose a stereo from the results."
        UIAccessibility.post(notification: .announcement, argument: summary)
      }
    } catch is CancellationError { return } catch {
      Diagnostics.report(error, during: .discovery)
      receiverMessage = error.localizedDescription
    }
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

private struct InfraredSettings: View {
  let receiverId: String
  @EnvironmentObject private var remote: Remote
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
        self.error = error.localizedDescription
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
    .background(Palette.paper).disabled(remote.busy)
    .safeAreaInset(edge: .bottom) {
      if let skip {
        SetupFooter {
          Button("Continue without a blaster", action: skip).font(.headline).frame(minHeight: 44)
        }
      }
    }
    .onDisappear { searchTask?.cancel() }
    .navigationTitle("Infrared wake").navigationBarTitleDisplayMode(.inline)
  }

  @ViewBuilder private func infraredSteps(_ setup: InfraredStatus, receiver: Receiver) -> some View
  {
    switch setup.phase {
    case "linked":
      SetupTitle(
        title: "Blaster connected.", detail: "Power on sends your receiver’s infrared On signal.")
      if let label = setup.label {
        BlasterPath(model: receiver.model, blaster: label)
        LabeledContent("Linked blaster", value: label)
      }
      Button("Forget blaster", role: .destructive) { confirmForget = true }
        .frame(minHeight: 44)
        .confirmationDialog("Forget this blaster?", isPresented: $confirmForget) {
          Button("Forget blaster", role: .destructive) { submit("forget") }
        } message: {
          Text("Power on will use network wake again.")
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
              Text("ID ending in " + String(device.id.suffix(6))).font(.caption)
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
      Text("Tap Learn Power On. Wait for the listening prompt before pressing the remote.")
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
        detail: "Give its infrared light a clear path to the front of your " + receiver.model + ".")
      BlasterPath(model: receiver.model, blaster: "BroadLink RM mini 3")
      PreparationRow(
        symbol: "wifi", title: "Connect the blaster to Wi-Fi",
        detail: "Use the manufacturer’s app to join the same network as your iPhone.")
      if learning {
        PreparationRow(
          symbol: "power", title: "Have the original remote ready",
          detail: "The blaster will learn the signal from a dedicated On button.")
      }
      DisclosureGroup("Compatible blasters and setup tips") {
        VStack(alignment: .leading, spacing: 8) {
          Text("For a BroadLink RM, turn off Lock device in the BroadLink app.")
          if !learning {
            Text(
              "IRKit, local Nature Remo, configured Tasmota IR and ESPHome emitters can also send the built-in On signal."
            )
          }
        }.font(.subheadline).padding(.vertical, 8)
      }
      SetupAction(title: "Find a blaster", symbol: "magnifyingglass") { submit("search") }
      if LocalDiscovery.usesAnnouncements {
        Button("Find Global Caché IR hardware") { submit("itach") }.frame(minHeight: 44)
        Text("Discovery can take about a minute.").font(.footnote)
      }
    }
  }
}
