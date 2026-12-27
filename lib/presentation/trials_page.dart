import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import 'format.dart';
import 'widgets.dart';

/// Journal d'essais : la caméra comparée au ruban, par appareil. Constate des
/// écarts sans annoncer de précision.
class TrialsPage extends ConsumerWidget {
  const TrialsPage({super.key});

  /// Petits écarts : millimètres dans les deux systèmes, pour comparer.
  static String _mm(Fmt fmt, Rational metres, {bool signed = false}) {
    final n = fmt.number(metres * rat(1000), decimals: 0);
    return '${signed && metres.signum > 0 ? '+' : ''}$n mm';
  }

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    Fmt fmt,
    List<ScanTrial> trials,
  ) => ref
      .read(fileGatewayProvider)
      .share(
        context,
        'allure-scan-essais.csv',
        'text/csv',
        utf8.encode(
          '\uFEFF${trialsCsv(trials, fmt.lang, number: (r) => fmt.number(r, decimals: 1))}',
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    final trials = ref.watch(trialsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(l.trials)),
      body: PageBody(
        children: [
          Notice(l.trialsHint),
          if (trials.isEmpty) Text(l.trialsEmpty),
          for (final s in summarizeTrials(trials)) _summary(context, s, fmt),
          if (trials.isNotEmpty)
            Builder(
              builder: (context) => FilledButton.tonalIcon(
                onPressed: () => _share(context, ref, fmt, trials),
                icon: const Icon(Icons.share),
                label: Text(l.trialShare),
              ),
            ),
          for (final t in trials)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                [
                  context.bi(t.kind.label),
                  if (t.failed)
                    l.trialFailed
                  else if (t.error != null)
                    _mm(fmt, t.error!, signed: t.kind != TrialKind.closure),
                ].join(' · '),
              ),
              subtitle: Text(
                [
                  if (t.kind != TrialKind.closure && t.reference != null)
                    '${l.trialTape} ${fmt.length(t.reference!)}',
                  if (t.kind != TrialKind.closure && t.measured != null)
                    '${l.trialCamera} ${fmt.length(t.measured!)}',
                  context.bi(t.condition.label),
                ].join(' · '),
              ),
              trailing: IconButton(
                tooltip: l.delete,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref.read(repositoryProvider).deleteTrial(t.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summary(BuildContext context, TrialSummary s, Fmt fmt) {
    final l = context.l;
    return Card(
      child: ListTile(
        title: Text(context.bi(s.kind.label)),
        subtitle: Text(
          [
            if (s.device.isNotEmpty) s.device,
            l.trialCount(s.count, s.failures),
            if (s.meanAbs != null) '${l.trialMean} : ${_mm(fmt, s.meanAbs!)}',
            if (s.maxAbs != null)
              '${l.trialMax} : ${_mm(fmt, s.maxAbs!)}'
                  '${s.maxRelative == null ? '' : ' (${fmt.number(s.maxRelative! * rat(100), decimals: 1)} %)'}',
            if (s.bias != null && s.kind != TrialKind.closure)
              '${l.trialBias} : ${_mm(fmt, s.bias!, signed: true)}',
          ].join('\n'),
        ),
      ),
    );
  }
}
