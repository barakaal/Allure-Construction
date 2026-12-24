import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/rendering.dart';

import '../application/plan_editor.dart';
import 'format.dart';

Offset toOffset(Pt p) => Offset(p.x.toDouble(), p.y.toDouble());

class RoomScene {
  RoomScene(this.room, this.outline, this.area, this.sides);
  final Room room;
  final List<Offset> outline;
  final Quantity area;

  /// Cotes intérieures : début, fin, longueur.
  final List<(Offset, Offset, Quantity)> sides;

  Offset get center {
    final xs = outline.map((p) => p.dx), ys = outline.map((p) => p.dy);
    final c = Offset(
      (xs.reduce(math.min) + xs.reduce(math.max)) / 2,
      (ys.reduce(math.min) + ys.reduce(math.max)) / 2,
    );
    if (_inside(c)) return c;
    final n = outline.length.toDouble();
    return outline.reduce((a, b) => a + b) / n;
  }

  bool _inside(Offset q) {
    var inside = false;
    for (var i = 0; i < outline.length; i++) {
      final a = outline[i], b = outline[(i + 1) % outline.length];
      if ((a.dy > q.dy) != (b.dy > q.dy) &&
          q.dx < a.dx + (q.dy - a.dy) * (b.dx - a.dx) / (b.dy - a.dy)) {
        inside = !inside;
      }
    }
    return inside;
  }
}

/// Version affichable d'un plan, calculée une fois par plan.
class PlanScene {
  PlanScene(this.plan)
    : rooms = [
        for (final r in plan.rooms.values)
          () {
            final i = plan.interior(r), c = roomCorners(plan, r.id);
            return RoomScene(
              r,
              i.points.map(toOffset).toList(),
              Quantity(i.area, Dimension.area),
              [
                for (var k = 0; k < c.length; k++)
                  (
                    toOffset(c[k]),
                    toOffset(c[(k + 1) % c.length]),
                    Quantity(
                      (c[(k + 1) % c.length] - c[k]).norm,
                      Dimension.linear,
                    ),
                  ),
              ],
            );
          }(),
      ],
      walls = {
        for (final w in plan.walls.values)
          w.id: (
            toOffset(plan.start(w)),
            toOffset(plan.end(w)),
            w.thickness.toDouble(),
          ),
      };

  final Plan plan;
  final List<RoomScene> rooms;
  final Map<String, (Offset, Offset, double)> walls;

  Rect get bounds {
    if (walls.isEmpty) return const Rect.fromLTWH(-1, -1, 6, 5);
    var r = Rect.fromPoints(walls.values.first.$1, walls.values.first.$2);
    for (final w in walls.values) {
      r = r.expandToInclude(Rect.fromPoints(w.$1, w.$2));
    }
    return r.inflate(0.3);
  }

  (Offset, Offset) openingEnds(Opening o) {
    final (a, b, _) = walls[o.wallId]!;
    final u = (b - a) / (b - a).distance;
    return (a + u * o.offset.toDouble(), a + u * o.end.toDouble());
  }

  /// Élément sous [p] (mètres) : ouverture, puis mur, puis pièce.
  Selection hit(Offset p, double tolerance) {
    final room = rooms.where((r) => r._inside(p)).firstOrNull?.room.id;
    String? wall;
    var best = double.infinity;
    for (final e in walls.entries) {
      final (a, b, t) = e.value;
      final d = distanceToSegment(p, a, b) - t / 2;
      if (d < tolerance && d < best) {
        best = d;
        wall = e.key;
      }
    }
    if (wall == null) return Selection(room: room);
    final owner = room ?? plan.roomsOf(wall).firstOrNull?.id;
    for (final o in plan.openingsOf(wall)) {
      final (a, b) = openingEnds(o);
      if (distanceToSegment(p, a, b) < tolerance + walls[wall]!.$3 / 2) {
        return Selection(room: owner, wall: wall, opening: o.id);
      }
    }
    return Selection(room: owner, wall: wall);
  }
}

