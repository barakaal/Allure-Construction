import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'decor_sheets.dart';
import 'format.dart';
import 'house_sheets.dart';
import 'widgets.dart';

/// Fondation de la maison : mode de construction, profondeurs déplacées sur la
/// coupe, hiver. Chaque choix s'applique aussitôt.
Future<void> showFoundation(BuildContext context, String projectId) =>
    lowSheet<void>(context, (_) => _FoundationSheet(projectId));

/// Ce que l'on déplace sur la coupe.
enum _Grip { exposed, depth, frost }

class _FoundationSheet extends ConsumerStatefulWidget {
  const _FoundationSheet(this.projectId);
  final String projectId;
  @override
  ConsumerState<_FoundationSheet> createState() => _FoundationSheetState();
}

class _FoundationSheetState extends ConsumerState<_FoundationSheet> {
  final _archived = <String>{};

  /// Valeurs en cours de déplacement, et cadre figé pendant le geste.
  FoundationSpec? _draft;
  (double, double)? _frame;
  double _at = 0;

  Future<void> _save(String id, Plan plan) => guard(
    context,
    () => ref
        .read(repositoryProvider)
        .savePlan(
          id,
          plan,
          revision: _archived.add(id) ? context.l.revisionBeforeEdit : null,
        ),
  );

