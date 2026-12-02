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
  let phonoGrid: Int
  let speakerLeftFrame, speakerRightFrame: StageRect
  let speakerLeftCone, speakerRightCone: StagePlane
  let tv, vinyl, slot: StagePlane
  let equipmentFrame, emitterFrame: StageRect
  let playerLED: CGPoint
  let trayTravel: [CGPoint]
}

private struct StageArt {
  let map: StageMap
  let interior, upperEdge, lowerEdge, leftEdge, rightEdge: Image
  let television, disc, tray: Image
  let phonoPoses: [Image]

  struct Monitor: Identifiable {
    let id: String
    let image: Image
    let frame: StageRect
    let cone: StagePlane
  }
  let monitors: [Monitor]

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
          let lower = cg.cropping(to: CGRect(x: 0, y: cg.height-1, width: cg.width, height: 1)),
          let leftWall = cg.cropping(to: CGRect(x: 0, y: 0, width: 1, height: cg.height)),
          let rightWall = cg.cropping(to: CGRect(x: cg.width-1, y: 0, width: 1, height: cg.height)),
          let television = image("television"),
          let atlas = bitmap("phono")?.cgImage, geometry.phonoGrid > 0,
          atlas.width.isMultiple(of: geometry.phonoGrid), atlas.height.isMultiple(of: geometry.phonoGrid),
          let disc = image("disc"), let tray = image("tray"),
          let left = image("speakerLeft"), let right = image("speakerRight") else { return nil }
    let grid = geometry.phonoGrid
    let w = atlas.width / grid, h = atlas.height / grid
    phonoPoses = (0..<grid*grid).compactMap { index in
      let tile = CGRect(x: index % grid * w, y: index / grid * h, width: w, height: h)
      return atlas.cropping(to: tile).map { Image(decorative: $0, scale: 1) }
    }
    guard phonoPoses.count == grid*grid else { return nil }
    monitors = [
      Monitor(id: "Left", image: left, frame: geometry.speakerLeftFrame, cone: geometry.speakerLeftCone),
      Monitor(id: "Right", image: right, frame: geometry.speakerRightFrame, cone: geometry.speakerRightCone)
    ]
    self.map = geometry
    self.interior = Image(uiImage: interior)
    upperEdge = Image(decorative: upper, scale: 1)
    lowerEdge = Image(decorative: lower, scale: 1)
    leftEdge = Image(decorative: leftWall, scale: 1)
    rightEdge = Image(decorative: rightWall, scale: 1)
    self.television = television
    self.disc = disc
    self.tray = tray
  }
}

private struct StageCamera {
  let frame: CGRect