double distanceToSegment(Offset p, Offset a, Offset b) {
  final d = b - a, l = d.distanceSquared;
  if (l == 0) return (p - a).distance;
  final t = (((p - a).dx * d.dx + (p - a).dy * d.dy) / l).clamp(0.0, 1.0);
  return (p - (a + d * t)).distance;
}

/// Passage mètres (y vers le haut) → pixels (y vers le bas).
class PlanViewport {
  const PlanViewport(this.scale, this.origin);

  factory PlanViewport.fit(Rect world, Size size, {double margin = 48}) {
    final s = math.min(
      (size.width - 2 * margin) / world.width,
      (size.height - 2 * margin) / world.height,
    );
    final scale = s.clamp(4.0, 400.0);
    return PlanViewport(
      scale,
      Offset(
        size.width / 2 - world.center.dx * scale,
        size.height / 2 + world.center.dy * scale,
      ),
    );
  }

  final double scale;
  final Offset origin;

  Offset toScreen(Offset m) =>
      Offset(origin.dx + m.dx * scale, origin.dy - m.dy * scale);
  Offset toWorld(Offset p) =>
      Offset((p.dx - origin.dx) / scale, (origin.dy - p.dy) / scale);

  /// Zoom autour de [focal], puis translation de [pan] pixels.
  PlanViewport adjust(double zoom, Offset focal, Offset pan) {
    final s = (scale * zoom).clamp(4.0, 1000.0), k = s / scale;
    return PlanViewport(s, focal + (origin - focal) * k + pan);
  }
}

