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
  @ViewBuilder let content: (GeometryProxy) -> Content
  @EnvironmentObject private var ads: Advertising
  @Environment(\.scenePhase) private var scene

  var body: some View {
    GeometryReader { area in
      VStack(spacing: 0) {
        content(area)
        if enabled, access != .adFree, ads.bannerID != nil, FreeAdBanner.fits(in: area) {
          // Reserve the row before StoreKit, consent, or an ad request finishes.
          ZStack {
            if access == .free, offerResolved, scene != .background {
              FreeAdBanner(isVisible: invitation == nil)
              if let invitation { invitation }
            }
          }
          .frame(height: FreeAdBanner.size.height)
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
        try await Task.sleep(for: .seconds(5))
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

  static func fits(in area: GeometryProxy) -> Bool {
    let rowHeight = size.height + controlSpacing
    // Leave at least seven eighths of the usable height for the app's controls.
    guard area.size.width >= size.width, rowHeight <= area.size.height / 8 else { return false }
    if #available(iOS 27.1, *) {
      let banner = CGRect(x: (area.size.width - size.width) / 2, y: area.size.height - size.height,
                          width: size.width, height: size.height)
      for fold in area.reservedRegions(kind: .division) {
        let clearance = fold.frame.insetBy(dx: -max(fold.margins.leading, fold.margins.trailing),
                                           dy: -max(fold.margins.top, fold.margins.bottom))
        if clearance.intersects(banner) { return false }
      }
    }
    return true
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
