import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'decor_sheets.dart';
import 'format.dart';
import 'param_form.dart';
import 'widgets.dart';

/// Niveau de référence pour en créer un autre : le plus proche en hauteur.
Plan? _neighbour(Building b, LevelRole role) => b.levels.isEmpty
    ? null
    : role == LevelRole.basement
    ? b.levels.first.plan
    : b.levels.last.plan;

/// Crée un étage, un sous-sol ou un plan à part, puis l'ouvre.
Future<void> addLevel(
  BuildContext context,
  WidgetRef ref,
  ProjectBundle b,
) async {
  final router = GoRouter.of(context), l = context.l;
  final repo = ref.read(repositoryProvider);
  final house = Building([for (final p in b.plans) (p.id, p.name, p.plan)]);
  var role = LevelRole.storey;
  var copy = LevelCopy.rooms;
  if (house.levels.isNotEmpty) {
    final pick = await lowSheet<(LevelRole, LevelCopy)>(
      context,
      (context) => _NewLevel(basement: !house.levels.first.basement),
    );
    if (pick == null || !context.mounted) return;
    (role, copy) = pick;
  }
  final name = await askText(
    context,
    title: l.levelName,
    initial: house.levels.isEmpty && b.plans.isEmpty
        ? l.groundFloor
        : switch (role) {
            LevelRole.storey => l.storeyNumber(
              house.levels.where((x) => !x.basement).length,
            ),
            LevelRole.basement => context.bi(LevelRole.basement.label),
            LevelRole.separate => '',
          },
  );
  if (name == null) return;
  final from = role == LevelRole.separate ? null : _neighbour(house, role);
  final id = await repo.createPlan(
    b.project.id,
    name,
    plan: from == null
        ? role == LevelRole.storey
              ? Plan.empty
              : Plan.empty.updateShell(Shell.initial.copyWith(role: role))
        : role == LevelRole.basement && from.shell.foundation != null
        ? basementUnder(from, copy, name, spec: from.shell.foundation)
        : levelFrom(from, copy, role: role, outlineName: name),
  );
  router.go('/project/${b.project.id}/plan/$id');
}

class _NewLevel extends StatefulWidget {
  const _NewLevel({required this.basement});
  final bool basement;
  @override
  State<_NewLevel> createState() => _NewLevelState();
}

class _NewLevelState extends State<_NewLevel> {
  var _role = LevelRole.storey;
  var _copy = LevelCopy.rooms;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        SectionTitle(l.newLevel),
        Wrap(
          spacing: 8,
          children: [
            for (final (r, icon, text) in [
              (LevelRole.storey, Icons.arrow_upward, l.storeyAbove),
              (LevelRole.basement, Icons.arrow_downward, l.basementBelow),
              (LevelRole.separate, Icons.call_split, l.separatePlan),
            ])
              ChoiceChip(
                avatar: Icon(icon),
                label: Text(text),
                selected: _role == r,
                onSelected: (_) => setState(() => _role = r),
              ),
          ],
        ),
        if (_role != LevelRole.separate) ...[
          SectionTitle(l.startFrom),
          RadioGroup<LevelCopy>(
            groupValue: _copy,
            onChanged: (v) => setState(() => _copy = v!),
            child: Column(
              children: [
                for (final (c, text) in [
                  (LevelCopy.rooms, l.sameRooms),
                  (LevelCopy.outline, l.sameOutline),
                  (LevelCopy.empty, l.emptyLevel),
                ])
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: c,
                    title: Text(text),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => Navigator.pop(context, (_role, _copy)),
          child: Text(l.continueAction),
        ),
      ],
    );
  }
}

/// Revêtement, toit et place d'un niveau; chaque choix s'applique aussitôt.
/// [roofOnly] : le toit seulement.
Future<void> showShell(
  BuildContext context,
  String projectId,
  String planId, {
  bool roofOnly = false,
}) => lowSheet<void>(
  context,
  (_) => _ShellSheet(projectId, planId, roofOnly: roofOnly),
);

class _ShellSheet extends ConsumerStatefulWidget {
  const _ShellSheet(this.projectId, this.planId, {this.roofOnly = false});
  final String projectId, planId;
  final bool roofOnly;
  @override
  ConsumerState<_ShellSheet> createState() => _ShellSheetState();
}

