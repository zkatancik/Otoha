import SwiftUI

private enum RoomSource: CaseIterable {
  case television, turntable, disc, radio, wireless, other

  init(_ input: ReceiverInput?) {
    let words = [input?.id, input?.name].compactMap { $0?.lowercased() }
    if words.contains(where: { $0.contains("phono") || $0.contains("turntable") }) { self = .turntable }
    else if words.contains(where: { $0 == "tv" || $0.hasPrefix("tv ") || $0.contains("television") || $0 == "cable" }) { self = .television }
    else if words.contains(where: { ["cd", "disc", "cd player"].contains($0) }) { self = .disc }
    else if words.contains(where: { ["fm", "am", "tuner"].contains($0) || $0.contains("radio") }) { self = .radio }
    else if words.contains(where: { ["bluetooth", "network", "airplay", "spotify", "wifi"].contains($0) }) { self = .wireless }
    else { self = .other }
  }
}

/// Camera-space coordinates exported alongside the Blender layers, in fractions of the reference frame.
private struct StageRect: Decodable {
  let rect: CGRect
  init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    rect = try CGRect(x: c.decode(CGFloat.self), y: c.decode(CGFloat.self),
                      width: c.decode(CGFloat.self), height: c.decode(CGFloat.self))
  }
}

private struct StagePlane: Decodable {
  let origin, right, down: CGPoint
  init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    origin = try c.decode(CGPoint.self)
    right = try c.decode(CGPoint.self)
    down = try c.decode(CGPoint.self)
  }
}

private struct StageMap: Decodable {
  let interiorFrame, televisionFrame, phonoFrame, discFrame, trayFrame: StageRect
  let speakerLeftFrame, speakerRightFrame: StageRect
  let speakerLeftCone, speakerRightCone: StagePlane
  let tv, vinyl, slot: StagePlane
  let equipment, emitter, playerLED: CGPoint
  let trayTravel: [CGPoint]
}

private struct StageArt {
  let map: StageMap
  let interior, upperEdge, lowerEdge, television, phono, disc, tray: Image

  struct Monitor: Identifiable {
    let id: String
    let image: Image
    let frame: StageRect
    let cone: StagePlane
  }
  let monitors: [Monitor]

  // The bottom of the overscan extends beyond the modeled floor at the far left.
  static let floorEdge: CGFloat = 0.89
  static let shared = StageArt()

  private init?() {
    func bitmap(_ name: String) -> UIImage? {
      guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "Studio"),
            let art = UIImage(contentsOfFile: url.path) else { return nil }
      return art
    }
    func image(_ name: String) -> Image? { bitmap(name).map { Image(uiImage: $0) } }
    guard let url = Bundle.main.url(forResource: "stage", withExtension: "json", subdirectory: "Studio"),
          let geometry = try? JSONDecoder().decode(StageMap.self, from: Data(contentsOf: url)),
          geometry.trayTravel.count == 2, let interior = bitmap("interior"), let cg = interior.cgImage,
          let upper = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: 1)),
          let lower = cg.cropping(to: CGRect(x: 0, y: Int(CGFloat(cg.height) * Self.floorEdge), width: cg.width, height: 1)),
          let television = image("television"),
          let phono = image("phono"), let disc = image("disc"), let tray = image("tray"),
          let left = image("speakerLeft"), let right = image("speakerRight") else { return nil }
    monitors = [
      Monitor(id: "Left", image: left, frame: geometry.speakerLeftFrame, cone: geometry.speakerLeftCone),
      Monitor(id: "Right", image: right, frame: geometry.speakerRightFrame, cone: geometry.speakerRightCone)
    ]
    self.map = geometry
    self.interior = Image(uiImage: interior)
    upperEdge = Image(decorative: upper, scale: 1)
    lowerEdge = Image(decorative: lower, scale: 1)
    self.television = television
    self.phono = phono
    self.disc = disc
    self.tray = tray
  }
}

private struct StageCamera {
  let frame: CGRect

