import SwiftUI

enum HardwareArt {
  private static func key(_ label: String) -> String {
    label.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .lowercased().filter { $0.isLetter || $0.isNumber || $0 == "+" }
  }

  private static let catalog: [String: String] = {
    guard
      let url = Bundle.main.url(
        forResource: "catalog", withExtension: "json", subdirectory: "hardware"),
      let data = try? Data(contentsOf: url),
      let labels = try? JSONDecoder().decode([String: String].self, from: data)
    else { return [:] }
    var lookup = [String: String]()
    for (label, asset) in labels { lookup[key(label)] = asset }
    return lookup
  }()

  static func asset(_ label: String) -> String? {
    // Bonjour names append an instance name after the manufacturer's family.
    let family = label.components(separatedBy: " · ").first ?? label
    return catalog[key(label)] ?? catalog[key(family)]
  }

  static func label(for device: ReceiverDevice) -> String {
    let identities = [device.artworkModelNumber, device.model].compactMap { $0 }
    if let manufacturer = device.artworkManufacturer {
      for identity in identities {
        let label = manufacturer + " " + identity
        if asset(label) != nil { return label }
      }
    }
    // A bare marketing term from an unidentified renderer cannot identify its chassis.
    let generic = ["amp", "mini", "pro", "proplus", "ultra", "sound", "one", "node"]
    return identities.first { !generic.contains(key($0)) && asset($0) != nil } ?? ""
  }

  static func label(brand: String, model: String) -> String {
    let qualified = brand + " " + model
    return asset(qualified) == nil ? model : qualified
  }

  static func portrait(_ label: String) -> UIImage? {
    guard let asset = asset(label) else { return nil }
    return UIImage(named: "hardware/\(asset).webp")
  }
}

struct ModelPortrait: View {
  let label: String
  var body: some View {
    Group {
      if let art = HardwareArt.portrait(label) {
        Image(uiImage: art).resizable().interpolation(.high).scaledToFit()
      } else {
        Image(systemName: "hifispeaker").resizable().scaledToFit().padding()
      }
    }.accessibilityHidden(true)
  }
}

struct StereoLabel: View {
  let device: ReceiverDevice
  let devices: [ReceiverDevice]
  var portraitWidth: CGFloat = 65
  @EnvironmentObject private var remote: Remote

  var body: some View {
    let name = remote.displayName(for: device)
    ModelPortrait(label: HardwareArt.label(for: device))
      .frame(width: portraitWidth, height: portraitWidth * 0.74)
    VStack(alignment: .leading, spacing: 3) {
      Text(name).font(.headline)
      if device.model != name {
        Text(device.model).font(.subheadline).foregroundStyle(Palette.secondaryInk)
      }
      if devices.contains(where: { $0.id != device.id && $0.model == device.model && remote.displayName(for: $0) == name }) {
        Text("ID ending in " + device.id.suffix(6)).font(.caption)
      }
    }
  }
}

struct DeviceSelectionView: View {
  let settings: () -> Void
  @Environment(\.sideToolbarEdge) private var sideToolbarEdge
  @EnvironmentObject private var remote: Remote
  @State private var previewDevice: ReceiverDevice?
  @State private var featuredID: String?
  @State private var inspecting = false

