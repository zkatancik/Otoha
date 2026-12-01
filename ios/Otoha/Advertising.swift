import AppTrackingTransparency
import GoogleMobileAds
import SwiftUI
import UserMessagingPlatform

@MainActor
final class Advertising: ObservableObject {
  @Published private(set) var ready = false
  @Published private(set) var privacyOptionsRequired = false
  private var startedSDK = false

  let bannerID: String? = {
    let info = Bundle.main.infoDictionary
    guard let appID = info?["GADApplicationIdentifier"] as? String, appID.hasPrefix("ca-app-pub-"),
      let unitID = info?["OtohaBannerID"] as? String, unitID.hasPrefix("ca-app-pub-")
    else { return nil }
    return unitID
  }()

  // The free-tier view owns this task, so an upgrade cancels pending work.
  func prepare() async {
    guard bannerID != nil, !ready else { return }
    let consent = ConsentInformation.shared
    while !Task.isCancelled {
      do {
        try await consent.requestConsentInfoUpdate(with: RequestParameters())
        guard !Task.isCancelled else { return }
        try await ConsentForm.loadAndPresentIfRequired(from: nil)
      } catch {
        // UMP can authorize requests using a previous session's consent while offline.
      }
      guard !Task.isCancelled else { return }
      privacyOptionsRequired = consent.privacyOptionsRequirementStatus == .required
      if consent.canRequestAds {
        // iOS withholds the advertising identifier after denial. Contextual ads can still load.
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined,
           UIApplication.shared.applicationState == .active {
          _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        guard !Task.isCancelled, consent.canRequestAds else { return }
        await startSDK()
        return
      }
      do { try await Task.sleep(for: .seconds(60)) } catch { return }
    }
  }

  private func startSDK() async {
    if !startedSDK {
      let sdk = MobileAds.shared
      sdk.requestConfiguration.maxAdContentRating = .general
      sdk.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
      sdk.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
      sdk.isApplicationMuted = true
      _ = await sdk.start()
      startedSDK = true
    }
    if !Task.isCancelled { ready = ConsentInformation.shared.canRequestAds }
  }

  func showPrivacyOptions() async throws {
    ready = false
    defer {
      let consent = ConsentInformation.shared
      ready = startedSDK && consent.canRequestAds
      privacyOptionsRequired = consent.privacyOptionsRequirementStatus == .required
    }
    try await ConsentForm.presentPrivacyOptionsForm(from: nil)
  }
}

struct AdSupportedLayout<Content: View>: View {
  let access: LifetimePurchase.Access
  let enabled: Bool
  var reminder: WeeklyAdReminder? = nil
  @ViewBuilder let content: () -> Content
  @EnvironmentObject private var ads: Advertising
  @Environment(\.scenePhase) private var scene

  var body: some View {
    GeometryReader { area in
      VStack(spacing: 0) {
        content()
        if enabled, access != .adFree, ads.bannerID != nil, FreeAdBanner.fits(in: area) {
          // Reserve the row before StoreKit, consent, or an ad request finishes.
          ZStack {
            if access == .free && scene != .background {
              if let reminder { reminder }
              else { FreeAdBanner() }
            }
          }
          .frame(height: FreeAdBanner.size.height)
          .padding(.top, FreeAdBanner.controlSpacing)
        }
      }
    }
  }
}

struct WeeklyAdReminder: View {
  let open: () -> Void
  let later: () -> Void
  let appeared: () -> Void

  var body: some View {
    HStack(spacing: 4) {
      Button(action: open) {
        Label("Go ad-free", systemImage: "sparkles")
          .font(RemoteType.label(16).weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .padding(.leading, 14).contentShape(Rectangle())
      }
      .foregroundStyle(Palette.apricot)
      Button(action: later) {
        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .accessibilityLabel("Maybe later").foregroundStyle(Palette.faceSecondary)
    }
    .buttonStyle(.plain)
    .frame(width: FreeAdBanner.size.width, height: FreeAdBanner.size.height)
    .background(Palette.panelFar, in: RoundedRectangle(cornerRadius: 7))
    .onAppear(perform: appeared)
  }
}

struct FreeAdBanner: View {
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
  @State private var loaded = false
  @State private var attempt = 0

  var body: some View {
    VStack(spacing: 0) {
      if ads.ready, let unitID = ads.bannerID {
        Banner(unitID: unitID, loaded: $loaded)
          .frame(width: Self.size.width, height: Self.size.height)
          .clipped()
          .opacity(loaded ? 1 : 0)
          .accessibilityHidden(!loaded)
          .allowsHitTesting(loaded)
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
    .task { await ads.prepare() }
  }

  private struct Banner: UIViewRepresentable {
    let unitID: String
    @Binding var loaded: Bool

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    func makeUIView(context: Context) -> BannerView {
      let view = BannerView(adSize: AdSizeBanner)
      view.adUnitID = unitID
      view.delegate = context.coordinator
      view.load(Request())
      return view
    }

    func updateUIView(_ view: BannerView, context: Context) {}

    static func dismantleUIView(_ view: BannerView, coordinator: Coordinator) {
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