  init(size: CGSize, map: StageMap, hasTV: Bool, hasPlayers: Bool, hasPair: Bool) {
    let subjectWidth: CGFloat = hasPair ? 1.08 : hasPlayers ? 0.73 : 0.52
    let cy: CGFloat = hasPair ? (hasTV ? 0.53 : 0.62) : (hasTV ? 0.48 : 0.57)
    // Retain the intended composition and fit the TV bezel and speaker feet in shallow tabletop poses.
    let subjectHeight = max(hasTV || hasPair ? 0.79 : 0.55,
                            hasTV ? 2 * (cy - map.televisionFrame.rect.minY + 0.02) : 0,
                            hasPair ? 2 * (max(map.speakerLeftFrame.rect.maxY, map.speakerRightFrame.rect.maxY) - cy + 0.02) : 0)
    let ideal = max(size.width, size.height * 1.6) * (hasPlayers || hasPair ? 1 : 1.3)
    let width = min(ideal, size.width / subjectWidth, size.height * 1.6 / subjectHeight)
    let height = width / 1.6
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

/// Blender exports separate bounds for the solid device and its shadow on the cabinet.
private struct ShelfDevice {
  struct Frames: Decodable {
    let body, image: StageRect
  }
  let frames: Frames
  let image: Image

  private static let catalog: [String: Frames] = {
    guard let url = Bundle.main.url(forResource: "frames", withExtension: "json", subdirectory: "Studio/devices"),
          let data = try? Data(contentsOf: url),
          let frames = try? JSONDecoder().decode([String: Frames].self, from: data) else { return [:] }
    return frames
  }()

  init?(_ label: String?, in slot: StageRect) {
    guard let label, let key = HardwareArt.asset(label), let frames = Self.catalog[key],
          slot.rect.contains(CGPoint(x: frames.body.rect.midX, y: frames.body.rect.midY)),
          let sprite = UIImage(named: "Studio/devices/" + key + ".webp") else { return nil }
    self.frames = frames
    image = Image(uiImage: sprite)
  }
}

/// Accumulate playback time across pauses and trips to the background.
private struct PlaybackClock {
  var elapsed: Double = 0
  var started: Date?
  func time(at date: Date) -> Double {
    elapsed + (started.map { max(0, date.timeIntervalSince($0)) } ?? 0)
  }
  mutating func run(_ enabled: Bool, at date: Date) {
    elapsed = time(at: date)
    started = enabled ? date : nil
  }
}

private struct TurntableDeck: View, Animatable {
  let poses: [Image]
  var cue: Double
  var animatableData: Double {
    get { cue }
    set { cue = newValue }
  }

  var body: some View {
    let index = Int((min(1, max(0, cue)) * Double(poses.count - 1)).rounded())
    poses[index].resizable().interpolation(.high)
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
  @State private var platter = PlaybackClock()
  @State private var television = PlaybackClock()
  @State private var recent = false

  private var activeSource: RoomSource { RoomSource(receiver.sources.first { $0.id == receiver.lastSource }) }
  private var powered: Bool { receiver.online && !receiver.listening.standby }
  private var playing: Bool { powered && !receiver.listening.paused }
  private var sounding: Bool { playing && !receiver.listening.muted }
  private var canAnimate: Bool { !reduceMotion && scene == .active }
  private var spinning: Bool { activeSource == .turntable && playing && canAnimate }
  private var broadcasting: Bool { activeSource == .television && playing && canAnimate }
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
        let camera = StageCamera(size: area.size, map: art.map, hasTV: input(.television) != nil,
                                 hasPlayers: [.television,.turntable,.disc].contains { input($0) != nil }, hasPair: speakers.enabled)
        let label = receiver.device.handset == nil ? HardwareArt.label(for: receiver.device) : nil
        let cutout = ShelfDevice(label, in: art.map.equipmentFrame)
        let blaster = ShelfDevice(blasterName, in: art.map.emitterFrame)
        let product = bodyFrame(cutout, slot: art.map.equipmentFrame, camera: camera)
        let emitter = bodyFrame(blaster, slot: art.map.emitterFrame, camera: camera)
        let shelfItems = [input(.turntable) == nil ? nil : camera.rect(art.map.phonoFrame),
                          product, blasterName == nil ? nil : emitter,
                          input(.disc) == nil ? nil : camera.rect(art.map.discFrame)].compactMap { $0 }
        ZStack(alignment: .topLeading) {
          Canvas { ctx, size in
            let interior = camera.rect(art.map.interiorFrame)
            // In tall book poses, keep both speakers visible and continue the wall and floor to the edges.
            if interior.minY > 0 {
              ctx.draw(art.upperEdge, in: CGRect(x: interior.minX, y: 0, width: interior.width, height: interior.minY+1))
            }
            if interior.minX > 0 {
              ctx.draw(art.leftEdge, in: CGRect(x: 0, y: interior.minY, width: interior.minX+1, height: interior.height))
              ctx.draw(art.rightEdge, in: CGRect(x: interior.maxX-1, y: interior.minY, width: size.width-interior.maxX+1, height: interior.height))
            }
            ctx.draw(art.interior, in: interior)
            let floorY = interior.maxY
            if floorY < size.height {
              ctx.draw(art.lowerEdge, in: CGRect(x: interior.minX, y: floorY, width: interior.width, height: size.height-floorY))
            }
            if let cutout { ctx.draw(cutout.image, in: camera.rect(cutout.frames.image)) }
            if let blaster { ctx.draw(blaster.image, in: camera.rect(blaster.frames.image)) }
            if input(.television) != nil { layer(art.television, rect: camera.rect(art.map.televisionFrame), in: ctx) }
            if input(.disc) != nil { layer(art.disc, rect: camera.rect(art.map.discFrame), in: ctx) }
            if speakers.enabled {
              for monitor in art.monitors { drawMonitor(monitor, camera: camera, in: ctx) }
            }
          }.accessibilityHidden(true)
          if input(.turntable) != nil {
            let deck = camera.rect(art.map.phonoFrame)
            let onRecord = powered && activeSource == .turntable
            TurntableDeck(poses: art.phonoPoses, cue: onRecord ? 1 : 0)
              .id(canAnimate)
              .animation(canAnimate ? .linear(duration: 1.4) : nil, value: onRecord)
              .frame(width: deck.width, height: deck.height)
              .shadow(color: .black.opacity(0.21), radius: min(3, deck.width*0.018), x: 1, y: 2)
              .position(x: deck.midX, y: deck.midY).accessibilityHidden(true).allowsHitTesting(false)
          }
          if cutout == nil {
            nameplate(equipmentName, symbol: "hifispeaker", in: product)
          }
          if let blasterName, blaster == nil {
            nameplate(blasterName, symbol: "dot.radiowaves.left.and.right", in: emitter)
          }
          TimelineView(.animation(minimumInterval: 1/30.0,
                                  paused: !canAnimate || (!sounding && !spinning && !broadcasting && !recent))) { tick in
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
                broadcast(in: screen, phase: television.time(at: date), track: activity.track)
              }
              if powered && activeSource == .turntable {
                var face = ctx
                face.concatenate(camera.transform(art.map.vinyl))
                vinyl(in: face, angle: platter.time(at: date) * 2 * .pi * (33 + 1.0/3) / 60)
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
          hotspot(product, viewport: area.size, neighbors: shelfItems, label: equipmentName + ", equipment settings",
                  id: "room-equipment", active: true, action: equipmentAction)
          if let blasterName {
            hotspot(emitter, viewport: area.size, neighbors: shelfItems, label: blasterName + ", connection settings",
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
              hotspot(camera.rect(rect), viewport: area.size, neighbors: part == .television ? [] : shelfItems,
                      label: "Switch to " + item.name, id: "room-input-" + item.id,
                      active: enabled, action: { select(item) })
            }
          }
        }.clipped()
      } else {
        ModelPortrait(label: HardwareArt.label(for: receiver.device)).padding()
      }
    }
    .onChange(of: spinning, initial: true) { _, value in platter.run(value, at: .now) }
    .onChange(of: broadcasting, initial: true) { _, value in television.run(value, at: .now) }
    .task(id: lastCue) {
      let remaining = 1.55 - Date.now.timeIntervalSince(lastCue)
      recent = remaining > 0
      if remaining > 0 {
        try? await Task.sleep(for: .seconds(remaining))
        if !Task.isCancelled { recent = false }
      }
    }
  }

  private func nameplate(_ name: String, symbol: String, in rect: CGRect) -> some View {
    ViewThatFits {
      Text(name).font(RemoteType.label(12).weight(.semibold)).fixedSize()
      Image(systemName: symbol).resizable().scaledToFit().frame(maxWidth: 18, maxHeight: 16)
    }
    .padding(2).frame(width: rect.width, height: rect.height)
    .background(Palette.panel, in: RoundedRectangle(cornerRadius: 4))
    .position(x: rect.midX, y: rect.midY).accessibilityHidden(true)
  }

  private func bodyFrame(_ device: ShelfDevice?, slot: StageRect, camera: StageCamera) -> CGRect {
    if let device { return camera.rect(device.frames.body) }
    let bounds = camera.rect(slot)
    let height = min(28, bounds.height)
    return CGRect(x: bounds.minX, y: bounds.maxY-height, width: bounds.width, height: height)
  }

  private func layer(_ image: Image, rect: CGRect, in context: GraphicsContext) {
    var ctx = context
    ctx.addFilter(.shadow(color: .black.opacity(0.21), radius: min(3, rect.width*0.018), x: 1, y: 2))
    ctx.draw(image, in: rect)
  }

  @ViewBuilder private func hotspot(_ rect: CGRect, viewport: CGSize, neighbors: [CGRect] = [],
                                     label: String, id: String,
                                     active: Bool, action: @escaping () -> Void) -> some View {
    // Share the gap between neighbors when expanding small pieces of equipment for touch.
    let left = neighbors.filter { $0.maxX <= rect.minX }.map { ($0.maxX + rect.minX)/2 }.max() ?? 0
    let right = neighbors.filter { $0.minX >= rect.maxX }.map { ($0.minX + rect.maxX)/2 }.min() ?? viewport.width
    let bounds = CGRect(x: max(0, left), y: 0, width: max(0, min(right, viewport.width) - max(0, left)), height: viewport.height)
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
    ctx.fill(screen, with: .linearGradient(Gradient(colors: [dusk, peach]), startPoint: .zero, endPoint: CGPoint(x: 0.12,y: 0.78)))
    let time = phase + Double(track) * 3.7
    let sunX = 0.63 + 0.10*sin(time*0.09)
    ctx.fill(Path(ellipseIn: CGRect(x: sunX,y: 0.22,width: 0.115,height: 0.204)), with: .color(.init(red: 1,green: 0.88,blue: 0.63)))
    for i in 0..<4 {
      let x = 1.13 - (time * 0.026 + Double(i)*0.39 + 0.3).truncatingRemainder(dividingBy: 1.56)
      let y = [0.18, 0.32, 0.12, 0.26][i]
      var cloud = Path()
      cloud.move(to: CGPoint(x: x,y: y))
      cloud.addQuadCurve(to: CGPoint(x: x+0.20,y: y-0.012), control: CGPoint(x: x+0.13,y: y-0.045))
      cloud.addQuadCurve(to: CGPoint(x: x,y: y), control: CGPoint(x: x+0.08,y: y+0.021))
      ctx.fill(cloud, with: .color(.white.opacity(0.37)))
    }
    // The horizon drifts slowly while nearby terrain crosses the frame.
    for (index, color) in [Color(red: 0.37,green: 0.43,blue: 0.48), Color(red: 0.20,green: 0.34,blue: 0.35),
                            Color(red: 0.12,green: 0.22,blue: 0.25)].enumerated() {
      let depth = Double(index)
      let offset = time * [0.018, 0.048, 0.105][index]
      var ridge = Path()
      ridge.move(to: CGPoint(x: 0,y: 1))
      for i in 0...56 {
        let x = Double(i)/56
        let land = x + offset
        let y = 0.57 + depth*0.146 + 0.076*sin(land*5 + depth*2)
                + 0.037*sin(land*13 + depth) + 0.014*cos(land*24)
        ridge.addLine(to: CGPoint(x: x,y: y))
      }
      ridge.addLine(to: CGPoint(x: 1,y: 1))
      ridge.closeSubpath()
      ctx.fill(ridge, with: .color(color))
    }
    let flockX = (time*0.095 + 0.26).truncatingRemainder(dividingBy: 1.48) - 0.19
    var birds = Path()
    for i in 0..<3 {
      let x = flockX - Double(i)*0.044
      let y = 0.29 + Double(i%2)*0.048 + 0.032*sin(time*0.65 + Double(i)*0.3)
      let wing = 0.014 + 0.014*sin(time*4.8 - Double(i))
      birds.move(to: CGPoint(x: x-0.014,y: y-wing))
      birds.addQuadCurve(to: CGPoint(x: x,y: y), control: CGPoint(x: x-0.005,y: y-wing))
      birds.addQuadCurve(to: CGPoint(x: x+0.014,y: y-wing), control: CGPoint(x: x+0.005,y: y-wing))
    }
    ctx.stroke(birds, with: .color(dusk), style: StrokeStyle(lineWidth: 0.006, lineCap: .round))
  }

  func vinyl(in context: GraphicsContext, angle: Double) {
    var ctx = context
    ctx.rotate(by: .radians(angle))
    for flip in [1.0, -1.0] {
      var light = Path()
      light.move(to: CGPoint(x: flip*0.34,y: 0))
      // Keep the glint inside the lead-in groove occupied by the stylus.
      light.addLine(to: CGPoint(x: flip*0.70,y: 0))
      light.addQuadCurve(to: CGPoint(x: flip*0.67,y: flip*0.16), control: CGPoint(x: flip*0.71,y: flip*0.09))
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
