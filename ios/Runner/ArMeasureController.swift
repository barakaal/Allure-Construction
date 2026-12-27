import ARKit
import SceneKit
import UIKit

/// Calculs de visée, sans dépendance à la session AR.
enum ArMath {
  /// Rencontre du rayon avec le plancher prolongé, devant la caméra.
  static func floorPoint(
    origin: SIMD3<Float>, direction: SIMD3<Float>, floorY: Float, reach: Float = 12
  ) -> SIMD3<Float>? {
    let d = simd_normalize(direction)
    guard d.y < -0.05 else { return nil }
    let t = (floorY - origin.y) / d.y
    return t > 0.1 && t < reach ? origin + d * t : nil
  }

  /// Hauteur au-dessus de `base` visée sur sa verticale; nil si le rayon en
  /// passe à plus de `miss` mètre.
  static func height(
    origin: SIMD3<Float>, direction: SIMD3<Float>, above base: SIMD3<Float>, miss: Float = 0.25
  ) -> Float? {
    let d = simd_normalize(direction)
    let horizontal = d.x * d.x + d.z * d.z
    guard horizontal > 0.01 else { return nil }
    let t = ((base.x - origin.x) * d.x + (base.z - origin.z) * d.z) / horizontal
    guard t > 0 else { return nil }
    let p = origin + d * t
    guard hypotf(p.x - base.x, p.z - base.z) <= miss, p.y - base.y > 0.5 else { return nil }
    return p.y - base.y
  }

  /// Niveau du plancher parmi les plans vus (niveau, aire) : le plus étendu
  /// près du plus bas. Un dessus de table est ainsi écarté.
  static func floorLevel(_ levels: [(y: Float, area: Float)], eyeY: Float) -> Float? {
    let seen = levels.filter { $0.area >= 0.3 && eyeY - $0.y > 0.5 }
    guard let lowest = seen.map(\.y).min() else { return nil }
    return seen.filter { $0.y - lowest < 0.12 }.max { $0.area < $1.area }?.y
  }

  /// Coin formé au plancher par les deux murs vus (point, normale) dont la
  /// rencontre est la plus proche de `aim`; nil au-delà de `near` mètre.
  static func wallCorner(
    _ walls: [(point: SIMD3<Float>, normal: SIMD3<Float>)], aim: SIMD3<Float>, near: Float = 0.2
  ) -> SIMD3<Float>? {
    var best: SIMD3<Float>?
    var nearest = near
    for i in walls.indices {
      for j in 0..<i {
        let (p, n) = walls[i], (q, m) = walls[j]
        // Murs presque parallèles : leur rencontre serait mal définie.
        let cross = n.x * m.z - n.z * m.x
        guard abs(cross) >= 0.35 else { continue }
        let a = n.x * p.x + n.z * p.z, b = m.x * q.x + m.z * q.z
        let hit = SIMD3<Float>(
          (a * m.z - b * n.z) / cross, aim.y, (n.x * b - m.x * a) / cross)
        let d = simd_distance(hit, aim)
        if d < nearest {
          nearest = d
          best = hit
        }
      }
    }
    return best
  }

  /// Premier côté de la pièce rencontré par le rayon. Les murs montent à la
  /// verticale des coins relevés, même si l'ouverture visée est vide.
  static func sideHit(
    _ corners: [SIMD3<Float>], origin: SIMD3<Float>, direction: SIMD3<Float>, reach: Float = 12
  ) -> SideHit? {
    let d = simd_normalize(direction)
    var best: SideHit?
    var nearest = reach
    for i in corners.indices {
      let a = corners[i], b = corners[(i + 1) % corners.count]
      let length = hypotf(b.x - a.x, b.z - a.z)
      guard length >= 0.05 else { continue }
      let ux = (b.x - a.x) / length, uz = (b.z - a.z) / length
      let cross = d.x * uz - d.z * ux
      guard abs(cross) >= 0.1 else { continue }
      let t = ((a.x - origin.x) * uz - (a.z - origin.z) * ux) / cross
      guard t > 0.1, t < nearest else { continue }
      let p = origin + d * t
      let along = (p.x - a.x) * ux + (p.z - a.z) * uz
      guard along >= 0, along <= length else { continue }
      nearest = t
      best = SideHit(side: i, along: along, up: p.y - a.y)
    }
    guard let best, best.up > -0.15 else { return nil }
    return best
  }

