import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'plan_canvas.dart';
import 'plan_painter.dart';
import 'scene3d.dart';

/// Centre d'une pièce, à l'intérieur même pour un contour en L.
abstract final class RoomCenter {
  static Offset of(Plan plan, Room r) {
    final pts = plan.interior(r).points;
    return RoomScene(
      r,
      pts.map(toOffset).toList(),
      Quantity.zero(Dimension.area),
      const [],
    ).center;
  }
}

/// Entre dans [room] : au bout de la pièce, face à sa longueur. [base] est la
/// hauteur de son plancher.
Camera3 enterRoom(Plan plan, Room room, [double base = 0]) {
  final c = RoomCenter.of(plan, room);
  final pts = plan.interior(room).points.map(toOffset);
  var box = Rect.fromPoints(pts.first, pts.first);
  for (final p in pts) {
    box = box.expandToInclude(Rect.fromPoints(p, p));
  }
  final along = box.width >= box.height;
  final end = along ? Offset(box.left + .3, c.dy) : Offset(c.dx, box.top + .3);
  final frames = [
    for (final i in plan.items.values)
      if (isStairs(i.type) || atEyes(i)) (isStairs(i.type), ItemFrame(i)),
  ];
  bool inside(Offset p) =>
      plan.roomAt(Pt(fromDouble(p.dx), fromDouble(p.dy)))?.id == room.id;
  // Ni dans un escalier, ni la tête dans une armoire.
  bool clear(Offset p) =>
      inside(p) &&
      !frames.any((f) => f.$2.contains(p.dx, p.dy, f.$1 ? .1 : .25));

  /// Distance libre devant les yeux, en mètres.
  double view(Offset p, Offset d) {
    var l = 0.0;
    while (l < 12) {
      final q = p + d * (l + .1);
      if (!inside(q) || frames.any((f) => !f.$1 && f.$2.contains(q.dx, q.dy))) {
        break;
      }
      l += .1;
    }
    return l;
  }

  final ahead = along ? const Offset(1, 0) : const Offset(0, 1);
  var at = end, look = ahead;
  if (!clear(end) || view(end, ahead) < 1.5) {
    // La place libre d'où l'on voit le plus loin, plutôt près d'un axe.
    at = c;
    var best = clear(c) ? view(c, ahead) : -1.0;
    for (var x = box.left + .3; x <= box.right - .29; x += .3) {
      for (var y = box.top + .3; y <= box.bottom - .29; y += .3) {
        final p = Offset(x, y);
        if (!clear(p)) continue;
        for (final d in const [
          Offset(1, 0),
          Offset(0, 1),
          Offset(-1, 0),
          Offset(0, -1),
        ]) {
          final off = d.dx != 0 ? (y - c.dy).abs() : (x - c.dx).abs();
          final l = view(p, d) - off;
          if (l > best + 1e-6) (best, at, look) = (l, p, d);
        }
      }
    }
  }
  return Camera3(
    target: V3(at.dx, at.dy, base + Camera3.eyeHeight),
    yaw: math.atan2(-look.dx, look.dy),
    pitch: .15,
    walking: true,
  );
}

/// Visite de toute la maison, escaliers compris. Les hauteurs sont celles de
/// la maison : zéro au plancher du rez-de-chaussée.
class HouseWalk {
  const HouseWalk(this.house);
  final Building house;

  static double _feet(Camera3 c) => c.target.z - Camera3.eyeHeight;

  /// Niveau où l'on a les pieds; dans un escalier, celui du bas.
  int levelOf(Camera3 c) {
    final z = _feet(c) + .05;
    var at = 0;
    for (final (i, l) in house.levels.indexed) {
      if (l.base.toDouble() <= z) at = i;
    }
    return at;
  }

  Room? roomOf(Camera3 c) => house.levels[levelOf(c)].plan.roomAt(
    Pt(fromDouble(c.target.x), fromDouble(c.target.y)),
  );

  /// Ligne de montée de [i] en mètres, dans le repère du plan.
  static List<Offset> _line(Item i) {
    final f = ItemFrame(i);
    return [
      for (final (u, v) in stairPath(i)) Offset(f.at(u, v).$1, f.at(u, v).$2),
    ];
  }

  /// Hauteur atteinte en (x, y) dans l'escalier [i].
  static double _rise(Item i, double x, double y) {
    final p = _line(i), q = Offset(x, y);
    var done = 0.0, best = double.infinity, at = 0.0;
    for (var k = 0; k + 1 < p.length; k++) {
      final d = p[k + 1] - p[k], l = d.distance;
      if (l < 1e-9) continue;
      final w = q - p[k];
      final t = ((w.dx * d.dx + w.dy * d.dy) / (l * l)).clamp(0.0, 1.0);
      final away = (p[k] + d * t - q).distance;
      if (away < best) (best, at) = (away, done + l * t);
      done += l;
    }
    return done == 0 ? 0 : i.height.toDouble() * at / done;
  }

