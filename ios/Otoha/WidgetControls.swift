import CoreGraphics
import Foundation

struct WidgetControl: Identifiable {
  enum Kind {
    case command, mode, input, moreInputs
    case handset(HarmanHandsetControl)
  }

  let id, title, symbol: String
  let kind: Kind

  init(_ id: String, _ title: String, _ symbol: String, _ kind: Kind = .command) {
    self.id = id
    self.title = title
    self.symbol = symbol
    self.kind = kind
  }
}

extension RemoteModule {
  var controlGroup: HarmanControlGroup? {
    switch self {
    case .playback: .transport
    case .navigation: .receiverKeys
    default: HarmanControlGroup(rawValue: rawValue)
    }
  }

  var pickerTitle: String {
    self == .inputs ? "Choose favorite inputs" : "Choose controls for " + name
  }

  func controlOptions(for receiver: Receiver) -> [WidgetControl] {
    let keys: [WidgetControl]
    switch self {
    case .inputs:
      return Source.available(receiver).map { WidgetControl($0.id, $0.name, $0.icon, .input) }
    case .playback:
      keys = [.init("previous", "Previous", "backward.end.fill"), .init("play", "Play", "play.fill"),
              .init("pause", "Pause", "pause.fill"), .init("next", "Next", "forward.end.fill")]
    case .navigation:
      keys = [.init("menu", "Menu", "list.bullet"), .init("back", "Back", "arrow.uturn.backward"),
              .init("up", "Up", "chevron.up"), .init("left", "Left", "chevron.left"),
              .init("ok", "OK", "circle"), .init("right", "Right", "chevron.right"), .init("down", "Down", "chevron.down")]
    case .power:
      keys = [.init("wake", "Power on", "power"), .init("standby", "Standby", "moon"), .init("sleep", "Sleep timer", "timer")]
    case .harman:
      return receiver.harmanVolume.cycle.modes.map { WidgetControl($0.rawValue, $0.rawValue, "waveform", .mode) }
    case .volume:
      guard receiver.actions.contains("mute-on"), receiver.actions.contains("mute-off") else { return [] }
      keys = [.init("mute-on", "Mute", "speaker.slash"), .init("mute-off", "Unmute", "speaker.wave.2")]
    case .tuner, .sound, .disc: keys = []
    }
    let supported = keys.filter { $0.id == "wake" ? receiver.canWake : receiver.actions.contains($0.id) }
    guard let controlGroup else { return supported }
    return supported + receiver.handsetControls.filter { $0.group == controlGroup }.map {
      WidgetControl($0.id, $0.title, $0.symbol, .handset($0))
    }
  }
}

extension RemoteArrangement {
  func selectedControls(for module: RemoteModule, options: [WidgetControl]) -> [WidgetControl] {
    if module == .inputs { return options.filter { inputs.contains($0.id) } }
    if let selection = controls?[module.rawValue] { return options.filter { selection.contains($0.id) } }
    switch module {
    case .playback, .navigation: return options.filter { module.commands.contains($0.id) }
    case .tuner, .sound, .disc:
      return Array(options.filter {
        guard case .handset(let control) = $0.kind else { return false }
        return control.maximum == nil && control.confirmation == nil
      }.prefix(2))
    default: return []
    }
  }

  mutating func selectControls(_ selection: Set<String>, for module: RemoteModule) {
    if module == .inputs {
      inputs = selection
    } else {
      if controls == nil { controls = [:] }
      controls?[module.rawValue] = selection
    }
  }
}

enum WidgetControlRow {
  case keys([WidgetControl])
  case keypad(HarmanHandsetControl)
  case level(HarmanHandsetControl, Int)

  func height(for module: RemoteModule, accessibility: Bool) -> CGFloat {
    switch self {
    case .keypad: return 4 * (accessibility ? 56 : 44) + 3 * 6
    case .level: return accessibility ? 110 : 88
    case .keys:
      if module == .inputs { return accessibility ? 75 : 59 }
      return accessibility ? 69 : 52
    }
  }
}

/// The same rows drive button rendering, page fitting and drag targets.
struct WidgetPanel {
  let module: RemoteModule
  let usesDirectionPad: Bool
  let rows: [WidgetControlRow]

  init(_ module: RemoteModule, receiver: Receiver, arrangement: RemoteArrangement) {
    self.module = module
    let options = module.controlOptions(for: receiver)
    let selected = arrangement.selectedControls(for: module, options: options)
    let commands = Set(module.commands)
    usesDirectionPad = module == .navigation && commands.isSubset(of: selected.map(\.id))

    var rows: [WidgetControlRow] = []
    var keys: [WidgetControl] = []
    func finishRow() {
      guard !keys.isEmpty else { return }
      rows.append(.keys(keys))
      keys.removeAll()
    }
    let columns = module == .playback ? 4 : module == .inputs ? 3 : 2
    for option in selected {
      if usesDirectionPad && commands.contains(option.id) { continue }
      if case .handset(let control) = option.kind, let maximum = control.maximum {
        finishRow()
        rows.append(control.id == "digit" ? .keypad(control) : .level(control, maximum))
      } else {
        if keys.count == columns { finishRow() }
        keys.append(option)
      }
    }
    if module == .inputs && (selected.count < options.count || selected.isEmpty) {
      keys.append(WidgetControl("moreInputs", selected.isEmpty ? "Choose input" : "More", "ellipsis", .moreInputs))
    }
    finishRow()
    self.rows = rows
  }

  func height(compact: Bool, accessibility: Bool, speaker: Bool) -> CGFloat {
    let base = module.minimumHeight(compact: compact, accessibility: accessibility, speaker: speaker)
    let buttons = rows.reduce(CGFloat.zero) { $0 + $1.height(for: module, accessibility: accessibility) + 4 }
    switch module {
    case .volume, .power, .harman: return base + buttons
    case .navigation where usesDirectionPad: return base + buttons
    case .inputs: return max(base, (accessibility ? 40 : 34) + buttons)
    default: return max(48, (accessibility ? 48 : 46) + buttons)
    }
  }
}

extension FaceGeometry {
  func sized(for arrangement: RemoteArrangement, receiver: Receiver, available: [RemoteModule]) -> Self {
    var result = self
    for module in available {
      let panel = WidgetPanel(module, receiver: receiver, arrangement: arrangement)
      result.panelHeights[module] = panel.height(compact: compact, accessibility: accessibility, speaker: speaker)
    }
    return result
  }
}