  init(size: CGSize, hasTV: Bool, hasPlayers: Bool, hasPair: Bool) {
    let subjectWidth: CGFloat = hasPair ? 0.84 : hasPlayers ? 0.73 : 0.52
    let subjectHeight: CGFloat = hasTV || hasPair ? 0.79 : 0.55
    let ideal = max(size.width, size.height * 1.6) * (hasPlayers || hasPair ? 1 : 1.3)
    let width = max(size.width / 1.64,
                    min(ideal, size.width / subjectWidth, size.height * 1.6 / subjectHeight))
    let height = width / 1.6
    let cy: CGFloat = hasPair ? (hasTV ? 0.53 : 0.62) : (hasTV ? 0.48 : 0.57)
    frame = CGRect(x: (size.width - width) / 2, y: size.height / 2 - height * cy, width: width, height: height)
  }

  func point(_ p: CGPoint) -> CGPoint {
    CGPoint(x: frame.minX + p.x * frame.width, y: frame.minY + p.y * frame.height)
  }
  func rect(_ r: StageRect) -> CGRect {
    CGRect(origin: point(r.rect.origin), size: CGSize(width: frame.width * r.rect.width, height: frame.height * r.rect.height))
  }
  func transform(_ p: StagePlane) -> CGAffineTransform {
    let a = point(p.origin), b = point(p.right), c = point(p.down)
    return CGAffineTransform(a: b.x-a.x, b: b.y-a.y, c: c.x-a.x, d: c.y-a.y, tx: a.x, ty: a.y)
  }
}

/// Ground the visible silhouette on the shelf, regardless of the padding used in its catalog portrait.
private enum ProductCutout {
  static let cache = NSCache<NSString, UIImage>()

  static func image(for label: String) -> UIImage? {
    guard let key = HardwareArt.asset(label) else { return nil }
    if let cached = cache.object(forKey: key as NSString) { return cached }
    guard let original = HardwareArt.portrait(label), let cg = original.cgImage else { return nil }
    let w = 96, h = max(1, Int((96 * Double(cg.height) / Double(cg.width)).rounded()))
    var pixels = [UInt8](repeating: 0, count: w*h*4)
    let cropped: UIImage = pixels.withUnsafeMutableBytes { buffer in
      guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return original }
      ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
      var left = w, right = -1, top = h, bottom = -1
      for y in 0..<h {
        for x in 0..<w where buffer[(y*w+x)*4+3] > 15 {
          left = min(left,x); right = max(right,x); top = min(top,y); bottom = max(bottom,y)
        }
      }
      guard right >= left else { return original }
      let sx = CGFloat(cg.width)/CGFloat(w), sy = CGFloat(cg.height)/CGFloat(h)
      let bounds = CGRect(x: CGFloat(left-1)*sx, y: CGFloat(top-1)*sy,
                          width: CGFloat(right-left+3)*sx, height: CGFloat(bottom-top+3)*sy)
        .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      return cg.cropping(to: bounds.integral).map { UIImage(cgImage: $0) } ?? original
    }
    cache.setObject(cropped, forKey: key as NSString)
    return cropped
  }
}

private struct PlatterClock {
  var radians: Double = 0
  var started: Date?
  func angle(at date: Date) -> Double {
    radians + (started.map { max(0, date.timeIntervalSince($0)) * 2 * .pi * (33 + 1.0/3) / 60 } ?? 0)
  }
  mutating func run(_ enabled: Bool, at date: Date) {
    radians = angle(at: date).truncatingRemainder(dividingBy: 2 * .pi)
    started = enabled ? date : nil
  }
}

struct ListeningRoom: View {
  let receiver: Receiver
  let equipmentName: String
  let speakers: SpeakerPair
  let enabled: Bool
  let select: (ReceiverInput) -> Void
  let equipmentAction: () -> Void
  let speakersAction: () -> Void
  @Environment(\.scenePhase) private var scene
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var platter = PlatterClock()
  @State private var recent = false

  private var activeSource: RoomSource { RoomSource(receiver.sources.first { $0.id == receiver.lastSource }) }
  private var powered: Bool { receiver.online && !receiver.listening.standby }
  private var playing: Bool { powered && !receiver.listening.paused }
  private var sounding: Bool { playing && !receiver.listening.muted }
  private var spinning: Bool { activeSource == .turntable && playing && !reduceMotion && scene == .active }
  private var lastCue: Date { receiver.listening.commandChanged }
  private var blasterName: String? { receiver.device.handset?.blaster.label ?? receiver.emitterLabel }
  private func input(_ part: RoomSource) -> ReceiverInput? {
    guard !receiver.speaker else { return nil }
    if part == .television, let tv = receiver.sources.first(where: { $0.id.lowercased() == "tv" }) { return tv }
    return receiver.sources.first { RoomSource($0) == part }
  }

