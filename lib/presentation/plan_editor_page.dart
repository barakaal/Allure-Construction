import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import '../export/project_export.dart';
import 'decor_sheets.dart';
import 'editor_bars.dart';
import 'elevation_view.dart';
import 'format.dart';
import 'plan_3d_view.dart';
import 'plan_canvas.dart';
import 'plan_panel.dart';
import 'theme.dart';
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
    final l = context.l, messenger = ScaffoldMessenger.of(context);
    final gateway = ref.read(fileGatewayProvider);
    _editor!.select(Selection.none);
    await WidgetsBinding.instance.endOfFrame;
    final box = _shot.currentContext?.findRenderObject();
    ByteData? png;
    if (box is RenderRepaintBoundary) {
      final image = await box.toImage(pixelRatio: 3);
      png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
    }
    if (png == null || !mounted) {
      messenger.showSnackBar(SnackBar(content: Text(l.shareFailed)));
      return;
    }
    await gateway.share(
      context,
      '${safeFileName(_name)}.png',
      'image/png',
      png.buffer.asUint8List(),
    );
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
            PopupMenuButton<VoidCallback>(
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _open('scan'), child: Text(l.scan)),
                if (editor.plan.rooms.isNotEmpty)
                  PopupMenuItem(value: _shareImage, child: Text(l.shareImage)),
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
    final front = _front;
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
                  editor: editor,
                  tools: tools,
                  padding: padding,
                  onEditSide: (room, wall) => PlanForms(editor)
                      .editSide(context, editor.plan.rooms[room]!, wall, fmt),
                )
              : Plan3dView(
                  shot: _shot,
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
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: ToolSurface(
                child: SegmentedButton<_View>(
                  style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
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
