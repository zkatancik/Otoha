import AppIntents
import SwiftUI
import WidgetKit

@main struct OtohaControls: WidgetBundle {
  init() { Diagnostics.configure() }

  var body: some Widget {
    StereoRemoteWidget()
    if #available(iOS 18.0, *) {
      StereoPowerControl()
      VolumeDownButton()
      VolumeUpButton()
      MuteButton()
      OpenVolumeButton()
    }
  }
}

extension StereoVolumeCommand: AppEnum {
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Stereo volume command" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.up: "Volume Up", .down: "Volume Down", .mute: "Mute"]
  }

  var title: LocalizedStringResource {
    switch self {
    case .up: "Volume Up"
    case .down: "Volume Down"
    case .mute: "Mute"
    }
  }

  var detail: LocalizedStringResource {
    switch self {
    case .up: "Raise the stereo volume by your chosen number of steps."
    case .down: "Lower the stereo volume by your chosen number of steps."
    case .mute: "Mute your stereo. On models with a separate Unmute button, use Open Volume to unmute."
    }
  }

  var symbol: String {
    switch self {
    case .up: "speaker.plus.fill"
    case .down: "speaker.minus.fill"
    case .mute: "speaker.slash.fill"
    }
  }
}

extension VolumeSteps: AppEnum {
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Volume steps" }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [.one: "1 step", .three: "3 steps", .five: "5 steps"]
  }
}

@available(iOS 18.0, *)
struct VolumeStepConfiguration: ControlConfigurationIntent {
  static var title: LocalizedStringResource { "Volume adjustment" }
  @Parameter(title: "Steps per tap", default: .one) var steps: VolumeSteps

  static var parameterSummary: some ParameterSummary {
    Summary { \.$steps }
  }
}

struct SendStereoVolumeIntent: AppIntent {
  static var title: LocalizedStringResource { "Control Stereo Volume" }
  @Parameter(title: "Command") var command: StereoVolumeCommand

  @Parameter(title: "Steps per tap", default: .one) var steps: VolumeSteps

  @Parameter(title: "Stereo ID") var receiverID: String?

  init() {}
  init(_ command: StereoVolumeCommand, steps: VolumeSteps, receiverID: String? = nil) {
    self.receiverID = receiverID
    self.command = command
    self.steps = steps
  }

  func perform() async throws -> some IntentResult {
    await Diagnostics.configure()
    do {
      try await command.send(using: LinkedStereo.controlDefaults, steps: steps, expectedDeviceID: receiverID)
    } catch {
      await Diagnostics.report(error, during: .controlCenter)
      throw RemoteError.forListener(error)
    }
    return .result()
  }
}

@available(iOS 18.0, *)
private struct VolumeDownButton: ControlWidget {
  var body: some ControlWidgetConfiguration { volumeButton(.down) }
}

@available(iOS 18.0, *)
private struct VolumeUpButton: ControlWidget {
  var body: some ControlWidgetConfiguration { volumeButton(.up) }
}

@available(iOS 18.0, *)
private struct MuteButton: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.zkatancik.otoha.volume.mute") {
      commandButton(.mute, steps: .one)
    }
    .displayName(StereoVolumeCommand.mute.title)
    .description(StereoVolumeCommand.mute.detail)
  }
}

@available(iOS 18.0, *)
@MainActor private func volumeButton(_ command: StereoVolumeCommand) -> some ControlWidgetConfiguration {
  AppIntentControlConfiguration(kind: "com.zkatancik.otoha.volume." + command.rawValue,
                                intent: VolumeStepConfiguration.self) { configuration in
    commandButton(command, steps: configuration.steps)
  }
  .displayName(command.title)
  .description(command.detail)
}

@available(iOS 18.0, *)
@MainActor private func commandButton(_ command: StereoVolumeCommand, steps: VolumeSteps) -> some ControlWidgetTemplate {
  ControlWidgetButton(command.title, action: SendStereoVolumeIntent(command, steps: steps)) { isActive in
    Image(systemName: command.symbol)
    if isActive { Text("Sending…") }
    else if steps != .one { Text("\(steps.rawValue) steps") }
  }
}

@available(iOS 18.0, *)
private struct OpenVolumeButton: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.zkatancik.otoha.volume.open") {
      ControlWidgetButton(action: OpenVolumeIntent()) {
        Label("Open Volume", systemImage: "slider.horizontal.3")
      }
    }
    .displayName("Open Volume")
    .description("Open the volume controls for your linked stereo.")
  }
}
