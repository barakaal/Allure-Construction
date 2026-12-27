import ARKit
import Flutter
import UIKit

#if canImport(RoomPlan) && !targetEnvironment(simulator)
import RoomPlan
#endif

/// Pont Allure Scan : capacités, puis écran de mesure ARKit ou RoomPlan.
/// Seules des coordonnées reviennent à Flutter, jamais l'image de la caméra.
final class ScanPlugin {
  private let channel: FlutterMethodChannel
  private var busy = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "ca.allureconstruction/scan", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "capabilities":
        result(["support": Self.support, "device": Self.device])
      case "capture":
        self?.capture(call.arguments as? [String: Any] ?? [:], result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static var support: String {
    if roomPlanSupported { return "roomCapture" }
    return ARWorldTrackingConfiguration.isSupported ? "guidedPoints" : "manualOnly"
  }

  private static var roomPlanSupported: Bool {
    #if canImport(RoomPlan) && !targetEnvironment(simulator)
    if #available(iOS 16.0, *) { return RoomCaptureSession.isSupported }
    #endif
    return false
  }

  /// Identifiant matériel (par exemple « iPhone15,2 »), utile aux essais.
  static let device: String = {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { raw in
      String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
  }()

  private func capture(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    guard !busy else {
      result(FlutterError(code: "busy", message: nil, details: nil))
      return
    }
    busy = true
    AVCaptureDevice.requestAccess(for: .video) { granted in
      DispatchQueue.main.async {
        guard granted else {
          self.busy = false
          result(FlutterError(code: "permission_denied", message: nil, details: nil))
          return
        }
        self.present(arguments, result)
      }
    }
  }

  private func present(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    let labels = arguments["labels"] as? [String: String] ?? [:]
    let imperial = arguments["imperial"] as? Bool ?? true
    let finish: (ScanOutcome) -> Void = { outcome in
      self.busy = false
      switch outcome {
      case .cancelled: result(nil)
      case .failed: result(FlutterError(code: "failed", message: nil, details: nil))
      case .measured(let data):
        result(
          data.merging([
            "schema": "allure.capture", "version": 1, "device": Self.device,
          ]) { own, _ in own })
      }
    }
    let controller: UIViewController?
    switch arguments["mode"] as? String {
    case "guidedPoints" where ARWorldTrackingConfiguration.isSupported:
      controller = ArMeasureController(labels: labels, imperial: imperial, finish: finish)
    case "twoPoints" where ARWorldTrackingConfiguration.isSupported:
      controller = ArMeasureController(
        labels: labels, imperial: imperial, twoPoints: true, finish: finish)
    case "roomCapture":
      controller = Self.roomController(labels: labels, finish: finish)
    default:
      controller = nil
    }
    guard let controller, let top = Self.topController else {
      busy = false
      result(FlutterError(code: "unsupported", message: nil, details: nil))
      return
    }
    controller.modalPresentationStyle = .fullScreen
    top.present(controller, animated: true)
  }

  private static func roomController(
    labels: [String: String], finish: @escaping (ScanOutcome) -> Void
  ) -> UIViewController? {
    #if canImport(RoomPlan) && !targetEnvironment(simulator)
    if #available(iOS 16.0, *), RoomCaptureSession.isSupported {
      return RoomScanController(labels: labels, finish: finish)
    }
    #endif
    return nil
  }

  private static var topController: UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var top = scenes.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}

enum ScanOutcome {
  case cancelled
  case failed
  case measured([String: Any])
}

/// Repère du plan : x vers la droite, y opposé à l'axe z du monde AR.
func planPoint(_ p: SIMD3<Float>) -> [Double] { [Double(p.x), -Double(p.z)] }

enum ScanStyle {
  static let panel = UIColor(red: 0x16 / 255, green: 0x28 / 255, blue: 0x3B / 255, alpha: 0.85)
  static let green = UIColor(red: 0x66 / 255, green: 0xE0 / 255, blue: 0x8A / 255, alpha: 1)
  static let amber = UIColor(red: 1, green: 0xB3 / 255, blue: 0x47 / 255, alpha: 1)

  static func label(_ style: UIFont.TextStyle) -> UILabel {
    let l = UILabel()
    l.font = .preferredFont(forTextStyle: style)
    l.adjustsFontForContentSizeCategory = true
    l.textColor = .white
    l.numberOfLines = 0
    return l
  }

  static func button(_ title: String, _ action: @escaping () -> Void) -> UIButton {
    let b = UIButton(type: .system, primaryAction: UIAction(title: title) { _ in action() })
    b.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    b.titleLabel?.adjustsFontForContentSizeCategory = true
    b.titleLabel?.numberOfLines = 2
    b.titleLabel?.textAlignment = .center
    b.setTitleColor(.white, for: .normal)
    b.setTitleColor(UIColor(white: 1, alpha: 0.4), for: .disabled)
    b.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    return b
  }

  /// Panneau collé en haut ou en bas, contenu dans la zone sûre.
  static func addPanel(_ rows: [UIView], to view: UIView, atTop: Bool) {
    let stack = UIStackView(arrangedSubviews: rows)
    stack.axis = .vertical
    stack.spacing = 4
    let panel = UIView()
    panel.backgroundColor = ScanStyle.panel
    panel.addSubview(stack)
    view.addSubview(panel)
    panel.translatesAutoresizingMaskIntoConstraints = false
    stack.translatesAutoresizingMaskIntoConstraints = false
    let safe = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
      atTop
        ? panel.topAnchor.constraint(equalTo: view.topAnchor)
        : panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      stack.topAnchor.constraint(equalTo: atTop ? safe.topAnchor : panel.topAnchor, constant: 8),
      stack.bottomAnchor.constraint(
        equalTo: atTop ? panel.bottomAnchor : safe.bottomAnchor, constant: -8),
    ])
  }

  static func row(_ views: [UIView]) -> UIStackView {
    let r = UIStackView(arrangedSubviews: views)
    r.distribution = .fillEqually
    r.spacing = 8
    return r
  }
}