  Future<void> _dig(Plan above, FoundationSpec? now) async {
    final l = context.l, name = context.bi(LevelRole.basement.label);
    if (!await confirm(
          context,
          title: l.digBasement,
          message: l.digBasementHint,
          action: l.digBasementDo,
        ) ||
        !mounted) {
      return;
    }
    await guard(
      context,
      () => ref
          .read(repositoryProvider)
          .createPlan(
            widget.projectId,
            name,
            plan: basementUnder(above, LevelCopy.outline, name, spec: now),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final b = ref.watch(projectProvider(widget.projectId)).value;
    if (b == null) return const SizedBox(height: 80);
    final house = Building([for (final p in b.plans) (p.id, p.name, p.plan)]);
    if (house.levels.isEmpty) return const SizedBox(height: 80);
    final low = house.levels.first, plan = low.plan, shell = plan.shell;
    final saved = shell.foundation, spec = _draft ?? saved;
    void set(FoundationSpec? s) =>
        _save(low.id, plan.updateShell(shell.copyWith(foundation: () => s)));

    FoundationModel model(FoundationSpec s, {bool cellar = false}) =>
        foundationModel(
          plan.updateShell(
            shell.copyWith(
              role: cellar ? LevelRole.basement : shell.role,
              foundation: () => s,
            ),
          ),
          toZero: low.basement ? -low.base : null,
        )!;

    final now = spec == null ? null : model(spec);
    Quantity len(Rational r) => Quantity(r, Dimension.linear);
    Widget size(
      String label,
      Rational? value,
      FoundationSpec Function(Rational) change, {
      FoundationSpec Function()? clear,
    }) => InputChip(
      label: Text(
        '$label : ${value == null ? l.notSet : fmt.length(len(value))}',
      ),
      onPressed: () => askLength(
        context,
        label,
        value ?? rat('508/10000'),
        fmt,
        (v) => set(change(v)),
      ),
      deleteButtonTooltipMessage: l.delete,
      onDeleted: value == null || clear == null ? null : () => set(clear()),
    );

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        SectionTitle(l.foundation),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final t in FoundationType.values)
                _TypeCard(
                  model: model(
                    (saved ?? FoundationSpec.standard(t)).as(t),
                    cellar: t == FoundationType.full,
                  ),
                  label: context.bi(t.label),
                  selected: now?.type == t,
                  // Un sous-sol a forcément ses murs pleine hauteur.
                  onTap: low.basement && t != FoundationType.full
                      ? null
                      : () => t == FoundationType.full && !low.basement
                            ? _dig(plan, saved)
                            : set((saved ?? FoundationSpec.standard(t)).as(t)),
                ),
            ],
          ),
        ),
        if (low.basement)
          Text(l.basementOnly, style: Theme.of(context).textTheme.bodySmall),
        if (now == null || spec == null)
          Notice(l.foundationStart)
        else ...[
          const SizedBox(height: 4),
          Text(context.bi(now.type.about)),
          const SizedBox(height: 8),
          _section(context, now, spec, fmt, set),
          Text(l.foundationDrag, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              size(
                l.exposedHeight,
                spec.exposed,
                (v) => spec.copyWith(exposed: v),
              ),
              if (now.type != FoundationType.full)
                size(
                  l.footingDepth,
                  spec.depth,
                  (v) => spec.copyWith(depth: v),
                ),
              size(
                l.frostDepth,
                spec.frost,
                (v) => spec.copyWith(frost: () => v),
                clear: () => spec.copyWith(frost: () => null),
              ),
              if (spec.frost != null &&
                  now.type != FoundationType.full &&
                  spec.depth < spec.frost!)
                ActionChip(
                  avatar: const Icon(Icons.vertical_align_bottom),
                  label: Text(l.lowerToFrost),
                  onPressed: () => set(spec.copyWith(depth: spec.frost)),
                ),
            ],
          ),
          if (now.type != FoundationType.screws) ...[
            SectionTitle(l.pourWeather),
            Wrap(
              spacing: 6,
              children: [
                for (final w in WinterMode.values)
                  ChoiceChip(
                    avatar: Icon(switch (w) {
                      WinterMode.none => Icons.wb_sunny_outlined,
                      WinterMode.blankets => Icons.ac_unit,
                      WinterMode.shelter => Icons.night_shelter_outlined,
                    }),
                    showCheckmark: false,
                    label: Text(context.bi(w.label)),
                    selected: spec.winter == w,
                    onSelected: (_) => set(spec.copyWith(winter: w)),
                  ),
              ],
            ),
            if (spec.isWinter)
              Row(
                children: [
                  Expanded(child: Text(l.protectionDays(spec.days))),
                  IconButton(
                    tooltip: l.fewerDays,
                    icon: const Icon(Icons.remove),
                    onPressed: spec.days <= 1
                        ? null
                        : () => set(spec.copyWith(days: spec.days - 1)),
                  ),
                  IconButton(
                    tooltip: l.moreDays,
                    icon: const Icon(Icons.add),
                    onPressed: spec.days >= 60
                        ? null
                        : () => set(spec.copyWith(days: spec.days + 1)),
                  ),
                ],
              ),
          ],
          if (now.notes.isNotEmpty)
            Notice(now.notes.map(context.bi).join('\n')),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calculate_outlined),
            title: Text(
              [
                if (now.concrete.signum > 0)
                  l.concreteAmount(fmt.quantity(now.volume(now.concrete))),
                if (now.type.posts) l.postCount(now.posts.length),
                if (now.excavation.signum > 0)
                  l.excavationAmount(fmt.quantity(now.volume(now.excavation))),
              ].join(' · '),
            ),
            subtitle: Text(l.foundationInList),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l.moreDimensions),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  if (now.type != FoundationType.slab)
                    size(
                      now.type.posts ? l.postDiameter : l.wallThickness,
                      spec.wall,
                      (v) => spec.copyWith(wall: v),
                    ),
                  if (now.type != FoundationType.screws)
                    size(
                      now.type == FoundationType.slab
                          ? l.edgeWidth
                          : l.footingWidth,
                      spec.footingWidth,
                      (v) => spec.copyWith(footingWidth: v),
                    ),
                  if (now.type != FoundationType.screws &&
                      now.type != FoundationType.slab)
                    size(
                      l.footingHeight,
                      spec.footingHeight,
                      (v) => spec.copyWith(footingHeight: v),
                    ),
                  if (now.type.onGround) ...[
                    size(
                      l.slabThickness,
                      spec.slab,
                      (v) => spec.copyWith(slab: v),
                    ),
                    size(
                      l.gravelBed,
                      spec.gravel,
                      (v) => spec.copyWith(gravel: v),
                    ),
                  ],
                  if (now.type.posts)
                    size(
                      l.postSpacing,
                      spec.spacing,
                      (v) => spec.copyWith(spacing: v),
                    ),
                  if (!now.type.onGround)
                    size(
                      l.woodFloor,
                      spec.floor,
                      (v) => spec.copyWith(floor: v),
                    ),
                  if (!now.type.posts) ...[
                    size(
                      l.rigidFoam,
                      spec.foam,
                      (v) => spec.copyWith(foam: () => v),
                      clear: () => spec.copyWith(foam: () => null),
                    ),
                    if (now.type != FoundationType.full)
                      size(
                        l.foamSkirt,
                        spec.wing,
                        (v) => spec.copyWith(wing: () => v),
                        clear: () => spec.copyWith(wing: () => null),
                      ),
                    size(
                      l.barGrid,
                      spec.barSpacing,
                      (v) => spec.copyWith(barSpacing: () => v),
                      clear: () => spec.copyWith(barSpacing: () => null),
                    ),
                  ],
                  if (now.type != FoundationType.screws)
                    size(
                      l.workSpace,
                      spec.clearance,
                      (v) => spec.copyWith(clearance: v),
                    ),
                  if (now.type.walls)
                    FilterChip(
                      label: Text(l.icfWalls),
                      selected: spec.icf,
                      onSelected: (v) => set(spec.copyWith(icf: v)),
                    ),
                  if (!now.type.posts)
                    FilterChip(
                      label: Text(l.footingDrain),
                      selected: spec.drain,
                      onSelected: (v) => set(spec.copyWith(drain: v)),
                    ),
                ],
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => set(null),
              icon: const Icon(Icons.delete_outline),
              label: Text(l.removeFoundation),
            ),
          ),
        ],
        Text(l.foundationNotice, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _section(
    BuildContext context,
    FoundationModel now,
    FoundationSpec spec,
    Fmt fmt,
    void Function(FoundationSpec) set,
  ) {
    final l = context.l, theme = Theme.of(context);
    final (hi, lo) = _frame ?? _SectionPainter.frameOf(now);
    const height = 190.0;
    final scale = height / (hi - lo);
    double y(double z) => (hi - z) * scale;
    Quantity len(Rational r) => Quantity(r, Dimension.linear);

    Widget grip(_Grip g, double z, String label, Rational value) {
      // Pas du geste : 1 po ou 1 cm.
      final step = fmt.imperial ? rat('254/10000') : rat('1/100');
      FoundationSpec moved(Rational v) {
        final x = maxR(g == _Grip.exposed ? Rational.zero : step, v);
        return switch (g) {
          _Grip.exposed => spec.copyWith(exposed: x),
          _Grip.depth => spec.copyWith(depth: x),
          _Grip.frost => spec.copyWith(frost: () => x),
        };
      }

      // Vers le bas, tout grandit : la partie hors sol, la profondeur, le gel.
      void end() {
        final d = _draft;
        setState(() => _draft = _frame = null);
        if (d != null) set(d);
      }

      return Positioned(
        // Le gel à gauche : il tombe souvent à la hauteur de la semelle.
        left: g == _Grip.frost ? 0 : null,
        right: g == _Grip.frost ? null : 0,
        top: (y(z) - 24).clamp(0, height - 48),
        child: Semantics(
          slider: true,
          label: label,
          value: fmt.length(len(value)),
          increasedValue: fmt.length(len(value + step)),
          decreasedValue: fmt.length(len(maxR(Rational.zero, value - step))),
          onIncrease: () => set(moved(value + step)),
          onDecrease: () => set(moved(value - step)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => setState(() {
              _frame = (hi, lo);
              _at = value.toDouble();
            }),
            onVerticalDragUpdate: (d) => setState(() {
              _at = math.min(_at + d.delta.dy / scale, 12);
              _draft = moved(
                rat((math.max(0, _at) / step.toDouble()).round()) * step,
              );
            }),
            onVerticalDragEnd: (_) => end(),
            onVerticalDragCancel: end,
            child: SizedBox(
              height: 48,
              child: Center(
                child: ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: g == _Grip.frost
                          ? const Color(0xFF1F5FA8)
                          : theme.colorScheme.inverseSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.unfold_more,
                          size: 16,
                          color: g == _Grip.frost
                              ? Colors.white
                              : theme.colorScheme.onInverseSurface,
                        ),
                        Text(
                          '$label ${fmt.length(len(value))}',
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.4),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: g == _Grip.frost
                                ? Colors.white
                                : theme.colorScheme.onInverseSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                image: true,
                label: l.sectionLabel(context.bi(now.type.label)),
                child: CustomPaint(painter: _SectionPainter(now, hi, lo)),
              ),
            ),
            if (spec.frost case final f?)
              grip(_Grip.frost, (now.grade - f).toDouble(), l.frostDepth, f),
            if (now.type != FoundationType.full)
              grip(
                _Grip.depth,
                now.bottom.toDouble(),
                l.footingDepth,
                spec.depth,
              ),
            grip(
              _Grip.exposed,
              now.grade.toDouble(),
              l.exposedHeight,
              spec.exposed,
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.model,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final FoundationModel model;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final (hi, lo) = _SectionPainter.frameOf(model);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 124,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                children: [
                  Container(
                    height: 88,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? c.primary : c.outlineVariant,
                        width: selected ? 3 : 1,
                      ),
                    ),
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _SectionPainter(model, hi, lo, small: true),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium,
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

/// Coupe verticale à l'échelle : terrain à gauche, maison à droite.
class _SectionPainter extends CustomPainter {
  _SectionPainter(this.model, this.hi, this.lo, {this.small = false});
  final FoundationModel model;
  final double hi, lo;
  final bool small;

  /// Hauteurs montrées, plancher du niveau à zéro.
  static (double, double) frameOf(FoundationModel m) {
    final frost = m.spec.frost;
    final low = math.min(
      m.bottom.toDouble(),
      frost == null ? 0.0 : (m.grade - frost).toDouble(),
    );
    final top = m.type == FoundationType.full
        ? m.toZero.toDouble() + .5
        : math.max(.7, m.grade.toDouble() + .3);
    final need = math.max(2.2, top - low + .35);
    return (top, top - need);
  }

  static const _soil = Color(0xFFA98B68), _dug = Color(0xFFC9B08C);
  static const _concrete = Color(0xFFB4B9BD), _edge = Color(0xFF5D6368);
  static const _wood = Color(0xFFD8AC6C), _foam = Color(0xFFE59AAE);

  @override
  void paint(Canvas canvas, Size size) {
    final m = model, s = m.spec, k = size.height / (hi - lo);
    final x0 = size.width * (small ? .42 : .3);
    double y(num z) => (hi - z) * k;
    double x(num v) => x0 + v * k;
    void box(num a, num b, num z0, num z1, Color c, {bool line = true}) {
      if (b <= a || z1 <= z0) return;
      final r = Rect.fromLTRB(x(a), y(z1), x(b), y(z0));
      canvas.drawRect(r, Paint()..color = c);
      if (line) {
        canvas.drawRect(
          r,
          Paint()
            ..color = _edge
            ..style = PaintingStyle.stroke
            ..strokeWidth = small ? .8 : 1.2,
        );
      }
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFDCEBF5),
    );
    final far = (size.width - x0) / k + 1, near = -x0 / k - 1;
    final grade = m.grade.toDouble(), bottom = m.bottom.toDouble();
    final footTop = m.footTop.toDouble(), wallTop = m.wallTop.toDouble();
    final wall = s.wall.toDouble(), foot = s.footingWidth.toDouble();
    final toe = math.max(0.0, (foot - wall) / 2);
    final slab = s.slab.toDouble(), foam = s.foam?.toDouble() ?? 0;
    final gravel = s.gravel.toDouble();
    box(near, far, lo - 1, grade, _soil, line: false);

    final type = m.type;
    // Fouille remblayée : bord en pente jusqu'au terrain.
    if (type != FoundationType.screws && bottom < grade) {
      final w = s.clearance.toDouble(), run = s.sideSlope.toDouble();
      final out = type == FoundationType.slab ? 0.0 : toe;
      final back = type == FoundationType.piers ? foot - toe : far;
      canvas.drawPath(
        Path()
          ..moveTo(x(-out - w), y(bottom))
          ..lineTo(x(-out - w - (grade - bottom) * run), y(grade))
          ..lineTo(x(type.posts ? back + w : far), y(grade))
          ..lineTo(x(type.posts ? back + w : far), y(bottom))
          ..close(),
        Paint()..color = _dug,
      );
    }
    // Herbe devant la maison seulement.
    canvas.drawRect(
      Rect.fromLTRB(0, y(grade), x(0), y(grade) + (small ? 3 : 6)),
      Paint()..color = const Color(0xFF6E9A54),
    );

    if (type.onGround) {
      final a = type == FoundationType.slab ? 0.0 : wall;
      box(a, far, -slab - foam - gravel, -slab - foam, const Color(0xFF8D8A84));
      if (foam > 0) box(a, far, -slab - foam, -slab, _foam);
    }
    void bars(Iterable<(double, double)> at) {
      if (small) return;
      for (final (a, z) in at) {
        canvas.drawCircle(
          Offset(x(a), y(z)),
          math.max(2, .012 * k),
          Paint()..color = const Color(0xFFB2431F),
        );
      }
    }

    switch (type) {
      case FoundationType.slab:
        canvas.drawPath(
          Path()..addPolygon([
            Offset(x(0), y(0)),
            Offset(x(far), y(0)),
            Offset(x(far), y(-slab)),
            Offset(x(foot), y(-slab)),
            Offset(x(foot), y(math.min(bottom, -slab))),
            Offset(x(0), y(math.min(bottom, -slab))),
          ], true),
          Paint()..color = _concrete,
        );
        bars([
          for (var i = 0; i < s.footingBars; i++)
            (foot * (i + 1) / (s.footingBars + 1), bottom + .08),
        ]);
      case FoundationType.screws || FoundationType.piers:
        for (var i = 0; i * s.spacing.toDouble() < far; i++) {
          final a = i * s.spacing.toDouble();
          if (type == FoundationType.piers) {
            box(a - toe, a + wall + toe, bottom, footTop, _concrete);
            box(a, a + wall, footTop, wallTop, _concrete);
          } else {
            const steel = Color(0xFF6E767D);
            final c = a + wall / 2, r = wall * .2;
            box(c - r, c + r, bottom, wallTop, steel);
            box(c - wall / 2, c + wall / 2, bottom + .12, bottom + .15, steel);
          }
        }
      default:
        box(-toe, wall + toe, bottom, footTop, _concrete);
        box(0, wall, footTop, wallTop, _concrete);
        if (s.icf) {
          box(-.064, 0, footTop, wallTop, const Color(0xFFF0F0EC));
          box(wall, wall + .064, footTop, wallTop, const Color(0xFFF0F0EC));
        } else if (foam > 0) {
          box(-foam, 0, footTop, math.max(footTop, grade), _foam);
        }
        if (type.onGround) box(wall, far, -slab, 0, _concrete);
        bars([
          for (var i = 0; i < s.footingBars; i++)
            (-toe + foot * (i + 1) / (s.footingBars + 1), bottom + .08),
        ]);
    }
    if (s.wing case final w? when !type.posts && type != FoundationType.full) {
      final z = grade - .3;
      box(-w.toDouble(), 0, z - math.max(foam, .05), z, _foam);
    }
    if (s.drain && !type.posts) {
      final r = .05, c = Offset(x(-toe - .1), y(bottom + .06));
      canvas
        ..drawCircle(c, r * k, Paint()..color = const Color(0xFF2B2E33))
        ..drawCircle(c, r * k * .6, Paint()..color = const Color(0xFF9FC6E4));
    }

    // Plancher de bois et pied du mur.
    final floor = type == FoundationType.full
        ? m.toZero.toDouble()
        : (type.onGround ? 0.0 : 0.0);
    if (!type.onGround || type == FoundationType.full) {
      final under = type == FoundationType.full
          ? m.plan.shell.floorAbove.toDouble()
          : s.floor.toDouble();
      box(0, far, floor - under, floor, _wood);
    }
    box(0, math.max(.14, .089), floor, hi + 1, const Color(0xFFEBCB94));

    if (s.isWinter) {
      final paint = Paint()
        ..color = const Color(0xFF2E6FB7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = small ? 2 : 3.5;
      if (s.winter == WinterMode.shelter) {
        final a = -toe - s.clearance.toDouble(), top = grade + 1.6;
        canvas.drawPath(
          Path()
            ..moveTo(x(a), y(grade))
            ..lineTo(x(a), y(math.min(hi - .1, top)))
            ..lineTo(size.width, y(math.min(hi - .1, top))),
          paint,
        );
      } else {
        canvas.drawPath(
          Path()
            ..moveTo(x(-toe - .5), y(grade) - 3)
            ..lineTo(x(-.04), y(grade) - 3)
            ..lineTo(x(-.04), y(math.max(grade, math.min(wallTop, floor)))),
          paint,
        );
      }
    }

    if (s.frost case final f?) {
      final z = y(grade - f.toDouble()),
          paint = Paint()
            ..color = const Color(0xFF1F5FA8)
            ..strokeWidth = small ? 1.2 : 2;
      for (var a = 0.0; a < size.width; a += 12) {
        canvas.drawLine(Offset(a, z), Offset(a + 7, z), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SectionPainter o) =>
      o.model.spec != model.spec ||
      o.model.plan != model.plan ||
      o.hi != hi ||
      o.lo != lo;
}
