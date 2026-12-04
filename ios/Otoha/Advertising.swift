import AppTrackingTransparency
import GoogleMobileAds
import SwiftUI
import UserMessagingPlatform

@MainActor
final class Advertising: NSObject, ObservableObject, FullScreenContentDelegate {
  @Published var verifiedThisVisit = false
  @Published private(set) var ready = false
  @Published private(set) var privacyOptionsRequired = false
  @Published private(set) var suppressInlineAds = false
  private var sdkStartup: Task<Void, Never>?
  private var startedSDK = false
  private let purchase: LifetimePurchase
  private let defaults: UserDefaults
  private var countedThisVisit = false
  private var openLoad: Task<Void, Never>?
  private var appOpen: AppOpenAd?
  private var loadedAt: Date?
  @Published private(set) var presentingOpen: AppOpenAd?
  var followedAd = false

  var canServeAds: Bool { purchase.access == .free }
  let bannerID = unit("OtohaBannerID")
  let directoryID = unit("OtohaDirectoryAdID")
  private let openID = unit("OtohaAppOpenID")

  private static func unit(_ key: String) -> String? {
    guard let id = Bundle.main.object(forInfoDictionaryKey: key) as? String,
          id.hasPrefix("ca-app-pub-"), id.contains("/") else { return nil }
    return id
  }

  init(purchase: LifetimePurchase, defaults: UserDefaults = .standard) {
    self.purchase = purchase
    self.defaults = defaults
  }

  func deactivate() {
    ready = false
    privacyOptionsRequired = false
    discardAppOpen()
  }

  // Count separate visits where a command actually reached a receiver.
  func usedRemote() {
    guard canServeAds, !countedThisVisit, UIApplication.shared.applicationState == .active else { return }
    countedThisVisit = true
    let key = "successfulRemoteVisits.v1"
    defaults.set(min(3, defaults.integer(forKey: key) + 1), forKey: key)
    preloadAppOpen()
  }

  func enteredBackground() {
    verifiedThisVisit = false
    countedThisVisit = false
  }

  var eligibleForAppOpen: Bool {
    canServeAds && defaults.integer(forKey: "successfulRemoteVisits.v1") >= 3 &&
      Date.now.timeIntervalSince1970 - defaults.double(forKey: "lastAppOpenImpression.v1") >= 86400
  }

  private var hasFreshAppOpen: Bool {
    guard appOpen != nil, let loadedAt else { return false }
    return (0..<14400).contains(Date.now.timeIntervalSince(loadedAt))
  }

  var canPresentOnReturn: Bool {
    ready && ConsentInformation.shared.canRequestAds && eligibleForAppOpen && hasFreshAppOpen &&
      presentingOpen == nil && !followedAd
  }

  func preloadAppOpen() {
    guard ready, ConsentInformation.shared.canRequestAds, eligibleForAppOpen, let openID,
          !hasFreshAppOpen, presentingOpen == nil, openLoad == nil else { return }
    openLoad = Task {
      let ad = try? await AppOpenAd.load(with: openID, request: Request())
      guard !Task.isCancelled else { return }
      openLoad = nil
      guard ready, canServeAds, ConsentInformation.shared.canRequestAds else { return }
      appOpen = ad
      loadedAt = .now
    }
  }

  private func discardAppOpen() {
    openLoad?.cancel()
    openLoad = nil
    appOpen = nil
    loadedAt = nil
  }

  func presentAppOpen() {
    guard canPresentOnReturn, let ad = appOpen,
          let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          let root = scene.keyWindow?.rootViewController, root.presentedViewController == nil,
          (try? ad.canPresent(from: root)) != nil else { return }
    appOpen = nil
    presentingOpen = ad
    suppressInlineAds = true
    ad.fullScreenContentDelegate = self
    ad.present(from: root)
  }

  func adDidRecordImpression(_ ad: FullScreenPresentingAd) {
    defaults.set(Date.now.timeIntervalSince1970, forKey: "lastAppOpenImpression.v1")
  }

