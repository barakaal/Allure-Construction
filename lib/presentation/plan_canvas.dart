import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import 'format.dart';
import 'plan_painter.dart';
import 'widgets.dart';

PlanColors planColors(ColorScheme c) => PlanColors(
  room: c.surface,
  wall: c.brightness == Brightness.light
      ? const Color(0xFF33424F)
      : const Color(0xFFC4CFD9),
  accent: c.secondary,
  onAccent: c.onSecondary,
  grid: c.outlineVariant.withValues(alpha: .35),
  text: c.onSurface,
  device: c.brightness == Brightness.light
      ? const Color(0xFF1F5FA8)
      : const Color(0xFF9CC7F2),
  refused: c.error,
  handle: c.surface,
  tint: c.brightness == Brightness.light ? .55 : .28,
);

/// Affiche la raison pour laquelle un geste n'a rien modifié.
void reportProblem(BuildContext context, Bi? problem) {
  if (problem == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(context.bi(problem)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
}

/// Réseaux de [plan], reliés aux autres niveaux de la maison.
Networks networksIn(Building? house, String id, Plan plan) => networksOf(
  plan,
  within: house == null ? null : Storeys.of(house, id, plan),
);

/// Fond flottant des barres d'outils posées sur le dessin.
class ToolSurface extends StatelessWidget {
  const ToolSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 3,
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// Point réellement touché au début d'un geste à un doigt.
///
/// Le détecteur ne signale un geste qu'après une vingtaine de pixels : sans ce
/// repère, on saisirait à côté et l'élément resterait en retard sur le doigt.
class TouchPoint {
  int _fingers = 0;

  /// `null` après un geste à deux doigts : le doigt restant ne saisit rien.
  Offset? at;

  void down(PointerDownEvent e) =>
      at = _fingers++ == 0 ? e.localPosition : null;

  void up(PointerEvent _) => _fingers--;
}

/// Dessin 2D. Un doigt choisit, déplace, étire ou trace selon l'outil; deux
/// doigts déplacent et zooment toujours la vue.
class PlanCanvas extends ConsumerStatefulWidget {
  const PlanCanvas({
    super.key,
    required this.editor,
    required this.tools,
    this.padding = EdgeInsets.zero,
    this.onEditSide,
    this.shot,
    this.under,
    this.house,
    this.planId = '',
  });

  /// Niveau du dessous, à montrer en filigrane.
  final Plan? under;

  /// Maison autour du plan : les réseaux changent d'étage.
  final Building? house;
  final String planId;

  /// Zone à capturer pour partager l'image.
  final Key? shot;
  final PlanEditor editor;
  final PlanTools tools;

  /// Zones couvertes par les barres flottantes.
  final EdgeInsets padding;

  /// Cote touchée : pièce et mur concernés.
  final void Function(String room, String wall)? onEditSide;
  @override
  ConsumerState<PlanCanvas> createState() => _PlanCanvasState();
}

class _PlanCanvasState extends ConsumerState<PlanCanvas> {
  PlanViewport? _view;
  PlanScene? _scene;
  Size _size = Size.zero;
  EdgeInsets _padding = EdgeInsets.zero;
  double _zoom = 1;
  bool _drawing = false, _ghost = true;
  PlanScene? _under;
  bool _wired = false;
  (Plan, Building?, Networks)? _net;

  Networks? get networks {
    if (!_wired || editor.previewing) return null;
    final plan = editor.plan, house = widget.house;
    if (_net?.$1 != plan || !identical(_net?.$2, house)) {
      _net = (plan, house, networksIn(house, widget.planId, plan));
    }
    return _net!.$3;
  }

  PlanScene? get under => widget.under == null || !_ghost
      ? null
      : _under?.plan == widget.under
      ? _under
      : _under = PlanScene(widget.under!);

  PlanEditor get editor => widget.editor;
  PlanTools get tools => widget.tools;

  PlanScene get scene =>
      _scene?.plan == editor.plan ? _scene! : _scene = PlanScene(editor.plan);

  PlanViewport _fit() => PlanViewport.fit(
    editor.plan.rooms.isEmpty && under != null ? under!.bounds : scene.bounds,
    _size,
    padding: widget.padding + const EdgeInsets.all(40),
  );

  double get _reach => 18 / _view!.scale;
  V3 _v3(Offset screen) {
    final w = _view!.toWorld(screen);
    return V3(w.dx, w.dy, 0);
  }

  void _tap(Offset at) {
    final v = _view!, w = v.toWorld(at);
    if (tools.draws) {
      reportProblem(context, tools.tap(w.dx, w.dy, _reach));
      return;
    }
    // Une cote de la pièce choisie se modifie en la touchant.
    final s = editor.selection;
    for (final r in scene.rooms) {
      if (r.room.id != s.room || s.wall != null || s.item != null) continue;
      for (final (a, b, _, wall) in r.sides) {
        final label = sideLabel(v, a, b, inset: scene.outside(wall, v));
        if (label != null && (label.$1 - at).distance < 18) {
          widget.onEditSide?.call(r.room.id, wall);
          return;
        }
      }
    }
    editor.select(scene.hit(w, 16 / v.scale));
  }

  final _touch = TouchPoint();

  void _start(ScaleStartDetails d) {
    _zoom = 1;
    _drawing = false;
    if (d.pointerCount != 1) return;
    final at = _touch.at;
    if (at == null) return;
    final w = _view!.toWorld(at);
    if (tools.draws) {
      if (editor.tool == EditorTool.outline) return;
      tools.begin(w.dx, w.dy);
      _drawing = true;
      return;
    }
    var best = handleAt(
      editor.plan,
      editor.selection,
      at,
      (v) => _view!.toScreen(Offset(v.x, v.y)),
      show: (k) => !k.vertical,
    );
    if (best == null) {
      final s = editor.selection, under = scene.hit(w, 16 / _view!.scale);
      if (!s.isEmpty && under.id == s.id) {
        best = Handle(HandleKind.body, _v3(at));
      }
    }
    // L'écart part de la poignée visée : elle ne saute pas sous le doigt.
    if (best != null) tools.grab(best, _v3(at));
  }

  void _update(ScaleUpdateDetails d) {
    if (tools.dragging && d.pointerCount == 1) {
      tools.drag(_v3(d.localFocalPoint));
      return;
    }
    if (_drawing && d.pointerCount == 1) {
      final w = _view!.toWorld(d.localFocalPoint);
      tools.draw(w.dx, w.dy, _reach);
      return;
    }
    setState(() {
      _view = _view!.adjust(
        d.scale / _zoom,
        d.localFocalPoint,
        d.focalPointDelta,
      );
      _zoom = d.scale;
    });
  }

  void _end(ScaleEndDetails d) {
    // Un second doigt posé en cours de route annule le tracé.
    final keep = d.pointerCount == 0;
    if (tools.dragging) {
      final problem = editor.previewing ? null : editor.problem;
      tools.drop(keep: keep);
      if (keep) reportProblem(context, problem);
    } else if (_drawing) {
      reportProblem(context, tools.finish(keep: keep));
    }
    _drawing = false;
  }

  @override
  Widget build(BuildContext context) {
    final fmt = fmtOf(context, ref), l = context.l;
    return LayoutBuilder(
      builder: (context, box) {
        if (_view == null || _size != box.biggest) {
          _size = box.biggest;
          _padding = widget.padding;
          _view = _fit();
        } else if (_padding != widget.padding) {
          // Barre apparue ou disparue : le dessin ne bouge pas.
          _padding = widget.padding;
        }
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                label: l.planCanvas,
                hint: l.planCanvasHint,
                child: Listener(
                  onPointerDown: _touch.down,
                  onPointerUp: _touch.up,
                  onPointerCancel: _touch.up,
                  onPointerSignal: (s) {
                    if (s is PointerScrollEvent) {
                      setState(
                        () => _view = _view!.adjust(
                          s.scrollDelta.dy > 0 ? 0.9 : 1.1,
                          s.localPosition,
                          Offset.zero,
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
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: PlanPainter(
                          scene: scene,
                          under: under,
                          networks: networks,
                          view: _view!,
                          selection: editor.selection,
                          fmt: fmt,
                          draftLabel: l.draft,
                          textStyle: DefaultTextStyle.of(context).style,
                          textScaler: MediaQuery.textScalerOf(context),
                          colors: planColors(Theme.of(context).colorScheme),
                          draft: editor.draft,
                          points: editor.points,
                          ink: editor.ink,
                          anchor: editor.anchor,
                          refused: editor.problem != null,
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
                child: Column(
                  children: [
                    IconButton(
                      tooltip: l.fitView,
                      icon: const Icon(Icons.center_focus_strong),
                      onPressed: () => setState(() => _view = _fit()),
                    ),
                    if (editor.plan.items.isNotEmpty)
                      IconButton(
                        tooltip: l.showNetworks,
                        isSelected: _wired,
                        icon: const Icon(Icons.cable),
                        onPressed: () => setState(() => _wired = !_wired),
                      ),
                    if (widget.under != null)
                      IconButton(
                        tooltip: l.showBelow,
                        isSelected: _ghost,
                        icon: const Icon(Icons.layers_outlined),
                        selectedIcon: const Icon(Icons.layers),
                        onPressed: () => setState(() => _ghost = !_ghost),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
