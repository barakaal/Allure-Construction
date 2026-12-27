import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Partage et lecture de fichiers, isolés pour les tests.
class FileGateway {
  const FileGateway();

  Future<void> share(
    BuildContext context,
    String name,
    String mimeType,
    Uint8List bytes,
  ) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: name)],
        fileNameOverrides: [name],
        // Requis sur iPad pour ancrer la feuille de partage.
        sharePositionOrigin: box == null || !box.hasSize
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  /// Ouvre une page dans le navigateur; faux si c'est impossible.
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }

  /// Taille maximale d'une sauvegarde relue, en octets.
  static const maxBytes = 64 * 1024 * 1024;

  /// Contenu du fichier choisi, ou null si l'utilisateur annule. Un fichier
  /// démesuré est refusé avant d'être chargé en mémoire.
  Future<Uint8List?> pick() async {
    final f = await FilePicker.pickFile();
    if (f == null) return null;
    if ((await f.length() ?? 0) > maxBytes) {
      throw const FormatException('Fichier trop volumineux');
    }
    return f.readAsBytes();
  }
}
