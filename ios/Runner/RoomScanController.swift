#if canImport(RoomPlan) && !targetEnvironment(simulator)
import RoomPlan
import UIKit

/// Numérisation RoomPlan (LiDAR). Les murs et ouvertures reconstruits sont
/// transmis tels quels; le moteur Dart forme le contour et le brouillon.
@available(iOS 16.0, *)
final class RoomScanController: UIViewController, RoomCaptureSessionDelegate {
  private let labels: [String: String]
  private var finish: ((ScanOutcome) -> Void)?
  private let captureView = RoomCaptureView(frame: .zero)
  private var done: UIButton!
  private var cancelled = false

  init(labels: [String: String], finish: @escaping (ScanOutcome) -> Void) {
    self.labels = labels
    self.finish = finish
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) non pris en charge") }

  override func viewDidLoad() {
    super.viewDidLoad()
    captureView.frame = view.bounds
    captureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    captureView.captureSession.delegate = self
    view.addSubview(captureView)
    let notice = ScanStyle.label(.caption1)
    notice.text = labels["indicative"]
    done = ScanStyle.button(labels["done"] ?? "OK") { [weak self] in
      self?.done.isEnabled = false
      self?.captureView.captureSession.stop()
    }
    let close = ScanStyle.button(labels["close"] ?? "✕") { [weak self] in
      self?.cancelled = true
      self?.captureView.captureSession.stop()
      self?.end(.cancelled)
    }
    ScanStyle.addPanel([notice, ScanStyle.row([close, done])], to: view, atTop: false)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    UIApplication.shared.isIdleTimerDisabled = true
    captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    UIApplication.shared.isIdleTimerDisabled = false
  }

  func captureSession(
    _ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: (any Error)?
  ) {
    Task { @MainActor in
      guard !self.cancelled else { return }
      guard error == nil,
        let room = try? await RoomBuilder(options: []).capturedRoom(from: data)
      else {
        self.end(.failed)
        return
      }
      self.end(.measured(Self.encode(room)))
    }
  }

  @MainActor
  private func end(_ outcome: ScanOutcome) {
    guard let finish else { return }
    self.finish = nil
    dismiss(animated: true) { finish(outcome) }
  }

  /// Extrémités d'une surface verticale : centre ± demi-largeur sur son axe x.
  private static func ends(_ s: CapturedRoom.Surface) -> [String: Any] {
    let c = s.transform.columns.3, x = s.transform.columns.0
    let center = SIMD3(c.x, c.y, c.z)
    let half = SIMD3(x.x, x.y, x.z) * (s.dimensions.x / 2)
    return [
      "a": planPoint(center - half),
      "b": planPoint(center + half),
      "height": Double(s.dimensions.y),
    ]
  }

  private static func encode(_ room: CapturedRoom) -> [String: Any] {
    // Plancher : bas du mur le plus bas.
    let floor = room.walls.map { $0.transform.columns.3.y - $0.dimensions.y / 2 }.min() ?? 0
    func openings(_ list: [CapturedRoom.Surface], _ kind: String) -> [[String: Any]] {
      list.map { s in
        let bottom = s.transform.columns.3.y - s.dimensions.y / 2
        return ends(s).merging(["kind": kind, "sill": Double(bottom - floor)]) { a, _ in a }
      }
    }
    return [
      "source": "lidar",
      "quality": "normal",
      "walls": room.walls.map(ends),
      "openings": openings(room.doors, "door") + openings(room.windows, "window")
        + openings(room.openings, "passage"),
    ]
  }
}
#endif