  var body: some View {
    GeometryReader { area in
      if let art = StageArt.shared {
        let camera = StageCamera(size: area.size, hasTV: input(.television) != nil,
                                 hasPlayers: [.television,.turntable,.disc].contains { input($0) != nil }, hasPair: speakers.enabled)
        let cutout = receiver.device.handset == nil ? ProductCutout.image(for: HardwareArt.label(for: receiver.device)) : nil
        let product = productFrame(cutout, at: camera.point(art.map.equipment), width: camera.frame.width * 0.18,
                                   height: camera.frame.height * 0.245)
        let blaster = blasterName.flatMap(ProductCutout.image)
        let emitter = productFrame(blaster, at: camera.point(art.map.emitter), width: camera.frame.width * 0.052,
                                   height: camera.frame.height * 0.067)
        ZStack(alignment: .topLeading) {
          Canvas { ctx, size in
            let interior = camera.rect(art.map.interiorFrame)
            // In tall book poses, keep both speakers visible and continue the wall and floor to the edges.
            if interior.minY > 0 {
              ctx.draw(art.upperEdge, in: CGRect(x: interior.minX, y: 0, width: interior.width, height: interior.minY+1))
            }
            ctx.draw(art.interior, in: interior)
            let floorY = interior.minY + interior.height * StageArt.floorEdge
            if floorY < size.height {
              ctx.draw(art.lowerEdge, in: CGRect(x: interior.minX, y: floorY, width: interior.width, height: size.height-floorY))
            }
            if input(.television) != nil { layer(art.television, rect: camera.rect(art.map.televisionFrame), in: ctx) }
            if input(.turntable) != nil { layer(art.phono, rect: camera.rect(art.map.phonoFrame), in: ctx) }
            if input(.disc) != nil { layer(art.disc, rect: camera.rect(art.map.discFrame), in: ctx) }
            if let cutout { layer(Image(uiImage: cutout), rect: product, in: ctx) }
            if let blaster { layer(Image(uiImage: blaster), rect: emitter, in: ctx) }
            if speakers.enabled {
              for monitor in art.monitors { drawMonitor(monitor, camera: camera, in: ctx) }
            }
          }.accessibilityHidden(true)
          if cutout == nil {
            nameplate(equipmentName, at: product, width: max(70, product.width))
          }
          if let blasterName, blaster == nil {
            nameplate(blasterName, at: emitter, width: max(64, camera.frame.width * 0.12))
          }
          TimelineView(.animation(minimumInterval: 1/30.0,
                                  paused: scene != .active || reduceMotion || (!sounding && !spinning && !(activeSource == .television && playing) && !recent))) { tick in
            Canvas { ctx, _ in
              let date = tick.date
              let activity = receiver.listening
              let phase = reduceMotion ? 0 : date.timeIntervalSinceReferenceDate
              if activity.standby {
                ctx.fill(Path(CGRect(origin: .zero, size: area.size)), with: .color(.black.opacity(0.15)))
              }
              if recent {
                let age = date.timeIntervalSince(activity.commandChanged)
                if age >= 0 && age < 0.65 {
                  let intensity = reduceMotion ? 1 : pow(1 - age / 0.65, 2)
                  var light = ctx
                  let led = CGPoint(x: product.minX + product.width * 0.18, y: product.maxY - product.height * 0.24)
                  let lamp = Path(ellipseIn: CGRect(x: led.x-2.5, y: led.y-1.5, width: 5, height: 3))
                  light.addFilter(.shadow(color: .orange.opacity(intensity), radius: 4))
                  light.fill(lamp, with: .color(Palette.apricot.opacity(intensity)))
                }
              }
              if powered && activeSource == .television {
                var screen = ctx
                screen.concatenate(camera.transform(art.map.tv))
                broadcast(in: screen, phase: playing ? phase : 0, track: activity.track)
              }
              if powered && activeSource == .turntable {
                var face = ctx
                face.concatenate(camera.transform(art.map.vinyl))
                vinyl(in: face, angle: platter.angle(at: date))
              }
              if powered && activeSource == .disc {
                let age = max(0, date.timeIntervalSince(activity.inputChanged))
                if !reduceMotion && age < 1.32 { discTray(in: ctx, art: art, camera: camera, age: age) }
                let p = camera.point(art.map.playerLED)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x-2, y: p.y-1, width: 4, height: 2)), with: .color(Palette.phosphor))
              }
              if powered {
                let drivers = speakers.enabled ? art.monitors.map { camera.point($0.cone.origin) } : []
                if speakers.enabled && sounding && !reduceMotion {
                  for monitor in art.monitors { animateCone(monitor, camera: camera, phase: phase, in: ctx) }
                }
                sound(in: ctx, product: product, drivers: drivers, date: date, phase: phase, activity: activity)
              }
            }
          }.accessibilityHidden(true).allowsHitTesting(false)
          hotspot(product, viewport: area.size, label: equipmentName + ", equipment settings",
                  id: "room-equipment", active: true, action: equipmentAction)
          if let blasterName {
            hotspot(emitter, viewport: area.size, label: blasterName + ", connection settings",
                    id: "room-emitter", active: true, action: equipmentAction)
          }
          if speakers.enabled {
            ForEach(art.monitors) { monitor in
              let bounds = camera.rect(monitor.frame)
              let speaker = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height * 0.5)
              let label = speakers.model.isEmpty ? "speaker" : speakers.model
              hotspot(speaker, viewport: area.size, label: monitor.id + " " + label + ", speaker settings",
                      id: "room-speaker-" + monitor.id, active: true, action: speakersAction)
            }
          }
          ForEach([RoomSource.television, .turntable, .disc], id: \.self) { part in
            if let item = input(part) {
              let rect = part == .television ? art.map.televisionFrame : part == .disc ? art.map.discFrame : art.map.phonoFrame
              hotspot(camera.rect(rect), viewport: area.size, label: "Switch to " + item.name, id: "room-input-" + item.id,
                      active: enabled, action: { select(item) })
            }
          }
        }.clipped()
      } else {
        ModelPortrait(label: HardwareArt.label(for: receiver.device)).padding()
      }
    }
    .onChange(of: spinning, initial: true) { _, value in platter.run(value, at: .now) }
    .task(id: lastCue) {
      let remaining = 1.55 - Date.now.timeIntervalSince(lastCue)
      recent = remaining > 0
      if remaining > 0 {
        try? await Task.sleep(for: .seconds(remaining))
        if !Task.isCancelled { recent = false }
      }
    }
  }

  private func nameplate(_ name: String, at rect: CGRect, width: CGFloat) -> some View {
    Text(name).font(RemoteType.label(12).weight(.semibold))
      .multilineTextAlignment(.center).lineLimit(2)
      .padding(5).background(Palette.panel, in: RoundedRectangle(cornerRadius: 4))
      .frame(width: width).position(x: rect.midX, y: rect.maxY-12).accessibilityHidden(true)
  }

  private func productFrame(_ image: UIImage?, at point: CGPoint, width: CGFloat, height: CGFloat) -> CGRect {
    let aspect = image.map { $0.size.width / max(1, $0.size.height) } ?? 2.5
    let w = min(width, height * aspect), h = w / aspect
    return CGRect(x: point.x-w/2, y: point.y-h, width: w, height: h)
  }

  private func layer(_ image: Image, rect: CGRect, in context: GraphicsContext) {
    var ctx = context
    ctx.addFilter(.shadow(color: .black.opacity(0.21), radius: min(3, rect.width*0.018), x: 1, y: 2))
    ctx.draw(image, in: rect)
  }

  @ViewBuilder private func hotspot(_ rect: CGRect, viewport: CGSize, label: String, id: String,
                                     active: Bool, action: @escaping () -> Void) -> some View {
    let bounds = CGRect(origin: .zero, size: viewport)
    let safe = rect.insetBy(dx: min(0,(rect.width-44)/2), dy: min(0,(rect.height-44)/2)).intersection(bounds)
    if !safe.isNull && safe.width > 0 && safe.height > 0 {
      Button(action: action) { Color.clear.frame(width: safe.width, height: safe.height).contentShape(Rectangle()) }
        .buttonStyle(.plain).position(x: safe.midX, y: safe.midY).disabled(!active)
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }
  }
}

