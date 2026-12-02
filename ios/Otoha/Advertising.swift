import AppTrackingTransparency
import GoogleMobileAds
import SwiftUI
import UserMessagingPlatform

@MainActor
final class Advertising: ObservableObject {
  @Published private(set) var ready = false
  @Published private(set) var privacyOptionsRequired = false
  private var startedSDK = false
  private let purchase: LifetimePurchase
  var canServeAds: Bool { purchase.access == .free }

  init(purchase: LifetimePurchase) { self.purchase = purchase }

  func deactivate() {
    ready = false
    privacyOptionsRequired = false
  }

  let bannerID: String? = {
    let info = Bundle.main.infoDictionary
    guard let appID = info?["GADApplicationIdentifier"] as? String, appID.hasPrefix("ca-app-pub-"),
      let unitID = info?["OtohaBannerID"] as? String, unitID.hasPrefix("ca-app-pub-")
    else { return nil }
    return unitID
  }()

  // The free-tier view owns this task, so an upgrade cancels pending work.
  func prepare(allowPrompts: Bool) async {
    guard canServeAds, bannerID != nil, !ready else { return }
    while canServeAds && !Task.isCancelled {
      // Ask iOS directly. Once Apple has a decision, UMP has no IDFA explainer
      // to offer and can still present any required regional privacy choices.
      if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
        guard allowPrompts, UIApplication.shared.applicationState == .active else { return }
        let decision = await ATTrackingManager.requestTrackingAuthorization()
        guard canServeAds, !Task.isCancelled else { return }
        if decision == .notDetermined {
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          continue
        }
      }
      let consent = ConsentInformation.shared
      do {
        try await consent.requestConsentInfoUpdate(with: RequestParameters())
        guard canServeAds, !Task.isCancelled else { return }
        if allowPrompts { try await ConsentForm.loadAndPresentIfRequired(from: nil) }
      } catch {
        // UMP can authorize requests using a previous session's consent while offline.
      }
      guard canServeAds, !Task.isCancelled else { return }
      privacyOptionsRequired = consent.privacyOptionsRequirementStatus == .required
      // Preload for returning users. Any consent UI waits until the invitation has faded.
      if !allowPrompts {
        guard consent.canRequestAds, consent.consentStatus == .obtained || consent.consentStatus == .notRequired
        else { return }
      }
      if consent.canRequestAds {
        await startSDK()
        return
      }
      do { try await Task.sleep(for: .seconds(60)) } catch { return }
    }
  }

  private func startSDK() async {
    guard canServeAds, !Task.isCancelled else { return }
    if !startedSDK {
      let sdk = MobileAds.shared
      sdk.disableSDKCrashReporting()
      sdk.requestConfiguration.maxAdContentRating = .general
      sdk.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
      sdk.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
      sdk.isApplicationMuted = true
      _ = await sdk.start()
      startedSDK = true
    }
    if canServeAds, !Task.isCancelled { ready = ConsentInformation.shared.canRequestAds }
  }

  func showPrivacyOptions() async throws {
    guard canServeAds else { return }
    ready = false
    defer {
      if canServeAds {
        let consent = ConsentInformation.shared
        ready = startedSDK && consent.canRequestAds
        privacyOptionsRequired = consent.privacyOptionsRequirementStatus == .required
      }
    }
    try await ConsentForm.presentPrivacyOptionsForm(from: nil)
  }
}

struct AdSupportedLayout<Content: View>: View {
  let access: LifetimePurchase.Access
  let enabled: Bool
  var offerResolved = true
  var invitation: AdFreeInvitation? = nil
  @ViewBuilder let content: (_ usesConsole: Bool) -> Content
  @EnvironmentObject private var ads: Advertising
  @Environment(\.scenePhase) private var scene

  var body: some View {
    GeometryReader { area in
      // Use the app's safe viewport before reserving the banner row.
      let usesConsole = ConsoleSplit.usesConsole(in: area)
      VStack(spacing: 0) {
        content(usesConsole)
        if enabled, access != .adFree, ads.bannerID != nil,
           let slot = FreeAdBanner.frame(in: area, unfolded: usesConsole) {
          // Reserve the row before StoreKit, consent, or an ad request finishes.
          ZStack {
            if access == .free, offerResolved, scene != .background {
              FreeAdBanner(isVisible: invitation == nil)
              if let invitation { invitation }
            }
          }
          .frame(width: slot.width, height: slot.height)
          .position(x: slot.midX, y: slot.height / 2)
          .frame(width: area.size.width, height: slot.height)
          .padding(.top, FreeAdBanner.controlSpacing)
        }
      }
    }
  }
}

struct AdFreeInvitation: View {
  let open: () -> Void
  let dismiss: () -> Void
  @Environment(\.scenePhase) private var scene
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private enum Action: Hashable { case open, dismiss }
  @AccessibilityFocusState private var focusedAction: Action?
  @State private var fading = false