class _ShellSheetState extends ConsumerState<_ShellSheet> {
  late String _id = widget.planId;
  final _archived = <String>{};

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

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final b = ref.watch(projectProvider(widget.projectId)).value;
    final row = b?.plans.where((p) => p.id == _id).firstOrNull;
    if (b == null || row == null) return const SizedBox(height: 80);
    final plan = row.plan, shell = plan.shell;
    final roof = shell.roof ?? RoofSpec.standard(RoofType.gable);
    void set(Shell s) => _save(row.id, plan.updateShell(s));
    void setRoof(RoofSpec r) => set(shell.copyWith(roof: () => r));
    final small = Theme.of(context).textTheme.bodySmall;
    final all = !widget.roofOnly;
    List<Widget> colors(
      String original,
      int base,
      String? now,
      void Function(String?) pick,
    ) => [
      Wrap(
        children: [
          Swatch(
            color: Color(base),
            label: original,
            selected: now == null,
            onTap: () => pick(null),
          ),
          for (final e in exteriorColors.entries)
            Swatch(
              color: Color(argb(e.key)),
              label: context.bi(e.value),
              selected: now == e.key,
              onTap: () => pick(e.key),
            ),
        ],
      ),
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (b.plans.length > 1)
          Wrap(
            spacing: 6,
            children: [
              for (final p in b.plans)
                if (all || p.plan.shell.role != LevelRole.basement)
                  ChoiceChip(
                    label: Text(p.name),
                    selected: p.id == _id,
                    onSelected: (_) => setState(() => _id = p.id),
                  ),
            ],
          ),
        if (all) ...[
          SectionTitle(l.cladding),
          Wrap(
            children: [
              for (final e in claddings.entries)
                Swatch(
                  color: Color(e.value.color),
                  finish: e.value,
                  label: context.bi(e.value.name),
                  selected: shell.cladding == e.key,
                  onTap: () => set(
                    shell.copyWith(cladding: e.key, claddingColor: () => null),
                  ),
                ),
            ],
          ),
          SectionTitle(l.claddingColor),
          ...colors(
            l.originalColor,
            (claddings[shell.cladding] ?? claddings[defaultCladding]!).color,
            shell.claddingColor,
            (c) => set(shell.copyWith(claddingColor: () => c)),
          ),
          if (b.plans.length > 1)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  for (final p in b.plans) {
                    final q = p.plan;
                    if (q.shell.role != LevelRole.storey) continue;
                    await _save(
                      p.id,
                      q.updateShell(
                        q.shell.copyWith(
                          cladding: shell.cladding,
                          claddingColor: () => shell.claddingColor,
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.layers_outlined),
                label: Text(l.sameOnAllStoreys),
              ),
            ),
        ],
        if (shell.role != LevelRole.basement) ...[
          SectionTitle(l.roof),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: Text(l.noRoof),
                selected: shell.roof == null,
                onSelected: (_) => set(shell.copyWith(roof: () => null)),
              ),
              for (final t in RoofType.values)
                ChoiceChip(
                  label: Text(context.bi(t.label)),
                  selected: shell.roof?.type == t,
                  onSelected: (_) {
                    final s = RoofSpec.standard(t), old = shell.roof;
                    setRoof(
                      old == null
                          ? s
                          : s.copyWith(
                              framing: old.framing,
                              ice: old.ice,
                              winter: old.winter,
                              overhang: old.overhang,
                              turn: old.turn,
                              color: () => old.color,
                              covering: t == RoofType.flat
                                  ? null
                                  : old.covering,
                            ),
                    );
                  },
                ),
            ],
          ),
          if (shell.roof != null) ...[
            if (roof.type != RoofType.flat)
              Row(
                children: [
                  Expanded(child: Text(l.slopeIn12(fmt.number(roof.rise)))),
                  IconButton(
                    tooltip: l.lessSlope,
                    icon: const Icon(Icons.remove),
                    onPressed: roof.rise <= rat(1)
                        ? null
                        : () => setRoof(
                            roof.copyWith(rise: roof.rise - Rational.one),
                          ),
                  ),
                  IconButton(
                    tooltip: l.moreSlope,
                    icon: const Icon(Icons.add),
                    onPressed: roof.rise >= rat(24)
                        ? null
                        : () => setRoof(
                            roof.copyWith(rise: roof.rise + Rational.one),
                          ),
                  ),
                  if (roof.type != RoofType.hip)
                    IconButton(
                      tooltip: l.turnRoof,
                      icon: const Icon(Icons.rotate_90_degrees_ccw),
                      onPressed: () =>
                          setRoof(roof.copyWith(turn: (roof.turn + 1) % 4)),
                    ),
                ],
              ),
            _length(
              l.overhang,
              roof.overhang,
              fmt,
              (v) => setRoof(roof.copyWith(overhang: v)),
            ),
            if (roof.type != RoofType.flat) ...[
              SectionTitle(l.roofBuilt),
              Wrap(
                spacing: 6,
                children: [
                  for (final f in RoofFraming.values)
                    ChoiceChip(
                      label: Text(context.bi(f.label)),
                      selected: roof.framing == f,
                      onSelected: (_) => setRoof(roof.copyWith(framing: f)),
                    ),
                ],
              ),
              Text(context.bi(roof.framing.about), style: small),
            ],
            SectionTitle(l.coldWeather),
            if (roof.type != RoofType.flat)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.ac_unit),
                title: Text(l.iceMembrane),
                subtitle: Text(l.iceMembraneHint),
                value: roof.ice,
                onChanged: (v) => setRoof(roof.copyWith(ice: v)),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.severe_cold),
              title: Text(l.winterRoof),
              subtitle: Text(l.winterRoofHint),
              value: roof.winter,
              onChanged: (v) => setRoof(roof.copyWith(winter: v)),
            ),
            SectionTitle(l.roofCovering),
            Wrap(
              children: [
                for (final e in roofings.entries)
                  Swatch(
                    color: Color(e.value.color),
                    finish: e.value,
                    label: context.bi(e.value.name),
                    selected: roof.covering == e.key,
                    onTap: () => setRoof(
                      roof.copyWith(covering: e.key, color: () => null),
                    ),
                  ),
              ],
            ),
            SectionTitle(l.roofColor),
            ...colors(
              l.originalColor,
              (roofings[roof.covering] ?? roofings[defaultRoofing]!).color,
              roof.color,
              (c) => setRoof(roof.copyWith(color: () => c)),
            ),
          ],
        ],
        if (all) ...[
          SectionTitle(l.levelPlace),
          Wrap(
            spacing: 6,
            children: [
              for (final r in LevelRole.values)
                ChoiceChip(
                  label: Text(context.bi(r.label)),
                  selected: shell.role == r,
                  onSelected: (_) => set(shell.copyWith(role: r)),
                ),
            ],
          ),
          _length(
            l.floorAbove,
            shell.floorAbove,
            fmt,
            (v) => set(shell.copyWith(floorAbove: v)),
          ),
        ],
        Text(l.shellNotice, style: small),
      ],
    );
  }

  Widget _length(
    String label,
    Rational value,
    Fmt fmt,
    void Function(Rational) set,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(label),
    subtitle: Text(fmt.length(Quantity(value, Dimension.linear))),
    trailing: const Icon(Icons.edit_outlined),
    onTap: () => askLength(context, label, value, fmt, set),
  );
}

