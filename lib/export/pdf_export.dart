import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../application/pricing.dart';
import '../application/settings.dart';
import '../data/repository.dart';
import '../l10n/app_localizations.dart';
import '../presentation/format.dart';
import '../presentation/price_sheet.dart';
import '../presentation/site_view.dart';
import 'project_export.dart';

class PdfAssets {
  const PdfAssets(this.regular, this.bold, this.logo);
  final ByteData regular, bold;
  final Uint8List logo;

  static Future<PdfAssets> load(AssetBundle bundle) async => PdfAssets(
    await bundle.load('assets/fonts/Roboto-Regular.ttf'),
    await bundle.load('assets/fonts/Roboto-Bold.ttf'),
    (await bundle.load('assets/branding/logo-original.png')).buffer
        .asUint8List(),
  );
}

const _navy = PdfColor.fromInt(0xFF16283B);
const _grey = PdfColor.fromInt(0xFF5B6B7B);
const _warn = PdfColor.fromInt(0xFF9A3B00);

/// Rapport complet : plans cotés, résultats explicables, achats et budget.
Future<Uint8List> buildPdf(
  ProjectBundle b, {
  required Fmt fmt,
  required AppLocalizations l,
  required AppSettings settings,
  required RuleBook rules,
  required DateTime now,
  required PdfAssets assets,
}) {
  final lang = fmt.lang;
  final doc = pw.Document(
    title: b.project.name,
    creator: l.appTitle,
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(assets.regular),
      bold: pw.Font.ttf(assets.bold),
    ).copyWith(defaultTextStyle: const pw.TextStyle(fontSize: 9)),
  );
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
  final small = const pw.TextStyle(fontSize: 8, color: _grey);
  pw.Widget heading(String s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Text(
      s,
      style: pw.TextStyle(
        fontSize: 13,
        color: _navy,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );
  pw.Widget warning(String s) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1),
    child: pw.Text(
      '• $s',
      style: const pw.TextStyle(fontSize: 8, color: _warn),
    ),
  );
  pw.Widget table(
    List<String> head,
    List<List<String>> rows,
    Map<int, pw.TableColumnWidth> widths,
  ) => pw.TableHelper.fromTextArray(
    headers: head,
    data: rows,
    columnWidths: widths,
    headerStyle: pw.TextStyle(
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
      fontSize: 8,
    ),
    headerDecoration: const pw.BoxDecoration(color: _navy),
    cellStyle: const pw.TextStyle(fontSize: 8),
    cellPadding: const pw.EdgeInsets.all(3),
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    headerAlignment: pw.Alignment.centerLeft,
  );

  final pricing = Pricing(b, settings), items = pricing.items;
  final totals = pricing.totals(lang);
  final lists = [
    for (final x in b.lists)
      if (x.included) x,
  ];
  String q(EstimateLine x, Quantity v) =>
      fmt.quantity(v, liquid: Fmt.isLiquid(x.materialId));

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(36),
      maxPages: 200,
      header: (c) => pw.Row(
        children: [
          pw.SizedBox(
            width: 32,
            height: 32,
            child: pw.Image(pw.MemoryImage(assets.logo)),
          ),
          pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(b.project.name, style: bold.copyWith(fontSize: 14)),
                pw.Text('${l.appTitle} — ${l.slogan}', style: small),
              ],
            ),
          ),
          if (b.isDraft)
            pw.Container(
              padding: const pw.EdgeInsets.all(4),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: _warn)),
              child: pw.Text(
                l.draft.toUpperCase(),
                style: bold.copyWith(color: _warn),
              ),
            ),
        ],
      ),
      footer: (c) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Divider(color: PdfColors.grey400, height: 6),
          pw.Text(l.pdfDisclaimer, style: small),
          pw.Text(
            '${fmt.date(now)} · ${c.pageNumber}/${c.pagesCount}',
            style: small,
          ),
        ],
      ),
      build: (_) => [
        if (b.isDraft) warning(l.draftNotice),
        if (b.project.notes.isNotEmpty) pw.Text(b.project.notes),
        for (final row in b.plans)
          if (row.plan.rooms.isNotEmpty)
            ..._plan(row.name, row.plan, fmt, l, heading, table),
        if (lists.isNotEmpty) heading(l.materials),
        for (final e in lists) ...[
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8, bottom: 3),
            child: pw.Text(
              [
                e.title(lang, withPlan: b.plans.length > 1),
                if (e.result != null) statusLabel(e.result!.status, l),
              ].join(' — '),
              style: bold,
            ),
          ),
          if (e.problem != null)
            warning(
              e.custom
                  ? l.staleResult(e.problem!.of(lang))
                  : '${l.complete} : ${e.problem!.of(lang)}',
            ),
          if (e.lines.isNotEmpty)
            table(
              [
                l.material,
                l.netQuantity,
                l.waste,
                l.grossQuantity,
                l.purchased,
                l.formula,
              ],
              [
                for (final x in e.lines)
                  [
                    x.label.of(lang),
                    q(x, x.net),
                    fmt.percent(x.waste),
                    q(x, x.gross),
                    fmt.purchase(x),
                    x.formula.of(lang),
                  ],
              ],
              const {
                0: pw.FlexColumnWidth(2),
                1: pw.FlexColumnWidth(1.4),
                2: pw.FlexColumnWidth(),
                3: pw.FlexColumnWidth(1.4),
                4: pw.FlexColumnWidth(1.4),
                5: pw.FlexColumnWidth(3),
              },
            ),
          for (final a in {for (final x in e.lines) ...x.assumptions})
            pw.Text('• ${a.of(lang)}', style: small),
          for (final w in e.result?.warnings ?? const <Bi>[])
            warning(w.of(lang)),
        ],
        if (items.isNotEmpty) ...[
          heading(l.purchases),
          table(
            [l.material, l.quantity, l.unitPrice, l.supplier, l.cost],
            [
              for (final i in items)
                [
                  i.label.of(lang),
                  i.packages == null
                      ? fmt.quantity(
                          i.gross,
                          liquid: i.key.startsWith('paint.'),
                        )
                      : '${fmt.packages(i.packages!, i.packageLabel)}${i.packageSize == null ? '' : ' (${fmt.quantity(i.packageSize!, liquid: i.key.startsWith('paint.'))})'}',
                  switch (pricing.quotes[i.key]) {
                    null => '—',
                    final q => unitPriceText(q, fmt),
                  },
                  switch (pricing.quotes[i.key]) {
                    null => '',
                    final q =>
                      '${pricing.isOwn(i) ? q.supplier : l.priceSource(q.supplier)}\n${isoDay(q.date)}',
                  },
                  switch (pricing.quotes[i.key]?.costOf(i)) {
                    final Rational r => fmt.money(r),
                    null => '—',
                  },
                ],
            ],
            const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(2),
              2: pw.FlexColumnWidth(1.4),
              3: pw.FlexColumnWidth(2),
              4: pw.FlexColumnWidth(1.2),
            },
          ),
          if (totals.subtotal != Rational.zero) ...[
            pw.SizedBox(height: 6),
            for (final (k, v) in [
              (l.subtotal, totals.subtotal),
              (l.delivery, totals.delivery),
              for (final (t, a) in totals.taxes)
                ('${t.name} (${fmt.percent(t.rate)})', a),
            ])
              pw.Text('$k : ${fmt.money(v)}', textAlign: pw.TextAlign.right),
            pw.Text('${l.total} : ${fmt.money(totals.total)}', style: bold),
            if (totals.unpriced > 0) warning(l.unpriced(totals.unpriced)),
            if (pricing.simulated) warning(l.onlinePricesNotice(WebPrice.days)),
          ],
          if (items.any((i) => pricing.quotes[i.key] != null)) ...[
            heading(l.priceSources),
            for (final i in items)
              if (pricing.quotes[i.key] case final x?)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 2),
                  child: pw.Text(
                    '${i.label.of(lang)} — ${x.supplier}, ${isoDay(x.date)} — ${switch (pricing.sourceOf(i)) {
                      '' => l.typedPrice,
                      final s => s,
                    }}',
                    style: small,
                  ),
                ),
          ],
        ],
        if (b.tasks.isNotEmpty) ...[
          heading(l.site),
          table(
            [l.site, l.siteDue, l.siteDone, l.siteNote],
            [
              for (final e in siteEntries(b))
                [
                  '${e.stage.label.of(lang)} — ${e.title.of(lang)}',
                  switch (e.row?.due) {
                    null => '',
                    final d => isoDay(d),
                  },
                  switch (e.row?.doneAt) {
                    null => '',
                    final d => isoDay(d),
                  },
                  e.row?.note ?? '',
                ],
            ],
            const {
              0: pw.FlexColumnWidth(4),
              1: pw.FlexColumnWidth(1.2),
              2: pw.FlexColumnWidth(1.2),
              3: pw.FlexColumnWidth(2.5),
            },
          ),
        ],
        heading(l.references),
        warning(l.referencesNotice),
        table(
          [l.reference, l.jurisdiction, l.edition, l.validation],
          [
            for (final r in rules.rules)
              [
                r.title.of(lang),
                r.jurisdiction.of(lang),
                [
                  r.edition ?? '—',
                  ?r.reference,
                  if (r.effectiveFrom case final d?) l.ruleSince(isoDay(d)),
                  if (r.effectiveTo case final d?) l.ruleUntil(isoDay(d)),
                ].join('\n'),
                ruleStatus(r, l),
              ],
          ],
          const {
            0: pw.FlexColumnWidth(3),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(2),
            3: pw.FlexColumnWidth(2),
          },
        ),
      ],
    ),
  );
  return doc.save();
}

