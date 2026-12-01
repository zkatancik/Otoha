import CoreGraphics
import Foundation

struct Source: Identifiable {
  let id, name, icon, detail: String
  static func available(_ receiver: Receiver?) -> [Source] {
    guard let sources = receiver?.sources else { return all }
    let mapped = sources.map { item in
      Source(
        id: item.id, name: item.name, icon: all.first { $0.id == item.id }?.icon ?? "hifispeaker",
        detail: item.detail)
    }
    if receiver?.device.profile == "stereo" {
      return ["phono", "tv"].compactMap { id in mapped.first { $0.id == id } }
        + mapped.filter { !["phono", "tv"].contains($0.id) }
    }
    return mapped
  }

  static let all = [
    Source(id: "phono", name: "Phono", icon: "opticaldisc", detail: "Turntable"),
    Source(id: "tv", name: "TV", icon: "tv", detail: "Television"),
    Source(
      id: "bluetooth", name: "Bluetooth", icon: "antenna.radiowaves.left.and.right",
      detail: "Wireless audio"),
    Source(id: "fm", name: "FM / AM", icon: "radio", detail: "Radio tuner"),
    Source(id: "cd", name: "CD", icon: "opticaldisc", detail: "Disc player"),
    Source(id: "network", name: "Network", icon: "network", detail: "Music on your home network"),
    Source(id: "usb", name: "USB / iPod", icon: "cable.connector", detail: "Connected device"),
    Source(
      id: "cable", name: "Cable / Sat", icon: "antenna.radiowaves.left.and.right",
      detail: "Cable or satellite box"),
    Source(id: "internet", name: "Internet radio", icon: "globe", detail: "Online radio stations"),
  ]
}

enum RemoteModule: String, CaseIterable, Identifiable, Codable {
  case volume, power, inputs, harman, playback, navigation
  var id: Self { self }
  var name: String {
    switch self {
    case .volume: "Volume"
    case .power: "Power"
    case .inputs: "Inputs"
    case .harman: "Sound mode"
    case .playback: "Playback"
    case .navigation: "Receiver menu"
    }
  }
  var symbol: String {
    switch self {
    case .volume: "speaker.wave.2"
    case .power: "power"
    case .inputs: "cable.connector"
    case .harman: "waveform"
    case .playback: "playpause.fill"
    case .navigation: "arrow.up.and.down.and.arrow.left.and.right"
    }
  }
  var commands: [String] {
    switch self {
    case .volume: ["quieter", "louder", "mute", "mute-on", "mute-off", "speaker-volume"]
    case .power: ["wake", "standby", "sleep"]
    case .inputs: []
    case .harman: ["harman"]
    case .playback: ["previous", "play", "pause", "next"]
    case .navigation: ["menu", "up", "left", "ok", "right", "down", "back"]
    }
  }
  static func available(for receiver: Receiver) -> [Self] {
    allCases.filter { module in
      if module == .inputs { return !Source.available(receiver).isEmpty && !receiver.speaker }
      if module == .volume && receiver.speaker { return true }
      return !Set(module.commands).isDisjoint(with: receiver.actions)
    }
  }
}

struct RemoteArrangement: Codable, Equatable {
  var modules: Set<RemoteModule>
  var inputs: Set<String>
  var order: [RemoteModule]?
  var fullRows: Set<RemoteModule>?
  static let quickInputLimit = 3
  func quickInputs(for receiver: Receiver?) -> [Source] {
    Array(Source.available(receiver).filter { inputs.contains($0.id) }.prefix(Self.quickInputLimit))
  }
  mutating func limitInputs(for receiver: Receiver) {
    inputs = Set(quickInputs(for: receiver).map(\.id))
  }
  static let defaultOrder: [RemoteModule] = [.volume, .inputs, .harman, .power, .playback, .navigation]

  func ordered(_ available: [RemoteModule]) -> [RemoteModule] {
    var remaining = Set(available)
    return ((order ?? []) + Self.defaultOrder).filter { remaining.remove($0) != nil }
  }

  func bands(_ modules: [RemoteModule], paired: Bool) -> [[RemoteModule]] {
    RemoteModule.bands(modules, paired: paired, fullRows: fullRows ?? [])
  }

