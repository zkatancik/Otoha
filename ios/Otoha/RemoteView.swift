import SwiftUI

enum Palette {
  static let paper = adaptive(0xF4F1E9, 0x181B1A)
  static let ink = adaptive(0x242821, 0xF9F6ED)
  static let card = adaptive(0xFFFCF5, 0x2E322E)
  static let controlTint = adaptive(0x65422D, 0xFFBC90)
  static let ember = adaptive(0xA94214, 0xFF9D69)
  static let status = adaptive(0x237643, 0x78CD8B)

  static let face = Color(red: 0.095, green: 0.100, blue: 0.092)
  static let faceInk = Color(red: 0.96, green: 0.95, blue: 0.91)
  static let faceSecondary = Color(red: 0.73, green: 0.74, blue: 0.70)
  static let faceLine = Color(red: 0.32, green: 0.33, blue: 0.31)
  static let faceKey = Color(red: 0.205, green: 0.215, blue: 0.20)
  static let accentInk = Color(red: 0.70, green: 0.80, blue: 0.82)
  static let panel = Color(red: 0.18, green: 0.19, blue: 0.17)
  static let panelFar = Color(red: 0.12, green: 0.13, blue: 0.12)
  static let signal = Color(.sRGB, red: 1, green: 119.0 / 255, blue: 61.0 / 255) // Waveform mark, #FF773D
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
  case power, inputs, quickInputs, mode, connection, addDevice, infraredOffer, speakers
  var id: Self { self }
}

extension EnvironmentValues {
  var sideToolbarEdge: HorizontalEdge? {
    if #available(iOS 27.1, *) { return toolbarVerticalEdge }
    return nil
  }

  var usesSideToolbar: Bool { sideToolbarEdge != nil }
}

private struct StateChangeMotion<Value: Equatable>: ViewModifier {
  let value: Value
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: value)
  }
}

extension View {
  func animateChange<Value: Equatable>(of value: Value) -> some View {
    modifier(StateChangeMotion(value: value))
  }

  /// Read the edge from the presenter. A centered sheet has no vertical toolbar of its own.
  @ViewBuilder func sheetAtToolbarEdge(_ edge: HorizontalEdge?) -> some View {
    if #available(iOS 27.1, *) {
      let placement: PresentationPlacement = switch edge {
      case .leading: .leading
      case .trailing: .trailing
      case nil: .automatic
      }
      presentationPlacement(placement)
    } else {
      self
    }
  }
}