  /// Point du monde correspondant à un point visé sur le contour.
  static func onSide(_ corners: [SIMD3<Float>], _ hit: SideHit) -> SIMD3<Float> {
    let a = corners[hit.side], b = corners[(hit.side + 1) % corners.count]
    let k = hit.along / hypotf(b.x - a.x, b.z - a.z)
    return SIMD3<Float>(a.x + (b.x - a.x) * k, a.y + hit.up, a.z + (b.z - a.z) * k)
  }

  /// Affichage en direct seulement; le moteur Dart fait ses propres arrondis.
  static func format(_ metres: Float, imperial: Bool) -> String {
    if !imperial {
      return String(format: "%.2f m", locale: .current, Double(metres))
    }
    let halves = Int((abs(Double(metres)) / 0.0127).rounded())
    let rest = halves % 24
    return "\(halves / 24)' \(rest / 2)\(rest % 2 == 1 ? " 1/2" : "")\""
  }
}

/// Point visé sur le côté `side` : distance depuis son premier coin, hauteur.
struct SideHit {
  var side: Int
  var along, up: Float
}

/// Porte ou fenêtre donnée par deux coins opposés, sur un même côté.
struct Hole {
  let window: Bool
  let from, to: SideHit
  var low: Float { window ? max(0, min(from.up, to.up)) : 0 }
  var high: Float { max(from.up, to.up) }
  var valid: Bool {
    from.side == to.side && abs(from.along - to.along) > 0.2 && high - low > 0.2
  }
}

/// Visée stabilisée : médiane des derniers points, seulement s'ils se tiennent.
struct Steady {
  var size = 12
  private var points: [SIMD3<Float>] = []

  init(size: Int = 12) { self.size = size }

  mutating func clear() { points.removeAll() }

  mutating func add(_ p: SIMD3<Float>?) {
    guard let p else { return clear() }
    points.append(p)
    if points.count > size { points.removeFirst() }
  }

  func value(_ tolerance: Float) -> SIMD3<Float>? {
    guard points.count >= size else { return nil }
    func median(_ of: (SIMD3<Float>) -> Float) -> Float {
      let s = points.map(of).sorted()
      return (s[(s.count - 1) / 2] + s[s.count / 2]) / 2
    }
    let m = SIMD3<Float>(median { $0.x }, median { $0.y }, median { $0.z })
    return points.allSatisfy { simd_distance($0, m) <= tolerance } ? m : nil
  }
}

/// Mesure guidée ARKit : coins successifs au plancher, hauteur, retour au
/// premier coin, portes et fenêtres; ou distance entre deux points. Aucune précision n'est annoncée ni garantie.
final class ArMeasureController: UIViewController, ARSessionDelegate {
  private let labels: [String: String]
  private let imperial: Bool
  private let twoPoints: Bool
  private var finish: ((ScanOutcome) -> Void)?

  private let sceneView = ARSCNView()
  private let overlay = MeasureOverlay()
  private let status = ScanStyle.label(.headline)
  private var add: UIButton!, undo: UIButton!, ceiling: UIButton!
  private var loop: UIButton!, done: UIButton!
  private var door: UIButton!, pane: UIButton!, snap: UIButton!

  /// Ancres ARKit : leurs positions suivent les corrections du suivi.
  private var anchors: [ARAnchor] = []
  private var returnAnchor: ARAnchor?
  private var height: Float?
  private var interrupted = false

  private enum Shot { case corner, loop, height, hole }

  /// Ce que vise le réticule dans l'image courante.
  private struct Aim {
    var eye = SIMD3<Float>()
    /// Point visé, avant l'aimant.
    var point: SIMD3<Float>?
    var walls: [(point: SIMD3<Float>, normal: SIMD3<Float>)] = []
    var hit: SideHit?
    var rise: Float?
    var target: SIMD3<Float>? { point.map { ArMath.wallCorner(walls, aim: $0) ?? $0 } }
    /// Le tremblement de la main porte d'autant plus loin que le point l'est.
    func tolerance(_ p: SIMD3<Float>) -> Float { 0.01 + 0.01 * simd_distance(eye, p) }
  }
  private var aim = Aim()
  private var aimed = Steady(), raised = Steady()
  private var wanted: Shot?
  private var wantedAt: TimeInterval = 0
  private var notice = "", noticeUntil: TimeInterval = 0
  private var magnet = true

  /// Ouvertures relevées; `drawing` : celle en cours est une fenêtre ou non.
  private var holes: [Hole] = []
  private var drawing: Bool?
  private var holeFrom: SideHit?