private extension ListeningRoom {
  func drawMonitor(_ monitor: StageArt.Monitor, camera: StageCamera, in context: GraphicsContext) {
    let rect = camera.rect(monitor.frame)
    let shadow = CGRect(x: rect.midX - rect.width*0.43, y: rect.maxY-rect.width*0.17,
                        width: rect.width*0.92, height: rect.width*0.15)
    var floor = context
    floor.addFilter(.blur(radius: max(1, rect.width*0.035)))
    floor.fill(Path(ellipseIn: shadow), with: .color(.black.opacity(0.29)))
    context.draw(monitor.image, in: rect)
  }

  func animateCone(_ monitor: StageArt.Monitor, camera: StageCamera, phase: Double, in context: GraphicsContext) {
    let projection = camera.transform(monitor.cone)
    let face = CGRect(x: -1, y: -1, width: 2, height: 2)
    let beat = (1 + cos(phase*5.4)) * 0.5
    var diaphragm = context
    diaphragm.clip(to: Path(ellipseIn: face).applying(projection))
    let center = camera.point(monitor.cone.origin)
    let excursion = 1 + 0.065 * beat
    diaphragm.translateBy(x: center.x, y: center.y)
    diaphragm.scaleBy(x: excursion, y: excursion)
    diaphragm.translateBy(x: -center.x, y: -center.y)
    diaphragm.draw(monitor.image, in: camera.rect(monitor.frame))

    var wave = context
    wave.concatenate(projection)
    let t = (phase*0.86).truncatingRemainder(dividingBy: 1)
    let radius = 1.04 + 0.55*t
    wave.stroke(Path(ellipseIn: CGRect(x: -radius,y: -radius,width: 2*radius,height: 2*radius)),
                with: .color(.white.opacity(0.35*sin(.pi*t))), lineWidth: 0.047)
  }

