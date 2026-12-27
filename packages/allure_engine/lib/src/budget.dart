import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'estimate.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

/// Article d'achat regroupant les lignes identiques de plusieurs estimations.
@immutable
class PurchaseItem {
  const PurchaseItem({
    required this.key,
    required this.label,
    required this.gross,
    required this.packageSize,
    required this.packageLabel,
    required this.packages,
    required this.sources,
  });

  /// Article correspondant à une seule ligne.
  factory PurchaseItem.of(EstimateLine l) => PurchaseItem(
    key: purchaseKey(l),
    label: l.label,
    gross: l.gross,
    packageSize: l.packageSize,
    packageLabel: l.packageLabel,
    packages:
        l.packages ??
        (l.gross.dimension == Dimension.scalar ? ceilInt(l.gross.si) : null),
    sources: const [],
  );
  final String key;
  final Bi label;
  final Quantity gross;
  final Quantity? packageSize;
  final Bi? packageLabel;
  final int? packages;

  /// Noms des estimations d'origine.
  final List<String> sources;

  /// Nombre à commander, si l'article est vendu à l'unité ou par emballage.
  int? get orderCount =>
      packages ??
      (gross.dimension == Dimension.scalar ? ceilInt(gross.si) : null);
}

/// Même matériau et même format d'emballage = même article.
String purchaseKey(EstimateLine l) =>
    '${l.materialId}|${l.packageSize == null ? '-' : encodeRational(l.packageSize!.si)}';

/// Regroupe les lignes. Les emballages sont additionnés tels que calculés :
/// chaque estimation reste réalisable seule, sans supposer le partage de
/// restes entre pièces.
List<PurchaseItem> groupPurchases(Map<String, EstimateResult> estimates) {
  final out = <String, PurchaseItem>{};
  for (final e in estimates.entries) {
    for (final l in e.value.lines) {
      final key = purchaseKey(l);
      final old = out[key];
      final n =
          l.packages ??
          (l.gross.dimension == Dimension.scalar ? ceilInt(l.gross.si) : null);
      out[key] = PurchaseItem(
        key: key,
        label: l.label,
        gross: old == null ? l.gross : old.gross + l.gross,
        packageSize: l.packageSize,
        packageLabel: l.packageLabel,
        packages: n == null ? null : (old?.packages ?? 0) + n,
        sources: [
          ...?old?.sources,
          if (!(old?.sources.contains(e.key) ?? false)) e.key,
        ],
      );
    }
  }
  return out.values.toList();
}

/// Prix saisi par l'utilisateur, en dollars canadiens, hors taxes.
@immutable
class PriceQuote {
  const PriceQuote({
    required this.unitPrice,
    required this.supplier,
    required this.date,
    this.per,
    this.taxable = true,
  });
  final Rational unitPrice;
  final String supplier;
  final DateTime date;

  /// Unité tarifée si l'article n'a pas d'emballage; null = par emballage.
  final Unit? per;
  final bool taxable;

  /// Coût arrondi au cent, ou null si le prix ne s'applique pas à l'article.
  Rational? costOf(PurchaseItem item) {
    final u = per;
    if (u == null) {
      final n = item.orderCount;
      return n == null ? null : roundTo(unitPrice * Rational.fromInt(n), 2);
    }
    if (u.dimension != item.gross.dimension) return null;
    // Emballages entiers : on paie ce qu'on achète, pas seulement le besoin.
    final size = item.packageSize, n = item.packages;
    final bought = size == null || n == null ? item.gross : size.scale(n);
    return roundTo(unitPrice * bought.inUnit(u), 2);
  }
}

/// Un prix retenu à un moment donné et l'endroit d'où il vient. L'historique
/// garde les prix remplacés.
@immutable
class PriceRecord {
  const PriceRecord(this.quote, {required this.savedAt, this.source = ''});

  factory PriceRecord.fromJson(Map<String, Object?> j) => PriceRecord(
    PriceQuote(
      unitPrice: decodeRational(j['price']! as String),
      supplier: j['supplier']! as String,
      date: DateTime.parse(j['date']! as String),
      per: j['per'] == null ? null : Unit.values.byName(j['per']! as String),
      taxable: j['taxable']! as bool,
    ),
    savedAt: DateTime.parse(j['saved']! as String),
    source: j['source'] as String? ?? '',
  );

  final PriceQuote quote;
  final DateTime savedAt;

  /// Page ou fichier d'origine; vide pour un prix saisi à la main.
  final String source;

  /// Vrai si [q] est le prix consigné ici.
  bool matches(PriceQuote q) =>
      q.unitPrice == quote.unitPrice &&
      q.supplier == quote.supplier &&
      q.per == quote.per;

  Map<String, Object?> toJson() => {
    'price': encodeRational(quote.unitPrice),
    'supplier': quote.supplier,
    'date': quote.date.toIso8601String(),
    if (quote.per != null) 'per': quote.per!.name,
    'taxable': quote.taxable,
    'saved': savedAt.toIso8601String(),
    if (source.isNotEmpty) 'source': source,
  };
}

@immutable
class TaxRate {
  const TaxRate(this.name, this.rate);
  final String name;

  /// Fraction : 0,05 pour 5 %.
  final Rational rate;
}

@immutable
class BudgetTotals {
  const BudgetTotals({
    required this.subtotal,
    required this.delivery,
    required this.taxes,
    required this.unpriced,
  });
  final Rational subtotal, delivery;
  final List<(TaxRate, Rational)> taxes;

  /// Articles sans prix : le total est alors partiel.
  final int unpriced;

  Rational get total => taxes.fold(subtotal + delivery, (s, t) => s + t.$2);
}

/// Chaque taxe est calculée sur le montant hors taxes, puis arrondie au cent.
BudgetTotals computeBudget(
  List<PurchaseItem> items,
  Map<String, PriceQuote> quotes, {
  required List<TaxRate> taxes,
  Rational? delivery,
}) {
  var subtotal = Rational.zero, taxable = Rational.zero, unpriced = 0;
  for (final i in items) {
    final q = quotes[i.key], cost = q?.costOf(i);
    if (cost == null) {
      unpriced++;
      continue;
    }
    subtotal += cost;
    if (q!.taxable) taxable += cost;
  }
  final d = delivery ?? Rational.zero;
  return BudgetTotals(
    subtotal: subtotal,
    delivery: d,
    unpriced: unpriced,
    taxes: [for (final t in taxes) (t, roundTo((taxable + d) * t.rate, 2))],
  );
}