  init(
    labels: [String: String], imperial: Bool, twoPoints: Bool = false,
    finish: @escaping (ScanOutcome) -> Void
  ) {
    self.labels = labels
    self.imperial = imperial
    self.twoPoints = twoPoints
    self.finish = finish
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) non pris en charge") }

  private func label(_ key: String) -> String { labels[key] ?? key }

  override func viewDidLoad() {
    super.viewDidLoad()
    for v in [sceneView, overlay] as [UIView] {
      v.frame = view.bounds
      v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.addSubview(v)
    }
    overlay.isUserInteractionEnabled = false
    overlay.backgroundColor = .clear
    status.accessibilityTraits.insert(.updatesFrequently)
    status.text = label("searching")
    let notice = ScanStyle.label(.caption1)
    notice.text = label("indicative")

    add = ScanStyle.button(label(twoPoints ? "takePoint" : "addCorner")) { [weak self] in
      guard let self else { return }
      self.want(self.drawing == nil ? .corner : .hole)
    }
    undo = ScanStyle.button(label("undo")) { [weak self] in self?.undoLast() }
    ceiling = ScanStyle.button(label("ceiling")) { [weak self] in self?.want(.height) }
    loop = ScanStyle.button(label("closeLoop")) { [weak self] in self?.want(.loop) }
    done = ScanStyle.button(label("done")) { [weak self] in self?.complete() }
    door = ScanStyle.button(label("door")) { [weak self] in self?.startHole(window: false) }
    pane = ScanStyle.button(label("window")) { [weak self] in self?.startHole(window: true) }
    snap = ScanStyle.button("") { [weak self] in
      guard let self else { return }
      self.magnet.toggle()
      self.nameMagnet()
    }
    nameMagnet()
    let close = ScanStyle.button(label("close")) { [weak self] in self?.end(.cancelled) }
    ScanStyle.addPanel([status, notice], to: view, atTop: true)
    ScanStyle.addPanel(
      twoPoints
        ? [add, undo, ScanStyle.row([close, done])]
        : [
          add, ScanStyle.row([undo, ceiling, loop]), ScanStyle.row([door, pane]), snap,
          ScanStyle.row([close, done]),
        ],
      to: view, atTop: false)
    sceneView.session.delegate = self
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    UIApplication.shared.isIdleTimerDisabled = true
    let configuration = ARWorldTrackingConfiguration()
    configuration.planeDetection = [.horizontal, .vertical]
    sceneView.session.run(configuration)
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    UIApplication.shared.isIdleTimerDisabled = false
    sceneView.session.pause()
  }

  // MARK: Session

  func session(_ session: ARSession, didUpdate frame: ARFrame) {
    guard case .normal = frame.camera.trackingState else {
      if !anchors.isEmpty { interrupted = true }
      wanted = nil
      aimed.clear()
      raised.clear()
      status.text = label(reason(frame.camera.trackingState))
      for b in [add, ceiling, loop, done, door, pane] { b?.isEnabled = false }
      overlay.show(points: [], segments: [], aiming: nil)
      return
    }
    // Reprendre les positions corrigées des ancres.
    let current = Dictionary(
      frame.anchors.map { ($0.identifier, $0) }, uniquingKeysWith: { a, _ in a })
    anchors = anchors.map { current[$0.identifier] ?? $0 }
    returnAnchor = returnAnchor.map { current[$0.identifier] ?? $0 }
    look(frame)
    take(at: frame.timestamp)
    render(at: frame.timestamp)
  }

  private func reason(_ state: ARCamera.TrackingState) -> String {
    guard case .limited(let why) = state else { return "searching" }
    switch why {
    case .excessiveMotion: return "tooFast"
    case .insufficientFeatures: return "tooPlain"
    default: return "searching"
    }
  }

  func session(_ session: ARSession, didFailWithError error: Error) { end(.failed) }

  func sessionWasInterrupted(_ session: ARSession) {
    if !anchors.isEmpty { interrupted = true }
  }

  // MARK: Mesure

  private func position(_ a: ARAnchor) -> SIMD3<Float> {
    let t = a.transform.columns.3
    return SIMD3(t.x, t.y, t.z)
  }

  private var center: CGPoint { CGPoint(x: sceneView.bounds.midX, y: sceneView.bounds.midY) }

