/// Lit un CSV (RFC 4180) : guillemets doublés, sauts de ligne dans une cellule,
/// indicateur UTF-8. Le séparateur est celui de la première ligne.
({List<List<String>> rows, String separator}) parseCsv(String text) {
  final s = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final first = s.split('\n').first;
  final separator = const [';', ',', '\t'].reduce(
    (a, b) => a.allMatches(first).length >= b.allMatches(first).length ? a : b,
  );
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endRow() {
    row.add('$cell');
    cell.clear();
    if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < s.length && s[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == separator) {
      row.add('$cell');
      cell.clear();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (quoted) throw const FormatException('Guillemet non fermé');
  endRow();
  return (rows: rows, separator: separator);
}

/// Génère un CSV (RFC 4180). Les cellules commençant par un caractère de
/// formule sont neutralisées pour les tableurs.
String toCsv(Iterable<List<Object?>> rows, {String separator = ','}) {
  String cell(Object? v) {
    var s = '${v ?? ''}';
    if (v is! num &&
        s.startsWith(RegExp(r'[=+\-@\t\r]')) &&
        !RegExp(r'^-?\d+([.,]\d+)?$').hasMatch(s)) {
      s = "'$s";
    }
    return s.contains(RegExp('["\r\n]')) || s.contains(separator)
        ? '"${s.replaceAll('"', '""')}"'
        : s;
  }

  return rows.map((r) => '${r.map(cell).join(separator)}\r\n').join();
}
