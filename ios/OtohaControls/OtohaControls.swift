import AppIntents
import SwiftUI
import WidgetKit

@main struct OtohaControls: WidgetBundle {
  init() { Diagnostics.configure() }

  var body: some Widget {
    VolumeDownButton()
    VolumeUpButton()
    MuteButton()
    OpenVolumeButton()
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
    case .up: "Turn the stereo volume up one step."
    case .down: "Turn the stereo volume down one step."
    case .mute: "Mute your stereo. On receivers, press again to unmute."
    }
  }

  var symbol: String {
    switch self {
    case .up: "speaker.wave.3"
    case .down: "speaker.wave.1"
    case .mute: "speaker.slash"
    }
  }
}

struct SendStereoVolumeIntent: AppIntent {
  static var title: LocalizedStringResource { "Control Stereo Volume" }
  @Parameter(title: "Command") var command: StereoVolumeCommand

  init() {}
  init(_ command: StereoVolumeCommand) { self.command = command }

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

private struct VolumeDownButton: ControlWidget {
  var body: some ControlWidgetConfiguration { volumeButton(.down) }
}

private struct VolumeUpButton: ControlWidget {
  var body: some ControlWidgetConfiguration { volumeButton(.up) }
}

private struct MuteButton: ControlWidget {
  var body: some ControlWidgetConfiguration { volumeButton(.mute) }
}

@MainActor private func volumeButton(_ command: StereoVolumeCommand) -> some ControlWidgetConfiguration {
  StaticControlConfiguration(kind: "com.zkatancik.otoha.volume." + command.rawValue) {
    ControlWidgetButton(action: SendStereoVolumeIntent(command)) {
      Label { Text(command.title) } icon: { Image(systemName: command.symbol) }
    }
  }
  .displayName(command.title)
  .description(command.detail)
}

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
