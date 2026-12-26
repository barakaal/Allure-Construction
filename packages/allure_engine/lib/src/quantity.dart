import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'numeric.dart';
import 'text.dart';

/// Dimension physique : exposants de longueur et de masse.
@immutable
class Dimension {
  const Dimension(this.length, [this.mass = 0]);
  final int length;
  final int mass;

  static const scalar = Dimension(0);
  static const linear = Dimension(1);
  static const area = Dimension(2);
  static const volume = Dimension(3);
  static const massOnly = Dimension(0, 1);

  /// Rendement surface / volume (m²/m³ = m⁻¹).
  static const spread = Dimension(-1);
  static const density = Dimension(-3, 1);

  /// Consommation surfacique (kg/m²).
  static const arealMass = Dimension(-2, 1);

  @override
  bool operator ==(Object other) =>
      other is Dimension && other.length == length && other.mass == mass;
  @override
  int get hashCode => Object.hash(length, mass);
  @override
  String toString() => 'L$length·M$mass';
}

/// Unités d'entrée et d'affichage. Le facteur est exact vers le SI (m, kg).
enum Unit {
  each('', Dimension.scalar, '1'),
  percent('%', Dimension.scalar, '1/100'),
  metre('m', Dimension.linear, '1'),
  centimetre('cm', Dimension.linear, '1/100'),
  millimetre('mm', Dimension.linear, '1/1000'),
  foot('pi', Dimension.linear, '381/1250', 'ft'),
  inch('po', Dimension.linear, '127/5000', 'in'),
  squareMetre('m²', Dimension.area, '1'),
  squareFoot('pi²', Dimension.area, '145161/1562500', 'ft²'),
  cubicMetre('m³', Dimension.volume, '1'),
  litre('L', Dimension.volume, '1/1000'),
  usGallon('gal US', Dimension.volume, '', 'US gal'),
  cubicFoot('pi³', Dimension.volume, '', 'ft³'),
  cubicYard('vg³', Dimension.volume, '', 'yd³'),
  kilogram('kg', Dimension.massOnly, '1'),
  tonne('t', Dimension.massOnly, '1000'),
  pound('lb', Dimension.massOnly, '45359237/100000000'),
  squareMetrePerLitre('m²/L', Dimension.spread, '1000'),
  squareFootPerUsGallon('pi²/gal US', Dimension.spread, '', 'ft²/US gal'),
  kilogramPerCubicMetre('kg/m³', Dimension.density, '1'),
  tonnePerCubicMetre('t/m³', Dimension.density, '1000'),
  kilogramPerSquareMetre('kg/m²', Dimension.arealMass, '1');

  const Unit(this.symbolFr, this.dimension, this._factor, [String? en])
    : _symbolEn = en;

  final String symbolFr;
  final String? _symbolEn;
  final Dimension dimension;
  final String _factor;

  static final Map<Unit, Rational> _cache = {};

  Rational get factor => _cache[this] ??= switch (this) {
    Unit.usGallon => rat('3.785411784') / rat(1000),
    Unit.cubicFoot => _cube(rat('0.3048')),
    Unit.cubicYard => _cube(rat('0.9144')),
    Unit.squareFootPerUsGallon => Unit.squareFoot.factor / Unit.usGallon.factor,
    _ => decodeRational(_factor),
  };

  static Rational _cube(Rational r) => r * r * r;

  String symbol(String languageCode) =>
      languageCode == 'en' ? (_symbolEn ?? symbolFr) : symbolFr;
}

/// Grandeur exacte en unité SI, avec dimension contrôlée à l'exécution.
@immutable
class Quantity implements Comparable<Quantity> {
  const Quantity(this.si, this.dimension, {this.unit});

  factory Quantity.of(Object value, Unit unit) =>
      Quantity(rat(value) * unit.factor, unit.dimension, unit: unit);

  factory Quantity.count(Object value) => Quantity.of(value, Unit.each);

  /// Rationnel exact en unité SI de base.
  final Rational si;
  final Dimension dimension;

  /// Unité de saisie (réaffichage seulement; ignorée par l'égalité).
  final Unit? unit;

  static Quantity zero(Dimension d) => Quantity(Rational.zero, d);

  Rational inUnit(Unit u) {
    if (u.dimension != dimension) throw _mismatch(u.dimension);
    return si / u.factor;
  }

  EngineException _mismatch(Dimension other) => EngineException(
    'unit_mismatch',
    Bi(
      'Unités incompatibles ($dimension et $other).',
      'Incompatible units ($dimension and $other).',
    ),
  );

  void _check(Quantity o) {
    if (o.dimension != dimension) throw _mismatch(o.dimension);
  }

  Quantity operator +(Quantity o) {
    _check(o);
    return Quantity(si + o.si, dimension);
  }

  Quantity operator -(Quantity o) {
    _check(o);
    return Quantity(si - o.si, dimension);
  }

  Quantity operator *(Quantity o) => Quantity(
    si * o.si,
    Dimension(
      dimension.length + o.dimension.length,
      dimension.mass + o.dimension.mass,
    ),
  );

  Quantity operator /(Quantity o) {
    if (o.si == Rational.zero) {
      throw const EngineException(
        'division_by_zero',
        Bi('Division par zéro.', 'Division by zero.'),
      );
    }
    return Quantity(
      si / o.si,
      Dimension(
        dimension.length - o.dimension.length,
        dimension.mass - o.dimension.mass,
      ),
    );
  }

  Quantity scale(Object k) => Quantity(si * rat(k), dimension);

  bool get isZero => si == Rational.zero;
  bool get isNegative => si.signum < 0;

  @override
  int compareTo(Quantity other) {
    _check(other);
    return si.compareTo(other.si);
  }

  bool operator <(Quantity o) => compareTo(o) < 0;
  bool operator <=(Quantity o) => compareTo(o) <= 0;
  bool operator >(Quantity o) => compareTo(o) > 0;
  bool operator >=(Quantity o) => compareTo(o) >= 0;

  Map<String, Object?> toJson() => {
    'si': encodeRational(si),
    'dim': [dimension.length, dimension.mass],
    if (unit != null) 'unit': unit!.name,
  };

  static Quantity fromJson(Map<String, Object?> j) {
    final d = (j['dim']! as List).cast<int>();
    final u = j['unit'] as String?;
    final unit = u == null ? null : Unit.values.byName(u);
    final dim = Dimension(d[0], d[1]);
    if (unit != null && unit.dimension != dim) {
      throw const FormatException('Unité et dimension incohérentes');
    }
    return Quantity(decodeRational(j['si']! as String), dim, unit: unit);
  }

  @override
  bool operator ==(Object other) =>
      other is Quantity && other.si == si && other.dimension == dimension;
  @override
  int get hashCode => Object.hash(si, dimension);
  @override
  String toString() => '${formatRational(si, decimals: 6)} [$dimension]';
}