  func broadcast(in context: GraphicsContext, phase: Double, track: Int) {
    var ctx = context
    let screen = Path(roundedRect: CGRect(x: 0,y: 0,width: 1,height: 1),cornerRadius: 0.009)
    ctx.clip(to: screen)
    let peach = Color(red: 0.98, green: 0.65, blue: 0.43)
    let dusk = Color(red: 0.25, green: 0.36, blue: 0.47)
    ctx.fill(screen, with: .linearGradient(Gradient(colors: [dusk, peach]), startPoint: .zero, endPoint: CGPoint(x: 0.35,y: 1)))
    let sunX = 0.66 + 0.035*sin(phase*0.23) - Double(track%3)*0.07
    ctx.fill(Path(ellipseIn: CGRect(x: sunX,y: 0.20,width: 0.12,height: 0.21)), with: .color(.init(red: 1,green: 0.88,blue: 0.63)))
    for (index, color) in [Color(red: 0.37,green: 0.43,blue: 0.48), Color(red: 0.20,green: 0.34,blue: 0.35),
                            Color(red: 0.12,green: 0.22,blue: 0.25)].enumerated() {
      var ridge = Path()
      ridge.move(to: CGPoint(x: -0.05,y: 1.02))
      for i in 0...48 {
        let x = Double(i)/45 - 0.025
        let y = 0.57 + Double(index)*0.13 + 0.07*sin(x*6 + Double(index)*2 + sin(phase*0.12)*0.24)
                 + 0.045*sin(x*11 + Double(index))
        ridge.addLine(to: CGPoint(x: x,y: y))
      }
      ridge.addLine(to: CGPoint(x: 1.04,y: 1.02)); ridge.closeSubpath()
      ctx.fill(ridge, with: .color(color))
    }
  }

  func vinyl(in context: GraphicsContext, angle: Double) {
    var ctx = context
    ctx.rotate(by: .radians(angle))
    for flip in [1.0, -1.0] {
      var light = Path()
      light.move(to: CGPoint(x: flip*0.34,y: 0))
      light.addLine(to: CGPoint(x: flip*0.95,y: 0))
      light.addQuadCurve(to: CGPoint(x: flip*0.91,y: flip*0.22), control: CGPoint(x: flip*0.96,y: flip*0.12))
      light.closeSubpath()
      ctx.fill(light, with: .color(.white.opacity(0.15)))
    }
    ctx.fill(Path(ellipseIn: CGRect(x: 0.12,y: -0.06,width: 0.12,height: 0.09)), with: .color(.white.opacity(0.85)))
  }

