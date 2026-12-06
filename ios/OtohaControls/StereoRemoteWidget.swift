import SwiftUI
import WidgetKit

private struct StereoRemoteEntry: TimelineEntry {
  let date = Date()
  let stereoName: String?

  static let example = Self(stereoName: "Living Room")

  static func current() -> Self {
    let defaults = LinkedStereo.controlDefaults
    let name = LinkedStereo.device(in: defaults).map { LinkedStereo.displayName(for: $0, in: defaults) }
    return Self(stereoName: name)
  }
}

private struct StereoRemoteProvider: TimelineProvider {
  func placeholder(in context: Context) -> StereoRemoteEntry { .example }

  func getSnapshot(in context: Context, completion: @escaping (StereoRemoteEntry) -> Void) {
    completion(context.isPreview ? .example : .current())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<StereoRemoteEntry>) -> Void) {
    completion(Timeline(entries: [.current()], policy: .never))
  }
}

struct StereoRemoteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: LinkedStereo.widgetKind, provider: StereoRemoteProvider()) { entry in
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "hifispeaker.2.fill")
          .font(.title2.weight(.semibold))
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(entry.stereoName.map { Text("Open \($0) remote") } ?? Text("Choose a stereo in Otoha"))
      .containerBackground(.clear, for: .widget)
      .widgetURL(LinkedStereo.widgetURL)
    }
    .configurationDisplayName("Stereo Remote")
    .description("Open your stereo remote from the Lock Screen.")
    .supportedFamilies([.accessoryCircular])
  }
}
