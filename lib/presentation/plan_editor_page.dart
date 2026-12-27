import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import '../application/providers.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'decor_sheets.dart';
import 'editor_bars.dart';
import 'elevation_view.dart';
import 'format.dart';
import 'materials_sheet.dart';
import 'plan_3d_view.dart';
import 'plan_canvas.dart';
import 'plan_panel.dart';
import 'plan_thumb.dart';
import 'theme.dart';
import 'share_shot.dart';
import 'dimension_sheet.dart';
import 'widgets.dart';

enum _View { plan, finish, structure }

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
  PlanTools? _tools;
  _View _view = _View.plan;
  bool _panel = false;
  WallRef? _wall;
  final _shot = GlobalKey();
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
      _tools = PlanTools(_editor!)..onTick = HapticFeedback.selectionClick;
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

  /// Image de la vue affichée, sans les barres d'outils.
  Future<void> _shareImage() async {
    _editor!.select(Selection.none);
    await shareShot(context, ref, _shot, _name);
  }

  /// Niveau du dessous et ses trémies, tant que ce plan reste le même.
  (Plan, List<List<(double, double)>>)? _under;
  String _underKey = '';

  (Plan, List<List<(double, double)>>)? _below() {
    final b = ref.watch(projectProvider(widget.projectId)).value;
    if (b == null) return null;
    final role = _editor!.plan.shell.role;
    if (role == LevelRole.separate) return null;
    PlanRow? row;
    if (role == LevelRole.storey) {
      // Dernier étage non vide avant celui-ci, sinon le premier sous-sol.
      for (final p in b.plans.takeWhile((p) => p.id != widget.planId)) {
        final q = p.plan;
        if (q.shell.role == LevelRole.storey && q.rooms.isNotEmpty) row = p;
      }
    }
    row ??= b.plans
        .skipWhile((p) => role == LevelRole.basement && p.id != widget.planId)
        .where(
          (p) =>
              p.id != widget.planId &&
              p.plan.shell.role == LevelRole.basement &&
              p.plan.rooms.isNotEmpty,
        )
        .firstOrNull;
    if (row == null) return null;
    final key = '${row.id}|${row.document}';
    if (key != _underKey) {
      _underKey = key;
      _under = (row.plan, stairWells(row.plan));
    }
    return _under;
  }

  Building? get _house =>
      ref.watch(projectProvider(widget.projectId)).value?.house;

  Future<void> _materials() async {
    await _writes;
    if (!mounted) return;
    await showMaterials(context, widget.projectId, planId: widget.planId);
  }

  Future<void> _leave(String path) async {
    await _writes;
    if (mounted) context.go('/project/${widget.projectId}/$path');
  }

  /// Mur vu de face, s'il existe encore (annulation, suppression).
  WallRef? get _front {
    final w = _wall, plan = _editor!.plan, room = plan.rooms[w?.room];
    return room == null ||
            _view == _View.structure ||
            !plan.wallsOf(room).any((x) => x.id == w!.wall)
        ? null
        : w;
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
    final l = context.l, editor = _editor, tools = _tools;
    if (editor == null || tools == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _missing
              ? Text(l.planMissing)
              : const CircularProgressIndicator(),
        ),
      );
    }
    final fmt = fmtOf(context, ref);
    tools
      ..imperial = fmt.imperial
      ..roomName = l.roomNumber;
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: _LevelTitle(
            name: _name,
            planId: widget.planId,
            projectId: widget.projectId,
            onPick: (id) => _leave('plan/$id'),
          ),
          actions: [
            IconButton(
              tooltip: l.house,
              style: barActionStyle,
              icon: const Icon(Icons.home_work_outlined),
              onPressed: () => _leave('house'),
            ),
            IconButton(
              tooltip: l.materialsFromPlan,
              style: barActionStyle,
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: editor.plan.rooms.isEmpty ? null : _materials,
            ),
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
            PopupMenuButton<VoidCallback>(
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _open('scan'), child: Text(l.scan)),
                if (editor.plan.rooms.isNotEmpty)
                  PopupMenuItem(value: _shareImage, child: Text(l.shareImage)),
                if (editor.plan.rooms.isNotEmpty)
                  PopupMenuItem(
                    value: () => showDimensionCheck(context, editor.plan, fmt),
                    child: Text(l.checkDimensions),
                  ),
                PopupMenuItem(value: _revisions, child: Text(l.revisions)),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 840
                ? Row(
                    children: [
                      Expanded(child: _work(context, fmt)),
                      SizedBox(width: 340, child: PlanPanel(editor: editor)),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(child: _work(context, fmt)),
                      if (_panel)
                        SizedBox(
                          height: box.maxHeight * .42,
                          child: PlanPanel(editor: editor),
                        ),
                    ],
                  ),
          ),
        ),
        bottomNavigationBar: _view == _View.structure
            ? null
            : EditorToolBar(
                editor: editor,
                panelOpen: MediaQuery.sizeOf(context).width >= 840
                    ? null
                    : _panel,
                onPanel: () => setState(() => _panel = !_panel),
              ),
      ),
    );
  }

  /// Dessin ou vue 3D, avec les barres flottantes par-dessus.
  Widget _work(BuildContext context, Fmt fmt) {
    final l = context.l, editor = _editor!, tools = _tools!;
    const top = 60.0;
    final front = _front, under = _below();
    final bar = _view == _View.structure
        ? null
        : ContextBar.of(
            editor: editor,
            tools: tools,
            fmt: fmt,
            onFront: front != null
                ? null
                : (room, wall) => setState(() => _wall = WallRef(room, wall)),
          );
    final padding = EdgeInsets.only(top: top, bottom: bar == null ? 0 : 96);
    return Stack(
      children: [
        Positioned.fill(
          child: front != null
              ? ElevationView(
                  key: ValueKey(front.room),
                  editor: editor,
                  tools: tools,
                  wall: front,
                  onWall: (w) => setState(() => _wall = w),
                  shot: _shot,
                  padding: padding,
                )
              : _view == _View.plan
              ? PlanCanvas(
                  shot: _shot,
                  under: under?.$1,
                  house: _house,
                  planId: widget.planId,
                  editor: editor,
                  tools: tools,
                  padding: padding,
                  onEditSide: (room, wall) => PlanForms(editor)
                      .editSide(context, editor.plan.rooms[room]!, wall, fmt),
                )
              : Plan3dView(
                  shot: _shot,
                  holes: under?.$2 ?? const [],
                  house: _house,
                  planId: widget.planId,
                  editor: editor,
                  tools: tools,
                  structure: _view == _View.structure,
                  padding: padding,
                ),
        ),
        Positioned(
          top: 8,
          left: 8,
          right: 64,
          child: Align(
            alignment: Alignment.topLeft,
            // Trop large à grande taille de texte : défile, sans rapetisser les
            // cibles à toucher.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ToolSurface(
                child: SegmentedButton<_View>(
                  style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: _View.plan, label: Text(l.view2d)),
                    ButtonSegment(value: _View.finish, label: Text(l.view3d)),
                    ButtonSegment(
                      value: _View.structure,
                      enabled: editor.plan.rooms.isNotEmpty,
                      label: Text(l.structureView),
                    ),
                  ],
                  selected: {_view},
                  onSelectionChanged: (v) {
                    if (v.single == _View.structure) {
                      editor
                        ..use(EditorTool.select)
                        ..select(Selection.none);
                    }
                    setState(() {
                      _view = v.single;
                      _wall = null;
                    });
                  },
                ),
              ),
            ),
          ),
        ),
        if (editor.plan.rooms.isEmpty && editor.tool == EditorTool.select)
          Positioned.fill(
            top: top,
            child: EmptyPlan(
              onFreehand: () => editor.use(EditorTool.freehand),
              onDraw: () => editor.use(EditorTool.room),
              onKit: () => addKit(context, editor),
              onSize: () => PlanForms(editor).addRoom(context, fmt),
              onScan: () => _open('scan'),
            ),
          ),
        if (bar != null) Positioned(left: 8, right: 8, bottom: 8, child: bar),
      ],
    );
  }
}

