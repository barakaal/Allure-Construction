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
  List<Face3> backToFront(V3 toEye) {
    final out = <Face3>[];
    // Parcours itératif : l'arbre peut être profond pour une longue ossature.
    final stack = <(_Node, bool)>[];
    void push(_Node? n) {
      if (n != null) stack.add((n, false));
    }

    push(_root);
    while (stack.isNotEmpty) {
      final (n, expanded) = stack.removeLast();
      if (expanded) {
        for (final f in n.faces) {
          if (f.normal.dot(toEye) > 1e-12) out.add(f);
        }
        continue;
      }
      final front = n.normal.dot(toEye) >= 0;
      push(front ? n.front : n.back);
      stack.add((n, true));
      push(front ? n.back : n.front);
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
      final front = <Face3>[], back = <Face3>[];
      for (final f in list) {
        final (lo, hi) = node.range(f);
        if (lo >= -_eps && hi <= _eps) {
          node.faces.add(f);
        } else if (lo >= -_eps) {
          front.add(f);
        } else if (hi <= _eps) {
          back.add(f);
        } else {
          front.add(node.clip(f, 1));
          back.add(node.clip(f, -1));
        }
      }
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
    return Face3(f.kind, out, ref: f.ref, member: f.member);
  }
}
