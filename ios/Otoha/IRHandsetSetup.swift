import SwiftUI

struct IRHandsetSetup: View {
  let onSave: (ReceiverDevice) async throws -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.usesSideToolbar) private var usesSideToolbar
  @State private var name = ""
  @State private var devices: [LocalBlaster] = []
  @State private var selected: LocalBlaster?
  @State private var signals: [String: Data] = [:]
  @State private var searched = false
  @State private var phase = ""
  @State private var message = ""
  @State private var task: Task<Void, Never>?
  @State private var operation = UUID()

  private let labels = ["louder": "Volume up", "quieter": "Volume down", "mute": "Mute",
                        "wake": "Power on", "standby": "Standby"]

  var body: some View {
    NavigationStack {
      Form {
        Section("Stereo") {
          TextField("Name your stereo", text: $name).disabled(task != nil)
        }
        Section("Infrared blaster") {
          if let selected {
            LabeledContent("Selected blaster", value: selected.label)
            Button("Change blaster") {
              self.selected = nil
              signals.removeAll()
              message = ""
            }.disabled(task != nil)
          } else {
            Text("A blaster copies your remote’s buttons. Connect a compatible BroadLink RM, IRKit or Nature Remo to your iPhone’s Wi-Fi. Place it facing the stereo.")
            Text("IRKit requires offline-capable firmware. Its original service has closed.").font(.footnote)
            Button(searched ? "Search again" : "Find a blaster", action: search).disabled(task != nil)
            ForEach(devices) { device in
              Button {
                selected = device
                message = ""
              } label: {
                VStack(alignment: .leading) {
                  Text(device.label)
                  if devices.filter({ $0.label == device.label }).count > 1 {
                    Text(device.host).font(.caption).foregroundStyle(.secondary)
                  }
                }
              }.disabled(task != nil)
            }
          }
        }
        if selected != nil {
          Section {
            ForEach(IRHandset.required, id: \.self) { key in learnRow(key) }
          } header: { Text("Required buttons") } footer: {
            Text("Choose a button. When prompted, point the original remote at the blaster and press the matching button once.")
          }
          Section {
            ForEach(IRHandset.optionalPower, id: \.self) { key in learnRow(key) }
          } header: { Text("Optional power buttons") } footer: {
            Text("Copy these if your remote has separate On and Standby buttons. If one button does both, skip this step.")
          }
        }
        if !phase.isEmpty {
          Section {
            HStack { ProgressView(); Text(phase).contentTransition(.opacity) }
            if phase != "Saving remote…" { Button("Cancel this step", action: cancel) }
          }
        }
        if !message.isEmpty { Text(message).contentTransition(.opacity).foregroundStyle(.secondary).accessibilityIdentifier("infraredSetupMessage") }
        if !usesSideToolbar {
          Section {
            Button("Save infrared remote", action: save)
              .disabled(task != nil || !canSave)
          }
        }
      }
      .animateChange(of: selected?.id)
      .animateChange(of: phase)
      .animateChange(of: message)
      .navigationTitle("Infrared remote").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", systemImage: "xmark") { cancel(); dismiss() }.disabled(phase == "Saving remote…")
        }
        if usesSideToolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Save infrared remote", systemImage: "checkmark", action: save)
              .disabled(task != nil || !canSave)
          }
        }
      }
    }.interactiveDismissDisabled(task != nil).onDisappear(perform: cancel)
  }

  private var canSave: Bool {
    guard let selected, (1...96).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count) else { return false }
    return IRHandset(blaster: selected, signals: signals).valid
  }

  private func learnRow(_ key: String) -> some View {
    HStack {
      Button {
        learn(key)
      } label: {
        HStack {
          Text(labels[key] ?? key)
          Spacer()
          Text(signals[key] == nil ? "Learn" : "Learn again").foregroundStyle(.secondary)
        }
      }.buttonStyle(.borderless)
      if signals[key] != nil {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Learned")
        if IRHandset.optionalPower.contains(key) {
          Button { signals.removeValue(forKey: key) } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless).accessibilityLabel("Remove " + (labels[key] ?? key))
        }
      }
    }.disabled(task != nil)
  }

  private func begin(_ status: String, work: @escaping @MainActor (UUID) async throws -> Void) {
    guard task == nil else { return }
    let id = UUID()
    operation = id
    message = ""
    phase = status
    task = Task { @MainActor in
      defer { if operation == id { task = nil; phase = "" } }
      do { try await work(id) }
      catch is CancellationError {}
      catch { if operation == id { message = RemoteError.forListener(error).message } }
    }
  }

  private func cancel() {
    operation = UUID()
    task?.cancel()
    task = nil
    phase = ""
  }

  private func search() {
    begin("Finding infrared blasters…") { id in
      let found = try await DirectInfrared.discover(learning: true).filter(IRHandset.supports)
      guard operation == id else { return }
      devices = found
      searched = true
      if found.isEmpty { message = "No blasters found that can copy buttons. Check that yours is on and connected to your home Wi-Fi." }
    }
  }

  private func learn(_ key: String) {
    guard let selected else { return }
    begin("Preparing the blaster…") { id in
      let current = try await DirectInfrared.resolve(selected)
      try Task.checkCancellation()
      let signal = try await DirectInfrared.learnSignal(current) {
        Task { @MainActor in
          if operation == id, task != nil { phase = "Point your remote at the blaster and press " + (labels[key] ?? key) + " once." }
        }
      }
      guard operation == id else { return }
      self.selected = current
      signals[key] = signal
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      message = (labels[key] ?? key) + " learned."
    }
  }

  private func save() {
    guard let selected else { return }
    begin("Saving remote…") { id in
      let device = try IRHandset(blaster: selected, signals: signals).device(named: name)
      try await onSave(device)
      if operation == id { dismiss() }
    }
  }
}
