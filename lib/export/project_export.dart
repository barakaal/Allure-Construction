import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import '../l10n/app_localizations.dart';
import '../presentation/format.dart';
import '../presentation/price_sheet.dart';
import '../presentation/purchases_view.dart';
import 'pdf_export.dart';

enum ExportFormat { pdf, csv, backup }

/// Produit le fichier demandé puis ouvre la feuille de partage du système.
Future<void> exportProject(
  BuildContext context,
  WidgetRef ref,
  ProjectBundle b,
  ExportFormat format,
) async {
  final l = context.l;
  final settings = ref.read(settingsProvider);
  final fmt = Fmt(lang: context.lang, imperial: settings.imperial);
  final gateway = ref.read(fileGatewayProvider);
  final name = safeFileName(b.project.name);
  final (file, mime, bytes) = switch (format) {
    ExportFormat.pdf => (
      '$name.pdf',
      'application/pdf',
      await buildPdf(
        b,
        fmt: fmt,
        l: l,
        settings: settings,
        rules: ruleBook.withReviews(
          await ref.read(repositoryProvider).loadReviews(),
        ),
        now: DateTime.now(),
        assets: await PdfAssets.load(rootBundle),
      ),
    ),
    ExportFormat.csv => ('$name.csv', 'text/csv', buildCsv(b, fmt, l)),
    ExportFormat.backup => (
      '$name.allure.json',
      'application/json',
      utf8.encode(
        jsonEncode(
          await ref.read(repositoryProvider).exportProject(b.project.id),
        ),
      ),
    ),
  };
  if (context.mounted) await gateway.share(context, file, mime, bytes);
}

/// Sauvegarde de tous les projets, vers l'endroit choisi par l'utilisateur.
Future<void> shareEverything(BuildContext context, WidgetRef ref) async {
  final repo = ref.read(repositoryProvider);
  final gateway = ref.read(fileGatewayProvider);
  final json = jsonEncode(await repo.exportAll());
  if (!context.mounted) return;
  await gateway.share(
    context,
    'allure-${isoDay(DateTime.now())}.allure.json',
    'application/json',
    utf8.encode(json),
  );
  await repo.markBackup();
}

String safeFileName(String s) {
  final clean = s
      .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '')
      .trim();
  return clean.isEmpty ? 'projet' : clean;
}

/// Liste d'achat à faire remplir par un fournisseur, prix connus compris.
Uint8List buildPriceList(Pricing pricing, Fmt fmt) => utf8.encode(
  '\uFEFF${priceListCsv(
    [for (final i in pricing.items) PriceListRow(item: i, quantity: itemQuantity(i, fmt), per: priceUnit(i, fmt), quote: pricing.quotes[i.key], source: pricing.sourceOf(i))],
    fmt.lang,
    // Sans espace de milliers : le fichier doit se relire tel quel.
    number: (r) => formatRational(r, decimals: 6, separator: fmt.lang == 'en' ? '.' : ','),
  )}',
);

/// CSV détaillé. Point-virgule et virgule décimale en français, selon l'usage
/// des tableurs; indicateur UTF-8 pour Excel.
Uint8List buildCsv(ProjectBundle b, Fmt fmt, AppLocalizations l) {
  final lang = fmt.lang;
  Unit unitOf(Quantity q, String materialId) => switch (q.dimension) {
    Dimension.linear => fmt.imperial ? Unit.foot : Unit.metre,
    Dimension.area => fmt.imperial ? Unit.squareFoot : Unit.squareMetre,
    Dimension.volume when Fmt.isLiquid(materialId) =>
      fmt.imperial ? Unit.usGallon : Unit.litre,
    Dimension.volume => fmt.imperial ? Unit.cubicFoot : Unit.cubicMetre,
    Dimension.massOnly => Unit.kilogram,
    _ => Unit.each,
  };
  final rows = <List<Object?>>[
    if (b.isDraft) [l.draftNotice],
    [
      l.estimateName,
      l.material,
      l.unit,
      l.netQuantity,
      '${l.waste} (%)',
      l.grossQuantity,
      l.packageSize,
      l.packageCount,
      l.purchased,
      l.formula,
      l.assumptions,
      l.status,
    ],
    for (final e in b.lists)
      for (final x in e.lines)
        () {
          final u = unitOf(x.net, x.materialId);
          String n(Quantity q) => fmt.number(q.inUnit(u), decimals: 4);
          return <Object?>[
            e.title(lang, withPlan: b.plans.length > 1),
            x.label.of(lang),
            u.symbol(lang),
            n(x.net),
            fmt.number(x.waste * rat(100), decimals: 3),
            n(x.gross),
            x.packageSize == null ? '' : n(x.packageSize!),
            x.packages ?? '',
            n(x.purchased),
            x.formula.of(lang),
            [
              for (final a in [...x.assumptions, ...e.result!.warnings])
                a.of(lang),
            ].join(' '),
            e.problem != null ? l.staleShort : statusLabel(e.result!.status, l),
          ];
        }(),
  ];
  return utf8.encode(
    '\uFEFF${toCsv(rows, separator: lang == 'en' ? ',' : ';')}',
  );
}

String statusLabel(ResultStatus s, AppLocalizations l) => switch (s) {
  ResultStatus.estimate => l.statusEstimate,
  ResultStatus.nonCertified => l.statusNonCertified,
};
