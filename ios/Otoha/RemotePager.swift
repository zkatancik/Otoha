import SwiftUI
import UIKit

struct RemotePager<Content: View>: View {
  @Binding var page: Int
  let titles: [String]
  private var count: Int { titles.count }
  let enabled: Bool
  let carryingWidget: Bool
  let layout: FaceGeometry
  @ViewBuilder let content: (Int) -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var offset: CGFloat = 0
  @State private var displayedPage: Int?
  @State private var destination: Int?
  private var settling: Bool { destination != nil }
  @State private var revision = 0

  var body: some View {
    let size = layout.size
    let index = max(0, min(displayedPage ?? page, count - 1))
    let height = max(0, size.height - (count > 1 ? layout.footer : 0))
    let moving = offset != 0 || settling
    let visible = moving ? max(0, index - 1)..<min(count, index + 2) : index..<min(count, index + 1)
    VStack(spacing: 0) {
      ZStack(alignment: .top) {
        ForEach(visible, id: \.self) { item in
          content(item)
            .frame(width: size.width, height: height)
            .background(Palette.face)
            .allowsHitTesting(item == index && offset == 0 && !settling)
            .accessibilityElement(children: .contain)
            .accessibilityHidden(item != index)
            .offset(y: CGFloat(item - index) * height)
            .transition(.identity)
        }
      }
      .frame(width: size.width, height: height, alignment: .top)
      .offset(y: offset)
      .clipped()
      if count > 1 {
        pageHint(min(destination ?? index, count - 1), height: height)
          .frame(maxWidth: .infinity).padding(.leading, layout.splitX)
          .frame(height: layout.footer)
      }
    }
    .background {
      PagePan(
        available: enabled && !carryingWidget && count > 1 && !settling, previous: index > 0, next: index + 1 < count, scrollableFront: index == 0
      ) { pan, distance in
        track(pan, distance: distance, from: index, height: height)
      }
    }
    .onChange(of: page, initial: true) {
      guard let displayedPage else { self.displayedPage = page; return }
      guard displayedPage != page || settling else { return }
      guard !carryingWidget, enabled, (0..<count).contains(page), abs(displayedPage - page) <= 1 else {
        reset()
        return
      }
      // A newer request can reverse a turn already on screen.
      revision += 1
      destination = nil
      settle(from: displayedPage, to: page, height: height)
    }
    .onChange(of: size) { reset() }
    .onChange(of: count) {
      reset()
      page = max(0, min(page, count - 1))
      displayedPage = page
    }
    .onChange(of: enabled) { if !enabled { reset() } }
    .onChange(of: carryingWidget) { if carryingWidget && !settling && offset != 0 { reset() } }
    .onDisappear { reset() }
  }

  private func track(_ pan: UIPanGestureRecognizer, distance: CGFloat, from index: Int, height: CGFloat) {
    guard enabled, !settling else { return }
    let next = index + (distance < 0 ? 1 : -1)
    let hasPage = (0..<count).contains(next)
    switch pan.state {
    case .began, .changed:
      offset = hasPage ? min(height, max(-height, distance)) : 0
    case .ended:
      // Project a short part of the release velocity so a quick flick can finish a page turn.
      let projected = distance + pan.velocity(in: pan.view).y * 0.15
      let threshold = min(110, height * 0.22)
      let turn = hasPage && abs(distance) >= 12 && projected * distance > 0 && abs(projected) >= threshold
      settle(from: index, to: turn ? next : index, height: height)
    case .cancelled, .failed:
      settle(from: index, to: index, height: height)
    default: break
    }
  }

