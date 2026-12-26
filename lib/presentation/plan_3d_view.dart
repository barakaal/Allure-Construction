import 'dart:async';
import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import '../application/real_render.dart';
import 'format.dart';
import 'plan_canvas.dart';
import 'plan_painter.dart';
import 'real_view.dart';
import 'scene3d.dart';
import 'widgets.dart';

/// Vue 3D modifiable : mêmes outils, sélection et historique que le plan 2D.
class Plan3dView extends ConsumerStatefulWidget {
  const Plan3dView({
    super.key,
    required this.editor,
    required this.tools,
    required this.structure,
    this.padding = EdgeInsets.zero,
    this.shot,
    this.holes = const [],
    this.house,
    this.planId = '',
  });

  /// Maison autour du plan : les réseaux changent d'étage.
  final Building? house;
  final String planId;

  /// Trémies des escaliers du niveau inférieur.
  final List<List<(double, double)>> holes;
  final PlanEditor editor;
  final PlanTools tools;
  final bool structure;

  /// Zone à capturer pour partager l'image.
  final Key? shot;
  final EdgeInsets padding;
  @override
  ConsumerState<Plan3dView> createState() => _Plan3dViewState();
}

class _Plan3dViewState extends ConsumerState<Plan3dView>
    with SingleTickerProviderStateMixin {
  Camera3? _camera;
  Camera3? _orbit;
  Scene3? _finish, _framing;
  Building? _framed;
  Set<StructureLayer> _layers = {
    StructureLayer.walls,
    StructureLayer.connections,
  };
  bool _cut = true;
  bool _real = false;
  String? _part;

  /// Rôle isolé par la légende, et étape de montage affichée.
  MemberKind? _only;
  int? _step;
  Size _size = Size.zero;

  double _zoom = 1;
  bool _moved = false;

  PlanEditor get editor => widget.editor;
  PlanTools get tools => widget.tools;

  Scene3 get _scene {
    if (widget.structure) {
      if (_framing?.plan != editor.plan || !identical(_framed, widget.house)) {
        _framed = widget.house;
        _framing = Scene3.structure(
          editor.plan,
          structureModel(
            editor.plan,
            Params.validate(framingCommonParams, const {}),
            layers: _layers,
            networks: networksIn(widget.house, widget.planId, editor.plan),
            holes: widget.holes,
            onFoundation: (widget.house?.indexOf(widget.planId) ?? 0) <= 0,
            roof: () => _roof,
          ),
        );
      }
      return _framing!;
    }
    if (_finish?.plan != editor.plan) {
      _finish = Scene3.finish(editor.plan, _finish, widget.holes);
    }
    return _finish!;
  }

  RoofModel? get _roof {
    final h = widget.house, i = h?.indexOf(widget.planId) ?? -1;
    return i < 0
        ? roofModel(editor.plan)
        : h!.replace(widget.planId, editor.plan).roof(i);
  }

  Set<MemberKind>? get _kinds => !widget.structure
      ? null
      : _only != null
      ? {_only!}
      : _step == null
      ? null
      : membersAt(_step!);

  bool Function(Face3) get _visible => Scene3Painter.visibility(
    _scene,
    _camera!,
    cut: _cut && !widget.structure,
    kinds: _kinds,
  );

  @override
  void didUpdateWidget(Plan3dView old) {
    super.didUpdateWidget(old);
    if (old.holes != widget.holes) _finish = _framing = null;
    if (old.structure != widget.structure) {
      _part = null;
      if (widget.structure && _camera!.walking) _camera = _orbit;
    }
  }

  // ---- Mouvements de caméra

  late final _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..addListener(_fly);
  late Camera3 _from, _to;

  void _fly() => setState(
    () => _camera = Camera3.lerp(
      _from,
      _to,
      Curves.easeInOutCubic.transform(_flight.value),
    ),
  );

  /// Va vers [to] en douceur, ou d'un coup si les animations sont réduites.
  void _go(Camera3 to) {
    if (MediaQuery.disableAnimationsOf(context) ||
        to.walking != _camera!.walking) {
      _flight.stop();
      setState(() => _camera = to);
      return;
    }
    _from = _camera!;
    _to = to;
    _flight.forward(from: 0);
  }

  /// Vue visée, y compris pendant un déplacement.
  Camera3 get _aim => _flight.isAnimating ? _to : _camera!;

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  /// Petit côté libre sur grand côté de la vue.
  double get _aspect =>
      widget.padding.deflateSize(_size).shortestSide / _size.longestSide;

  // ---- Désignation

  V3 get _eye => _camera!.eye;

  V3? _ground(Offset at, [double z = 0]) =>
      _camera!.onPlane(at, _size, V3(0, 0, z), const V3(0, 0, 1));

  void _tap(Offset at) {
    final ray = _camera!.ray(at, _size);
    final hit = _scene.pick(_eye, ray, _visible);
    if (widget.structure) {
      setState(() => _part = hit?.$1.ref);
      return;
    }
    if (tools.draws) {
      final onWall =
          editor.tool == EditorTool.opening ||
          (editor.tool == EditorTool.item &&
              editor.itemModel!.mount == Mount.wall);
      final p = onWall ? hit?.$2 ?? _ground(at) : _ground(at);
      if (p != null) reportProblem(context, tools.tap(p.x, p.y, .25));
      return;
    }
    // Les petites poignées sont devant tout : elles l'emportent.
    final id = hit?.$1.ref, plan = editor.plan;
    if (plan.items.containsKey(id)) {
      editor.select(Selection(item: id));
    } else if (plan.openings.containsKey(id)) {
      editor.select(PlanTools.openingSelection(plan, id!));
    } else if (plan.walls.containsKey(id)) {
      // Pièce du côté touché.
      final n = hit!.$1.normal, q = hit.$2;
      final k = .1 / math.sqrt(n.dot(n));
      final side = plan.roomAt(
        Pt(fromDouble(q.x + n.x * k), fromDouble(q.y + n.y * k)),
      );
      editor.select(
        Selection(
          room: side?.id ?? plan.roomsOf(id!).firstOrNull?.id,
          wall: id,
        ),
      );
    } else {
      final g = _ground(at);
      final room = g == null
          ? null
          : plan.roomAt(Pt(fromDouble(g.x), fromDouble(g.y)));
      editor.select(Selection(room: room?.id));
    }
  }

  /// Plan de glissement d'une poignée : le sol, le mur, ou face à l'œil.
  (V3, V3) _surface(Handle h) {
    final plan = editor.plan, s = editor.selection;
    final o = plan.openings[s.opening], i = plan.items[s.item];
    final wall = plan.walls[o?.wallId ?? i?.wallId];
    final mural =
        o != null ||
        (i != null &&
            itemType(i.type).mount == Mount.wall &&
            h.kind != HandleKind.itemFront);
    if (mural && wall != null) {
      final n = (plan.end(wall) - plan.start(wall)).unit.left;
      return (h.at, V3(n.x.toDouble(), n.y.toDouble(), 0));
    }
    if (h.kind.vertical) {
      final e = _camera!.toEye;
      return (h.at, V3(e.x, e.y, 0));
    }
    return (h.at, const V3(0, 0, 1));
  }

  Handle? _handleAt(Offset at) => handleAt(
    editor.plan,
    editor.selection,
    at,
    (v) => _camera!.project(v, _size),
    show: (_) => true,
  );

  (V3, V3)? _plane;

  bool _grab(Offset at) {
    if (widget.structure || editor.selection.isEmpty) return false;
    var h = _handleAt(at);
    if (h == null) {
      final hit = _scene.pick(_eye, _camera!.ray(at, _size), _visible);
      final id = editor.selection.id, plan = editor.plan;
      if (hit != null && hit.$1.ref == id) {
        h = Handle(HandleKind.body, hit.$2);
      } else if (editor.selection.wall == null &&
          plan.rooms.containsKey(id) &&
          (hit == null || !plan.walls.containsKey(hit.$1.ref))) {
        final g = _ground(at);
        if (g != null &&
            plan.roomAt(Pt(fromDouble(g.x), fromDouble(g.y)))?.id == id) {
          h = Handle(HandleKind.body, g);
        }
      }
    }
    if (h == null) return false;
    _plane = _surface(h);
    final from = _camera!.onPlane(at, _size, _plane!.$1, _plane!.$2);
    if (from == null) return false;
    tools.grab(h, from);
    return true;
  }

  void _dragTo(Offset at) {
    final to = _camera!.onPlane(at, _size, _plane!.$1, _plane!.$2);
    if (to == null) return;
    String? other;
    final o = editor.selection.opening;
    final i = editor.plan.items[editor.selection.item];
    final mural = i != null && itemType(i.type).mount == Mount.wall;
    if (tools.handle!.kind == HandleKind.body && (o != null || mural)) {
      // Le doigt peut passer sur un autre mur, visible à l'écran.
      final hit = _scene.pick(
        _eye,
        _camera!.ray(at, _size),
        _visible,
        (f) => f.kind == FaceKind.wall,
      );
      final own = i?.wallId ?? editor.plan.openings[o]?.wallId;
      final started = editor.committed.items[i?.id]?.wallId;
      if (hit != null &&
          (hit.$1.ref != own || (started != null && started != own))) {
        other = hit.$1.ref;
        if (mural) {
          // Le centre de l'objet vient sous le doigt.
          final from = editor.committed.items[i.id]!;
          final mid = from.elevation + from.height / rat(2);
          final centre = V3(
            from.at.x.toDouble(),
            from.at.y.toDouble(),
            mid.toDouble(),
          );
          tools.drag(hit.$2 - (centre - tools.grabbed));
          return;
        }
        tools.drag(hit.$2, wallId: other);
        return;
      }
    }
    tools.drag(to);
  }

  // ---- Gestes

  final _touch = TouchPoint();

  RealSubject? _subject;

  /// Scène réaliste de la vue actuelle; la même tant que rien ne change.
  RealSubject get _realSubject {
    final c = _camera!, inside = c.walking;
    final next = RealSubject(
      editor.plan,
      closed: inside,
      hidden: inside || !_cut ? const {} : _scene.cutWalls(c.eye),
      holes: widget.holes,
      mood: realSettings.mood,
      lights: realSettings.lights,
    );
    return _subject != null && _subject!.same(next) && _subject!.sees(next)
        ? _subject!
        : _subject = next;
  }

  void _start(ScaleStartDetails d) {
    _flight.stop();
    _zoom = 1;
    _moved = false;
    if (d.pointerCount != 1) return;
    final at = _touch.at;
    if (at == null) return;
    if (tools.draws && !widget.structure) {
      if (editor.tool == EditorTool.outline) return;
      final g = _ground(at);
      if (g != null) {
        tools.begin(g.x, g.y);
        _moved = true;
      }
      return;
    }
    _grab(at);
  }

  void _update(ScaleUpdateDetails d) {
    if (tools.dragging) {
      _dragTo(d.localFocalPoint);
      return;
    }
    if (_moved && d.pointerCount == 1) {
      final g = _ground(d.localFocalPoint);
      if (g != null) tools.draw(g.x, g.y, .25);
      return;
    }
    setState(() {
      if (d.pointerCount > 1) {
        _camera = _camera!.zoom(d.scale / _zoom).pan(d.focalPointDelta, _size);
        _zoom = d.scale;
      } else {
        _camera = _camera!.orbit(d.focalPointDelta);
      }
    });
  }

  void _end(ScaleEndDetails d) {
    // Un second doigt posé en cours de route annule le tracé.
    final keep = d.pointerCount == 0;
    if (tools.dragging) {
      final problem = editor.previewing ? null : editor.problem;
      tools.drop(keep: keep);
      if (keep) reportProblem(context, problem);
    } else if (_moved) {
      reportProblem(context, tools.finish(keep: keep));
    }
    _moved = false;
  }

  void _walk() => setState(() {
    if (_camera!.walking) {
      _camera = _orbit;
      return;
    }
    final plan = editor.plan;
    final room =
        plan.rooms[editor.selection.room] ?? plan.rooms.values.firstOrNull;
    if (room == null) return;
    final c = RoomCenter.of(plan, room);
    _orbit = _camera;
    editor.select(Selection.none);
    // Départ au bout de la pièce, face à sa longueur.
    final pts = plan.interior(room).points.map(toOffset);
    var box = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final along = box.width >= box.height;
    final end = along
        ? Offset(box.left + .3, c.dy)
        : Offset(c.dx, box.top + .3);
    final inside =
        plan.roomAt(Pt(fromDouble(end.dx), fromDouble(end.dy)))?.id == room.id;
    final at = inside ? end : c;
    _camera = Camera3(
      target: V3(at.dx, at.dy, Camera3.eyeHeight),
      yaw: along ? -math.pi / 2 : 0,
      pitch: .15,
      walking: true,
    );
  });

  void _overlay(
    Canvas canvas,
    Size size,
    PlanColors colors,
    TextStyle style,
    TextScaler scaler,
  ) {
    Offset? at(V3 p) => _camera!.project(p, size);
    if (!widget.structure &&
        !_real &&
        !_camera!.walking &&
        editor.selection.isEmpty &&
        !tools.draws) {
      for (final r in editor.plan.rooms.values) {
        final c = RoomCenter.of(editor.plan, r);
        if (at(V3(c.dx, c.dy, 0)) case final p?) {
          paintLabel(
            canvas,
            r.name,
            p,
            colors: colors,
            textStyle: style,
            textScaler: scaler,
            bold: true,
            halo: true,
          );
        }
      }
    }
    final color = editor.problem != null ? colors.refused : colors.accent;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (final (pts, closed) in [
      (editor.draft, editor.draft.length > 2),
      (editor.points, false),
    ]) {
      final p = [
        for (final q in pts) ?at(V3(q.x.toDouble(), q.y.toDouble(), 0)),
      ];
      if (p.length > 1) canvas.drawPath(Path()..addPolygon(p, closed), line);
      if (!closed) {
        for (final q in p) {
          drawHandle(canvas, q, colors, radius: 8);
        }
      }
    }
    if (widget.structure) return;
    for (final (h, p) in placeHandles(
      editor.plan,
      editor.selection,
      at,
      show: (_) => true,
    )) {
      drawHandle(canvas, p, colors, icon: h.kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final theme = Theme.of(context), colors = planColors(theme.colorScheme);
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        _camera ??= Camera3.fit(editor.plan, aspect: _aspect);
        final scene = _scene, plan = editor.plan;
        final part = widget.structure ? scene.structure!.parts[_part] : null;
        void overlay(Canvas c, Size s) => _overlay(
          c,
          s,
          colors,
          DefaultTextStyle.of(context).style,
          MediaQuery.textScalerOf(context),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                label: l.view3dLabel(plan.rooms.length, plan.walls.length),
                image: true,
                child: Listener(
                  onPointerDown: _touch.down,
                  onPointerUp: _touch.up,
                  onPointerCancel: _touch.up,
                  onPointerSignal: (s) {
                    if (s is PointerScrollEvent) {
                      setState(
                        () => _camera = _camera!.zoom(
                          s.scrollDelta.dy > 0 ? .9 : 1.1,
                        ),
                      );
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onTapUp: (d) => _tap(d.localPosition),
                    onScaleStart: _start,
                    onScaleUpdate: _update,
                    onScaleEnd: _end,
                    child: RepaintBoundary(
                      key: widget.shot,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            size: Size.infinite,
                            painter: Scene3Painter(
                              scene: scene,
                              camera: _camera!,
                              selected: {
                                ?(widget.structure
                                    ? _part
                                    : editor.selection.id),
                              },
                              accent: colors.accent,
                              dark: theme.brightness == Brightness.dark,
                              cut: _cut && !widget.structure,
                              kinds: _kinds,
                              overlay: _real ? null : overlay,
                            ),
                          ),
                          if (_real && !widget.structure) ...[
                            ListenableBuilder(
                              listenable: realSettings,
                              builder: (_, _) => RealLayer(
                                camera: _camera!,
                                subject: _realSubject,
                                size: _size,
                              ),
                            ),
                            CustomPaint(painter: _OverlayPainter(overlay)),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: widget.padding.top + 4,
              child: _controls(context),
            ),
            if (!widget.structure && !tools.draws)
              Positioned(
                left: 8,
                top: widget.padding.top + 4,
                right: 64,
                child: RealSwitch(
                  real: _real,
                  onChanged: (v) => setState(() => _real = v),
                ),
              ),
            if (_camera!.walking)
              Positioned(
                left: 12,
                bottom: widget.padding.bottom + 12,
                child: _WalkPad(
                  onStep: (m) => setState(
                    () => _camera = walkStep(editor.plan, _camera!, m),
                  ),
                  onTurn: (a) => setState(
                    () => _camera = _camera!.copyWith(yaw: _camera!.yaw + a),
                  ),
                ),
              ),
            if (widget.structure)
              Positioned(
                left: 8,
                right: 8,
                bottom: widget.padding.bottom + 8,
                child: _StructurePanel(
                  model: scene.structure!,
                  part: part,
                  fmt: fmt,
                  layers: _layers,
                  onLayers: (v) => setState(() {
                    _layers = v;
                    _framing = null;
                    _part = null;
                    _only = null;
                  }),
                  only: _only,
                  onOnly: (k) => setState(() {
                    _only = k;
                    _part = null;
                  }),
                  step: _step,
                  onStep: (i) => setState(() {
                    _step = i;
                    _only = null;
                    _part = null;
                  }),
                  onClose: () => setState(() {
                    _part = null;
                    _only = null;
                  }),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _controls(BuildContext context) {
    final l = context.l;
    Widget button(
      IconData icon,
      String text,
      VoidCallback f, {
      bool on = false,
    }) => IconButton(
      tooltip: text,
      isSelected: on,
      icon: Icon(icon),
      onPressed: f,
    );
    return ToolSurface(
      child: Column(
        children: [
          button(
            Icons.center_focus_strong,
            l.fitView,
            () => _go(Camera3.fit(editor.plan, aspect: _aspect)),
          ),
          if (!_camera!.walking) ...[
            button(Icons.map_outlined, l.topView, () {
              final top = _aim.pitch > 1.5;
              _go(
                _aim.copyWith(
                  pitch: top ? .85 : math.pi / 2 - .001,
                  yaw: top ? -.6 : 0,
                ),
              );
            }),
            button(
              Icons.rotate_right,
              l.rotateRight,
              () => _go(_aim.copyWith(yaw: _aim.yaw - math.pi / 4)),
            ),
            if (!widget.structure)
              button(
                Icons.flip_to_front,
                l.hideWalls,
                () => setState(() => _cut = !_cut),
                on: _cut,
              ),
          ],
          if (!widget.structure)
            button(
              Icons.directions_walk,
              l.walkMode,
              _walk,
              on: _camera!.walking,
            ),
        ],
      ),
    );
  }
}

class _OverlayPainter extends CustomPainter {
  const _OverlayPainter(this.draw);
  final void Function(Canvas canvas, Size size) draw;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);
  @override
  bool shouldRepaint(_OverlayPainter old) => true;
}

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

class _WalkPad extends StatelessWidget {
  const _WalkPad({required this.onStep, required this.onTurn});
  final void Function(double metres) onStep;
  final void Function(double radians) onTurn;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    Widget b(IconData i, String t, void Function(double k) f) =>
        _HoldButton(icon: i, label: t, onStep: f);
    return ToolSurface(
      child: Column(
        children: [
          b(Icons.arrow_upward, l.forward, (k) => onStep(.5 * k)),
          Row(
            children: [
              b(Icons.turn_left, l.turnLeft, (k) => onTurn(.35 * k)),
              b(Icons.arrow_downward, l.backward, (k) => onStep(-.5 * k)),
              b(Icons.turn_right, l.turnRight, (k) => onTurn(-.35 * k)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un toucher fait un pas; maintenir le bouton avance en continu.
class _HoldButton extends StatefulWidget {
  const _HoldButton({
    required this.icon,
    required this.label,
    required this.onStep,
  });
  final IconData icon;
  final String label;

  /// Reçoit la fraction de pas à faire.
  final void Function(double fraction) onStep;
  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _timer;
  bool _held = false;

  void _press(PointerDownEvent _) {
    _held = false;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 220), () {
      _held = true;
      _timer = Timer.periodic(
        const Duration(milliseconds: 16),
        (_) => widget.onStep(.055),
      );
    });
  }

  void _release([PointerEvent? _]) => _timer?.cancel();

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _press,
    onPointerUp: _release,
    onPointerCancel: _release,
    child: IconButton(
      tooltip: widget.label,
      icon: Icon(widget.icon),
      onPressed: () => _held ? _held = false : widget.onStep(1),
    ),
  );
}

/// Couches, légende et fiche de la pièce touchée.
class _StructurePanel extends StatelessWidget {
  const _StructurePanel({
    required this.model,
    required this.part,
    required this.fmt,
    required this.layers,
    required this.onLayers,
    required this.only,
    required this.onOnly,
    required this.step,
    required this.onStep,
    required this.onClose,
  });
  final StructureModel model;
  final StructurePart? part;
  final Fmt fmt;
  final Set<StructureLayer> layers;
  final ValueChanged<Set<StructureLayer>> onLayers;
  final MemberKind? only;
  final ValueChanged<MemberKind?> onOnly;
  final int? step;
  final ValueChanged<int?> onStep;

  /// Étapes qui ont des pièces dans les couches affichées.
  List<int> get _steps => [
    for (final (i, s) in assemblySteps.indexed)
      if (s.$3.any((k) => model.count(k) > 0)) i,
  ];
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l = context.l, t = Theme.of(context).textTheme, p = part;
    final kind = p?.kind ?? only;
    return ToolSurface(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (kind != null) ...[
              Row(
                children: [
                  _Dot(memberColors[kind]!),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        context.bi(memberInfo[kind]!.$1),
                        if (p == null) l.pieceCount(model.count(kind)),
                        if (p != null && p.plies > 1) '× ${p.plies}',
                        if (p?.length != null) fmt.length(p!.length!),
                        if (p == null && !model.length(kind).isZero)
                          fmt.length(model.length(kind)),
                      ].join(' · '),
                      style: t.titleSmall,
                    ),
                  ),
                  if (p != null)
                    IconButton(
                      tooltip: l.showOnly(context.bi(memberInfo[kind]!.$1)),
                      icon: const Icon(Icons.filter_center_focus),
                      onPressed: () => onOnly(kind),
                    ),
                  IconButton(
                    tooltip: l.close,
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
              Text(context.bi(memberInfo[kind]!.$2)),
              if (joints[kind] case final j?) ...[
                const SizedBox(height: 4),
                Text(
                  context.bi(j.text),
                  style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(context.bi(j.source.label), style: t.bodySmall),
              ],
              const SizedBox(height: 8),
            ] else if (step != null)
              _assembly(context)
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final k in memberColors.keys)
                      if (k != MemberKind.nail && model.count(k) > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: TextButton.icon(
                            onPressed: () => onOnly(k),
                            icon: _Dot(memberColors[k]!),
                            label: Text(context.bi(memberInfo[k]!.$1)),
                          ),
                        ),
                  ],
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_steps.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        avatar: const Icon(Icons.stairs_outlined, size: 18),
                        showCheckmark: false,
                        label: Text(l.assembly),
                        selected: step != null,
                        onSelected: (on) => onStep(on ? _steps.first : null),
                      ),
                    ),
                  for (final k in StructureLayer.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(context.bi(k.label)),
                        selected: layers.contains(k),
                        onSelected: (on) => onLayers(
                          on ? {...layers, k} : ({...layers}..remove(k)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber, size: 16),
                const SizedBox(width: 6),
                Expanded(child: Text(l.structureNotice, style: t.bodySmall)),
              ],
            ),
            for (final w in model.warnings.take(3))
              Text(context.bi(w), style: t.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _assembly(BuildContext context) {
    final l = context.l, t = Theme.of(context).textTheme, all = _steps;
    // La dernière étape montre tout : clouage et réseaux compris.
    final at = all.where((i) => i <= step!).length - 1;
    final done = step! >= assemblySteps.length;
    final (name, how, _) = assemblySteps[all[at < 0 ? 0 : at]];
    return Row(
      children: [
        IconButton(
          tooltip: l.previousStep,
          icon: const Icon(Icons.chevron_left),
          onPressed: done
              ? () => onStep(all.last)
              : at > 0
              ? () => onStep(all[at - 1])
              : null,
        ),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.assemblyStep(
                    done ? all.length + 1 : at + 1,
                    all.length + 1,
                    done
                        ? context.bi(StructureLayer.connections.label)
                        : context.bi(name),
                  ),
                  style: t.titleSmall,
                ),
                Text(context.bi(done ? memberInfo[MemberKind.nail]!.$2 : how)),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: l.nextStep,
          icon: const Icon(Icons.chevron_right),
          onPressed: done
              ? null
              : () => onStep(
                  at + 1 < all.length ? all[at + 1] : assemblySteps.length,
                ),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: const Color(0x55000000)),
    ),
  );
}
