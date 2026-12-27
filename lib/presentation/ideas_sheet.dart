import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/idea_source.dart';
import '../application/plan_editor.dart';
import 'decor_sheets.dart';
import 'format.dart';
import 'widgets.dart';

/// Ambiances essayées sur le plan, sans l'enregistrer.
Future<void> showIdeas(
  BuildContext context,
  PlanEditor editor,
  String room,
) async {
  final keep = await lowSheet<bool>(context, (_) => _Ideas(editor, room));
  editor.endPreview(keep: keep ?? false);
}

class _Ideas extends ConsumerStatefulWidget {
  const _Ideas(this.editor, this.room);
  final PlanEditor editor;
  final String room;
  @override
  ConsumerState<_Ideas> createState() => _IdeasState();
}

class _IdeasState extends ConsumerState<_Ideas> {
  bool _all = false;
  List<DecorIdea> _ideas = const [];
  List<DecorNote> _notes = const [];
  DecorIdea? _external, _shown;
  int _ignored = 0;

  PlanEditor get editor => widget.editor;

  /// Plan mesuré, sans l'aperçu : la seule source des calculs.
  Plan get plan => editor.committed;
  List<String> get rooms => _all ? plan.rooms.keys.toList() : [widget.room];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ideas = await ref.read(ideaSourceProvider).ideas(plan, rooms);
    if (!mounted) return;
    setState(() {
      _ideas = ideas;
      _notes = [for (final r in rooms) ...decorNotes(plan, r)];
    });
  }

  void _show(DecorIdea? idea) {
    setState(() => _shown = idea);
    idea == null
        ? editor.endPreview(keep: false)
        : editor.preview(idea.applyTo);
  }

  Future<void> _ask() async {
    final messenger = ScaffoldMessenger.of(context), l = context.l;
    final lang = context.lang, asked = rooms;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _AskDialog(
        (wish) => ideaRequest(plan, asked, lang: lang, wish: wish),
      ),
    );
    if (text == null || !mounted) return;
    try {
      final r = readIdea(text, asked);
      setState(() {
        _external = r.idea;
        _ignored = r.ignored;
      });
      _show(r.idea);
    } on FormatException {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.ideasBad)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, shown = _shown;
    final text = Theme.of(context).textTheme;
    final floors = shown?.newFloors(plan) ?? const [];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        SectionTitle(
          l.ideas,
          trailing: plan.rooms.length > 1
              ? FilterChip(
                  label: Text(l.ideasAllRooms),
                  selected: _all,
                  onSelected: (v) {
                    _show(null);
                    setState(() {
                      _all = v;
                      _external = null;
                    });
                    _load();
                  },
                )
              : null,
        ),
        Text(l.ideasHint, style: text.bodySmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final i in [..._ideas, ?_external])
              _IdeaCard(
                idea: i,
                label: identical(i, _external)
                    ? l.ideasFrom(context.bi(i.name))
                    : context.bi(i.name),
                selected: identical(i, shown),
                onTap: () => _show(identical(i, shown) ? null : i),
              ),
          ],
        ),
        if (shown != null) ...[
          const SizedBox(height: 8),
          Notice(l.ideasPreview, icon: Icons.visibility_outlined),
          if (identical(shown, _external) && _ignored > 0)
            Notice(l.ideasIgnored(_ignored)),
          if (floors.isNotEmpty) Notice(l.ideasFloor(floors.join(', '))),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.check),
              label: Text(l.ideasApply),
            ),
          ),
          SectionTitle(l.ideasWhy),
          for (final e in shown.rooms.entries) ...[
            if (shown.rooms.length > 1)
              Text(plan.rooms[e.key]!.name, style: text.titleSmall),
            for (final w in e.value.why)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(context.bi(w)),
              ),
          ],
        ],
        if (_notes.isNotEmpty) ...[
          SectionTitle(l.ideasNotes),
          for (final n in _notes)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.search),
              title: Text(context.bi(n.text)),
              subtitle: Text(
                [
                  if (_all) plan.rooms[n.roomId]!.name,
                  context.bi(n.why),
                ].join(' · '),
              ),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _ask,
            icon: const Icon(Icons.forum_outlined),
            label: Text(l.ideasAsk),
          ),
        ),
      ],
    );
  }
}

/// Une ambiance : mur, plancher et couleurs des objets en un coup d'œil.
class _IdeaCard extends StatelessWidget {
  const _IdeaCard({
    required this.idea,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final DecorIdea idea;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final look = idea.rooms.values.firstOrNull ?? const RoomLook();
    final floor = floorFinishes[look.floor];
    final dots = look.colors.values.toSet().take(4);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 112,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? c.primary : c.outline,
              width: selected ? 3 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 40,
                color: Color(argb(look.paint ?? defaultPaint)),
                alignment: Alignment.bottomCenter,
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 4,
                  children: [
                    for (final d in dots)
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: Color(argb(d)),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black26),
                        ),
                      ),
                  ],
                ),
              ),
              Container(height: 18, color: Color(floor?.color ?? 0x00000000)),
              Padding(
                padding: const EdgeInsets.all(6),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Demande copiée, puis réponse collée; l'application n'envoie rien.
class _AskDialog extends StatefulWidget {
  const _AskDialog(this.request);
  final String Function(String wish) request;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  final _wish = TextEditingController();
  bool _copied = false;

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.ideasAsk),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(l.ideasAskHint),
              TextField(
                controller: _wish,
                maxLength: 200,
                decoration: InputDecoration(labelText: l.ideasWish),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: widget.request(_wish.text)),
                  );
                  if (mounted) setState(() => _copied = true);
                },
                icon: const Icon(Icons.copy),
                label: Text(l.ideasCopy),
              ),
              if (_copied)
                Semantics(liveRegion: true, child: Text(l.ideasCopied)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton.icon(
          onPressed: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (context.mounted) Navigator.pop(context, data?.text ?? '');
          },
          icon: const Icon(Icons.content_paste),
          label: Text(l.ideasPaste),
        ),
      ],
    );
  }
}