  func discTray(in context: GraphicsContext, art: StageArt, camera: StageCamera, age: Double) {
    let t = age < 0.32 ? age/0.32 : min(1, max(0, 1-(age-0.53)/0.79))
    let open = t*t*(3-2*t)
    guard open > 0.003 else { return }
    let a = camera.point(art.map.trayTravel[0]), b = camera.point(art.map.trayTravel[1])
    let aperture = camera.point(art.map.slot.origin), end = camera.point(art.map.slot.right)
    let slope = (end.y-aperture.y)/(end.x-aperture.x)
    let w = camera.frame.width
    var mask = Path()
    mask.move(to: CGPoint(x: aperture.x-w, y: aperture.y-w*slope))
    mask.addLine(to: CGPoint(x: end.x+w,y: end.y+w*slope))
    mask.addLine(to: CGPoint(x: end.x+w,y: end.y+w)); mask.addLine(to: CGPoint(x: aperture.x-w,y: aperture.y+w))
    mask.closeSubpath()
    var ctx = context
    ctx.clip(to: mask)
    ctx.draw(art.tray, in: camera.rect(art.map.trayFrame).offsetBy(dx: (b.x-a.x)*(1-open), dy: (b.y-a.y)*(1-open)))
  }

  func sound(in context: GraphicsContext, product: CGRect, drivers: [CGPoint], date: Date, phase: Double, activity: ListeningActivity) {
    let unit = min(30, max(11,product.width*0.18))
    if drivers.isEmpty && sounding && !reduceMotion {
      let cycle = (phase*0.75).truncatingRemainder(dividingBy: 1)
      for side: CGFloat in [-1,1] {
        let edge = side < 0 ? product.minX : product.maxX
        var wave = Path()
        let x = edge + side*unit*(0.12+cycle*0.55), y = product.midY
        wave.move(to: CGPoint(x: x,y: y-unit*(0.18+cycle*0.2)))
        wave.addQuadCurve(to: CGPoint(x: x,y: y+unit*(0.18+cycle*0.2)), control: CGPoint(x: x+side*unit*0.36,y: y))
        context.stroke(wave, with: .color(.white.opacity(sin(cycle * .pi)*0.75)), style: StrokeStyle(lineWidth: 1.5,lineCap: .round))
      }
    }
    if recent {
      for cue in activity.notes {
        let elapsed = date.timeIntervalSince(cue.date)
        guard elapsed >= 0, elapsed < 1.5 else { continue }
        let t = reduceMotion ? 0.44 : elapsed/1.5
        let ease = 1-pow(1-t,2)
        let side: CGFloat = cue.louder ? 1 : -1
        var ctx = context
        ctx.opacity = reduceMotion ? 1 : min(1,t*12,(1-t)*4)
        let source = (cue.louder ? drivers.last : drivers.first) ??
          CGPoint(x: product.midX + side*product.width*0.3, y: product.minY)
        ctx.translateBy(x: source.x + side*unit*0.65*sin(t * .pi),
                        y: source.y - unit*(0.18+2.1*ease))
        ctx.rotate(by: .degrees(side*(8+9*sin(t * .pi))))
        let size = unit*(cue.louder ? 0.60+0.65*ease : 1.17-0.63*ease)
        ctx.scaleBy(x: size, y: size)
        let ink = Color(red: 0.27,green: 0.13,blue: 0.10)
        ctx.fill(Path(ellipseIn: CGRect(x: -0.23,y: 0,width: 0.52,height: 0.39)), with: .color(ink))
        var stem = Path()
        stem.move(to: CGPoint(x: 0.22,y: 0.19)); stem.addLine(to: CGPoint(x: 0.22,y: -0.53))
        stem.addQuadCurve(to: CGPoint(x: 0.57,y: -0.20), control: CGPoint(x: 0.28,y: -0.33))
        ctx.stroke(stem, with: .color(ink), style: StrokeStyle(lineWidth: 0.10,lineCap: .round,lineJoin: .round))
        for x in [-0.09,0.08] {
          ctx.fill(Path(ellipseIn: CGRect(x: x,y: 0.12,width: 0.058,height: 0.078)), with: .color(.white))
        }
      }
    }
  }
}
