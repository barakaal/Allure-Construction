import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_ops.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'param_form.dart';
import 'plan_painter.dart';
import 'theme.dart';
import 'widgets.dart';

ParamSpec thicknessParam() => lengthParam(
  'thickness',
  'Épaisseur totale des murs',
  'Total wall thickness',
  fallback: ('9/2', Unit.inch),
  imperial: Unit.inch,
  metric: Unit.millimetre,
  source: ParamSource.hypothesis,
);

class PlanEditorPage extends ConsumerStatefulWidget {
  const PlanEditorPage({
    super.key,
    required this.projectId,
    required this.planId,
  });
  final String projectId, planId;
  @override
  ConsumerState<PlanEditorPage> createState() => _PlanEditorPageState();
}

class _PlanEditorPageState extends ConsumerState<PlanEditorPage> {
  PlanEditor? _editor;
  String _name = '';
  bool _archived = false, _missing = false;
  Future<void> _writes = Future.value();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _writes;
    final row = await ref.read(repositoryProvider).loadPlan(widget.planId);
    if (!mounted) return;
    setState(() {
      _editor?.dispose();
      _editor = null;
      _missing = row == null;
      if (row == null) return;
      _name = row.name;
      _archived = false;
      _editor = PlanEditor(row.plan, onCommit: _commit);
    });
  }

  /// Écritures en série; la première de la séance archive l'état d'origine.
  void _commit(Plan plan) {
    final repo = ref.read(repositoryProvider);
    final reason = _archived ? null : context.l.revisionBeforeEdit;
    _archived = true;
    _writes = _writes.then(
      (_) => repo.savePlan(widget.planId, plan, revision: reason),
    );
  }

  @override
  void dispose() {
    _editor?.dispose();
    super.dispose();
  }

  Future<void> _open(String path) async {
    await _writes;
    if (!mounted) return;
    await context.push(
      '/project/${widget.projectId}/plan/${widget.planId}/$path',
    );
    // Le relevé peut avoir modifié le plan.
    if (mounted && path == 'scan') await _load();
  }

  Future<void> _revisions() async {
    await _writes;
    if (!mounted) return;
    final chosen = await showModalBottomSheet<RevisionPick>(
      context: context,
      showDragHandle: true,
      builder: (_) => _RevisionsSheet(widget.planId),
    );
    if (chosen == null || !mounted) return;
    _editor!.apply((_) => chosen.plan);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, editor = _editor;
    if (editor == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _missing
              ? Text(l.planMissing)
              : const CircularProgressIndicator(),
        ),
      );
    }
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(_name),
          actions: [
            IconButton(
              tooltip: l.undo,
              style: barActionStyle,
              icon: const Icon(Icons.undo),
              onPressed: editor.canUndo ? editor.undo : null,
            ),
            IconButton(
              tooltip: l.redo,
              style: barActionStyle,
              icon: const Icon(Icons.redo),
              onPressed: editor.canRedo ? editor.redo : null,
            ),
            IconButton(
              tooltip: l.view3d,
              style: barActionStyle,
              icon: const Icon(Icons.view_in_ar_outlined),
              onPressed: editor.plan.rooms.isEmpty ? null : () => _open('3d'),
            ),
            PopupMenuButton<VoidCallback>(
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _open('scan'), child: Text(l.scan)),
                PopupMenuItem(value: _revisions, child: Text(l.revisions)),
              ],
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 840;
            final canvas = PlanCanvas(editor: editor);
            final panel = PlanPanel(editor: editor);
            return wide
                ? Row(
                    children: [
                      Expanded(child: canvas),
                      SizedBox(width: 360, child: panel),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(flex: 5, child: canvas),
                      Expanded(flex: 4, child: panel),
                    ],
                  );
          },
        ),
      ),
    );
  }
}

typedef RevisionPick = ({Plan plan});

class _RevisionsSheet extends ConsumerWidget {
  const _RevisionsSheet(this.planId);
  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    final rows = ref.watch(revisionsProvider(planId)).value ?? const [];
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text(l.revisions), subtitle: Text(l.revisionsHint)),
          if (rows.isEmpty) ListTile(title: Text(l.noRevisions)),
          for (final r in rows)
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(r.reason),
              subtitle: Text(fmt.date(r.createdAt)),
              trailing: TextButton(
                onPressed: () => Navigator.pop(context, (plan: r.plan)),
                child: Text(l.restore),
              ),
            ),
        ],
      ),
    );
  }
}

