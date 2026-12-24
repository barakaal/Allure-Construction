import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'numeric.dart';

/// Point ou vecteur du plan, en mètres, coordonnées exactes.
/// Repère : x vers la droite, y vers le haut.
@immutable
class Pt {
  const Pt(this.x, this.y);
  factory Pt.of(Object x, Object y) => Pt(rat(x), rat(y));
  final Rational x, y;

  Pt operator +(Pt o) => Pt(x + o.x, y + o.y);
  Pt operator -(Pt o) => Pt(x - o.x, y - o.y);
  Pt operator *(Rational k) => Pt(x * k, y * k);

  Rational dot(Pt o) => x * o.x + y * o.y;
  Rational cross(Pt o) => x * o.y - y * o.x;
  Rational get norm2 => dot(this);
  Rational get norm => sqrtRational(norm2);

  /// Vecteur unitaire; exact si la norme est rationnelle.
  Pt get unit {
    final n = norm;
    return Pt(x / n, y / n);
  }

  /// Normale à gauche (intérieur d'un polygone antihoraire).
  Pt get left => Pt(-y, x);
  Pt operator -() => Pt(-x, -y);

  Map<String, Object?> toJson() => {
    'x': encodeRational(x),
    'y': encodeRational(y),
  };
  static Pt fromJson(Map<String, Object?> j) =>
      Pt(decodeRational(j['x']! as String), decodeRational(j['y']! as String));

  @override
  bool operator ==(Object other) => other is Pt && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() =>
      '(${formatRational(x, decimals: 4)}, ${formatRational(y, decimals: 4)})';
}

Rational orient(Pt a, Pt b, Pt c) => (b - a).cross(c - a);

/// p sur le segment [a, b], extrémités comprises.
bool onSegment(Pt p, Pt a, Pt b) {
  if (orient(a, b, p) != Rational.zero) return false;
  final t = (p - a).dot(b - a);
  return t.signum >= 0 && t <= (b - a).norm2;
}

/// Contact entre deux segments, y compris bout à bout ou superposé.
bool segmentsTouch(Pt a, Pt b, Pt c, Pt d) {
  final s1 = orient(a, b, c).signum, s2 = orient(a, b, d).signum;
  final s3 = orient(c, d, a).signum, s4 = orient(c, d, b).signum;
  if (s1 * s2 < 0 && s3 * s4 < 0) return true;
  return onSegment(c, a, b) ||
      onSegment(d, a, b) ||
      onSegment(a, c, d) ||
      onSegment(b, c, d);
}

/// Aire signée (formule du lacet) : positive si antihoraire.
Rational signedArea(List<Pt> p) {
  var s = Rational.zero;
  for (var i = 0; i < p.length; i++) {
    s += p[i].cross(p[(i + 1) % p.length]);
  }
  return s / rat(2);
}

Rational perimeterOf(List<Pt> p) {
  var s = Rational.zero;
  for (var i = 0; i < p.length; i++) {
    s += (p[(i + 1) % p.length] - p[i]).norm;
  }
  return s;
}

/// Polygone simple : pas de sommet répété, de croisement ni de contact.
bool isSimplePolygon(List<Pt> p) {
  final n = p.length;
  if (n < 3 || signedArea(p) == Rational.zero) return false;
  for (var i = 0; i < n; i++) {
    final a = p[i], b = p[(i + 1) % n], c = p[(i + 2) % n];
    if (a == b) return false;
    // Demi-tour sur l'arête suivante.
    if (orient(a, b, c) == Rational.zero && (b - a).dot(c - b).signum < 0) {
      return false;
    }
    for (var j = i + 2; j < n; j++) {
      if (i == 0 && j == n - 1) continue;
      if (segmentsTouch(a, b, p[j], p[(j + 1) % n])) return false;
    }
  }
  return true;
}

enum Side { inside, boundary, outside }

Side locate(Pt q, List<Pt> poly) {
  var inside = false;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    if (onSegment(q, a, b)) return Side.boundary;
    if ((a.y > q.y) != (b.y > q.y)) {
      final x = a.x + (q.y - a.y) * (b.x - a.x) / (b.y - a.y);
      if (q.x < x) inside = !inside;
    }
  }
  return inside ? Side.inside : Side.outside;
}

/// Un point strictement intérieur à un polygone simple.
Pt interiorPoint(List<Pt> poly) {
  // Milieu de la première corde intérieure sur une horizontale sans sommet.
  final ys = {for (final p in poly) p.y}.toList()..sort();
  final y = (ys[0] + ys[1]) / rat(2);
  final xs = <Rational>[];
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    if ((a.y > y) != (b.y > y)) {
      xs.add(a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y));
    }
  }
  xs.sort();
  return Pt((xs[0] + xs[1]) / rat(2), y);
}

/// Intersection des droites a + t·d et b + s·e (non parallèles).
Pt lineIntersection(Pt a, Pt d, Pt b, Pt e) =>
    a + d * ((b - a).cross(e) / d.cross(e));