  var body: some View {
    GeometryReader { area in
      if ConsoleSplit.usesConsole(in: area),
         let featured = remote.savedDevices.first(where: { $0.id == featuredID }) ?? remote.savedDevices.first {
        switch ConsoleSplit(in: area) {
        case .sideBySide(let width, let gap):
          HStack(spacing: gap) {
            featuredStereo(featured).padding(12).frame(width: width)
            deviceList(inlinePreview: true)
          }
        case .tabletop(let height, let gap):
          VStack(spacing: gap) {
            featuredStereo(featured).padding(12).frame(height: height)
            deviceList(inlinePreview: true)
          }
        }
      } else {
        deviceList(inlinePreview: false)
      }
    }
    .toolbar {
      if sideToolbarEdge != nil {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Settings", systemImage: "gearshape", action: settings)
        }
      }
    }
    .sheet(item: $previewDevice) { device in
      let label = HardwareArt.label(for: device)
      if let asset = HardwareArt.asset(label) {
        NavigationStack {
          ProductModelPreview(label: label, asset: asset, opened: true).padding(20)
            .navigationTitle(remote.displayName(for: device)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .confirmationAction) {
                Button("Done", systemImage: "checkmark") { previewDevice = nil }
              }
            }
        }.presentationDetents([.medium, .large])
          .sheetAtToolbarEdge(sideToolbarEdge)
      }
    }
  }

  private func featuredStereo(_ device: ReceiverDevice) -> some View {
    let label = HardwareArt.label(for: device)
    return GeometryReader { area in
      VStack(alignment: .leading, spacing: 12) {
        Text(remote.displayName(for: device)).font(RemoteType.display(38, relativeTo: .largeTitle))
          .accessibilityAddTraits(.isHeader)
        if let asset = HardwareArt.asset(label) {
          ProductModelPreview(label: label, asset: asset, opened: inspecting,
                              height: max(68, area.size.height - 168))
            .id(device.id + String(inspecting))
        } else {
          ModelPortrait(label: label).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { BenchSurface() }
        }
        Button("Open remote", systemImage: "arrow.right") { remote.openDevice(device.id) }
          .font(.headline).frame(minHeight: 44)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func deviceList(inlinePreview: Bool) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          OtohaSignature()
          Spacer()
          if sideToolbarEdge == nil {
            Button(action: settings) {
              Image(systemName: "gearshape").frame(width: 44, height: 44)
            }.accessibilityLabel("Settings")
          }
        }
        SetupTitle(title: "Your stereos").padding(.vertical, 8)
        ForEach(remote.savedDevices) { device in
          HStack(spacing: 0) {
            Button { remote.openDevice(device.id) } label: {
              HStack(spacing: 14) {
                StereoLabel(device: device, devices: remote.savedDevices, portraitWidth: 90)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Palette.controlTint)
              }.padding(14).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Open remote")
              .accessibilityIdentifier("open-device-" + device.id)
            if HardwareArt.asset(HardwareArt.label(for: device)) != nil {
              Divider().frame(height: 32)
              Button {
                if inlinePreview {
                  featuredID = device.id
                  inspecting = true
                } else {
                  previewDevice = device
                }
              } label: {
                Image(systemName: "cube").frame(width: 48, height: 48)
              }.accessibilityLabel("View " + remote.displayName(for: device) + " in 3D")
            }
          }.background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
        }
      }.padding(20).frame(maxWidth: 660).frame(maxWidth: .infinity)
    }
  }

}

struct SignatureMarkBounds: PreferenceKey {
  static let defaultValue: Anchor<CGRect>? = nil
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = value ?? nextValue()
  }
}

extension EnvironmentValues {
  @Entry var reservesLaunchMark = false
}

struct OtohaMark: View {
  static let size: CGFloat = 27
  static let zoom: CGFloat = 1.5
  static let corner: CGFloat = 7

  var body: some View {
    Image("OtohaMark").resizable().frame(width: Self.size, height: Self.size)
      .scaleEffect(Self.zoom)
      .clipShape(RoundedRectangle(cornerRadius: Self.corner))
  }
}

struct LaunchArtwork: UIViewRepresentable {
  enum Phase: Equatable {
    case centered, revealing(CGRect?), finished
  }
  let phase: Phase
  let onFinish: () -> Void

  func makeUIView(context: Context) -> Surface { Surface() }
  func updateUIView(_ view: Surface, context: Context) {
    view.phase = phase
    view.onFinish = onFinish
    view.setNeedsLayout()
  }

  final class Surface: UIView {
    var phase = Phase.centered
    var onFinish: (() -> Void)?
    private var drawn: Phase?
    private let artwork = CALayer(), graphite = CALayer(), tile = CALayer(), waveform = CALayer()
    private let image = UIImage(named: "OtohaMark")

