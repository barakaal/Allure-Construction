import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import 'format.dart';
import 'param_form.dart';
import 'price_sheet.dart';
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
          SectionTitle(l.references),
          Notice(l.referencesNotice, icon: Icons.gavel),
          for (final r in ruleBook.rules)
            Card(
              child: ListTile(
                title: Text(context.bi(r.title)),
                subtitle: Text(
                  '${context.bi(r.jurisdiction)}\n${context.bi(r.scope)}',
                ),
                isThreeLine: true,
                trailing: Text(switch (r.validation) {
                  RuleValidation.unverified => l.ruleUnverified,
                  RuleValidation.verified => l.ruleVerified,
                  RuleValidation.superseded => l.ruleSuperseded,
                }),
              ),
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
