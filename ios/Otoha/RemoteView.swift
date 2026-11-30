import SwiftUI

enum Palette {
  static let paper = adaptive(0xF4F1E9, 0x181B1A)
  static let ink = adaptive(0x242821, 0xF9F6ED)
  static let card = adaptive(0xFFFCF5, 0x2E322E)
  static let controlTint = adaptive(0x65422D, 0xFFBC90)
  static let ember = adaptive(0xA94214, 0xFF9D69)
  static let status = adaptive(0x237643, 0x78CD8B)

  static let face = Color(red: 0.075, green: 0.084, blue: 0.099)
  static let faceInk = Color(red: 0.94, green: 0.95, blue: 0.96)
  static let faceSecondary = Color(red: 0.67, green: 0.72, blue: 0.78)
  static let faceLine = Color(red: 0.23, green: 0.27, blue: 0.32)
  static let faceKey = Color(red: 0.17, green: 0.21, blue: 0.26)
  static let accentInk = Color(red: 0.64, green: 0.80, blue: 0.97)
  static let panel = Color(red: 0.16, green: 0.21, blue: 0.27)
  static let panelFar = Color(red: 0.105, green: 0.13, blue: 0.16)
  static let panelText = faceInk
  static let signal = Color(red: 1.0, green: 0.64, blue: 0.34)
  static let glass = Color(red: 0.10, green: 0.14, blue: 0.12)
  static let phosphor = Color(red: 0.83, green: 0.92, blue: 0.61)
  static let graphite = Color(red: 0.115, green: 0.132, blue: 0.124)
  static let apricot = Color(red: 1, green: 0.68, blue: 0.46)
  static let secondaryInk = adaptive(0x565A51, 0xC5C7BA)

  private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(
      uiColor: UIColor { traits in
        let rgb = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: 1)
      })
  }
}

enum RemoteType {
  static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font {
    .custom("BarlowSemiCondensed-Medium", size: size, relativeTo: style)
  }
  static func label(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
    .custom("InstrumentSans-Regular", size: size, relativeTo: style)
  }
}

enum Panel: String, Identifiable {
  case power, inputs, mode, connection, infraredOffer
  var id: Self { self }
}

struct RemoteView: View {
  @EnvironmentObject private var remote: Remote
  @ObservedObject private var volumeNavigation = VolumeNavigation.shared
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scene
  @State private var panel: Panel?
  @State private var page = 0
  @State private var layoutGeometry: FaceGeometry?
  @State private var revealVolume = false
  @State private var saved: RemoteArrangement?
  @State private var loadedLayoutID: String?
  @State private var originalLayout: RemoteArrangement?
  @State private var pickedUp: RemoteModule?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var widgetPositions

  private var editing: Bool { originalLayout != nil }
  @State private var speakerLevel = 0.0

  private var equipment: Receiver? { remote.receiver }
  private var online: Bool { remote.receiver?.online == true }
  private var canControl: Bool { online && !remote.busy }
  private var deviceID: String? { equipment?.device.id }
  private var arrangement: RemoteArrangement {
    saved ?? equipment.map(RemoteArrangement.standard) ?? RemoteArrangement(modules: [], inputs: [])
  }

