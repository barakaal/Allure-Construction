import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/rendering.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import 'format.dart';
import 'scene3d.dart' show memberColors;

Offset toOffset(Pt p) => Offset(p.x.toDouble(), p.y.toDouble());
Offset _o((double, double) p) => Offset(p.$1, p.$2);

class RoomScene {
  RoomScene(this.room, this.outline, this.area, this.sides);
  final Room room;
  final List<Offset> outline;
  final Quantity area;

  /// Cotes intérieures : début, fin, longueur, premier mur du côté.
  final List<(Offset, Offset, Quantity, String)> sides;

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
                    i.faces
                        .firstWhere(
                          (f) => f.from == c[k],
                          orElse: () => i.faces.first,
                        )
                        .wallId,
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
      },
      // Du plus bas au plus haut : une lampe se dessine sur sa table.
      items = [for (final i in plan.items.values) (i, ItemFrame(i))]
        ..sort((a, b) => _top(a.$1).compareTo(_top(b.$1)));

  static Rational _top(Item i) => i.elevation + i.height;

  final Plan plan;
  final List<RoomScene> rooms;
  final Map<String, (Offset, Offset, double)> walls;
  final List<(Item, ItemFrame)> items;

  Rect get bounds {
    if (walls.isEmpty) return const Rect.fromLTWH(-1, -1, 6, 5);
    var r = Rect.fromPoints(walls.values.first.$1, walls.values.first.$2);
    for (final w in walls.values) {
      r = r.expandToInclude(Rect.fromPoints(w.$1, w.$2));
    }
    return r.inflate(0.3);
  }

  /// Retrait plaçant une cote de l'autre côté du mur, hors des poignées.
  double outside(String wall, PlanViewport v) =>
      -walls[wall]!.$3 * v.scale - 16;

  (Offset, Offset) openingEnds(Opening o) {
    final (a, b, _) = walls[o.wallId]!;
    final u = (b - a) / (b - a).distance;
    return (a + u * o.offset.toDouble(), a + u * o.end.toDouble());
  }

  /// Élément sous [p] (mètres) : petit appareil, ouverture, objet, mur, pièce.
  Selection hit(Offset p, double tolerance) {
    for (final (i, f) in items.reversed) {
      if (itemType(i.type).tag != null &&
          (Offset(f.x, f.y) - p).distance < tolerance * 1.2) {
        return Selection(item: i.id);
      }
    }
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
    final owner = room ?? plan.roomsOf(wall ?? '').firstOrNull?.id;
    if (wall != null) {
      for (final o in plan.openingsOf(wall)) {
        final (a, b) = openingEnds(o);
        if (distanceToSegment(p, a, b) < tolerance * .7 + walls[wall]!.$3 / 2) {
          return Selection(room: owner, wall: wall, opening: o.id);
        }
      }
    }
    // Dans l'épaisseur du mur, le mur l'emporte sur l'objet qui s'y adosse.
    if (best > 0) {
      for (final (i, f) in items.reversed) {
        final flat = i.height < rat('1/20') && i.elevation == Rational.zero;
        if (flat || itemType(i.type).tag != null) continue;
        if (f.contains(p.dx, p.dy)) return Selection(item: i.id);
      }
    }
    if (wall != null) return Selection(room: owner, wall: wall);
    for (final (i, f) in items.reversed) {
      if (f.contains(p.dx, p.dy)) return Selection(item: i.id);
    }
    return Selection(room: room);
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

  factory PlanViewport.fit(
    Rect world,
    Size size, {
    EdgeInsets padding = const EdgeInsets.all(48),
  }) {
    final area = padding.deflateRect(Offset.zero & size);
    final s = math.min(
      math.max(40, area.width) / world.width,
      math.max(40, area.height) / world.height,
    );
    final scale = s.clamp(4.0, 400.0);
    return PlanViewport(
      scale,
      Offset(
        area.center.dx - world.center.dx * scale,
        area.center.dy + world.center.dy * scale,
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

/// Position à l'écran du milieu d'une cote, du côté intérieur.
(Offset, double)? sideLabel(
  PlanViewport v,
  Offset a,
  Offset b, {
  double inset = 14,
}) {
  final p = v.toScreen(a), q = v.toScreen(b), d = q - p;
  if (d.distance < 56) return null;
  var angle = math.atan2(d.dy, d.dx);
  if (angle > math.pi / 2 - .01 || angle <= -math.pi / 2 - .01) {
    angle += math.pi;
  }
  final inward = Offset(d.dy, -d.dx) / d.distance;
  return ((p + q) / 2 + inward * inset, angle);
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
    this.draft = const [],
    this.points = const [],
    this.ink = const [],
    this.anchor,
    this.refused = false,
    this.under,
    this.networks,
  });

  /// Tracés schématiques des réseaux.
  final Networks? networks;

  /// Niveau du dessous, en filigrane.
  final PlanScene? under;
  final PlanScene scene;
  final PlanViewport view;
  final Selection selection;
  final Fmt fmt;
  final PlanColors colors;
  final String draftLabel;
  final TextScaler textScaler;
  final TextStyle textStyle;

  /// Tracé en cours et sommets déjà posés, aux axes des murs.
  final List<Pt> draft, points;

  /// Trait brut du doigt.
  final List<Pt> ink;

  /// Mur sur lequel la prochaine pièce s'appuie.
  final String? anchor;
  final bool refused;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _grid(canvas, size);
    for (final r in scene.rooms) {
      _floor(canvas, r);
    }
    if (under != null) _under(canvas, under!);
    for (final (i, f) in scene.items) {
      if (i.elevation + i.height < rat('1/20')) _item(canvas, i, f);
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
          ..strokeWidth = math.max(3, t * view.scale),
      );
    }
    final wall = scene.walls[selection.wall];
    if (wall != null && selection.opening == null) {
      final (a, b, t) = wall;
      canvas.drawLine(
        view.toScreen(a),
        view.toScreen(b),
        Paint()
          ..color = colors.accent
          ..strokeWidth = math.max(5, t * view.scale),
      );
    }
    for (final o in scene.plan.openings.values) {
      _opening(canvas, o);
    }
    for (final (i, f) in scene.items) {
      if (i.elevation + i.height >= rat('1/20')) _item(canvas, i, f);
    }
    if (networks != null) _networks(canvas, networks!);
    for (final r in scene.rooms) {
      _labels(canvas, r);
    }
    _drafts(canvas);
    _handles(canvas);
  }

  void _grid(Canvas canvas, Size size) {
    final base = fmt.imperial ? 0.3048 : 0.5;
    var step = base;
    while (step * view.scale < 16) {
      step *= 2;
    }
    final a = view.toWorld(Offset(0, size.height));
    final b = view.toWorld(Offset(size.width, 0));
    final light = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final strong = Paint()
      ..color = colors.grid.withValues(alpha: math.min(1, colors.grid.a * 2.2))
      ..strokeWidth = 1;
    for (var k = (a.dx / step).ceil(); k * step < b.dx; k++) {
      final s = view.toScreen(Offset(k * step, 0)).dx;
      canvas.drawLine(
        Offset(s, 0),
        Offset(s, size.height),
        k % 5 == 0 ? strong : light,
      );
    }
    for (var k = (a.dy / step).ceil(); k * step < b.dy; k++) {
      final s = view.toScreen(Offset(0, k * step)).dy;
      canvas.drawLine(
        Offset(0, s),
        Offset(size.width, s),
        k % 5 == 0 ? strong : light,
      );
    }
  }

  void _floor(Canvas canvas, RoomScene r) {
    final path = Path()
      ..addPolygon(r.outline.map(view.toScreen).toList(), true);
    canvas.drawPath(path, Paint()..color = colors.room);
    final finish = floorFinishes[r.room.floor];
    if (finish != null) {
      final color = Color(finish.color);
      canvas
        ..drawPath(path, Paint()..color = color.withValues(alpha: colors.tint))
        ..save()
        ..clipPath(path);
      final line = Paint()
        ..color = Color.lerp(
          color,
          colors.wall,
          .5,
        )!.withValues(alpha: colors.tint * .5)
        ..strokeWidth = 1;
      for (final (a, b) in floorLines(finish.pattern, r.outline)) {
        canvas.drawLine(view.toScreen(a), view.toScreen(b), line);
      }
      canvas.restore();
    }
    if (r.room.id == selection.room && selection.wall == null) {
      canvas
        ..drawPath(path, Paint()..color = colors.accent.withValues(alpha: .13))
        ..drawPath(
          path,
          Paint()
            ..color = colors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
    }
  }

  void _opening(Canvas canvas, Opening o) {
    final (a, b) = scene.openingEnds(o);
    final p = view.toScreen(a), q = view.toScreen(b);
    final t = math.max(3.0, scene.walls[o.wallId]!.$3 * view.scale);
    final selected = o.id == selection.opening;
    final color = selected ? colors.accent : colors.wall;
    canvas.drawLine(
      p,
      q,
      Paint()
        ..color = selected
            ? Color.alphaBlend(
                colors.accent.withValues(alpha: .25),
                colors.room,
              )
            : colors.room
        ..strokeWidth = t + 1,
    );
    final line = Paint()
      ..color = color
      ..strokeWidth = selected ? 2.5 : 1.5
      ..style = PaintingStyle.stroke;
    final w = (q - p).distance, u = (q - p) / w;
    // Normale à l'écran du côté gauche de a→b.
    final left = Offset(u.dy, -u.dx);
    for (final e in [p, q]) {
      canvas.drawLine(e - left * (t / 2), e + left * (t / 2), line);
    }
    void leaf(Offset hinge, Offset along, double r) {
      final n = o.swingLeft ? left : -left;
      final from = math.atan2(along.dy, along.dx);
      final to = math.atan2(n.dy, n.dx);
      var sweep = to - from;
      if (sweep > math.pi) sweep -= 2 * math.pi;
      if (sweep < -math.pi) sweep += 2 * math.pi;
      canvas
        ..drawLine(hinge, hinge + n * r, line)
        ..drawArc(
          Rect.fromCircle(center: hinge, radius: r),
          from,
          sweep,
          false,
          Paint()
            ..color = color.withValues(alpha: .7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
    }

    final m = (p + q) / 2;
    switch (styleOf(o).id) {
      case 'double':
        leaf(p, u, w / 2);
        leaf(q, -u, w / 2);
      case 'pocket':
        canvas.drawLine(p - u * (w * .5), p + u * (w * .5), line);
      case 'bifold':
        final n = (o.swingLeft ? left : -left) * (w * .22);
        canvas.drawPoints(PointMode.polygon, [
          p,
          p + u * (w * .125) + n,
          p + u * (w * .25),
        ], line);
        canvas.drawPoints(PointMode.polygon, [
          q,
          q - u * (w * .125) + n,
          q - u * (w * .25),
        ], line);
      case 'patio' || 'sliding':
        canvas
          ..drawLine(p + left * (t / 6), m + u * 4 + left * (t / 6), line)
          ..drawLine(m - u * 4 - left * (t / 6), q - left * (t / 6), line);
      case 'garage':
        const dash = 6.0;
        for (var s = 0.0; s < w; s += dash * 2) {
          canvas.drawLine(p + u * s, p + u * math.min(w, s + dash), line);
        }
      case 'swing' || 'entry':
        o.hingeAtEnd ? leaf(q, -u, w) : leaf(p, u, w);
      default:
        if (o.kind == OpeningKind.window) {
          for (final k in [-t / 6, t / 6]) {
            canvas.drawLine(p + left * k, q + left * k, line);
          }
        }
    }
  }

  void _item(Canvas canvas, Item i, ItemFrame f) {
    final t = itemType(i.type), selected = i.id == selection.item;
    if (t.tag != null) {
      _badge(canvas, i, f, t.tag!, selected);
      return;
    }
    final base = i.color == null ? t.color : argb(i.color!);
    final high = i.elevation > rat('12/10');
    final alpha = high ? .45 : 1.0;
    final stroke = Paint()
      ..color = colors.wall.withValues(alpha: high ? .5 : .75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final box = [for (final c in f.corners) view.toScreen(_o(c))];
    if (f.w * view.scale < 5 || f.d * view.scale < 5) {
      canvas.drawPath(
        Path()..addPolygon(box, true),
        Paint()..color = Color(base),
      );
    } else {
      // Vue de dessus du modèle 3D : le symbole suit toujours l'objet réel.
      final parts = [...partsOf(i)]..sort((a, b) => a.z1.compareTo(b.z1));
      for (final p in parts) {
        final path = Path();
        final cx = (p.x0 + p.x1) / 2, cy = (p.y0 + p.y1) / 2;
        final rx = (p.x1 - p.x0) / 2, ry = (p.y1 - p.y0) / 2;
        final n = p.round ? 24 : 4, o = p.outline;
        path.addPolygon(
          o != null
              ? [for (final (x, y) in o) view.toScreen(_o(f.at(x, y)))]
              : [
                  for (var k = 0; k < n; k++)
                    view.toScreen(
                      _o(
                        p.round
                            ? f.at(
                                cx + rx * math.cos(2 * math.pi * k / n),
                                cy + ry * math.sin(2 * math.pi * k / n),
                              )
                            : f.at(
                                k == 0 || k == 3 ? p.x0 : p.x1,
                                k < 2 ? p.y0 : p.y1,
                              ),
                      ),
                    ),
                ],
          true,
        );
        final c = Color(p.color ?? base);
        canvas.drawPath(
          path,
          Paint()..color = c.withValues(alpha: c.a * alpha),
        );
        if (math.min(rx * f.w, ry * f.d) * view.scale > 2) {
          canvas.drawPath(path, stroke);
        }
      }
      if (isStairs(i.type)) _climb(canvas, i, f);
    }
    if (selected) {
      canvas
        ..drawPath(
          Path()..addPolygon(box, true),
          Paint()..color = colors.accent.withValues(alpha: .18),
        )
        ..drawPath(
          Path()..addPolygon(box, true),
          Paint()
            ..color = colors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
    }
  }

  /// Symbole électrique : pastille lettrée, lisible à toute échelle.
  void _badge(Canvas canvas, Item i, ItemFrame f, String tag, bool selected) {
    final n = view.toScreen(_o(f.at(.5, 0))) - view.toScreen(_o(f.at(.5, 1)));
    final at = view.toScreen(Offset(f.x, f.y));
    final r = (view.scale * .09).clamp(7.0, 13.0);
    final c = i.wallId == null || n.distance == 0
        ? at
        : at + n / n.distance * (r + 1);
    canvas
      ..drawCircle(
        c,
        r,
        Paint()..color = selected ? colors.accent : colors.room,
      )
      ..drawCircle(
        c,
        r,
        Paint()
          ..color = selected ? colors.accent : colors.device
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    if (i.wallId != null && n.distance > 0) {
      canvas.drawLine(
        at,
        c - n / n.distance * r,
        Paint()
          ..color = colors.device
          ..strokeWidth = 1.5,
      );
    }
    final p = TextPainter(
      text: TextSpan(
        text: tag,
        style: textStyle.copyWith(
          color: selected ? colors.onAccent : colors.device,
          fontSize: r * (tag.length > 2 ? .8 : 1.15),
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p
      ..paint(canvas, c - Offset(p.width / 2, p.height / 2))
      ..dispose();
  }

  void _labels(Canvas canvas, RoomScene r) {
    final box = Path()..addPolygon(r.outline.map(view.toScreen).toList(), true);
    final width = box.getBounds().width - 8;
    if (width > 40 && selection.item == null) {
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
        halo: scene.items.isNotEmpty || r.room.floor != null,
      );
    }
    final active = r.room.id == selection.room && selection.wall == null;
    // Petite à l'écran, une pièce ne montre ses cotes qu'une fois choisie.
    if (!active &&
        box.getBounds().shortestSide < 100 * textScaler.scale(12) / 12) {
      return;
    }
    for (final (a, b, length, wall) in r.sides) {
      final at = sideLabel(
        view,
        a,
        b,
        inset: active ? scene.outside(wall, view) : 14,
      );
      if (at == null) continue;
      canvas
        ..save()
        ..translate(at.$1.dx, at.$1.dy)
        ..rotate(at.$2);
      _text(
        canvas,
        fmt.length(length),
        Offset.zero,
        maxWidth: (view.toScreen(b) - view.toScreen(a)).distance,
        halo: true,
        chip: active,
      );
      canvas.restore();
    }
  }

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    required double maxWidth,
    bool bold = false,
    bool halo = false,
    bool chip = false,
  }) => paintLabel(
    canvas,
    s,
    at,
    colors: colors,
    textStyle: textStyle,
    textScaler: textScaler,
    maxWidth: maxWidth,
    bold: bold,
    halo: halo,
    chip: chip,
  );

  // ---- Retour visuel des gestes

  void _drafts(Canvas canvas) {
    final color = refused ? colors.refused : colors.accent;
    if (scene.plan.walls[anchor] case final w?) {
      canvas.drawLine(
        view.toScreen(toOffset(scene.plan.start(w))),
        view.toScreen(toOffset(scene.plan.end(w))),
        Paint()
          ..color = colors.accent
          ..strokeWidth = math.max(5, w.thickness.toDouble() * view.scale),
      );
    }
    if (ink.length > 1) {
      canvas.drawPath(
        Path()..addPolygon([
          for (final p in ink) view.toScreen(toOffset(p)),
        ], false),
        inkPaint(colors),
      );
    }
    if (draft.length > 1) {
      final path = Path()
        ..addPolygon(
          draft.map((p) => view.toScreen(toOffset(p))).toList(),
          draft.length > 2,
        );
      if (draft.length > 2) {
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: .15));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    if (points.isEmpty) return;
    final s = points.map((p) => view.toScreen(toOffset(p))).toList();
    canvas.drawPath(
      Path()..addPolygon(s, false),
      Paint()
        ..color = colors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(3, .1143 * view.scale)
        ..strokeJoin = StrokeJoin.miter,
    );
    for (var i = 0; i + 1 < points.length; i++) {
      final at = sideLabel(view, toOffset(points[i]), toOffset(points[i + 1]));
      if (at == null) continue;
      canvas
        ..save()
        ..translate(at.$1.dx, at.$1.dy)
        ..rotate(at.$2);
      _text(
        canvas,
        fmt.length(
          Quantity((points[i + 1] - points[i]).norm, Dimension.linear),
        ),
        Offset.zero,
        maxWidth: 200,
        chip: true,
      );
      canvas.restore();
    }
    for (final (i, p) in s.indexed) {
      drawHandle(canvas, p, colors, radius: i == 0 ? 11 : 7);
    }
  }

  void _handles(Canvas canvas) {
    _gaps(canvas);
    final placed = placeHandles(
      scene.plan,
      selection,
      (v) => view.toScreen(Offset(v.x, v.y)),
      show: (k) => !k.vertical,
    );
    for (final (h, at) in placed) {
      drawHandle(canvas, at, colors, icon: h.kind);
    }
  }

  /// Distances d'une ouverture ou d'un objet mural aux extrémités du mur.
  void _gaps(Canvas canvas) {
    final plan = scene.plan;
    final o = plan.openings[selection.opening], i = plan.items[selection.item];
    final wallId = o?.wallId ?? i?.wallId;
    final w = plan.walls[wallId];
    if (w == null) return;
    final a = plan.start(w), u = (plan.end(w) - a).unit;
    final Rational s0, s1;
    RoomFace? face;
    for (final r in plan.roomsOf(w.id)) {
      final f = plan.interior(r).faces.firstWhere((f) => f.wallId == w.id);
      if (face == null ||
          (i != null && plan.roomAt(i.at)?.id == r.id) ||
          (o != null && r.id == selection.room)) {
        face = f;
      }
    }
    if (face == null) return;
    if (o != null) {
      (s0, s1) = (o.offset, o.end);
    } else {
      final c = (i!.at - a).dot(u), h = i.width / rat(2);
      (s0, s1) = (c - h, c + h);
    }
    final n = (face.to - face.from).unit.left;
    // Trait de cote du côté extérieur de la face.
    final off = n * -(w.thickness + rat('22/100'));
    final paint = Paint()
      ..color = colors.accent
      ..strokeWidth = 1.5;
    final spans = [(face.s0, s0), if (o != null) (s0, s1), (s1, face.s1)];
    for (final (x, y) in spans) {
      if (y - x < rat('1/100')) continue;
      final base = face.from + off;
      Pt at(Rational s) => base + u * (s - (face!.from - a).dot(u));
      final p = view.toScreen(toOffset(at(x)));
      final q = view.toScreen(toOffset(at(y)));
      final d = q - p;
      if (d.distance < 2) continue;
      final t = Offset(-d.dy, d.dx) / d.distance * 5;
      canvas
        ..drawLine(p, q, paint)
        ..drawLine(p - t, p + t, paint)
        ..drawLine(q - t, q + t, paint);
      if (d.distance < 34) continue;
      var angle = math.atan2(d.dy, d.dx);
      if (angle > math.pi / 2 - .01 || angle <= -math.pi / 2 - .01) {
        angle += math.pi;
      }
      canvas
        ..save()
        ..translate((p.dx + q.dx) / 2, (p.dy + q.dy) / 2)
        ..rotate(angle);
      _text(
        canvas,
        fmt.length(Quantity(roundTo(y - x, 4), Dimension.linear)),
        Offset.zero,
        maxWidth: 120,
        chip: true,
      );
      canvas.restore();
    }
  }

  void _networks(Canvas canvas, Networks n) {
    // Les réseaux superposés se décalent un peu pour rester lisibles.
    final kinds = [
      for (final k in memberColors.keys)
        if (n.runs.any((r) => r.kind == k)) k,
    ];
    for (final r in n.runs) {
      final k = kinds.indexOf(r.kind);
      final o = Offset(2.5 * k, -2.5 * k);
      final p = view.toScreen(toOffset(r.a)) + o;
      final q = view.toScreen(toOffset(r.b)) + o;
      final paint = Paint()
        ..color = memberColors[r.kind]!
        ..strokeWidth = math.max(2, drawnRadius(r.kind) * view.scale)
        ..strokeCap = StrokeCap.round;
      r.vertical
          ? canvas.drawCircle(p, 4, paint)
          : canvas.drawLine(p, q, paint);
    }
  }

  /// Murs du dessous en pointillés et ouverture au-dessus de ses escaliers.
  void _under(Canvas canvas, PlanScene s) {
    final line = Paint()
      ..color = colors.accent.withValues(alpha: .8)
      ..strokeWidth = 1.5;
    for (final (a, b, _) in s.walls.values) {
      final p = view.toScreen(a), q = view.toScreen(b), d = q - p;
      final n = (d.distance / 9).floor();
      for (var k = 0; k < n; k++) {
        canvas.drawLine(p + d * (k / n), p + d * ((k + .55) / n), line);
      }
    }
    for (final w in stairWells(s.plan)) {
      final path = Path()
        ..addPolygon([
          for (final (x, y) in w) view.toScreen(Offset(x, y)),
        ], true);
      final p = [for (final (x, y) in w) view.toScreen(Offset(x, y))];
      canvas
        ..drawPath(path, Paint()..color = colors.accent.withValues(alpha: .14))
        ..drawPath(
          path,
          Paint()
            ..color = colors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      if (p.length == 4) {
        canvas
          ..drawLine(p[0], p[2], line)
          ..drawLine(p[1], p[3], line);
      }
    }
  }

  /// Flèche dans le sens de la montée.
  void _climb(Canvas canvas, Item i, ItemFrame f) {
    final p = [
      for (final (x, y) in stairPath(i)) view.toScreen(_o(f.at(x, y))),
    ];
    final d = p.last - p[p.length - 2], u = d / math.max(1, d.distance);
    final n = Offset(-u.dy, u.dx), tip = p.last - u * 4;
    canvas.drawPath(
      Path()
        ..addPolygon([...p.take(p.length - 1), tip], false)
        ..addPolygon([tip - u * 9 + n * 5, tip, tip - u * 9 - n * 5], false),
      Paint()
        ..color = colors.wall
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(p.first, 3.5, Paint()..color = colors.wall);
  }

  @override
  bool shouldRepaint(PlanPainter old) =>
      old.scene != scene ||
      old.networks != networks ||
      old.under != under ||
      old.view != view ||
      old.selection != selection ||
      old.colors != colors ||
      old.draft != draft ||
      old.points != points ||
      old.ink != ink ||
      old.anchor != anchor ||
      old.refused != refused ||
      old.fmt.imperial != fmt.imperial ||
      old.fmt.lang != fmt.lang ||
      old.textScaler != textScaler;
}

/// Texte centré en [at], avec fond translucide ([halo]) ou pastille ([chip]).
void paintLabel(
  Canvas canvas,
  String s,
  Offset at, {
  required PlanColors colors,
  required TextStyle textStyle,
  required TextScaler textScaler,
  double maxWidth = 240,
  bool bold = false,
  bool halo = false,
  bool chip = false,
}) {
  TextPainter build(double size) => TextPainter(
    text: TextSpan(
      text: s,
      style: textStyle.copyWith(
        color: chip ? colors.onAccent : colors.text,
        fontSize: size,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 4,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  final size = bold ? 14.0 : 12.0;
  var p = build(size);
  // Un mot plus large que la place rapetisse au lieu d'être coupé en deux.
  if (p.minIntrinsicWidth > maxWidth) {
    final fit = size * maxWidth / p.minIntrinsicWidth * .98;
    p.dispose();
    p = build(math.max(fit, size / 2));
  }
  if (halo || chip) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: at,
          width: p.width + (chip ? 14 : 8),
          height: p.height + (chip ? 6 : 2),
        ),
        Radius.circular(chip ? 10 : 6),
      ),
      Paint()
        ..color = chip ? colors.accent : colors.room.withValues(alpha: .78),
    );
  }
  p
    ..paint(canvas, at - Offset(p.width / 2, p.height / 2))
    ..dispose();
}

/// Poignées à l'écran, écartées du centre quand l'élément y est trop petit
/// pour les distinguer au doigt.
List<(Handle, Offset)> placeHandles(
  Plan plan,
  Selection s,
  Offset? Function(V3) project, {
  required bool Function(HandleKind) show,
}) {
  final out = <(Handle, Offset)>[
    for (final h in handlesOf(plan, s))
      if (show(h.kind))
        if (project(h.at) case final p?) (h, p),
  ];
  final c = _centre(plan, s, project);
  if (c == null) return out;
  return [
    for (final (h, p) in out)
      () {
        final d = p - c;
        final min = h.kind == HandleKind.itemTurn ? 64.0 : 34.0;
        if (d.distance >= min) return (h, p);
        final u = h.kind == HandleKind.itemTop || d.distance < 1
            ? const Offset(0, -1)
            : d / d.distance;
        return (h, c + u * min);
      }(),
  ];
}

Offset? _centre(Plan plan, Selection s, Offset? Function(V3) project) {
  if (plan.items[s.item] case final i?) {
    final f = ItemFrame(i);
    return project(V3(f.x, f.y, (i.elevation + i.height / rat(2)).toDouble()));
  }
  if (plan.openings[s.opening] case final o?) {
    final w = plan.walls[o.wallId]!, a = plan.start(w);
    final p = a + (plan.end(w) - a).unit * (o.offset + o.width / rat(2));
    return project(
      V3(
        p.x.toDouble(),
        p.y.toDouble(),
        (o.sill + o.height / rat(2)).toDouble(),
      ),
    );
  }
  return null;
}

/// Poignée sous le doigt; le corps de l'élément l'emporte près de son centre.
Handle? handleAt(
  Plan plan,
  Selection s,
  Offset at,
  Offset? Function(V3) project, {
  required bool Function(HandleKind) show,
}) {
  Handle? best;
  final c = _centre(plan, s, project);
  var near = c == null ? 26.0 : math.min(26.0, (c - at).distance);
  for (final (h, p) in placeHandles(plan, s, project, show: show)) {
    final d = (p - at).distance;
    if (d < near) (best, near) = (h, d);
  }
  return best;
}

/// Poignée : pastille blanche cerclée; la rotation porte une flèche courbe.
/// Trait de crayon sous le doigt.
Paint inkPaint(PlanColors colors) => Paint()
  ..color = colors.text.withValues(alpha: .45)
  ..style = PaintingStyle.stroke
  ..strokeWidth = 4
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

void drawHandle(
  Canvas canvas,
  Offset at,
  PlanColors colors, {
  double radius = 9,
  HandleKind? icon,
}) {
  canvas
    ..drawCircle(
      at + const Offset(0, 1.5),
      radius + 1,
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    )
    ..drawCircle(at, radius, Paint()..color = colors.accent)
    ..drawCircle(at, radius - 3, Paint()..color = colors.handle);
  if (icon == HandleKind.extend) {
    final plus = Paint()
      ..color = colors.accent
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawCircle(at, 14, Paint()..color = colors.accent)
      ..drawCircle(at, 12, Paint()..color = colors.handle)
      ..drawLine(at - const Offset(6, 0), at + const Offset(6, 0), plus)
      ..drawLine(at - const Offset(0, 6), at + const Offset(0, 6), plus);
  }
  if (icon != HandleKind.itemTurn) return;
  canvas.drawArc(
    Rect.fromCircle(center: at, radius: radius - 5),
    -.4,
    4.6,
    false,
    Paint()
      ..color = colors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );
}

/// Joints d'un revêtement, en mètres, couvrant l'emprise de [outline].
Iterable<(Offset, Offset)> floorLines(
  FloorPattern pattern,
  List<Offset> outline,
) sync* {
  if (pattern == FloorPattern.plain) return;
  var r = Rect.fromPoints(outline[0], outline[1]);
  for (final p in outline) {
    r = r.expandToInclude(Rect.fromPoints(p, p));
  }
  final area = r.width * r.height;
  // Très grande surface : motif agrandi pour rester léger.
  final k = area > 150 ? 3.0 : 1.0;
  switch (pattern) {
    case FloorPattern.planks:
      final w = .16 * k, l = 1.5 * k;
      var row = 0;
      for (var y = r.top; y < r.bottom; y += w, row++) {
        yield (Offset(r.left, y), Offset(r.right, y));
        for (var x = r.left + l * ((row * 7 % 10) / 10); x < r.right; x += l) {
          yield (Offset(x, y), Offset(x, math.min(r.bottom, y + w)));
        }
      }
    case FloorPattern.tiles:
      final s = .4 * k;
      for (var x = r.left + s; x < r.right; x += s) {
        yield (Offset(x, r.top), Offset(x, r.bottom));
      }
      for (var y = r.top + s; y < r.bottom; y += s) {
        yield (Offset(r.left, y), Offset(r.right, y));
      }
    case FloorPattern.herringbone:
      final s = .42 * k, w = .14 * k;
      for (var x = r.left - s; x < r.right; x += s) {
        final up = ((x - r.left) / s).round().isEven;
        for (var y = r.top - s; y < r.bottom + s; y += w) {
          yield up
              ? (Offset(x, y), Offset(x + s, y + s))
              : (Offset(x, y + s), Offset(x + s, y));
        }
        yield (Offset(x, r.top), Offset(x, r.bottom));
      }
    case FloorPattern.plain:
  }
}

/// Couleurs du plan, indépendantes du thème de widgets.
class PlanColors {
  const PlanColors({
    required this.room,
    required this.wall,
    required this.accent,
    required this.onAccent,
    required this.grid,
    required this.text,
    required this.device,
    required this.refused,
    required this.handle,
    this.tint = .5,
  });
  final Color room, wall, accent, onAccent, grid, text, device, refused, handle;

  /// Opacité des revêtements de sol, plus faible en thème sombre.
  final double tint;

  List<Object> get _all => [
    room,
    wall,
    accent,
    onAccent,
    grid,
    text,
    device,
    refused,
    handle,
    tint,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! PlanColors) return false;
    final a = _all, b = other._all;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}
