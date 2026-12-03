import SwiftUI

struct SetupProgress: View {
  let step: Int
  var body: some View {
    HStack(spacing: 7) {
      ForEach(Array(["Prepare", "Connect", "Layout"].enumerated()), id: \.offset) { index, name in
        VStack(alignment: .leading, spacing: 5) {
          Capsule().fill(index <= step ? Palette.ember : Palette.ink.opacity(0.15)).frame(height: 3)
          Text(name).font(.caption.weight(index == step ? .bold : .medium))
            .foregroundStyle(index == step ? Palette.ink : Palette.controlTint)
        }
      }
    }.accessibilityElement(children: .ignore)
      .accessibilityLabel("Step \(step + 1) of 3, " + ["Prepare", "Connect", "Layout"][step])
  }
}

struct SetupTitle: View {
  let title: String
  var detail: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.largeTitle.weight(.bold)).tracking(-1.6)
        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
      if let detail {
        Text(detail).font(.subheadline).foregroundStyle(Palette.secondaryInk)
          .fixedSize(horizontal: false, vertical: true)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SetupAction: View {
  let title: String
  var symbol = "arrow.right"
  var busy = false
  let action: () -> Void
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    Button(action: action) {
      HStack {
        Text(title).font(.headline).contentTransition(.opacity)
        Spacer(minLength: 8)
        if busy {
          ProgressView().tint(Palette.paper)
        } else {
          Image(systemName: symbol).font(.headline)
        }
      }.padding(.horizontal, 19).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 52)
        .foregroundStyle(Palette.paper)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 15))
        .opacity(enabled ? 1 : 0.42)
        .animateChange(of: title).animateChange(of: busy)
    }.buttonStyle(.plain)
  }
}

struct SetupFooter<Content: View>: View {
  @ViewBuilder let content: () -> Content
  var body: some View {
    VStack(spacing: 0) {
      Divider()
      VStack(spacing: 5, content: content).frame(maxWidth: 620)
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 6)
    }.frame(maxWidth: .infinity).background(Palette.paper)
  }
}

struct PreparationRow: View {
  let symbol, title, detail: String
  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: symbol).font(.system(size: 18, weight: .medium))
        .foregroundStyle(Palette.controlTint).frame(width: 32, height: 31)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(Palette.secondaryInk)
      }
      Spacer(minLength: 0)
    }.accessibilityElement(children: .combine)
  }
}

struct SetupWelcome: View {
  let search: () -> Void
  let settings: () -> Void
  @EnvironmentObject private var remote: Remote
  @Environment(\.sideToolbarEdge) private var sideToolbarEdge
  @State private var teachingHandset = false
  @State private var modelState = ModelState.loading
  @State private var rear = false

