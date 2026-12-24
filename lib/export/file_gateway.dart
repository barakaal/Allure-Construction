import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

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

  /// Contenu du fichier choisi, ou null si l'utilisateur annule.
  Future<Uint8List?> pick() async {
    final f = await FilePicker.pickFile();
    return f?.readAsBytes();
  }
}
