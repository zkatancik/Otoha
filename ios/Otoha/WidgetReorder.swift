import SwiftUI
import UIKit

enum WidgetRegion: Hashable {
  case widget(RemoteModule), row(RemoteModule), empty, viewport, rocker, speakerLevel
}

struct WidgetBounds: PreferenceKey {
  static let defaultValue: [WidgetRegion: Anchor<CGRect>] = [:]
  static func reduce(value: inout [WidgetRegion: Anchor<CGRect>], nextValue: () -> [WidgetRegion: Anchor<CGRect>]) {
    value.merge(nextValue()) { _, new in new }
  }
}

extension View {
  func widgetRegion(_ region: WidgetRegion?) -> some View {
    transformAnchorPreference(key: WidgetBounds.self, value: .bounds) { frames, anchor in
      if let region { frames[region] = anchor }
    }
  }
}

struct LandingOutline: View {
  let landing: WidgetLanding
  let highlighted: Bool

  var body: some View {
    let color = highlighted ? Palette.signal : Palette.faceInk
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    shape.fill(highlighted ? Palette.signal.opacity(0.25) : Palette.panel.opacity(0.48))
      .overlay {
        shape.strokeBorder(color.opacity(highlighted ? 1 : 0.65),
                           style: StrokeStyle(lineWidth: highlighted ? 2.5 : 1.5, dash: highlighted ? [] : [5, 4]))
      }
      .overlay {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(color)
      }
      .accessibilityHidden(true)
  }

  private var symbol: String {
    switch landing.id {
    case .row: "rectangle"
    case .half(_, true): "rectangle.lefthalf.filled"
    case .half(_, false): "rectangle.righthalf.filled"
    }
  }
}

/// Attach once outside the edited rows. The same contact survives removing the original button,
/// entering edit mode, changing pages and moving between the Duo's stage and inspector.
struct WidgetReorder: UIViewRepresentable {
  let enabled, editing, reduceMotion: Bool
  let regions: [WidgetRegion: CGRect]
  let landings: [WidgetLanding]
  let viewport: CGRect
  let lift: (RemoteModule) -> Void
  let move: () -> Void
  let hover: (WidgetDestination?) -> Void
  let release: (RemoteModule, _ stationary: Bool, WidgetLanding?) -> Void

  func makeUIView(context: Context) -> Surface { Surface() }
  func updateUIView(_ view: Surface, context: Context) {
    view.configuration = self
    if view.hold.isEnabled != enabled { view.hold.isEnabled = enabled }
  }
  static func dismantleUIView(_ view: Surface, coordinator: ()) { view.detach() }

  final class Surface: UIView, UIGestureRecognizerDelegate {
    var configuration: WidgetReorder?
    lazy var hold: UILongPressGestureRecognizer = {
      let gesture = UILongPressGestureRecognizer(target: self, action: #selector(track))
      gesture.minimumPressDuration = 0.42
      gesture.allowableMovement = 12
      gesture.delegate = self
      return gesture
    }()
    private var source: RemoteModule?
    private var start = CGPoint.zero
    private var sourceFrame = CGRect.zero
    private var preview: UIView?
    private var moved = false
    private var lastTarget: WidgetDestination?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if let window, hold.view !== window { window.addGestureRecognizer(hold) }
      else if window == nil { detach() }
    }

    func detach() {
      hold.view?.removeGestureRecognizer(hold)
      clear()
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard let configuration, configuration.enabled, gesture.state == .possible else { return false }
      let point = touch.location(in: self)
      guard bounds.contains(point), configuration.regions[.viewport]?.contains(point) != false else { return false }
      if !configuration.editing, [.rocker, .speakerLevel].contains(where: { configuration.regions[$0]?.contains(point) == true }) {
        return false
      }
      for (region, frame) in configuration.regions {
        if case .widget(let module) = region, frame.contains(point) {
          source = module
          sourceFrame = convert(frame, to: window)
          return true
        }
      }
      return false
    }

    @objc private func track() {
      guard let source, let configuration, let window else { return }
      let point = hold.location(in: window)
      switch hold.state {
      case .began:
        start = point
        moved = false
        lastTarget = nil
        if let copy = window.resizableSnapshotView(from: sourceFrame, afterScreenUpdates: false, withCapInsets: .zero) {
          copy.frame = sourceFrame
          copy.layer.cornerRadius = 12
          copy.clipsToBounds = true
          copy.isUserInteractionEnabled = false
          copy.accessibilityElementsHidden = true
          window.addSubview(copy)
          preview = copy
          if configuration.reduceMotion { copy.transform = CGAffineTransform(scaleX: 0.72, y: 0.72) }
          else {
            // Leave enough of the board visible to aim even with a full-width widget in hand.
            UIView.animate(withDuration: 0.18) { copy.transform = CGAffineTransform(scaleX: 0.72, y: 0.72) }
          }
          copy.alpha = 0.88
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        configuration.lift(source)
      case .changed, .ended:
        let dx = point.x - start.x, dy = point.y - start.y
        if !moved && hypot(dx, dy) >= 7 {
          moved = true
          configuration.move()
        }
        let location = hold.location(in: self)
        let landing = configuration.viewport.contains(location) ? configuration.landings.first { $0.frame.contains(location) } : nil
        if moved {
          preview?.center = CGPoint(x: point.x + (sourceFrame.midX - start.x) * 0.72,
                                    y: point.y + (sourceFrame.midY - start.y) * 0.72)
          if landing?.id != lastTarget {
            lastTarget = landing?.id
            configuration.hover(lastTarget)
            if landing != nil { UISelectionFeedbackGenerator().selectionChanged() }
          }
        }
        if hold.state == .ended {
          let drop = moved ? landing : nil
          if let copy = preview, moved, !configuration.reduceMotion {
            let end = drop.map { convert($0.frame, to: window) } ?? sourceFrame
            preview = nil
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
              copy.transform = .identity
              copy.frame = end
              copy.alpha = 0
            } completion: { _ in copy.removeFromSuperview() }
          }
          configuration.release(source, !moved, drop)
          clear()
        }
      case .cancelled, .failed:
        configuration.release(source, false, nil)
        clear()
      default: break
      }
    }

    private func clear() {
      preview?.removeFromSuperview()
      preview = nil
      source = nil
      lastTarget = nil
    }
  }
}

extension WidgetLanding {
  var accessibilityLabel: String {
    switch id {
    case .row(let module): module.map { "Place full row at " + $0.name } ?? "Place at end of front page"
    case .half(let module, let leading): "Place " + (leading ? "left of " : "right of ") + module.name
    }
  }

  var accessibilityID: String {
    switch id {
    case .row(let module): "drop-row-" + (module?.rawValue ?? "end")
    case .half(let module, let leading): "drop-" + (leading ? "left-" : "right-") + module.rawValue
    }
  }
}