  var body: some View {
    NavigationStack {
      Group {
        if let equipment, deviceID != nil {
          VStack(spacing: 0) {
            if editing { editingBar(equipment) } else { remoteBar(equipment) }
            dashboard(equipment)
          }.foregroundStyle(Palette.faceInk).tint(Palette.accentInk)
        } else {
          SetupWelcome { panel = .connection }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background((equipment == nil ? Palette.paper : Palette.face).ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
    }
    .preferredColorScheme(equipment == nil ? nil : .dark)
    .foregroundStyle(Palette.ink).tint(Palette.controlTint)
    .overlay(alignment: .top) {
      if let text = remote.feedback, panel == nil, equipment == nil || text.count > 36 {
        Text(text).font(.footnote.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
          .foregroundStyle(.white).background(.black.opacity(0.87), in: Capsule()).allowsHitTesting(
            false)
      }
    }
    .sheet(item: $panel, onDismiss: offerSetup) { item in
      ReceiverSheet(
        panel: item, arrangement: arrangement, equipment: equipment, editPage: editLayout
      ).environmentObject(remote)
        .presentationDetents(
          [.connection, .inputs, .infraredOffer].contains(item) ? [.large] : [.medium, .large]
        )
        .presentationDragIndicator(.visible)
    }
    .onChange(of: deviceID, initial: true) { _, id in
      saved = id.flatMap { key in equipment.flatMap { RemoteArrangement.load(key, receiver: $0) } }
      loadedLayoutID = id
      revealVolume = false
      page = 0
      speakerLevel = 0
      originalLayout = nil
      pickedUp = nil
      offerSetup()
    }
    .onChange(of: volumeNavigation.requested, initial: true) {
      if volumeNavigation.requested && equipment == nil {
        volumeNavigation.requested = false
        panel = .connection
      }
    }
    .onChange(of: online) { _, connected in
      if connected && remote.hasPendingInfraredOffer { offerSetup() }
    }
    .onChange(of: page) { pickedUp = nil }
    .sensoryFeedback(.impact(weight: .light), trigger: remote.pulse)
    .onChange(of: scene, initial: true) { _, phase in
      if phase == .background { remote.disconnected() }
      if phase == .active { remote.becameActive() }
    }
    .task(id: scene) {
      guard scene == .active else { return }
      while !Task.isCancelled {
        await remote.refresh()
        try? await Task.sleep(for: .seconds(5))
      }
    }
  }

  private func remoteBar(_ device: Receiver) -> some View {
    HStack(spacing: 12) {
      OtohaSignature(font: RemoteType.display(26), tracking: -0.6)
      Spacer()
      Button(action: editLayout) {
        Label("Edit", systemImage: "square.and.pencil")
          .font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium)).frame(minHeight: 44)
      }.accessibilityLabel("Customize remote")
      Menu {
        Button("Customize remote", systemImage: "slider.horizontal.3", action: editLayout)
        Button("Settings", systemImage: "gearshape") { panel = .connection }
        Divider()
        Button("Power", systemImage: "power") { panel = .power }
        let pinned = Source.available(device).filter { arrangement.inputs.contains($0.id) }
        if !pinned.isEmpty {
          Menu("Quick inputs", systemImage: "cable.connector") {
            ForEach(pinned) { source in
              Button(source.name, systemImage: source.icon) { Task { await remote.send("source", source.id) } }
                .disabled(!canControl)
            }
          }
        }
      } label: {
        Image(systemName: "ellipsis").font(.headline)
          .frame(width: 44, height: 44).contentShape(Rectangle())
      }.accessibilityLabel("Remote options").accessibilityIdentifier("remoteOptions")
    }.padding(.leading, 22).padding(.trailing, 12)
      .background(Palette.face.ignoresSafeArea(edges: [.top, .horizontal]))
  }

  private func editLayout() {
    guard deviceID != nil, !editing else { return }
    originalLayout = arrangement
    pickedUp = nil
    panel = nil
  }

  private func finishEditing() {
    if saved == nil { storeLayout(arrangement) }
    originalLayout = nil
    pickedUp = nil
  }

  private func storeLayout(_ next: RemoteArrangement) {
    guard editing, let id = deviceID, id == loadedLayoutID else { return }
    next.save(id)
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
      saved = next
      pickedUp = nil
    }
  }

  private func editingBar(_ device: Receiver) -> some View {
    let available = RemoteModule.available(for: device)
    let library = layoutGeometry?.pages(for: arrangement, available: available).dropFirst().first?.widgets ?? []
    return HStack(spacing: 6) {
      Menu {
        Section("Add to front page") {
          ForEach(library) { widget in
            Button(widget.name, systemImage: widget.symbol) { add(widget, device: device) }
          }
        }
      } label: {
        Image(systemName: "plus").font(.headline).frame(width: 44, height: 44)
          .background { Circle().fill(Palette.faceKey).frame(width: 32, height: 32) }
      }.disabled(library.isEmpty).accessibilityLabel("Add a control").accessibilityIdentifier("add-control")
      Text(pickedUp.map { "Place " + $0.name } ?? "Edit layout")
        .font(RemoteType.label(17, relativeTo: .headline).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
      Spacer(minLength: 0)
      Menu {
        if available.contains(.inputs) {
          Menu("Quick inputs", systemImage: "pin") {
            ForEach(Source.available(device)) { source in
              Toggle(source.name, isOn: Binding(get: { arrangement.inputs.contains(source.id) }, set: { pinned in
                var next = arrangement
                if pinned { next.inputs.insert(source.id) } else { next.inputs.remove(source.id) }
                storeLayout(next)
              }))
            }
          }
        }
        if let originalLayout {
          Button("Undo layout changes", systemImage: "arrow.uturn.backward") { storeLayout(originalLayout) }
            .disabled(originalLayout == arrangement)
        }
        Button("Restore recommended layout", systemImage: "arrow.counterclockwise") {
          storeLayout(.standard(device))
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 44, height: 44)
      }.accessibilityLabel("Layout options")
      Button(action: finishEditing) {
        Text("Done").font(RemoteType.label(16, relativeTo: .subheadline).weight(.semibold))
          .padding(.horizontal, 15).padding(.vertical, 6)
          .foregroundStyle(Palette.face).background(Palette.signal, in: Capsule())
          .frame(minHeight: 44)
      }.accessibilityIdentifier("finish-editing")
    }.buttonStyle(.plain).padding(.leading, 10).padding(.trailing, 16)
      .background(Palette.face.ignoresSafeArea(edges: [.top, .horizontal]))
  }

  private func add(_ widget: RemoteModule, device: Receiver) {
    guard let next = layoutGeometry?.adding(widget, to: arrangement, available: RemoteModule.available(for: device)) else {
      remote.notify("This control needs a larger front page. Try rotating your phone.")
      return
    }
    storeLayout(next)
    page = 0
  }

  private func move(_ widget: RemoteModule, to target: RemoteModule, device: Receiver) -> Bool {
    guard editing, let layoutGeometry else { return false }
    let available = RemoteModule.available(for: device)
    let front = layoutGeometry.pages(for: arrangement, available: available)[0].widgets
    guard front.contains(widget), front.contains(target) else { return false }
    var next = arrangement
    next.place(widget, at: target, front: front)
    guard layoutGeometry.pages(for: next, available: available)[0].widgets.contains(widget) else {
      remote.notify("This control needs more room. Choose an earlier position.")
      return false
    }
    storeLayout(next)
    return true
  }
  private func offerSetup() {
    guard panel == nil, deviceID != nil, !editing else { return }
    if remote.hasPendingInfraredOffer {
      if online { panel = .infraredOffer }
    }
    else if saved == nil { editLayout() }
  }

  private func dashboard(_ device: Receiver) -> some View {
    GeometryReader { geometry in
      let size = geometry.size
      let fold = division(in: geometry)
      let wide =
        fold != nil || widthClass == .regular || size.width >= 620 || size.width > size.height
      let layout = FaceGeometry(
        size: size, fold: fold, wide: wide, accessibility: typeSize.isAccessibilitySize,
        speaker: device.speaker, footer: 44)
      let faces = layout.pages(for: arrangement, available: RemoteModule.available(for: device))
      let volumePage = volumeNavigation.requested && loadedLayoutID == device.device.id && scene == .active
        ? faces.firstIndex { $0.widgets.contains(.volume) }
        : nil
      if !faces.isEmpty {
        RemotePager(
          page: $page, titles: faces.map(\.name), enabled: panel == nil && scene == .active,
          swipeEnabled: !editing, layout: layout
        ) { index in
          face(faces[index], layout: layout, device: device)
            .background {
              Color.clear.contentShape(Rectangle()).onLongPressGesture(perform: editLayout)
                .accessibilityHidden(true)
            }
        }
        .id(deviceID)
        .onChange(of: layout, initial: true) { layoutGeometry = layout }
        .onChange(of: faces[0].widgets) {
          if let pickedUp, !faces[0].widgets.contains(pickedUp) { self.pickedUp = nil }
        }
        .onChange(of: volumePage, initial: true) {
          guard let volumePage else { return }
          if editing { finishEditing() }
          revealVolume = faces[volumePage].extra
          page = volumePage
          panel = nil
          volumeNavigation.requested = false
        }
        .dynamicTypeSize(...(size.height < 550 ? DynamicTypeSize.accessibility1 : .accessibility2))
      }
    }.buttonStyle(RemoteKeyStyle())
  }

  @ViewBuilder private func face(_ face: RemoteFace, layout: FaceGeometry, device: Receiver)
    -> some View
  {
    if layout.tabletop, let fold = layout.fold {
      VStack(spacing: 0) {
        sidePanel(face, height: max(1, fold.minY), device: device, layout: layout)
        Color.clear.frame(height: fold.height)
        console(face, layout: layout, device: device)
      }
    } else if layout.wide {
      GeometryReader { area in
        HStack(spacing: 0) {
          sidePanel(face, height: area.size.height, device: device, layout: layout)
            .frame(width: layout.leftWidth)
          Color.clear.frame(width: layout.gutter)
          console(face, layout: layout, device: device)
        }
      }
    } else {
      VStack(spacing: 6) {
        header(device, height: face.headerHeight)
        console(face, layout: layout, device: device)
      }
    }
  }

  private func header(_ device: Receiver, height: CGFloat) -> some View {
    RemoteEquipmentHeader(receiver: device, message: panel == nil ? remote.feedback : nil, editingLayout: editing) {
      if !editing { panel = .connection }
    }
      .frame(height: max(1, height))
      .allowsHitTesting(!editing)
      .simultaneousGesture(LongPressGesture().onEnded { _ in editLayout() })
  }

  private func sidePanel(
    _ face: RemoteFace, height: CGFloat, device: Receiver, layout: FaceGeometry
  ) -> some View {
    let portraitHeight = face.side.isEmpty ? min(height, max(face.headerHeight, height * 0.50)) : min(height, face.headerHeight)
    return VStack(spacing: 7) {
      header(device, height: portraitHeight)
      if !face.side.isEmpty {
        moduleColumn(face.side, device: device, compact: layout.compact)
          .padding(.horizontal, 18)
      }
    }.frame(height: height, alignment: .top)
  }

  @ViewBuilder private func console(_ face: RemoteFace, layout: FaceGeometry, device: Receiver) -> some View {
    if face.extra {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 7) {
            ForEach(RemoteModule.bands(face.widgets, paired: layout.pairsUtilities), id: \.self) { band in
              HStack(spacing: 7) {
                ForEach(band) { widget in
                  widgetView(widget, device: device, onFront: false).id(widget)
                }
              }.frame(height: band.map {
                $0.minimumHeight(compact: layout.compact, accessibility: layout.accessibility, speaker: device.speaker)
              }.max())
            }
          }.padding(.horizontal, 16).padding(.bottom, 10)
        }
        .accessibilityIdentifier("moreControlsScroll")
        .onChange(of: revealVolume, initial: true) {
          if revealVolume {
            proxy.scrollTo(RemoteModule.volume, anchor: .top)
            revealVolume = false
          }
        }
      }
    } else if face.widgets.isEmpty {
      Button {
        editLayout()
        page = 1
      } label: {
        Label("Add controls", systemImage: "plus.circle").frame(minHeight: 44)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      HStack(spacing: 8) {
        ForEach(face.columns.indices, id: \.self) { column in
          moduleColumn(face.columns[column], device: device, compact: layout.compact, paired: layout.pairsUtilities)
        }
      }.padding(.horizontal, 16)
    }
  }

