import SwiftUI

struct HarmanControlRows: View {
  let group: HarmanControlGroup
  let receiver: Receiver
  @EnvironmentObject private var remote: Remote
  @State private var pending: HarmanHandsetControl?

  var body: some View {
    Section {
      ForEach(receiver.handsetControls.filter { $0.group == group }) { control in
        if control.id == "digit" {
          VStack(alignment: .leading, spacing: 10) {
            Text("Frequency keypad").font(.headline)
            Text("Press Direct entry, then enter the station digits. For 101.5 FM, enter 1015.")
              .font(.footnote).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
              ForEach(0..<4) { row in
                GridRow {
                  ForEach(0..<3) { column in
                    if row < 3 || column == 1 {
                      let digit = row == 3 ? 0 : row * 3 + column + 1
                      Button { send(control, String(digit)) } label: {
                        Text(String(digit))
                          .font(.body.monospacedDigit().weight(.medium))
                          .frame(maxWidth: .infinity, minHeight: 44)
                          .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
                          .contentShape(Rectangle())
                      }.accessibilityIdentifier("tuner-digit-" + String(digit))
                    } else { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                  }
                }
              }
            }.buttonStyle(.borderless)
          }.padding(.vertical, 4)
        } else if let maximum = control.maximum {
          HarmanLevelRow(control: control, maximum: maximum) { send(control, String($0)) }
        } else if let choices = control.choices {
          Menu {
            ForEach(choices, id: \.self) { choice in
              Button(choice) { send(control, choice) }
            }
          } label: {
            HStack {
              Label(control.title, systemImage: control.symbol)
              Spacer()
              Image(systemName: "chevron.up.chevron.down").font(.caption)
            }.frame(minHeight: 44)
          }.accessibilityIdentifier("hk-" + control.id)
        } else {
          Button {
            if control.confirmation != nil { pending = control }
            else { send(control) }
          } label: {
            Label(control.title, systemImage: control.symbol)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .contentShape(Rectangle())
          }.accessibilityIdentifier("hk-" + control.id)
        }
      }
    } footer: {
      if group == .sound && receiver.device.profile == "stereo" {
        Text("Each speaker button switches that pair on or off. Check A and B on the receiver display.")
      } else if group == .tuner && receiver.device.profile == "stereo" {
        Text("RDS information is available on 220–240 V models.")
      }
    }
    .disabled(!receiver.online || remote.busy)
    .confirmationDialog(pending?.title ?? "", isPresented: Binding(
      get: { pending != nil }, set: { if !$0 { pending = nil } }
    ), presenting: pending) { control in
      Button(control.title) { send(control) }
      Button("Cancel", role: .cancel) {}
    } message: { control in Text(control.confirmation ?? "") }
  }

  private func send(_ control: HarmanHandsetControl, _ value: String? = nil) {
    let deviceID = receiver.device.id
    Task { await remote.send(control.id, value, for: deviceID) }
  }
}

private struct HarmanLevelRow: View {
  let control: HarmanHandsetControl
  let maximum: Int
  let send: (Int) -> Void
  @State private var draft: Double

  init(control: HarmanHandsetControl, maximum: Int, send: @escaping (Int) -> Void) {
    self.control = control
    self.maximum = maximum
    self.send = send
    _draft = State(initialValue: maximum == 20 ? 10 : 0)
  }

  private var level: String {
    guard maximum == 20 else { return "\(Int(draft))%" }
    let offset = Int(draft) - 10
    return offset > 0 ? "+\(offset)" : String(offset)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Label(control.title, systemImage: control.symbol)
        Spacer()
        Button("Set \(level)") { send(Int(draft)) }
          .buttonStyle(.borderless).font(.body.monospacedDigit()).frame(minHeight: 44)
          .accessibilityLabel("Set \(control.title.lowercased()) to \(level)")
          .accessibilityIdentifier("hk-" + control.id)
      }
      Slider(value: $draft, in: 0...Double(maximum), step: 1)
        .accessibilityLabel("Requested " + control.title.lowercased()).accessibilityValue(level)
    }
  }
}
