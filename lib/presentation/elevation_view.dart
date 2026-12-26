import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import 'format.dart';
import 'plan_canvas.dart';
import 'plan_painter.dart';
import 'scene3d.dart';
import 'widgets.dart';

/// Face d'un mur vue de l'intérieur de [room].
@immutable
class WallRef {
  const WallRef(this.room, this.wall);
  final String room, wall;
}

/// Repère d'une face : [x] va de gauche à droite pour qui regarde le mur.
class ElevationFace {
  ElevationFace(this.plan, Room room, this.faces)
    : length = (faces.last.to - faces.first.from).norm.toDouble(),
      height = room.ceilingHeight.toDouble();

  /// Tronçons alignés d'un même côté, réunis en un seul mur.
  static List<RoomFace> run(Plan plan, Room room, String wall) {
    final all = plan.interior(room).faces, n = all.length;
    var i = all.indexWhere((f) => f.wallId == wall), j = i;
    bool joined(RoomFace a, RoomFace b) =>
        a.to == b.from && (a.to - a.from).cross(b.to - b.from) == Rational.zero;
    while (joined(all[(i - 1) % n], all[i % n])) {
      i--;
    }
    while (joined(all[j % n], all[(j + 1) % n])) {
      j++;
    }
    return [for (var k = i; k <= j; k++) all[k % n]];
  }

  final Plan plan;
  final List<RoomFace> faces;
  final double length, height;

  bool has(String? wallId) => faces.any((f) => f.wallId == wallId);

  List<Opening> get openings => [
    for (final f in faces) ...plan.openingsOf(f.wallId),
  ];

  /// Tronçon situé à [s] du bord gauche.
  String wallAt(double s) {
    for (final f in faces) {
      if (s >= x(f.to.x.toDouble(), f.to.y.toDouble())) return f.wallId;
    }
    return faces.last.wallId;
  }

  // Le contour tourne dans le sens antihoraire : son début est à droite.
  late final Pt _u = (faces.first.from - faces.last.to).unit;
  late final double ux = _u.x.toDouble(), uy = _u.y.toDouble();
  late final double ox = faces.last.to.x.toDouble();
  late final double oy = faces.last.to.y.toDouble();

  double x(double px, double py) => (px - ox) * ux + (py - oy) * uy;
  V3 point(double x, double z) => V3(ox + ux * x, oy + uy * x, z);

  /// Intervalle d'une ouverture, de gauche à droite.
  (double, double) span(Opening o) {
    final w = plan.walls[o.wallId]!, a = plan.start(w);
    final v = (plan.end(w) - a).unit;
    final p = a + v * o.offset, q = a + v * o.end;
    final s = x(p.x.toDouble(), p.y.toDouble());
    final t = x(q.x.toDouble(), q.y.toDouble());
    return (math.min(s, t), math.max(s, t));
  }

  List<Item> items(Room r) => [
    for (final i in plan.itemsIn(r))
      if (has(i.wallId)) i,
  ];
}

/// Vue de face : ouvertures et objets d'un mur se placent à la bonne hauteur.
class ElevationView extends ConsumerStatefulWidget {
  const ElevationView({
    super.key,
    required this.editor,
    required this.tools,
    required this.wall,
    required this.onWall,
    this.padding = EdgeInsets.zero,
    this.shot,
  });
  final PlanEditor editor;
  final PlanTools tools;
  final WallRef wall;
  final ValueChanged<WallRef?> onWall;
  final EdgeInsets padding;
  final Key? shot;
  @override
  ConsumerState<ElevationView> createState() => _ElevationViewState();
}

class _ElevationViewState extends ConsumerState<ElevationView> {
  bool _studs = false;
  PlanViewport _view = const PlanViewport(1, Offset.zero);
  late ElevationFace _face;
  late Room _room;

  PlanEditor get editor => widget.editor;
  PlanTools get tools => widget.tools;

  Offset _toScreen(V3 v) => _view.toScreen(Offset(_face.x(v.x, v.y), v.z));
  V3 _toWorld(Offset at) {
    final p = _view.toWorld(at);
    return _face.point(p.dx, p.dy);
  }

