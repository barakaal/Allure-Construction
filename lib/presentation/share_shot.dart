import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../export/project_export.dart';
import 'format.dart';

/// Partage l'image de la zone [shot].
Future<void> shareShot(
  BuildContext context,
  WidgetRef ref,
  GlobalKey shot,
  String name,
) async {
  final l = context.l, messenger = ScaffoldMessenger.of(context);
  final gateway = ref.read(fileGatewayProvider);
  await WidgetsBinding.instance.endOfFrame;
  final box = shot.currentContext?.findRenderObject();
  ByteData? png;
  if (box is RenderRepaintBoundary) {
    final image = await box.toImage(pixelRatio: 3);
    png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
  }
  if (png == null || !context.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(l.shareFailed)));
    return;
  }
  await gateway.share(
    context,
    '${safeFileName(name)}.png',
    'image/png',
    png.buffer.asUint8List(),
  );
}