  /// Insert a library widget at a front-page position, or move a placed widget to it.
  mutating func place(_ widget: RemoteModule, at target: RemoteModule?, front: [RemoteModule]) {
    guard widget != target else { return }
    let previous = ordered(RemoteModule.allCases)
    var placed = front.filter { $0 != widget }
    let index = target.flatMap { front.firstIndex(of: $0) } ?? placed.count
    placed.insert(widget, at: min(index, placed.count))
    order = placed + previous.filter { !placed.contains($0) }
    modules.insert(widget)
  }

  static let storageKey = "remoteModulesByDevice.v1"

  static func standard(_ receiver: Receiver) -> Self {
    let available = RemoteModule.available(for: receiver)
    var modules = Set(available.filter { [.volume, .power, .inputs, .harman].contains($0) })
    if modules.isEmpty, let first = available.first { modules.insert(first) }
    return Self(modules: modules, inputs: Set(Source.available(receiver).prefix(2).map(\.id)))
  }
  static func load(_ id: String, receiver: Receiver, defaults: UserDefaults = .standard) -> Self? {
    if let data = (defaults.dictionary(forKey: storageKey) ?? [:])[id] as? Data,
      var saved = try? JSONDecoder().decode(Self.self, from: data)
    {
      saved.limitInputs(for: receiver)
      return saved
    }
    guard let old = (defaults.dictionary(forKey: "frontPagesByDevice.v1")?[id]) as? [String] else {
      return nil
    }
    let standard = standard(receiver)
    let inputs = Set(old.filter { $0.hasPrefix("source.") }.map { String($0.dropFirst(7)) })
    var modules = Set(
      RemoteModule.available(for: receiver).filter { !Set($0.commands).isDisjoint(with: old) })
    if !inputs.isEmpty { modules.insert(.inputs) }
    var migrated = modules.isEmpty ? standard : Self(modules: modules, inputs: inputs)
    migrated.limitInputs(for: receiver)
    return migrated
  }
  func save(_ id: String, defaults: UserDefaults = .standard) {
    var values = defaults.dictionary(forKey: Self.storageKey) ?? [:]
    values[id] = try? JSONEncoder().encode(self)
    defaults.set(values, forKey: Self.storageKey)
  }

  static func remove(_ id: String, defaults: UserDefaults) {
    for key in [storageKey, "frontPagesByDevice.v1"] {
      if var values = defaults.dictionary(forKey: key), values.removeValue(forKey: id) != nil {
        defaults.set(values, forKey: key)
      }
    }
  }
}

extension RemoteModule {
  var halfRowPartner: Self? {
    switch self {
    case .harman: .power
    case .power: .harman
    default: nil
    }
  }
  // Two adjacent utilities share a row in the same order as the layout editor.
  static func bands(_ modules: [Self], paired: Bool, fullRows: Set<Self> = []) -> [[Self]] {
    var result: [[Self]] = []
    for module in modules {
      if paired, let previous = result.last, previous.count == 1,
         previous[0].halfRowPartner == module, !fullRows.contains(previous[0]), !fullRows.contains(module) {
        result[result.count - 1].append(module)
      } else {
        result.append([module])
      }
    }
    return result
  }

  func minimumHeight(compact: Bool, accessibility: Bool, speaker: Bool) -> CGFloat {
    switch self {
    case .volume:
      let rockerHeight: CGFloat = accessibility ? 156 : compact ? 136 : 144
      // Speakers also have a 44-point level row and four points of spacing.
      return rockerHeight + (speaker ? 48 : 0)
    case .power, .harman: return accessibility ? 109 : 74
    case .inputs: return accessibility ? 119 : 97
    case .playback: return accessibility ? 121 : 102
    case .navigation: return accessibility ? 236 : 219
    }
  }
}

struct RemoteFace {
  let side: [RemoteModule]
  let columns: [[RemoteModule]]
  let extra: Bool
  let headerHeight: CGFloat

  var widgets: [RemoteModule] { side + columns.flatMap { $0 } }
  var name: String { extra ? "More controls" : "Front page" }
}

