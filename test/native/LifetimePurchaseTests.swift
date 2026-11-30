import StoreKit
import StoreKitTest
import XCTest
@testable import Otoha

@MainActor
final class LifetimePurchaseTests: XCTestCase {
  private func makeSession() throws -> SKTestSession {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Otoha", withExtension: "storekit"))
    let session = try SKTestSession(contentsOf: url)
    session.resetToDefaultState()
    session.clearTransactions()
    session.disableDialogs = true
    addTeardownBlock {
      session.resetToDefaultState()
      session.clearTransactions()
    }
    return session
  }

  func testPurchaseRestoreAndRefund() async throws {
    let session = try makeSession()
    let store = LifetimePurchase()
    XCTAssertEqual(store.access, .checking)
    await store.refresh()
    XCTAssertEqual(store.access, .free)
    await store.loadProduct()
    let product = try XCTUnwrap(store.product)
    XCTAssertEqual(product.type, .nonConsumable)
    XCTAssertEqual(product.price, Decimal(string: "7.99"))

    await store.buy()
    XCTAssertEqual(store.access, .adFree, store.message ?? "")
    let restored = LifetimePurchase()
    await restored.restore()
    XCTAssertEqual(restored.access, .adFree, restored.message ?? "")
    let transaction = try XCTUnwrap(session.allTransactions().first)
    let listener = Task { await restored.observeTransactions() }
    defer { listener.cancel() }
    try session.refundTransaction(identifier: transaction.identifier)
    for _ in 0..<100 where restored.access != .free {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(restored.access, .free)
  }

  func testExternalFreeOfferUnlocksLifetimeAccess() async throws {
    let session = try makeSession()
    let store = LifetimePurchase()
    await store.refresh()
    let listener = Task { await store.observeTransactions() }
    defer { listener.cancel() }
    let redeemed = try await session.buyProduct(
      identifier: LifetimePurchase.productID, options: [.codeOffer(referenceName: "Friends and family")])
    XCTAssertEqual(redeemed.price, 0)
    if #available(iOS 17.2, *) { XCTAssertEqual(redeemed.offer?.type, .code) }
    for _ in 0..<100 where store.access != .adFree {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(store.access, .adFree)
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
    for _ in 0..<100 where store.access != .adFree {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(store.access, .adFree)
  }
}