  static bool _shown(HandleKind k) => switch (k) {
    HandleKind.itemFront ||
    HandleKind.itemBack ||
    HandleKind.itemTurn ||
    HandleKind.side ||
    HandleKind.extend ||
    HandleKind.node => false,
    _ => true,
  };

  Selection? _hit(Offset at) {
    final p = _view.toWorld(at), slack = 10 / _view.scale;
    final items = _face.items(_room)
      ..sort((a, b) => (a.width * a.height).compareTo(b.width * b.height));
    for (final i in items) {
      final c = _face.x(i.at.x.toDouble(), i.at.y.toDouble());
      final half = i.width.toDouble() / 2, z = i.elevation.toDouble();
      if ((p.dx - c).abs() < half + slack &&
          p.dy > z - slack &&
          p.dy < z + i.height.toDouble() + slack) {
        return Selection(item: i.id);
      }
    }
    for (final o in _face.openings) {
      final (a, b) = _face.span(o);
      if (p.dx > a &&
          p.dx < b &&
          p.dy > o.sill.toDouble() &&
          p.dy < o.top.toDouble()) {
        return Selection(room: _room.id, wall: o.wallId, opening: o.id);
      }
    }
    return p.dx < 0 || p.dx > _face.length || p.dy < 0 || p.dy > _face.height
        ? null
        : Selection(room: _room.id, wall: _face.wallAt(p.dx));
  }

  void _tap(Offset at) {
    if (tools.draws) {
      // Légèrement devant le mur : l'objet se pose de ce côté-ci.
      final q = _toWorld(at);
      final n = (_face.faces.last.to - _face.faces.first.from).unit.left;
      final x = q.x + n.x.toDouble() * .05, y = q.y + n.y.toDouble() * .05;
      reportProblem(context, tools.tap(x, y, .1));
      return;
    }
    editor.select(_hit(at) ?? Selection.none);
  }

  final _touch = TouchPoint();

  void _start(ScaleStartDetails d) {
    if (d.pointerCount != 1 || tools.draws) return;
    final at = _touch.at;
    if (at == null) return;
    var h = handleAt(
      editor.plan,
      editor.selection,
      at,
      _toScreen,
      show: _shown,
    );
    // Un élément se saisit directement, sans devoir d'abord être choisi.
    if (h == null) {
      final under = _hit(at);
      if (under == null || (under.item == null && under.opening == null)) {
        return;
      }
      editor.select(under);
      h = Handle(HandleKind.body, _toWorld(at));
    }
    tools.grab(h, _toWorld(at));
  }

  void _update(ScaleUpdateDetails d) {
    if (tools.dragging && d.pointerCount == 1) {
      final to = _toWorld(d.localFocalPoint);
      tools.drag(to, wallId: _face.wallAt(_face.x(to.x, to.y)));
    }
  }

  void _end(ScaleEndDetails d) {
    if (!tools.dragging) return;
    final keep = d.pointerCount == 0;
    final problem = editor.previewing ? null : editor.problem;
    tools.drop(keep: keep);
    if (keep) reportProblem(context, problem);
  }

