import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'plan_thumb.dart';
import 'widgets.dart';

/// Ouvre un fichier choisi par l'utilisateur : sauvegarde complète, nouveau
/// projet, ou autre version d'un projet déjà présent. [only] : n'accepter que
/// ce projet-là.
Future<void> openBackup(
  BuildContext context,
  WidgetRef ref, {
  String? only,
}) async {
  final messenger = ScaffoldMessenger.of(context), l = context.l;
  final repo = ref.read(repositoryProvider);
  void say(String s) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));
  try {
    final bytes = await ref.read(fileGatewayProvider).pick();
    if (bytes == null) return;
    final raw = jsonDecode(utf8.decode(bytes));
    if (raw is! Map) throw const FormatException();
    final json = raw.cast<String, Object?>();
    if (json['schema'] == ProjectRepository.allSchema && only == null) {
      final r = await repo.importAll(json, copyName: l.backupCopyName);
      say(l.backupRestored(r.added, r.copies, r.same));
      return;
    }
    final m = await repo.prepareMerge(json);
    if (only != null && m?.projectId != only) {
      say(l.mergeOther);
      return;
    }
    if (m == null) {
      final id = await repo.importProject(json);
      if (context.mounted) context.go('/project/$id');
      return;
    }
    if (!context.mounted) return;
    final merge = only != null ? true : await _mergeOrCopy(context);
    if (merge == null || !context.mounted) return;
    if (!merge) {
      final name = ((json['project']! as Map)['name'] as String?) ?? '';
      final id = await repo.importProject(json, name: l.backupCopyName(name));
      if (context.mounted) context.go('/project/$id');
      return;
    }
    if (m.plan.isEmpty) {
      await repo.applyMerge(
        m,
        revision: l.revisionBeforeMerge,
        orphan: _orphan,
      );
      say(l.mergeNothing);
      return;
    }
    final theirs = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _MergeDialog(
        m,
        Fmt(lang: context.lang, imperial: ref.read(settingsProvider).imperial),
      ),
    );
    if (theirs == null) return;
    await repo.applyMerge(
      m,
      theirs: theirs,
      revision: l.revisionBeforeMerge,
      orphan: _orphan,
    );
    say(l.mergeDone);
    if (only == null && context.mounted) context.go('/project/${m.projectId}');
  } on FormatException {
    say(l.importFailed);
  } on StateError {
    say(l.mergeStale);
  }
}

const _orphan = Bi(
  'Le plan de ce calcul a été supprimé dans l’autre version.',
  'This estimate’s plan was deleted in the other version.',
);

Future<bool?> _mergeOrCopy(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(c.l.mergeTitle),
    content: Text(c.l.mergeFound),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(c.l.cancel)),
      TextButton(
        onPressed: () => Navigator.pop(c, false),
        child: Text(c.l.mergeCopy),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(c, true),
        child: Text(c.l.mergeDo),
      ),
    ],
  ),
);

class _MergeDialog extends StatefulWidget {
  const _MergeDialog(this.merge, this.fmt);
  final ProjectMerge merge;
  final Fmt fmt;
  @override
  State<_MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<_MergeDialog> {
  final _theirs = <String>{};

  String _label(BuildContext context, String key) {
    final l = context.l, name = widget.merge.nameOf(key);
    final kind = switch (key.split('/').first) {
      'project' => l.kindProject,
      'plan' => l.kindPlan,
      'estimate' => l.kindEstimate,
      'quote' => l.kindQuote,
      'progress' => l.kindProgress,
      'task' => l.kindTask,
      'choice' => l.kindChoice,
      _ => l.kindHistory,
    };
    if (key.startsWith('task/')) {
      final s = siteSteps.where((s) => 'task/${s.id}' == key).firstOrNull;
      if (s != null) return '$kind : ${context.bi(s.title)}';
    }
    return name == null || key == 'project' ? kind : '$kind : $name';
  }

  /// Ce que contient une version, en clair.
  Widget _side(BuildContext context, String key, Object? record) {
    final l = context.l;
    if (record == null) return Text(l.mergeGone);
    final m = record is Map ? record : const <String, Object?>{};
    if (key.startsWith('plan/')) {
      final plan = Plan.fromJson(
        (jsonDecode(m['document']! as String) as Map).cast(),
      );
      return Column(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              height: 110,
              child: plan.rooms.isEmpty ? null : PlanThumb(plan),
            ),
          ),
          Text(
            l.planSummary(plan.rooms.length, widget.fmt.area(planArea(plan))),
          ),
        ],
      );
    }
    final text = switch (key.split('/').first) {
      'quote' => '${m['unitPrice']} \$ · ${m['supplier']}',
      'progress' =>
        '${l.bought} : ${m['bought']}\n${l.installed} : ${m['installed']}',
      'project' => '${m['name']}\n${m['notes']}'.trim(),
      'task' => [
        if (m['doneAt'] != null) l.siteDoneOn(_day(m['doneAt'])),
        if (m['due'] != null) l.siteDueOn(_day(m['due'])),
        if (m['hidden'] == true) l.siteHide,
        '${m['title']}',
        '${m['note']}',
      ].where((s) => s.isNotEmpty).join('\n'),
      _ => l.mergeChanged,
    };
    return Text(text.isEmpty ? '—' : text);
  }

  static String _day(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms! as int)
          .toIso8601String()
          .substring(0, 10);

  @override
  Widget build(BuildContext context) {
    final l = context.l, plan = widget.merge.plan;
    // Révisions et historiques suivent d'eux-mêmes : inutile de les lister.
    final shown = [
      for (final c in plan.changes)
        if (!const {
          'revision',
          'price',
          'survey',
        }.contains(c.key.split('/').first))
          c,
    ];
    return AlertDialog(
      title: Text(l.mergeCount(shown.length)),
      content: SizedBox(
        width: 480,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in shown)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (c.action) {
                  SyncAction.add => Icons.add_circle_outline,
                  SyncAction.change => Icons.edit_outlined,
                  SyncAction.remove => Icons.delete_outline,
                }),
                title: Text(_label(context, c.key)),
                subtitle: Text(switch (c.action) {
                  SyncAction.add => l.mergeAdded,
                  SyncAction.change => l.mergeChanged,
                  SyncAction.remove => l.mergeGone,
                }),
              ),
            if (plan.conflicts.isNotEmpty) ...[
              SectionTitle(l.mergeConflicts),
              for (final c in plan.conflicts) ...[
                Text(_label(context, c.key)),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      for (final theirs in [false, true])
                        Expanded(
                          child: _Choice(
                            label: theirs ? l.mergeTheirs : l.mergeMine,
                            chosen: _theirs.contains(c.key) == theirs,
                            onTap: () => setState(
                              () => theirs
                                  ? _theirs.add(c.key)
                                  : _theirs.remove(c.key),
                            ),
                            child: _side(
                              context,
                              c.key,
                              theirs ? c.theirs : c.mine,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
            Notice(l.mergeKept, icon: Icons.history),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _theirs),
          child: Text(l.mergeDo),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.chosen,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool chosen;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: chosen ? c.primary : c.outline,
              width: chosen ? 3 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                spacing: 6,
                children: [
                  Icon(
                    chosen
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                  ),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
