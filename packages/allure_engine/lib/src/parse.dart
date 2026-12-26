import 'package:rational/rational.dart';

import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

const _units = <String, Unit>{
  'm': Unit.metre,
  'cm': Unit.centimetre,
  'mm': Unit.millimetre,
  "'": Unit.foot,
  'pi': Unit.foot,
  'ft': Unit.foot,
  'pied': Unit.foot,
  'pieds': Unit.foot,
  '"': Unit.inch,
  'po': Unit.inch,
  'in': Unit.inch,
  'pouce': Unit.inch,
  'pouces': Unit.inch,
};

final _number = RegExp(
  r'^(?:(\d+)\s+(\d+)/(\d+)|(\d+)/(\d+)|(\d+(?:[.,]\d+)?|[.,]\d+))\s*',
);
final _unitToken = RegExp('^(pieds?|pouces?|mm|cm|pi|po|ft|in|m|\'|")\\.?\\s*');

EngineException _invalid(String raw) => EngineException(
  'invalid_number',
  Bi('Valeur non reconnue : « $raw ».', 'Unrecognized value: “$raw”.'),
);

Rational? _readNumber(RegExpMatch m) {
  if (m[1] != null) {
    final den = int.parse(m[3]!);
    return den == 0
        ? null
        : Rational.parse(m[1]!) + Rational.fromInt(int.parse(m[2]!), den);
  }
  if (m[4] != null) {
    final den = int.parse(m[5]!);
    return den == 0 ? null : Rational.fromInt(int.parse(m[4]!), den);
  }
  var s = m[6]!.replaceAll(',', '.');
  if (s.startsWith('.')) s = '0$s';
  return Rational.parse(s);
}

/// Nombre simple : « 3,5 », « 3.5 », « 1/2 », « 3 1/2 ». Négatifs refusés.
Rational parseNumber(String raw) {
  final s = raw.trim().replaceAll(RegExp('[\u00a0\u202f]'), ' ');
  final m = _number.firstMatch(s);
  final v = m == null || m.end != s.length ? null : _readNumber(m);
  if (v == null) throw _invalid(raw);
  return v;
}

/// Longueur : « 10' 6 1/2" », « 10 pi 6 po », « 3,2 m », ou nombre nu dans
/// [defaultUnit]. Un pied-pouce mélangé au métrique est refusé.
Quantity parseLength(String raw, {required Unit defaultUnit}) {
  var s = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[\u00a0\u202f]'), ' ')
      .replaceAll(RegExp('[’′]'), "'")
      .replaceAll(RegExp("[”″]|''"), '"');
  if (s.isEmpty) throw _invalid(raw);
  var total = Quantity.zero(Dimension.linear);
  Unit? first;
  var parts = 0;
  while (s.isNotEmpty) {
    final m = _number.firstMatch(s);
    final v = m == null ? null : _readNumber(m);
    if (m == null || v == null) throw _invalid(raw);
    s = s.substring(m.end);
    final um = _unitToken.firstMatch(s);
    final Unit unit;
    if (um != null) {
      unit = _units[um[1]!]!;
      s = s.substring(um.end);
    } else if (parts == 0 && s.isEmpty) {
      unit = defaultUnit;
    } else if (first == Unit.foot && s.isEmpty) {
      unit = Unit.inch; // 10' 6
    } else {
      throw _invalid(raw);
    }
    if (parts > 0 && !(parts == 1 && first == Unit.foot && unit == Unit.inch)) {
      throw _invalid(raw);
    }
    total += Quantity.of(v, unit);
    first ??= unit;
    parts++;
  }
  return Quantity(total.si, Dimension.linear, unit: first);
}

/// Affiche une longueur en pieds-pouces, au 1/[denominator] de pouce près.
String formatFeetInches(Quantity q, {int denominator = 16}) {
  final inches = q.inUnit(Unit.inch).abs();
  final ticks = roundTo(inches * Rational.fromInt(denominator), 0).numerator;
  final den = BigInt.from(denominator);
  final perFoot = den * BigInt.from(12);
  final feet = ticks ~/ perFoot;
  final rest = ticks % perFoot;
  final whole = rest ~/ den;
  final frac = Rational(rest % den, den);
  final sign = q.isNegative && ticks != BigInt.zero ? '-' : '';
  final buf = StringBuffer(sign);
  if (feet != BigInt.zero) buf.write("$feet'");
  if (whole != BigInt.zero || frac != Rational.zero || feet == BigInt.zero) {
    if (feet != BigInt.zero) buf.write(' ');
    if (whole != BigInt.zero || frac == Rational.zero) buf.write('$whole');
    if (frac != Rational.zero) {
      if (whole != BigInt.zero) buf.write(' ');
      buf.write(encodeRational(frac));
    }
    buf.write('"');
  }
  return buf.toString();
}