  private func moduleColumn(_ modules: [RemoteModule], device: Receiver, compact: Bool, paired: Bool = false) -> some View
  {
    GeometryReader { area in
      let bands = RemoteModule.bands(modules, paired: paired)
      let minima = bands.map { band in
        band.map { $0.minimumHeight(compact: compact, accessibility: typeSize.isAccessibilitySize,
                                    speaker: device.speaker) }.max() ?? 0
      }
      let budget = max(0, area.size.height - CGFloat(max(0, bands.count - 1)) * 7)
      let baseline = max(1, minima.reduce(0, +))
      let surplus = max(0, budget - baseline) / CGFloat(max(1, bands.count))
      VStack(spacing: 7) {
        ForEach(bands.indices, id: \.self) { index in
          HStack(spacing: 7) {
            ForEach(bands[index]) { kind in
              widgetView(kind, device: device, onFront: true)
            }
          }.frame(height: minima[index] * min(1, budget / baseline)
                    + (bands[index].contains(.volume) ? 0 : min(26, surplus)))
        }
      }
    }
  }

  @ViewBuilder private func widgetView(_ widget: RemoteModule, device: Receiver, onFront: Bool) -> some View {
    let face = module(widget, device: device).frame(maxWidth: .infinity, maxHeight: .infinity)
    if editing {
      EditableRemoteWidget(widget: widget, onFront: onFront, deviceID: device.device.id, pickedUp: pickedUp) {
        if !onFront { add(widget, device: device) }
        else if let pickedUp, pickedUp != widget { _ = move(pickedUp, to: widget, device: device) }
        else { pickedUp = pickedUp == widget ? nil : widget }
      } remove: {
        var next = arrangement
        next.modules.remove(widget)
        storeLayout(next)
      } drop: { source in
        move(source, to: widget, device: device)
      } content: { face }
      .matchedGeometryEffect(id: widget, in: widgetPositions)
    } else {
      face
    }
  }

