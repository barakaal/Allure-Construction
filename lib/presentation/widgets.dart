import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import 'format.dart';

Fmt fmtOf(BuildContext context, WidgetRef ref) => Fmt(
  lang: context.lang,
  imperial: ref.watch(settingsProvider.select((s) => s.imperial)),
);

/// Contenu centré et limité en largeur (tablettes, pliables).
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding = 16});
  final List<Widget> children;
  final double padding;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(padding: EdgeInsets.all(padding), children: children),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Encart d'avertissement : icône et texte, jamais la couleur seule.
class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    super.key,
    this.icon = Icons.info_outline,
    this.error = false,
  });
  final String text;
  final IconData icon;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final fg = error ? c.onErrorContainer : c.onSecondaryContainer;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? c.errorContainer : c.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: fg)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: fg)),
          ),
        ],
      ),
    );
  }
}

/// Exécute [action] et affiche une erreur métier au lieu de la propager.
Future<bool> guard(BuildContext context, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  final lang = context.lang;
  try {
    await action();
    return true;
  } on EngineException catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message.of(lang))));
    return false;
  }
}

Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  int maxLines = 1,
  bool allowEmpty = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(title, initial, maxLines, allowEmpty),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog(this.title, this.initial, this.maxLines, this.allowEmpty);
  final String title, initial;
  final int maxLines;
  final bool allowEmpty;
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final t = _c.text.trim();
    if (t.isNotEmpty || widget.allowEmpty) Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _c,
      autofocus: true,
      maxLines: widget.maxLines,
      maxLength: widget.maxLines == 1 ? 80 : 1000,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: widget.maxLines == 1 ? (_) => _submit() : null,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l.cancel),
      ),
      FilledButton(onPressed: _submit, child: Text(context.l.ok)),
    ],
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Surface de plancher de toutes les pièces.
Quantity planArea(Plan plan) => plan.rooms.values.fold(
  Quantity.zero(Dimension.area),
  (s, r) => s + RoomTakeoff.of(plan, r).floorArea,
);

/// À grande taille de texte, les choix s'empilent au lieu de couper les mots.
Axis choicesDirection(BuildContext context) =>
    MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        300
    ? Axis.vertical
    : Axis.horizontal;