    init() {
      super.init(frame: .zero)
      isOpaque = false
      isUserInteractionEnabled = false
      layer.addSublayer(artwork)
      artwork.addSublayer(graphite)
      artwork.addSublayer(tile)
      tile.addSublayer(waveform)
      graphite.backgroundColor = UIColor(named: "OpeningBackground")?.cgColor
      tile.bounds.size = CGSize(width: OtohaMark.size, height: OtohaMark.size)
      tile.masksToBounds = true
      tile.cornerRadius = OtohaMark.corner
      tile.cornerCurve = .continuous
      waveform.frame = tile.bounds
      waveform.contents = image?.cgImage
      waveform.contentsScale = image?.scale ?? 1
    }
    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard !bounds.isEmpty else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      artwork.frame = bounds
      graphite.frame = artwork.bounds
      let center = CGPoint(x: artwork.bounds.midX, y: artwork.bounds.midY)
      let launchScale = (image?.size.width ?? 64) / OtohaMark.size
      switch phase {
      case .centered:
        if drawn != .centered {
          for item in [artwork, graphite, tile, waveform] { item.removeAllAnimations() }
          artwork.opacity = 1
          graphite.opacity = 1
          tile.setAffineTransform(CGAffineTransform(scaleX: launchScale, y: launchScale))
          waveform.setAffineTransform(.identity)
        }
        tile.position = center
      case .revealing(let target):
        guard drawn != phase else { return }
        // Install the settled model geometry, then let the render server deliver every frame.
        CATransaction.setCompletionBlock { [weak self] in
          DispatchQueue.main.async {
            guard let self, self.phase == .revealing(target) else { return }
            self.onFinish?()
          }
        }
        let fade = CAMediaTimingFunction(name: .easeOut)
        if let target {
          let glide = CAMediaTimingFunction(controlPoints: 0.30, 0.04, 0.20, 1)
          let scale = target.width / OtohaMark.size
          tile.position = CGPoint(x: target.midX, y: target.midY)
          tile.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
          waveform.setAffineTransform(CGAffineTransform(scaleX: OtohaMark.zoom, y: OtohaMark.zoom))
          graphite.opacity = 0
          animate(tile, "position", from: NSValue(cgPoint: center), to: NSValue(cgPoint: tile.position), duration: 0.34, curve: glide)
          animate(tile, "transform.scale", from: launchScale, to: scale, duration: 0.34, curve: glide)
          animate(waveform, "transform.scale", from: 1, to: OtohaMark.zoom, duration: 0.34, curve: glide)
          animate(graphite, "opacity", from: 1, to: 0, duration: 0.21, curve: fade)
        } else {
          tile.position = center
          tile.setAffineTransform(CGAffineTransform(scaleX: launchScale, y: launchScale))
          artwork.opacity = 0
          animate(artwork, "opacity", from: 1, to: 0, duration: 0.21, curve: fade)
        }
      case .finished:
        artwork.opacity = 0
      }
      drawn = phase
    }

    private func animate(_ layer: CALayer, _ key: String, from start: Any, to end: Any,
                         duration: CFTimeInterval, curve: CAMediaTimingFunction) {
      let animation = CABasicAnimation(keyPath: key)
      animation.fromValue = start
      animation.toValue = end
      animation.duration = duration
      animation.timingFunction = curve
      layer.add(animation, forKey: key)
    }
  }
}

struct OtohaSignature: View {
  var font: Font = .system(size: 23, weight: .heavy)
  var tracking: CGFloat = -1.3
  @Environment(\.reservesLaunchMark) private var reservesLaunchMark

  var body: some View {
    HStack(spacing: 7) {
      if reservesLaunchMark {
        Color.clear.frame(width: OtohaMark.size, height: OtohaMark.size)
          .anchorPreference(key: SignatureMarkBounds.self, value: .bounds) { $0 }
      } else {
        OtohaMark()
      }
      Text("Otoha Remote").font(font).tracking(tracking).lineLimit(1).minimumScaleFactor(0.8)
    }.accessibilityElement(children: .ignore).accessibilityLabel("Otoha Remote")
  }
}

struct InstrumentLabel: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text.uppercased()).font(.system(.caption2, design: .monospaced, weight: .semibold))
      .tracking(1.2)
  }
}

struct ConnectionLabel: View {
  let connection: Receiver.Connection
  var showsStatusLight = false

  var body: some View {
    HStack(spacing: 5) {
      if connection == .connecting {
        ProgressView().controlSize(.mini).accessibilityHidden(true)
      } else if showsStatusLight {
        Circle().fill(
          connection == .connected ? Color(red: 0.07, green: 0.29, blue: 0.17) : .black.opacity(0.5)
        )
        .frame(width: 6, height: 6).accessibilityHidden(true)
      }
      Text(connection.rawValue).contentTransition(.opacity)
    }.animateChange(of: connection)
  }
}

/// The same drafting surface supports a single receiver, an infrared pair and the live model.
struct BenchSurface: View {
  var body: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 1, green: 0.83, blue: 0.61),
          Color(red: 0.98, green: 0.62, blue: 0.40),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing)
      Canvas { ctx, size in
        var dots = Path()
        for x in stride(from: 8, to: size.width, by: 10) {
          for y in stride(from: 8, to: size.height, by: 10) {
            dots.addEllipse(in: CGRect(x: x, y: y, width: 1, height: 1))
          }
        }
        ctx.fill(dots, with: .color(.black.opacity(0.14)))
        for x in [CGFloat(12), size.width - 12] {
          for y in [CGFloat(12), size.height - 12] {
            var mark = Path()
            mark.move(to: CGPoint(x: x - 3, y: y))
            mark.addLine(to: CGPoint(x: x + 3, y: y))
            mark.move(to: CGPoint(x: x, y: y - 3))
            mark.addLine(to: CGPoint(x: x, y: y + 3))
            ctx.stroke(mark, with: .color(.black.opacity(0.45)), lineWidth: 1)
          }
        }
      }
    }.accessibilityHidden(true)
  }
}