  private func look(_ frame: ARFrame) {
    var next = Aim()
    let eye = frame.camera.transform.columns.3
    next.eye = SIMD3(eye.x, eye.y, eye.z)
    let corners = anchors.map(position)
    if twoPoints {
      // Première surface vue sous le réticule.
      let query = sceneView.raycastQuery(
        from: center, allowing: .existingPlaneGeometry, alignment: .any)
      let near = sceneView.raycastQuery(from: center, allowing: .estimatedPlane, alignment: .any)
      let hit =
        query.flatMap { sceneView.session.raycast($0).first }
        ?? near.flatMap { sceneView.session.raycast($0).first }
      next.point = hit.map { ray in
        let t = ray.worldTransform.columns.3
        return SIMD3(t.x, t.y, t.z)
      }
    } else if let query = sceneView.raycastQuery(
      from: center, allowing: .estimatedPlane, alignment: .any)
    {
      let origin = query.origin, direction = query.direction
      if drawing != nil {
        next.hit = ArMath.sideHit(corners, origin: origin, direction: direction)
        next.point = next.hit.map { ArMath.onSide(corners, $0) }
      } else {
        let planes = frame.anchors.compactMap { $0 as? ARPlaneAnchor }
        // Le premier coin fixe le niveau : les suivants y restent.
        let floor =
          corners.first?.y
          ?? ArMath.floorLevel(
            planes.filter { $0.alignment == .horizontal }.map {
              (y: Self.middle($0).y, area: Self.area($0))
            }, eyeY: next.eye.y)
        next.point = floor.flatMap {
          ArMath.floorPoint(origin: origin, direction: direction, floorY: $0)
        }
        if magnet, next.point != nil {
          next.walls = planes.filter { $0.alignment == .vertical && Self.area($0) > 0.25 }.map {
            let n = $0.transform.columns.1
            return (point: Self.middle($0), normal: simd_normalize(SIMD3(n.x, 0, n.z)))
          }
        }
        if direction.y > 0, let last = corners.last {
          next.rise = ArMath.height(origin: origin, direction: direction, above: last)
        }
      }
    }
    aim = next
    aimed.add(next.point)
    raised.add(next.rise.map { SIMD3(0, $0, 0) })
  }

  private static func middle(_ p: ARPlaneAnchor) -> SIMD3<Float> {
    let c = p.transform * SIMD4<Float>(p.center, 1)
    return SIMD3(c.x, c.y, c.z)
  }

  private static func area(_ p: ARPlaneAnchor) -> Float {
    if #available(iOS 16.0, *) { return p.planeExtent.width * p.planeExtent.height }
    return p.extent.x * p.extent.z
  }

  private func anchor(_ p: SIMD3<Float>) -> ARAnchor {
    var t = matrix_identity_float4x4
    t.columns.3 = SIMD4(p, 1)
    let a = ARAnchor(name: "coin", transform: t)
    sceneView.session.add(anchor: a)
    return a
  }

  private func say(_ key: String) {
    notice = label(key)
    noticeUntil = ProcessInfo.processInfo.systemUptime + 3
  }

  private func want(_ shot: Shot) {
    noticeUntil = 0
    wanted = shot
    wantedAt = ProcessInfo.processInfo.systemUptime
  }