List<pw.Widget> _plan(
  String name,
  Plan plan,
  Fmt fmt,
  AppLocalizations l,
  pw.Widget Function(String) heading,
  pw.Widget Function(
    List<String>,
    List<List<String>>,
    Map<int, pw.TableColumnWidth>,
  )
  table,
) {
  final xs = [for (final p in plan.nodes.values) p.x.toDouble()];
  final ys = [for (final p in plan.nodes.values) p.y.toDouble()];
  final x0 = xs.reduce(math.min) - 0.3, x1 = xs.reduce(math.max) + 0.3;
  final y0 = ys.reduce(math.min) - 0.3, y1 = ys.reduce(math.max) + 0.3;
  final k = math.min(520 / (x1 - x0), 300 / (y1 - y0));
  final size = PdfPoint((x1 - x0) * k, (y1 - y0) * k);
  double sx(Rational x) => (x.toDouble() - x0) * k;
  double sy(Rational y) => (y.toDouble() - y0) * k;
  return [
    heading('${l.plan} — $name'),
    pw.SizedBox(
      width: size.x,
      height: size.y,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: size,
            painter: (g, _) {
              for (final w in plan.walls.values) {
                final a = plan.start(w),
                    b = plan.end(w),
                    u = (b - a).unit * (w.thickness / rat(2));
                final p = a - u, q = b + u;
                g
                  ..setStrokeColor(_navy)
                  ..setLineWidth(w.thickness.toDouble() * k)
                  ..drawLine(sx(p.x), sy(p.y), sx(q.x), sy(q.y))
                  ..strokePath();
                for (final o in plan.openingsOf(w.id)) {
                  final e = (b - a).unit,
                      m = a + e * o.offset,
                      n = a + e * o.end;
                  g
                    ..setStrokeColor(
                      o.kind == OpeningKind.window
                          ? PdfColors.lightBlue200
                          : PdfColors.white,
                    )
                    ..setLineWidth(w.thickness.toDouble() * k * 0.8)
                    ..drawLine(sx(m.x), sy(m.y), sx(n.x), sy(n.y))
                    ..strokePath();
                }
              }
              // Objets vus de dessus, au trait.
              for (final i in plan.items.values) {
                final f = ItemFrame(i), t = itemType(i.type);
                if (t.tag != null) {
                  g
                    ..setFillColor(PdfColors.white)
                    ..setStrokeColor(_navy)
                    ..setLineWidth(.5)
                    ..drawEllipse((f.x - x0) * k, (f.y - y0) * k, 4, 4)
                    ..fillAndStrokePath();
                  continue;
                }
                for (final p in partsOf(i)) {
                  final n = p.round ? 24 : 4;
                  for (var j = 0; j < n; j++) {
                    final a = 2 * math.pi * j / n;
                    final (x, y) = p.round
                        ? f.at(
                            (p.x0 + p.x1) / 2 + (p.x1 - p.x0) / 2 * math.cos(a),
                            (p.y0 + p.y1) / 2 + (p.y1 - p.y0) / 2 * math.sin(a),
                          )
                        : f.at(
                            j == 0 || j == 3 ? p.x0 : p.x1,
                            j < 2 ? p.y0 : p.y1,
                          );
                    final px = (x - x0) * k, py = (y - y0) * k;
                    j == 0 ? g.moveTo(px, py) : g.lineTo(px, py);
                  }
                  g
                    ..closePath()
                    ..setStrokeColor(PdfColors.grey600)
                    ..setLineWidth(.4)
                    ..strokePath();
                }
              }
            },
          ),
          for (final i in plan.items.values)
            if (itemType(i.type).tag case final tag?)
              pw.Positioned(
                left: sx(i.at.x) - 8,
                bottom: sy(i.at.y) - 2,
                child: pw.SizedBox(
                  width: 16,
                  child: pw.Text(
                    tag,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 4),
                  ),
                ),
              ),
          for (final r in plan.rooms.values)
            () {
              final p = plan.interior(r).points;
              final cx =
                  p.map((v) => sx(v.x)).reduce((a, b) => a + b) / p.length;
              final cy =
                  p.map((v) => sy(v.y)).reduce((a, b) => a + b) / p.length;
              return pw.Positioned(
                left: cx - 50,
                bottom: cy - 10,
                child: pw.SizedBox(
                  width: 100,
                  child: pw.Text(
                    '${r.name}\n${fmt.area(RoomTakeoff.of(plan, r).floorArea)}',
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              );
            }(),
        ],
      ),
    ),
    pw.SizedBox(height: 6),
    table(
      [l.room, l.dimensions, l.floorArea, l.perimeter, l.wallArea, l.status],
      [
        for (final r in plan.rooms.values)
          () {
            final t = RoomTakeoff.of(plan, r), c = roomCorners(plan, r.id);
            return [
              r.name,
              [
                for (var i = 0; i < c.length; i++)
                  fmt.length(
                    Quantity(
                      (c[(i + 1) % c.length] - c[i]).norm,
                      Dimension.linear,
                    ),
                  ),
              ].join(', '),
              fmt.area(t.floorArea),
              fmt.length(t.perimeter),
              l.netOfGross(fmt.area(t.wallNetArea), fmt.area(t.wallGrossArea)),
              r.status == RoomStatus.draft ? l.draft : l.confirmed,
            ];
          }(),
      ],
      const {
        0: pw.FlexColumnWidth(1.4),
        1: pw.FlexColumnWidth(2.4),
        2: pw.FlexColumnWidth(1.2),
        3: pw.FlexColumnWidth(1.2),
        4: pw.FlexColumnWidth(2),
        5: pw.FlexColumnWidth(1),
      },
    ),
  ];
}
