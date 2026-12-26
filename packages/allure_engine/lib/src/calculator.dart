import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'estimate.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

/// Famille d'affichage du catalogue.
enum Family {
  floors(Bi('Planchers', 'Floors')),
  wallsCeilings(Bi('Murs et plafonds', 'Walls & ceilings')),
  trim(Bi('Finitions', 'Trim')),
  framing(Bi('Ossature', 'Framing')),
  insulation(Bi('Isolation et membranes', 'Insulation & membranes')),
  concrete(Bi('Béton et granulats', 'Concrete & aggregates')),
  exterior(Bi('Extérieur', 'Exterior')),
  technical(Bi('Inventaires techniques', 'Technical takeoffs')),
  furnishing(Bi('Objets du plan', 'Objects on the plan'));

  const Family(this.label);
  final Bi label;
}

/// Mesure qu'un plan peut fournir à un paramètre.
enum PlanMeasure {
  floorArea,
  perimeter,
  wallGrossArea,
  wallOpeningArea,
  floorOpeningWidth,
}

/// Origine attendue de la valeur, affichée à l'utilisateur.
enum ParamSource {
  measurement,

  /// Valeur propre au produit : à lire sur la fiche du fabricant.
  manufacturer,

  /// Hypothèse modifiable, sans valeur normative.
  hypothesis,

  /// À relever sur un plan validé par un professionnel.
  approvedPlan,
}

enum ParamKind { quantity, count, percent, choice, flag }

@immutable
class ParamSpec {
  const ParamSpec._({
    required this.key,
    required this.label,
    required this.kind,
    this.dimension = Dimension.scalar,
    this.imperial = Unit.each,
    this.metric = Unit.each,
    this.fallback,
    this.optional = false,
    this.allowZero = false,
    this.choices = const {},
    this.source = ParamSource.measurement,
    this.plan,
  });

  const ParamSpec.quantity(
    String key,
    Bi label, {
    required Unit imperial,
    required Unit metric,
    required Dimension dimension,
    (String, Unit)? fallback,
    bool optional = false,
    bool allowZero = false,
    ParamSource source = ParamSource.measurement,
    PlanMeasure? plan,
  }) : this._(
         key: key,
         label: label,
         kind: ParamKind.quantity,
         dimension: dimension,
         imperial: imperial,
         metric: metric,
         fallback: fallback,
         optional: optional,
         allowZero: allowZero,
         source: source,
         plan: plan,
       );

  const ParamSpec.count(
    String key,
    Bi label, {
    int? fallback,
    bool optional = false,
    bool allowZero = false,
    ParamSource source = ParamSource.measurement,
  }) : this._(
         key: key,
         label: label,
         kind: ParamKind.count,
         fallback: fallback,
         optional: optional,
         allowZero: allowZero,
         source: source,
       );

  /// Pourcentage saisi (10 = 10 %), stocké en fraction.
  const ParamSpec.percent(String key, Bi label, {required int fallback})
    : this._(
        key: key,
        label: label,
        kind: ParamKind.percent,
        imperial: Unit.percent,
        metric: Unit.percent,
        fallback: fallback,
        allowZero: true,
        source: ParamSource.hypothesis,
      );

  const ParamSpec.choice(
    String key,
    Bi label, {
    required Map<String, Bi> choices,
    required String fallback,
  }) : this._(
         key: key,
         label: label,
         kind: ParamKind.choice,
         choices: choices,
         fallback: fallback,
       );

  const ParamSpec.flag(String key, Bi label, {bool fallback = false})
    : this._(
        key: key,
        label: label,
        kind: ParamKind.flag,
        fallback: fallback,
        allowZero: true,
      );

  final String key;
  final Bi label;
  final ParamKind kind;
  final Dimension dimension;
  final Unit imperial;
  final Unit metric;
  final Object? fallback;

  /// Donnée facultative : la ligne qui en dépend est alors omise ou sans achat.
  final bool optional;
  final bool allowZero;
  final Map<String, Bi> choices;
  final ParamSource source;
  final PlanMeasure? plan;

