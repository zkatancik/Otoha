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
  case volume, power, inputs, harman, playback, navigation, tuner, sound, disc
  var id: Self { self }
  var name: String {
    switch self {
    case .volume: "Volume"
    case .power: "Power"
    case .inputs: "Inputs"
    case .harman: "Sound mode"
    case .playback: "Playback"
    case .tuner: HarmanControlGroup.tuner.title
    case .sound: HarmanControlGroup.sound.title
    case .disc: HarmanControlGroup.disc.title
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
    case .tuner: HarmanControlGroup.tuner.symbol
    case .sound: HarmanControlGroup.sound.symbol
    case .disc: HarmanControlGroup.disc.symbol
    case .navigation: "arrow.up.and.down.and.arrow.left.and.right"
    }
  }
  var commands: [String] {
    switch self {
    case .volume: ["quieter", "louder", "mute", "mute-on", "mute-off", "speaker-volume"]
    case .power: ["wake", "standby", "sleep"]
    case .inputs, .tuner, .sound, .disc: []
    case .harman: ["harman"]
    case .playback: ["previous", "play", "pause", "next"]
    case .navigation: ["menu", "up", "left", "ok", "right", "down", "back"]
    }
  }
  static func available(for receiver: Receiver) -> [Self] {
    allCases.filter { module in
      if let group = module.controlGroup, receiver.handsetControls.contains(where: { $0.group == group }) { return true }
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
  var controls: [String: Set<String>]? = [:]
  func quickInputs(for receiver: Receiver?) -> [Source] {
    Source.available(receiver).filter { inputs.contains($0.id) }
  }
  private mutating func restoreInputs(for receiver: Receiver, legacy: Bool) {
    let supported = quickInputs(for: receiver).map(\.id)
    // Older layouts displayed at most three favorites, even when more IDs were stored.
    inputs = legacy ? Set(supported.prefix(3)) : Set(supported)
    if controls == nil { controls = [:] }
  }
  static let defaultOrder: [RemoteModule] = [.volume, .inputs, .harman, .power, .playback, .navigation, .tuner, .sound, .disc]

  func ordered(_ available: [RemoteModule]) -> [RemoteModule] {
    var remaining = Set(available)
    return ((order ?? []) + Self.defaultOrder).filter { remaining.remove($0) != nil }
  }

  func bands(_ modules: [RemoteModule], paired: Bool) -> [[RemoteModule]] {
    let expanded = [RemoteModule.harman, .power].filter { controls?[$0.rawValue]?.isEmpty == false }
    return RemoteModule.bands(modules, paired: paired, fullRows: (fullRows ?? []).union(expanded))
  }

  /// Insert a library widget at a front-page position, or move a placed widget to it.
  mutating func place(_ widget: RemoteModule, at target: RemoteModule?, front: [RemoteModule]) {
    guard widget != target else { return }
    let previous = ordered(RemoteModule.allCases)
    var placed = front.filter { $0 != widget }
    let index = target.flatMap { placed.firstIndex(of: $0) } ?? placed.count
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
      saved.restoreInputs(for: receiver, legacy: saved.controls == nil)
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
    migrated.restoreInputs(for: receiver, legacy: true)
    return migrated
  }
  func save(_ id: String, defaults: UserDefaults = .standard) {
    var values = defaults.dictionary(forKey: Self.storageKey) ?? [:]
    values[id] = try? JSONEncoder().encode(self)
    defaults.set(values, forKey: Self.storageKey)
  }

  static func migrate(from old: String, to new: String, defaults: UserDefaults) {
    for key in [storageKey, "frontPagesByDevice.v1"] {
      guard var values = defaults.dictionary(forKey: key), let value = values.removeValue(forKey: old) else { continue }
      if values[new] == nil { values[new] = value }
      defaults.set(values, forKey: key)
    }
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
    case .playback, .tuner, .sound, .disc: return accessibility ? 121 : 102
    case .navigation: return accessibility ? 276 : 254
    }
  }
}

