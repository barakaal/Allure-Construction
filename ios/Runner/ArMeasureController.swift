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

/// Mesure guidée ARKit : coins successifs au plancher, hauteur et retour au
/// premier coin. Aucune précision n'est annoncée ni garantie.
final class ArMeasureController: UIViewController, ARSessionDelegate {
  private let labels: [String: String]
  private let imperial: Bool
  private var finish: ((ScanOutcome) -> Void)?

  private let sceneView = ARSCNView()
  private let overlay = MeasureOverlay()
  private let status = ScanStyle.label(.headline)
  private var add: UIButton!, undo: UIButton!, ceiling: UIButton!
  private var loop: UIButton!, done: UIButton!

  /// Ancres ARKit : leurs positions suivent les corrections du suivi.
  private var anchors: [ARAnchor] = []
  private var returnAnchor: ARAnchor?
  private var height: Float?
  private var interrupted = false

  init(
    labels: [String: String], imperial: Bool, finish: @escaping (ScanOutcome) -> Void
  ) {
    self.labels = labels
    self.imperial = imperial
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

    add = ScanStyle.button(label("addCorner")) { [weak self] in self?.addCorner() }
    undo = ScanStyle.button(label("undo")) { [weak self] in self?.undoLast() }
    ceiling = ScanStyle.button(label("ceiling")) { [weak self] in self?.measureHeight() }
    loop = ScanStyle.button(label("closeLoop")) { [weak self] in self?.closeLoop() }
    done = ScanStyle.button(label("done")) { [weak self] in self?.complete() }
    let close = ScanStyle.button(label("close")) { [weak self] in self?.end(.cancelled) }
    ScanStyle.addPanel([status, notice], to: view, atTop: true)
    ScanStyle.addPanel(
      [add, ScanStyle.row([undo, ceiling, loop]), ScanStyle.row([close, done])],
      to: view, atTop: false)
    sceneView.session.delegate = self
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    UIApplication.shared.isIdleTimerDisabled = true
    let configuration = ARWorldTrackingConfiguration()
    configuration.planeDetection = [.horizontal]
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
      status.text = label("searching")
      for b in [add, ceiling, loop, done] { b?.isEnabled = false }
      overlay.show(points: [], segments: [], aiming: nil)
      return
    }
    // Reprendre les positions corrigées des ancres.
    let current = Dictionary(
      frame.anchors.map { ($0.identifier, $0) }, uniquingKeysWith: { a, _ in a })
    anchors = anchors.map { current[$0.identifier] ?? $0 }
    returnAnchor = returnAnchor.map { current[$0.identifier] ?? $0 }
    render()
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

  private var query: ARRaycastQuery? {
    sceneView.raycastQuery(from: center, allowing: .existingPlaneGeometry, alignment: .horizontal)
  }

  /// Point visé au plancher. Le premier coin exige un plan horizontal détecté;
  /// les suivants utilisent ce même niveau, même derrière un meuble bas.
  private func target() -> SIMD3<Float>? {
    guard let query else { return nil }
    if let first = anchors.first {
      return ArMath.floorPoint(
        origin: query.origin, direction: query.direction, floorY: position(first).y)
    }
    guard let hit = sceneView.session.raycast(query).first, query.direction.y < 0 else {
      return nil
    }
    let t = hit.worldTransform.columns.3
    return SIMD3(t.x, t.y, t.z)
  }

  private func anchor(_ p: SIMD3<Float>) -> ARAnchor {
    var t = matrix_identity_float4x4
    t.columns.3 = SIMD4(p, 1)
    let a = ARAnchor(name: "coin", transform: t)
    sceneView.session.add(anchor: a)
    return a
  }

  private func addCorner() {
    guard returnAnchor == nil, let p = target() else { return }
    anchors.append(anchor(p))
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
  }

  private func closeLoop() {
    guard anchors.count >= 3, let p = target() else { return }
    if let old = returnAnchor { sceneView.session.remove(anchor: old) }
    returnAnchor = anchor(p)
  }

  private func measureHeight() {
    guard let last = anchors.last, let query else { return }
    if let h = ArMath.height(
      origin: query.origin, direction: query.direction, above: position(last))
    {
      height = h
    }
  }

  private func undoLast() {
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
    guard anchors.count >= 3 else { return }
    var data: [String: Any] = [
      "source": "ar",
      "quality": interrupted ? "limited" : "normal",
      "corners": anchors.map { planPoint(position($0)) },
    ]
    if let back = returnAnchor { data["returnPoint"] = planPoint(position(back)) }
    if let height { data["height"] = Double(height) }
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

  private func render() {
    let points = anchors.map(position)
    let back = returnAnchor.map(position)
    let aim = back == nil ? target() : nil
    let path = points + [back ?? aim].compactMap { $0 }
    overlay.show(
      points: points.map(project),
      segments: zip(path, path.dropFirst()).map { a, b in
        (project(a), project(b), ArMath.format(simd_distance(a, b), imperial: imperial))
      },
      aiming: aim != nil)
    let hint: String
    if points.isEmpty {
      hint = label("aimFloor")
    } else if points.count < 3 {
      hint = label("aimNext")
    } else if back == nil {
      hint = label("closure")
    } else if height == nil {
      hint = label("aimCeiling")
    } else {
      hint = label("done")
    }
    let measured =
      height.map { "\n" + label("height") + ArMath.format($0, imperial: imperial) } ?? ""
    if status.text != hint + measured { status.text = hint + measured }
    add.isEnabled = aim != nil
    undo.isEnabled = !points.isEmpty
    ceiling.isEnabled = !points.isEmpty
    loop.isEnabled = aim != nil && points.count >= 3
    done.isEnabled = points.count >= 3
  }
}

/// Points, segments cotés et réticule, dessinés par-dessus la caméra.
private final class MeasureOverlay: UIView {
  private var points: [CGPoint?] = []
  private var segments: [(CGPoint?, CGPoint?, String)] = []
  private var aiming: Bool?

  func show(points: [CGPoint?], segments: [(CGPoint?, CGPoint?, String)], aiming: Bool?) {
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
    ScanStyle.amber.withAlphaComponent(aiming ? 1 : 0.35).setStroke()
    let ring = UIBezierPath(
      ovalIn: CGRect(x: bounds.midX - 16, y: bounds.midY - 16, width: 32, height: 32))
    ring.lineWidth = 3
    ring.stroke()
    UIBezierPath(ovalIn: CGRect(x: bounds.midX - 2, y: bounds.midY - 2, width: 4, height: 4))
      .fill()
  }
}
