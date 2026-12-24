import 'package:allure_engine/allure_engine.dart';

/// Emplacement libre à droite du plan pour une pièce isolée.
Pt freeSpot(Plan p) {
  if (p.nodes.isEmpty) return Pt.of(0, 0);
  final x = p.nodes.values.map((n) => n.x).reduce(maxR);
  final y = p.nodes.values.map((n) => n.y).reduce(minR);
  return Pt(x + rat(1), y);
}

/// Le contour d'une pièce tourne dans le sens antihoraire : le « début » d'un
/// mur vu de la pièce est son extrémité dans ce sens.
bool _reversed(Plan p, Room r, Wall w) {
  final i = r.nodeIds.indexOf(w.a);
  return r.nodeIds[(i + 1) % r.nodeIds.length] != w.b;
}

/// Position d'une ouverture depuis le début de la face intérieure.
Rational faceOffset(Plan p, Room r, Opening o) {
  final f = p.interior(r).faces.firstWhere((f) => f.wallId == o.wallId);
  return _reversed(p, r, p.walls[o.wallId]!) ? f.s1 - o.end : o.offset - f.s0;
}

/// Inverse de [faceOffset].
Rational axisOffset(
  Plan p,
  Room r,
  String wallId,
  Rational offset,
  Rational width,
) {
  final f = p.interior(r).faces.firstWhere((f) => f.wallId == wallId);
  return _reversed(p, r, p.walls[wallId]!)
      ? f.s1 - offset - width
      : f.s0 + offset;
}

/// Cloison perpendiculaire à un mur, dont la face commence à [at] du début
/// de la face intérieure, prolongée jusqu'au mur opposé.
Plan splitPerpendicular(
  Plan p,
  String roomId,
  String wallId,
  Quantity at,
  Quantity thickness,
  String name,
) {
  final r = p.rooms[roomId]!, w = p.walls[wallId]!;
  final s =
      axisOffset(p, r, wallId, at.si, thickness.si) + thickness.si / rat(2);
  final u = (p.end(w) - p.start(w)).unit;
  final from = p.start(w) + u * s;
  final inward = _reversed(p, r, w) ? -u.left : u.left;
  final poly = p.axisPolygon(r);
  Pt? best;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length], e = b - a;
    if (e.cross(inward) == Rational.zero) continue;
    final q = lineIntersection(from, inward, a, e);
    if ((q - from).dot(inward).signum <= 0 || !onSegment(q, a, b)) continue;
    if (best == null || (q - from).norm2 < (best - from).norm2) best = q;
  }
  if (best == null) {
    throw planError(
      'invalid_partition',
      'La cloison ne rejoint aucun mur opposé.',
      'The partition does not reach an opposite wall.',
    );
  }
  return p.splitRoom(roomId, from, best, newName: name, thickness: thickness);
}