/// Zone de dessin : toucher pour choisir, glisser le mur choisi ou ses coins,
/// sinon déplacer et zoomer la vue.
class PlanCanvas extends ConsumerStatefulWidget {
  const PlanCanvas({super.key, required this.editor});
  final PlanEditor editor;
  @override
  ConsumerState<PlanCanvas> createState() => _PlanCanvasState();
}

class _PlanCanvasState extends ConsumerState<PlanCanvas> {
  PlanViewport? _view;
  PlanScene? _scene;
  Size _size = Size.zero;

  Offset? _dragFrom;
  String? _dragNode;
  double _zoom = 1;

  PlanScene get scene => _scene?.plan == widget.editor.plan
      ? _scene!
      : _scene = PlanScene(widget.editor.plan);

  void _tap(Offset p) {
    final v = _view!;
    widget.editor.select(scene.hit(v.toWorld(p), 16 / v.scale));
  }

  void _start(ScaleStartDetails d) {
    _zoom = 1;
    _dragFrom = null;
    _dragNode = null;
    final e = widget.editor, wall = e.plan.walls[e.selection.wall];
    if (d.pointerCount != 1 || wall == null || e.selection.opening != null) {
      return;
    }
    final v = _view!, p = d.localFocalPoint;
    final (a, b, t) = scene.walls[wall.id]!;
    for (final (id, at) in [(wall.a, a), (wall.b, b)]) {
      if ((view(at) - p).distance < 24) _dragNode = id;
    }
    if (_dragNode != null ||
        distanceToSegment(v.toWorld(p), a, b) < t / 2 + 20 / v.scale) {
      _dragFrom = v.toWorld(p);
    }
  }

  Offset view(Offset world) => _view!.toScreen(world);

  /// Aimantation au pouce ou au centimètre.
  Rational _snap(double metres, bool imperial) {
    final step = Quantity.of(1, imperial ? Unit.inch : Unit.centimetre).si;
    return roundTo(fromDouble(metres) / step, 0) * step;
  }