  void _turn(int by) {
    final faces = editor.plan.interior(_room).faces;
    final edge = by > 0 ? _face.faces.first : _face.faces.last;
    final k = faces.indexWhere((f) => f.wallId == edge.wallId);
    editor.select(Selection.none);
    // À droite du spectateur : le mur précédent du contour antihoraire.
    widget.onWall(WallRef(_room.id, faces[(k - by) % faces.length].wallId));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref), plan = editor.plan;
    final theme = Theme.of(context);
    _room = plan.rooms[widget.wall.room]!;
    _face = ElevationFace(
      plan,
      _room,
      ElevationFace.run(plan, _room, widget.wall.wall),
    );
    return LayoutBuilder(
      builder: (context, box) {
        _view = PlanViewport.fit(
          Rect.fromLTWH(0, 0, _face.length, _face.height),
          box.biggest,
          padding: widget.padding + const EdgeInsets.fromLTRB(52, 56, 28, 64),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                label: l.elevationLabel(_room.name),
                image: true,
                child: Listener(
                  onPointerDown: _touch.down,
                  onPointerUp: _touch.up,
                  onPointerCancel: _touch.up,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onTapUp: (d) => _tap(d.localPosition),
                    onScaleStart: _start,
                    onScaleUpdate: _update,
                    onScaleEnd: _end,
                    child: RepaintBoundary(
                      key: widget.shot,
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: ElevationPainter(
                          face: _face,
                          room: _room,
                          view: _view,
                          project: _toScreen,
                          selection: editor.selection,
                          refused: editor.problem != null,
                          studs: _studs,
                          fmt: fmt,
                          colors: planColors(theme.colorScheme),
                          background: theme.colorScheme.surface,
                          textStyle: DefaultTextStyle.of(context).style,
                          textScaler: MediaQuery.textScalerOf(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: widget.padding.top + 4,
              child: ToolSurface(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: l.previousWall,
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _turn(-1),
                    ),
                    IconButton(
                      tooltip: l.nextWall,
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => _turn(1),
                    ),
                    IconButton(
                      tooltip: l.showStuds,
                      isSelected: _studs,
                      icon: const Icon(Icons.view_week_outlined),
                      onPressed: () => setState(() => _studs = !_studs),
                    ),
                    IconButton(
                      tooltip: l.closeElevation,
                      icon: const Icon(Icons.close_fullscreen),
                      onPressed: () => widget.onWall(null),
                    ),
                  ],
                ),
              ),
            ),
            if (_studs)
              Positioned(
                left: 12,
                right: 12,
                bottom: widget.padding.bottom + 8,
                child: Text(
                  l.studsNotice,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        );
      },
    );
  }
}

class ElevationPainter extends CustomPainter {
  ElevationPainter({
    required this.face,
    required this.room,
    required this.view,
    required this.project,
    required this.selection,
    required this.refused,
    required this.studs,
    required this.fmt,
    required this.colors,
    required this.background,
    required this.textStyle,
    required this.textScaler,
  });
  final ElevationFace face;
  final Room room;
  final PlanViewport view;
  final Offset Function(V3) project;
  final Selection selection;
  final bool refused, studs;
  final Fmt fmt;
  final PlanColors colors;
  final Color background;
  final TextStyle textStyle;
  final TextScaler textScaler;

  Rect _rect(double x0, double x1, double z0, double z1) => Rect.fromPoints(
    view.toScreen(Offset(x0, z0)),
    view.toScreen(Offset(x1, z1)),
  );

  Paint _stroke(Color c, [double w = 1]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = background);
    final wall = _rect(0, face.length, 0, face.height);
    canvas.drawRect(
      wall,
      Paint()..color = Color(argb(room.paint ?? defaultPaint)),
    );
    if (studs) _framing(canvas);
    for (final o in face.openings) {
      _opening(canvas, o);
    }
    if (!studs) _baseboard(canvas);
    // Du plus près du mur au plus éloigné.
    final items = face.items(room)..sort((a, b) => a.depth.compareTo(b.depth));
    for (final i in items) {
      _item(canvas, i);
    }
    canvas
      ..drawRect(wall, _stroke(colors.wall, 2))
      ..drawLine(
        Offset(wall.left - 24, wall.bottom),
        Offset(wall.right + 24, wall.bottom),
        _stroke(colors.wall, 4),
      );
    _dimensions(canvas, wall, items);
    for (final (h, p) in placeHandles(
      face.plan,
      selection,
      project,
      show: _ElevationViewState._shown,
    )) {
      drawHandle(canvas, p, colors, icon: h.kind);
    }
  }