  func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
    presentingOpen = nil
    // Keep the next inline impression away from the dismissal of a full-screen ad.
    Task {
      try? await Task.sleep(for: .seconds(30))
      suppressInlineAds = false
    }
  }

  func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
    presentingOpen = nil
    suppressInlineAds = false
  }

  // The free-tier view owns this task, so an upgrade cancels pending work.
  func prepare() async {
    guard canServeAds, bannerID != nil, !ready else { return }
    while canServeAds && !Task.isCancelled {
      // Ask iOS directly. Once Apple has a decision, UMP has no IDFA explainer
      // to offer and can still present any required regional privacy choices.
      if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
        guard UIApplication.shared.applicationState == .active else {
          do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
          continue
        }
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
        try await ConsentForm.loadAndPresentIfRequired(from: nil)
      } catch {
        // UMP can authorize requests using a previous session's consent while offline.
      }
      guard canServeAds, !Task.isCancelled else { return }
      privacyOptionsRequired = consent.privacyOptionsRequirementStatus == .required
      if consent.canRequestAds {
        await startSDK()
        return
      }
      do { try await Task.sleep(for: .seconds(60)) } catch { return }
    }
  }

  private func startSDK() async {
    guard canServeAds, !Task.isCancelled else { return }
    if sdkStartup == nil {
      let sdk = MobileAds.shared
      sdk.disableSDKCrashReporting()
      sdk.requestConfiguration.maxAdContentRating = .general
      sdk.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
      sdk.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
      sdk.isApplicationMuted = true
      sdkStartup = Task { _ = await sdk.start() }
    }
    await sdkStartup?.value
    startedSDK = true
    if canServeAds, !Task.isCancelled { ready = ConsentInformation.shared.canRequestAds }
  }

  func showPrivacyOptions() async throws {
    guard canServeAds else { return }
    ready = false
    discardAppOpen()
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
  let goAdFree: () -> Void
  @ViewBuilder let content: () -> Content
  @EnvironmentObject private var ads: Advertising

  var body: some View {
    GeometryReader { area in
      let unfolded = ConsoleSplit.usesConsole(in: area)
      VStack(spacing: 0) {
        content()
        if enabled, access != .adFree, ads.bannerID != nil, !ads.suppressInlineAds,
           let slot = FreeAdBanner.frame(in: area, unfolded: unfolded) {
          VStack(spacing: 12) {
            Button(action: goAdFree) {
              Label("Go ad-free", systemImage: "sparkles")
                .font(RemoteType.label(15).weight(.semibold))
                .frame(minHeight: 44).padding(.horizontal, 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Palette.apricot)
            .background(Palette.panelFar, in: Capsule())
            .disabled(access != .free)
            ZStack {
              if ads.verifiedThisVisit, access == .free, ads.ready, let id = ads.bannerID {
                FreeAdBanner(size: slot.size, unitID: id)
                  .id(slot.width).id(slot.height)
              }
            }.frame(width: slot.width, height: slot.height)
          }
          .frame(width: slot.width)
          .frame(maxWidth: .infinity, alignment: .leading)
          .offset(x: slot.minX)
          .padding(.top, FreeAdBanner.controlSpacing)
        }
      }
    }
  }
}

struct FreeAdBanner: UIViewRepresentable {
  let size: CGSize
  let unitID: String
  @EnvironmentObject private var ads: Advertising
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
    let fold = divisions.first { $0.height > $0.width }
    let preferred: CGFloat
    if unfolded, let fold { preferred = (viewport.width + fold.maxX) / 2 }
    else if unfolded, divisions.isEmpty, viewport.width >= viewport.height {
      preferred = viewport.width - ConsoleSplit.handsetWidth(in: viewport.width) / 2
    } else { preferred = viewport.width / 2 }

    var slots: [CGRect] = []
    var left: CGFloat = 0
    func consider(_ right: CGFloat) {
      let available = right - left
      let width = floor(min(available, unfolded && viewport.width >= viewport.height
                             ? ConsoleSplit.handsetWidth(in: viewport.width) : viewport.width))
      guard width >= 320 else { return }
      let adaptive = cgSize(for: largeAnchoredAdaptiveBanner(width: width))
      // On short handsets and below a tabletop hinge, keep enough room for the controls.
      for size in [adaptive, cgSize(for: AdSizeBanner)] where size.height > 0 {
        let occupied = size.height + 44 + 12 + controlSpacing
        guard viewport.height - occupied >= 200 else { continue }
        let x = min(right-size.width, max(left, preferred-size.width/2))
        let clear = CGRect(x: x, y: viewport.height-occupied, width: size.width, height: occupied)
        guard !divisions.contains(where: { $0.intersects(clear) }) else { continue }
        slots.append(CGRect(x: x, y: viewport.height-size.height, width: size.width, height: size.height))
        break
      }
    }
    for obstacle in divisions.filter({ $0.height > $0.width }).sorted(by: { $0.minX < $1.minX }) {
      consider(obstacle.minX)
      left = max(left, obstacle.maxX)
    }
    consider(viewport.width)
    return slots.min { abs($0.midX-preferred) < abs($1.midX-preferred) }
  }

  func makeCoordinator() -> Coordinator { Coordinator(ads: ads) }
  func makeUIView(context: Context) -> BannerView {
    let compact = size == cgSize(for: AdSizeBanner)
    let view = BannerView(adSize: compact ? AdSizeBanner : largeAnchoredAdaptiveBanner(width: size.width))
    #if DEBUG
    view.adUnitID = compact ? "ca-app-pub-3940256099942544/2934735716" : unitID
    #else
    view.adUnitID = unitID
    #endif
    view.delegate = context.coordinator
    view.accessibilityIdentifier = "partner-ad-banner"
    if ads.ready && ads.canServeAds { view.load(Request()) }
    return view
  }
  func updateUIView(_ view: BannerView, context: Context) {}
  static func dismantleUIView(_ view: BannerView, coordinator: Coordinator) {
    coordinator.retry?.cancel()
    view.isAutoloadEnabled = false
    view.delegate = nil
  }

  final class Coordinator: NSObject, BannerViewDelegate {
    let ads: Advertising
    var retry: Task<Void, Never>?
    init(ads: Advertising) { self.ads = ads }

    func bannerViewDidRecordClick(_ bannerView: BannerView) { ads.followedAd = true }
    func bannerViewDidReceiveAd(_ bannerView: BannerView) { retry?.cancel() }
    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
      retry?.cancel()
      retry = Task { @MainActor [weak bannerView] in
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
        guard ads.ready, ads.canServeAds, bannerView?.window != nil else { return }
        bannerView?.load(Request())
      }
    }
  }
}