  var body: some View {
    HStack(spacing: 4) {
      Button(action: open) {
        Label("Go ad-free", systemImage: "sparkles")
          .font(RemoteType.label(16).weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .padding(.leading, 14).contentShape(Rectangle())
      }
      .foregroundStyle(Palette.apricot)
      .accessibilityFocused($focusedAction, equals: .open)
      Button(action: dismiss) {
        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .accessibilityLabel("Maybe later").foregroundStyle(Palette.faceSecondary)
      .accessibilityFocused($focusedAction, equals: .dismiss)
    }
    .buttonStyle(.plain)
    .frame(width: FreeAdBanner.size.width, height: FreeAdBanner.size.height)
    .background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 7))
    .opacity(fading ? 0 : 1)
    .allowsHitTesting(!fading)
    .task(id: scene == .active && focusedAction == nil) {
      guard scene == .active, focusedAction == nil else { return }
      fading = false
      do {
        try await Task.sleep(for: .seconds(10))
        if !reduceMotion {
          withAnimation(.easeOut(duration: 0.3)) { fading = true }
          try await Task.sleep(for: .milliseconds(300))
        }
        dismiss()
      } catch { /* Leaving the banner cancels its timer. */ }
    }
    .onDisappear(perform: dismiss)
  }
}

struct FreeAdBanner: View {
  let isVisible: Bool
  static let size = cgSize(for: AdSizeBanner)
  static let controlSpacing: CGFloat = 12

  static func frame(in area: GeometryProxy, unfolded: Bool) -> CGRect? {
    var divisions: [CGRect] = []
    if #available(iOS 27.1, *) {
      divisions = area.reservedRegions(kind: .division).map { region in
        let f = region.frame, m = region.margins
        return CGRect(x: f.minX-m.leading, y: f.minY-m.top,
                      width: f.width+m.leading+m.trailing, height: f.height+m.top+m.bottom)
      }
    }
    return frame(in: area.size, unfolded: unfolded, divisions: divisions)
  }

  static func frame(in viewport: CGSize, unfolded: Bool, divisions: [CGRect]) -> CGRect? {
    guard viewport.width >= size.width, size.height + controlSpacing <= viewport.height / 8 else { return nil }
    let row = CGRect(x: 0, y: viewport.height-size.height, width: viewport.width, height: size.height)
    let fold = divisions.first { $0.height > $0.width }
    let preferred: CGFloat
    if unfolded, let fold { preferred = (viewport.width + fold.maxX) / 2 }
    else if unfolded, divisions.isEmpty, viewport.width >= viewport.height {
      preferred = viewport.width - ConsoleSplit.handsetWidth(in: viewport.width) / 2
    } else { preferred = row.midX }

    // Shift the whole ad into the nearest clear interval. Its invitation shares the same position.
    var left: CGFloat = 0
    var slots: [CGRect] = []
    func consider(_ right: CGFloat) {
      guard right - left >= size.width else { return }
      let x = min(right-size.width, max(left, preferred-size.width/2))
      slots.append(CGRect(origin: CGPoint(x: x, y: row.minY), size: size))
    }
    for obstacle in divisions.map({ $0.intersection(row) }).filter({ !$0.isNull }).sorted(by: { $0.minX < $1.minX }) {
      consider(obstacle.minX)
      left = max(left, obstacle.maxX)
    }
    consider(row.maxX)
    return slots.min { abs($0.midX-preferred) < abs($1.midX-preferred) }
  }

  @EnvironmentObject private var ads: Advertising
  @Environment(\.scenePhase) private var scene
  @State private var loaded = false
  @State private var attempt = 0

  var body: some View {
    VStack(spacing: 0) {
      if ads.ready, let unitID = ads.bannerID {
        Banner(unitID: unitID, isVisible: isVisible, ads: ads, loaded: $loaded)
          .frame(width: Self.size.width, height: Self.size.height)
          .clipped()
          .opacity(loaded && isVisible ? 1 : 0)
          .animateChange(of: loaded && isVisible)
          .accessibilityHidden(!loaded || !isVisible)
          .allowsHitTesting(loaded && isVisible)
          .accessibilityIdentifier("partner-ad-banner")
          .task(id: loaded) {
            guard !loaded else { return }
            // Retry an empty slot after loss of connectivity or an unfilled request.
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            attempt += 1
          }
          .id(attempt)
      }
    }
    .frame(maxWidth: .infinity)
    .onChange(of: ads.ready) { loaded = false }
    .task(id: isVisible && scene == .active) { await ads.prepare(allowPrompts: isVisible && scene == .active) }
  }

  private struct Banner: UIViewRepresentable {
    let unitID: String
    let isVisible: Bool
    let ads: Advertising
    @Binding var loaded: Bool

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    func makeUIView(context: Context) -> BannerView {
      let view = BannerView(adSize: AdSizeBanner)
      view.adUnitID = unitID
      view.isHidden = !isVisible
      view.delegate = context.coordinator
      if ads.canServeAds { view.load(Request()) }
      return view
    }

    func updateUIView(_ view: BannerView, context: Context) { view.isHidden = !isVisible }

    static func dismantleUIView(_ view: BannerView, coordinator: Coordinator) {
      view.isHidden = true
      view.isAutoloadEnabled = false
      view.delegate = nil
    }

    final class Coordinator: NSObject, BannerViewDelegate {
      @Binding private var loaded: Bool
      init(loaded: Binding<Bool>) { _loaded = loaded }

      func bannerViewDidReceiveAd(_ bannerView: BannerView) { loaded = true }

      func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        loaded = false
      }
    }
  }
}
