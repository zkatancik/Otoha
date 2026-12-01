import SwiftUI

/// Measure the active viewport, including the system's clearance on both sides of a fold.
enum ConsoleSplit {
  case sideBySide(CGFloat, gap: CGFloat)
  case tabletop(CGFloat, gap: CGFloat)

  static func division(in area: GeometryProxy) -> CGRect? {
    if #available(iOS 27.1, *), let region = area.reservedRegions(kind: .division).first {
      let f = region.frame, m = region.margins
      let rect = CGRect(x: f.minX - m.leading, y: f.minY - m.top,
                        width: f.width + m.leading + m.trailing, height: f.height + m.top + m.bottom)
        .intersection(CGRect(origin: .zero, size: area.size))
      if !rect.isNull { return rect }
    }
    return nil
  }

  static func handsetWidth(in width: CGFloat) -> CGFloat {
    min(396, max(310, width * 0.39))
  }

  static func usesConsole(in area: GeometryProxy) -> Bool {
    division(in: area) != nil || min(area.size.width, area.size.height) >= 560
  }

  init(in area: GeometryProxy) {
    if let fold = Self.division(in: area) {
      if fold.width > fold.height { self = .tabletop(fold.minY, gap: fold.height) }
      else { self = .sideBySide(fold.minX, gap: fold.width) }
    } else {
      self = .sideBySide((area.size.width - 8) * 0.52, gap: 8)
    }
  }
}

extension View {
  @ViewBuilder func trackRemoteHinge(_ open: Binding<Bool?>) -> some View {
    if #available(iOS 27.1, *) {
      onHingeChange { _, context in
        let status = context.hinge?.status
        if status == .fullyOpen || status == .partiallyOpen { open.wrappedValue = true }
        else if status == .closed { open.wrappedValue = false }
        else { open.wrappedValue = nil }
      }
    } else {
      self
    }
  }
}

/// Keep the hand-held control surface at phone scale while the artwork takes the remaining space.
struct ListeningConsole<Handset: View>: View {
  let device: Receiver
  let editing: Bool
  let open: (Panel) -> Void
  @ViewBuilder let handset: () -> Handset
  @EnvironmentObject private var remote: Remote

  var body: some View {
    GeometryReader { area in
      let size = area.size
      if let fold = ConsoleSplit.division(in: area) {
        if fold.width > fold.height {
          stacked(sceneHeight: fold.minY, gap: fold.height)
        } else {
          horizontal(sceneWidth: fold.minX, gap: fold.width)
        }
      } else if size.width >= size.height {
        let handsetWidth = ConsoleSplit.handsetWidth(in: size.width)
        horizontal(sceneWidth: max(1, size.width - handsetWidth - 1), gap: 1)
      } else {
        stacked(sceneHeight: min(size.height * 0.48, size.width / 1.6), gap: 1)
      }
    }
  }

  private func horizontal(sceneWidth: CGFloat, gap: CGFloat) -> some View {
    HStack(spacing: gap) {
      stage.frame(width: sceneWidth)
      controls
    }
  }

  private func stacked(sceneHeight: CGFloat, gap: CGFloat) -> some View {
    VStack(spacing: gap) {
      stage.frame(height: sceneHeight)
      controls
    }
  }

  private var controls: some View {
    handset()
      .frame(maxWidth: 408)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Palette.face)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("unfoldedRemote")
  }

  private var stage: some View {
    let name = device.device.handset == nil ? device.model : remote.displayName(for: device.device)
    return ListeningRoom(receiver: device, equipmentName: name, speakers: remote.speakerPair(for: device.device),
                         enabled: device.online && !remote.busy && !editing,
                         select: { item in Task { await remote.send("source", item.id) } },
                         equipmentAction: { open(.connection) }, speakersAction: { open(.speakers) })
      .allowsHitTesting(!editing)
      .accessibilityHidden(editing)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("equipmentScene")
  }
}