  /// Valeur initiale typée (Quantity, String ou bool), ou null.
  Object? get initial {
    final f = fallback;
    return switch (kind) {
      ParamKind.quantity =>
        f == null ? null : Quantity.of((f as (String, Unit)).$1, f.$2),
      ParamKind.count => f == null ? null : Quantity.count(f as int),
      ParamKind.percent => Quantity.of(f! as int, Unit.percent),
      _ => f,
    };
  }
}

/// Entrées validées d'un calculateur.
class Params {
  Params._(this._values);

  /// Valide [values] selon [specs]; complète par les valeurs initiales
  /// lorsqu'une clé est absente (une clé à `null` signifie « non fourni »).
  factory Params.validate(List<ParamSpec> specs, Map<String, Object?> values) {
    final known = {for (final s in specs) s.key};
    for (final k in values.keys) {
      if (!known.contains(k)) {
        throw EngineException(
          'unknown_param',
          Bi('Paramètre inconnu : $k.', 'Unknown parameter: $k.'),
          field: k,
        );
      }
    }
    final out = <String, Object?>{};
    for (final s in specs) {
      final v = values.containsKey(s.key) ? values[s.key] : s.initial;
      if (v == null) {
        if (!s.optional) {
          throw EngineException(
            'missing_param',
            Bi('« ${s.label.fr} » est requis.', '“${s.label.en}” is required.'),
            field: s.key,
          );
        }
        out[s.key] = null;
        continue;
      }
      out[s.key] = _checked(s, v);
    }
    return Params._(out);
  }

  static Object _checked(ParamSpec s, Object v) {
    EngineException bad(String code, String fr, String en) => EngineException(
      code,
      Bi('« ${s.label.fr} » $fr', '“${s.label.en}” $en'),
      field: s.key,
    );
    switch (s.kind) {
      case ParamKind.flag:
        if (v is! bool) {
          throw bad('invalid_param', 'est invalide.', 'is invalid.');
        }
      case ParamKind.choice:
        if (!s.choices.containsKey(v)) {
          throw bad('invalid_param', 'est invalide.', 'is invalid.');
        }
      case ParamKind.quantity || ParamKind.count || ParamKind.percent:
        if (v is! Quantity || v.dimension != s.dimension) {
          throw bad(
            'unit_mismatch',
            'a une unité incompatible.',
            'has an incompatible unit.',
          );
        }
        if (v.isNegative) {
          throw bad(
            'negative_quantity',
            'ne peut pas être négatif.',
            'cannot be negative.',
          );
        }
        if (v.isZero && !s.allowZero) {
          throw bad(
            'zero_quantity',
            'doit être supérieur à zéro.',
            'must be greater than zero.',
          );
        }
        if (s.kind == ParamKind.count && !v.si.isInteger) {
          throw bad(
            'not_integer',
            'doit être un nombre entier.',
            'must be a whole number.',
          );
        }
        if (s.kind == ParamKind.count && v.si > rat(100000)) {
          throw bad('out_of_range', 'est trop grand.', 'is too large.');
        }
    }
    return v;
  }

  final Map<String, Object?> _values;

  Quantity q(String key) => _values[key]! as Quantity;
  Quantity? maybe(String key) => _values[key] as Quantity?;
  int count(String key) => q(key).si.numerator.toInt();
  Rational pct(String key) => q(key).si;
  String choice(String key) => _values[key]! as String;
  bool flag(String key) => _values[key]! as bool;

  Map<String, Object?> toJson() => encodeValues(_values);

  static Map<String, Object?> encodeValues(Map<String, Object?> values) => {
    for (final e in values.entries)
      e.key: e.value is Quantity ? (e.value! as Quantity).toJson() : e.value,
  };

  static Map<String, Object?> decodeValues(Map<String, Object?> j) => {
    for (final e in j.entries)
      e.key: e.value is Map
          ? Quantity.fromJson((e.value! as Map).cast<String, Object?>())
          : e.value,
  };
}

