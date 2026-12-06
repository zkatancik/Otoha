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

enum Panel: Hashable, Identifiable {
  case power, inputs, mode, connection, addDevice, infraredOffer, speakers
  case handset(HarmanControlGroup)
  case favorites(RemoteModule)

  var editedModule: RemoteModule? {
    if case .favorites(let module) = self { return module }
    return nil
  }
  var id: Self { self }
  var needsLargeSheet: Bool {
    if case .handset = self { return true }
    return editedModule != nil || [.connection, .addDevice, .inputs, .infraredOffer].contains(self)
  }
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
  @State private var showingAdChoiceSheet = false
  @State private var showingWeeklyReminder = false
  private var showingAdChoice: Bool { showingAdChoiceSheet || showingWeeklyReminder }
  @State private var consideredOffer = false
  @State private var rootVisible = false
  enum Opening {
    case checking, ready, deferredFooter

    func waitsForRemote(layoutReady: Bool) -> Bool { self == .checking || !layoutReady }

    // The first result fixes the footer geometry until the next visit.
    mutating func finishChecking(verified: Bool) {
      guard self == .checking else { return }
      self = verified ? .ready : .deferredFooter
    }

    mutating func enteredBackground() {
      if self == .deferredFooter { self = .checking }
    }
  }
  @State private var opening = Opening.checking
  private enum LaunchMark: Equatable {
    case centered, revealing(CGRect?), finished