  var body: some View {
    GeometryReader { area in
      if ConsoleSplit.usesConsole(in: area) {
        switch ConsoleSplit(in: area) {
        case .sideBySide(let width, let gap):
          HStack(spacing: gap) {
            guide.padding(12).frame(width: width)
            instructions
          }
        case .tabletop(let height, let gap):
          VStack(spacing: gap) {
            guide.padding(12).frame(height: height)
            instructions
          }
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            introduction
            guide.frame(height: min(235, max(130, area.size.height * 0.25)) + 34)
            preparation
          }.padding(.horizontal, 20).padding(.vertical, 14)
        }.safeAreaInset(edge: .bottom) { actions }
      }
    }
    .toolbar {
      if sideToolbarEdge != nil {
        ToolbarItem(placement: .topBarTrailing) { setupOptions }
      }
    }
    .sheet(isPresented: $teachingHandset) {
      IRHandsetSetup { device in try await remote.linkHandset(device) }
        .sheetAtToolbarEdge(sideToolbarEdge)
    }
  }

  private var instructions: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        introduction
        preparation
        actions
      }.padding(20)
    }.scrollBounceBehavior(.basedOnSize)
  }

  @ViewBuilder private var introduction: some View {
    HStack {
      OtohaSignature()
      Spacer()
      if sideToolbarEdge == nil { setupOptions.frame(width: 44, height: 44) }
    }
    SetupProgress(step: 0)
    SetupTitle(title: "Connect your stereo.", detail: "Connect your iPhone and stereo to the same home network. If your stereo only uses a handheld remote, an infrared blaster can send its button presses for you.")
    NavigationLink("Supported devices") { CompatibilityView() }
  }

  private var guide: some View {
    VStack(spacing: 0) {
      HardwareGuide(state: $modelState, rear: rear)
        .accessibilityHidden(true)
      HStack {
        Text("Example · HK 3770")
        Spacer()
        Text(rear ? "Rear panel" : "Front panel")
      }.font(.caption.monospaced()).padding(.horizontal, 12).frame(minHeight: 34)
        .foregroundStyle(Palette.phosphor).background(Palette.glass)
    }.clipShape(RoundedRectangle(cornerRadius: 12))
  }

  @ViewBuilder private var preparation: some View {
    Picker("Connection guide", selection: $rear) {
      Text("Power").tag(false)
      Text("Network").tag(true)
    }.pickerStyle(.segmented)
    PreparationRow(
      symbol: rear ? "cable.connector" : "power",
      title: rear ? "Connect to your home network" : "Turn on your stereo",
      detail: rear
        ? "Join your home Wi-Fi on your iPhone. Connect your stereo to the same router using Wi-Fi or a network cable."
        : "Press Power on the stereo or its remote. Check that the display lights up.")
    DiagnosticSharingSetting()
    if !rear {
      Button("Find the network cable port") { rear = true }
        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
    }
  }

  private var actions: some View {
    SetupFooter {
      SetupAction(title: "Find my stereo", symbol: "antenna.radiowaves.left.and.right", action: search)
      if sideToolbarEdge == nil {
        Button("Copy my remote’s buttons") { teachingHandset = true }.frame(minHeight: 44)
      }
    }
  }

  private var setupOptions: some View {
    Menu {
      Button("Settings", systemImage: "gearshape", action: settings)
      if sideToolbarEdge != nil {
        Button("Copy my remote’s buttons", systemImage: "wave.3.right") { teachingHandset = true }
      }
      NavigationLink("Ads & purchases") { AdSettings() }
      Link("Support", destination: URL(string: "https://otoharemote.com/support")!)
    } label: {
      Label("Setup options", systemImage: "ellipsis").labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
    }
  }
}

struct NetworkDiagram: View {
  let searching: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 10) {
      VStack(spacing: 7) {
        Image(systemName: "iphone").font(.system(size: 32, weight: .light)).frame(height: 49)
        InstrumentLabel("iPhone")
      }
      VStack(spacing: 4) {
        Image(systemName: "wifi").font(.headline)
          .symbolEffect(.pulse, isActive: searching && !reduceMotion)
        Canvas { context, size in
          var path = Path()
          path.move(to: CGPoint(x: 0, y: 1))
          path.addLine(to: CGPoint(x: size.width, y: 1))
          context.stroke(
            path, with: .color(Palette.apricot), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
        }.frame(height: 3)
      }.frame(maxWidth: .infinity).foregroundStyle(Palette.apricot)
      VStack(spacing: 7) {
        ModelPortrait(label: "HK 3770").frame(width: 103, height: 49)
        InstrumentLabel("Stereo")
      }
    }.foregroundStyle(.white).padding(.horizontal, 19).padding(.vertical, 13)
      .background(Palette.graphite, in: RoundedRectangle(cornerRadius: 15))
      .accessibilityHidden(true)
  }
}

struct BlasterPath: View {
  let model, blaster: String
  var body: some View {
    HStack(spacing: 8) {
      ModelPortrait(label: blaster).frame(maxWidth: 64)
      Image(systemName: "dot.radiowaves.right").foregroundStyle(Palette.graphite)
      ModelPortrait(label: model)
    }.padding(18).frame(height: 148).frame(maxWidth: .infinity)
      .background { BenchSurface() }.clipShape(RoundedRectangle(cornerRadius: 16))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("An infrared blaster faces the front of the stereo.")
  }
}

struct DiagnosticSharingSetting: View {
  @State private var sharing = Diagnostics.isSharing

  var body: some View {
    if Diagnostics.dsn != nil {
      Toggle(isOn: Binding(get: { sharing }, set: { value in
        Diagnostics.setSharing(value)
        sharing = Diagnostics.isSharing
      })) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Share error reports")
          Text("Send a report automatically when Otoha has a problem. You can turn this off anytime.")
            .font(.footnote).foregroundStyle(.secondary)
        }
      }
    }
  }
}
