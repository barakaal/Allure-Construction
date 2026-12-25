import 'dart:math' as math;

import 'mesh.dart';

/// Arbre BSP : ordre exact de peinture, de l'arrière vers l'avant, pour toute
/// direction de vue. Construit une fois par maillage; les faces à cheval sur
/// un plan de coupe sont scindées. Réservé à l'affichage.
class BspTree {
  BspTree(Iterable<Face3> faces)
    : _root = _build([
        for (final f in faces)
          if (_length(f.normal) > 0) f,
      ]);
  final _Node? _root;

  /// Tolérance de coplanarité en mètres (0,01 mm).
  static const _eps = 1e-5;

  static double _length(V3 v) => math.sqrt(v.dot(v));

  /// Faces tournées vers l'observateur, de la plus lointaine à la plus proche.
  /// [toEye] : direction de la scène vers l'œil (projection orthographique).
  List<Face3> backToFront(V3 toEye) => _order((n, _) => n.dot(toEye));

  /// Même ordre pour un œil placé en [eye] (perspective), sans les faces
  /// refusées par [visible]. [extra] : faces mobiles insérées à la volée,
  /// pour déplacer un objet sans reconstruire l'arbre.
  List<Face3> fromEye(
    V3 eye, {
    bool Function(Face3)? visible,
    List<Face3> extra = const [],
  }) => _order((n, p) => n.dot(eye - p), visible, [
    for (final f in extra)
      if (_length(f.normal) > 0) f,
  ]);

  List<Face3> _order(
    double Function(V3 normal, V3 point) facing, [
    bool Function(Face3)? visible,
    List<Face3> extra = const [],
  ]) {
    final out = <Face3>[];
    void emit(Iterable<Face3> faces) {
      for (final f in faces) {
        if (visible != null && !visible(f)) continue;
        if (facing(f.normal, f.points.first) > 1e-12) out.add(f);
      }
    }

    // Parcours itératif : l'arbre peut être profond pour une longue ossature.
    final stack = <(_Node?, List<Face3>, bool)>[(_root, extra, false)];
    while (stack.isNotEmpty) {
      final (n, more, expanded) = stack.removeLast();
      if (n == null) {
        if (more.isNotEmpty) out.addAll(BspTree(more)._order(facing, visible));
        continue;
      }
      if (expanded) {
        emit(n.faces);
        emit(more);
        continue;
      }
      var ahead = const <Face3>[], behind = const <Face3>[];
      var on = const <Face3>[];
      if (more.isNotEmpty) (ahead, on, behind) = n.split(more);
      final front = facing(n.normal, n.origin) >= 0;
      stack
        ..add(front ? (n.front, ahead, false) : (n.back, behind, false))
        ..add((n, on, true))
        ..add(front ? (n.back, behind, false) : (n.front, ahead, false));
    }
    return out;
  }

  static _Node? _build(List<Face3> faces) {
    if (faces.isEmpty) return null;
    _Node make(List<Face3> list) {
      // Parmi quelques candidats, le plan qui scinde le moins et équilibre.
      final step = math.max(1, list.length ~/ 8);
      _Node? best;
      var bestScore = double.infinity;
      for (var i = 0; i < list.length; i += step) {
        final node = _Node.of(list[i]);
        var split = 0, front = 0, back = 0;
        for (final f in list) {
          final (lo, hi) = node.range(f);
          if (lo < -_eps && hi > _eps) {
            split++;
          } else if (hi > _eps) {
            front++;
          } else if (lo < -_eps) {
            back++;
          }
        }
        final score = split * 8.0 + (front - back).abs();
        if (score < bestScore) {
          bestScore = score;
          best = node;
        }
      }
      return best!;
    }

    final root = make(faces);
    final work = [(root, faces)];
    while (work.isNotEmpty) {
      final (node, list) = work.removeLast();
      final (front, on, back) = node.split(list);
      node.faces.addAll(on);
      if (front.isNotEmpty) work.add((node.front = make(front), front));
      if (back.isNotEmpty) work.add((node.back = make(back), back));
    }
    return root;
  }
}

class _Node {
  _Node.of(Face3 f) : normal = _unit(f.normal), origin = f.points.first;
  final V3 normal, origin;
  final faces = <Face3>[];
  _Node? front, back;

  static V3 _unit(V3 v) {
    final k = BspTree._length(v);
    return V3(v.x / k, v.y / k, v.z / k);
  }

  double side(V3 p) => normal.dot(p - origin);

  (double, double) range(Face3 f) {
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final p in f.points) {
      final d = side(p);
      lo = math.min(lo, d);
      hi = math.max(hi, d);
    }
    return (lo, hi);
  }

  /// Répartit des faces devant, sur et derrière le plan.
  (List<Face3>, List<Face3>, List<Face3>) split(List<Face3> list) {
    final front = <Face3>[], on = <Face3>[], back = <Face3>[];
    for (final f in list) {
      final (lo, hi) = range(f);
      if (lo >= -BspTree._eps && hi <= BspTree._eps) {
        on.add(f);
      } else if (lo >= -BspTree._eps) {
        front.add(f);
      } else if (hi <= BspTree._eps) {
        back.add(f);
      } else {
        front.add(clip(f, 1));
        back.add(clip(f, -1));
      }
    }
    return (front, on, back);
  }

  /// Partie de la face convexe [f] du côté [sign] du plan.
  Face3 clip(Face3 f, int sign) {
    final out = <V3>[], n = f.points.length;
    for (var i = 0; i < n; i++) {
      final a = f.points[i], b = f.points[(i + 1) % n];
      final da = side(a) * sign, db = side(b) * sign;
      if (da >= 0) out.add(a);
      if ((da > 0 && db < 0) || (da < 0 && db > 0)) {
        final t = da / (da - db), d = b - a;
        out.add(V3(a.x + d.x * t, a.y + d.y * t, a.z + d.z * t));
      }
    }
    return f.withPoints(out);
  }
}
