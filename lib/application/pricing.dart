import 'package:allure_engine/allure_engine.dart';

import '../data/material_lists.dart';
import '../data/repository.dart';
import 'settings.dart';

/// Prix retenus pour un projet : ceux de l'utilisateur, puis, s'il l'accepte,
/// les prix relevés en ligne pour sa région.
class Pricing {
  Pricing(this.bundle, this.settings) {
    for (final i in items) {
      final q = quoteFor(i);
      if (q != null) quotes[i.key] = q;
    }
  }

  final ProjectBundle bundle;
  final AppSettings settings;
  final Map<String, PriceQuote> quotes = {};
  late final List<PurchaseItem> items = bundle.purchases;

  bool isOwn(PurchaseItem i) => bundle.quotes.containsKey(i.key);

  List<(WebPrice, PriceQuote)> web(PurchaseItem i) =>
      webPricesFor(i, settings.region, first: settings.store);

  /// Articles dont [s] affiche un prix.
  int covered(Store s) =>
      items.where((i) => web(i).any((w) => w.$1.store == s)).length;

  /// Page ou fichier d'où vient le prix retenu; vide s'il a été saisi.
  String sourceOf(PurchaseItem i) {
    final own = bundle.quotes[i.key];
    if (own != null) {
      return bundle.priceHistory[i.key]?.reversed
              .where((r) => r.matches(own))
              .firstOrNull
              ?.source ??
          '';
    }
    return settings.simulatePrices ? web(i).firstOrNull?.$1.url ?? '' : '';
  }

  PriceQuote? quoteFor(PurchaseItem i) =>
      bundle.quotes[i.key] ??
      (settings.simulatePrices ? web(i).firstOrNull?.$2 : null);

  /// Coût avant taxes des listes choisies, et nombre d'articles sans prix.
  (Rational, int) cost(Iterable<MaterialList> lists) {
    var sum = Rational.zero, missing = 0;
    for (final list in lists) {
      if (!list.included) continue;
      if (list.problem != null) missing++;
      for (final l in list.lines) {
        final i = PurchaseItem.of(l), c = quoteFor(i)?.costOf(i);
        c == null ? missing++ : sum += c;
      }
    }
    return (sum, missing);
  }

  BudgetTotals totals(String lang) => computeBudget(
    items,
    quotes,
    taxes: settings.taxes(lang),
    delivery: decodeRational(bundle.project.delivery),
  );

  /// Vrai si le total contient au moins un prix indicatif.
  bool get simulated => items.any((i) => quotes[i.key] != null && !isOwn(i));
}