  /// Prend la mesure demandée dès que la visée se tient, sinon dit pourquoi.
  private func take(at now: TimeInterval) {
    guard let shot = wanted else { return }
    let taken: Bool?
    if shot == .height {
      guard aim.rise != nil, let base = anchors.last.map(position) else {
        wanted = nil
        return say("aimCeiling")
      }
      let value = raised.value(aim.tolerance(base))
      if let value { height = value.y }
      taken = value == nil ? nil : true
    } else {
      guard let point = aim.point else {
        wanted = nil
        return say(twoPoints ? "aimPoint" : shot == .hole ? "aimWall" : "aimFloor")
      }
      taken = aimed.value(aim.tolerance(point)).map { p in
        shot == .hole
          ? hole(at: p) : corner(shot, at: ArMath.wallCorner(aim.walls, aim: p) ?? p)
      }
    }
    guard let taken else {
      if now - wantedAt > 3 {
        wanted = nil
        say("unstable")
      }
      return
    }
    wanted = nil
    if taken { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
  }

  private func corner(_ shot: Shot, at p: SIMD3<Float>) -> Bool {
    if returnAnchor != nil || (twoPoints && anchors.count >= 2) { return false }
    if shot == .loop {
      guard anchors.count >= 3 else { return false }
      returnAnchor = anchor(p)
      return true
    }
    if anchors.contains(where: { simd_distance(position($0), p) < 0.08 }) {
      say("tooClose")
      return false
    }
    anchors.append(anchor(p))
    return true
  }

  /// Seulement une fois le contour refermé : ses côtés ne bougent plus.
  private func startHole(window: Bool) {
    guard returnAnchor != nil else { return say("closeFirst") }
    wanted = nil
    holeFrom = nil
    aimed.clear()
    drawing = drawing == window ? nil : window
  }

  /// Coin bas de l'ouverture, puis coin haut opposé.
  private func hole(at p: SIMD3<Float>) -> Bool {
    guard let window = drawing,
      let hit = ArMath.sideHit(
        anchors.map(position), origin: aim.eye, direction: p - aim.eye)
    else { return false }
    aimed.clear()
    guard let from = holeFrom else {
      holeFrom = hit
      return true
    }
    let made = Hole(window: window, from: from, to: hit)
    guard made.valid else {
      say("badOpening")
      return false
    }
    holes.append(made)
    holeFrom = nil
    drawing = nil
    return true
  }

  private func nameMagnet() {
    snap.setTitle((magnet ? "✓ " : "") + label("magnet"), for: .normal)
    snap.accessibilityTraits = magnet ? [.button, .selected] : .button
  }

  private func undoLast() {
    wanted = nil
    if holeFrom != nil {
      holeFrom = nil
      return
    }
    if drawing != nil {
      drawing = nil
      return
    }
    if holes.popLast() != nil { return }
    if let back = returnAnchor {
      sceneView.session.remove(anchor: back)
      returnAnchor = nil
    } else if let last = anchors.popLast() {
      sceneView.session.remove(anchor: last)
      if anchors.isEmpty {
        height = nil
        interrupted = false
      }
    }
  }

  private func complete() {
    guard anchors.count >= (twoPoints ? 2 : 3) else { return }
    let corners = anchors.map(position)
    var data: [String: Any] = [
      "source": "ar",
      "quality": interrupted ? "limited" : "normal",
      "corners": anchors.map { planPoint(position($0)) },
    ]
    if let back = returnAnchor { data["returnPoint"] = planPoint(position(back)) }
    if let height { data["height"] = Double(height) }
    if twoPoints { data["distance"] = Double(simd_distance(corners[0], corners[1])) }
    data["openings"] = holes.map { h -> [String: Any] in
      [
        "kind": h.window ? "window" : "door",
        "a": planPoint(ArMath.onSide(corners, h.from)),
        "b": planPoint(ArMath.onSide(corners, h.to)),
        "sill": Double(h.low), "height": Double(h.high - h.low),
      ]
    }
    end(.measured(data))
  }

  private func end(_ outcome: ScanOutcome) {
    guard let finish else { return }
    self.finish = nil
    dismiss(animated: true) { finish(outcome) }
  }

  // MARK: Affichage

  private func project(_ p: SIMD3<Float>) -> CGPoint? {
    let s = sceneView.projectPoint(SCNVector3(p.x, p.y, p.z))
    // Au-delà de 1, le point est derrière la caméra ou hors du volume visible.
    return s.z > 0 && s.z < 1 ? CGPoint(x: CGFloat(s.x), y: CGFloat(s.y)) : nil
  }

  private typealias Line = (CGPoint?, CGPoint?, String)

  private func outline(_ h: Hole, _ corners: [SIMD3<Float>]) -> [Line] {
    func at(_ s: SideHit, _ up: Float) -> CGPoint? {
      project(ArMath.onSide(corners, SideHit(side: s.side, along: s.along, up: up)))
    }
    let a = at(h.from, h.low), b = at(h.to, h.low), c = at(h.to, h.high), d = at(h.from, h.high)
    let width = ArMath.format(abs(h.to.along - h.from.along), imperial: imperial)
    let tall = ArMath.format(h.high - h.low, imperial: imperial)
    return [(a, b, width), (b, c, tall), (c, d, ""), (d, a, "")]
  }

  private func hint(_ count: Int, at now: TimeInterval) -> String {
    if now < noticeUntil { return notice }
    if wanted != nil { return label("holdStill") }
    if drawing != nil {
      return label(aim.hit == nil ? "aimWall" : holeFrom == nil ? "openingLow" : "openingHigh")
    }
    if twoPoints {
      if count >= 2 { return label("done") }
      return label(aim.point == nil ? "aimPoint" : count == 0 ? "firstPoint" : "secondPoint")
    }
    if count == 0 { return label(aim.point == nil ? "scanFloor" : "aimFloor") }
    if count < 3 { return label("aimNext") }
    if returnAnchor == nil { return label("closure") }
    if height == nil { return label(aim.rise == nil ? "aimCeiling" : "ceilingReady") }
    return label(holes.isEmpty ? "addOpenings" : "done")
  }

  private func render(at now: TimeInterval) {
    let points = anchors.map(position)
    let back = returnAnchor.map(position)
    let full = twoPoints && points.count >= 2
    let live = back == nil && drawing == nil && !full ? aim.target : nil
    let path = points + [back ?? live].compactMap { $0 }
    var lines: [Line] = zip(path, path.dropFirst()).map { a, b in
      (project(a), project(b), ArMath.format(simd_distance(a, b), imperial: imperial))
    }
    if let rise = aim.rise, let base = points.last, height == nil {
      lines.append(
        (
          project(base), project(base + SIMD3(0, rise, 0)),
          ArMath.format(rise, imperial: imperial)
        ))
    }
    for h in holes { lines += outline(h, points) }
    if let from = holeFrom, let to = aim.hit, to.side == from.side, let drawing {
      lines += outline(Hole(window: drawing, from: from, to: to), points)
    }
    let steady = aim.point.map { aimed.value(aim.tolerance($0)) != nil } ?? false
    overlay.show(
      points: points.map(project), segments: lines,
      aiming: live != nil || aim.hit != nil, steady: steady)
    let measured =
      height.map { "\n" + label("height") + ArMath.format($0, imperial: imperial) } ?? ""
    let text = hint(points.count, at: now) + measured
    if status.text != text { status.text = text }
    let name = label(twoPoints || drawing != nil ? "takePoint" : "addCorner")
    if add.title(for: .normal) != name { add.setTitle(name, for: .normal) }
    add.isEnabled = live != nil || aim.hit != nil
    undo.isEnabled = !points.isEmpty
    ceiling.isEnabled = !points.isEmpty && drawing == nil
    loop.isEnabled = live != nil && points.count >= 3
    door.isEnabled = back != nil && drawing != true
    pane.isEnabled = back != nil && drawing != false
    done.isEnabled = points.count >= (twoPoints ? 2 : 3) && drawing == nil
  }
}

/// Points, segments cotés et réticule, dessinés par-dessus la caméra.
private final class MeasureOverlay: UIView {
  private var points: [CGPoint?] = []
  private var segments: [(CGPoint?, CGPoint?, String)] = []
  private var aiming: Bool?
  /// La main se tient : la mesure peut être prise tout de suite.
  private var steady = false

