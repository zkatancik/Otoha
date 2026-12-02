import StoreKit
import SwiftUI

struct AdSettings: View {
  @EnvironmentObject private var purchase: LifetimePurchase
  @EnvironmentObject private var ads: Advertising
  @State private var loading = false
  @State private var redeeming = false
  @State private var moreChoicesExpanded = false
  enum Presentation { case settings, setup, invitation, weekly }
  var presentation: Presentation = .settings
  var continueWithAds: (() -> Void)? = nil
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.usesSideToolbar) private var usesSideToolbar
  @State private var sheetHeight: CGFloat = 320

  private var title: String {
    switch presentation {
    case .settings: "Ads & purchases"
    case .setup: "Your remote is ready."
    case .invitation, .weekly: "Otoha without ads"
    }
  }

  var body: some View {
    switch presentation {
    case .settings:
      content()
    case .weekly:
      NavigationStack {
        GeometryReader { viewport in content(minHeight: viewport.size.height) }
      }
    case .setup, .invitation:
      NavigationStack { content() }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(sheetHeight), .large])
    }
  }

  private func content(minHeight: CGFloat = 0) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 10) {
          Image("OtohaMark").resizable().frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
          Text(title)
            .font(RemoteType.display(presentation == .weekly ? 40 : 32)).accessibilityAddTraits(.isHeader)
        }

        switch purchase.access {
        case .checking:
          ProgressView("Checking purchases…")
        case .adFree:
          Label("Lifetime ad-free access is active", systemImage: "checkmark.seal.fill")
            .foregroundStyle(Palette.apricot)
        case .free:
          if presentation == .weekly {
            Text("Remove banner ads from your remote with a one-time purchase.")
              .foregroundStyle(Palette.faceSecondary)
            purchaseButton
              .buttonStyle(.plain)
              .foregroundStyle(Palette.face)
              .background(Palette.signal, in: RoundedRectangle(cornerRadius: 7))
            if let continueWithAds {
              Button(action: continueWithAds) {
                Text("Continue free with ads")
                  .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
              }.disabled(purchase.busy)
            }
          } else {
            Text("Every control is free with ads. You can say no to ad tracking.")
              .foregroundStyle(Palette.faceSecondary)
            if let continueWithAds {
              Button(action: continueWithAds) {
                HStack {
                  Text("Continue free with ads")
                  Spacer()
                  Image(systemName: "arrow.right").accessibilityHidden(true)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(Palette.face)
                .background(Palette.signal, in: RoundedRectangle(cornerRadius: 7))
              }
              .buttonStyle(.plain).disabled(purchase.busy)
            }
            purchaseButton.buttonStyle(PanelKeyStyle())
          }
        }

        if !usesSideToolbar {
          DisclosureGroup("More choices", isExpanded: $moreChoicesExpanded) {
            VStack(alignment: .leading, spacing: 0) {
              purchaseOptions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Palette.apricot)
          }
          .padding(.vertical, 5).frame(minHeight: 44)
          .disabled(purchase.busy)
        }
        if purchase.busy { ProgressView("Contacting the App Store…") }
        if let message = purchase.message {
          Text(message).contentTransition(.opacity).font(.footnote).foregroundStyle(Palette.faceSecondary)
        }
        if continueWithAds == nil {
          Divider().overlay(Palette.faceLine)
          if ads.privacyOptionsRequired {
            Button("Ad privacy choices") {
              Task {
                do { try await ads.showPrivacyOptions() }
                catch { purchase.message = "Ad privacy choices are unavailable. Please try again." }
              }
            }.frame(minHeight: 44)
          }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { helpLinks }
            VStack(alignment: .leading) { helpLinks }
          }.foregroundStyle(Palette.apricot)
        }
      }
      .animateChange(of: purchase.access)
      .animateChange(of: purchase.message)
      .animateChange(of: purchase.busy)
      .font(RemoteType.label(16)).foregroundStyle(Palette.faceInk)
      .padding(.horizontal, 24).padding(.top, continueWithAds == nil ? 12 : 26).padding(.bottom, 12)
      .frame(maxWidth: 500).frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
        if presentation == .setup || presentation == .invitation, height > 0 { sheetHeight = height }
      }
      .frame(minHeight: minHeight)
    }
    .scrollBounceBehavior(.basedOnSize)
    .background(Palette.face.ignoresSafeArea())
    .tint(Palette.apricot)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(continueWithAds == nil || usesSideToolbar ? .visible : .hidden, for: .navigationBar)
    .toolbar {
      if usesSideToolbar {
        if let continueWithAds {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", action: continueWithAds).disabled(purchase.busy)
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Menu("More choices", systemImage: "ellipsis") { purchaseOptions }.disabled(purchase.busy)
        }
      }
    }
    .toolbarBackground(Palette.face, for: .navigationBar)
    .toolbarColorScheme(.dark, for: .navigationBar)
    .task {
      purchase.message = nil
      if purchase.access == .checking { await purchase.refreshOnActivation() }
      if purchase.access == .free && purchase.product == nil { await loadPrice(requested: false) }
    }
    .modifier(Redemption(redeeming: $redeeming, purchase: purchase))
  }

  private var purchaseButton: some View {
    Button {
      Task {
        if purchase.product != nil { await purchase.buy() }
        else { await loadPrice(requested: true) }
      }
    } label: {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          Text("Remove ads for life").fixedSize()
          Spacer(minLength: 0)
          price.fixedSize()
        }
        VStack(alignment: .leading, spacing: 4) {
          Text("Remove ads for life")
          price
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 16).padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: 48)
      .contentShape(Rectangle())
    }
    .disabled(loading || purchase.busy)
    .animateChange(of: purchase.product?.displayPrice).animateChange(of: loading)
  }

  @ViewBuilder private var purchaseOptions: some View {
    if purchase.access == .free {
      Button("Redeem a code") {
        purchase.message = nil
        redeeming = true
      }.frame(minHeight: 44)
    }
    Button("Restore purchases") { Task { await purchase.restore() } }.frame(minHeight: 44)
  }

  @ViewBuilder private var price: some View {
    if let price = purchase.product?.displayPrice {
      Text("\(price) once").foregroundStyle(presentation == .weekly ? Palette.face : Palette.apricot)
    } else if loading {
      ProgressView().controlSize(.small).accessibilityLabel("Loading price")
    } else {
      Image(systemName: "chevron.right").accessibilityHidden(true)
    }
  }

  @ViewBuilder private var helpLinks: some View {
    Link("Support", destination: URL(string: "https://otoharemote.com/support")!).frame(minHeight: 44)
    Link("Privacy policy", destination: URL(string: "https://otoharemote.com/privacy")!).frame(minHeight: 44)
  }

  private func loadPrice(requested: Bool) async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    await purchase.loadProduct()
    if requested && !Task.isCancelled {
      purchase.message = purchase.product == nil ? "The store is unavailable. Please try again later." : nil
    }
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
