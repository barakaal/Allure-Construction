import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/database.dart';
import '../data/repository.dart';
import '../export/project_export.dart';
import 'format.dart';
import 'house_sheets.dart';
import 'materials_sheet.dart';
import 'merge_sheet.dart';
import 'plan_thumb.dart';
import 'purchases_view.dart';
import 'result_view.dart';
import 'site_view.dart';
import 'widgets.dart';

enum _Action { pdf, csv, backup, merge, rename, notes, delete }

class ProjectPage extends ConsumerWidget {
  const ProjectPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final state = ref.watch(projectProvider(id));
    final b = state.value;
    if (b == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: state.isLoading
              ? const CircularProgressIndicator()
              : Text(state.hasError ? l.loadError : l.projectMissing),
        ),
      );
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(b.project.name),
          actions: [
            PopupMenuButton<_Action>(
              onSelected: (a) => _run(context, ref, b, a),
              itemBuilder: (_) => [
                for (final (a, icon, text) in [
                  (_Action.pdf, Icons.picture_as_pdf_outlined, l.exportPdf),
                  (_Action.csv, Icons.table_chart_outlined, l.exportCsv),
                  (_Action.backup, Icons.save_alt, l.exportBackup),
                  (_Action.merge, Icons.call_merge, l.mergeMenu),
                  (_Action.notes, Icons.notes, l.notes),
                  (_Action.rename, Icons.edit_outlined, l.rename),
                  (_Action.delete, Icons.delete_outline, l.delete),
                ])
                  PopupMenuItem(
                    value: a,
                    child: Row(
                      children: [
                        Icon(icon),
                        const SizedBox(width: 12),
                        Text(text),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          bottom: TabBar(
            // Quatre onglets : ils défilent quand leurs noms ne tiennent plus.
            isScrollable:
                MediaQuery.sizeOf(context).width /
                    MediaQuery.textScalerOf(context).scale(1) <
                400,
            tabs: [
              Tab(text: l.plans),
              Tab(text: l.materials),
              Tab(text: l.purchases),
              Tab(text: l.site),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _PlansTab(b),
            _EstimatesTab(b),
            PurchasesView(b),
            SiteView(b),
          ],
        ),
      ),
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    ProjectBundle b,
    _Action a,
  ) async {
    final repo = ref.read(repositoryProvider), l = context.l;
    switch (a) {
      case _Action.pdf || _Action.csv || _Action.backup:
        await exportProject(context, ref, b, switch (a) {
          _Action.pdf => ExportFormat.pdf,
          _Action.csv => ExportFormat.csv,
          _ => ExportFormat.backup,
        });
      case _Action.merge:
        await openBackup(context, ref, only: id);
      case _Action.rename:
        final name = await askText(
          context,
          title: l.projectName,
          initial: b.project.name,
        );
        if (name != null) await repo.updateProject(id, name: name);
      case _Action.notes:
        final notes = await askText(
          context,
          title: l.notes,
          initial: b.project.notes,
          maxLines: 6,
          allowEmpty: true,
        );
        if (notes != null) await repo.updateProject(id, notes: notes);
      case _Action.delete:
        final router = GoRouter.of(context);
        if (await confirm(
          context,
          title: l.deleteProject(b.project.name),
          message: l.deleteProjectWarning,
          action: l.delete,
        )) {
          router.go('/');
          await repo.deleteProject(id);
        }
    }
  }
}

class _PlansTab extends ConsumerWidget {
  const _PlansTab(this.b);
  final ProjectBundle b;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    await addLevel(context, ref, b);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    return PageBody(
      children: [
        if (b.project.notes.isNotEmpty) Text(b.project.notes),
        if (b.plans.isEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(l.noPlans)),
        if (_levels.isNotEmpty) _house(context, ref, fmt),
        if (b.plans.isEmpty) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add),
            label: Text(l.newPlan),
          ),
        ],
        if (_separate.isNotEmpty) SectionTitle(l.separatePlans),
        for (final row in _separate) _tile(context, ref, row, fmt),
        if (_levels.isEmpty && b.plans.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add),
            label: Text(l.addLevel),
          ),
      ],
    );
  }

  static LevelRole _role(PlanRow p) => p.plan.shell.role;

  /// Niveaux de la maison, du plus haut au plus bas.
  List<PlanRow> get _levels => [
    ...b.plans.where((p) => _role(p) == LevelRole.storey).toList().reversed,
    ...b.plans.where((p) => _role(p) == LevelRole.basement),
  ];

  /// Variantes et bâtiments qui ne font pas partie de la maison.
  List<PlanRow> get _separate => [
    for (final p in b.plans)
      if (_role(p) == LevelRole.separate) p,
  ];

  /// La maison en une seule carte : maquette, puis ses étages en lignes.
  Widget _house(BuildContext context, WidgetRef ref, Fmt fmt) {
    final l = context.l, base = '/project/${b.project.id}';
    final drawn = b.house.levels;
    final area = drawn.fold(
      Quantity.zero(Dimension.area),
      (s, x) => s + planArea(x.plan),
    );
    void see() => context.go('$base/house');
    return PlanCard(
      plan: drawn.firstOrNull?.plan,
      house: b.house,
      name: l.house,
      onTap: see,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (drawn.isNotEmpty) ...[
            ListTile(
              title: Text(
                l.house,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              subtitle: Text(
                l.houseSummary(
                  drawn.length,
                  drawn.fold(0, (n, x) => n + x.plan.rooms.length),
                  fmt.area(area),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                onPressed: see,
                icon: const Icon(Icons.home_work_outlined),
                label: Text(l.seeHouse),
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (final row in _levels) ...[
            const Divider(height: 1),
            _row(
              context,
              ref,
              row,
              fmt,
              leading: Icon(
                _role(row) == LevelRole.basement
                    ? Icons.foundation
                    : Icons.layers_outlined,
              ),
            ),
          ],
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => _add(context, ref),
                  icon: const Icon(Icons.add),
                  label: Text(l.addLevel),
                ),
                if (drawn.length > 1)
                  TextButton.icon(
                    onPressed: () => context.go('$base/levels'),
                    icon: const Icon(Icons.grid_view),
                    label: Text(l.allLevels),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Met les pièces de [row] sur l'étage [to] : une maison dessinée pièce par
  /// pièce, chacune dans son plan, redevient un seul étage.
  Future<void> _join(
    BuildContext context,
    WidgetRef ref,
    PlanRow row,
    PlanRow to,
  ) async {
    final l = context.l;
    if (!await confirm(
          context,
          title: l.joinTitle(row.name, to.name),
          message: l.joinWarning(row.name, to.name),
          action: l.joinAction,
        ) ||
        !context.mounted) {
      return;
    }
    await guard(
      context,
      () => ref
          .read(repositoryProvider)
          .joinPlan(
            row.id,
            to.id,
            revision: l.revisionBeforeEdit,
            reason: Bi(
              'Les pièces de « ${row.name} » sont passées sur « ${to.name} ».',
              'The rooms of “${row.name}” moved onto “${to.name}”.',
            ),
          ),
    );
  }

  /// Plan à part, avec sa propre maquette.
  Widget _tile(BuildContext context, WidgetRef ref, PlanRow row, Fmt fmt) =>
      PlanCard(
        plan: row.plan,
        name: row.name,
        onTap: () => context.go('/project/${b.project.id}/plan/${row.id}'),
        child: _row(context, ref, row, fmt),
      );

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    PlanRow row,
    Fmt fmt, {
    Widget? leading,
  }) {
    final l = context.l, plan = row.plan, repo = ref.read(repositoryProvider);
    return ListTile(
      leading: leading,
      title: Text(row.name),
      subtitle: Text(
        l.planSummary(plan.rooms.length, fmt.area(planArea(plan))),
      ),
      onTap: () => context.go('/project/${b.project.id}/plan/${row.id}'),
      trailing: PopupMenuButton<bool?>(
        itemBuilder: (_) => [
          PopupMenuItem(value: true, child: Text(l.rename)),
          PopupMenuItem(
            onTap: () =>
                // Une variante ne s'empile pas sur la maison.
                repo.createPlan(
                  b.project.id,
                  l.copyOf(row.name),
                  plan: plan.updateShell(
                    plan.shell.copyWith(role: LevelRole.separate),
                  ),
                ),
            child: Text(l.duplicatePlan),
          ),
          if (plan.rooms.isNotEmpty)
            for (final to in _levels)
              if (to.id != row.id)
                PopupMenuItem(
                  onTap: () => _join(context, ref, row, to),
                  child: Text(l.joinLevel(to.name)),
                ),
          PopupMenuItem(value: false, child: Text(l.delete)),
        ],
        onSelected: (rename) async {
          if (rename == null) return;
          if (rename) {
            final n = await askText(
              context,
              title: l.levelName,
              initial: row.name,
            );
            if (n != null) await repo.renamePlan(row.id, n);
          } else if (await confirm(
            context,
            title: l.deletePlan(row.name),
            message: l.deletePlanWarning,
            action: l.delete,
          )) {
            await repo.deletePlan(
              row.id,
              reason: Bi(
                'Le plan « ${row.name} » a été supprimé.',
                'Plan “${row.name}” was deleted.',
              ),
            );
          }
        },
      ),
    );
  }
}

class _EstimatesTab extends ConsumerWidget {
  const _EstimatesTab(this.b);
  final ProjectBundle b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    final base = '/project/${b.project.id}/estimate';
    final pricing = Pricing(b, ref.watch(settingsProvider));
    final drawn = [
      for (final p in b.plans)
        if (b.drawn[p.id]!.rooms.isNotEmpty) p,
    ];
    return PageBody(
      children: [
        if (drawn.isEmpty && b.estimates.isEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(l.noPlanYet)),
        for (final p in drawn)
          () {
            final (cost, missing) = pricing.cost(b.listsFor(p.id));
            return Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(p.name),
                subtitle: Text(
                  [
                    '${l.simulatedCost} : ${fmt.money(cost)}',
                    if (missing > 0) l.unpriced(missing),
                  ].join('\n'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showMaterials(context, b.project.id, planId: p.id),
              ),
            );
          }(),
        if (b.estimates.isNotEmpty) SectionTitle(l.otherEstimates),
        for (final e in b.estimates)
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: Icon(
                e.stale != null
                    ? Icons.sync_problem
                    : e.planId == null
                    ? Icons.calculate_outlined
                    : Icons.architecture,
              ),
              title: Text(e.name),
              subtitle: Text(
                e.stale != null
                    ? l.staleShort
                    : e.value.lines
                          .map(
                            (x) =>
                                '${context.bi(x.label)} : ${fmt.purchase(x)}',
                          )
                          .join(' · '),
              ),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                ResultView(e.value, fmt: fmt, stale: e.staleReason),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        if (await confirm(
                          context,
                          title: l.deleteEstimate(e.name),
                          message: l.cannotUndo,
                          action: l.delete,
                        )) {
                          await ref
                              .read(repositoryProvider)
                              .deleteEstimate(e.id);
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: Text(l.delete),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go('$base/${e.id}'),
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l.edit),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: drawn.isEmpty
              ? null
              : () => showMaterials(context, b.project.id),
          icon: const Icon(Icons.checklist),
          label: Text(l.materialsFromPlan),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => context.go('$base/new'),
          icon: const Icon(Icons.add),
          label: Text(l.newEstimate),
        ),
      ],
    );
  }
}