struct RemoteFace {
  let side: [RemoteModule]
  let columns: [[RemoteModule]]
  let extra: Bool
  let headerHeight: CGFloat

  var scrollingColumn: Int?

  var widgets: [RemoteModule] { side + columns.flatMap { $0 } }
  var name: String { extra ? "More controls" : "Front page" }
}

/// All dimensions are in the remote's safe viewport, including the Duo division.
struct FaceGeometry: Equatable {
  static let minimumPairedHandsetWidth: CGFloat = 345
  let size: CGSize
  let fold: CGRect?
  let wide, accessibility, speaker: Bool
  let footer: CGFloat
  var panelHeights: [RemoteModule: CGFloat] = [:]
  var alongsideScene = false
  var book = false
  var rightToolbarHeight: CGFloat = 0
  var tabletop: Bool { fold.map { $0.width > $0.height } ?? false }
  var compact: Bool { accessibility || (wide ? tabletop || size.height < 455 : size.height < 620) }
  var leftWidth: CGFloat { max(1, fold?.minX ?? (size.width - 8) / 2) }
  var gutter: CGFloat { fold?.width ?? 8 }
  var pairsUtilities: Bool {
    let width = tabletop ? (size.width - 8) / 2 : wide ? min(leftWidth, size.width - leftWidth - gutter) : size.width
    return !accessibility && width >= (wide ? 312 : Self.minimumPairedHandsetWidth)
  }
  var splitX: CGFloat { wide && !tabletop ? leftWidth + gutter : 0 }

  private func panelHeight(for module: RemoteModule) -> CGFloat {
    panelHeights[module] ?? module.minimumHeight(compact: compact, accessibility: accessibility, speaker: speaker)
  }

  private func headerHeight(extra: Bool) -> CGFloat {
    if alongsideScene { return accessibility ? 76 : 60 }
    if compact { return accessibility ? 96 : 76 }
    return extra ? 86 : min(142, max(104, size.height * 0.163))
  }
  func pages(for arrangement: RemoteArrangement, available: [RemoteModule], keepLibrary: Bool = false) -> [RemoteFace] {
    let supported = arrangement.ordered(available)
    let chosen = supported.filter(arrangement.modules.contains)
    // When everything fits, the remote can reclaim the page switcher's height.
    if !keepLibrary && chosen.count == supported.count {
      let only = frontPage(chosen, arrangement: arrangement, pageFooter: 0)
      if only.widgets.count == supported.count { return [only] }
    }
    let front = frontPage(chosen, arrangement: arrangement, pageFooter: footer)
    let remaining = supported.filter { !front.widgets.contains($0) }
    return [front, RemoteFace(side: [], columns: [remaining], extra: true, headerHeight: headerHeight(extra: true))]
  }