  void _update(ScaleUpdateDetails d, bool imperial) {
    final from = _dragFrom, e = widget.editor;
    if (from != null && d.pointerCount == 1) {
      final delta = _view!.toWorld(d.localFocalPoint) - from;
      final node = _dragNode;
      if (node != null) {
        final move = Pt(_snap(delta.dx, imperial), _snap(delta.dy, imperial));
        e.preview((p) => p.moveNode(node, p.nodes[node]! + move));
      } else {
        final id = e.selection.wall!;
        e.preview((p) {
          final w = p.walls[id]!, n = (p.end(w) - p.start(w)).unit.left;
          final along = delta.dx * n.x.toDouble() + delta.dy * n.y.toDouble();
          return p.moveWall(id, n * _snap(along, imperial));
        });
      }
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

  void _end() {
    if (_dragFrom != null) widget.editor.endPreview(keep: true);
    _dragFrom = null;
  }

  @override
  Widget build(BuildContext context) {
    final fmt = fmtOf(context, ref), l = context.l;
    final c = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        if (_view == null || _size != box.biggest) {
          _size = box.biggest;
          _view = PlanViewport.fit(scene.bounds, _size);
        }
        return Stack(
          children: [
            Semantics(
              label: l.planCanvas,
              hint: l.planCanvasHint,
              child: Listener(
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
                  onScaleUpdate: (d) => _update(d, fmt.imperial),
                  onScaleEnd: (_) => _end(),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: PlanPainter(
                      scene: scene,
                      view: _view!,
                      selection: widget.editor.selection,
                      fmt: fmt,
                      draftLabel: l.draft,
                      textStyle: DefaultTextStyle.of(context).style,
                      textScaler: MediaQuery.textScalerOf(context),
                      colors: PlanColors(
                        room: c.surface,
                        selectedRoom: c.secondaryContainer,
                        wall: c.onSurfaceVariant,
                        accent: c.secondary,
                        grid: c.outlineVariant.withValues(alpha: 0.4),
                        text: c.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: IconButton.filledTonal(
                tooltip: l.fitView,
                icon: const Icon(Icons.fit_screen),
                onPressed: () => setState(
                  () => _view = PlanViewport.fit(scene.bounds, _size),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Panneau d'édition. Tout ce que permet le dessin y est accessible par
/// listes et champs, y compris au lecteur d'écran.
class PlanPanel extends ConsumerWidget {
  const PlanPanel({super.key, required this.editor});
  final PlanEditor editor;

  Plan get plan => editor.plan;

  void _try(BuildContext context, Plan Function(Plan) f) =>
      guard(context, () async => editor.apply(f));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = editor.selection, fmt = fmtOf(context, ref);
    final room = plan.rooms[s.room];
    final List<Widget> children;
    if (s.opening != null && plan.openings.containsKey(s.opening)) {
      children = _opening(context, plan.openings[s.opening]!, fmt);
    } else if (s.wall != null && room != null) {
      children = _wall(context, room, plan.walls[s.wall]!, fmt);
    } else if (room != null) {
      children = _room(context, room, fmt);
    } else {
      children = _overview(context, fmt);
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(
        key: ValueKey((s.room, s.wall, s.opening)),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: children,
      ),
    );
  }

  Widget _title(BuildContext context, String text, Selection back) => Row(
    children: [
      IconButton(
        tooltip: context.l.back,
        icon: const Icon(Icons.arrow_back),
        onPressed: () => editor.select(back),
      ),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
    ],
  );

  Widget _value(String k, String v, {VoidCallback? onTap}) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(k),
    subtitle: Text(v),
    trailing: onTap == null ? null : const Icon(Icons.edit_outlined),
    onTap: onTap,
  );

  // ---- Vue d'ensemble

  List<Widget> _overview(BuildContext context, Fmt fmt) {
    final l = context.l;
    return [
      SectionTitle(l.rooms),
      if (plan.rooms.isEmpty) Text(l.noRooms),
      for (final r in plan.rooms.values)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.crop_square),
          title: Text(r.name),
          subtitle: Text(
            [
              fmt.area(RoomTakeoff.of(plan, r).floorArea),
              if (r.status == RoomStatus.draft) l.draft,
            ].join(' · '),
          ),
          onTap: () => editor.select(Selection(room: r.id)),
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => _addRoom(context, fmt),
        icon: const Icon(Icons.add),
        label: Text(l.addRoom),
      ),
      if (plan.rooms.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l.editorHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ];
  }

  Future<void> _addRoom(BuildContext context, Fmt fmt) => showParamDialog(
    context,
    title: context.l.addRoom,
    fmt: fmt,
    specs: [
      lengthParam('length', 'Longueur intérieure', 'Interior length'),
      lengthParam('width', 'Largeur intérieure', 'Interior width'),
      lengthParam(
        'height',
        'Hauteur du plafond',
        'Ceiling height',
        fallback: ('8', Unit.foot),
      ),
      thicknessParam(),
    ],
    onSubmit: (v) {
      editor.apply(
        (p) => p.addRectangle(
          name: context.l.roomNumber(p.rooms.length + 1),
          length: v['length']! as Quantity,
          width: v['width']! as Quantity,
          height: v['height']! as Quantity,
          thickness: v['thickness']! as Quantity,
          origin: freeSpot(p),
        ),
      );
      editor.select(Selection(room: plan.rooms.keys.last));
    },
  );

  // ---- Pièce

  List<Widget> _room(BuildContext context, Room r, Fmt fmt) {
    final l = context.l, t = RoomTakeoff.of(plan, r);
    final walls = plan.wallsOf(r);
    return [
      _title(context, r.name, Selection.none),
      if (r.status == RoomStatus.draft) ...[
        Notice(l.draftRoom, icon: Icons.edit_note, error: true),
        FilledButton.icon(
          onPressed: () => _try(
            context,
            (p) => p.updateRoom(r.id, status: RoomStatus.confirmed),
          ),
          icon: const Icon(Icons.check),
          label: Text(l.confirmRoom),
        ),
      ],
      _value(l.floorArea, fmt.area(t.floorArea)),
      _value(l.perimeter, fmt.length(t.perimeter)),
      _value(
        l.wallArea,
        l.netOfGross(fmt.area(t.wallNetArea), fmt.area(t.wallGrossArea)),
      ),
      _value(
        l.ceilingHeight,
        fmt.length(Quantity(r.ceilingHeight, Dimension.linear)),
        onTap: () => showParamDialog(
          context,
          title: l.ceilingHeight,
          fmt: fmt,
          specs: [lengthParam('h', 'Hauteur', 'Height')],
          initial: {'h': _feet(r.ceilingHeight)},
          onSubmit: (v) => editor.apply(
            (p) => p.updateRoom(r.id, ceilingHeight: v['h']! as Quantity),
          ),
        ),
      ),
      SectionTitle(l.walls),
      for (final (i, w) in walls.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(w.locked ? Icons.lock_outline : Icons.horizontal_rule),
          title: Text(l.wallNumber(i + 1)),
          subtitle: Text(
            [
              fmt.length(plan.sideLength(r.id, w.id)),
              if (plan.roomsOf(w.id).length > 1) l.shared,
              if (plan.openingsOf(w.id).isNotEmpty)
                l.openingCount(plan.openingsOf(w.id).length),
            ].join(' · '),
          ),
          onTap: () => editor.select(Selection(room: r.id, wall: w.id)),
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () async {
              final n = await askText(
                context,
                title: l.roomName,
                initial: r.name,
              );
              if (n != null && context.mounted) {
                _try(context, (p) => p.updateRoom(r.id, name: n));
              }
            },
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.rename),
          ),
          OutlinedButton.icon(
            onPressed: () => _split(context, r, fmt),
            icon: const Icon(Icons.vertical_split_outlined),
            label: Text(l.splitRoom),
          ),
          OutlinedButton.icon(
            onPressed: () => _try(context, (p) => p.removeRoom(r.id)),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.delete),
          ),
        ],
      ),
    ];
  }

  Future<void> _split(BuildContext context, Room r, Fmt fmt) {
    final l = context.l, walls = plan.wallsOf(r);
    return showParamDialog(
      context,
      title: l.splitRoom,
      fmt: fmt,
      specs: [
        ParamSpec.choice(
          'wall',
          const Bi('Perpendiculaire au mur', 'Perpendicular to wall'),
          choices: {
            for (final (i, w) in walls.indexed)
              w.id: Bi(
                'Mur ${i + 1} (${fmt.length(plan.sideLength(r.id, w.id))})',
                'Wall ${i + 1} (${fmt.length(plan.sideLength(r.id, w.id))})',
              ),
          },
          fallback: walls.first.id,
        ),
        lengthParam(
          'at',
          'Distance intérieure depuis le début du mur',
          'Interior distance from the start of the wall',
        ),
        thicknessParam(),
      ],
      onSubmit: (v) => editor.apply(
        (p) => splitPerpendicular(
          p,
          r.id,
          v['wall']! as String,
          v['at']! as Quantity,
          v['thickness']! as Quantity,
          l.roomNumber(p.rooms.length + 1),
        ),
      ),
    );
  }

  // ---- Mur

  List<Widget> _wall(BuildContext context, Room r, Wall w, Fmt fmt) {
    final l = context.l;
    final index = plan.wallsOf(r).indexWhere((x) => x.id == w.id);
    final rooms = plan.roomsOf(w.id), side = plan.sideLength(r.id, w.id);
    return [
      _title(
        context,
        '${l.wallNumber(index + 1)} · ${rooms.map((x) => x.name).join(' / ')}',
        Selection(room: r.id),
      ),
      _value(
        l.interiorLength(r.name),
        fmt.length(side),
        onTap: () => showParamDialog(
          context,
          title: l.interiorLength(r.name),
          fmt: fmt,
          specs: [lengthParam('l', 'Longueur', 'Length')],
          initial: {'l': side},
          onSubmit: (v) => editor.apply(
            (p) => p.setSideLength(r.id, w.id, v['l']! as Quantity),
          ),
        ),
      ),
      _value(
        l.thickness,
        fmt.length(Quantity(w.thickness, Dimension.linear)),
        onTap: () => showParamDialog(
          context,
          title: l.thickness,
          fmt: fmt,
          specs: [thicknessParam()],
          initial: {'thickness': Quantity(w.thickness, Dimension.linear)},
          onSubmit: (v) => editor.apply(
            (p) => p.updateWall(w.id, thickness: v['thickness']! as Quantity),
          ),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.lockDimension),
        value: w.locked,
        onChanged: (v) => _try(context, (p) => p.updateWall(w.id, locked: v)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.loadBearing),
        subtitle: Text(l.loadBearingHint),
        value: w.loadBearing,
        onChanged: (v) =>
            _try(context, (p) => p.updateWall(w.id, loadBearing: v)),
      ),
      SectionTitle(l.openings),
      for (final o in plan.openingsOf(w.id))
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(openingIcon(o.kind)),
          title: Text(openingName(context, o.kind)),
          subtitle: Text(
            '${fmt.length(_q(o.width))} × ${fmt.length(_q(o.height))}',
          ),
          onTap: () =>
              editor.select(Selection(room: r.id, wall: w.id, opening: o.id)),
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final k in OpeningKind.values)
            FilledButton.tonalIcon(
              onPressed: () => _editOpening(context, r, w, fmt, kind: k),
              icon: Icon(openingIcon(k)),
              label: Text(openingName(context, k)),
            ),
          if (rooms.length == 1)
            OutlinedButton.icon(
              onPressed: () => _adjacent(context, w, side, fmt),
              icon: const Icon(Icons.add_home_outlined),
              label: Text(l.adjacentRoom),
            ),
        ],
      ),
    ];
  }

  Future<void> _adjacent(
    BuildContext context,
    Wall w,
    Quantity side,
    Fmt fmt,
  ) => showParamDialog(
    context,
    title: context.l.adjacentRoom,
    fmt: fmt,
    specs: [
      lengthParam('depth', 'Profondeur intérieure', 'Interior depth'),
      lengthParam(
        'length',
        'Longueur le long du mur (vide = mur entier)',
        'Length along the wall (blank = full wall)',
        optional: true,
      ),
      const ParamSpec.flag(
        'fromEnd',
        Bi('Aligner sur la fin du mur', 'Align to the end of the wall'),
      ),
      thicknessParam(),
    ],
    onSubmit: (v) {
      editor.apply(
        (p) => p.addAdjacent(
          wallId: w.id,
          name: context.l.roomNumber(p.rooms.length + 1),
          depth: v['depth']! as Quantity,
          length: v['length'] as Quantity?,
          fromEnd: v['fromEnd']! as bool,
          thickness: v['thickness']! as Quantity,
        ),
      );
      editor.select(Selection(room: plan.rooms.keys.last));
    },
  );

  // ---- Ouverture

  List<Widget> _opening(BuildContext context, Opening o, Fmt fmt) {
    final l = context.l, w = plan.walls[o.wallId]!;
    final room = plan.rooms[editor.selection.room] ?? plan.roomsOf(w.id).first;
    return [
      _title(
        context,
        openingName(context, o.kind),
        Selection(room: room.id, wall: w.id),
      ),
      _value(l.width, fmt.length(_q(o.width))),
      _value(l.height, fmt.length(_q(o.height))),
      _value(l.sill, fmt.length(_q(o.sill))),
      _value(l.offset, fmt.length(_q(faceOffset(plan, room, o)))),
      Wrap(
        spacing: 8,
        children: [
          FilledButton.tonalIcon(
            onPressed: () => _editOpening(context, room, w, fmt, edit: o),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.edit),
          ),
          OutlinedButton.icon(
            onPressed: () => _try(context, (p) => p.removeOpening(o.id)),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.delete),
          ),
        ],
      ),
    ];
  }

