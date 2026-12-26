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
import 'plan_thumb.dart';
import 'purchases_view.dart';
import 'result_view.dart';
import 'widgets.dart';

enum _Action { pdf, csv, backup, rename, notes, delete }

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
      length: 3,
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
            tabs: [
              Tab(text: l.plans),
              Tab(text: l.materials),
              Tab(text: l.purchases),
            ],
          ),
        ),
        body: TabBarView(
          children: [_PlansTab(b), _EstimatesTab(b), PurchasesView(b)],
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
        if (b.plans.any((p) => p.plan.rooms.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton.tonalIcon(
              onPressed: () => context.go('/project/${b.project.id}/house'),
              icon: const Icon(Icons.home_work_outlined),
              label: Text(l.seeHouse),
            ),
          ),
        if (b.house.levels.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              onPressed: () => context.go('/project/${b.project.id}/levels'),
              icon: const Icon(Icons.layers_outlined),
              label: Text(l.allLevels),
            ),
          ),
        for (final row in b.plans) _tile(context, ref, row, fmt),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => _add(context, ref),
          icon: const Icon(Icons.add),
          label: Text(l.newPlan),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, PlanRow row, Fmt fmt) {
    final l = context.l, plan = row.plan, repo = ref.read(repositoryProvider);
    final area = plan.rooms.values.fold(
      Quantity.zero(Dimension.area),
      (s, r) => s + RoomTakeoff.of(plan, r).floorArea,
    );
    void open() => context.go('/project/${b.project.id}/plan/${row.id}');
    return PlanCard(
      plan: plan,
      name: row.name,
      onTap: open,
      child: ListTile(
        title: Text(row.name),
        subtitle: Text(l.planSummary(plan.rooms.length, fmt.area(area))),
        onTap: open,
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
