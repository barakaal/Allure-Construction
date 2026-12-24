import 'package:flutter/services.dart';

/// Capacités de relevé annoncées par l'appareil à l'exécution.
enum ScanSupport {
  /// Aucun suivi AR : relevé manuel seulement.
  manualOnly,

  /// Points et coins guidés (ARCore ou ARKit).
  guidedPoints,

  /// Reconstruction de pièce (RoomPlan, appareil LiDAR compatible).
  roomCapture,
}

class ScanCapabilities {
  const ScanCapabilities(this.support, {this.device = '', this.depth = false});
  final ScanSupport support;
  final String device;
  final bool depth;
}

/// Pont vers les adaptateurs natifs. En leur absence, l'application se replie
/// sur le relevé manuel sans erreur.
class ScanBridge {
  const ScanBridge([this.channel = const MethodChannel(channelName)]);
  static const channelName = 'ca.allureconstruction/scan';
  final MethodChannel channel;

  Future<ScanCapabilities> capabilities() async {
    try {
      final m = await channel.invokeMapMethod<String, Object?>('capabilities');
      return ScanCapabilities(
        ScanSupport.values.asNameMap()[m?['support']] ?? ScanSupport.manualOnly,
        device: m?['device'] as String? ?? '',
        depth: m?['depth'] as bool? ?? false,
      );
    } on MissingPluginException {
      return const ScanCapabilities(ScanSupport.manualOnly);
    } on PlatformException {
      return const ScanCapabilities(ScanSupport.manualOnly);
    }
  }
}
