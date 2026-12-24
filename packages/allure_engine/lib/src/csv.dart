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
