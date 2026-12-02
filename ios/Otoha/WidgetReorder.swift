import SwiftUI
import UIKit

enum WidgetRegion: Hashable {
  case widget(RemoteModule), badge(RemoteModule), rowAction(RemoteModule), column(Int), page, viewport, rocker, speakerLevel, handsetLevel(String)
}

struct WidgetBounds: PreferenceKey {
  static let defaultValue: [WidgetRegion: Anchor<CGRect>] = [:]
  static func reduce(value: inout [WidgetRegion: Anchor<CGRect>], nextValue: () -> [WidgetRegion: Anchor<CGRect>]) {
    value.merge(nextValue()) { _, new in new }
  }
}

extension View {
  func widgetRegion(_ region: WidgetRegion) -> some View {
    transformAnchorPreference(key: WidgetBounds.self, value: .bounds) { $0[region] = $1 }
  }
}

/// The recognizer lives above both pages so a held contact survives reflow and page turns.
/// Ordinary taps and swipes continue to reach the controls until the hold is recognized.
struct WidgetReorder: UIViewRepresentable {
  let enabled, editing, reduceMotion: Bool
  let regions: [WidgetRegion: CGRect]
  let columns: [Int: CGRect]
  let placements: [WidgetPlacement]
  let enterEditing: () -> Void
  let beginDrag: (RemoteModule) -> Void
  let preview: (RemoteArrangement?) -> Void
  let finish: (RemoteArrangement?) -> Void
  let turnPage: () -> Void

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
      gesture.minimumPressDuration = 0.45
      gesture.allowableMovement = 10
      gesture.delegate = self
      return gesture
    }()
    private var source: RemoteModule?
    private var sourceFrame = CGRect.zero
    private var start = CGPoint.zero
    private var copy: UIView?
    private var displayLink: CADisplayLink?
    private var moved = false
    private var placement: WidgetPlacement?
    private var joiningRow: CGRect?
    private var overFooterSince: CFTimeInterval?
    private var turnedPage = false
    private weak var scrollView: UIScrollView?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window != nil else { detach(); return }
      // Native menus are presented above the remote in the same window. Observe touches
      // in the hosting controller so the menu owns its entire surface, including overlaps.
      var responder = next
      while let current = responder {
        if let owner = current as? UIViewController {
          if hold.view !== owner.view { owner.view.addGestureRecognizer(hold) }
          return
        }
        responder = current.next
      }
    }

    func detach() {
      hold.view?.removeGestureRecognizer(hold)
      clear()
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard let config = configuration, config.enabled, gesture.state == .possible else { return false }
      let p = touch.location(in: self)
      guard bounds.contains(p), config.regions[.page]?.contains(p) == true else { return false }
      if !config.editing && config.regions.contains(where: { region, frame in
        switch region {
        case .rocker, .speakerLevel, .handsetLevel: return frame.contains(p)
        default: return false
        }
      }) {
        return false
      }
      source = nil
      if isVisible(p, in: config.regions[.viewport]) {
        if RemoteModule.allCases.contains(where: {
          config.regions[.badge($0)]?.contains(p) == true || config.regions[.rowAction($0)]?.contains(p) == true
        }) { return false }
        for widget in RemoteModule.allCases {
          if let frame = config.regions[.widget(widget)], frame.contains(p) {
            source = widget
            sourceFrame = convert(frame, to: window)
            break
          }
        }
      }
      let duration: TimeInterval = config.editing && source != nil ? 0 : 0.45
      if hold.minimumPressDuration != duration { hold.minimumPressDuration = duration }
      return source != nil || !config.editing
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
      // Resolve a touch on a control as either a tap or a layout hold before the
      // underlying button or context menu can activate. Pans still start immediately.
      !(other is UIPanGestureRecognizer)
    }

    @objc private func track() {
      guard let config = configuration, let window else { return }
      switch hold.state {
      case .began:
        start = hold.location(in: window)
        guard let source else { config.enterEditing(); return }
        if let image = window.resizableSnapshotView(from: sourceFrame, afterScreenUpdates: false, withCapInsets: .zero) {
          let copy = UIView(frame: sourceFrame)
          self.copy = copy
          image.frame = copy.bounds
          image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
          image.layer.cornerRadius = 12
          image.clipsToBounds = true
          copy.addSubview(image)
          copy.layer.shadowPath = UIBezierPath(roundedRect: copy.bounds, cornerRadius: 12).cgPath
          copy.layer.shadowOpacity = 0.34
          copy.layer.shadowRadius = 10
          copy.layer.shadowOffset = CGSize(width: 0, height: 5)
          copy.isUserInteractionEnabled = false
          copy.accessibilityElementsHidden = true
          window.addSubview(copy)
          if !config.reduceMotion { UIView.animate(withDuration: 0.15) { copy.transform = .init(scaleX: 1.025, y: 1.025) } }
        }
        config.enterEditing()
        config.beginDrag(source)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let link = CADisplayLink(target: self, selector: #selector(updateDrag))
        displayLink = link
        link.add(to: .main, forMode: .common)
      case .changed, .ended:
        if displayLink != nil { updateDrag() }
        if hold.state == .ended { end(cancelled: false) }
      case .cancelled, .failed: end(cancelled: true)
      default: break
      }
    }

    @objc private func updateDrag() {
      guard let config = configuration, let window, let page = config.regions[.page] else { return }
      let point = hold.location(in: self)
      let finger = convert(point, to: window)
      if !moved { moved = hypot(finger.x - start.x, finger.y - start.y) >= 5 }
      guard moved else { return }
      copy?.center = CGPoint(x: sourceFrame.midX + finger.x - start.x, y: sourceFrame.midY + finger.y - start.y)
      // The remote pages vertically. Dwelling on its page switcher carries the held control across.
      if bounds.contains(point), point.y >= page.maxY {
        if overFooterSince == nil { overFooterSince = CACurrentMediaTime() }
        if !turnedPage, CACurrentMediaTime() - (overFooterSince ?? 0) >= 0.45 {
          turnedPage = true
          scrollView = nil
          config.turnPage()
        }
      } else {
        overFooterSince = nil
        turnedPage = false
      }
      let viewport = config.regions[.viewport]
      if let viewport, viewport.contains(point) { scroll(at: point, in: viewport, window: window) }
      let partnerRow = source?.halfRowPartner.flatMap { partner -> CGRect? in
        guard let tile = config.regions[.widget(partner)],
              let column = config.columns.values.first(where: { $0.contains(CGPoint(x: tile.midX, y: tile.midY)) }) else { return nil }
        return CGRect(x: column.minX, y: tile.minY, width: column.width, height: tile.height)
      }
      let next = page.contains(point) && isVisible(point, in: viewport)
        ? WidgetPlacement.nearest(to: point, in: config.placements, columns: config.columns,
                                  partnerRows: [partnerRow, joiningRow].compactMap { $0 }) : nil
      // Keep the drop under the finger when the two cards collapse into a single row.
      if next?.paired == true { joiningRow = joiningRow ?? partnerRow }
      else { joiningRow = nil }
      if next?.arrangement != placement?.arrangement {
        config.preview(next?.arrangement)
        if next != nil { UISelectionFeedbackGenerator().selectionChanged() }
      }
      placement = next
    }

    // A scrolling column clips its own widgets. The neighboring pane still accepts drops.
    private func isVisible(_ point: CGPoint, in viewport: CGRect?) -> Bool {
      guard let viewport, (viewport.minX...viewport.maxX).contains(point.x) else { return true }
      return viewport.contains(point)
    }

    private func scroll(at point: CGPoint, in viewport: CGRect, window: UIWindow) {
      let edge = min(46, viewport.height / 4)
      let depth = max(0, point.y - viewport.maxY + edge) - max(0, viewport.minY + edge - point.y)
      guard edge > 0, depth != 0 else { return }
      if scrollView?.window == nil {
        let probe = convert(CGPoint(x: viewport.midX, y: viewport.midY), to: window)
        var view = window.hitTest(probe, with: nil)
        while let current = view {
          if let scroll = current as? UIScrollView, scroll.contentSize.height > scroll.bounds.height {
            scrollView = scroll
            break
          }
          view = current.superview
        }
      }
      guard let scroll = scrollView else { return }
      let top = -scroll.adjustedContentInset.top
      let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
      let dt = displayLink.map { $0.targetTimestamp - $0.timestamp } ?? 0
      let y = max(top, min(bottom, scroll.contentOffset.y + depth / edge * 420 * dt))
      if y != scroll.contentOffset.y {
        joiningRow = nil
        scroll.contentOffset.y = y
      }
    }

    private func end(cancelled: Bool) {
      let target = cancelled ? nil : placement
      if displayLink != nil, let config = configuration {
        config.finish(target?.arrangement)
        if let copy, !config.reduceMotion {
          self.copy = nil
          let frame = target.map { convert($0.frame, to: window) } ?? sourceFrame
          UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            copy.transform = .identity
            copy.frame = frame
            copy.alpha = 0
          } completion: { _ in copy.removeFromSuperview() }
        }
      }
      clear()
    }

    private func clear() {
      displayLink?.invalidate()
      displayLink = nil
      copy?.removeFromSuperview()
      copy = nil
      moved = false
      placement = nil
      joiningRow = nil
      source = nil
      scrollView = nil
      overFooterSince = nil
      turnedPage = false
    }
  }
}
