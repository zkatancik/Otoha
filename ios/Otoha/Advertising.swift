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

struct FreeAdBanner: View {
  @EnvironmentObject private var ads: Advertising
  @State private var loaded = false
  @State private var attempt = 0

  var body: some View {
    VStack(spacing: 0) {
      if ads.ready, let unitID = ads.bannerID {
        Banner(unitID: unitID, loaded: $loaded)
          .frame(width: 320, height: 50)
          .frame(height: loaded ? 50 : 0)
          .clipped()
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
