import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'budget.dart';
import 'csv.dart';
import 'parse.dart';
import 'quantity.dart';
import 'text.dart';

/// Demande de prix : un tableau à faire remplir par un fournisseur, puis à
/// relire. La première colonne identifie l'article; rien n'est deviné d'après
/// son nom.
const _head = [
  Bi('Code', 'Code'),
  Bi('Article', 'Item'),
  Bi('Quantité', 'Quantity'),
  Bi('Unité de prix', 'Price unit'),
  Bi('Prix unitaire CAD avant taxes', 'Unit price CAD before taxes'),
  Bi('Fournisseur', 'Supplier'),
  Bi('Date (AAAA-MM-JJ)', 'Date (YYYY-MM-DD)'),
  Bi('Taxable', 'Taxable'),
  Bi('Source', 'Source'),
];
const _each = Bi('emballage', 'package');

@immutable
class PriceListRow {
  const PriceListRow({
    required this.item,
    required this.quantity,
    required this.per,
    this.quote,
    this.source = '',
  });
  final PurchaseItem item;
  final String quantity, source;

  /// Unité tarifée proposée; null = par emballage.
  final Unit? per;
  final PriceQuote? quote;
}

String priceListCsv(
  Iterable<PriceListRow> rows,
  String lang, {
  required String Function(Rational) number,
}) => toCsv([
  [for (final h in _head) h.of(lang)],
  for (final r in rows)
    () {
      final q = r.quote, per = q == null ? r.per : q.per;
      return [
        r.item.key,
        r.item.label.of(lang),
        r.quantity,
        per == null ? _each.of(lang) : per.symbol(lang),
        q == null ? '' : number(q.unitPrice),
        q?.supplier ?? '',
        q == null ? '' : q.date.toIso8601String().substring(0, 10),
        q == null || q.taxable
            ? (lang == 'en' ? 'yes' : 'oui')
            : (lang == 'en' ? 'no' : 'non'),
        r.source,
      ];
    }(),
], separator: lang == 'en' ? ',' : ';');

/// Résultat d'une relecture : les prix acceptés, et chaque ligne refusée avec
/// sa raison.
class PriceListImport {
  final quotes = <String, (PriceQuote, String)>{};
  final problems = <(int, Bi)>[];

  /// Lignes laissées sans prix.
  int blank = 0;
}

/// Relit un tableau rempli pour les articles [items]. [today] date les prix
/// dont la date est vide. Lève une [FormatException] si ce n'est pas un tableau
/// de prix.
PriceListImport readPriceList(
  String text,
  Iterable<PurchaseItem> items, {
  required DateTime today,
}) {
  final (:rows, :separator) = parseCsv(text);
  bool isHead(int i, String v) =>
      _head[i].fr.toLowerCase() == v || _head[i].en.toLowerCase() == v;
  if (rows.isEmpty ||
      rows.first.length < _head.length ||
      [
        0, 3, 4, 5, //
      ].any((i) => !isHead(i, rows.first[i].trim().toLowerCase()))) {
    throw const FormatException('Tableau de prix non reconnu');
  }
  final known = {for (final i in items) i.key: i};
  final out = PriceListImport();
  for (var n = 1; n < rows.length; n++) {
    final row = [
      for (var i = 0; i < _head.length; i++)
        i < rows[n].length ? rows[n][i].trim() : '',
    ];
    void refuse(String fr, String en) => out.problems.add((n + 1, Bi(fr, en)));
    if (row[4].isEmpty) {
      out.blank++;
      continue;
    }
    final item = known[row[0]];
    if (item == null) {
      refuse(
        'article absent de la liste d’achat actuelle',
        'item not in the current purchase list',
      );
      continue;
    }
    if (out.quotes.containsKey(item.key)) {
      refuse('article en double', 'duplicate item');
      continue;
    }
    final money = row[4].replaceAll(RegExp(r'[\s$\u00a0\u202f]'), '');
    // « 1,250 » vaut 1,25 en français et 1250 en anglais : dans un fichier à
    // virgules, seul le point est une décimale.
    final Rational price;
    try {
      if (separator == ',' && money.contains(',')) {
        throw const FormatException();
      }
      price = parseNumber(money);
    } on Object {
      refuse('prix illisible : ${row[4]}', 'unreadable price: ${row[4]}');
      continue;
    }
    Unit? per;
    final unit = row[3].toLowerCase();
    if (unit != _each.fr && unit != _each.en) {
      per = Unit.values
          .where(
            (u) =>
                u != Unit.each &&
                (u.symbolFr.toLowerCase() == unit ||
                    u.symbol('en').toLowerCase() == unit),
          )
          .firstOrNull;
      if (per == null || per.dimension != item.gross.dimension) {
        refuse(
          'unité incompatible : ${row[3]}',
          'incompatible unit: ${row[3]}',
        );
        continue;
      }
    } else if (item.orderCount == null) {
      refuse(
        'emballage inconnu : donnez un prix par unité de mesure',
        'unknown package: give a price per unit of measure',
      );
      continue;
    }
    if (row[5].isEmpty) {
      refuse('fournisseur manquant', 'missing supplier');
      continue;
    }
    var date = today;
    if (row[6].isNotEmpty) {
      final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(row[6])
          ? DateTime.tryParse('${row[6]}T12:00:00Z')
          : null;
      // « 2026-02-31 » glisserait au mois suivant.
      if (d == null || d.toIso8601String().substring(0, 10) != row[6]) {
        refuse('date illisible : ${row[6]}', 'unreadable date: ${row[6]}');
        continue;
      }
      date = d;
    }
    final bool taxable;
    switch (row[7].toLowerCase()) {
      case '' || 'oui' || 'yes':
        taxable = true;
      case 'non' || 'no':
        taxable = false;
      default:
        refuse('taxable : répondez oui ou non', 'taxable: answer yes or no');
        continue;
    }
    out.quotes[item.key] = (
      PriceQuote(
        unitPrice: price,
        supplier: row[5],
        date: date,
        per: per,
        taxable: taxable,
      ),
      row[8],
    );
  }
  return out;
}
