import AppIntents
import Combine

enum RemoteDestination: String, AppEnum {
  case volume
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Remote screen" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] { [.volume: "Volume"] }
}

@MainActor final class VolumeNavigation: ObservableObject {
  static let shared = VolumeNavigation()
  @Published var requested = false
}

struct OpenVolumeIntent: OpenIntent {
  static var title: LocalizedStringResource { "Open Volume" }
  @Parameter(title: "Screen", default: .volume) var target: RemoteDestination

  @MainActor func perform() async throws -> some IntentResult {
    VolumeNavigation.shared.requested = true
    return .result()
  }
}
