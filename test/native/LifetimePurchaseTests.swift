import StoreKit
import StoreKitTest
import SwiftUI
import XCTest
@testable import Otoha

@MainActor
final class LifetimePurchaseTests: XCTestCase {
  // Keep the local catalog installed between cases while resetting each simulated purchase history.
  private static let localStore = Result {
    let url = try XCTUnwrap(Bundle(for: LifetimePurchaseTests.self).url(forResource: "Otoha", withExtension: "storekit"))
    return try SKTestSession(contentsOf: url)
  }

  private func makeSession() throws -> SKTestSession {
    let session = try Self.localStore.get()
    session.resetToDefaultState()
    session.clearTransactions()
    session.disableDialogs = true
    addTeardownBlock {
      session.resetToDefaultState()
      session.clearTransactions()
    }
    return session
  }

  func testBannerLeavesControlsClearInEachAccessStateAndWindowSize() throws {
    struct BottomControl: UIViewRepresentable {
      let view: UIButton
      func makeUIView(context: Context) -> UIButton { view }
      func updateUIView(_ uiView: UIButton, context: Context) {}
    }

    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let parent = UIViewController()
    window.rootViewController = parent
    window.isHidden = false
    defer { window.isHidden = true }

    func footerSpace(width: CGFloat, height: CGFloat, access: LifetimePurchase.Access, enabled: Bool = true) -> CGFloat {
      let button = UIButton()
      let layout = AdSupportedLayout(access: access, enabled: enabled, goAdFree: {}) {
        Color.clear.overlay(alignment: .bottom) { BottomControl(view: button).frame(width: 100, height: 44) }
      }
      .environmentObject(Advertising(purchase: LifetimePurchase()))
      .environment(\.scenePhase, .background) // Measure layout without requesting a network ad.
      let host = UIHostingController(rootView: layout)
      host.safeAreaRegions = []
      parent.addChild(host)
      parent.view.addSubview(host.view)
      host.didMove(toParent: parent)
      defer {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
      }
      host.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
      host.view.layoutIfNeeded()
      XCTAssertNotNil(button.superview)
      return height - button.convert(button.bounds, to: host.view).maxY
    }

    XCTAssertEqual(footerSpace(width: 390, height: 763, access: .free, enabled: false), 0, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 390, height: 763, access: .checking), 0, accuracy: 0.5)
    let slot = try XCTUnwrap(FreeAdBanner.frame(in: CGSize(width: 390, height: 763), unfolded: false, divisions: []))
    XCTAssertEqual(slot.width, 390)
    XCTAssertEqual(footerSpace(width: 390, height: 763, access: .free), slot.height + 68, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 390, height: 763, access: .adFree), 0, accuracy: 0.5)
    let wide = try XCTUnwrap(FreeAdBanner.frame(in: CGSize(width: 920, height: 620), unfolded: true, divisions: []))
    XCTAssertEqual(footerSpace(width: 920, height: 620, access: .free), wide.height + 68, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 920, height: 620, access: .adFree), 0, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 300, height: 763, access: .free), 0, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 763, height: 320, access: .free), 118, accuracy: 0.5)
    XCTAssertEqual(footerSpace(width: 763, height: 290, access: .free), 0, accuracy: 0.5)
  }

  func testOpeningWaitsForSavedLayoutAndKeepsLatePurchaseChecksFromResizingTheRemote() {
    var opening = RemoteView.Opening.checking
    XCTAssertTrue(opening.waitsForRemote(layoutReady: true))
    opening.finishChecking(verified: false) // The foreground check timed out.
    XCTAssertTrue(opening.waitsForRemote(layoutReady: false))
    XCTAssertFalse(opening.waitsForRemote(layoutReady: true))
    opening.finishChecking(verified: true)
    XCTAssertEqual(opening, .deferredFooter)

    opening.enteredBackground()
    XCTAssertTrue(opening.waitsForRemote(layoutReady: true))
    opening.finishChecking(verified: true)
    XCTAssertTrue(opening.waitsForRemote(layoutReady: false))
    XCTAssertFalse(opening.waitsForRemote(layoutReady: true))
    opening.finishChecking(verified: false) // A late timeout cannot hide the footer.
    opening.enteredBackground()
    XCTAssertEqual(opening, .ready)
  }

  func testPairedControlsStayOnOneRowWhenDuoUnfolds() throws {
    let controls: [RemoteModule] = [.power, .harman]
    let arrangement = RemoteArrangement(modules: Set(controls), inputs: [], order: controls)
    // The landscape Duo has 867 points available after the side toolbar.
    let openWidth = ConsoleSplit.handsetWidth(in: 867)
    for (width, open) in [(CGFloat(382), false), (openWidth, true)] {
      let layout = FaceGeometry(size: CGSize(width: width, height: 550), fold: nil, wide: false,
                                accessibility: false, speaker: false, footer: 44, alongsideScene: open)
      let page = layout.pages(for: arrangement, available: controls)[0]
      let bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: 16, dy: 0)
      let frames = layout.frames(for: page.columns[0], arrangement: arrangement, bounds: bounds, scrolling: open)
      let power = try XCTUnwrap(frames[.power])
      let mode = try XCTUnwrap(frames[.harman])
      XCTAssertEqual(power.midY, mode.midY)
      XCTAssertLessThan(power.maxX, mode.minX)
    }
  }

  func testUnfoldedBannerChoosesAClearPane() throws {
    let screen = CGSize(width: 920, height: 620)
    let book = CGRect(x: 448, y: 0, width: 24, height: 620)
    let right = try XCTUnwrap(FreeAdBanner.frame(in: screen, unfolded: true, divisions: [book]))
    XCTAssertEqual(right.midX, (book.maxX + screen.width) / 2, accuracy: 0.5)
    XCTAssertFalse(right.intersects(book))
    let narrowRight = CGRect(x: 597, y: 0, width: 30, height: 620)
    let left = try XCTUnwrap(FreeAdBanner.frame(in: screen, unfolded: true, divisions: [narrowRight]))
    XCTAssertLessThanOrEqual(left.maxX, narrowRight.minX)
    let tabletop = CGRect(x: 0, y: 294, width: 920, height: 32)
    let lower = try XCTUnwrap(FreeAdBanner.frame(in: screen, unfolded: true, divisions: [tabletop]))
    XCTAssertGreaterThanOrEqual(lower.minY, tabletop.maxY)
    XCTAssertEqual(lower.midX, screen.width/2)
    let flat = try XCTUnwrap(FreeAdBanner.frame(in: screen, unfolded: true, divisions: []))
    XCTAssertEqual(flat.midX, screen.width - ConsoleSplit.handsetWidth(in: screen.width)/2, accuracy: 0.5)
    XCTAssertNil(FreeAdBanner.frame(in: CGSize(width: 630, height: 620), unfolded: true,
                                    divisions: [CGRect(x: 308, y: 0, width: 14, height: 620)]))
  }

  func testPurchaseRestoreRefundAndLiveOfferRedemption() async throws {
    let session = try makeSession()
    let store = LifetimePurchase()
    let ads = Advertising(purchase: store)
    XCTAssertEqual(store.access, .checking)
    XCTAssertFalse(ads.canServeAds)
    XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "GADDelayAppMeasurementInit") as? Bool, true)
    await store.refresh()
    XCTAssertEqual(store.access, .free)
    XCTAssertTrue(ads.canServeAds)
    await store.loadProduct()
    let product = try XCTUnwrap(store.product)
    XCTAssertEqual(product.type, .nonConsumable)
    XCTAssertEqual(product.price, Decimal(string: "7.99"))

    await store.buy()
    XCTAssertEqual(store.access, .adFree, store.message ?? "")
    XCTAssertFalse(ads.canServeAds)
    await ads.prepare()
    XCTAssertFalse(ads.ready)
    let restored = LifetimePurchase()
    let restoredAds = Advertising(purchase: restored)
    await restored.restore()
    XCTAssertEqual(restored.access, .adFree, restored.message ?? "")
    XCTAssertFalse(restoredAds.canServeAds)
    let latest = await product.latestTransaction
    let purchase = try XCTUnwrap(latest).payloadValue
    XCTAssertEqual(purchase.environment, .xcode)
    let transaction = try XCTUnwrap(session.allTransactions().first)
    let listener = Task { await restored.observeTransactions() }
    defer { listener.cancel() }
    try session.refundTransaction(identifier: transaction.identifier)
    try await waitForAccess(.free, in: restored)
    XCTAssertTrue(restoredAds.canServeAds)

    // Receiving the refund proves this listener is active before the external redemption.
    try await redeemFriendOffer(in: session)
    try await waitForAccess(.adFree, in: restored)
    XCTAssertFalse(restoredAds.canServeAds)
  }

  func testExternalOfferRedeemedBeforeLaunchUnlocksLifetimeAccess() async throws {
    let session = try makeSession()
    try await redeemFriendOffer(in: session)
    let store = LifetimePurchase()
    await store.refreshOnActivation()
    XCTAssertEqual(store.access, .adFree)
  }

  func testReturningToActiveUnlocksAnOfferRedeemedWhileInactive() async throws {
    let session = try makeSession()
    let store = LifetimePurchase()
    let listener = Task { await store.observeTransactions() }
    defer { listener.cancel() }
    await store.refreshOnActivation()
    XCTAssertEqual(store.access, .free)
    try await redeemFriendOffer(in: session)
    await store.refreshOnActivation()
    try await waitForAccess(.adFree, in: store)
  }

  private func redeemFriendOffer(in session: SKTestSession) async throws {
    let redeemed = try await session.buyProduct(
      identifier: LifetimePurchase.productID, options: [.codeOffer(referenceName: "Friends and family")])
    XCTAssertEqual(redeemed.price, 0)
    if #available(iOS 17.2, *) { XCTAssertEqual(redeemed.offer?.type, .code) }
  }

  private func waitForAccess(
    _ expected: LifetimePurchase.Access, in store: LifetimePurchase,
    file: StaticString = #filePath, line: UInt = #line
  ) async throws {
    for _ in 0..<100 where store.access != expected {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(store.access, expected, file: file, line: line)
  }

  func testFullScreenEligibilityRequiresDistinctSuccessfulVisitsAndHonorsTheDailyCap() async throws {
    _ = try makeSession()
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = LifetimePurchase()
    let ads = Advertising(purchase: store, defaults: defaults)
    await store.refresh()
    XCTAssertFalse(ads.eligibleForAppOpen)
    for _ in 0..<2 {
      ads.usedRemote()
      ads.usedRemote()
      XCTAssertFalse(ads.eligibleForAppOpen)
      ads.enteredBackground()
    }
    ads.usedRemote()
    XCTAssertTrue(ads.eligibleForAppOpen)
    XCTAssertNil(defaults.object(forKey: "appOpenTrial.v1"))
    XCTAssertFalse(ads.canPresentOnReturn) // No consent or preloaded ad.
    defaults.set(Date.now.timeIntervalSince1970, forKey: "lastAppOpenImpression.v1")
    XCTAssertFalse(ads.eligibleForAppOpen)
    defaults.set(Date.now.timeIntervalSince1970 - 86401, forKey: "lastAppOpenImpression.v1")
    XCTAssertTrue(ads.eligibleForAppOpen)
    // An installation excluded from the earlier rollout keeps its visit history.
    defaults.set(false, forKey: "appOpenTrial.v1")
    let restarted = Advertising(purchase: store, defaults: defaults)
    XCTAssertTrue(restarted.eligibleForAppOpen)
    XCTAssertFalse(restarted.canPresentOnReturn)
  }

  func testUnverifiedPurchaseCannotRemoveAds() async throws {
    let session = try makeSession()
    let store = LifetimePurchase()
    await store.refresh()
    await store.loadProduct()
    try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
    await store.buy()
    await store.refresh()
    XCTAssertEqual(store.access, .free)
    XCTAssertNotNil(store.message)
  }

  func testPendingPurchaseOnlyUnlocksAfterApproval() async throws {
    let session = try makeSession()
    session.askToBuyEnabled = true
    let store = LifetimePurchase()
    await store.refresh()
    await store.loadProduct()
    let listener = Task { await store.observeTransactions() }
    defer { listener.cancel() }
    await store.buy()
    XCTAssertEqual(store.access, .free)
    XCTAssertNotNil(store.message)
    let transaction = try XCTUnwrap(session.allTransactions().first)
    try session.approveAskToBuyTransaction(identifier: transaction.identifier)
    try await waitForAccess(.adFree, in: store)
  }
}
