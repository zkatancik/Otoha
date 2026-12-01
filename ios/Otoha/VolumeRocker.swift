import SwiftUI
import UIKit

struct VolumeConsole<Keys: View>: View {
  let editLayout: (() -> Void)?
  let requested: Int?
  let enabled: Bool
  let seek: ((Int) -> Void)?
  let apply: (() -> Void)?
  let step: @MainActor (Bool) async -> Bool
  @ViewBuilder let keys: () -> Keys
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var pull: CGFloat = 0

  var body: some View {
    VStack(spacing: 4) {
      GeometryReader { area in
        HStack(spacing: 12) {
          let label = VStack(alignment: .leading, spacing: 8) {
            Text("Volume").font(RemoteType.display(35, relativeTo: .title))
              .lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            keys()
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          if let editLayout {
            label.highPriorityGesture(LongPressGesture(minimumDuration: 0.46).onEnded { _ in editLayout() })
          } else { label }
          ZStack {
            RockerPaddle(pull: pull)
            RockerInput(enabled: enabled, requested: requested, step: step) { value in
              if value == 0 && !reduceMotion {
                withAnimation(.spring(duration: 0.23, bounce: 0.11)) { pull = 0 }
              } else { pull = value }
            }
          }
          .frame(width: min(116, area.size.height * 0.85, area.size.width * 0.43))
          .opacity(enabled ? 1 : 0.48)
          .widgetRegion(.rocker)
        }
      }
      if let requested, let seek, let apply {
        HStack(spacing: 14) {
          Slider(value: Binding(get: { Double(requested) }, set: { seek(Int($0.rounded())) }), in: 0...100, step: 1)
            .tint(Palette.signal).accessibilityLabel("Requested speaker level")
            .accessibilityValue("\(requested) percent").accessibilityIdentifier("speakerLevel")
          Button(action: apply) {
            Text("Set \(requested)%")
              .font(RemoteType.label(15, relativeTo: .subheadline).weight(.semibold)).fixedSize()
              .padding(.horizontal, 12).padding(.vertical, 5)
          }.buttonStyle(PanelKeyStyle(ink: Palette.signal))
        }.disabled(!enabled).widgetRegion(.speakerLevel)
      }
    }
    .padding(.horizontal, 18).padding(.vertical, 8)
    .foregroundStyle(Palette.faceInk)
    .background {
      let plate = RoundedRectangle(cornerRadius: 12, style: .continuous)
      plate.fill(Palette.panel).overlay { plate.strokeBorder(Palette.faceLine) }
    }
  }
}

private enum PaddleGeometry {
  static func gripHeight(_ height: CGFloat) -> CGFloat { min(39, max(24, height * 0.23)) }
  static func travel(_ height: CGFloat) -> CGFloat {
    max(3, (height - gripHeight(height)) / 2 - 30)
  }
}

/// A spring-centered grip on a short throw. The center index always denotes neutral.
struct RockerPaddle: View {
  var pull: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { area in
      let height = area.size.height
      let width = area.size.width
      let gripWidth = width * 0.67
      let travel = PaddleGeometry.travel(height)
      ZStack {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.face)
        Canvas { context, size in
          for position in -3...3 {
            let center = position == 0
            let y = size.height / 2 + CGFloat(position) * travel / 3
            let onScale = position != 0 && abs(CGFloat(position) + pull * 3) < 0.5
            let length: CGFloat = center || onScale ? 8 : 4
            for side in [-1, 1] {
              let x = size.width / 2 + CGFloat(side) * (gripWidth / 2 + 3)
              var tick = Path()
              tick.move(to: CGPoint(x: x, y: y))
              tick.addLine(to: CGPoint(x: x + CGFloat(side) * length, y: y))
              context.stroke(tick, with: .color(onScale ? Palette.signal : Palette.faceSecondary),
                             lineWidth: center || onScale ? 2 : 1)
            }
          }
        }
        Capsule().fill(Palette.faceKey)
          .frame(width: 9, height: max(12, height - 52))
        VStack {
          endMark("plus", active: pull > 0.06)
          Spacer(minLength: 0)
          endMark("minus", active: pull < -0.06)
        }.padding(.vertical, 4)
        RoundedRectangle(cornerRadius: 5, style: .continuous)
          .fill(Palette.signal)
          .overlay {
            VStack(spacing: 3) {
              ForEach(0..<3) { _ in
                Capsule().fill(Palette.face).frame(width: gripWidth * 0.42, height: 1.5)
              }
            }
          }
          .frame(width: gripWidth, height: PaddleGeometry.gripHeight(height))
          .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(pull) * 8), axis: (x: 1, y: 0, z: 0))
          .offset(y: -pull * travel)
      }
    }.accessibilityHidden(true)
  }

  private func endMark(_ symbol: String, active: Bool) -> some View {
    Image(systemName: symbol).font(.system(size: 18, weight: active ? .bold : .medium))
      .foregroundStyle(active ? Palette.signal : Palette.faceInk)
      .frame(width: 42, height: 24)
  }
}

private struct RockerInput: UIViewRepresentable {
  let enabled: Bool
  let requested: Int?
  let step: @MainActor (Bool) async -> Bool
  let moved: (CGFloat) -> Void

  func makeUIView(context: Context) -> RockerSurface { RockerSurface() }
  func updateUIView(_ view: RockerSurface, context: Context) {
    view.step = step
    view.moved = moved
    view.accessibilityValue = requested.map { "\($0) percent requested" }
    view.accessibilityHint = requested == nil ? "Swipe up or down for one step." : "Swipe up or down to choose a level, then activate Set."
    if view.isEnabled != enabled { view.isEnabled = enabled }
  }

