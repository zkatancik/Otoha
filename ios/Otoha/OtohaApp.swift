import Security
import SwiftUI

@main struct OtohaApp: App {
  @Environment(\.scenePhase) private var scene
  @AppStorage("choseFreeWithAds.v1") private var choseFreeWithAds = false
  @StateObject private var purchase = LifetimePurchase()
  @StateObject private var ads = Advertising()
  @StateObject private var remote = Remote(controlDefaults: LinkedStereo.controlDefaults)
  init() {
    Diagnostics.configure()
    Self.removeRetiredWebhookCredentials(.standard)
  }

  var body: some Scene {
    WindowGroup {
      // Let hosted tests install their local StoreKit session before any app task opens the store.
      if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
        Group {
          if ads.bannerID != nil, !choseFreeWithAds, purchase.access != .adFree {
            NavigationStack {
              AdSettings(continueWithAds: { choseFreeWithAds = true })
            }
          } else {
            AdSupportedLayout(access: purchase.access) { RemoteView() }
          }
        }
        .environmentObject(remote)
        .environmentObject(purchase)
        .environmentObject(ads)
        .task { await purchase.observeTransactions() }
        .task(id: scene) {
          if scene == .active { await purchase.refreshOnActivation() }
        }
      }
    }
  }

  private static func removeRetiredWebhookCredentials(_ defaults: UserDefaults) {
    let migration = "removedWebhookCredentials.v1"
    guard !defaults.bool(forKey: migration) else { return }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Otoha.IRWebhook",
    ]
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { return }
    struct SavedKind: Decodable { let kind: String }
    for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("directIR.") {
      if let data = value as? Data, (try? JSONDecoder().decode(SavedKind.self, from: data))?.kind == "webhook" {
        defaults.removeObject(forKey: key)
      }
    }
    defaults.set(true, forKey: migration)
  }
}