  void _baseboard(Canvas canvas) {
    final doors = [
      for (final o in face.openings)
        if (o.sill == Rational.zero) face.span(o),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var x = 0.0;
    void piece(double to) {
      if (to - x < .01) return;
      final r = _rect(x, to, 0, .1);
      canvas
        ..drawRect(r, Paint()..color = const Color(0xFFF4F4F1))
        ..drawRect(r, _stroke(const Color(0x33000000)));
    }

    for (final (a, b) in doors) {
      piece(a);
      x = b;
    }
    piece(face.length);
  }

  void _framing(Canvas canvas) {
    for (final f in face.faces) {
      _frame(canvas, face.plan.walls[f.wallId]!);
    }
  }

  void _frame(Canvas canvas, Wall w) {
    final a = face.plan.start(w);
    final u = (face.plan.end(w) - a).unit;
    final framing = framePlanWall(
      face.plan,
      w,
      Params.validate(framingCommonParams, const {}),
    );
    double at(Rational s) {
      final p = a + u * s;
      return face.x(p.x.toDouble(), p.y.toDouble());
    }

    for (final m in framing.members) {
      final r = _rect(
        at(m.s0).clamp(0, face.length),
        at(m.s1).clamp(0, face.length),
        m.z0.toDouble(),
        m.z1.toDouble(),
      );
      canvas
        ..drawRect(
          r,
          Paint()..color = memberColors[m.kind]!.withValues(alpha: .75),
        )
        ..drawRect(r, _stroke(const Color(0x66000000)));
    }
  }

  void _opening(Canvas canvas, Opening o) {
    final (a, b) = face.span(o);
    final r = _rect(a, b, o.sill.toDouble(), o.top.toDouble());
    final style = styleOf(o).id, window = o.kind == OpeningKind.window;
    final fill = o.kind == OpeningKind.passage
        ? background
        : window || style == 'patio'
        ? const Color(0xFFBFDCEC)
        : const Color(0xFFF1EDE4);
    canvas.drawRect(r, Paint()..color = fill);
    final line = _stroke(const Color(0xFF6B7783), 1.2);
    final split = switch (style) {
      'casement' || 'double' || 'patio' || 'sliding' => 2,
      'bifold' => 4,
      _ => 1,
    };
    for (var k = 1; k < split; k++) {
      final x = r.left + r.width * k / split;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), line);
    }
    if (style == 'hung') canvas.drawLine(r.centerLeft, r.centerRight, line);
    if (style == 'garage') {
      for (var k = 1; k < 4; k++) {
        final y = r.top + r.height * k / 4;
        canvas.drawLine(Offset(r.left, y), Offset(r.right, y), line);
      }
    }
    if (o.kind == OpeningKind.door && split == 1 && style != 'garage') {
      // Poignée à l'opposé des charnières, telles que vues d'ici.
      final w = face.plan.walls[o.wallId]!, p = face.plan.start(w);
      final q = face.plan.end(w);
      final along =
          face.x(q.x.toDouble(), q.y.toDouble()) >
          face.x(p.x.toDouble(), p.y.toDouble());
      final right = o.hingeAtEnd != along;
      final y = view.toScreen(const Offset(0, .95)).dy;
      canvas.drawCircle(
        Offset(right ? r.right - 9 : r.left + 9, y),
        3.5,
        Paint()..color = const Color(0xFF4A5560),
      );
    }
    final selected = o.id == selection.opening;
    if (selected) {
      canvas.drawRect(r, Paint()..color = colors.accent.withValues(alpha: .15));
    }
    canvas.drawRect(
      r.inflate(2),
      _stroke(
        selected
            ? (refused ? colors.refused : colors.accent)
            : const Color(0xFFFDFDFB),
        selected ? 3 : 4,
      ),
    );
  }

  void _item(Canvas canvas, Item i) {
    final t = itemType(i.type), f = ItemFrame(i);
    final base = Color(i.color == null ? t.color : argb(i.color!));
    final z = i.elevation.toDouble(), h = i.height.toDouble();
    final parts = [...partsOf(i)]..sort((a, b) => b.y0.compareTo(a.y0));
    Rect? whole;
    for (final p in parts) {
      final (ax, ay) = f.at(p.x0, .5);
      final (bx, by) = f.at(p.x1, .5);
      final r = _rect(
        face.x(ax, ay),
        face.x(bx, by),
        z + p.z0 * h,
        z + p.z1 * h,
      );
      whole = whole?.expandToInclude(r) ?? r;
      final c = p.color == null ? base : Color(p.color!);
      final path = Path()
        ..addPolygon([
          r.bottomLeft,
          r.bottomRight,
          Offset(r.center.dx + r.width / 2 * p.top, r.top),
          Offset(r.center.dx - r.width / 2 * p.top, r.top),
        ], true);
      canvas.drawPath(path, Paint()..color = c);
      if (r.shortestSide > 3) {
        canvas.drawPath(path, _stroke(const Color(0x55000000)));
      }
    }
    if (i.id != selection.item || whole == null) return;
    canvas
      ..drawRect(
        whole.inflate(3),
        Paint()..color = colors.accent.withValues(alpha: .15),
      )
      ..drawRect(
        whole.inflate(3),
        _stroke(refused ? colors.refused : colors.accent, 2.5),
      );
  }

  String _len(double v) =>
      fmt.length(Quantity(fromDouble(v, decimals: 4), Dimension.linear));

  void _dim(
    Canvas canvas,
    Offset p,
    Offset q,
    double length, {
    bool on = false,
  }) {
    if (length < .005) return;
    final c = on ? colors.accent : colors.text.withValues(alpha: .65);
    final d = q - p, n = Offset(-d.dy, d.dx) / math.max(1, d.distance) * 5;
    final line = _stroke(c, 1.5);
    canvas
      ..drawLine(p, q, line)
      ..drawLine(p - n, p + n, line)
      ..drawLine(q - n, q + n, line);
    if (d.distance < 30) return;
    final vertical = d.dx.abs() < d.dy.abs();
    canvas
      ..save()
      ..translate((p.dx + q.dx) / 2, (p.dy + q.dy) / 2);
    if (vertical) canvas.rotate(-math.pi / 2);
    paintLabel(
      canvas,
      _len(length),
      Offset.zero,
      colors: colors,
      textStyle: textStyle,
      textScaler: textScaler,
      maxWidth: math.max(40, d.distance),
      halo: !on,
      chip: on,
    );
    canvas.restore();
  }

  void _dimensions(Canvas canvas, Rect wall, List<Item> items) {
    // Chaîne du bas : coins et bords des ouvertures.
    final marks = {0.0, face.length};
    for (final o in face.openings) {
      final (a, b) = face.span(o);
      marks.addAll([a, b]);
    }
    void chain(List<double> xs, double y, {bool on = false}) {
      xs.sort();
      for (var k = 0; k + 1 < xs.length; k++) {
        _dim(
          canvas,
          Offset(view.toScreen(Offset(xs[k], 0)).dx, y),
          Offset(view.toScreen(Offset(xs[k + 1], 0)).dx, y),
          xs[k + 1] - xs[k],
          on: on,
        );
      }
    }

    if (marks.length > 2) chain(marks.toList(), wall.bottom + 18);
    chain([0, face.length], wall.bottom + (marks.length > 2 ? 44 : 18));
    _dim(
      canvas,
      Offset(wall.left - 22, wall.bottom),
      Offset(wall.left - 22, wall.top),
      face.height,
    );

    // Élément choisi : distances aux coins, au plancher et au plafond.
    final (double, double, double, double) box;
    if (face.plan.openings[selection.opening] case final o?
        when face.has(o.wallId)) {
      final (a, b) = face.span(o);
      box = (a, b, o.sill.toDouble(), o.top.toDouble());
    } else if (items.where((i) => i.id == selection.item).firstOrNull
        case final i?) {
      final c = face.x(i.at.x.toDouble(), i.at.y.toDouble());
      final half = i.width.toDouble() / 2, z = i.elevation.toDouble();
      box = (c - half, c + half, z, z + i.height.toDouble());
    } else {
      return;
    }
    final (a, b, z0, z1) = box;
    chain([0, a, b, face.length], wall.top - 18, on: true);
    final x = view.toScreen(Offset((a + b) / 2, 0)).dx;
    final top = view.toScreen(Offset(0, z1)).dy;
    final bottom = view.toScreen(Offset(0, z0)).dy;
    _dim(canvas, Offset(x, wall.bottom), Offset(x, bottom), z0, on: true);
    _dim(
      canvas,
      Offset(x, top),
      Offset(x, wall.top),
      face.height - z1,
      on: true,
    );
  }

  @override
  bool shouldRepaint(ElevationPainter o) => true;
}