  static func dismantleUIView(_ view: RockerSurface, coordinator: ()) {
    view.moved = nil
    view.isEnabled = false
  }
}

@MainActor final class RockerSurface: UIControl {
  var step: (@MainActor (Bool) async -> Bool)?
  var moved: ((CGFloat) -> Void)?
  private var origin: CGPoint?
  private var dragged = false
  private var held = false
  private var pull: CGFloat = 0
  private var direction = 0
  private var firstRepeat = false
  private var revision = 0
  private var inFlight = false
  private var pendingTaps: [Bool] = []
  private var timer: Task<Void, Never>?
  private let selectionFeedback = UISelectionFeedbackGenerator()

  init() {
    super.init(frame: .zero)
    isExclusiveTouch = true
    isAccessibilityElement = true
    accessibilityLabel = "Volume rocker"
    accessibilityIdentifier = "volumeRocker"
    accessibilityTraits = .adjustable
  }
  required init?(coder: NSCoder) { fatalError("Programmatic control") }

  override var isEnabled: Bool {
    didSet {
      accessibilityTraits = isEnabled ? [.adjustable] : [.adjustable, .notEnabled]
      if !isEnabled { cancelAll() }
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { cancelAll() }
  }

  private func tapDirection(at y: CGFloat) -> Int {
    let distance = bounds.midY - y
    return abs(distance) <= PaddleGeometry.gripHeight(bounds.height) / 2 ? 0 : distance > 0 ? 1 : -1
  }

  private func show(_ value: CGFloat) {
    guard pull != value else { return }
    pull = value
    moved?(value)
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard isEnabled else { return false }
    let point = touch.location(in: self)
    origin = point
    selectionFeedback.prepare()
    held = false
    dragged = false
    let side = tapDirection(at: point.y)
    if side != 0 {
      show(CGFloat(side) * 0.24)
      schedule(after: .milliseconds(400)) { control in
        control.held = true
        control.show(CGFloat(side))
        control.steer(side)
      }
    }
    return true
  }

  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard let origin, isEnabled else { return false }
    let point = touch.location(in: self)
    let dx = abs(point.x - origin.x)
    let dy = abs(point.y - origin.y)
    if point.x < -10 || point.x > bounds.width + 10 || (!dragged && dx > 10 && dx > dy) {
      releaseTouch()
      return false
    }
    guard dragged || dy >= 7 else { return true }
    if !dragged {
      dragged = true
      if !held { timer?.cancel() }
    }
    let beganOnGrip = tapDirection(at: origin.y) == 0
    let distance = (beganOnGrip ? origin.y : bounds.midY) - point.y
    let throwLength = max(20, PaddleGeometry.travel(bounds.height))
    let value = min(1, max(-1, distance / throwLength))
    show(value)
    let threshold: CGFloat = direction != 0 && CGFloat(direction) * distance > 0 ? 4 : 7
    let next = abs(distance) < threshold ? 0 : distance > 0 ? 1 : -1
    if next == 0 && direction != 0 { selectionFeedback.selectionChanged() }
    steer(next)
    return true
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    let point = touch?.location(in: self)
    let start = origin
    let tapped = !dragged && !held
    releaseTouch()
    if tapped, let start, let point, bounds.contains(point) {
      let side = tapDirection(at: start.y)
      if side != 0 && side == tapDirection(at: point.y) { tap(louder: side > 0) }
    }
  }

  override func cancelTracking(with event: UIEvent?) { releaseTouch() }

  private func releaseTouch() {
    origin = nil
    timer?.cancel()
    timer = nil
    steer(0)
    show(0)
  }

  private func cancelAll() {
    pendingTaps.removeAll()
    releaseTouch()
  }

  private func steer(_ next: Int) {
    guard next != direction else { return }
    revision += 1
    direction = next
    firstRepeat = next != 0
    timer?.cancel()
    if next != 0 {
      pendingTaps.removeAll()
      sendNext()
    }
  }

  private func schedule(after delay: Duration, _ action: @escaping (RockerSurface) -> Void) {
    timer?.cancel()
    timer = Task { [weak self] in
      do { try await Task.sleep(for: delay) } catch { return }
      guard let self, self.isEnabled, self.origin != nil else { return }
      action(self)
    }
  }

  private func tap(louder: Bool) {
    guard isEnabled, window != nil else { return }
    pendingTaps.append(louder)
    sendNext()
  }

  // Only taps queue. Repeats sample the live gesture after the previous command completes.
  private func sendNext() {
    guard isEnabled, window != nil, !inFlight, let step else { return }
    let repeating = direction != 0
    guard repeating || !pendingTaps.isEmpty else { return }
    let louder = repeating ? direction > 0 : pendingTaps.removeFirst()
    let token = revision
    inFlight = true
    Task { [weak self] in
      guard let self else { return }
      let valid = self.isEnabled && self.window != nil && (!repeating || token == self.revision)
      let success = valid ? await step(louder) : false
      self.inFlight = false
      guard self.isEnabled, self.window != nil else { return }
      if success { self.selectionFeedback.selectionChanged() }
      if token != self.revision {
        self.sendNext()
      } else if !success {
        self.cancelAll()
      } else if self.direction != 0 {
        // Give a short nudge time to end before starting the faster held cadence.
        let interval = self.firstRepeat ? 0.40 : 0.46 - 0.27 * Double(abs(self.pull))
        self.firstRepeat = false
        self.schedule(after: .seconds(interval)) { $0.sendNext() }
      } else {
        self.sendNext()
      }
    }
  }

  override func accessibilityIncrement() { tap(louder: true) }
  override func accessibilityDecrement() { tap(louder: false) }
}