    var destination: CGRect? {
      if case .revealing(let rect) = self { return rect }
      return nil
    }
  }
  @State private var launchMark = LaunchMark.centered
  @State private var checkingAppOpen = false
  @State private var usedVolumeShortcut = false
  @ObservedObject private var volumeNavigation = VolumeNavigation.shared
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.sideToolbarEdge) private var sideToolbarEdge
  private var usesSideToolbar: Bool { sideToolbarEdge != nil }
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scene
  @State private var panel: Panel?
  @State private var addingDevice = false
  @State private var page = 0
  @State private var layoutGeometry: FaceGeometry?
  @State private var revealVolume = false
  @State private var saved: RemoteArrangement?
  @State private var loadedLayoutID: String?
  @State private var originalLayout: RemoteArrangement?
  @State private var lifted: RemoteModule?
  @State private var dragPreview: RemoteArrangement?
  @State private var dragStartPage = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var editing: Bool { originalLayout != nil }
  @State private var speakerLevel = 0.0

  private var equipment: Receiver? { remote.receiver }
  private var online: Bool { remote.receiver?.online == true }
  private var canControl: Bool { online && !remote.busy }
  private var canShowFooter: Bool {
    !editing && panel == nil && !showingAdChoice && !pendingAdChoice && !remote.hasPendingInfraredOffer
  }

  private var weeklyOfferDue: Bool {
    lastAdFreeOfferAt > 0 && Date.now.timeIntervalSince1970 - lastAdFreeOfferAt >= 7 * 86400
  }

  private var normalRemoteVisit: Bool {
    rootVisible && equipment != nil && finishedFirstLayout == true && canShowFooter &&
      !usedVolumeShortcut && !volumeNavigation.requested && !weeklyOfferDue
  }

  private var deviceID: String? { equipment?.device.id }
  private var preparingRemote: Bool { opening.waitsForRemote(layoutReady: loadedLayoutID == deviceID) }
  private var coversRemote: Bool {
    preparingRemote || checkingAppOpen || ads.presentingOpen != nil
  }
  private var arrangement: RemoteArrangement {
    saved ?? equipment.map(RemoteArrangement.standard) ?? RemoteArrangement(modules: [], inputs: [])
  }

  private func adSupported<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
    AdSupportedLayout(access: purchase.access, enabled: opening == .ready && canShowFooter && !checkingAppOpen,
                      goAdFree: presentAdChoice, content: content)
  }

  private var navigation: some View {
    NavigationStack {
      GeometryReader { area in
        if preparingRemote {
          Color.clear
        } else if let equipment {
          Group {
            if ConsoleSplit.usesConsole(in: area) {
              ListeningConsole(device: equipment, editing: editing, open: { panel = $0 }) {
                adSupported { handset(equipment, alongsideScene: true) }
              }
            } else {
              adSupported { handset(equipment, alongsideScene: false) }
            }
          }.foregroundStyle(Palette.faceInk).tint(Palette.accentInk)
        } else {
          adSupported {
            if remote.savedDevices.isEmpty {
              SetupWelcome(search: { panel = .addDevice }, settings: { panel = .connection })
            } else {
              DeviceSelectionView(settings: { panel = .connection })
            }
          }
        }
      }
      .onAppear { rootVisible = true }
      .onDisappear { rootVisible = false }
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
  }

  var body: some View {
    navigation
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
    .accessibilityHidden(coversRemote)
    .allowsHitTesting(!coversRemote)
    .environment(\.reservesLaunchMark, launchMark != .finished && !reduceMotion)
    .overlayPreferenceValue(SignatureMarkBounds.self) { signature in
      if launchMark != .finished || coversRemote {
        openingArtwork(signature: signature).transition(.identity)
      }
    }
    .task(id: opening == .checking && scene == .active) {
      guard opening == .checking, scene == .active else { return }
      // A stalled purchase check must not block the controls or resize them later in this visit.
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      opening.finishChecking(verified: false)
    }
    .task(id: checkingAppOpen && scene == .active) {
      guard checkingAppOpen, scene == .active else { return }
      // A slow entitlement check forfeits this opening. Never wait for an ad to load.
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      checkingAppOpen = false
    }
    .sheet(item: $panel, onDismiss: {
      addingDevice = false
      offerSetup()
    }) { item in
      ReceiverSheet(
        panel: item, arrangement: arrangement, equipment: equipment, addingDevice: $addingDevice, editPage: editLayout,
        saveControls: { [deviceID] module, selection in
          guard let deviceID, deviceID == self.deviceID else { return }
          var next = arrangement
          next.selectControls(selection, for: module)
          storeLayout(next)
        }
      ).environmentObject(remote)
        .presentationDetents(
          item.needsLargeSheet ? [.large] : [.medium, .large]
        )
        .presentationDragIndicator(.visible)
        .sheetAtToolbarEdge(sideToolbarEdge)
    }
    .sheet(isPresented: $showingAdChoiceSheet, onDismiss: finishAdChoice) {
      AdSettings(presentation: pendingAdChoice ? .setup : .invitation, continueWithAds: { showingAdChoiceSheet = false })
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.face)
        .interactiveDismissDisabled(purchase.busy)
        .sheetAtToolbarEdge(sideToolbarEdge)
        .onAppear(perform: recordAdChoice)
    }
    .fullScreenCover(isPresented: $showingWeeklyReminder, onDismiss: finishAdChoice) {
      AdSettings(presentation: .weekly, continueWithAds: { showingWeeklyReminder = false })
        .interactiveDismissDisabled(purchase.busy)
        .onAppear(perform: recordAdChoice)
    }
    .onChange(of: purchase.access) { purchaseChanged() }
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
      dragPreview = nil
      offerSetup()
    }
    .onOpenURL { url in
      guard url == LinkedStereo.widgetURL else { return }
      volumeNavigation.requested = false
      checkingAppOpen = false
      consideredOffer = true
      usedVolumeShortcut = true
      remote.openLinkedStereo()
      if editing { finishEditing() }
      page = 0
      panel = remote.savedDevices.isEmpty ? .addDevice : nil
    }
    .onChange(of: volumeNavigation.requested, initial: true) {
      if volumeNavigation.requested {
        usedVolumeShortcut = true
        checkingAppOpen = false
        consideredOffer = true
      }
      if volumeNavigation.requested && equipment == nil {
        if remote.savedDevices.isEmpty {
          volumeNavigation.requested = false
          panel = .addDevice
        } else {
          remote.openLinkedStereo()
        }
      }
    }
    .onChange(of: online) { _, connected in
      if connected && remote.hasPendingInfraredOffer { offerSetup() }
    }
    .onChange(of: scene, initial: true) { _, phase in
      if phase == .background {
        opening.enteredBackground()
        remote.enteredBackground()
        consideredOffer = false
        ads.enteredBackground()
        checkingAppOpen = normalRemoteVisit && ads.canPresentOnReturn
        usedVolumeShortcut = false
      }
      if phase == .active {
        remote.becameActive()
        offerSetup()
      }
    }
    .task(id: scene == .active) {
      guard scene == .active else { return }
      await purchase.refreshOnActivation()
      guard !Task.isCancelled else { return }
      if checkingAppOpen, normalRemoteVisit { ads.presentAppOpen() }
      checkingAppOpen = false
      ads.followedAd = false
      ads.verifiedThisVisit = true
      offerSetup()
      opening.finishChecking(verified: true)
      ads.preloadAppOpen()
    }
    .task(id: ads.verifiedThisVisit && purchase.access == .free && scene != .background) {
      guard ads.verifiedThisVisit, purchase.access == .free, scene != .background else { return }
      await ads.prepare()
      if !Task.isCancelled { ads.preloadAppOpen() }
    }
    .task(id: refreshTarget) {
      guard refreshTarget != nil else { return }
      await remote.pollWhileActive()
    }
  }

  private func openingArtwork(signature: Anchor<CGRect>?) -> some View {
    GeometryReader { area in
      let dissolving = launchMark == .revealing(nil) && !coversRemote
      let target = signature.map { area[$0] }.flatMap { rect in
        CGRect(origin: .zero, size: area.size).contains(rect) ? rect : nil
      }
      let destination = coversRemote ? nil : launchMark.destination
      ZStack {
        Color("OpeningBackground")
          .opacity(coversRemote || launchMark == .centered || dissolving ? 1 : 0)
          .animation(reduceMotion ? nil : .easeOut(duration: 0.21), value: launchMark == .centered)
        OtohaMark(size: destination?.width ?? 64, cropped: destination != nil)
          .position(x: destination?.midX ?? area.size.width / 2, y: destination?.midY ?? area.size.height / 2)
      }
      .compositingGroup()
      .opacity(dissolving ? 0 : 1)
      .onChange(of: coversRemote, initial: true) {
        if coversRemote {
          if case .revealing = launchMark { launchMark = .finished }
        } else if launchMark == .centered {
          guard !reduceMotion else { launchMark = .finished; return }
          let motion = target == nil ? Animation.easeOut(duration: 0.21)
            : .timingCurve(0.30, 0.04, 0.20, 1, duration: 0.34)
          withAnimation(motion, completionCriteria: .removed) {
            launchMark = .revealing(target)
          } completion: {
            launchMark = .finished
          }
        }
      }
      .onChange(of: target) {
        // The user may edit or rotate the remote while the mark is traveling.
        if let destination = launchMark.destination, target != destination { launchMark = .finished }
      }
    }
    .ignoresSafeArea()
    .accessibilityElement(children: .ignore).accessibilityLabel("Opening Otoha")
    .accessibilityHidden(!coversRemote)
    .allowsHitTesting(coversRemote)
  }

  private func purchaseChanged() {
    if purchase.access == .adFree {
      checkingAppOpen = false
      ads.deactivate()
      showingAdChoiceSheet = false
      showingWeeklyReminder = false
      pendingAdChoice = false
      consideredOffer = true
    } else if purchase.access == .free && pendingAdChoice {
      offerSetup()
    }
  }

  private struct RefreshTarget: Equatable {
    let deviceID: String
    let networkRevision: Int
  }

  private var refreshTarget: RefreshTarget? {
    guard scene == .active, !addingDevice, panel != .addDevice, let deviceID else { return nil }
    return RefreshTarget(deviceID: deviceID, networkRevision: remote.networkRevision)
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
    ForEach(HarmanControlGroup.allCases.filter { group in device.handsetControls.contains { $0.group == group } }) { group in
      Button(group.title, systemImage: group.symbol) { panel = .handset(group) }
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
    panel = nil
  }

  private func finishEditing() {
    lifted = nil
    dragPreview = nil
    if saved == nil { storeLayout(arrangement) }
    originalLayout = nil
  }

  private func storeLayout(_ next: RemoteArrangement) {
    guard let id = deviceID, id == loadedLayoutID else { return }
    next.save(id)
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
      saved = next
    }
  }

  private func addControlMenu(_ device: Receiver) -> some View {
    let available = RemoteModule.available(for: device)
    let library = layoutGeometry?.pages(for: arrangement, available: available, keepLibrary: true).dropFirst().first?.widgets
      ?? arrangement.ordered(available).filter { !arrangement.modules.contains($0) }
    return Menu {
      Section("Add to front page") {
        ForEach(library) { widget in
          Button(widget.name, systemImage: widget.symbol) {
            add(widget, device: device)
          }
          .disabled(layoutGeometry.map { $0.adding(widget, to: arrangement, available: available, keepLibrary: true) == nil } ?? false)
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
    let available = RemoteModule.available(for: device)
    if available.contains(.inputs) {
      Button(RemoteModule.inputs.pickerTitle, systemImage: "pin") { panel = .favorites(.inputs) }
    }
    let panels = available.filter { $0 != .inputs && !$0.controlOptions(for: device).isEmpty }
    if !panels.isEmpty {
      Menu("Choose panel controls", systemImage: "slider.horizontal.3") {
        ForEach(panels) { module in
          Button(module.name, systemImage: module.symbol) { panel = .favorites(module) }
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
  }

  private func completeLayout() {
    if finishedFirstLayout != true {
      // Queue the offer when the first layout is finished, including while StoreKit is still checking.
      pendingAdChoice = !hasChosenAdPlan && ads.bannerID != nil && purchase.access != .adFree
      finishedFirstLayout = true
    }
    finishEditing()
    offerSetup()
  }

  private func editingBar(_ device: Receiver) -> some View {
    HStack(spacing: 2) {
      addControlMenu(device)
      Menu { layoutOptions(device) } label: {
        Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44)
          .background { Circle().fill(Palette.faceKey).frame(width: 32, height: 32) }
      }.accessibilityLabel("Layout options")
      Spacer()
      Button(action: completeLayout) {
        Text("Done").font(RemoteType.label(16, relativeTo: .subheadline).weight(.semibold))
          .foregroundStyle(Palette.face)
          .padding(.horizontal, 16).padding(.vertical, 7)
          .background(Palette.faceInk, in: Capsule())
          .frame(minHeight: 44)
      }.accessibilityIdentifier("finish-editing")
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
    guard let next = layoutGeometry.adding(widget, to: arrangement, available: available, keepLibrary: true) else {
      remote.notify("This control needs a larger front page. Try rotating your phone.")
      return
    }
    storeLayout(next)
    page = 0
  }

  private func dragSurface(_ anchors: [WidgetRegion: Anchor<CGRect>], layout: FaceGeometry, device: Receiver) -> some View {
    GeometryReader { area in
      let regions = anchors.mapValues { area[$0] }
      let columns = Dictionary(uniqueKeysWithValues: regions.compactMap { region, rect -> (Int, CGRect)? in
        guard case .column(let index) = region else { return nil }
        return (index, rect)
      })
      let placements = lifted.map {
        layout.placements(for: $0, in: arrangement, available: RemoteModule.available(for: device),
                          extra: page == 1, columns: columns)
      } ?? []
      WidgetReorder(enabled: scene == .active && panel == nil && !showingAdChoice,
                    editing: editing, reduceMotion: reduceMotion, regions: regions,
                    columns: columns, placements: placements, enterEditing: editLayout) { widget in
        dragStartPage = page
        lifted = widget
      } preview: { next in
        guard lifted != nil else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { dragPreview = next }
      } finish: { next in
        guard lifted != nil else { return }
        if let next { storeLayout(next) }
        else { page = dragStartPage }
        dragPreview = nil
        lifted = nil
      } turnPage: {
        dragPreview = nil
        page = page == 0 ? 1 : 0
      }
    }.allowsHitTesting(false)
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
      } else if ads.verifiedThisVisit && !consideredOffer {
        consideredOffer = true
        guard !usedVolumeShortcut, ads.bannerID != nil, !ads.suppressInlineAds else { return }
        let now = Date.now.timeIntervalSince1970
        if lastAdFreeOfferAt <= 0 || lastAdFreeOfferAt > now { lastAdFreeOfferAt = now }
        if weeklyOfferDue { showingWeeklyReminder = true }
      }
    }
  }

  private func presentAdChoice() {
    consideredOffer = true
    showingAdChoiceSheet = true
  }

  private func recordAdChoice() {
    lastAdFreeOfferAt = Date.now.timeIntervalSince1970
  }

  private func finishAdChoice() {
    hasChosenAdPlan = true
    pendingAdChoice = false
    consideredOffer = true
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
      let base = FaceGeometry(
        size: size, fold: nil, wide: !alongsideScene && (widthClass == .regular || size.width >= 620 || size.width > size.height),
        accessibility: typeSize.isAccessibilitySize, speaker: device.speaker, footer: 44, alongsideScene: alongsideScene)
      let available = RemoteModule.available(for: device)
      let layout = base.sized(for: arrangement, receiver: device, available: available)
      let faces = layout.pages(for: dragPreview ?? arrangement, available: available, keepLibrary: editing)
      let volumePage = volumeNavigation.requested && loadedLayoutID == device.device.id && scene == .active
        ? faces.firstIndex { $0.widgets.contains(.volume) }
        : nil
      if !faces.isEmpty {
        RemotePager(
          page: $page, titles: faces.map(\.name), enabled: panel == nil && scene == .active,
          carryingWidget: lifted != nil, layout: layout
        ) { index in
          face(faces[index], layout: layout, device: device)
            .widgetRegion(.page)
            .transformPreference(WidgetBounds.self) { if index != page { $0.removeAll() } }
        }
        .overlayPreferenceValue(WidgetBounds.self) { dragSurface($0, layout: layout, device: device) }
        .id(deviceID)
        .onChange(of: layout, initial: true) { layoutGeometry = layout }
        .onDisappear {
          lifted = nil
          dragPreview = nil
        }
        .onChange(of: volumePage, initial: true) {
          guard let volumePage else { return }
          if editing { finishEditing() }
          revealVolume = alongsideScene || faces[volumePage].extra || faces[volumePage].scrollingColumn != nil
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
  }

  private func sidePanel(
    _ face: RemoteFace, height: CGFloat, device: Receiver, layout: FaceGeometry
  ) -> some View {
    let largeHeader = face.side.isEmpty && (!editing || face.extra)
    let portraitHeight = min(height, largeHeader ? max(face.headerHeight, height * 0.50) : face.headerHeight)
    return VStack(spacing: 7) {
      header(device, height: portraitHeight)
      if !face.extra {
        controlColumn(face.side, column: -1, extra: false, inset: 18, device: device, layout: layout)
      }
    }.frame(height: height, alignment: .top)
  }

  @ViewBuilder private func console(_ face: RemoteFace, layout: FaceGeometry, device: Receiver) -> some View {
    HStack(spacing: 8) {
      ForEach(face.columns.indices, id: \.self) { column in
        controlColumn(face.columns[column], column: column, extra: face.extra,
                      inset: face.columns.count == 1 ? 16 : 0, device: device, layout: layout,
                      overflow: face.scrollingColumn == column)
      }
    }.padding(.horizontal, face.columns.count > 1 ? 16 : 0)
      .overlay {
        if face.widgets.isEmpty && !face.extra && lifted == nil {
          Button {
            editLayout()
            page = 1
          } label: {
            Label("Add controls", systemImage: "plus.circle").frame(minHeight: 44)
          }
        }
      }
  }

  private func controlColumn(_ modules: [RemoteModule], column: Int, extra: Bool, inset: CGFloat,
                             device: Receiver, layout: FaceGeometry, overflow: Bool = false) -> some View {
    GeometryReader { area in
      let scrolling = extra || layout.alongsideScene || overflow
      let topInset: CGFloat = scrolling && editing ? 10 : 0
      let size = CGSize(width: max(0, area.size.width - 2 * inset), height: max(0, area.size.height - topInset))
      let frames = layout.frames(for: modules, arrangement: dragPreview ?? arrangement,
                                 bounds: CGRect(origin: .zero, size: size), scrolling: scrolling)
      let height = scrolling ? max(size.height, (frames.values.map(\.maxY).max() ?? 0) + 10) : size.height
      let tiles = ZStack(alignment: .topLeading) {
        ForEach(modules) { widget in
          if let frame = frames[widget] {
            widgetView(widget, device: device, layout: layout, extra: extra)
              .frame(width: frame.width, height: frame.height)
              .widgetRegion(.widget(widget))
              .id(widget)
              .offset(x: frame.minX, y: frame.minY)
          }
        }
      }
      .frame(width: size.width, height: height, alignment: .topLeading)
      .background {
        if editing {
          Color.clear.contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { point in
              if lifted == nil && !frames.values.contains(where: { $0.contains(point) }) { completeLayout() }
            }
            .accessibilityHidden(true)
        }
      }
      .widgetRegion(.column(column))
      .padding(.horizontal, inset).padding(.top, topInset)
      if scrolling {
        ScrollViewReader { proxy in
          ScrollView { tiles }
            .scrollBounceBehavior(.basedOnSize)
            .widgetRegion(.viewport)
            .accessibilityIdentifier(extra ? "moreControlsScroll" : "frontControlsScroll")
            .onChange(of: revealVolume, initial: true) {
              if revealVolume {
                proxy.scrollTo(RemoteModule.volume, anchor: .top)
                revealVolume = false
              }
            }
        }
      } else {
        tiles
      }
    }
  }

  private func widgetView(_ widget: RemoteModule, device: Receiver, layout: FaceGeometry, extra: Bool) -> some View {
    let held = lifted == widget
    return module(widget, device: device, layout: layout)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .allowsHitTesting(!editing)
      .accessibilityHidden(editing)
      .opacity(held ? 0 : 1)
      .background {
        if editing {
          let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
          shape.fill(held ? Palette.faceKey.opacity(0.32) : Palette.panel.opacity(0.5))
            .overlay {
              shape.strokeBorder(held ? Palette.accentInk.opacity(0.65) : Palette.faceLine.opacity(0.55),
                                 style: StrokeStyle(lineWidth: 1, dash: held ? [4, 4] : []))
            }
        }
      }
      .overlay {
        if editing {
          Color.clear.contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(widget.name)
            .accessibilityIdentifier((extra ? "library-" : "placed-") + widget.rawValue)
            .accessibilityHint("Adjust to move this control earlier or later.")
            .accessibilityAdjustableAction { direction in
              let available = RemoteModule.available(for: device)
              let face = layout.pages(for: arrangement, available: available, keepLibrary: true)[extra ? 1 : 0]
              guard let index = face.widgets.firstIndex(of: widget) else { return }
              let offset: Int
              switch direction {
              case .increment: offset = 1
              case .decrement: offset = -1
              @unknown default: return
              }
              let options = layout.insertions(for: widget, in: arrangement, available: available, extra: extra)
              if let match = options.filter({ ($0.index - index) * offset > 0 })
                .min(by: { abs($0.index - index) < abs($1.index - index) }) {
                storeLayout(match.arrangement)
              }
            }
        }
      }
      .overlay(alignment: .topLeading) {
        if editing && !held {
          Button {
            if extra { add(widget, device: device) }
            else {
              var next = arrangement
              next.modules.remove(widget)
              storeLayout(next)
            }
          } label: {
            Image(systemName: extra ? "plus" : "minus")
              .font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.face)
              .frame(width: 21, height: 21).background(Palette.faceInk, in: Circle())
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .widgetRegion(.badge(widget))
          .offset(x: -19, y: -18)
          .accessibilityLabel(extra ? "Add " + widget.name + " to front page" : "Move " + widget.name + " to More controls")
          .accessibilityIdentifier((extra ? "add-" : "remove-") + widget.rawValue)
        }
      }
      .overlay(alignment: .topTrailing) {
        if editing, !held, let edit = layout.rowEdit(for: widget, in: dragPreview ?? arrangement,
                                              available: RemoteModule.available(for: device), extra: extra) {
          if lifted == nil {
            let title = edit.join ? "Pair with " + edit.partner.name : "Split row"
            Button { storeLayout(edit.arrangement) } label: {
              Label(title, systemImage: edit.join ? "rectangle.split.2x1" : "rectangle.split.1x2")
                .font(.caption.weight(.semibold)).fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Palette.faceKey, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.faceInk)
            .accessibilityIdentifier("row-action-" + widget.rawValue)
            .widgetRegion(.rowAction(widget))
            .padding(.trailing, 5)
          } else if lifted == edit.partner, edit.join {
            Label("Drop beside " + widget.name, systemImage: "rectangle.split.2x1")
              .font(.caption.weight(.semibold)).foregroundStyle(Palette.faceInk)
              .padding(.horizontal, 8).padding(.vertical, 4)
              .background(Palette.faceKey, in: Capsule()).padding(6)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        } else if editing, lifted == nil, !widget.controlOptions(for: device).isEmpty {
          Button { panel = .favorites(widget) } label: {
            Image(systemName: "slider.horizontal.3").font(.subheadline.weight(.semibold))
              .padding(6).background(Palette.faceKey, in: Circle())
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(widget.pickerTitle)
          .accessibilityIdentifier("edit-options-" + widget.rawValue)
          .widgetRegion(.rowAction(widget))
        }
      }
      .modifier(EditWiggle(widget: widget, still: !editing || held))
  }

  private func module(_ kind: RemoteModule, device: Receiver, layout: FaceGeometry) -> some View {
    let widget = WidgetPanel(kind, receiver: device, arrangement: arrangement)
    let base = kind.minimumHeight(compact: layout.compact, accessibility: layout.accessibility, speaker: device.speaker)
    return VStack(alignment: .leading, spacing: 4) {
      switch kind {
      case .volume: volumeConsole(device).frame(height: base)
      case .power: powerRow(device)
      case .harman: soundMode
      case .inputs: inputHeading(device)
      case .navigation where widget.usesDirectionPad: navigationPad.frame(height: base)
      default:
        if let group = kind.controlGroup {
          handsetHeading(kind.name, group: group)
        }
      }
      ForEach(Array(widget.rows.enumerated()), id: \.offset) { _, row in
        controlRow(row, module: kind, device: device, accessibility: layout.accessibility)
          .frame(height: row.height(for: kind, accessibility: layout.accessibility))
      }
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
      if device.actions.contains("mute-on") && device.actions.contains("mute-off") {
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
        Task { await remote.pressPower(for: device.device.id) }
      } label: {
        utility("Power", detail: action?.label ?? device.connection.rawValue, symbol: "power")
      }
      .disabled(action == nil || remote.busy)
      .accessibilityLabel(action == .toggle ? "Turn power on or off" : "Power")
      .accessibilityValue(action?.label ?? device.connection.rawValue)
      .accessibilityIdentifier("powerButton")

      if !editing {
        Button { panel = .power } label: {
          optionsChevron
        }
        .accessibilityLabel("Power options")
      }
    }
    .overlay(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1).allowsHitTesting(false) }
  }

  private var optionsChevron: some View {
    Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Palette.faceSecondary)
      .frame(width: 44).frame(maxHeight: .infinity).contentShape(Rectangle())
  }

  private func utility(_ name: String, detail: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 7) {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.signal)
        Spacer(minLength: 3)
      }
      rowTitle(name).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.75)
      Text(detail).font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
        .contentTransition(.opacity).animateChange(of: detail)
        .foregroundStyle(Palette.faceSecondary)
    }.padding(.horizontal, 10).padding(.vertical, 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .contentShape(Rectangle())
  }

  private var soundMode: some View {
    let state = remote.receiver?.harmanVolume
    return HStack(spacing: 0) {
      Button { Task { await remote.send("harman") } } label: {
        utility("Sound mode", detail: state?.mode?.rawValue ?? "Next mode", symbol: "waveform")
      }
      .accessibilityLabel("Sound mode")
      .accessibilityValue(state?.mode?.rawValue ?? "Unknown")
      .accessibilityHint("Cycles to the next sound mode")
      .accessibilityIdentifier("soundMode")

      if !editing {
        Menu {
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
            Button("Match stereo display", systemImage: "arrow.triangle.2.circlepath") { panel = .mode }
          }
        } label: {
          optionsChevron
        }
        .accessibilityLabel("Sound mode options")
      }
    }
    .disabled(!canControl)
    .overlay(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1).allowsHitTesting(false) }
  }

  private func inputHeading(_ device: Receiver) -> some View {
    let last = Source.available(device).first { $0.id == device.lastSource }
    return HStack(spacing: 8) {
      rowTitle("Inputs")
      Spacer()
      if let last {
        Text((typeSize.isAccessibilitySize ? "Sent · " : "Last chosen · ") + last.name)
          .font(RemoteType.label(13, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.75)
          .foregroundStyle(Palette.faceSecondary)
      }
    }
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

  private func handsetHeading(_ title: String, group: HarmanControlGroup) -> some View {
    Button { panel = .handset(group) } label: {
      HStack {
        rowTitle(title).lineLimit(1).minimumScaleFactor(0.75)
        Spacer()
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
          .foregroundStyle(Palette.faceSecondary)
      }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("All " + group.title.lowercased())
      .accessibilityIdentifier("open-" + group.rawValue)
  }

  @ViewBuilder private func controlRow(_ row: WidgetControlRow, module: RemoteModule, device: Receiver,
                                       accessibility: Bool) -> some View {
    switch row {
    case .keypad(let control):
      FrequencyKeypad(keyHeight: accessibility ? 56 : 44) { digit in
        Task { await remote.send(control.id, String(digit), for: device.device.id) }
      }.buttonStyle(PanelKeyStyle()).disabled(!canControl)
    case .level(let control, let maximum):
      HarmanLevelRow(control: control, maximum: maximum) { value in
        Task { await remote.send(control.id, String(value), for: device.device.id) }
      }.id(control.id).padding(.horizontal, 8).disabled(!canControl)
    case .keys(let keys):
      HStack(spacing: 3) {
        ForEach(keys) { key in
          controlKey(key, module: module, device: device, compactMore: keys.count == 4)
        }
      }.padding(3).background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 9))
    }
  }

  @ViewBuilder private func controlKey(_ key: WidgetControl, module: RemoteModule, device: Receiver,
                                       compactMore: Bool) -> some View {
    let legend = keyLegend(key.title, symbol: key.symbol).frame(maxWidth: .infinity, maxHeight: .infinity)
    switch key.kind {
    case .input:
      let selected = device.lastSource == key.id
      Button { Task { await remote.send("source", key.id, for: device.device.id) } } label: { legend }
        .buttonStyle(PanelKeyStyle(marked: selected)).disabled(!canControl)
        .accessibilityLabel(key.title).accessibilityValue(selected ? "Last chosen" : "")
    case .moreInputs:
      Button { panel = .inputs } label: {
        if compactMore { Image(systemName: key.symbol).frame(width: 48).frame(maxHeight: .infinity) }
        else { legend }
      }.buttonStyle(PanelKeyStyle()).accessibilityLabel("More inputs").accessibilityIdentifier("moreInputs")
    case .handset(let control):
      HarmanControlKey(control: control, receiver: device) {
        if module == .playback { Image(systemName: key.symbol).frame(maxWidth: .infinity, maxHeight: .infinity) }
        else { legend }
      }.buttonStyle(PanelKeyStyle()).accessibilityLabel(key.title).accessibilityIdentifier("quick-" + key.id)
    case .mode:
      Button { Task { await remote.send("set-mode", key.id, for: device.device.id) } } label: { legend }
        .buttonStyle(PanelKeyStyle(marked: device.harmanVolume.mode?.rawValue == key.id))
        .disabled(!canControl || device.harmanVolume.mode == nil)
        .accessibilityLabel(key.title)
    case .command:
      Button { Task { await remote.send(key.id, for: device.device.id) } } label: {
        if module == .playback { Image(systemName: key.symbol).frame(maxWidth: .infinity, maxHeight: .infinity) }
        else { legend }
      }.buttonStyle(PanelKeyStyle(ink: key.id == "play" ? Palette.signal : Palette.faceInk))
        .disabled(key.id == "wake" ? remote.busy || !device.canWake : !canControl)
        .accessibilityLabel(key.title).accessibilityIdentifier("extra-" + key.id)
    }
  }

  private var navigationPad: some View {
    VStack(alignment: .leading, spacing: 8) {
      if equipment?.handsetControls.contains(where: { $0.group == .receiverKeys }) == true {
        handsetHeading("Receiver menu", group: .receiverKeys)
      } else { rowTitle("Receiver menu").lineLimit(1).minimumScaleFactor(0.75) }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 14) {
          VStack(spacing: 8) {
            menuKey("menu", "list.bullet", "Menu")
            menuKey("back", "arrow.uturn.backward", "Back")
          }
          .frame(minWidth: 82, maxWidth: .infinity)
          directionPad(keySize: 52)
        }
        VStack(spacing: 8) {
          HStack(spacing: 8) {
            extraKey("menu", "list.bullet", "Menu", text: true)
            extraKey("back", "arrow.uturn.backward", "Back", text: true)
          }
          directionPad(keySize: 44)
        }
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 10)
    .background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 12))
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.faceLine, lineWidth: 1).allowsHitTesting(false) }
  }

  private func menuKey(_ action: String, _ icon: String, _ title: String) -> some View {
    Button { Task { await remote.send(action) } } label: {
      Label(title, systemImage: icon)
        .font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium)).fixedSize()
        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(PanelKeyStyle())
    .disabled(!canControl || equipment?.actions.contains(action) != true)
    .accessibilityLabel(title).accessibilityIdentifier("extra-" + action)
  }

  private func directionPad(keySize: CGFloat) -> some View {
    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
      GridRow {
        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        direction("up", "chevron.up", "Up", size: keySize)
      }
      GridRow {
        direction("left", "chevron.left", "Left", size: keySize)
        direction("ok", "circle", "OK", size: keySize)
        direction("right", "chevron.right", "Right", size: keySize)
      }
      GridRow {
        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        direction("down", "chevron.down", "Down", size: keySize)
      }
    }
    .background {
      Circle().fill(Palette.faceKey)
        .overlay { Circle().strokeBorder(Palette.faceLine, lineWidth: 1) }
        .overlay { Circle().inset(by: 13).strokeBorder(Palette.faceLine.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [1, 7])) }
    }
  }

  private func direction(_ action: String, _ symbol: String, _ name: String, size: CGFloat) -> some View {
    Button { Task { await remote.send(action) } } label: {
      Group {
        if action == "ok" {
          Text(name).font(RemoteType.label(16, relativeTo: .subheadline).weight(.semibold)).frame(width: 44, height: 44)
            .foregroundStyle(Palette.signal).background(Palette.panelFar, in: Circle())
        } else {
          Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.faceInk)
        }
      }.frame(width: size, height: size).contentShape(Rectangle())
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
