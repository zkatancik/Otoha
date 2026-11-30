import Foundation
#if os(iOS)
import SentryWithoutUIKit
#endif

/// Only developer-defined issue codes and catalogue model names cross the reporting boundary.
enum Diagnostics {
  enum Operation: String { case discovery, linking, command, infrared, controlCenter, modelViewer }
  static let consentKey = "diagnosticSharing.v1"
  private static var store: UserDefaults { LinkedStereo.controlDefaults ?? .standard }
  static var isSharing: Bool { store.string(forKey: consentKey) != nil }
  static var dsn: String? {
    guard let value = Bundle.main.object(forInfoDictionaryKey: "OtohaSentryDSN") as? String,
          let url = URLComponents(string: value), url.scheme == "https", url.host != nil,
          url.user?.isEmpty == false, url.password == nil, url.path.count > 1 else { return nil }
    return value
  }

  @MainActor static func setSharing(_ enabled: Bool) {
    if enabled && !isSharing { store.set(UUID().uuidString, forKey: consentKey) }
    if !enabled { store.removeObject(forKey: consentKey) }
    configure()
  }

  @MainActor private static var activeConsent: String?
  @MainActor private static var recentlySent: [String: ContinuousClock.Instant] = [:]

  @MainActor static func configure() {
    #if os(iOS)
    let consent = store.string(forKey: consentKey)
    guard activeConsent != consent else { return }
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    let directory = caches?.appendingPathComponent("OtohaDiagnostics")
    if let previous = activeConsent {
      SentrySDK.close()
      if let directory { try? FileManager.default.removeItem(at: directory.appendingPathComponent(previous)) }
    }
    activeConsent = nil
    recentlySent.removeAll()
    guard let consent, let dsn, let directory else { return }
    // A new opt-in must never replay reports retained from an earlier opt-in.
    let session = directory.appendingPathComponent(consent)
    try? FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
    activeConsent = consent
    SentrySDK.start { options in
      options.dsn = dsn
      options.environment = Bundle.main.object(forInfoDictionaryKey: "OtohaDiagnosticsEnvironment") as? String ?? "development"
      options.cacheDirectoryPath = session.path
      options.sendDefaultPii = false
      options.enableAutoSessionTracking = false
      options.enableSwizzling = false
      options.enableAutoBreadcrumbTracking = false
      options.enableNetworkBreadcrumbs = false
      options.enableCaptureFailedRequests = false
      options.enableWatchdogTerminationTracking = false
      options.maxBreadcrumbs = 0
      options.sendClientReports = false
      options.beforeSend = { event in
        guard store.string(forKey: consentKey) == consent else { return nil }
        event.user = nil
        event.request = nil
        event.extra = nil
        event.breadcrumbs = nil
        // Keep device class and software versions while dropping installation IDs and device names.
        let allowed = ["app": ["app_version", "app_build", "app_identifier"],
                       "os": ["name", "version", "build"], "device": ["family", "model", "arch"]]
        event.context = allowed.reduce(into: [:]) { result, fields in
          result[fields.key] = event.context?[fields.key]?.filter { fields.value.contains($0.key) }
        }
        // Exception reasons can include arbitrary strings originating on the LAN.
        for exception in event.exceptions ?? [] {
          exception.value = exception.type
          exception.mechanism?.data = nil
          exception.mechanism?.desc = nil
        }
        return event
      }
    }
    if let commit = Bundle.main.object(forInfoDictionaryKey: "OtohaGitCommit") as? String,
       commit.range(of: #"^[a-f0-9]{40}$"#, options: .regularExpression) != nil {
      SentrySDK.configureScope { $0.setTag(value: commit, key: "git.commit") }
    }
    #endif
  }

  static func reason(for error: Error) -> String? {
    if let error = error as? RemoteError { return error.diagnosticCode.map(String.init(describing:)) }
    if error is DecodingError { return "decoding" }
    if error is EncodingError { return "encoding" }
    if let error = error as? URLError {
      switch error.code {
      case .badServerResponse, .cannotDecodeRawData, .cannotDecodeContentData, .cannotParseResponse:
        return "url.\(error.code.rawValue)"
      default: return nil
      }
    }
    if error is CancellationError { return nil }
    return "unexpected." + String(describing: type(of: error))
  }

  @MainActor static func report(_ error: Error, during operation: Operation, model: String? = nil) {
    #if os(iOS)
    configure()
    guard activeConsent != nil, !Task.isCancelled, let code = reason(for: error) else { return }
    let group = operation.rawValue + "." + code
    let now = ContinuousClock.now
    if let last = recentlySent[group], now - last < .seconds(600) { return }
    recentlySent[group] = now
    SentrySDK.capture(message: group) { scope in
      scope.setLevel(.error)
      scope.setFingerprint(["otoha", group])
      scope.setTag(value: operation.rawValue, key: "operation")
      if let model, let known = HarmanCatalog.shared.model(model) {
        scope.setTag(value: known.model, key: "stereo.model")
      }
    }
    #endif
  }
}
