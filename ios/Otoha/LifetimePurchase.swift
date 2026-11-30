import StoreKit
import SwiftUI

@MainActor
final class LifetimePurchase: ObservableObject {
  static let productID = "com.zkatancik.otoha.lifetime_no_ads"

  enum Access { case checking, free, adFree }

  @Published private(set) var access = Access.checking
  @Published private(set) var product: Product?
  @Published private(set) var busy = false
  @Published var message: String?
  private var refreshGeneration = 0
  private var activeTransactionID: UInt64?

  func refresh() async {
    refreshGeneration += 1
    let generation = refreshGeneration
    var entitlement: StoreKit.Transaction?
    for await result in StoreKit.Transaction.currentEntitlements {
      if case .verified(let transaction) = result,
        transaction.productID == Self.productID, transaction.productType == .nonConsumable,
        transaction.revocationDate == nil
      {
        entitlement = transaction
        break
      }
    }
    // A newer scan can start while StoreKit is reading the signed transactions.
    guard generation == refreshGeneration, !Task.isCancelled else { return }
    activeTransactionID = entitlement?.id
    access = entitlement == nil ? .free : .adFree
    if entitlement != nil { message = nil }
  }

  func observeTransactions() async {
    for await result in StoreKit.Transaction.updates {
      await deliver(result)
    }
  }

  func refreshOnActivation() async {
    await refresh()
    // A verified unfinished purchase can arrive before the entitlement snapshot includes it.
    for await result in StoreKit.Transaction.unfinished {
      await deliver(result)
    }
  }

  func deliver(_ result: VerificationResult<StoreKit.Transaction>) async {
    switch result {
    case .verified(let transaction):
      guard transaction.productID == Self.productID, transaction.productType == .nonConsumable else { return }
      // StoreKit can deliver the signed update before currentEntitlements reflects it.
      refreshGeneration += 1
      if transaction.revocationDate == nil {
        activeTransactionID = transaction.id
        access = .adFree
        message = nil
      } else if activeTransactionID == nil || activeTransactionID == transaction.id {
        activeTransactionID = nil
        access = .free
      }
      await transaction.finish()
    case .unverified(let transaction, _):
      guard transaction.productID == Self.productID else { return }
      message = "The App Store couldn’t verify this purchase. Try Restore purchases."
    }
  }

  func loadProduct() async {
    do {
      product = try await Product.products(for: [Self.productID]).first { $0.type == .nonConsumable }
    } catch {
      product = nil
    }
  }

  func buy() async {
    guard access == .free, let product, !busy else { return }
    busy = true
    message = nil
    defer { busy = false }
    do {
      switch try await product.purchase() {
      case .success(let result): await deliver(result)
      case .pending: message = "Your purchase is awaiting approval."
      case .userCancelled: break
      @unknown default: message = "The App Store couldn’t complete the purchase."
      }
    } catch StoreKitError.userCancelled {
      return
    } catch {
      message = "The purchase couldn’t be completed. Please try again."
    }
  }

  func restore() async {
    guard !busy else { return }
    busy = true
    message = nil
    defer { busy = false }
    do {
      try await AppStore.sync()
      await refresh()
      if access == .adFree {
        message = "Your lifetime ad-free purchase has been restored."
      } else if access == .free {
        message = "No lifetime purchase was found for this App Store account."
      }
    } catch StoreKitError.userCancelled {
      return
    } catch {
      message = "Couldn’t restore purchases. Check your App Store connection and try again."
    }
  }
}