  func show(
    points: [CGPoint?], segments: [(CGPoint?, CGPoint?, String)], aiming: Bool?,
    steady: Bool = false
  ) {
    self.steady = steady
    self.points = points
    self.segments = segments
    self.aiming = aiming
    setNeedsDisplay()
  }

  private func write(_ text: String, at p: CGPoint) {
    let shadow = NSShadow()
    shadow.shadowColor = UIColor.black
    shadow.shadowBlurRadius = 4
    let string = NSAttributedString(
      string: text,
      attributes: [
        .font: UIFont.preferredFont(forTextStyle: .headline),
        .foregroundColor: UIColor.white,
        .shadow: shadow,
      ])
    let size = string.size()
    string.draw(at: CGPoint(x: p.x - size.width / 2, y: p.y - size.height - 10))
  }

  override func draw(_ rect: CGRect) {
    ScanStyle.amber.setStroke()
    UIColor.white.setFill()
    for case (let a?, let b?, let text) in segments {
      let path = UIBezierPath()
      path.move(to: a)
      path.addLine(to: b)
      path.lineWidth = 4
      path.stroke()
      write(text, at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
    }
    for (i, p) in points.enumerated() {
      guard let p else { continue }
      UIBezierPath(ovalIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)).fill()
      write("\(i + 1)", at: p)
    }
    guard let aiming else { return }
    (steady ? ScanStyle.green : ScanStyle.amber).withAlphaComponent(aiming ? 1 : 0.35).setStroke()
    let ring = UIBezierPath(
      ovalIn: CGRect(x: bounds.midX - 16, y: bounds.midY - 16, width: 32, height: 32))
    ring.lineWidth = 3
    ring.stroke()
    UIBezierPath(ovalIn: CGRect(x: bounds.midX - 2, y: bounds.midY - 2, width: 4, height: 4))
      .fill()
  }
}