struct RemoteView: View {
  @EnvironmentObject private var remote: Remote
  @EnvironmentObject private var purchase: LifetimePurchase
  @EnvironmentObject private var ads: Advertising
  @AppStorage("choseFreeWithAds.v1") private var hasChosenAdPlan = false
  @AppStorage("finishedFirstRemoteLayout.v1") private var finishedFirstLayout: Bool?
  @AppStorage("lastAdFreeOfferAt.v1") private var lastAdFreeOfferAt = 0.0
  @State private var pendingAdChoice = false
  @State private var showingAdChoice = false
  private enum VisitOffer { case checking, ready, banner, finished }
  @State private var visitOffer = VisitOffer.checking
  @State private var usedVolumeShortcut = false
  @ObservedObject private var volumeNavigation = VolumeNavigation.shared
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.sideToolbarEdge) private var sideToolbarEdge
  private var usesSideToolbar: Bool { sideToolbarEdge != nil }
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scene
  @State private var panel: Panel?
  @State private var addingDevice = false
  @State private var hingeOpen: Bool?
  @State private var page = 0
  @State private var layoutGeometry: FaceGeometry?
  @State private var revealVolume = false
  @State private var saved: RemoteArrangement?
  @State private var loadedLayoutID: String?
  @State private var originalLayout: RemoteArrangement?
  @State private var lifted: RemoteModule?
  @State private var activeDestination: WidgetDestination?
  @State private var pickedUp: RemoteModule?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var widgetPositions

  private var editing: Bool { originalLayout != nil }
  @State private var speakerLevel = 0.0

  private var equipment: Receiver? { remote.receiver }
  private var online: Bool { remote.receiver?.online == true }
  private var canControl: Bool { online && !remote.busy }
  private var canShowAds: Bool {
    equipment != nil && finishedFirstLayout == true && !pendingAdChoice && !showingAdChoice && !editing
      && !remote.hasPendingInfraredOffer && panel != .connection
  }
  private var visitBanner: AdFreeInvitation? {
    guard visitOffer == .banner, panel == nil, !usedVolumeShortcut, !volumeNavigation.requested else { return nil }
    return AdFreeInvitation(open: presentAdChoice, dismiss: {
      if visitOffer == .banner { visitOffer = .finished }
    })
  }
  private var deviceID: String? { equipment?.device.id }
  private var arrangement: RemoteArrangement {
    saved ?? equipment.map(RemoteArrangement.standard) ?? RemoteArrangement(modules: [], inputs: [])
  }

  var body: some View {
    NavigationStack {
      AdSupportedLayout(access: purchase.access, enabled: canShowAds, hingeOpen: hingeOpen,
                        offerResolved: visitOffer == .banner || visitOffer == .finished, invitation: visitBanner) { area in
        if let equipment, deviceID != nil {
          // Route on the full safe viewport, before a banner takes its share of the height.
          Group {
            if hingeOpen ?? ConsoleSplit.usesConsole(in: area) {
              ListeningConsole(device: equipment, editing: editing, open: { panel = $0 }) {
                handset(equipment, alongsideScene: true)
              }
            } else {
              handset(equipment, alongsideScene: false)
            }
          }.foregroundStyle(Palette.faceInk).tint(Palette.accentInk)
        } else if remote.savedDevices.isEmpty {
          SetupWelcome { panel = .addDevice }
        } else {
          DeviceSelectionView(settings: { panel = .connection })
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .animateChange(of: deviceID)
      .animateChange(of: remote.savedDevices.isEmpty)
      .background((equipment == nil ? Palette.paper : Palette.face).ignoresSafeArea())
      .navigationBarTitleDisplayMode(.inline)
      .toolbar(usesSideToolbar ? .visible : .hidden, for: .navigationBar)
      .toolbar {
        if #available(iOS 27.1, *), usesSideToolbar, let equipment {
          sideToolbar(equipment)
        }
      }
    }
    .trackRemoteHinge($hingeOpen)
    .preferredColorScheme(equipment == nil ? nil : .dark)
    .foregroundStyle(Palette.ink).tint(Palette.controlTint)
    .overlay(alignment: .top) {
      ZStack {
        if let text = remote.feedback, panel == nil, equipment == nil || text.count > 36 {
          Text(text).font(.footnote.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(.white).background(.black.opacity(0.87), in: Capsule())
            .contentTransition(.opacity)
        }
      }.animateChange(of: remote.feedback).allowsHitTesting(false)
    }
    .sheet(item: $panel, onDismiss: {
      addingDevice = false
      offerSetup()
    }) { item in
      ReceiverSheet(
        panel: item, arrangement: arrangement, equipment: equipment, addingDevice: $addingDevice, editPage: editLayout,
        saveInputs: { [deviceID] inputs in
          guard let deviceID, deviceID == self.deviceID, let equipment else { return }
          var next = arrangement
          next.inputs = inputs
          next.limitInputs(for: equipment)
          storeLayout(next)
        }
      ).environmentObject(remote)
        .presentationDetents(
          [.connection, .addDevice, .inputs, .quickInputs, .infraredOffer].contains(item) ? [.large] : [.medium, .large]
        )
        .presentationDragIndicator(.visible)
        .sheetAtToolbarEdge(sideToolbarEdge)
    }
    .sheet(isPresented: $showingAdChoice, onDismiss: {
      hasChosenAdPlan = true
      pendingAdChoice = false
      visitOffer = .finished
    }) {
      AdSettings(isReturning: !pendingAdChoice, continueWithAds: { showingAdChoice = false })
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.face)
        .interactiveDismissDisabled(purchase.busy)
        .sheetAtToolbarEdge(sideToolbarEdge)
    }
    .onChange(of: purchase.access) {
      if purchase.access == .adFree {
        ads.deactivate()
        showingAdChoice = false
        pendingAdChoice = false
        visitOffer = .finished
      } else if purchase.access == .free && pendingAdChoice {
        offerSetup()
      }
    }
    .onChange(of: deviceID, initial: true) { _, id in
      saved = id.flatMap { key in equipment.flatMap { RemoteArrangement.load(key, receiver: $0) } }
      // Older versions saved layouts as users edited. Snapshot legacy completion once,
      // before the first edit in this version, so a partial new layout can resume.
      if finishedFirstLayout == nil, id != nil { finishedFirstLayout = saved != nil }
      loadedLayoutID = id
      revealVolume = false
      page = 0
      speakerLevel = 0
      originalLayout = nil
      lifted = nil
      activeDestination = nil
      pickedUp = nil
      offerSetup()
    }
    .onChange(of: volumeNavigation.requested, initial: true) {
      if volumeNavigation.requested {
        usedVolumeShortcut = true
        if visitOffer != .checking { visitOffer = .finished }
      }
      if volumeNavigation.requested && equipment == nil {
        if remote.savedDevices.isEmpty {
          volumeNavigation.requested = false
          panel = .addDevice
        } else {
          remote.openVolumeTarget()
        }
      }
    }
    .onChange(of: online) { _, connected in
      if connected && remote.hasPendingInfraredOffer { offerSetup() }
    }
    .onChange(of: page) { if page != 0 { pickedUp = nil } }
    .sensoryFeedback(.selection, trigger: editing)
    .onChange(of: scene, initial: true) { _, phase in
      if phase == .background {
        remote.disconnected()
        visitOffer = .checking
        usedVolumeShortcut = false
      }
      if phase == .active {
        remote.becameActive()
        offerSetup()
      }
    }
    .task(id: scene == .active && finishedFirstLayout == true) {
      guard scene == .active, finishedFirstLayout == true else { return }
      await purchase.refreshOnActivation()
      guard !Task.isCancelled, purchase.access == .free, visitOffer == .checking else { return }
      visitOffer = usedVolumeShortcut ? .finished : .ready
      offerSetup()
    }
    .task(id: refreshDeviceID) {
      guard refreshDeviceID != nil else { return }
      while !Task.isCancelled {
        await remote.refresh()
        try? await Task.sleep(for: .seconds(remote.receiver?.device.profile == "bluos" ? 30 : 5))
      }
    }
  }

  private var refreshDeviceID: String? {
    scene == .active && !addingDevice && panel != .addDevice ? deviceID : nil
  }

  private var devicesButton: some View {
    Button("Devices", systemImage: "chevron.left", action: remote.showDevices)
      .accessibilityLabel("Back to devices").accessibilityIdentifier("backToDevices")
  }

  @available(iOS 27.1, *)
  @ToolbarContentBuilder private func sideToolbar(_ device: Receiver) -> some ToolbarContent {
    if editing {
      ToolbarItem(placement: .topBarPinnedTrailing) {
        Button("Done", systemImage: "checkmark", action: completeLayout)
          .accessibilityIdentifier("finish-editing")
      }
      ToolbarItem(placement: .topBarTrailing) { addControlMenu(device) }
      ToolbarOverflowMenu { layoutOptions(device) }
    } else {
      if remote.savedDevices.count > 1 {
        ToolbarItem(placement: .topBarLeading) { devicesButton }
      }
      ToolbarItemGroup(placement: .topBarTrailing) {
        editButton
        settingsButton
      }
      ToolbarOverflowMenu { receiverCommands(device) }
    }
  }

  private var editButton: some View {
    Button("Edit", systemImage: "square.and.pencil", action: editLayout)
      .accessibilityLabel("Customize remote")
  }

  private var settingsButton: some View {
    Button("Settings", systemImage: "gearshape") { panel = .connection }
  }

  @ViewBuilder private func navigationBar(_ device: Receiver) -> some View {
    if editing {
      editingBar(device)
    } else {
      HStack(spacing: 12) {
        if remote.savedDevices.count > 1 {
          devicesButton.font(RemoteType.label(17)).frame(minHeight: 44)
        } else {
          OtohaSignature(font: RemoteType.display(26), tracking: -0.6)
        }
        Spacer()
        editButton.font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium)).frame(minHeight: 44)
        Menu {
          Button("Customize remote", systemImage: "slider.horizontal.3", action: editLayout)
          settingsButton
          Divider()
          receiverCommands(device)
        } label: {
          Image(systemName: "ellipsis").font(.headline)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel("Remote options").accessibilityIdentifier("remoteOptions")
      }.padding(.leading, 22).padding(.trailing, 12)
    }
  }

  @ViewBuilder private func receiverCommands(_ device: Receiver) -> some View {
    if device.actions.contains("standby") || remote.canWake {
      Button("Power", systemImage: "power") { panel = .power }
    }
    let pinned = arrangement.quickInputs(for: device)
    if !pinned.isEmpty {
      Menu("Quick inputs", systemImage: "cable.connector") {
        ForEach(pinned) { source in
          Button(source.name, systemImage: source.icon) { Task { await remote.send("source", source.id) } }
            .disabled(!canControl)
        }
      }
    }
  }

  private func editLayout() {
    guard deviceID != nil, !editing else { return }
    originalLayout = arrangement
    pickedUp = nil
    panel = nil
  }

  private func finishEditing() {
    lifted = nil
    activeDestination = nil
    if saved == nil { storeLayout(arrangement) }
    originalLayout = nil
    pickedUp = nil
  }

  private func storeLayout(_ next: RemoteArrangement) {
    guard let id = deviceID, id == loadedLayoutID else { return }
    next.save(id)
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
      saved = next
      pickedUp = nil
    }
  }

  private func addControlMenu(_ device: Receiver) -> some View {
    let available = RemoteModule.available(for: device)
    let library = layoutGeometry?.pages(for: arrangement, available: available).dropFirst().first?.widgets
      ?? arrangement.ordered(available).filter { !arrangement.modules.contains($0) }
    return Menu {
      Section("Add to front page") {
        ForEach(library) { widget in
          Button(widget.name, systemImage: widget.symbol) {
            page = 0
            pickedUp = widget
          }
          .disabled(layoutGeometry.map { $0.adding(widget, to: arrangement, available: available) == nil } ?? false)
        }
      }
    } label: {
      if usesSideToolbar {
        Label("Add a control", systemImage: "plus")
      } else {
        Image(systemName: "plus").font(.headline).frame(width: 44, height: 44)
          .background { Circle().fill(Palette.faceKey).frame(width: 32, height: 32) }
      }
    }.disabled(library.isEmpty).accessibilityLabel("Add a control").accessibilityIdentifier("add-control")
  }

  @ViewBuilder private func layoutOptions(_ device: Receiver) -> some View {
    if RemoteModule.available(for: device).contains(.inputs) {
      Button("Choose favorite inputs", systemImage: "pin") { panel = .quickInputs }
    }
    if let originalLayout {
      Button("Undo layout changes", systemImage: "arrow.uturn.backward") { storeLayout(originalLayout) }
        .disabled(originalLayout == arrangement)
    }
    Button("Restore recommended layout", systemImage: "arrow.counterclockwise") {
      storeLayout(.standard(device))
    }
  }

  private func completeLayout() {
    if finishedFirstLayout != true {
      // Only a customer's first Done can queue this sheet, including when StoreKit is still checking.
      pendingAdChoice = !hasChosenAdPlan && ads.bannerID != nil && purchase.access != .adFree
      finishedFirstLayout = true
    }
    finishEditing()
    offerSetup()
  }

  private func editingBar(_ device: Receiver) -> some View {
    HStack(spacing: 6) {
      addControlMenu(device)
      Text(pickedUp.map { "Place " + $0.name } ?? "Edit layout")
        .font(RemoteType.label(17, relativeTo: .headline).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        .contentTransition(.opacity).animateChange(of: pickedUp)
      Spacer(minLength: 0)
      Menu { layoutOptions(device) } label: {
        Image(systemName: "ellipsis").frame(width: 44, height: 44)
      }.accessibilityLabel("Layout options")
      Button(action: completeLayout) {
        HStack(spacing: 5) {
          Image(systemName: "checkmark").foregroundStyle(Palette.signal)
          Text("Done")
        }.font(RemoteType.label(16, relativeTo: .subheadline).weight(.semibold))
          .padding(.horizontal, 11).padding(.vertical, 6)
      }.buttonStyle(PanelKeyStyle()).accessibilityLabel("Done").accessibilityIdentifier("finish-editing")
    }.buttonStyle(.plain).padding(.leading, 10).padding(.trailing, 16)
  }

  private func add(_ widget: RemoteModule, device: Receiver) {
    let available = RemoteModule.available(for: device)
    guard let layoutGeometry else {
      guard available.contains(widget) else { return }
      var next = arrangement
      next.place(widget, at: nil, front: arrangement.ordered(available).filter(arrangement.modules.contains))
      storeLayout(next)
      return
    }
    guard let next = layoutGeometry.adding(widget, to: arrangement, available: available) else {
      remote.notify("This control needs a larger front page. Try rotating your phone.")
      return
    }
    storeLayout(next)
    page = 0
  }

  private func placementBoard(_ anchors: [WidgetRegion: Anchor<CGRect>], layout: FaceGeometry, device: Receiver) -> some View {
    GeometryReader { area in
      let regions = anchors.mapValues { area[$0] }
      let available = RemoteModule.available(for: device)
      let paired = layout.pairsUtilities
      let front = layout.pages(for: arrangement, available: available)[0]
      let columns = [front.side] + front.columns
      let rows = columns.flatMap { arrangement.bands($0, paired: paired) }
      let frames = Dictionary(uniqueKeysWithValues: rows.compactMap { band -> (RemoteModule, CGRect)? in
        guard let anchor = band.first, let frame = regions[.row(anchor)] else { return nil }
        return (anchor, frame)
      })
      let source = lifted ?? pickedUp
      let landings = source.map {
        arrangement.landings(for: $0, rows: rows, frames: frames, empty: regions[.empty],
                             available: available, layout: layout, paired: paired)
      } ?? []
      let viewport = regions[.viewport] ?? CGRect(origin: .zero, size: area.size)
      ZStack(alignment: .topLeading) {
        ForEach(landings) { landing in
          Button { if lifted == nil { storeLayout(landing.arrangement) } } label: {
            LandingOutline(landing: landing, highlighted: activeDestination == landing.id)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(landing.accessibilityLabel)
          .accessibilityIdentifier(landing.accessibilityID)
          .frame(width: landing.frame.width, height: landing.frame.height)
          .position(x: landing.frame.midX, y: landing.frame.midY)
          .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .mask(alignment: .topLeading) { Rectangle().frame(width: viewport.width, height: viewport.height).offset(x: viewport.minX, y: viewport.minY) }
      .allowsHitTesting(source != nil)
      .animation(reduceMotion ? nil : .snappy(duration: 0.17), value: source)
      .background {
        WidgetReorder(enabled: panel == nil && scene == .active && !showingAdChoice, editing: editing,
                      reduceMotion: reduceMotion, regions: regions, landings: landings, viewport: viewport) { widget in
          lifted = widget
          pickedUp = nil
          activeDestination = nil
          if widget != .inputs { editLayout() }
        } move: {
          editLayout()
          page = 0
        } hover: { activeDestination = $0 } release: { widget, stationary, landing in
          withAnimation(reduceMotion ? nil : .snappy(duration: 0.20)) {
            lifted = nil
            activeDestination = nil
            if let landing { storeLayout(landing.arrangement) }
          }
          if stationary && widget == .inputs { panel = .quickInputs }
        }
        .allowsHitTesting(false)
      }
    }
  }

  private func offerSetup() {
    guard panel == nil, let deviceID, loadedLayoutID == deviceID, !editing, !showingAdChoice else { return }
    if remote.hasPendingInfraredOffer {
      if online { panel = .infraredOffer }
    } else if finishedFirstLayout != true {
      editLayout()
    } else if purchase.access == .free, scene == .active, !volumeNavigation.requested {
      if pendingAdChoice {
        presentAdChoice()
      } else if visitOffer == .ready {
        guard !usedVolumeShortcut, ads.bannerID != nil else { visitOffer = .finished; return }
        let now = Date.now.timeIntervalSince1970
        // Start older installations with a full week before their first automatic sheet.
        if lastAdFreeOfferAt <= 0 || lastAdFreeOfferAt > now { lastAdFreeOfferAt = now }
        if now - lastAdFreeOfferAt >= 7 * 24 * 60 * 60 { presentAdChoice() }
        else { visitOffer = .banner }
      }
    }
  }

  private func presentAdChoice() {
    visitOffer = .finished
    lastAdFreeOfferAt = Date.now.timeIntervalSince1970
    showingAdChoice = true
  }

  private func handset(_ device: Receiver, alongsideScene: Bool) -> some View {
    GeometryReader { area in
      VStack(spacing: 0) {
        if !usesSideToolbar {
          let short = area.size.height < 450
          navigationBar(device)
            .padding(.top, alongsideScene ? 2 : (short ? 4 : 12))
            .padding(.bottom, alongsideScene ? 2 : (short ? 2 : 8))
        }
        dashboard(device, alongsideScene: alongsideScene)
      }
      .animation(reduceMotion || lifted != nil ? nil : .easeInOut(duration: 0.20), value: editing)
    }
  }

  private func dashboard(_ device: Receiver, alongsideScene: Bool) -> some View {
    GeometryReader { geometry in
      let size = geometry.size
      let layout = FaceGeometry(
        size: size, fold: nil, wide: !alongsideScene && (widthClass == .regular || size.width >= 620 || size.width > size.height),
        accessibility: typeSize.isAccessibilitySize, speaker: device.speaker, footer: 44, alongsideScene: alongsideScene)
      let faces = layout.pages(for: arrangement, available: RemoteModule.available(for: device))
      let volumePage = volumeNavigation.requested && loadedLayoutID == device.device.id && scene == .active
        ? faces.firstIndex { $0.widgets.contains(.volume) }
        : nil
      if !faces.isEmpty {
        RemotePager(
          page: $page, titles: faces.map(\.name), enabled: panel == nil && scene == .active,
          swipeEnabled: !editing && lifted == nil, layout: layout
        ) { index in
          face(faces[index], layout: layout, device: device)
            .background {
              Color.clear.contentShape(Rectangle()).onLongPressGesture(perform: editLayout)
                .accessibilityHidden(true)
            }
        }
        .overlayPreferenceValue(WidgetBounds.self) { placementBoard($0, layout: layout, device: device) }
        .id(deviceID)
        .onChange(of: layout, initial: true) { layoutGeometry = layout }
        .onDisappear {
          lifted = nil
          pickedUp = nil
          activeDestination = nil
        }
        .onChange(of: faces[0].widgets) {
          if let pickedUp, !RemoteModule.available(for: device).contains(pickedUp) { self.pickedUp = nil }
        }
        .onChange(of: volumePage, initial: true) {
          guard let volumePage else { return }
          if editing { finishEditing() }
          revealVolume = alongsideScene || faces[volumePage].extra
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
          console(face, layout: layout, device: device).padding(.top, layout.rightToolbarHeight)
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
    RemoteEquipmentHeader(receiver: device, name: remote.displayName(for: device.device), message: panel == nil ? remote.feedback : nil, editingLayout: editing) {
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
        moduleColumn(face.side, device: device, layout: layout)
          .padding(.horizontal, 18)
      }
    }.frame(height: height, alignment: .top)
  }

  @ViewBuilder private func console(_ face: RemoteFace, layout: FaceGeometry, device: Receiver) -> some View {
    if face.extra || (layout.alongsideScene && !face.widgets.isEmpty && lifted == nil && pickedUp == nil) {
      ScrollViewReader { proxy in
        ScrollView {
          scrollingRows(face.widgets, device: device, layout: layout, onFront: !face.extra)
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .widgetRegion(.viewport)
        .accessibilityIdentifier(face.extra ? "moreControlsScroll" : "frontControlsScroll")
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
      }.frame(maxWidth: .infinity, maxHeight: .infinity).widgetRegion(.empty)
    } else {
      HStack(spacing: 8) {
        ForEach(face.columns.indices, id: \.self) { column in
          moduleColumn(face.columns[column], device: device, layout: layout, lastColumn: column == face.columns.count - 1)
        }
      }.padding(.horizontal, 16)
    }
  }

  private func scrollingRows(_ modules: [RemoteModule], device: Receiver, layout: FaceGeometry, onFront: Bool) -> some View {
    let spacing: CGFloat = editing ? 12 : 7
    return VStack(spacing: spacing) {
      ForEach(arrangement.bands(modules, paired: layout.pairsUtilities), id: \.self) { band in
        HStack(spacing: spacing) {
          ForEach(band) { widget in
            widgetView(widget, device: device, layout: layout, onFront: onFront).id(widget)
              .widgetRegion(.widget(widget))
          }
        }
        .widgetRegion(onFront ? band.first.map(WidgetRegion.row) : nil)
        .frame(height: editing ? nil : band.map {
          $0.minimumHeight(compact: layout.compact, accessibility: layout.accessibility, speaker: device.speaker)
        }.max())
      }
    }
    // Leave room for the card corners as they tilt inside the scroll viewport.
    .padding(.horizontal, editing ? 3 : 0).padding(.top, editing ? 8 : 0).padding(.bottom, 10)
  }

  @ViewBuilder private func moduleColumn(_ modules: [RemoteModule], device: Receiver, layout: FaceGeometry, lastColumn: Bool = false) -> some View {
    if editing && lifted == nil && pickedUp == nil {
      ScrollView {
        scrollingRows(modules, device: device, layout: layout, onFront: true)
      }.scrollBounceBehavior(.basedOnSize)
    } else {
      GeometryReader { area in
        let bands = arrangement.bands(modules, paired: layout.pairsUtilities)
        let minima = bands.map { band in
          band.map { $0.minimumHeight(compact: layout.compact, accessibility: typeSize.isAccessibilitySize,
                                      speaker: device.speaker) }.max() ?? 0
        }
        let source = lifted ?? pickedUp
        let append = lastColumn && source.map { widget in
          !layout.pages(for: arrangement, available: RemoteModule.available(for: device))[0].widgets.contains(widget)
        } == true
        let endHeight: CGFloat = append ? min(48, area.size.height * 0.18) : 0
        let budget = max(0, area.size.height - CGFloat(max(0, bands.count - 1)) * 7 - (append ? endHeight + 7 : 0))
        let baseline = max(1, minima.reduce(0, +))
        let surplus = max(0, budget - baseline) / CGFloat(max(1, bands.count))
        VStack(spacing: 7) {
          ForEach(bands.indices, id: \.self) { index in
            HStack(spacing: 7) {
              ForEach(bands[index]) { kind in
                widgetView(kind, device: device, layout: layout, onFront: true)
                  .widgetRegion(.widget(kind))
              }
            }
            .widgetRegion(bands[index].first.map(WidgetRegion.row))
            .frame(height: minima[index] * min(1, budget / baseline)
                      + (bands[index].contains(.volume) ? 0 : min(26, surplus)))
          }
          if append { Color.clear.frame(height: endHeight).widgetRegion(.empty) }
        }
      }
    }
  }

  @ViewBuilder private func widgetView(_ widget: RemoteModule, device: Receiver, layout: FaceGeometry, onFront: Bool) -> some View {
    let face = AnyView(module(widget, device: device)).frame(maxWidth: .infinity, maxHeight: .infinity)
    if editing && (lifted == nil && pickedUp == nil || !onFront) {
      EditableRemoteWidget(widget: widget, onFront: onFront) {
        if !onFront { add(widget, device: device) }
        else { pickedUp = widget }
      } remove: {
        var next = arrangement
        next.modules.remove(widget)
        storeLayout(next)
      } content: {
        face.frame(minHeight: widget.minimumHeight(compact: layout.compact, accessibility: layout.accessibility,
                                                   speaker: device.speaker))
      }
      .modifier(EditWiggle(widget: widget, still: pickedUp == widget || lifted == widget))
      .opacity(lifted == widget ? 0.24 : 1)
      .matchedGeometryEffect(id: widget, in: widgetPositions)
    } else {
      face.opacity(lifted == widget ? 0.25 : 1)
        .allowsHitTesting(!editing && lifted == nil)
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
    case .power: powerRow(device)
    case .harman: soundMode
    case .playback: playback
    case .navigation: navigationPad
    }
  }

  private func volumeConsole(_ device: Receiver) -> some View {
    VolumeConsole(requested: device.speaker ? Int(speakerLevel) : nil,
                  enabled: canControl && (device.speaker || device.actions.contains("louder")) && scene == .active && panel == nil && !editing,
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
          muteKey
        }.buttonStyle(PanelKeyStyle()).accessibilityLabel("Mute options").disabled(!canControl)
      } else {
        Button { Task { await remote.send("mute") } } label: { muteKey }
          .buttonStyle(PanelKeyStyle()).accessibilityLabel("Mute").disabled(!canControl || !device.actions.contains("mute"))
      }
    }
  }

  private var muteKey: some View {
    Label {
      Text("Mute")
    } icon: {
      Image(systemName: "speaker.slash.fill").foregroundStyle(Palette.signal)
    }.font(RemoteType.label(15, relativeTo: .subheadline).weight(.semibold))
      .padding(.horizontal, 13).padding(.vertical, 6)
  }

  private func rowTitle(_ title: String) -> some View {
    Text(title).font(RemoteType.display(24, relativeTo: .headline)).tracking(-0.15).accessibilityAddTraits(.isHeader)
  }

  private func powerRow(_ device: Receiver) -> some View {
    let action = device.powerButtonAction
    return HStack(spacing: 0) {
      Button {
        if let action { Task { await remote.send(action.rawValue) } }
      } label: {
        utility("Power", detail: action?.label ?? device.connection.rawValue, symbol: "power", showsChevron: editing)
      }
      .disabled(action == nil || remote.busy)
      .accessibilityLabel(action == .toggle ? "Turn power on or off" : "Power")
      .accessibilityValue(action?.label ?? device.connection.rawValue)
      .accessibilityIdentifier("powerButton")

      if !editing {
        Button { panel = .power } label: {
          Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Palette.faceSecondary)
            .frame(width: 44).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .accessibilityLabel("Power options")
      }
    }
    .overlay(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1).allowsHitTesting(false) }
  }

  private func utility(_ name: String, detail: String, symbol: String, showsChevron: Bool = true) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 7) {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.signal)
        Spacer(minLength: 3)
        if showsChevron { Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Palette.faceSecondary) }
      }
      rowTitle(name)
      Text(detail).font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
        .contentTransition(.opacity).animateChange(of: detail)
        .foregroundStyle(Palette.faceSecondary)
    }.padding(.horizontal, 10).padding(.vertical, 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
          Button("Next sound mode", systemImage: "arrow.clockwise") { Task { await remote.send("harman") } }
          Button("Match stereo display", systemImage: "arrow.triangle.2.circlepath") { panel = .mode }
        }
      } label: {
        utility("Sound mode", detail: state?.mode?.rawValue ?? "Choose mode", symbol: "waveform")
          .overlay(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1) }
      }.disabled(!canControl).accessibilityLabel("Sound mode")
        .accessibilityValue(state?.mode?.rawValue ?? "Choose the mode shown on your stereo").accessibilityIdentifier("soundMode")
  }

  private var quickInputs: some View {
    let pinned = arrangement.quickInputs(for: equipment)
    let last = Source.available(equipment).first { $0.id == equipment?.lastSource }
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        rowTitle("Inputs")
        Spacer()
        if let last {
          Text((typeSize.isAccessibilitySize ? "Sent · " : "Last chosen · ") + last.name)
            .font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(Palette.faceSecondary)
        }
      }
      GeometryReader { area in
        let hasMore = pinned.count < Source.available(equipment).count || pinned.isEmpty
        let moreWidth: CGFloat = pinned.isEmpty ? area.size.width - 6 : pinned.count == RemoteArrangement.quickInputLimit ? 48 : (area.size.width - 6) / CGFloat(pinned.count + 1)
        HStack(spacing: 3) {
          ForEach(pinned) { source in
            let selected = source.id == last?.id
            Button { Task { await remote.send("source", source.id) } } label: {
              keyLegend(source.name, symbol: source.icon).frame(maxWidth: .infinity, maxHeight: .infinity)
            }.buttonStyle(PanelKeyStyle(marked: selected)).disabled(!canControl)
              .accessibilityLabel(source.name).accessibilityValue(selected ? "Last chosen" : "")
          }
          if hasMore {
            Button { panel = .inputs } label: {
              Group {
                if pinned.count == RemoteArrangement.quickInputLimit { Image(systemName: "ellipsis") }
                else { keyLegend(pinned.isEmpty ? "Choose input" : "More", symbol: "ellipsis") }
              }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.buttonStyle(PanelKeyStyle()).frame(width: max(44, moreWidth))
              .accessibilityLabel("More inputs").accessibilityIdentifier("moreInputs")
          }
        }.padding(3)
          .background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 9))
      }.frame(height: typeSize.isAccessibilitySize ? 75 : 59)
    }.frame(maxHeight: .infinity, alignment: .center)
      .contentTransition(.opacity).animateChange(of: last?.id)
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
      }.padding(3).frame(height: 57)
        .background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 9))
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
            .foregroundStyle(Palette.signal).background(Palette.panelFar, in: Circle())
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
    }.buttonStyle(PanelKeyStyle(ink: action == "play" ? Palette.signal : Palette.faceInk))
      .disabled(!canControl || equipment?.actions.contains(action) != true).accessibilityLabel(
      label
    ).accessibilityIdentifier("extra-" + action)
  }
}