  /// Add at the last position that actually fits on this screen.
  func adding(_ widget: RemoteModule, to arrangement: RemoteArrangement, available: [RemoteModule], keepLibrary: Bool = false) -> RemoteArrangement? {
    guard available.contains(widget) else { return nil }
    let front = pages(for: arrangement, available: available, keepLibrary: keepLibrary)[0].widgets
    for index in (0...front.count).reversed() {
      var next = arrangement
      next.place(widget, at: index < front.count ? front[index] : nil, front: front)
      if pages(for: next, available: available, keepLibrary: keepLibrary)[0].widgets.contains(widget) { return next }
    }
    return nil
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
    // An expanded front panel may need more than one screen. Keep the chosen widgets
    // on the front and let the last column scroll once its visible space is used.
    let canOverflow = chosen.contains {
      panelHeight(for: $0) > $0.minimumHeight(compact: compact, accessibility: accessibility, speaker: speaker)
    }
    var scrollingColumn: Int?
    var current = 0
    for widget in chosen {
      for index in current..<capacities.count {
        let bands = arrangement.bands(columns[index] + [widget], paired: pairsUtilities)
        let used = bands.reduce(CGFloat(7 * (bands.count - 1))) { sum, band in
          sum + (band.map(panelHeight(for:)).max() ?? 0)
        }
        let overflow = used > capacities[index]
        if !overflow || (canOverflow && index == capacities.count - 1) {
          if overflow { scrollingColumn = wide ? index - 1 : index }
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
    return RemoteFace(side: side, columns: columns, extra: false, headerHeight: header, scrollingColumn: scrollingColumn)
  }
}

/// A drop uses the same frame and arrangement as the live remote.
struct WidgetPlacement {
  let arrangement: RemoteArrangement
  let frame: CGRect
  let column: Int
  let paired: Bool
}

struct WidgetInsertion {
  let arrangement: RemoteArrangement
  let modules: [RemoteModule]
  let column, index: Int
  let paired, scrolling: Bool
}

extension FaceGeometry {
  func frames(for modules: [RemoteModule], arrangement: RemoteArrangement, bounds: CGRect,
              scrolling: Bool) -> [RemoteModule: CGRect] {
    let rows = arrangement.bands(modules, paired: pairsUtilities)
    let heights = rows.map { row in
      row.map(panelHeight(for:)).max() ?? 0
    }
    let baseline = max(1, heights.reduce(0, +))
    let budget = max(0, bounds.height - CGFloat(max(0, rows.count - 1)) * 7)
    let surplus = min(26, max(0, budget - baseline) / CGFloat(max(1, rows.count)))
    var frames: [RemoteModule: CGRect] = [:]
    // Give a standalone receiver menu equal clearance from the header and footer.
    let centerMenu = scrolling && modules == [.navigation]
    var y = bounds.minY + (centerMenu ? max(0, (bounds.height - baseline) / 2) : 0)
    for (row, minimum) in zip(rows, heights) {
      let height = scrolling ? minimum : minimum * min(1, budget / baseline) + (row.contains(.volume) ? 0 : surplus)
      let width = row.count == 2 ? max(0, (bounds.width - 7) / 2) : bounds.width
      for (index, widget) in row.enumerated() {
        frames[widget] = CGRect(x: bounds.minX + CGFloat(index) * (width + 7), y: y, width: width, height: height)
      }
      y += height + 7
    }
    return frames
  }

  /// Evaluate insertions against the saved layout. Moving neighbors can never change the order
  /// being used to interpret the next finger position.
  func insertions(for widget: RemoteModule, in original: RemoteArrangement, available: [RemoteModule],
                  extra: Bool) -> [WidgetInsertion] {
    guard available.contains(widget) else { return [] }
    var base = original
    if extra { base.modules.remove(widget) }
    let pageIndex = extra ? 1 : 0
    let face = pages(for: base, available: available, keepLibrary: true)[pageIndex]
    let rows = ([face.side] + face.columns).flatMap { base.bands($0, paired: pairsUtilities) }
    let others = face.widgets.filter { $0 != widget }
    let order = original.ordered(RemoteModule.allCases)
    var insertions: [WidgetInsertion] = []

    for index in 0...others.count {
      let previous = others.prefix(index).last
      let next = others.dropFirst(index).first
      // Leave an existing two-control row intact when another widget moves past it.
      if let previous, let next, rows.contains([previous, next]) { continue }
      var lineup = others
      lineup.insert(widget, at: index)
      var candidate = base
      if extra {
        candidate.order = order.filter { !lineup.contains($0) } + lineup
      } else {
        candidate.modules.insert(widget)
        candidate.order = lineup + order.filter { !lineup.contains($0) }
      }
      let partner = widget.halfRowPartner
      let mayPair = pairsUtilities && partner.map { $0 == previous || $0 == next } == true
      for paired in mayPair ? [false, true] : [false] {
        if let partner {
          if paired { candidate.fullRows?.subtract([widget, partner]) }
          else { candidate.fullRows = (candidate.fullRows ?? []).union([widget]) }
        }
        let page = pages(for: candidate, available: available, keepLibrary: true)[pageIndex]
        let columns = [page.side] + page.columns
        guard let offset = columns.firstIndex(where: { $0.contains(widget) }),
              let finalIndex = page.widgets.firstIndex(of: widget) else { continue }
        let column = columns[offset]
        let sharesRow = candidate.bands(column, paired: pairsUtilities).contains { $0.count == 2 && $0.contains(widget) }
        if sharesRow == paired {
          insertions.append(WidgetInsertion(arrangement: candidate, modules: column, column: offset - 1,
                                            index: finalIndex, paired: paired,
                                            scrolling: extra || alongsideScene || page.scrollingColumn == offset - 1))
        }
      }
    }
    return insertions
  }

  /// Keep the tapped control in place and bring its partner beside it. Only the leading
  /// control in a shared row needs a button to separate the pair.
  func rowEdit(for widget: RemoteModule, in arrangement: RemoteArrangement, available: [RemoteModule],
               extra: Bool) -> (partner: RemoteModule, join: Bool, arrangement: RemoteArrangement)? {
    guard pairsUtilities, let partner = widget.halfRowPartner, available.contains(partner) else { return nil }
    let page = pages(for: arrangement, available: available, keepLibrary: true)[extra ? 1 : 0]
    let rows = ([page.side] + page.columns).flatMap { arrangement.bands($0, paired: true) }
    guard let row = rows.first(where: { $0.contains(widget) }), row.first == widget else { return nil }
    if row.contains(partner) {
      var next = arrangement
      next.fullRows = (next.fullRows ?? []).union([widget])
      return (partner, false, next)
    }
    guard !extra || page.widgets.contains(partner) else { return nil }
    let partnerComesFirst = page.widgets.prefix(while: { $0 != widget }).contains(partner)
    let preferredRow = partnerComesFirst ? [partner, widget] : [widget, partner]
    let options = insertions(for: partner, in: arrangement, available: available, extra: extra).filter(\.paired)
    let preferred = options.first { $0.arrangement.bands($0.modules, paired: true).contains(preferredRow) }
    guard let match = preferred ?? options.first else { return nil }
    return (partner, true, match.arrangement)
  }

  func placements(for widget: RemoteModule, in original: RemoteArrangement, available: [RemoteModule],
                  extra: Bool, columns: [Int: CGRect]) -> [WidgetPlacement] {
    insertions(for: widget, in: original, available: available, extra: extra).compactMap { insertion in
      guard let bounds = columns[insertion.column],
            let frame = frames(for: insertion.modules, arrangement: insertion.arrangement,
                               bounds: bounds, scrolling: insertion.scrolling)[widget],
            frame.width > 0, frame.height > 0 else { return nil }
      return WidgetPlacement(arrangement: insertion.arrangement, frame: frame, column: insertion.column, paired: insertion.paired)
    }
  }
}

extension WidgetPlacement {
  static func nearest(to point: CGPoint, in placements: [Self], columns: [Int: CGRect], partnerRows: [CGRect]) -> Self? {
    // Aim at the partner where it is on screen, even when joining the two moves the
    // finished row elsewhere. A small strip above and below still allows full-width drops.
    for row in partnerRows where row.insetBy(dx: 0, dy: min(8, row.height * 0.1)).contains(point) {
      let leading = point.x < row.midX
      if let half = placements.first(where: {
        guard $0.paired, let column = columns[$0.column] else { return false }
        return ($0.frame.midX < column.midX) == leading
      }) { return half }
    }
    let eligible = placements.filter { !$0.paired && columns[$0.column]?.insetBy(dx: -3.5, dy: 0).contains(point) == true }
    return eligible.min { abs($0.frame.midY - point.y) < abs($1.frame.midY - point.y) }
  }
}