/// All dimensions are in the remote's safe viewport, including the Duo division.
struct FaceGeometry: Equatable {
  let size: CGSize
  let fold: CGRect?
  let wide, accessibility, speaker: Bool
  let footer: CGFloat
  var alongsideScene = false
  var book = false
  var rightToolbarHeight: CGFloat = 0
  var tabletop: Bool { fold.map { $0.width > $0.height } ?? false }
  var compact: Bool { accessibility || (wide ? tabletop || size.height < 455 : size.height < 620) }
  var leftWidth: CGFloat { max(1, fold?.minX ?? (size.width - 8) / 2) }
  var gutter: CGFloat { fold?.width ?? 8 }
  var pairsUtilities: Bool {
    let width = tabletop ? (size.width - 8) / 2 : wide ? min(leftWidth, size.width - leftWidth - gutter) : size.width
    return !accessibility && width >= (wide ? 312 : 345)
  }
  var splitX: CGFloat { wide && !tabletop ? leftWidth + gutter : 0 }

  private func headerHeight(extra: Bool) -> CGFloat {
    if alongsideScene { return accessibility ? 76 : 60 }
    if compact { return accessibility ? 96 : 76 }
    return extra ? 86 : min(142, max(104, size.height * 0.163))
  }
  func pages(for arrangement: RemoteArrangement, available: [RemoteModule]) -> [RemoteFace] {
    let supported = arrangement.ordered(available)
    let chosen = supported.filter(arrangement.modules.contains)
    // When everything fits, the remote can reclaim the page switcher's height.
    if chosen.count == supported.count {
      let only = frontPage(chosen, arrangement: arrangement, pageFooter: 0)
      if only.widgets.count == supported.count { return [only] }
    }
    let front = frontPage(chosen, arrangement: arrangement, pageFooter: footer)
    let remaining = supported.filter { !front.widgets.contains($0) }
    return [front, RemoteFace(side: [], columns: [remaining], extra: true, headerHeight: headerHeight(extra: true))]
  }

  /// Add at the last position that actually fits on this screen.
  func adding(_ widget: RemoteModule, to arrangement: RemoteArrangement, available: [RemoteModule]) -> RemoteArrangement? {
    guard available.contains(widget) else { return nil }
    let front = pages(for: arrangement, available: available)[0].widgets
    for index in (0...front.count).reversed() {
      var next = arrangement
      next.place(widget, at: index < front.count ? front[index] : nil, front: front)
      if pages(for: next, available: available)[0].widgets.contains(widget) { return next }
    }
    return nil
  }

  /// Only offer a half-width slot if both controls will occupy this row after the drop.
  func pairing(beside anchor: RemoteModule, in arrangement: RemoteArrangement,
               available: [RemoteModule]) -> RemoteArrangement? {
    guard pairsUtilities, let partner = anchor.halfRowPartner, available.contains(partner) else { return nil }
    let front = pages(for: arrangement, available: available)[0].widgets.filter { $0 != partner }
    guard let index = front.firstIndex(of: anchor) else { return nil }
    var next = arrangement
    next.fullRows?.subtract([anchor, partner])
    next.place(partner, at: front.dropFirst(index + 1).first, front: front)
    let page = pages(for: next, available: available)[0]
    let paired = ([page.side] + page.columns).contains { column in
      next.bands(column, paired: true).contains([anchor, partner])
    }
    return paired ? next : nil
  }

  private func frontPage(_ chosen: [RemoteModule], arrangement: RemoteArrangement, pageFooter: CGFloat) -> RemoteFace {
    let header = headerHeight(extra: false)
    if alongsideScene { return RemoteFace(side: [], columns: [chosen], extra: false, headerHeight: header) }
    let height = max(0, size.height - pageFooter)
    let capacities: [CGFloat]
    if tabletop, let fold {
      capacities = [fold.minY - header - 7, height - fold.maxY, height - fold.maxY]
    } else if wide {
      capacities = [height - header - 7, height - rightToolbarHeight]
    } else {
      capacities = [height - header - 6]
    }

    var columns = Array(repeating: [RemoteModule](), count: capacities.count)
    var current = 0
    for widget in chosen {
      for index in current..<capacities.count {
        let bands = arrangement.bands(columns[index] + [widget], paired: pairsUtilities)
        let used = bands.reduce(CGFloat(7 * (bands.count - 1))) { sum, band in
          sum + (band.map { $0.minimumHeight(compact: compact, accessibility: accessibility, speaker: speaker) }.max() ?? 0)
        }
        if used <= capacities[index] {
          columns[index].append(widget)
          current = index
          break
        }
      }
    }
    // Give both open panes a purpose even when a short layout fits below the receiver.
    if book, columns.count == 2, columns[1].isEmpty, capacities[1] >= capacities[0] {
      let bands = arrangement.bands(columns[0], paired: pairsUtilities)
      if bands.count > 1 {
        columns = [bands[0], bands.dropFirst().flatMap { $0 }]
      }
    }
    let side = wide ? columns.removeFirst() : []
    return RemoteFace(side: side, columns: columns, extra: false, headerHeight: header)
  }
}

