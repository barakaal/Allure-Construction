import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'framing.dart';
import 'mesh.dart';
import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

/// Une cote du plan 2D comparée à celle mesurée sur les faces 3D dessinées.
@immutable
class DimensionCheck {
  const DimensionCheck(this.what, this.of, this.plan, this.drawn, this.unit);

  /// Nature de la cote, et identifiant de la pièce, du mur ou de l'ouverture.
  final Bi what;
  final String of;

  /// Valeurs en unité SI de [unit].
  final double plan, drawn;
  final Dimension unit;

  double get deviation => (drawn - plan).abs();

  /// Écart admis : arrondi des nombres à virgule de l'affichage.
  static const tolerance = 1e-6;
  bool get ok => deviation <= tolerance;
}

const _wallLength = Bi('Longueur de mur', 'Wall length');
const _wallHeight = Bi('Hauteur de mur', 'Wall height');
const _wallThickness = Bi('Épaisseur de mur', 'Wall thickness');
const _wallArea = Bi('Surface de mur percé', 'Wall area less openings');
const _place = Bi('Position d’ouverture', 'Opening position');
const _width = Bi('Largeur d’ouverture', 'Opening width');
const _sill = Bi('Hauteur d’allège', 'Sill height');
const _top = Bi('Dessus d’ouverture', 'Opening top');
const _floor = Bi('Surface de plancher', 'Floor area');
const _inOpening = Bi('Bois dans une ouverture', 'Lumber in an opening');
const _tooHigh = Bi('Hauteur d’ossature', 'Framing height');

/// Mesure les faces de la vue finition (et l'ossature, si [structure] est
/// donnée) et les compare au plan. Les cotes sont relues sur les polygones,
/// pas sur les valeurs qui ont servi à les construire.
List<DimensionCheck> checkDimensions(
  Plan plan, {
  List<Face3>? mesh,
  Iterable<Face3>? structure,
}) {
  final faces = mesh ?? finishMesh(plan), out = <DimensionCheck>[];
  void add(Bi what, String of, Rational p, double d, Dimension u) =>
      out.add(DimensionCheck(what, of, p.toDouble(), d, u));
  double area(Iterable<Face3> f) =>
      f.fold(0.0, (s, x) => s + x.normal.length / 2);

  for (final r in plan.rooms.values) {
    add(
      _floor,
      r.id,
      plan.interior(r).area,
      area(
        faces.where(
          (f) => f.kind == FaceKind.floor && f.ref == r.id && f.normal.z > 0,
        ),
      ),
      Dimension.area,
    );
  }

  final framed = [
    for (final f in structure ?? const <Face3>[])
      if (_framed.contains(f.member)) f,
  ];
  for (final w in plan.walls.values) {
    final own = [
      for (final f in faces)
        if (f.ref == w.id &&
            (f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge))
          f,
    ];
    if (own.isEmpty) {
      out.add(
        DimensionCheck(
          _wallLength,
          w.id,
          plan.wallLength(w).toDouble(),
          0,
          Dimension.linear,
        ),
      );
      continue;
    }
    final a = plan.start(w), u = (plan.end(w) - a).unit;
    final (ux, uy) = (u.x.toDouble(), u.y.toDouble());
    final (ax, ay) = (a.x.toDouble(), a.y.toDouble());
    double along(V3 p) => (p.x - ax) * ux + (p.y - ay) * uy;
    double across(V3 p) => (p.y - ay) * ux - (p.x - ax) * uy;
    (double, double) range(Iterable<Face3> f, double Function(V3) k) {
      final v = [for (final x in f) ...x.points.map(k)];
      return (v.reduce(math.min), v.reduce(math.max));
    }

    final s = range(own, along), d = range(own, across);
    final z = range(own, (p) => p.z);
    final length = drawnLength(plan, w), holes = plan.openingsOf(w.id);
    add(_wallLength, w.id, length, s.$2 - s.$1, Dimension.linear);
    add(_wallThickness, w.id, w.thickness, d.$2 - d.$1, Dimension.linear);
    add(_wallHeight, w.id, w.height, z.$2 - z.$1, Dimension.linear);
    // Un parement complet, percé de ses ouvertures.
    add(
      _wallArea,
      w.id,
      length * w.height - holes.fold(Rational.zero, (t, o) => t + o.area),
      area(
        own.where((f) {
          final n = f.normal;
          return (n.y * ux - n.x * uy) > .9 * n.length;
        }),
      ),
      Dimension.area,
    );
    // Allège et linteau : faces horizontales du mur, à la largeur du trou.
    final flat = [
      for (final f in own)
        if (f.normal.z.abs() > .9 * f.normal.length)
          (range([f], along), f.points.first.z, f.normal.z > 0),
    ];
    for (final o in holes) {
      final s0 = o.offset.toDouble(), s1 = o.end.toDouble();
      void edge(Bi what, Rational at, {required bool up}) {
        final want = at.toDouble();
        final near = [
          for (final f in flat)
            if (f.$3 == up) f,
        ];
        double miss(((double, double), double, bool) f) =>
            (f.$1.$1 - s0).abs() + (f.$1.$2 - s1).abs() + (f.$2 - want).abs();
        if (near.isEmpty) {
          out.add(DimensionCheck(what, o.id, want, 0, Dimension.linear));
          return;
        }
        final f = near.reduce((a, b) => miss(a) <= miss(b) ? a : b);
        add(_place, o.id, o.offset, f.$1.$1, Dimension.linear);
        add(_width, o.id, o.width, f.$1.$2 - f.$1.$1, Dimension.linear);
        add(what, o.id, at, f.$2, Dimension.linear);
      }

      if (o.sill > Rational.zero) edge(_sill, o.sill, up: true);
      if (o.top < w.height) edge(_top, o.top, up: false);
    }

    if (structure == null) continue;
    // Le bois est pris où il se trouve : les lisses de murs alignés sont d'un
    // seul tenant et appartiennent au premier d'entre eux.
    final long = plan.wallLength(w).toDouble();
    final half = w.thickness.toDouble() / 2 + 1e-6;
    final wood = [
      for (final f in framed)
        if (range([f], across) case (final d0, final d1)
            when d0 >= -half && d1 <= half)
          if (range([f], along) case (final s0, final s1)
              when s1 > long / 4 && s0 < long * 3 / 4)
            f,
    ];
    if (wood.isEmpty) continue;
    final h = range(wood, (p) => p.z);
    add(_tooHigh, w.id, w.height, h.$2 - h.$1, Dimension.linear);
    for (final o in holes) {
      final s0 = o.offset.toDouble(), s1 = o.end.toDouble();
      final z0 = o.sill.toDouble(), z1 = o.top.toDouble();
      // Profondeur dont une pièce de bois empiète sur l'ouverture.
      var deepest = 0.0;
      for (final f in wood) {
        final x = range([f], along), y = range([f], (p) => p.z);
        final inside = math.min(
          math.min(x.$2, s1) - math.max(x.$1, s0),
          math.min(y.$2, z1) - math.max(y.$1, z0),
        );
        deepest = math.max(deepest, inside);
      }
      out.add(DimensionCheck(_inOpening, o.id, 0, deepest, Dimension.linear));
    }
  }
  return out;
}

/// Pièces de bois du mur lui-même : ni clous, ni réseaux, ni ancrages.
const _framed = {
  MemberKind.stud,
  MemberKind.king,
  MemberKind.jack,
  MemberKind.cripple,
  MemberKind.extra,
  MemberKind.sill,
  MemberKind.blocking,
  MemberKind.bottomPlate,
  MemberKind.topPlate,
  MemberKind.header,
};
