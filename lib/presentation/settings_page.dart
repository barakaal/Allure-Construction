import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../export/project_export.dart';
import 'format.dart';
import 'merge_sheet.dart';
import 'param_form.dart';
import 'price_sheet.dart';
import 'rule_review.dart';
import 'web_page.dart';
import 'widgets.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider), l = context.l;
    final set = ref.read(settingsProvider.notifier).update;
    final fmt = fmtOf(context, ref);
    return Scaffold(
      appBar: AppBar(title: Text(l.settings)),
      body: PageBody(
        children: [
          SectionTitle(l.language),
          SegmentedButton<String?>(
            direction: choicesDirection(context),
            segments: [
              ButtonSegment(value: null, label: Text(l.deviceLanguage)),
              const ButtonSegment(value: 'fr', label: Text('Français')),
              const ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {s.language},
            onSelectionChanged: (v) =>
                set(s.copyWith(language: () => v.single)),
          ),
          SectionTitle(l.units),
          SegmentedButton<bool>(
            direction: choicesDirection(context),
            segments: [
              ButtonSegment(value: true, label: Text(l.imperial)),
              ButtonSegment(value: false, label: Text(l.metric)),
            ],
            selected: {s.imperial},
            onSelectionChanged: (v) => set(s.copyWith(imperial: v.single)),
          ),
          SectionTitle(l.regionPick),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined),
            title: Text(context.bi(s.region.label)),
            subtitle: s.city.isEmpty ? null : Text(s.city),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => showRegion(context),
          ),
          SectionTitle(l.taxes),
          Notice(l.taxesNotice),
          for (final (i, t) in s.taxes(context.lang).indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.name),
              subtitle: Text(fmt.percent(t.rate)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => showParamDialog(
                context,
                title: t.name,
                fmt: fmt,
                specs: [
                  ParamSpec.percent('rate', Bi(t.name, t.name), fallback: 0),
                ],
                initial: {
                  'rate': Quantity(
                    t.rate,
                    Dimension.scalar,
                    unit: Unit.percent,
                  ),
                },
                onSubmit: (v) {
                  final rate = encodeRational(
                    (v['rate']! as Quantity).inUnit(Unit.percent),
                  );
                  set(i == 0 ? s.copyWith(gst: rate) : s.copyWith(qst: rate));
                },
              ),
            ),
          SectionTitle(l.backup),
          Text(l.backupHint),
          Text(switch (ref.watch(backupProvider).value) {
            null => l.backupNever,
            final d => l.backupLast(isoDay(d)),
          }, style: Theme.of(context).textTheme.bodySmall),
          Wrap(
            spacing: 8,
            children: [
              Builder(
                builder: (context) => TextButton.icon(
                  onPressed: () => shareEverything(context, ref),
                  icon: const Icon(Icons.save_alt),
                  label: Text(l.backupAll),
                ),
              ),
              TextButton.icon(
                onPressed: () => openBackup(context, ref),
                icon: const Icon(Icons.file_open_outlined),
                label: Text(l.importProject),
              ),
            ],
          ),
          Notice(l.syncHint, icon: Icons.call_merge),
          SectionTitle(l.references),
          Notice(l.referencesNotice, icon: Icons.gavel),
          Text(l.rulesRead(rulesRead)),
          for (final r
              in ruleBook
                  .withReviews(ref.watch(reviewsProvider).value ?? const {})
                  .rules)
            _RuleCard(r),
          SectionTitle(l.privacy),
          for (final (icon, text) in [
            (Icons.phonelink_lock, l.privacyLocal),
            (Icons.photo_camera_outlined, l.privacyCamera),
            (Icons.view_in_ar, l.privacyArcore),
            (Icons.public, l.privacyWeb),
            (Icons.backup_outlined, l.privacyBackup),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(text, style: Theme.of(context).textTheme.bodyMedium),
            ),
          TextButton.icon(
            onPressed: () => showWebPage(
              context,
              title: l.privacyArcoreLink,
              uri: Uri.https('policies.google.com', '/privacy'),
            ),
            icon: const Icon(Icons.open_in_new),
            label: Text(l.privacyArcoreLink),
          ),
          SectionTitle(l.about),
          Text(l.aboutText),
          TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: l.appTitle,
              applicationIcon: Padding(
                padding: const EdgeInsets.all(8),
                child: Image.asset(
                  'assets/branding/logo-original.png',
                  width: 72,
                  height: 72,
                ),
              ),
            ),
            child: Text(l.licenses),
          ),
        ],
      ),
    );
  }
}

/// Référence, son édition et ses pages officielles, ouvertes dans l'app.
class _RuleCard extends ConsumerWidget {
  const _RuleCard(this.rule);
  final RegulatoryRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, r = rule, from = r.effectiveFrom;
    final verified = r.validation == RuleValidation.verified;
    void open(RuleLink k) => showWebPage(
      context,
      title: context.bi(r.title),
      uri: Uri.parse(context.bi(k.url)),
    );
    final edition = [
      if (r.edition != null) l.ruleEdition(r.edition!),
      ?r.reference,
      if (from != null) l.ruleSince(isoDay(from)),
      if (r.effectiveTo case final to?) l.ruleUntil(isoDay(to)),
    ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(context.bi(r.title)),
            subtitle: Text(
              [
                context.bi(r.jurisdiction),
                if (edition.isNotEmpty) edition,
                context.bi(r.scope),
                ruleStatus(r, l),
              ].join('\n'),
            ),
            onTap: r.links.isEmpty ? null : () => open(r.links.first),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Wrap(
              spacing: 4,
              children: [
                for (final k in r.links)
                  TextButton.icon(
                    onPressed: () => open(k),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: Text(context.bi(k.label)),
                  ),
                TextButton.icon(
                  onPressed: () => verified
                      ? ref.read(repositoryProvider).deleteReview(r.id)
                      : reviewRule(context, ref, r),
                  icon: Icon(
                    verified ? Icons.undo : Icons.verified_user_outlined,
                  ),
                  label: Text(verified ? l.ruleReviewRemove : l.ruleReview),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
