import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart' hide Texture;

import '../application/plan_editor.dart';
import '../application/plan_tools.dart';
import 'format.dart';
import 'ideas_sheet.dart';
import 'plan_canvas.dart';
import 'plan_painter.dart';
import 'scene3d.dart';
import 'widgets.dart';

/// Part de l'écran qu'une feuille basse peut occuper.
const lowSheetShare = .52;

/// Feuille basse sans voile : le plan reste visible pendant l'essai.
Future<T?> lowSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      elevation: 12,
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.sizeOf(context).height * lowSheetShare,
      ),
      builder: (c) => SafeArea(child: builder(c)),
    );

class Swatch extends StatelessWidget {
  const Swatch({
    super.key,
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
    this.pattern,
    this.finish,
  });
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final FloorPattern? pattern;

  /// Revêtement extérieur, dessiné avec ses joints.
  final SurfaceFinish? finish;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 84,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                Container(
                  height: 52,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? c.secondary : c.outlineVariant,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  child: finish != null
                      ? CustomPaint(
                          size: Size.infinite,
                          painter: _FinishPainter(finish!),
                        )
                      : pattern == null
                      ? null
                      : CustomPaint(
                          size: Size.infinite,
                          painter: _PatternPainter(pattern!),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.pattern);
  final FloorPattern pattern;
  @override
  void paint(Canvas canvas, Size size) {
    const k = 60.0;
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = const Color(0x44000000)
      ..strokeWidth = 1;
    final w = size.width / k, h = size.height / k;
    for (final (a, b) in floorLines(pattern, [
      Offset.zero,
      Offset(w, 0),
      Offset(w, h),
      Offset(0, h),
    ])) {
      canvas.drawLine(a * k, b * k, paint);
    }
  }

  @override
  bool shouldRepaint(_PatternPainter o) => o.pattern != pattern;
}

class _FinishPainter extends CustomPainter {
  _FinishPainter(this.finish);
  final SurfaceFinish finish;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = const Color(0x55000000)
      ..strokeWidth = 1;
    final step = (finish.pitch * 60).clamp(7.0, 22.0);
    if (finish.texture case Texture.boards || Texture.seams) {
      for (var x = step; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
      return;
    }
    if (finish.texture == Texture.plain) return;
    var row = 0;
    for (var y = 0.0; y < size.height; y += step, row++) {
      if (row > 0) canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      if (finish.texture == Texture.laps) continue;
      for (
        var x = row.isEven ? step * 2.4 : step * 1.2;
        x < size.width;
        x += step * 2.4
      ) {
        canvas.drawLine(Offset(x, y), Offset(x, y + step), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_FinishPainter o) => o.finish != finish;
}

/// Sol et murs d'une pièce, appliqués à chaque toucher.
Future<void> showDecor(BuildContext host, PlanEditor editor) {
  if (editor.tool != EditorTool.select) editor.use(EditorTool.select);
  final plan = editor.plan;
  if (plan.rooms[editor.selection.room] == null ||
      editor.selection.wall != null) {
    editor.select(
      Selection(room: editor.selection.room ?? plan.rooms.keys.first),
    );
  }
  return lowSheet<void>(
    host,
    (context) => ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        final l = context.l, plan = editor.plan;
        final r =
            plan.rooms[editor.selection.room] ?? plan.rooms.values.firstOrNull;
        if (r == null) return const SizedBox();
        void set({String? floor, String? paint}) => guard(
          context,
          () async => editor.apply(
            (p) => p.updateRoom(r.id, floor: floor, paint: paint),
          ),
        );
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            if (plan.rooms.length > 1)
              Wrap(
                spacing: 6,
                children: [
                  for (final x in plan.rooms.values)
                    ChoiceChip(
                      label: Text(x.name),
                      selected: x.id == r.id,
                      onSelected: (_) => editor.select(Selection(room: x.id)),
                    ),
                ],
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(context);
                  showIdeas(host, editor, r.id);
                },
                icon: const Icon(Icons.lightbulb_outline),
                label: Text(l.ideas),
              ),
            ),
            SectionTitle(l.wallColor),
            Wrap(
              children: [
                for (final e in paintColors.entries)
                  Swatch(
                    color: Color(argb(e.key)),
                    label: context.bi(e.value),
                    selected: (r.paint ?? defaultPaint) == e.key,
                    onTap: () => set(paint: e.key),
                  ),
              ],
            ),
            SectionTitle(l.flooring),
            Wrap(
              children: [
                for (final e in floorFinishes.entries)
                  Swatch(
                    color: Color(e.value.color),
                    pattern: e.value.pattern,
                    label: context.bi(e.value.name),
                    selected: r.floor == e.key,
                    onTap: () => set(floor: e.key),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(l.decorNotice, style: Theme.of(context).textTheme.bodySmall),
          ],
        );
      },
    ),
  );
}

const _itemColors = {
  ...paintColors,
  '1E2226': Bi('Noir', 'Black'),
  'A9764A': Bi('Bois moyen', 'Medium wood'),
  'D2AC78': Bi('Chêne', 'Oak'),
  '5A3D2B': Bi('Bois foncé', 'Dark wood'),
  'B5533C': Bi('Rouge brique', 'Brick red'),
  'BFC6CC': Bi('Acier', 'Steel'),
};

Future<void> pickColor(BuildContext context, PlanEditor editor, Item item) =>
    lowSheet<void>(
      context,
      (context) => ListenableBuilder(
        listenable: editor,
        builder: (context, _) {
          final i = editor.plan.items[item.id];
          if (i == null) return const SizedBox();
          void set(String? c) => guard(
            context,
            () async => editor.apply(
              (p) => p.updateItem(p.items[i.id]!.copyWith(color: () => c)),
            ),
          );
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Wrap(
                children: [
                  Swatch(
                    color: Color(itemType(i.type).color),
                    label: context.l.originalColor,
                    selected: i.color == null,
                    onTap: () => set(null),
                  ),
                  for (final e in _itemColors.entries)
                    Swatch(
                      color: Color(argb(e.key)),
                      label: context.bi(e.value),
                      selected: i.color == e.key,
                      onTap: () => set(e.key),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );

/// Change le modèle affiché sans toucher aux dimensions mesurées.
Future<void> pickStyle(
  BuildContext context,
  PlanEditor editor,
  Opening o,
) => lowSheet<void>(
  context,
  (context) => ListView(
    shrinkWrap: true,
    children: [
      for (final s in openingStyles)
        if (s.kind == o.kind)
          ListTile(
            title: Text(context.bi(s.name)),
            trailing: styleOf(o).id == s.id ? const Icon(Icons.check) : null,
            onTap: () {
              editor.apply(
                (p) => p.updateOpening(p.openings[o.id]!.copyWith(style: s.id)),
              );
              Navigator.pop(context);
            },
          ),
    ],
  ),
);

final _kitScenes = <String, Scene3>{};

class _KitCard extends StatelessWidget {
  const _KitCard(this.kit, {required this.onTap, this.size});
  final RoomKit kit;
  final VoidCallback onTap;
  final String? size;

  @override
  Widget build(BuildContext context) {
    final scene = _kitScenes[kit.id] ??= Scene3.finish(
      addKitRoom(
        Plan.empty,
        kit,
        name: '',
        origin: Pt.of(0, 0),
        thickness: PlanTools.thickness,
      ),
    );
    final colors = planColors(Theme.of(context).colorScheme);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: Scene3Painter(
                      scene: scene,
                      camera: Camera3.fit(scene.plan, pitch: .75, aspect: 1.4),
                      selected: const {},
                      accent: colors.accent,
                      dark: Theme.of(context).brightness == Brightness.dark,
                      cut: true,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                [context.bi(kit.name), ?size].join('\n'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<RoomKit?> _pickKit(BuildContext context, String title, bool sizes) =>
    showModalBottomSheet<RoomKit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .95,
        builder: (context, scroll) => CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    Text(context.l.kitNotice),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent:
                      130 + MediaQuery.textScalerOf(context).scale(44),
                ),
                itemCount: roomKits.length,
                itemBuilder: (context, i) {
                  final k = roomKits[i];
                  return _KitCard(
                    k,
                    size: sizes ? "${k.feet.$1}' × ${k.feet.$2}'" : null,
                    onTap: () => Navigator.pop(context, k),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

/// Ajoute une pièce type à côté du plan.
Future<void> addKit(
  BuildContext context,
  PlanEditor editor, {
  String? on,
}) async {
  final kit = await _pickKit(context, context.l.roomTemplates, true);
  if (kit == null || !context.mounted) return;
  final name = context.bi(kit.name);
  await guard(context, () async {
    editor.apply(
      (p) => attachKitRoom(
        p,
        kit,
        name: name,
        thickness: PlanTools.thickness,
        wallId: on,
      ),
    );
    editor
      ..use(EditorTool.select)
      ..select(Selection(room: editor.committed.rooms.keys.last));
  });
}

/// Meuble une pièce existante sans modifier ses murs.
Future<void> showFurnish(
  BuildContext context,
  PlanEditor editor,
  String room,
) async {
  final kit = await _pickKit(context, context.l.furnish, false);
  if (kit == null || !context.mounted) return;
  await guard(
    context,
    () async => editor.apply((p) => furnishRoom(p, room, kit)),
  );
}
