import 'package:rational/rational.dart';

/// Construit un rationnel exact depuis un entier ou un texte (« 3.5 », « 7/2 »).
/// Les `double` sont refusés volontairement : voir [fromDouble].
Rational rat(Object value) => switch (value) {
  final Rational r => r,
  final int i => Rational.fromInt(i),
  final BigInt b => Rational(b),
  final String s => decodeRational(s),
  _ => throw ArgumentError.value(value, 'value', 'int, String ou Rational'),
};

/// Conversion explicite d'une mesure en virgule flottante (écran, capteur),
/// arrondie à [decimals] décimales.
Rational fromDouble(double value, {int decimals = 6}) {
  if (!value.isFinite) throw ArgumentError.value(value, 'value', 'non fini');
  return Rational.parse(value.toStringAsFixed(decimals));
}

String encodeRational(Rational r) =>
    r.isInteger ? '${r.numerator}' : '${r.numerator}/${r.denominator}';

///
/// Longueur et exposant sont bornés : un fichier reçu contenant « 1e2000000 »
/// bloquerait l'application pendant des minutes.
Rational decodeRational(String s) {
  final e = s.lastIndexOf(RegExp('[eE]'));
  if (s.length > 4096 ||
      e >= 0 && (int.tryParse(s.substring(e + 1))?.abs() ?? 1000) > 60) {
    throw const FormatException('Nombre démesuré');
  }
  final slash = s.indexOf('/');
  if (slash < 0) return Rational.parse(s);
  final den = BigInt.parse(s.substring(slash + 1));
  if (den == BigInt.zero) throw FormatException('Dénominateur nul', s);
  return Rational(BigInt.parse(s.substring(0, slash)), den);
}

BigInt _isqrt(BigInt n) {
  if (n < BigInt.two) return n;
  var x = BigInt.one << ((n.bitLength + 1) ~/ 2);
  while (true) {
    final y = (x + n ~/ x) >> 1;
    if (y >= x) return x;
    x = y;
  }
}

final BigInt _sqrtScale = BigInt.from(10).pow(12);

/// Racine carrée : exacte pour les carrés parfaits, sinon tronquée à 1e-12.
/// N'utilise aucun `double` : résultat identique sur toutes les plateformes.
Rational sqrtRational(Rational r) {
  if (r.signum < 0) throw ArgumentError.value(r, 'r', 'négatif');
  final n = _isqrt(r.numerator);
  final d = _isqrt(r.denominator);
  if (n * n == r.numerator && d * d == r.denominator) return Rational(n, d);
  final scaled = _isqrt(r.numerator * _sqrtScale * _sqrtScale ~/ r.denominator);
  return Rational(scaled, _sqrtScale);
}

/// Arrondi au plus proche (demi vers l'extérieur de zéro).
Rational roundTo(Rational r, int decimals) {
  final scale = BigInt.from(10).pow(decimals);
  final scaled = r.abs() * Rational(scale);
  final q =
      (scaled.numerator * BigInt.two + scaled.denominator) ~/
      (scaled.denominator * BigInt.two);
  return Rational(r.signum < 0 ? -q : q, scale);
}

/// Arrondit au plus proche multiple de 10^-decimals et retire les zéros finaux
/// (sauf si [fixed]). Réservé à l'affichage et à l'export.
String formatRational(
  Rational r, {
  int decimals = 2,
  bool fixed = false,
  String separator = '.',
}) {
  final rounded = roundTo(r, decimals);
  final scale = BigInt.from(10).pow(decimals);
  final units = (rounded.abs() * Rational(scale)).numerator;
  final whole = units ~/ scale;
  var frac = decimals == 0
      ? ''
      : (units % scale).toString().padLeft(decimals, '0');
  if (!fixed) frac = frac.replaceFirst(RegExp(r'0+$'), '');
  final sign = rounded.signum < 0 ? '-' : '';
  return frac.isEmpty ? '$sign$whole' : '$sign$whole$separator$frac';
}

/// Plafond exact : `3 × 0,1 ÷ 0,3` donne 1, jamais 2.
int ceilInt(Rational r) {
  final truncated = (r.numerator ~/ r.denominator).toInt();
  return r.signum > 0 && !r.isInteger ? truncated + 1 : truncated;
}

Rational minR(Rational a, Rational b) => a <= b ? a : b;
Rational maxR(Rational a, Rational b) => a >= b ? a : b;