  Future<void> _editOpening(
    BuildContext context,
    Room r,
    Wall w,
    Fmt fmt, {
    OpeningKind? kind,
    Opening? edit,
  }) {
    final k = edit?.kind ?? kind!;
    final window = k == OpeningKind.window;
    return showParamDialog(
      context,
      title: openingName(context, k),
      fmt: fmt,
      specs: [
        lengthParam(
          'offset',
          'Distance depuis le début du mur, face intérieure',
          'Distance from the start of the wall, interior face',
          allowZero: true,
        ),
        lengthParam(
          'width',
          'Largeur',
          'Width',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          fallback: (window ? '36' : '32', Unit.inch),
        ),
        lengthParam(
          'height',
          'Hauteur',
          'Height',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          fallback: (window ? '48' : '80', Unit.inch),
        ),
        lengthParam(
          'sill',
          'Hauteur d’allège',
          'Sill height',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          allowZero: true,
          fallback: (window ? '36' : '0', Unit.inch),
        ),
      ],
      initial: edit == null
          ? const {}
          : {
              'offset': _q(faceOffset(plan, r, edit)),
              'width': _q(edit.width),
              'height': _q(edit.height),
              'sill': _q(edit.sill),
            },
      onSubmit: (v) {
        Quantity q(String key) => v[key]! as Quantity;
        editor.apply((p) {
          final at = axisOffset(
            p,
            p.rooms[r.id]!,
            w.id,
            q('offset').si,
            q('width').si,
          );
          return edit == null
              ? p.addOpening(
                  wallId: w.id,
                  kind: k,
                  offset: _q(at),
                  width: q('width'),
                  height: q('height'),
                  sill: q('sill'),
                )
              : p.updateOpening(
                  edit.copyWith(
                    offset: at,
                    width: q('width').si,
                    height: q('height').si,
                    sill: q('sill').si,
                  ),
                );
        });
      },
    );
  }
}

Quantity _q(Rational r) => Quantity(r, Dimension.linear);
Quantity _feet(Rational r) => Quantity(r, Dimension.linear, unit: Unit.foot);

IconData openingIcon(OpeningKind k) => switch (k) {
  OpeningKind.door => Icons.door_front_door_outlined,
  OpeningKind.window => Icons.window_outlined,
  OpeningKind.passage => Icons.sensor_door_outlined,
};

String openingName(BuildContext context, OpeningKind k) => switch (k) {
  OpeningKind.door => context.l.door,
  OpeningKind.window => context.l.window,
  OpeningKind.passage => context.l.passage,
};