class PlanPainter extends CustomPainter {
  PlanPainter({
    required this.scene,
    required this.view,
    required this.selection,
    required this.fmt,
    required this.colors,
    required this.draftLabel,
    required this.textScaler,
    required this.textStyle,
  });
  final PlanScene scene;
  final PlanViewport view;
  final Selection selection;
  final Fmt fmt;
  final PlanColors colors;
  final String draftLabel;
  final TextScaler textScaler;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _grid(canvas, size);
    for (final r in scene.rooms) {
      canvas.drawPath(
        Path()..addPolygon(r.outline.map(view.toScreen).toList(), true),
        Paint()
          ..color = r.room.id == selection.room
              ? colors.selectedRoom
              : colors.room,
      );
    }
    for (final e in scene.walls.entries) {
      final (a, b, t) = e.value;
      // Prolongement d'une demi-épaisseur pour fermer les coins.
      final u = (b - a) / (b - a).distance * t / 2;
      canvas.drawLine(
        view.toScreen(a - u),
        view.toScreen(b + u),
        Paint()
          ..color = colors.wall
          ..strokeWidth = math.max(2, t * view.scale),
      );
    }
    final wall = scene.walls[selection.wall];
    if (wall != null) {
      final (a, b, t) = wall;
      canvas.drawLine(
        view.toScreen(a),
        view.toScreen(b),
        Paint()
          ..color = colors.accent
          ..strokeWidth = math.max(4, t * view.scale),
      );
    }
    for (final o in scene.plan.openings.values) {
      _opening(canvas, o);
    }
    if (wall != null && selection.opening == null) {
      for (final p in [wall.$1, wall.$2]) {
        canvas
          ..drawCircle(view.toScreen(p), 9, Paint()..color = colors.accent)
          ..drawCircle(view.toScreen(p), 5, Paint()..color = colors.room);
      }
    }
    for (final r in scene.rooms) {
      _labels(canvas, r);
    }
  }

  void _grid(Canvas canvas, Size size) {
    final base = fmt.imperial ? 0.3048 : 0.5;
    var step = base;
    while (step * view.scale < 16) {
      step *= 2;
    }
    final paint = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final a = view.toWorld(Offset(0, size.height));
    final b = view.toWorld(Offset(size.width, 0));
    for (var x = (a.dx / step).ceil() * step; x < b.dx; x += step) {
      final s = view.toScreen(Offset(x, 0)).dx;
      canvas.drawLine(Offset(s, 0), Offset(s, size.height), paint);
    }
    for (var y = (a.dy / step).ceil() * step; y < b.dy; y += step) {
      final s = view.toScreen(Offset(0, y)).dy;
      canvas.drawLine(Offset(0, s), Offset(size.width, s), paint);
    }
  }

  void _opening(Canvas canvas, Opening o) {
    final (a, b) = scene.openingEnds(o);
    final p = view.toScreen(a), q = view.toScreen(b);
    final t = scene.walls[o.wallId]!.$3 * view.scale;
    final color = o.id == selection.opening ? colors.accent : colors.wall;
    canvas.drawLine(
      p,
      q,
      Paint()
        ..color = colors.room
        ..strokeWidth = math.max(3, t + 1),
    );
    final line = Paint()
      ..color = color
      ..strokeWidth = o.id == selection.opening ? 3 : 1.5
      ..style = PaintingStyle.stroke;
    final u = (q - p) / (q - p).distance, n = Offset(-u.dy, u.dx);
    switch (o.kind) {
      case OpeningKind.window:
        for (final k in [-t / 4, t / 4]) {
          canvas.drawLine(p + n * k, q + n * k, line);
        }
      case OpeningKind.door:
        // Symbole seulement : le sens d'ouverture n'est pas une donnée.
        final r = (q - p).distance, start = math.atan2(u.dy, u.dx);
        canvas
          ..drawLine(p, p + n * r, line)
          ..drawArc(
            Rect.fromCircle(center: p, radius: r),
            start,
            math.pi / 2,
            false,
            line,
          );
      case OpeningKind.passage:
        for (final e in [p, q]) {
          canvas.drawLine(e - n * (t / 2), e + n * (t / 2), line);
        }
    }
  }

  void _labels(Canvas canvas, RoomScene r) {
    final box = Path()..addPolygon(r.outline.map(view.toScreen).toList(), true);
    final width = box.getBounds().width - 8;
    if (width > 40) {
      _text(
        canvas,
        [
          r.room.name,
          fmt.area(r.area),
          if (r.room.status == RoomStatus.draft) draftLabel,
        ].join('\n'),
        view.toScreen(r.center),
        maxWidth: width,
        bold: true,
      );
    }
    for (final (a, b, length) in r.sides) {
      final p = view.toScreen(a), q = view.toScreen(b), d = q - p;
      if (d.distance < 56) continue;
      var angle = math.atan2(d.dy, d.dx);
      if (angle > math.pi / 2 || angle <= -math.pi / 2) angle += math.pi;
      // Intérieur de la pièce : à gauche dans le monde.
      final inward = Offset(d.dy, -d.dx) / d.distance;
      canvas
        ..save()
        ..translate((p.dx + q.dx) / 2, (p.dy + q.dy) / 2)
        ..translate(inward.dx * 12, inward.dy * 12)
        ..rotate(angle);
      _text(canvas, fmt.length(length), Offset.zero, maxWidth: d.distance);
      canvas.restore();
    }
  }

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    required double maxWidth,
    bool bold = false,
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: s,
        style: textStyle.copyWith(
          color: colors.text,
          fontSize: bold ? 14 : 12,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 4,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    p
      ..paint(canvas, at - Offset(p.width / 2, p.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(PlanPainter old) =>
      old.scene != scene ||
      old.view != view ||
      old.selection != selection ||
      old.colors != colors ||
      old.fmt.imperial != fmt.imperial ||
      old.fmt.lang != fmt.lang ||
      old.textScaler != textScaler;
}

/// Couleurs du plan, indépendantes du thème de widgets.
class PlanColors {
  const PlanColors({
    required this.room,
    required this.selectedRoom,
    required this.wall,
    required this.accent,
    required this.grid,
    required this.text,
  });
  final Color room, selectedRoom, wall, accent, grid, text;

  @override
  bool operator ==(Object other) =>
      other is PlanColors &&
      other.room == room &&
      other.selectedRoom == selectedRoom &&
      other.wall == wall &&
      other.accent == accent &&
      other.grid == grid &&
      other.text == text;
  @override
  int get hashCode => Object.hash(room, selectedRoom, wall, accent, grid, text);
}