  @ViewBuilder private func module(
    _ kind: RemoteModule, device: Receiver
  )
    -> some View
  {
    switch kind {
    case .volume:
      volumeConsole(device)
    case .inputs: quickInputs
    case .power: powerRow
    case .harman: soundMode
    case .playback: playback
    case .navigation: navigationPad
    }
  }

  private func division(in geometry: GeometryProxy) -> CGRect? {
    if #available(iOS 27.1, *), let region = geometry.reservedRegions(kind: .division).first {
      let f = region.frame
      let m = region.margins
      let division = CGRect(
        x: f.minX - m.leading, y: f.minY - m.top, width: f.width + m.leading + m.trailing,
        height: f.height + m.top + m.bottom
      )
      .intersection(CGRect(origin: .zero, size: geometry.size))
      return division.isNull ? nil : division
    }
    return nil
  }

  private func volumeConsole(_ device: Receiver) -> some View {
    VolumeConsole(requested: device.speaker ? Int(speakerLevel) : nil,
                  enabled: canControl && scene == .active && panel == nil && !editing,
                  seek: device.speaker ? { speakerLevel = Double($0) } : nil,
                  apply: device.speaker ? {
                    Task { await remote.send("speaker-volume", String(Int(speakerLevel))) }
                  } : nil) { louder in
      if device.speaker {
        let next = min(100, max(0, speakerLevel + (louder ? 1 : -1)))
        guard next != speakerLevel else { return false }
        speakerLevel = next
        return true
      }
      return await remote.send(louder ? "louder" : "quieter")
    } keys: {
      if device.speaker {
        Menu {
          Button("Mute") { Task { await remote.send("mute-on") } }
          Button("Unmute") { Task { await remote.send("mute-off") } }
        } label: {
          Label("Mute", systemImage: "speaker.slash").font(RemoteType.label(15, relativeTo: .subheadline)).frame(minHeight: 44)
        }.accessibilityLabel("Mute options").disabled(!canControl)
      } else {
        Button { Task { await remote.send("mute") } } label: {
          if typeSize.isAccessibilitySize { Text("Mute") }
          else { Label("Mute", systemImage: "speaker.slash") }
        }.buttonStyle(ConsoleButtonStyle()).disabled(!canControl)
      }
    }
  }

  private func rowTitle(_ title: String) -> some View {
    Text(title).font(RemoteType.display(24, relativeTo: .headline)).tracking(-0.15).accessibilityAddTraits(.isHeader)
  }

  private var powerRow: some View {
    Button { panel = .power } label: {
      utility("Power", detail: remote.canWake ? "Wake / standby" : "Standby", symbol: "power")
    }.accessibilityLabel("Power options")
  }

  private func utility(_ name: String, detail: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 7) {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.accentInk)
        Spacer(minLength: 3)
        Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Palette.faceSecondary)
      }
      rowTitle(name)
      Text(detail).font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
        .foregroundStyle(Palette.faceSecondary)
    }.padding(.horizontal, 10).padding(.vertical, 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .overlay(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1) }
      .contentShape(Rectangle())
  }

  private var soundMode: some View {
    let state = remote.receiver?.harmanVolume
    return Menu {
        Section("Harman Volume") {
          if let state, let current = state.mode {
            ForEach(state.cycle.modes, id: \.self) { mode in
              Button {
                if current != mode { Task { await remote.send("set-mode", mode.rawValue) } }
              } label: {
                if current == mode { Label(mode.rawValue, systemImage: "checkmark") }
                else { Text(mode.rawValue) }
              }
            }
          }
          Button("Cycle mode", systemImage: "arrow.clockwise") { Task { await remote.send("harman") } }
          Button("Sync with receiver", systemImage: "arrow.triangle.2.circlepath") { panel = .mode }
        }
      } label: {
        utility("Sound mode", detail: state?.mode?.rawValue ?? "Choose mode", symbol: "waveform")
      }.disabled(!canControl).accessibilityLabel("Sound mode")
        .accessibilityValue(state?.mode?.rawValue ?? "Unsynced").accessibilityIdentifier("soundMode")
  }

  private var quickInputs: some View {
    let pinned = Source.available(equipment).filter { arrangement.inputs.contains($0.id) }
    let last = Source.available(equipment).first { $0.id == equipment?.lastSource }
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        rowTitle("Inputs")
        Spacer()
        if let last {
          Text((typeSize.isAccessibilitySize ? "Sent · " : "Last request · ") + last.name)
            .font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(Palette.faceSecondary)
        }
      }
      GeometryReader { area in
        let visible = min(3, pinned.count + 1)
        let width = (area.size.width - 6 - CGFloat(visible - 1) * 3) / CGFloat(visible)
        HStack(spacing: 3) {
          if !pinned.isEmpty {
            ScrollView(.horizontal) {
              HStack(spacing: 3) {
                ForEach(pinned) { source in
                  let selected = source.id == last?.id
                  Button { Task { await remote.send("source", source.id) } } label: {
                    keyLegend(source.name, symbol: source.icon)
                      .frame(width: max(1, width)).frame(maxHeight: .infinity)
                  }.buttonStyle(SourceTabStyle(selected: selected)).disabled(!canControl)
                    .accessibilityLabel(source.name).accessibilityValue(selected ? "Last requested" : "")
                }
              }.frame(height: max(44, area.size.height - 6))
            }.scrollIndicators(.hidden)
          }
          Button { panel = .inputs } label: {
            keyLegend(pinned.isEmpty ? "Choose input" : "More", symbol: "ellipsis")
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }.buttonStyle(SourceTabStyle(selected: false)).frame(width: width)
            .accessibilityLabel("More inputs").accessibilityIdentifier("moreInputs")
        }.padding(3)
          .overlay(alignment: .bottom) { Rectangle().fill(Palette.faceLine).frame(height: 1) }
      }.frame(height: typeSize.isAccessibilitySize ? 75 : 59)
    }.frame(maxHeight: .infinity, alignment: .center)
  }

  private func keyLegend(_ title: String, symbol: String) -> some View {
    Group {
      if typeSize.isAccessibilitySize {
        Text(title).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
      } else {
        ViewThatFits(in: .horizontal) {
          Label(title, systemImage: symbol).fixedSize()
          Text(title).lineLimit(2).minimumScaleFactor(0.8)
        }
      }
    }.font(RemoteType.label(16, relativeTo: .subheadline).weight(.medium)).padding(.horizontal, 6)
  }

  private var playback: some View {
    VStack(alignment: .leading, spacing: 6) {
      rowTitle("Playback")
      HStack(spacing: 3) {
        extraKey("previous", "backward.end.fill", "Previous")
        extraKey("play", "play.fill", "Play")
        extraKey("pause", "pause.fill", "Pause")
        extraKey("next", "forward.end.fill", "Next")
      }.frame(height: 57).background(Palette.faceKey, in: Capsule())
    }
  }
  private var navigationPad: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        menuActions.fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 0)
        directionPad
      }
      VStack(alignment: .leading, spacing: 0) {
        rowTitle("Receiver menu")
        HStack(spacing: 2) {
          extraKey("menu", "list.bullet", "Menu", text: true)
          extraKey("back", "arrow.uturn.backward", "Back", text: true)
        }
        directionPad.frame(maxWidth: .infinity)
      }
    }
  }

  private var menuActions: some View {
    VStack(alignment: .leading, spacing: 4) {
      rowTitle("Receiver menu")
      ForEach(["menu", "back"], id: \.self) { action in
        Button { Task { await remote.send(action) } } label: {
          Label(action == "menu" ? "Menu" : "Back", systemImage: action == "menu" ? "list.bullet" : "arrow.uturn.backward")
            .font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium)).padding(.horizontal, 10)
            .frame(minWidth: 85, minHeight: 44, alignment: .leading)
        }.buttonStyle(RemoteKeyStyle()).disabled(!canControl || equipment?.actions.contains(action) != true)
          .accessibilityIdentifier("extra-" + action)
      }
    }
  }

  private var directionPad: some View {
    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      GridRow {
        Color.clear
        direction("up", "chevron.up", "Up")
        Color.clear
      }
      GridRow {
        direction("left", "chevron.left", "Left")
        direction("ok", "circle", "OK")
        direction("right", "chevron.right", "Right")
      }
      GridRow {
        Color.clear
        direction("down", "chevron.down", "Down")
        Color.clear
      }
    }.frame(width: 156, height: 156)
      .background {
        Circle().fill(Palette.faceKey)
          .overlay { Circle().strokeBorder(Palette.faceLine, lineWidth: 1) }
          .overlay { Circle().inset(by: 13).strokeBorder(Palette.faceLine.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [1, 7])) }
      }
  }

  private func direction(_ action: String, _ symbol: String, _ name: String) -> some View {
    Button { Task { await remote.send(action) } } label: {
      Group {
        if action == "ok" {
          Text(name).font(RemoteType.label(16, relativeTo: .subheadline).weight(.semibold)).frame(width: 44, height: 44)
            .foregroundStyle(Palette.accentInk).background(Palette.panelFar, in: Circle())
        } else {
          Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.faceInk)
        }
      }.frame(width: 50, height: 50).contentShape(Rectangle())
    }.disabled(!canControl || equipment?.actions.contains(action) != true)
      .accessibilityLabel(name).accessibilityIdentifier("extra-" + action)
  }

  private func extraKey(_ action: String, _ icon: String, _ label: String, text: Bool = false)
    -> some View
  {
    Button {
      Task { await remote.send(action) }
    } label: {
      Group {
        if text {
          Text(label).font(RemoteType.label(15, relativeTo: .subheadline).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
        } else {
          Image(systemName: icon).font(.headline)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 44)
    }.buttonStyle(TransportStyle(primary: action == "play"))
      .disabled(!canControl || equipment?.actions.contains(action) != true).accessibilityLabel(
      label
    ).accessibilityIdentifier("extra-" + action)
  }
}

private struct EditableRemoteWidget<Content: View>: View {
  let widget: RemoteModule
  let onFront: Bool
  let deviceID: String
  let pickedUp: RemoteModule?
  let activate: () -> Void
  let remove: () -> Void
  let drop: (RemoteModule) -> Bool
  @ViewBuilder let content: () -> Content
  @State private var targeted = false

  private var selected: Bool { pickedUp == widget }
  private var label: String {
    if !onFront { return "Add " + widget.name + " to front page" }
    if let pickedUp, !selected { return "Place " + pickedUp.name + " at " + widget.name }
    return (selected ? "Put down " : "Move ") + widget.name
  }

  var body: some View {
    let tile = ZStack {
      content().allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityHidden(true)
      Button(action: activate) { Color.clear.contentShape(Rectangle()) }
        .buttonStyle(.plain).accessibilityLabel(label)
        .accessibilityHint(onFront && pickedUp == nil ? "Then tap another control to move it there." : "")
        .accessibilityIdentifier((onFront ? "placed-" : "add-") + widget.rawValue)
    }
    .background(Palette.faceKey.opacity(targeted || selected ? 0.72 : 0.22), in: RoundedRectangle(cornerRadius: 14))
    .overlay {
      RoundedRectangle(cornerRadius: 14)
        .strokeBorder(targeted || selected ? Palette.signal : Palette.accentInk.opacity(0.55),
                      lineWidth: targeted || selected ? 2 : 1)
        .allowsHitTesting(false)
    }
    if onFront {
      tile
        .overlay(alignment: .topTrailing) {
          Image(systemName: "line.3.horizontal").font(.system(size: 11, weight: .bold))
            .foregroundStyle(Palette.accentInk).frame(width: 31, height: 19)
            .background(Palette.panelFar, in: Capsule()).padding(.trailing, 8).offset(y: -3)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        .draggable(deviceID + "/" + widget.rawValue)
        .overlay(alignment: .topLeading) {
          Button(action: remove) { badge("minus", color: Palette.faceInk) }
            .buttonStyle(.plain)
            .offset(x: -15, y: -11)
            .accessibilityLabel("Move " + widget.name + " to More controls")
            .accessibilityIdentifier("remove-" + widget.rawValue)
        }
        .dropDestination(for: String.self) { items, _ in
          guard let source = RemoteModule.allCases.first(where: { items.first == deviceID + "/" + $0.rawValue }) else { return false }
          return drop(source)
        } isTargeted: { targeted = $0 }
    } else {
      tile.overlay(alignment: .topTrailing) {
        badge("plus", color: Palette.signal).offset(x: 6, y: -6)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
  }

  private func badge(_ symbol: String, color: Color) -> some View {
    Image(systemName: symbol).font(.system(size: 12, weight: .bold))
      .foregroundStyle(Palette.face).frame(width: 22, height: 22)
      .background(color, in: Circle())
      .overlay { Circle().strokeBorder(Palette.faceLine, lineWidth: 1) }
      .frame(width: 44, height: 44).contentShape(Rectangle())
  }
}

private struct RemoteKeyStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .contentShape(Rectangle())
      .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.56)
  }
}

private struct ConsoleButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium))
      .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      .foregroundStyle(configuration.isPressed ? Palette.signal : Palette.panelText)
      .opacity(enabled ? 1 : 0.48)
  }
}

private struct SourceTabStyle: ButtonStyle {
  let selected: Bool
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(selected || configuration.isPressed ? Palette.signal : Palette.faceInk)
      .background {
        if selected || configuration.isPressed {
          RoundedRectangle(cornerRadius: 10).fill(Palette.faceKey)
        }
      }
      .overlay(alignment: .bottom) {
        if selected { Capsule().fill(Palette.signal).frame(width: 22, height: 3) }
      }
      .contentShape(Rectangle()).opacity(enabled ? 1 : 0.48)
  }
}

private struct TransportStyle: ButtonStyle {
  let primary: Bool
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(primary ? Palette.signal : Palette.faceInk)
      .background {
        if primary {
          Circle().fill(Palette.panelFar)
            .overlay { Circle().strokeBorder(Palette.signal.opacity(0.48), lineWidth: 1) }
        }
      }
      .contentShape(Rectangle()).opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
  }
}