struct ConnectionPlate: View {
  let receiver: Receiver
  let name: String
  @State private var showingJack = false
  @State private var modelState = ModelState.loading
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 13) {
        ModelPortrait(label: HardwareArt.label(for: receiver.device)).frame(width: 90, height: 58)
        VStack(alignment: .leading, spacing: 3) {
          Text(name).font(.headline)
          if name != receiver.model { Text(receiver.model).font(.caption) }
          ConnectionLabel(connection: receiver.connection, showsStatusLight: true).font(.subheadline)
          if receiver.device.handset != nil { Text("Remote buttons sent by " + (receiver.device.handset?.blaster.label ?? "blaster")).font(.caption) }
        }
        Spacer(minLength: 0)
      }
      DisclosureGroup("Connection details") {
        LabeledContent(receiver.device.handset == nil ? "Stereo address" : "Blaster address") {
          Text(receiver.device.host).textSelection(.enabled)
        }
      }.font(.subheadline)
      if ["HK3700", "HK3770"].contains(HardwareArt.asset(receiver.model) ?? "") {
        Divider()
        DisclosureGroup("Find the network cable port", isExpanded: $showingJack) {
          if showingJack {
            VStack(alignment: .leading, spacing: 8) {
              HardwareGuide(model: receiver.model, state: $modelState, rear: true)
                .frame(height: 155).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
              Text("Plug a network cable into this port and your router. On your iPhone, join that router’s Wi-Fi.")
                .font(.subheadline)
            }
          }
        }.font(.subheadline.weight(.semibold))
          .accessibilityIdentifier("locateJack")
          .onChange(of: showingJack) { if !showingJack { modelState = .loading } }
      }
      if let emitter = receiver.emitterLabel {
        Divider()
        HStack {
          ModelPortrait(label: emitter).frame(width: 44, height: 32)
          Text("Power on with " + emitter).font(.subheadline)
        }
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
      .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
  }
}

/// The display identifies the command destination and opens its connection settings.
struct RemoteEquipmentHeader: View {
  let receiver: Receiver
  let name: String
  let message: String?
  var editingLayout = false
  let connectionSettings: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    GeometryReader { area in
      let compact = area.size.height < 100
      let detail = message.flatMap { $0.count <= 36 ? $0 : nil }
      let showsModel = !compact && name != receiver.model
      Button(action: connectionSettings) {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: compact ? 1 : 3) {
            HStack(spacing: 6) {
              Circle().fill(receiver.online ? Color(red: 0.47, green: 0.80, blue: 0.55) : Palette.faceSecondary)
                .frame(width: 6, height: 6)
              if !showsModel, let detail { Text(detail) }
              else { ConnectionLabel(connection: receiver.connection) }
            }.font(RemoteType.label(13, relativeTo: .caption)).foregroundStyle(Palette.faceSecondary)
            Text(name)
              .font(RemoteType.display(compact ? 28 : 36, relativeTo: compact ? .headline : .title))
              .tracking(-0.4).lineLimit(2).minimumScaleFactor(0.73)
            if showsModel {
              Text(detail ?? receiver.model).font(RemoteType.label(13, relativeTo: .caption)).foregroundStyle(Palette.faceSecondary)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity).animateChange(of: detail)
          VStack(alignment: .trailing, spacing: 0) {
            ModelPortrait(label: HardwareArt.label(for: receiver.device))
              .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 3) {
              if !compact && !typeSize.isAccessibilitySize { Text(receiver.connection == .offline ? "Reconnect" : "Connection") }
              Image(systemName: "arrow.up.right")
            }.font(RemoteType.label(12, relativeTo: .caption)).foregroundStyle(Palette.accentInk)
              .opacity(editingLayout ? 0 : 1)
          }.frame(width: min(compact || typeSize.isAccessibilitySize ? 90 : 130, area.size.width * 0.36))
        }
        .foregroundStyle(Palette.faceInk)
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(name + ", " + receiver.connection.rawValue)
        .accessibilityHint(editingLayout ? "" : "Open receiver connection settings")
        .accessibilityRemoveTraits(editingLayout ? .isButton : [])
        .accessibilityIdentifier("linkedEquipment")
    }.padding(.horizontal, 16).padding(.vertical, 3)
  }
}
