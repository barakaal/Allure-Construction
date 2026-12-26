import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';

extension L10nX on BuildContext {
  AppLocalizations get l => AppLocalizations.of(this);
  String get lang => Localizations.localeOf(this).languageCode;
  String bi(Bi b) => b.of(lang);
}

/// Affichage localisé. Seul endroit, avec l'achat, où l'on arrondit.
class Fmt {
  const Fmt({required this.lang, required this.imperial});
  final String lang;
  final bool imperial;

  String get _sep => lang == 'en' ? '.' : ',';

  String number(Rational r, {int decimals = 2, bool fixed = false}) =>
      formatRational(r, decimals: decimals, fixed: fixed, separator: _sep);

  String _in(Quantity q, Unit u, int decimals) =>
      '${number(q.inUnit(u), decimals: decimals)} ${u.symbol(lang)}'.trim();

  String length(Quantity q) =>
      imperial ? formatFeetInches(q) : _in(q, Unit.metre, 3);

  String area(Quantity q) =>
      _in(q, imperial ? Unit.squareFoot : Unit.squareMetre, 2);

  /// [liquid] : gallons ou litres au lieu de volumes de chantier.
  String quantity(Quantity q, {bool liquid = false}) {
    final d = q.dimension;
    if (d == Dimension.linear) return length(q);
    if (d == Dimension.area) return area(q);
    if (d == Dimension.volume) {
      if (liquid) return _in(q, imperial ? Unit.usGallon : Unit.litre, 2);
      return _in(q, imperial ? Unit.cubicFoot : Unit.cubicMetre, 3);
    }
    if (d == Dimension.massOnly) {
      return _in(q, imperial ? Unit.pound : Unit.kilogram, 1);
    }
    return number(q.si, decimals: 2);
  }

  String percent(Rational fraction) =>
      '${number(fraction * rat(100), decimals: 3)}${lang == 'en' ? '' : '\u00a0'}%';

  String money(Rational r) {
    final s = number(r.abs(), fixed: true);
    final cut = s.length - 3;
    final whole = s
        .substring(0, cut)
        .replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'),
          (m) => '${m[1]}${lang == 'en' ? ',' : '\u00a0'}',
        );
    final sign = r.signum < 0 ? '-' : '';
    return lang == 'en'
        ? '$sign\$$whole${s.substring(cut)}'
        : '$sign$whole${s.substring(cut)}\u00a0\$';
  }

  /// Texte initial d'un champ de saisie, sans unité.
  String input(Quantity q, Unit unit) => number(q.inUnit(unit), decimals: 4);

  String plural(Bi label, int n) {
    final w = label.of(lang);
    if (lang == 'en') {
      return n == 1 ? w : (w.endsWith('x') ? '${w}es' : '${w}s');
    }
    return n < 2 ? w : (w.endsWith('eau') ? '${w}x' : '${w}s');
  }

  String packages(int n, Bi? label) =>
      label == null ? '$n' : '$n ${plural(label, n)}';

  /// Quantité à acheter d'une ligne, telle qu'affichée partout.
  String purchase(EstimateLine l) => l.packages == null
      ? quantity(l.purchased, liquid: isLiquid(l.materialId))
      : packages(l.packages!, l.packageLabel);

  static bool isLiquid(String materialId) =>
      materialId.startsWith('paint.') || materialId == 'tile.grout';

  String date(DateTime d) {
    final t = d.toLocal();
    String two(int v) => '$v'.padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