  private func pageHint(_ index: Int, height: CGFloat) -> some View {
    HStack(spacing: 8) {
      HStack(spacing: 3) {
        ForEach(0..<count, id: \.self) { item in
          RoundedRectangle(cornerRadius: 1)
            .fill(item == index ? Palette.signal : Palette.faceLine)
            .frame(width: item == index ? 12 : 5, height: 4)
        }
        Text(typeSize.isAccessibilitySize ? "\(index + 1) / \(count)" : titles[index])
          .font(RemoteType.label(13, relativeTo: .caption)).padding(.leading, 4)
          .contentTransition(.opacity)
      }
      .foregroundStyle(Palette.faceSecondary)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Remote page").accessibilityValue("\(titles[index]), page \(index + 1) of \(count)")
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: settle(from: index, to: index + 1, height: height)
        case .decrement: settle(from: index, to: index - 1, height: height)
        @unknown default: break
        }
      }
      Spacer(minLength: 2)
      if index > 0 {
        Button { settle(from: index, to: index - 1, height: height) } label: {
          Label(typeSize.isAccessibilitySize ? "Back" : titles[index - 1], systemImage: "arrow.down").frame(minHeight: 44)
        }.accessibilityLabel("Previous controls")
      }
      if index + 1 < count {
        Button { settle(from: index, to: index + 1, height: height) } label: {
          Label(typeSize.isAccessibilitySize ? "Next" : titles[index + 1], systemImage: "arrow.up").frame(minHeight: 44)
        }.accessibilityLabel("Next controls")
      }
    }.font(RemoteType.label(15, relativeTo: .subheadline).weight(.medium)).padding(.horizontal, 19)
      .background(alignment: .top) { Rectangle().fill(Palette.faceLine).frame(height: 1).padding(.horizontal, 16) }
      .animateChange(of: index)
      .disabled(!enabled)
  }

  private func settle(from index: Int, to next: Int, height: CGFloat) {
    guard enabled, !settling, (0..<count).contains(next) else { return }
    let token = revision
    let requestedPage = page
    destination = next
    withAnimation(
      reduceMotion ? nil : .smooth(duration: next == index ? 0.23 : 0.32),
      completionCriteria: .removed
    ) {
      offset = CGFloat(index - next) * height
    } completion: {
      guard token == revision, page == requestedPage else { return }
      if next != index { UISelectionFeedbackGenerator().selectionChanged() }
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        displayedPage = next
        page = next
        offset = 0
        destination = nil
      }
    }
  }

  private func reset() {
    revision += 1
    displayedPage = page
    offset = 0
    destination = nil
  }
}

/// Observe the initial touch on the whole viewport without covering native buttons,
/// source scrollers, or the volume control with a hit-testing overlay.
private struct PagePan: UIViewRepresentable {
  let available: Bool
  let previous: Bool
  let next: Bool
  let scrollableFront: Bool
  let update: (UIPanGestureRecognizer, CGFloat) -> Void

  func makeUIView(context: Context) -> Surface { Surface() }
  func updateUIView(_ view: Surface, context: Context) {
    view.configuration = self
  }
  static func dismantleUIView(_ view: Surface, coordinator: ()) { view.detach() }

  final class Surface: UIView, UIGestureRecognizerDelegate {
    var configuration: PagePan?
    private var touchDownY: CGFloat = 0
    private lazy var pan: UIPanGestureRecognizer = {
      let gesture = UIPanGestureRecognizer(target: self, action: #selector(track(_:)))
      gesture.maximumNumberOfTouches = 1
      gesture.delegate = self
      return gesture
    }()

    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      guard window != nil else { return }
      // Sheets share the window with the remote. Restrict paging to its own hosted view.
      var responder = next
      while let current = responder {
        if let controller = current as? UIViewController {
          controller.view.addGestureRecognizer(pan)
          return
        }
        responder = current.next
      }
    }
    func detach() { pan.view?.removeGestureRecognizer(pan) }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      guard configuration?.available == true, bounds.contains(touch.location(in: self)) else {
        return false
      }
      var target = touch.view
      while let view = target {
        if view is RockerSurface { return false }
        if configuration?.scrollableFront == true, let scroll = view as? UIScrollView,
           scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom > scroll.bounds.height + 1 {
          return false
        }
        // Decide ownership at touch-down. A list gesture that began below the top
        // keeps scrolling the list even if it reaches the top before the finger lifts.
        if configuration?.previous == true, let scroll = view as? UIScrollView,
           scroll.contentOffset.y + scroll.adjustedContentInset.top > 1 { return false }
        target = view.superview
      }
      touchDownY = touch.location(in: gesture.view).y
      return true
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
      guard gesture === pan, let configuration, configuration.available else { return false }
      let v = pan.velocity(in: window)
      guard abs(v.y) > abs(v.x) * 1.2 else { return false }
      return v.y < 0 ? configuration.next : configuration.previous
    }

    func gestureRecognizer(
      _ gesture: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      // The page and its scrolling column share a pan at the scroll boundary.
      // Controls should cancel their press once that pan begins.
      guard let scroll = other.view as? UIScrollView else { return false }
      return other === scroll.panGestureRecognizer
    }

    @objc private func track(_ gesture: UIPanGestureRecognizer) {
      // A quick flick can finish in the same event batch that recognizes the pan.
      // Include the movement before recognition in the page-turn distance.
      configuration?.update(gesture, gesture.location(in: gesture.view).y - touchDownY)
    }
  }
}
