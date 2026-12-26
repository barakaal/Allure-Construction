import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import 'decor_sheets.dart';
import 'format.dart';
import 'item_library.dart';
import 'plan_canvas.dart';
import 'plan_panel.dart';
import 'widgets.dart';

/// Outils de l'éditeur, communs aux vues 2D et 3D.
class EditorToolBar extends StatelessWidget {
  const EditorToolBar({
    super.key,
    required this.editor,
    required this.panelOpen,
    required this.onPanel,
  });
  final PlanEditor editor;

  /// `null` lorsque le panneau est toujours affiché.
  final bool? panelOpen;
  final VoidCallback onPanel;

  @override
  Widget build(BuildContext context) {
    final l = context.l, tool = editor.tool, empty = editor.plan.rooms.isEmpty;
    final kind = editor.style.kind;
    final opening = tool == EditorTool.opening;
    // Un mur extérieur choisi reste l'appui de la pièce qu'on dessine.
    final wall = editor.selection.opening == null
        ? editor.selection.wall ?? editor.anchor
        : editor.anchor;
    final on = wall != null && editor.plan.roomsOf(wall).length == 1
        ? wall
        : null;
    void style(OpeningKind k) => editor.use(
      EditorTool.opening,
      opening: openingStyles.firstWhere((s) => s.kind == k),
    );
    final tools = [
      (
        Icons.near_me_outlined,
        l.toolSelect,
        tool == EditorTool.select,
        () => editor.use(EditorTool.select),
      ),
      (
        Icons.gesture,
        l.toolFreehand,
        tool == EditorTool.freehand,
        () => editor.use(EditorTool.freehand, on: on),
      ),
      (
        Icons.crop_square,
        l.toolRoom,
        tool == EditorTool.room,
        () => editor.use(EditorTool.room, on: on),
      ),
      if (!empty) ...[
        (
          Icons.chair_outlined,
          l.objects,
          tool == EditorTool.item,
          () => chooseItem(context, editor),
        ),
        (
          Icons.door_front_door_outlined,
          l.door,
          opening && kind == OpeningKind.door,
          () => style(OpeningKind.door),
        ),
        (
          Icons.window_outlined,
          l.window,
          opening && kind == OpeningKind.window,
          () => style(OpeningKind.window),
        ),
        (
          Icons.format_paint_outlined,
          l.decor,
          false,
          () => showDecor(context, editor),
        ),
        (
          Icons.vertical_split_outlined,
          l.toolPartition,
          tool == EditorTool.partition,
          () => editor.use(EditorTool.partition),
        ),
      ],
      (
        Icons.polyline_outlined,
        l.toolOutline,
        tool == EditorTool.outline,
        () => editor.use(EditorTool.outline),
      ),
      if (!empty)
        (
          Icons.sensor_door_outlined,
          l.passage,
          opening && kind == OpeningKind.passage,
          () => style(OpeningKind.passage),
        ),
    ];
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  children: [
                    for (final (icon, text, on, f) in tools)
                      _ToolButton(icon, text, on, f),
                  ],
                ),
              ),
            ),
            if (panelOpen != null && !empty) ...[
              const SizedBox(height: 40, child: VerticalDivider(width: 1)),
              _ToolButton(
                panelOpen! ? Icons.expand_more : Icons.tune,
                l.details,
                panelOpen!,
                onPanel,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton(this.icon, this.label, this.on, this.onTap);
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 60, minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: on ? c.secondary : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: on ? c.onSecondary : c.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: c.onSurface,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> chooseItem(BuildContext context, PlanEditor editor) async {
  final t = await pickItem(context);
  if (t != null) editor.use(EditorTool.item, item: t);
}

/// Barre contextuelle : consigne de l'outil actif, ou actions sur l'élément
/// sélectionné.
class ContextBar extends ConsumerWidget {
  const ContextBar._({
    required this.editor,
    required this.tools,
    required this.fmt,
    this.onFront,
  });
  final PlanEditor editor;
  final PlanTools tools;
  final Fmt fmt;

  /// Ouvre la vue de face; `null` quand elle est déjà affichée.
  final void Function(String room, String wall)? onFront;

  static ContextBar? of({
    required PlanEditor editor,
    required PlanTools tools,
    required Fmt fmt,
    void Function(String room, String wall)? onFront,
  }) => editor.tool == EditorTool.select && editor.selection.isEmpty
      ? null
      : ContextBar._(editor: editor, tools: tools, fmt: fmt, onFront: onFront);

  Plan get plan => editor.plan;
  PlanForms get forms => PlanForms(editor);

  void _try(BuildContext context, Plan Function(Plan) f) =>
      guard(context, () async => editor.apply(f));

  String _len(Rational r) => fmt.length(Quantity(r, Dimension.linear));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, subtitle, actions) = editor.tool == EditorTool.select
        ? _selection(context)
        : _tool(context);
    final t = Theme.of(context).textTheme, l = context.l;
    final problem = editor.problem;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ToolSurface(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: title, style: t.titleSmall),
                            if (problem != null)
                              TextSpan(
                                text: '\n${context.bi(problem)}',
                                style: t.bodySmall?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              )
                            else if (subtitle != null)
                              TextSpan(text: '\n$subtitle', style: t.bodySmall),
                          ],
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: l.close,
                      icon: const Icon(Icons.close),
                      onPressed: () => editor
                        ..use(EditorTool.select)
                        ..select(Selection.none),
                    ),
                  ],
                ),
                if (actions.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final a in actions)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: a,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback f) => ActionChip(
    avatar: Icon(icon, size: 18),
    label: Text(label),
    onPressed: f,
  );

  // ---- Outil actif

  (String, String?, List<Widget>) _tool(BuildContext context) {
    final l = context.l;
    switch (editor.tool) {
      case EditorTool.freehand:
        final n = editor.points.length;
        return (
          l.toolFreehand,
          editor.anchor != null
              ? l.drawOnWallHint
              : n > 0
              ? l.freehandMore
              : l.freehandHint,
          [
            if (n > 2)
              _action(
                Icons.check,
                l.closeOutline,
                () => reportProblem(context, tools.closeOutline()),
              ),
            if (n > 0)
              _action(
                Icons.backspace_outlined,
                l.eraseStroke,
                () => editor.setPoints(const []),
              ),
            if (editor.anchor case final w?)
              _action(
                Icons.auto_awesome_outlined,
                l.roomTemplates,
                () => addKit(context, editor, on: w),
              ),
          ],
        );
      case EditorTool.room:
        final fresh = editor.previewing ? plan.rooms.values.last : null;
        return (
          l.toolRoom,
          fresh == null
              ? (editor.anchor == null ? l.drawRoomHint : l.drawOnWallHint)
              : fmt.area(RoomTakeoff.of(plan, fresh).floorArea),
          [
            _action(
              Icons.auto_awesome_outlined,
              l.roomTemplates,
              () => addKit(context, editor, on: editor.anchor),
            ),
            _action(Icons.straighten, l.enterSizes, () async {
              await forms.addRoom(context, fmt);
              if (editor.committed.rooms.isNotEmpty) {
                final s = editor.selection;
                editor
                  ..use(EditorTool.select)
                  ..select(s);
              }
            }),
          ],
        );
      case EditorTool.outline:
        final n = editor.points.length;
        return (
          l.toolOutline,
          n == 0 ? l.outlineHint : l.outlinePoints(n),
          [
            if (n > 0)
              _action(
                Icons.backspace_outlined,
                l.removePoint,
                () => editor.setPoints(editor.points.sublist(0, n - 1)),
              ),
            if (n > 2)
              _action(
                Icons.check,
                l.closeOutline,
                () => reportProblem(context, tools.closeOutline()),
              ),
          ],
        );
      case EditorTool.partition:
        return (l.toolPartition, l.partitionHint, const []);
      case EditorTool.opening:
        return (
          context.bi(editor.style.name),
          l.openingHint,
          [
            for (final s in openingStyles)
              if (s.kind == editor.style.kind)
                ChoiceChip(
                  label: Text(context.bi(s.name)),
                  selected: s.id == editor.style.id,
                  onSelected: (_) => editor.use(EditorTool.opening, opening: s),
                ),
          ],
        );
      case EditorTool.item:
        return (
          context.bi(editor.itemModel!.name),
          l.itemHint,
          [
            _action(Icons.adjust, l.placeCentre, () {
              final r = plan.rooms.values.first;
              final p = interiorPoint(plan.interior(r).points);
              reportProblem(
                context,
                tools.tap(p.x.toDouble(), p.y.toDouble(), .3),
              );
            }),
            _action(
              Icons.swap_horiz,
              l.otherObject,
              () => chooseItem(context, editor),
            ),
          ],
        );
      case EditorTool.select:
        return ('', null, const []);
    }
  }

  // ---- Sélection

  (String, String?, List<Widget>) _selection(BuildContext context) {
    final l = context.l, s = editor.selection;
    if (plan.items[s.item] case final i?) {
      final t = itemType(i.type);
      return (
        context.bi(t.name),
        itemSize(i, fmt),
        [
          if (t.mount != Mount.wall)
            _action(
              Icons.rotate_90_degrees_cw_outlined,
              l.turn,
              () => _try(
                context,
                (p) => carryItem(p, rotateItem(p.items[i.id]!, rat(-90))),
              ),
            ),
          if (canFrameStairs(i.type))
            FilterChip(
              avatar: const Icon(Icons.stairs_outlined, size: 18),
              showCheckmark: false,
              label: Text(l.structural),
              tooltip: l.structuralStairs,
              selected: i.stringers != null,
              onSelected: (on) => _try(
                context,
                (p) => p.updateItem(
                  i.copyWith(stringers: () => on ? defaultStringers(i) : null),
                ),
              ),
            ),
          _action(
            Icons.palette_outlined,
            l.color,
            () => pickColor(context, editor, i),
          ),
          _action(
            Icons.copy_all_outlined,
            l.duplicate,
            () => guard(context, () async => tools.duplicate(i)),
          ),
          _action(
            Icons.straighten,
            l.sizes,
            () => forms.editItem(context, i, fmt),
          ),
          _action(
            Icons.delete_outline,
            l.delete,
            () => _try(context, (p) => p.removeItem(i.id)),
          ),
        ],
      );
    }
    final room = plan.rooms[s.room];
    if (plan.openings[s.opening] case final o?) {
      final w = plan.walls[o.wallId]!, r = room ?? plan.roomsOf(w.id).first;
      return (
        context.bi(styleOf(o).name),
        [
          '${_len(o.width)} × ${_len(o.height)}',
          if (o.kind == OpeningKind.window) '${l.sill} ${_len(o.sill)}',
        ].join(' · '),
        [
          if (o.kind == OpeningKind.door)
            _action(
              Icons.flip,
              l.flip,
              () => _try(
                context,
                // Quatre sens successifs : charnière, puis côté.
                (p) => p.updateOpening(
                  o.copyWith(
                    hingeAtEnd: !o.hingeAtEnd,
                    swingLeft: o.hingeAtEnd ? !o.swingLeft : null,
                  ),
                ),
              ),
            ),
          _action(
            Icons.style_outlined,
            l.model,
            () => pickStyle(context, editor, o),
          ),
          _action(
            Icons.straighten,
            l.sizes,
            () => forms.editOpening(context, r, w, fmt, edit: o),
          ),
          _action(
            Icons.delete_outline,
            l.delete,
            () => _try(context, (p) => p.removeOpening(o.id)),
          ),
        ],
      );
    }
    if (plan.walls[s.wall] case final w? when room != null) {
      final n = plan.wallsOf(room).indexWhere((x) => x.id == w.id) + 1;
      final side = plan.sideLength(room.id, w.id);
      void add(OpeningKind k) => _try(context, (p) {
        final style = openingStyles.firstWhere((s) => s.kind == k);
        return addOpeningAt(
          p,
          style,
          w.id,
          p.wallLength(w) / rat(2),
          step: tools.step,
        );
      });
      return (
        '${l.wallNumber(n)} · ${room.name}',
        onFront == null
            ? fmt.length(side)
            : plan.roomsOf(w.id).length == 1
            ? '${fmt.length(side)} · ${l.pullRoomHint}'
            : '${fmt.length(side)} · ${l.dragWallHint}',
        [
          if (onFront case final open?)
            _action(
              Icons.crop_landscape,
              l.frontView,
              () => open(room.id, w.id),
            ),
          if (onFront != null && plan.roomsOf(w.id).length == 1) ...[
            _action(
              Icons.gesture,
              l.drawRoomHere,
              () => editor.use(EditorTool.freehand, on: w.id),
            ),
            _action(
              Icons.auto_awesome_outlined,
              l.roomTemplates,
              () => addKit(context, editor, on: w.id),
            ),
          ],
          _action(
            Icons.straighten,
            l.length,
            () => forms.editSide(context, room, w.id, fmt),
          ),
          _action(
            Icons.door_front_door_outlined,
            l.door,
            () => add(OpeningKind.door),
          ),
          _action(
            Icons.window_outlined,
            l.window,
            () => add(OpeningKind.window),
          ),
          if (plan.roomsOf(w.id).length == 1)
            _action(
              Icons.add_home_outlined,
              l.adjacentRoom,
              () => forms.adjacent(context, w, side, fmt),
            ),
        ],
      );
    }
    if (room == null) return ('', null, const []);
    return (
      room.name,
      '${fmt.area(RoomTakeoff.of(plan, room).floorArea)} · ${l.dragRoomHint}',
      [
        _action(
          Icons.edit_outlined,
          l.rename,
          () => forms.rename(context, room),
        ),
        _action(
          Icons.format_paint_outlined,
          l.decor,
          () => showDecor(context, editor),
        ),
        _action(
          Icons.auto_awesome_outlined,
          l.furnish,
          () => showFurnish(context, editor, room.id),
        ),
        _action(
          Icons.height,
          l.ceiling,
          () => forms.editCeiling(context, room, fmt),
        ),
        _action(
          Icons.delete_outline,
          l.delete,
          () => _try(context, (p) => p.removeRoom(room.id)),
        ),
      ],
    );
  }
}