private struct EditWiggle: ViewModifier {
  let widget: RemoteModule
  let still: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @ViewBuilder func body(content: Content) -> some View {
    if reduceMotion || still { content }
    else {
      let index = RemoteModule.allCases.firstIndex(of: widget) ?? 0
      let tilt = index.isMultiple(of: 2) ? 0.52 : -0.62
      content.phaseAnimator([false, true]) { view, phase in
        view.rotationEffect(.degrees(phase ? tilt : -tilt))
      } animation: { _ in .easeInOut(duration: 0.15 + Double(index % 3) * 0.015) }
    }
  }
}

private struct EditableRemoteWidget<Content: View>: View {
  let widget: RemoteModule
  let onFront: Bool
  let activate: () -> Void
  let remove: () -> Void
  @ViewBuilder let content: () -> Content

  var body: some View {
    let tile = ZStack {
      content()
        .padding(.horizontal, 12).padding(.top, 38).padding(.bottom, 12)
        .allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityHidden(true)
      Button(action: activate) { Color.clear.contentShape(Rectangle()) }
        .buttonStyle(.plain).accessibilityLabel(onFront ? "Move " + widget.name : "Add " + widget.name + " to front page")
        .accessibilityHint(onFront ? "Choose an outlined position." : "")
        .accessibilityIdentifier((onFront ? "placed-" : "add-") + widget.rawValue)
    }
    .background(Palette.faceKey.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
    .overlay {
      RoundedRectangle(cornerRadius: 14)
        .strokeBorder(Palette.accentInk.opacity(0.55),
                      lineWidth: 1)
        .allowsHitTesting(false)
    }
    if onFront {
      tile
        .overlay(alignment: .topLeading) {
          Button(action: remove) { badge("minus", color: Palette.faceInk) }
            .buttonStyle(.plain)
            .offset(y: -2)
            .accessibilityLabel("Move " + widget.name + " to More controls")
            .accessibilityIdentifier("remove-" + widget.rawValue)
        }
    } else {
      tile.overlay(alignment: .topTrailing) {
        badge("plus", color: Palette.signal).offset(y: -2)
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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
      .background {
        if configuration.isPressed { RoundedRectangle(cornerRadius: 7).fill(Palette.faceKey) }
      }
      .contentShape(Rectangle())
      .opacity(enabled ? 1 : 0.5)
      .animateChange(of: enabled)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
  }
}

/// The dark lower edge disappears under pressure. The pilot light belongs to the last input request.
struct PanelKeyStyle: ButtonStyle {
  var marked = false
  var ink = Palette.faceInk
  @Environment(\.isEnabled) private var enabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    let pressed = enabled && configuration.isPressed
    let cap = RoundedRectangle(cornerRadius: 6, style: .continuous)
    configuration.label
      .foregroundStyle(ink)
      .background(pressed ? Palette.panelFar : Palette.faceKey, in: cap)
      .overlay { cap.strokeBorder(Palette.faceLine, lineWidth: 1) }
      .overlay(alignment: .topLeading) {
        if marked {
          Circle().fill(Palette.signal).frame(width: 6, height: 6)
            .padding(5).accessibilityHidden(true)
        }
      }
      .offset(y: pressed && !reduceMotion ? 2 : 0)
      .background { cap.fill(Palette.face).offset(y: 2) }
      .frame(minWidth: 44, minHeight: 44)
      .contentShape(Rectangle())
      .opacity(enabled ? 1 : 0.50)
      .animateChange(of: enabled)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: pressed)
  }
}
