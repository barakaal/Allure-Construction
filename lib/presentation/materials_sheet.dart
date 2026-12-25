import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'format.dart';
import 'home_page.dart';
import 'widgets.dart';

Future<void> showMaterials(BuildContext context, String projectId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _MaterialsSheet(projectId, GoRouter.of(context)),
    );

/// Toutes les listes calculables d'un plan, à cocher.
class _MaterialsSheet extends ConsumerStatefulWidget {
  const _MaterialsSheet(this.projectId, this.router);
  final String projectId;
  final GoRouter router;
  @override
  ConsumerState<_MaterialsSheet> createState() => _MaterialsSheetState();
}

class _MaterialsSheetState extends ConsumerState<_MaterialsSheet> {
  String? _planId;

  /// Choix qui diffèrent de l'état proposé.
  final _flipped = <String>{};
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final b = ref.watch(projectProvider(widget.projectId)).value;
    final rows = [
      for (final p in b?.plans ?? const <PlanRow>[])
        if (p.plan.rooms.isNotEmpty) p,
    ];
    if (b == null || rows.isEmpty) return const SizedBox(height: 200);
    final row = rows.where((p) => p.id == _planId).firstOrNull ?? rows.first;
    final plan = row.plan, rooms = plan.rooms.keys.toList();
    final entries = [
      for (final c in planCalculators) _entry(c, plan, row.id, b, rooms),
    ];
    final chosen = [
      for (final e in entries)
        if (e.result != null &&
            !e.done &&
            (e.existing == null) != _flipped.contains(e.calculator.id))
          e,
    ];

    Future<void> create() async {
      setState(() => _busy = true);
      final repo = ref.read(repositoryProvider);
      final navigator = Navigator.of(context);
      final names = {
        for (final e in chosen)
          e: rows.length == 1
              ? context.bi(e.calculator.name)
              : '${context.bi(e.calculator.name)} · ${row.name}',
      };
      final ok = await guard(
        context,
        () => repo.db.transaction(() async {
          for (final e in chosen) {
            await repo.saveEstimate(
              id: e.existing?.id,
              projectId: widget.projectId,
              name: e.existing?.name ?? names[e]!,
              calculatorId: e.calculator.id,
              params: e.existing?.inputs ?? const {},
              planId: row.id,
              roomIds: rooms,
            );
          }
        }),
      );
      if (ok) {
        navigator.pop();
      } else if (mounted) {
        setState(() => _busy = false);
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .85,
      maxChildSize: .95,
      builder: (context, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  l.materialsFromPlan,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(l.materialsFromPlanHint),
                if (rows.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final p in rows)
                          ChoiceChip(
                            label: Text(p.name),
                            selected: p.id == row.id,
                            onSelected: (_) => setState(() {
                              _planId = p.id;
                              _flipped.clear();
                            }),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                for (final e in entries) _tile(context, e, chosen, fmt, row.id),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: chosen.isEmpty || _busy ? null : create,
                  child: Text(l.createLists(chosen.length)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  _Entry _entry(
    Calculator c,
    Plan plan,
    String planId,
    ProjectBundle b,
    List<String> rooms,
  ) {
    final existing = b.estimates
        .where((e) => e.planId == planId && e.calculatorId == c.id)
        .firstOrNull;
    final missing = existing == null
        ? 0
        : rooms.toSet().difference(existing.rooms.toSet()).length;
    try {
      return _Entry(
        c,
        existing: existing,
        missing: missing,
        result: runOnPlan(c, plan, rooms, existing?.inputs ?? const {}),
      );
    } on EngineException catch (e) {
      return _Entry(c, existing: existing, missing: missing, reason: e.message);
    }
  }

  Widget _tile(
    BuildContext context,
    _Entry e,
    List<_Entry> chosen,
    Fmt fmt,
    String planId,
  ) {
    final l = context.l, c = e.calculator;
    final title = Text(context.bi(c.name));
    if (e.result == null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(familyIcon(c.family)),
        title: title,
        subtitle: Text(context.bi(e.reason!)),
        trailing: TextButton(
          onPressed: () {
            Navigator.pop(context);
            final id = e.existing?.id ?? 'new';
            widget.router.go(
              '/project/${widget.projectId}/estimate/$id'
              '?calc=${c.id}&plan=$planId',
            );
          },
          child: Text(l.complete),
        ),
      );
    }
    final lines = e.result!.lines;
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(familyIcon(c.family)),
      value: e.done || chosen.contains(e),
      onChanged: e.done
          ? null
          : (_) => setState(() => _flipped.remove(c.id) || _flipped.add(c.id)),
      title: title,
      subtitle: Text(
        e.done
            ? l.alreadyListed
            : e.missing > 0
            ? l.addRooms(e.missing)
            : lines
                  .map((x) => '${context.bi(x.label)} : ${fmt.purchase(x)}')
                  .join(' · '),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _Entry {
  const _Entry(
    this.calculator, {
    this.existing,
    this.missing = 0,
    this.result,
    this.reason,
  });
  final Calculator calculator;
  final EstimateRow? existing;

  /// Pièces du plan absentes de la liste existante.
  final int missing;
  final EstimateResult? result;
  final Bi? reason;

  bool get done => existing != null && missing == 0;
}