  static Item? _stairsAt(Plan p, double x, double y) => p.items.values
      .where((i) => isStairs(i.type) && ItemFrame(i).contains(x, y))
      .firstOrNull;

  /// Sol le plus proche des pieds en (x, y), ou `null` s'il n'y en a pas à
  /// portée d'un pas.
  double? _floor(double x, double y, double feet) {
    double? best;
    void offer(double z) {
      if ((z - feet).abs() > .55) return;
      if (best == null || (z - feet).abs() < (best! - feet).abs()) best = z;
    }

    for (final (i, l) in house.levels.indexed) {
      final base = l.base.toDouble();
      final up = i + 1 < house.levels.length ? _stairsAt(l.plan, x, y) : null;
      if (up != null) offer(base + _rise(up, x, y));
      final open = i > 0 && _stairsAt(house.levels[i - 1].plan, x, y) != null;
      if (up == null && !open) offer(base);
    }
    return best;
  }

  /// Un pas de [metres] : les murs arrêtent, les escaliers montent.
  Camera3 step(Camera3 c, double metres) {
    final feet = _feet(c), i = levelOf(c), l = house.levels[i];
    // Au-delà de la mi-hauteur, ce sont les murs du dessus qui comptent.
    final up =
        i + 1 < house.levels.length &&
        feet - l.base.toDouble() > l.plan.storeyHeight.toDouble() / 2;
    final plan = up ? house.levels[i + 1].plan : l.plan;
    var at = c;
    // Par petits pas : on ne saute pas une volée.
    final n = math.max(1, (metres.abs() / .15).ceil());
    for (var k = 0; k < n; k++) {
      final next = walkStep(plan, at, metres / n).target;
      final z = _floor(next.x, next.y, _feet(at));
      if (z == null) break;
      at = at.copyWith(target: V3(next.x, next.y, z + Camera3.eyeHeight));
    }
    return at;
  }

  /// Va au point du sol visé : la même distance que toucher, pas à pas.
  Camera3 reach(Camera3 c, V3 to) {
    final d = to - c.target, l = math.sqrt(d.x * d.x + d.y * d.y);
    if (l < .05) return c;
    final yaw = math.atan2(-d.x, d.y);
    return step(c.copyWith(yaw: yaw), l).copyWith(yaw: c.yaw);
  }

  /// Escaliers accessibles d'ici : vers le haut, puis vers le bas. Chaque
  /// trajet est la suite des points où passe l'œil.
  List<StairRoute> routes(Camera3 c) {
    final i = levelOf(c), out = <StairRoute>[];
    void add(int low, bool up) {
      final l = house.levels[low], base = l.base.toDouble();
      Item? near;
      var best = double.infinity;
      for (final s in l.plan.items.values.where((s) => isStairs(s.type))) {
        final p = _line(s), d = up ? p.first : p.last;
        final away = (d - Offset(c.target.x, c.target.y)).distance;
        if (away < best) (best, near) = (away, s);
      }
      if (near == null) return;
      final p = _line(near);
      V3 eye(Offset q, double z) =>
          V3(q.dx, q.dy, base + z + Camera3.eyeHeight);
      Offset out2(Offset a, Offset b) => a + (a - b) / (a - b).distance * .6;
      final total = near.height.toDouble();
      final pts = [
        eye(out2(p.first, p[1]), 0),
        for (final q in p)
          eye(
            q,
            q == p.first
                ? 0
                : q == p.last
                ? total
                : _rise(near, q.dx, q.dy),
          ),
        eye(out2(p.last, p[p.length - 2]), total),
      ];
      final to = house.levels[up ? low + 1 : low],
          end = up ? pts.last : pts.first;
      final room = to.plan.roomAt(Pt(fromDouble(end.x), fromDouble(end.y)));
      final way = room == null
          ? out2(p.last, p[p.length - 2]) - p.last
          : RoomCenter.of(to.plan, room) - Offset(end.x, end.y);
      out.add(
        StairRoute(
          to,
          up,
          up ? pts : pts.reversed.toList(),
          math.atan2(-way.dx, way.dy),
        ),
      );
    }

    if (i + 1 < house.levels.length) add(i, true);
    if (i > 0) add(i - 1, false);
    return out;
  }
}

/// Montée ou descente jusqu'au niveau [to].
class StairRoute {
  const StairRoute(this.to, this.up, this.points, this.facing);
  final Level to;
  final bool up;
  final List<V3> points;

  /// Regard à l'arrivée, vers le milieu de la pièce.
  final double facing;
}

/// Déplacement guidé le long de points, à allure de marche.
class Glide {
  Glide(this.from, List<V3> points, {this.turns = true, this.end})
    : points = [from.target, ...points] {
    for (var i = 0; i + 1 < this.points.length; i++) {
      length += (this.points[i + 1] - this.points[i]).length;
    }
    // Le temps de se retourner à l'arrivée est compris.
    duration = (length / 1.7).clamp(.35, 12);
    total = duration + (end == null ? 0 : .9);
  }