/// Premier écran d'un plan vide : plusieurs façons de commencer.
class EmptyPlan extends StatelessWidget {
  const EmptyPlan({
    super.key,
    required this.onFreehand,
    required this.onDraw,
    required this.onKit,
    required this.onSize,
    required this.onScan,
  });
  final VoidCallback onFreehand, onDraw, onKit, onSize, onScan;

  @override
  Widget build(BuildContext context) {
    final l = context.l, t = Theme.of(context).textTheme;
    Widget option(IconData icon, String title, String text, VoidCallback f) =>
        ListTile(
          leading: CircleAvatar(child: Icon(icon)),
          title: Text(title),
          subtitle: Text(text),
          onTap: f,
        );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ToolSurface(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.startPlan, style: t.titleLarge),
                  const SizedBox(height: 8),
                  option(
                    Icons.gesture,
                    l.startFreehand,
                    l.startFreehandHint,
                    onFreehand,
                  ),
                  option(
                    Icons.draw_outlined,
                    l.startDraw,
                    l.startDrawHint,
                    onDraw,
                  ),
                  option(
                    Icons.auto_awesome_outlined,
                    l.roomTemplates,
                    l.startKitHint,
                    onKit,
                  ),
                  option(Icons.straighten, l.addRoom, l.startSizesHint, onSize),
                  option(
                    Icons.photo_camera_outlined,
                    l.scan,
                    l.startScanHint,
                    onScan,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