/// Nom du niveau; un toucher permet de passer à un autre.
class _LevelTitle extends ConsumerWidget {
  const _LevelTitle({
    required this.name,
    required this.planId,
    required this.projectId,
    required this.onPick,
  });
  final String name, planId, projectId;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(projectProvider(projectId)).value?.plans;
    if (plans == null || plans.length < 2) return Text(name);
    return PopupMenuButton<String>(
      tooltip: context.l.changeLevel,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final p in plans.reversed)
          CheckedPopupMenuItem(
            value: p.id,
            enabled: p.id != planId,
            checked: p.id == planId,
            child: Text(p.name),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
          const Icon(Icons.arrow_drop_down),
        ],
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
          ListTile(
            title: Text(l.revisions),
            subtitle: Text(l.revisionsHint),
            trailing: IconButton(
              tooltip: l.revisionSave,
              icon: const Icon(Icons.bookmark_add_outlined),
              onPressed: () async {
                final repo = ref.read(repositoryProvider);
                final name = await askText(context, title: l.revisionName);
                final row = name == null ? null : await repo.loadPlan(planId);
                if (row != null) {
                  await repo.savePlan(planId, row.plan, revision: name);
                }
              },
            ),
          ),
          if (rows.isEmpty) ListTile(title: Text(l.noRevisions)),
          for (final r in rows) _RevisionTile(r, fmt),
        ],
      ),
    );
  }
}

/// Construite seulement quand elle devient visible : un plan peut avoir des
/// centaines de révisions.
class _RevisionTile extends StatelessWidget {
  const _RevisionTile(this.row, this.fmt);
  final RevisionRow row;
  final Fmt fmt;

  @override
  Widget build(BuildContext context) {
    final l = context.l, plan = row.plan;
    return ListTile(
      leading: SizedBox(
        width: 72,
        height: 56,
        child: plan.rooms.isEmpty
            ? const Icon(Icons.history)
            : ExcludeSemantics(child: PlanThumb(plan)),
      ),
      title: Text(row.reason),
      subtitle: Text(
        '${fmt.date(row.createdAt)}\n'
        '${l.planSummary(plan.rooms.length, fmt.area(planArea(plan)))}',
      ),
      trailing: TextButton(
        onPressed: () => Navigator.pop(context, (plan: plan)),
        child: Text(l.restore),
      ),
    );
  }
}
