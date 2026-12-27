import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'format.dart';
import 'price_sheet.dart';
import 'widgets.dart';

/// Une étape affichée : proposée d'après le contenu du projet, ou ajoutée.
class SiteEntry {
  const SiteEntry(this.id, this.stage, this.title, this.row, this.items);
  final String id;
  final SiteStage stage;
  final Bi title;
  final TaskRow? row;

  /// Articles à acheter pour cette étape.
  final List<PurchaseItem> items;
  bool get done => row?.doneAt != null;
}

/// Étapes du projet, dans l'ordre du chantier.
List<SiteEntry> siteEntries(ProjectBundle b) {
  final lists = {
    for (final x in b.lists)
      if (x.included && x.result != null) x.id: x.calculatorId,
  };
  final all = [
    for (final s in stepsFor(lists.values.toSet()))
      if (b.tasks[s.id]?.hidden != true)
        SiteEntry(s.id, s.stage, s.title, b.tasks[s.id], [
          for (final i in b.purchases)
            if (i.sources.any((x) => s.from.contains(lists[x]))) i,
        ]),
    for (final t in b.tasks.values)
      if (t.title.isNotEmpty)
        SiteEntry(
          t.id,
          SiteStage.values.byName(t.stage),
          Bi(t.title, t.title),
          t,
          const [],
        ),
  ];
  return [
    for (final s in SiteStage.values)
      for (final e in all)
        if (e.stage == s) e,
  ];
}

/// Articles entièrement achetés, et articles qui se comptent.
(int, int) boughtOf(ProjectBundle b, Iterable<PurchaseItem> items) {
  var done = 0, total = 0;
  for (final i in items) {
    final n = i.orderCount;
    if (n == null || n == 0) continue;
    total++;
    if ((b.progress[i.key]?.bought ?? 0) >= n) done++;
  }
  return (done, total);
}

/// Part du budget déjà achetée, avant taxes, aux prix retenus.
Rational spentOn(ProjectBundle b, Pricing pricing) {
  var sum = Rational.zero;
  for (final i in pricing.items) {
    final n = i.orderCount, cost = pricing.quotes[i.key]?.costOf(i);
    final bought = b.progress[i.key]?.bought ?? 0;
    if (n == null || n == 0 || cost == null || bought == 0) continue;
    sum += cost * rat(bought) / rat(n);
  }
  return sum;
}

/// Suivi de chantier : étapes à cocher, dates et matériaux prêts.
class SiteView extends ConsumerWidget {
  const SiteView(this.b, {super.key});
  final ProjectBundle b;

