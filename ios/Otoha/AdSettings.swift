import StoreKit
import SwiftUI

struct AdSettings: View {
  @EnvironmentObject private var purchase: LifetimePurchase
  @EnvironmentObject private var ads: Advertising
  @State private var loading = false
  @State private var redeeming = false
  @State private var moreChoicesExpanded = false
  var continueWithAds: (() -> Void)? = nil

  var body: some View {
    List {
      if let continueWithAds {
        Section {
          Button("Continue free with ads", action: continueWithAds)
            .disabled(purchase.busy)
        } header: {
          Text("Free with ads")
        } footer: {
          Text("Banner ads support the free version. You can decline tracking and still use every remote control.")
        }
      }
      Section {
        switch purchase.access {
        case .checking:
          ProgressView("Checking purchases…")
        case .adFree:
          Label("Lifetime ad-free access is active", systemImage: "checkmark.seal.fill")
        case .free:
          if let product = purchase.product {
            Button {
              Task { await purchase.buy() }
            } label: {
              if continueWithAds != nil { Text("Remove ads for life · \(product.displayPrice)") }
              else { Text("Remove ads for \(product.displayPrice)") }
            }
          } else if loading {
            ProgressView("Getting price…")
          } else {
            Text("The App Store price is unavailable.").foregroundStyle(.secondary)
            Button("Retry price") { Task { await loadPrice() } }
          }
        }
        if purchase.busy { ProgressView("Contacting the App Store…") }
        if let message = purchase.message { Text(message).font(.footnote) }
      } header: {
        Text("Lifetime ad-free")
      } footer: {
        if purchase.access == .free {
          Text("Use every remote control for free with ads, or remove ads with a one-time purchase.")
        }
      }
      .disabled(purchase.busy)
      Section {
        DisclosureGroup("More choices", isExpanded: $moreChoicesExpanded) {
          if purchase.access == .free {
            Button("Redeem a code") {
              purchase.message = nil
              redeeming = true
            }
          }
          Button("Restore purchases") { Task { await purchase.restore() } }
        }
      }
      .disabled(purchase.busy)
      if continueWithAds == nil, ads.privacyOptionsRequired {
        Section {
          Button("Ad privacy choices") {
            Task {
              do { try await ads.showPrivacyOptions() }
              catch { purchase.message = "Ad privacy choices are unavailable. Please try again." }
            }
          }
        }
      }
      Section("Help & privacy") {
        Link("Support", destination: URL(string: "https://otoha-remote.rateddream128.chatgpt.site/")!)
        Link("Privacy policy", destination: URL(string: "https://otoha-remote.rateddream128.chatgpt.site/privacy.html")!)
      }
    }
    .navigationTitle(continueWithAds == nil ? "Ads & purchases" : "Choose how to use Otoha Remote")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .task {
      purchase.message = nil
      if purchase.access != .adFree { await loadPrice() }
    }
    .modifier(Redemption(redeeming: $redeeming, purchase: purchase))
  }

  private func loadPrice() async {
    guard !loading else { return }
    loading = true
    await purchase.loadProduct()
    loading = false
  }

  private struct Redemption: ViewModifier {
    @Binding var redeeming: Bool
    let purchase: LifetimePurchase

    func body(content: Content) -> some View {
      if #available(iOS 27, *) {
        content.offerCodeRedemption(options: [], isPresented: $redeeming) { result in
          switch result {
          case .success(let transaction): Task { await purchase.deliver(transaction) }
          case .failure(let error): report(error)
          }
        }
      } else {
        content.offerCodeRedemption(isPresented: $redeeming) { result in
          switch result {
          case .success: Task { await purchase.refresh() }
          case .failure(let error): report(error)
          }
        }
      }
    }

    private func report(_ error: Error) {
      if let storeError = error as? StoreKitError, case .userCancelled = storeError { return }
      purchase.message = "The App Store couldn’t redeem the code. Please try again."
    }
  }
}
