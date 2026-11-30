import Security
import SwiftUI

@main struct OtohaApp: App {
  @Environment(\.scenePhase) private var scene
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
        RemoteView()
          .safeAreaInset(edge: .bottom, spacing: 0) {
            if purchase.access == .free && scene != .background {
              FreeAdBanner()
            }
          }
          .environmentObject(remote)
          .environmentObject(purchase)
          .environmentObject(ads)
          .task { await purchase.observeTransactions() }
          .task { await purchase.finishInterruptedTransactions() }
          .task(id: scene) {
            if scene == .active { await purchase.refresh() }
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
