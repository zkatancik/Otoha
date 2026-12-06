import SwiftUI
import WidgetKit

private struct StereoRemoteEntry: TimelineEntry {
  let date = Date()
  let receiverID: String?
  let name: String
  let commands: [StereoVolumeCommand]

  static let example = Self(receiverID: "preview", name: "Living Room", commands: [.down, .mute, .up])

  static func current() -> Self {
    let defaults = LinkedStereo.controlDefaults
    guard let device = LinkedStereo.device(in: defaults) else {
      return Self(receiverID: nil, name: "Otoha Remote", commands: [])
    }
    let actions = device.handset?.actions ?? device.networkControls?.actions
      ?? HarmanCatalog.shared.profiles[device.profile].map { Array($0.keys.keys) } ?? []
    var commands: [StereoVolumeCommand] = []
    if actions.contains("quieter") { commands.append(.down) }
    if actions.contains("mute") || actions.contains("mute-on") { commands.append(.mute) }
    if actions.contains("louder") { commands.append(.up) }
    return Self(receiverID: device.id, name: LinkedStereo.displayName(for: device, in: defaults), commands: commands)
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

private struct StereoRemoteWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: StereoRemoteEntry

  var body: some View {
    Group {
      if family == .accessoryCircular {
        ZStack {
          AccessoryWidgetBackground()
          Image(systemName: "hifispeaker.2.fill")
            .font(.title2.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.receiverID == nil ? "Choose a stereo in Otoha" : "Open \(entry.name) remote")
      } else {
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 4) {
            Image(systemName: "hifispeaker.2.fill")
            Text(entry.name).lineLimit(1).privacySensitive(entry.receiverID != nil)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2)
          }
          .font(.caption.weight(.semibold))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(entry.receiverID == nil ? "Otoha Remote" : "Open \(entry.name) remote")

          if let id = entry.receiverID, !entry.commands.isEmpty {
            HStack(spacing: 4) {
              ForEach(entry.commands, id: \.self) { command in
                Button(intent: SendStereoVolumeIntent(command, steps: .one, receiverID: id)) {
                  Image(systemName: command.symbol)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(command.title))
              }
            }
          } else {
            Text(entry.receiverID == nil ? "Choose a stereo" : "Open remote")
              .font(.subheadline)
          }
        }
      }
    }
    .containerBackground(.clear, for: .widget)
    .widgetURL(LinkedStereo.widgetURL)
  }
}

struct StereoRemoteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: LinkedStereo.widgetKind, provider: StereoRemoteProvider()) { entry in
      StereoRemoteWidgetView(entry: entry)
    }
    .configurationDisplayName("Stereo Remote")
    .description("Open your linked stereo or adjust its volume from the Lock Screen.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular])
  }
}