typedef Compute = Computed Function(Params p);

/// Sortie brute d'une formule, avant ajout de la traçabilité.
class Computed {
  const Computed(this.lines, {this.warnings = const []});
  final List<EstimateLine> lines;
  final List<Bi> warnings;
}

class Calculator {
  const Calculator({
    required this.id,
    required this.name,
    required this.family,
    required this.params,
    required this.compute,
    this.version = 1,
    this.status = ResultStatus.estimate,
  });

  final String id;

  /// À incrémenter dès que la formule ou ses hypothèses changent.
  final int version;
  final Bi name;
  final Family family;
  final List<ParamSpec> params;
  final Compute compute;
  final ResultStatus status;

  /// Vrai si un plan peut alimenter au moins un paramètre.
  bool get planBound => params.any((p) => p.plan != null);

  EstimateResult run(Map<String, Object?> values) {
    final p = Params.validate(params, values);
    final c = compute(p);
    return EstimateResult(
      calculatorId: id,
      version: version,
      inputs: p.toJson(),
      lines: c.lines,
      warnings: [
        ...c.warnings,
        if (status == ResultStatus.nonCertified) nonCertifiedWarning,
      ],
      status: status,
    );
  }

  static const nonCertifiedWarning = Bi(
    'Estimation de quantités non certifiée : dimensionnement, conformité et détails à valider par un professionnel et selon un plan approuvé.',
    'Uncertified quantity estimate: sizing, compliance and details must be validated by a professional against an approved plan.',
  );
}

// ---- Paramètres partagés ----

ParamSpec lengthParam(
  String key,
  String fr,
  String en, {
  (String, Unit)? fallback,
  Unit imperial = Unit.foot,
  Unit metric = Unit.metre,
  bool optional = false,
  bool allowZero = false,
  ParamSource source = ParamSource.measurement,
  PlanMeasure? plan,
}) => ParamSpec.quantity(
  key,
  Bi(fr, en),
  imperial: imperial,
  metric: metric,
  dimension: Dimension.linear,
  fallback: fallback,
  optional: optional,
  allowZero: allowZero,
  source: source,
  plan: plan,
);

ParamSpec areaParam(
  String key,
  String fr,
  String en, {
  (String, Unit)? fallback,
  bool optional = false,
  bool allowZero = false,
  ParamSource source = ParamSource.measurement,
  PlanMeasure? plan,
}) => ParamSpec.quantity(
  key,
  Bi(fr, en),
  imperial: Unit.squareFoot,
  metric: Unit.squareMetre,
  dimension: Dimension.area,
  fallback: fallback,
  optional: optional,
  allowZero: allowZero,
  source: source,
  plan: plan,
);

ParamSpec coverageParam(
  String key,
  String fr,
  String en, {
  bool optional = true,
}) => areaParam(
  key,
  fr,
  en,
  optional: optional,
  source: ParamSource.manufacturer,
);

ParamSpec wasteParam(int percent) =>
    ParamSpec.percent('waste', const Bi('Pertes', 'Waste'), fallback: percent);

/// Surface nette = brute − ouvertures, refusée si négative.
Quantity netArea(Params p) {
  final net = p.q('area') - p.q('openings');
  if (net.isNegative) {
    throw const EngineException(
      'openings_exceed_area',
      Bi(
        'Les ouvertures dépassent la surface brute.',
        'Openings exceed the gross area.',
      ),
      field: 'openings',
    );
  }
  return net;
}

ParamSpec openingsParam() => areaParam(
  'openings',
  'Ouvertures à déduire',
  'Openings to deduct',
  fallback: ('0', Unit.squareFoot),
  allowZero: true,
  plan: PlanMeasure.wallOpeningArea,
);

/// Trait de scie supposé : 1/8 po.
final Quantity defaultKerf = Quantity.of('1/8', Unit.inch);
