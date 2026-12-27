import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/providers.dart';
import 'format.dart';
import 'plan_canvas.dart';
import 'plan_painter.dart';
import 'widgets.dart';

/// Tous les étages d'un coup : côte à côte, ou superposés pour vérifier que
/// murs porteurs, escaliers et salles d'eau tombent les uns sur les autres.
class LevelsPage extends ConsumerStatefulWidget {
  const LevelsPage({super.key, required this.projectId});
  final String projectId;
  @override
  ConsumerState<LevelsPage> createState() => _LevelsPageState();
}

class _LevelsPageState extends ConsumerState<LevelsPage> {
  bool _stacked = false;
  final _off = <String>{};
  final _scenes = <Plan, PlanScene>{};

  PlanScene _scene(Plan p) => _scenes[p] ??= PlanScene(p);

  /// Couleur d'un étage, du plus bas au plus haut.
  static Color colorOf(int i, bool dark) => dark
      ? const [
          Color(0xFFF2A65A),
          Color(0xFF6CC5E8),
          Color(0xFF9BD770),
          Color(0xFFE58BC0),
        ][i % 4]
      : const [
          Color(0xFFB4540A),
          Color(0xFF0B6C9A),
          Color(0xFF3C7A1E),
          Color(0xFFA0317A),
        ][i % 4];

  @override
  Widget build(BuildContext context) {
    final l = context.l, theme = Theme.of(context);
    final b = ref.watch(projectProvider(widget.projectId)).value;
    final levels = b?.house.levels ?? const <Level>[];
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: Text(l.allLevels)),
      body: SafeArea(
        top: false,
        child: b == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: SegmentedButton<bool>(
                      direction: choicesDirection(context),
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      segments: [
                        ButtonSegment(
                          value: false,
                          icon: const Icon(Icons.grid_view),
                          label: Text(l.sideBySide),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: const Icon(Icons.layers_outlined),
                          label: Text(l.stacked),
                        ),
                      ],
                      selected: {_stacked},
                      onSelectionChanged: (v) =>
                          setState(() => _stacked = v.single),
                    ),
                  ),
                  if (_stacked)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        spacing: 6,
                        children: [
                          for (final (i, x) in levels.indexed)
                            FilterChip(
                              avatar: CircleAvatar(
                                backgroundColor: colorOf(i, dark),
                              ),
                              showCheckmark: false,
                              label: Text(x.name),
                              selected: !_off.contains(x.id),
                              onSelected: (on) => setState(
                                () => on ? _off.remove(x.id) : _off.add(x.id),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: levels.isEmpty
                        ? Center(child: Text(l.houseEmpty))
                        : LayoutBuilder(
                            builder: (_, box) => InteractiveViewer(
                              maxScale: 8,
                              child: _stacked
                                  ? _pile(levels, box.biggest, dark)
                                  : _grid(context, levels, box.biggest),
                            ),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _stacked ? l.stackedHint : l.levelsHint,
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Rect _bounds(List<Level> levels) =>
      [for (final x in levels) _scene(x.plan).bounds]
          .reduce((a, b) => a.expandToInclude(b));

  Widget _pile(List<Level> levels, Size size, bool dark) => Semantics(
    image: true,
    label: levels.map((x) => x.name).join(', '),
    child: CustomPaint(
      size: size,
      painter: _PilePainter(
        [
          for (final (i, x) in levels.indexed)
            if (!_off.contains(x.id)) (_scene(x.plan), colorOf(i, dark)),
        ],
        PlanViewport.fit(
          _bounds(levels),
          size,
          padding: const EdgeInsets.all(24),
        ),
      ),
    ),
  );

  /// Même cadre et même échelle partout : les étages se comparent d'un coup
  /// d'œil. Le nombre de colonnes laisse la plus grande échelle.
  Widget _grid(BuildContext context, List<Level> levels, Size size) {
    final theme = Theme.of(context), fmt = fmtOf(context, ref);
    final world = _bounds(levels), n = levels.length;
    final style = theme.textTheme.titleSmall!;
    final title =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.5 + 20;
    var columns = 1, best = 0.0;
    for (var c = 1; c <= n; c++) {
      final rows = (n / c).ceil();
      final s = math.min(
        (size.width / c - 24) / world.width,
        (size.height / rows - title - 16) / world.height,
      );
      if (s > best) (best, columns) = (s, c);
    }
    final rows = (n / columns).ceil();
    final cell = Size(
      size.width / columns,
      math.max(title + 60, size.height / rows),
    );
    // Le plus haut en premier, comme dans une coupe.
    final order = levels.reversed.toList();
    return Wrap(
      children: [
        for (final x in order)
          SizedBox.fromSize(
            size: cell,
            child: Card(
              margin: const EdgeInsets.all(4),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () =>
                    context.go('/project/${widget.projectId}/plan/${x.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: title - 8,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                        child: Text(
                          x.name,
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => ExcludeSemantics(
                          child: CustomPaint(
                            size: box.biggest,
                            painter: PlanPainter(
                              scene: _scene(x.plan),
                              view: PlanViewport.fit(
                                world,
                                box.biggest,
                                padding: const EdgeInsets.all(8),
                              ),
                              selection: Selection.none,
                              fmt: fmt,
                              colors: planColors(theme.colorScheme),
                              draftLabel: '',
                              textScaler: MediaQuery.textScalerOf(context),
                              textStyle: DefaultTextStyle.of(context).style,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PilePainter extends CustomPainter {
  _PilePainter(this.levels, this.view);
  final List<(PlanScene, Color)> levels;
  final PlanViewport view;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (s, color) in levels) {
      // Pièces en voile, murs francs : on lit les écarts d'un étage à l'autre.
      for (final r in s.rooms) {
        canvas.drawPath(
          Path()..addPolygon(r.outline.map(view.toScreen).toList(), true),
          Paint()..color = color.withValues(alpha: .07),
        );
      }
    }
    for (final (s, color) in levels) {
      for (final (a, b, t) in s.walls.values) {
        final u = (b - a) / (b - a).distance * t / 2;
        canvas.drawLine(
          view.toScreen(a - u),
          view.toScreen(b + u),
          Paint()
            ..color = color.withValues(alpha: .5)
            ..strokeWidth = math.max(3, t * view.scale),
        );
      }
      for (final o in s.plan.openings.values) {
        final (a, b) = s.openingEnds(o);
        canvas.drawLine(
          view.toScreen(a),
          view.toScreen(b),
          Paint()
            ..color = const Color(0xD9FFFFFF)
            ..strokeWidth = math.max(
              1.5,
              s.walls[o.wallId]!.$3 * view.scale / 2,
            ),
        );
      }
      for (final w in stairWells(s.plan)) {
        final p = [for (final (x, y) in w) view.toScreen(Offset(x, y))];
        final line = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        canvas
          ..drawPath(
            Path()..addPolygon(p, true),
            Paint()..color = color.withValues(alpha: .2),
          )
          ..drawPath(Path()..addPolygon(p, true), line)
          ..drawLine(p[0], p[2], line)
          ..drawLine(p[1], p[3], line);
      }
    }
  }

  @override
  bool shouldRepaint(_PilePainter o) => true;
}