  TaskRow _row(SiteEntry e) =>
      e.row ??
      TaskRow(
        projectId: b.project.id,
        id: e.id,
        title: '',
        stage: e.stage.name,
        note: '',
        hidden: false,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    final repo = ref.read(repositoryProvider);
    final pricing = Pricing(b, ref.watch(settingsProvider));
    final entries = siteEntries(b);
    final done = entries.where((e) => e.done).length;
    final next = entries.where((e) => !e.done).firstOrNull;
    final (bought, items) = boughtOf(b, pricing.items);
    final spent = spentOn(b, pricing);
    final text = Theme.of(context).textTheme;
    return PageBody(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  l.siteProgress(done, entries.length),
                  style: text.titleLarge,
                ),
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: entries.isEmpty ? 0 : done / entries.length,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Text(
                  next == null
                      ? l.siteAllDone
                      : '${l.siteNext} : ${context.bi(next.title)}',
                ),
                if (items > 0) Text(l.siteMaterials(bought, items)),
                if (spent.signum > 0)
                  Text('${l.siteSpent} : ${fmt.money(spent)}'),
              ],
            ),
          ),
        ),
        Text(l.siteHint, style: text.bodySmall),
        for (final s in SiteStage.values)
          if (entries.any((e) => e.stage == s)) ...[
            SectionTitle(
              context.bi(s.label),
              trailing: IconButton(
                tooltip: '${l.siteAdd} : ${context.bi(s.label)}',
                icon: const Icon(Icons.add),
                onPressed: () => _add(context, repo, s),
              ),
            ),
            for (final e in entries)
              if (e.stage == s) _tile(context, repo, e),
          ],
      ],
    );
  }

  Widget _tile(BuildContext context, ProjectRepository repo, SiteEntry e) {
    final l = context.l, row = _row(e), title = context.bi(e.title);
    final (bought, total) = boughtOf(b, e.items);
    final due = row.due;
    final late =
        !e.done &&
        due != null &&
        isoDay(due).compareTo(isoDay(DateTime.now())) < 0;
    final lines = [
      if (row.doneAt case final d?)
        l.siteDoneOn(isoDay(d))
      else if (due != null)
        late ? '${l.siteLate} · ${isoDay(due)}' : l.siteDueOn(isoDay(due)),
      if (total > 0 && !e.done)
        bought == total ? l.siteReady : l.siteMaterials(bought, total),
      if (row.note.isNotEmpty) row.note,
    ];
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 4, right: 8),
        leading: Checkbox(
          semanticLabel: title,
          value: e.done,
          onChanged: (v) => repo.saveTask(
            row.copyWith(doneAt: Value(v! ? DateTime.now() : null)),
          ),
        ),
        title: Text(title),
        subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
        trailing: late
            ? Icon(
                Icons.schedule,
                color: Theme.of(context).colorScheme.error,
                semanticLabel: l.siteLate,
              )
            : const Icon(Icons.more_horiz),
        onTap: () => _edit(context, repo, e),
      ),
    );
  }

  Future<void> _add(
    BuildContext context,
    ProjectRepository repo,
    SiteStage stage,
  ) async {
    final title = await askText(context, title: context.l.siteAdd);
    if (title == null) return;
    await repo.saveTask(
      TaskRow(
        projectId: b.project.id,
        id: newId(),
        title: title,
        stage: stage.name,
        note: '',
        hidden: false,
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    ProjectRepository repo,
    SiteEntry e,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) {
      final l = context.l, row = _row(e), due = row.due;
      Future<void> then(Future<void> Function() f) async {
        Navigator.pop(sheet);
        await f();
      }

      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                context.bi(e.title),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: Text(l.siteDue),
              subtitle: Text(due == null ? l.siteNoDate : isoDay(due)),
              trailing: due == null
                  ? null
                  : IconButton(
                      tooltip: l.siteClearDate,
                      icon: const Icon(Icons.clear),
                      onPressed: () => then(
                        () =>
                            repo.saveTask(row.copyWith(due: const Value(null))),
                      ),
                    ),
              onTap: () => then(() async {
                final today = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: due?.toLocal() ?? today,
                  firstDate: DateTime(today.year - 5),
                  lastDate: DateTime(today.year + 20),
                );
                // Midi : le même jour après conversion d'heure.
                if (d != null) {
                  await repo.saveTask(
                    row.copyWith(
                      due: Value(DateTime(d.year, d.month, d.day, 12)),
                    ),
                  );
                }
              }),
            ),
            ListTile(
              leading: const Icon(Icons.notes),
              title: Text(l.siteNote),
              subtitle: row.note.isEmpty ? null : Text(row.note),
              onTap: () => then(() async {
                final n = await askText(
                  context,
                  title: l.siteNote,
                  initial: row.note,
                  maxLines: 4,
                  allowEmpty: true,
                );
                if (n != null) await repo.saveTask(row.copyWith(note: n));
              }),
            ),
            ListTile(
              leading: Icon(
                row.title.isEmpty
                    ? Icons.visibility_off_outlined
                    : Icons.delete_outline,
              ),
              title: Text(row.title.isEmpty ? l.siteHide : l.delete),
              onTap: () => then(() async {
                final messenger = ScaffoldMessenger.of(context);
                row.title.isEmpty
                    ? await repo.saveTask(row.copyWith(hidden: true))
                    : await repo.deleteTask(row.projectId, row.id);
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(l.mergeGone),
                      action: SnackBarAction(
                        label: l.undo,
                        onPressed: () => repo.saveTask(row),
                      ),
                    ),
                  );
              }),
            ),
          ],
        ),
      );
    },
  );
}
