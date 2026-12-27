import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import 'format.dart';
import 'price_sheet.dart';
import 'widgets.dart';

/// Déclaration d'une personne qui a lu le texte officiel de [rule].
Future<void> reviewRule(
  BuildContext context,
  WidgetRef ref,
  RegulatoryRule rule,
) async {
  final r = await showDialog<RuleReview>(
    context: context,
    builder: (_) => _ReviewDialog(rule),
  );
  if (r != null) await ref.read(repositoryProvider).saveReview(r);
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog(this.rule);
  final RegulatoryRule rule;
  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  RegulatoryRule get _rule => widget.rule;
  static String _day(DateTime? d) => d == null ? '' : isoDay(d);
  late final _fields = {
    'by': TextEditingController(),
    'edition': TextEditingController(text: _rule.edition),
    'reference': TextEditingController(text: _rule.reference),
    'from': TextEditingController(text: _day(_rule.effectiveFrom)),
    'effectiveTo': TextEditingController(text: _day(_rule.effectiveTo)),
  };
  final _errors = <String, String>{};

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    String text(String k) => _fields[k]!.text.trim();
    _errors.clear();
    DateTime? day(String k, {bool optional = false}) {
      final s = text(k);
      if (s.isEmpty && optional) return null;
      final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)
          ? DateTime.tryParse('${s}T00:00:00Z')
          : null;
      if (d == null || isoDay(d) != s) _errors[k] = l.badDate;
      return d;
    }

    final from = day('from'), to = day('effectiveTo', optional: true);
    if (_errors.isEmpty) {
      try {
        Navigator.pop(
          context,
          RuleReview(
            ruleId: _rule.id,
            by: text('by'),
            on: DateTime.now(),
            edition: text('edition'),
            reference: text('reference'),
            effectiveFrom: from!,
            effectiveTo: to,
          ),
        );
        return;
      } on EngineException catch (e) {
        _errors[e.field ?? 'by'] = context.bi(e.message);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(context.bi(_rule.title)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Notice(l.ruleReviewHint),
              for (final (key, label) in [
                ('by', l.ruleBy),
                ('edition', l.ruleEditionName),
                ('reference', l.reference),
                ('from', l.ruleFrom),
                ('effectiveTo', l.ruleTo),
              ])
                TextField(
                  key: ValueKey(key),
                  controller: _fields[key],
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: label,
                    counterText: '',
                    errorText: _errors[key],
                    errorMaxLines: 3,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l.ok)),
      ],
    );
  }
}