  final Camera3 from;
  final List<V3> points;

  /// Le regard suit le chemin.
  final bool turns;

  /// Regard à l'arrivée.
  final double? end;
  double length = 0;
  late final double duration, total;

  V3 _at(double d) {
    for (var i = 0; i + 1 < points.length; i++) {
      final e = points[i + 1] - points[i], l = e.length;
      if (d <= l) return l < 1e-9 ? points[i] : points[i] + e * (d / l);
      d -= l;
    }
    return points.last;
  }

  /// Vue après [t] secondes, en partant de la vue [now].
  Camera3 at(double t, double dt, Camera3 now) {
    final x = (t / duration).clamp(0.0, 1.0);
    // Départ et arrivée en douceur, allure constante entre les deux.
    const e = .12;
    final k = x < e
        ? x * x / (2 * e * (1 - e))
        : x > 1 - e
        ? 1 - (1 - x) * (1 - x) / (2 * e * (1 - e))
        : (x - e / 2) / (1 - e);
    final p = _at(k * length);
    var yaw = now.yaw, pitch = now.pitch;
    if (turns) {
      final d = _at(k * length + .7) - p;
      final aim = x > .93 && end != null
          ? end!
          : d.x * d.x + d.y * d.y < .01
          ? yaw
          : math.atan2(-d.x, d.y);
      var turn = (aim - yaw) % (2 * math.pi);
      if (turn > math.pi) turn -= 2 * math.pi;
      final s = 1 - math.exp(-dt * 4);
      yaw += turn * s;
      pitch += (.1 - pitch) * s;
    }
    return now.copyWith(target: p, yaw: yaw, pitch: pitch);
  }
}

/// Pavé de marche : un toucher fait un pas; maintenir avance en continu, et
/// glisser le pouce règle l'allure et la direction comme un manche.
class WalkPad extends StatefulWidget {
  const WalkPad({super.key, required this.onStep, required this.onTurn});
  final void Function(double metres) onStep;
  final void Function(double radians) onTurn;
  @override
  State<WalkPad> createState() => _WalkPadState();
}

class _WalkPadState extends State<WalkPad> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  Offset? _down;
  Offset _push = Offset.zero, _speed = Offset.zero;
  int? _finger;
  bool _held = false;

  /// Marche (m/s) et rotation (rad/s) à fond.
  static const _pace = 1.9, _spin = 1.5;

  void _press(PointerDownEvent e) {
    if (_finger != null) return;
    _finger = e.pointer;
    _held = false;
    _down = e.localPosition;
    _aim(e.localPosition);
    _last = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
  }

  void _aim(Offset at) {
    final box = context.size!, c = box.center(Offset.zero);
    Offset v = (at - c) / (box.shortestSide * .36);
    if (v.distance > 1) v = v / v.distance;
    // Petite zone neutre par axe : on marche droit sans effort.
    double soft(double x) => x.abs() < .18 ? 0 : (x.abs() - .18) / .82 * x.sign;
    _push = Offset(soft(v.dx), soft(v.dy));
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _finger) return;
    if ((e.localPosition - _down!).distance > 10) _held = true;
    _aim(e.localPosition);
  }

  void _release(PointerEvent e) {
    if (e.pointer != _finger) return;
    _finger = null;
    _push = Offset.zero;
  }

  void _tick(Duration t) {
    if (_finger != null && t.inMilliseconds > 220) _held = true;
    final dt = math.min(.05, (t - _last).inMicroseconds / 1e6);
    _last = t;
    // Démarrage et arrêt amortis.
    final want = _held && _finger != null ? _push : Offset.zero;
    _speed += (want - _speed) * (1 - math.exp(-dt * 12));
    if (_finger == null && _speed.distance < .02) {
      _speed = Offset.zero;
      _ticker.stop();
      return;
    }
    if (_speed.dy.abs() > .01) widget.onStep(-_speed.dy * _pace * dt);
    if (_speed.dx.abs() > .01) widget.onTurn(-_speed.dx * _spin * dt);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    Widget b(IconData i, String t, VoidCallback f) => IconButton(
      tooltip: t,
      icon: Icon(i),
      onPressed: () => _held ? _held = false : f(),
    );
    return ToolSurface(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _press,
        onPointerMove: _move,
        onPointerUp: _release,
        onPointerCancel: _release,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              b(Icons.arrow_upward, l.forward, () => widget.onStep(.5)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  b(Icons.turn_left, l.turnLeft, () => widget.onTurn(.35)),
                  const SizedBox(width: 40, height: 40),
                  b(Icons.turn_right, l.turnRight, () => widget.onTurn(-.35)),
                ],
              ),
              b(Icons.arrow_downward, l.backward, () => widget.onStep(-.5)),
            ],
          ),
        ),
      ),
    );
  }
}
