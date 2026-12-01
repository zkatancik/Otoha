import SwiftUI
import UIKit

enum WidgetRegion: Hashable {
  case widget(RemoteModule), halfRow(beside: RemoteModule), rocker, speakerLevel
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

/// The recognizer lives on the page so it keeps the finger when editing starts or a tile changes rows.
struct WidgetReorder: UIViewRepresentable {
  let enabled, editing, reduceMotion: Bool
  let regions: [WidgetRegion: CGRect]
  let lift: (RemoteModule) -> Void
  let hover: (RemoteModule, WidgetRegion) -> Void
  let release: (RemoteModule, _ moved: Bool, _ accepted: Bool) -> Void

  func makeUIView(context: Context) -> Surface { Surface() }
  func updateUIView(_ view: Surface, context: Context) {
    view.configuration = self
    view.hold.isEnabled = enabled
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

    private var widget: RemoteModule?
    private var start = CGPoint.zero
    private var sourceFrame = CGRect.zero
    private var preview: UIView?
    private var moved = false
    private var lastTarget: WidgetRegion?
    private var dropZones: [WidgetRegion: CGRect] = [:]

    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      guard window != nil else { return }
      var responder = next
      while let current = responder {
        if let controller = current as? UIViewController {
          controller.view.addGestureRecognizer(hold)
          return
        }
        responder = current.next
      }
    }

    func detach() {
      hold.view?.removeGestureRecognizer(hold)
      preview?.removeFromSuperview()
      preview = nil
      widget = nil
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard let configuration, configuration.enabled,
            bounds.contains(touch.location(in: self)) else { return false }
      let point = touch.location(in: self)
      if !configuration.editing, [.rocker, .speakerLevel].contains(where: { configuration.regions[$0]?.contains(point) == true }) {
        return false
      }
      for (region, frame) in configuration.regions {
        if case .widget(let module) = region, frame.contains(point) {
          widget = module
          return true
        }
      }
      return false
    }

    private func target(at point: CGPoint, for widget: RemoteModule) -> WidgetRegion? {
      for (region, frame) in dropZones where frame.insetBy(dx: -3, dy: -3).contains(point) {
        switch region {
        case .widget: return region
        case .halfRow(let anchor) where anchor.halfRowPartner == widget: return region
        default: continue
        }
      }
      return nil
    }

    @objc private func track() {
      guard let widget, let configuration, let window else { return }
      let point = hold.location(in: window)
      switch hold.state {
      case .began:
        guard let frame = configuration.regions[.widget(widget)], let host = hold.view else { return }
        start = point
        sourceFrame = convert(frame, to: window)
        moved = false
        lastTarget = nil
        dropZones = [:]
        if let copy = host.resizableSnapshotView(from: convert(frame, to: host), afterScreenUpdates: false, withCapInsets: .zero) {
          copy.frame = sourceFrame
          copy.isUserInteractionEnabled = false
          copy.accessibilityElementsHidden = true
          copy.layer.cornerRadius = 12
          copy.layer.masksToBounds = true
          window.addSubview(copy)
          preview = copy
          if !configuration.reduceMotion {
            UIView.animate(withDuration: 0.14) { copy.transform = CGAffineTransform(scaleX: 1.025, y: 1.025) }
          }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        configuration.lift(widget)
      case .changed, .ended:
        let dx = point.x - start.x, dy = point.y - start.y
        if !moved, hypot(dx, dy) >= 7 {
          moved = true
          // Capture the positions once. Reflowing neighbors mustn't move the drop zones under a still finger.
          dropZones = configuration.regions.mapValues { convert($0, to: window) }
        }
        var destination: WidgetRegion?
        if moved {
          preview?.center = CGPoint(x: sourceFrame.midX + dx, y: sourceFrame.midY + dy)
          destination = target(at: point, for: widget)
          if let destination, destination != lastTarget {
            configuration.hover(widget, destination)
          }
          lastTarget = destination
        }
        if hold.state == .ended {
          configuration.release(widget, moved, !moved || destination != nil)
          clear()
        }
      case .cancelled, .failed:
        configuration.release(widget, moved, false)
        clear()
      default: break
      }
    }

    private func clear() {
      preview?.removeFromSuperview()
      preview = nil
      widget = nil
      dropZones = [:]
    }
  }
}
