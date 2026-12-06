import Security
import SwiftUI
import WidgetKit

@main struct OtohaApp: App {
  @StateObject private var purchase: LifetimePurchase
  @StateObject private var ads: Advertising
  @StateObject private var remote: Remote
  init() {
    let purchase = LifetimePurchase()
    let ads = Advertising(purchase: purchase)
    _purchase = StateObject(wrappedValue: purchase)
    _ads = StateObject(wrappedValue: ads)
    _remote = StateObject(wrappedValue: Remote(controlDefaults: LinkedStereo.controlDefaults, widgetChanged: {
      WidgetCenter.shared.reloadTimelines(ofKind: LinkedStereo.widgetKind)
    }, commandSent: {
      [volumeTick = UIImpactFeedbackGenerator(style: .light), keyPress = UIImpactFeedbackGenerator(style: .medium)] action in
      let feedback = action == "louder" || action == "quieter" ? volumeTick : keyPress
      feedback.impactOccurred()
      ads.usedRemote()
    }))
    Diagnostics.configure()
    Self.removeRetiredWebhookCredentials(.standard)
  }

  var body: some Scene {
    WindowGroup {
      // Let hosted tests install their local StoreKit session before any app task opens the store.
      if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
        RemoteView()
          .environmentObject(remote)
          .environmentObject(purchase)
          .environmentObject(ads)
          .task { await purchase.observeTransactions() }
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
