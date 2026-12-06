import AppIntents
import SwiftUI
import WidgetKit

extension StereoPowerCommand: AppEnum {
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Stereo power action" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.toggle: "On / Standby", .wake: "Turn On", .standby: "Standby (Off)"]
  }

  fileprivate var symbol: String {
    switch self {
    case .toggle: "power"
    case .wake: "power.circle"
    case .standby: "moon.fill"
    }
  }
}

@available(iOS 18.0, *)
struct StereoPowerConfiguration: ControlConfigurationIntent {
  static var title: LocalizedStringResource { "Stereo Power" }
  @Parameter(title: "Power action", default: .toggle) var command: StereoPowerCommand

  static var parameterSummary: some ParameterSummary {
    Summary { \.$command }
  }
}

struct SendStereoPowerIntent: AppIntent {
  static var title: LocalizedStringResource { "Control Stereo Power" }
  @Parameter(title: "Power action") var command: StereoPowerCommand

  init() {}
  init(_ command: StereoPowerCommand) { self.command = command }

  func perform() async throws -> some IntentResult {
    await Diagnostics.configure()
    do {
      try await command.send(using: LinkedStereo.controlDefaults)
    } catch {
      await Diagnostics.report(error, during: .controlCenter)
      throw RemoteError.forListener(error)
    }
    return .result()
  }
}

@available(iOS 18.0, *)
struct StereoPowerControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: "com.zkatancik.otoha.power", intent: StereoPowerConfiguration.self) { configuration in
      let command = configuration.command
      ControlWidgetButton("Stereo Power", action: SendStereoPowerIntent(command)) { isActive in
        Label {
          if isActive { Text("Sending…") } else { Text(command.localizedStringResource) }
        } icon: {
          Image(systemName: command.symbol)
        }
      }
    }
    .displayName("Stereo Power")
    .description("Switch your linked stereo between on and standby, or choose a dedicated power action.")
  }
}