enum WidgetDestination: Hashable {
  case row(RemoteModule?), half(beside: RemoteModule, leading: Bool)
}

struct WidgetLanding: Identifiable {
  let id: WidgetDestination
  let frame: CGRect
  let arrangement: RemoteArrangement
}

extension RemoteArrangement {
  /// The outline, hit target and saved arrangement all come from the same candidate.
  func landings(for widget: RemoteModule, rows: [[RemoteModule]], frames: [RemoteModule: CGRect],
                empty: CGRect?, available: [RemoteModule], layout: FaceGeometry?, paired: Bool) -> [WidgetLanding] {
    guard available.contains(widget) else { return [] }
    let front = rows.flatMap { $0 }
    func candidate(_ id: WidgetDestination, _ frame: CGRect) -> WidgetLanding? {
      guard frame.width > 0, frame.height > 0 else { return nil }
      var next = self
      switch id {
      case .row(let anchor):
        if let anchor, let start = front.firstIndex(of: widget), let end = front.firstIndex(of: anchor),
           start < end, let band = rows.first(where: { $0.first == anchor }) {
          // Move past the whole row so a full-width drop preserves an existing pair.
          next.place(widget, at: front.dropFirst(end + band.count).first, front: front.filter { $0 != widget })
        } else {
          next.place(widget, at: anchor, front: front)
        }
        if widget.halfRowPartner != nil {
          next.fullRows = (next.fullRows ?? []).union([widget])
        }
      case .half(let partner, let leading):
        let others = front.filter { $0 != widget }
        guard widget.halfRowPartner == partner, let index = others.firstIndex(of: partner) else { return nil }
        next.fullRows?.subtract([widget, partner])
        next.place(widget, at: leading ? partner : others.dropFirst(index + 1).first, front: others)
      }
      if let layout {
        let page = layout.pages(for: next, available: available)[0]
        guard page.widgets.contains(widget) else { return nil }
        if case .half(let partner, let leading) = id {
          let pair = leading ? [widget, partner] : [partner, widget]
          guard ([page.side] + page.columns).contains(where: { next.bands($0, paired: layout.pairsUtilities).contains(pair) }) else { return nil }
        }
      }
      return WidgetLanding(id: id, frame: frame, arrangement: next)
    }
    let targets = rows.flatMap { row -> [WidgetLanding] in
      guard let anchor = row.first, let rect = frames[anchor] else { return [] }
      let full = WidgetDestination.row(anchor)
      guard paired, let partner = widget.halfRowPartner, row.contains(partner) else {
        return [candidate(full, rect)].compactMap { $0 }
      }
      let gap: CGFloat = 4
      let top = rect.height * 0.42
      let width = (rect.width - gap) / 2
      let half = CGRect(x: rect.minX, y: rect.minY + top + gap, width: width, height: rect.height - top - gap)
      let halves = [candidate(.half(beside: partner, leading: true), half),
                    candidate(.half(beside: partner, leading: false), half.offsetBy(dx: width + gap, dy: 0))].compactMap { $0 }
      guard !halves.isEmpty else { return [candidate(full, rect)].compactMap { $0 } }
      return [candidate(full, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: top))].compactMap { $0 } + halves
    }
    if !front.contains(widget), let empty, let append = candidate(.row(nil), empty) {
      return targets + [append]
    }
    return targets
  }
}