/// Demande une longueur d'enveloppe ou de fondation.
Future<void> askLength(
  BuildContext context,
  String label,
  Rational value,
  Fmt fmt,
  void Function(Rational) set,
) => showParamDialog(
  context,
  title: label,
  fmt: fmt,
  specs: [
    lengthParam(
      'v',
      label,
      label,
      imperial: Unit.inch,
      metric: Unit.centimetre,
      allowZero: true,
    ),
  ],
  initial: {'v': Quantity(value, Dimension.linear)},
  onSubmit: (v) => set((v['v']! as Quantity).si),
);

/// Sous-sol creusé sous [above]. Il reprend la fondation dessinée, sinon les
/// valeurs de départ.
Plan basementUnder(
  Plan above,
  LevelCopy copy,
  String name, {
  FoundationSpec? spec,
}) {
  final p = levelFrom(above, copy, role: LevelRole.basement, outlineName: name);
  return p.updateShell(
    p.shell.copyWith(
      foundation: () => (spec ?? FoundationSpec.standard(FoundationType.full))
          .as(FoundationType.full),
    ),
  );
}

/// Surfaces de l'enveloppe, avec accès direct aux calculs de matériaux.
Future<void> showEnvelope(
  BuildContext context,
  String projectId,
  Building house,
) => lowSheet<void>(
  context,
  (_) => Consumer(
    builder: (context, ref, _) {
      final l = context.l, fmt = fmtOf(context, ref);
      Quantity area(Rational r) => Quantity(r, Dimension.area);
      Quantity len(Rational r) => Quantity(r, Dimension.linear);
      Widget row(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(a)),
            const SizedBox(width: 12),
            Text(b, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
      Widget go(String id, Map<String, Object?> values) => ActionChip(
        avatar: const Icon(Icons.calculate_outlined),
        label: Text(context.bi(calculatorById(id).name)),
        onPressed: () {
          final router = GoRouter.of(context);
          Navigator.pop(context);
          router.go('/project/$projectId/estimate/new?calc=$id', extra: values);
        },
      );
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (var i = house.levels.length - 1; i >= 0; i--)
            ...() {
              final level = house.levels[i], t = shellTakeoff(house, i);
              final roof = t.roof;
              return [
                SectionTitle(level.name),
                row(l.grossFacade, fmt.area(t.facade)),
                if (t.gables.si.signum > 0) row(l.gables, fmt.area(t.gables)),
                row(l.openingsToDeduct, fmt.area(t.openings)),
                if (roof != null && !roof.isEmpty) ...[
                  row(l.roofArea, fmt.area(area(roof.area))),
                  row(l.roofProjected, fmt.area(area(roof.projected))),
                  row(l.eavesLength, fmt.length(len(roof.eaves))),
                  row(l.rakesLength, fmt.length(len(roof.rakes))),
                  row(l.soffitArea, fmt.area(area(roof.soffit))),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    if (!level.basement)
                      go('siding', {'area': t.siding, 'openings': t.openings}),
                    if (roof != null && !roof.isEmpty) ...[
                      go('roofing', {
                        'area': area(roof.projected),
                        'rise': Quantity.count(roof.spec.slope * rat(12)),
                      }),
                      if (roof.spec.overhang.signum > 0)
                        go('eaves', {
                          'length': len(roof.eaves + roof.rakes),
                          'soffitDepth': len(roof.spec.overhang),
                        }),
                    ],
                  ],
                ),
              ];
            }(),
          const SizedBox(height: 8),
          Text(l.envelopeNotice, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    },
  ),
);
