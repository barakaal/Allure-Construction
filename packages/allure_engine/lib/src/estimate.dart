import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'cutting.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

/// Portée du résultat. Aucun résultat du moteur n'est une certification.
enum ResultStatus {
  /// Quantité indicative à partir des entrées fournies.
  estimate,

  /// Touche la structure ou la réglementation : à valider par un professionnel.
  nonCertified,
}

/// Une ligne de matériau, avec la trace complète du calcul.
@immutable
class EstimateLine {
  const EstimateLine({
    required this.materialId,
    required this.label,
    required this.net,
    required this.waste,
    required this.gross,
    required this.formula,
    this.packageSize,
    this.packages,
    this.packageLabel,
    this.assumptions = const [],
  });

  /// brut = net × (1 + pertes); emballages = plafond(brut / emballage).
  factory EstimateLine.compute({
    required String materialId,
    required Bi label,
    required Quantity net,
    required Bi formula,
    Rational? waste,
    Quantity? packageSize,
    Bi? packageLabel,
    List<Bi> assumptions = const [],
  }) {
    final w = waste ?? Rational.zero;
    if (net.isNegative || w.signum < 0) {
      throw const EngineException(
        'negative_quantity',
        Bi('Quantité négative refusée.', 'Negative quantity rejected.'),
      );
    }
    final gross = net.scale(Rational.one + w);
    int? packages;
    if (packageSize != null) {
      if (packageSize.si.signum <= 0) {
        throw const EngineException(
          'invalid_package',
          Bi('Emballage invalide.', 'Invalid package size.'),
        );
      }
      final ratio = gross / packageSize;
      if (ratio.dimension != Dimension.scalar) {
        throw const EngineException(
          'unit_mismatch',
          Bi(
            'L’emballage et la quantité ont des unités incompatibles.',
            'Package and quantity units are incompatible.',
          ),
        );
      }
      packages = ceilInt(ratio.si);
    }
    return EstimateLine(
      materialId: materialId,
      label: label,
      net: net,
      waste: w,
      gross: gross,
      formula: formula,
      packageSize: packageSize,
      packages: packages,
      packageLabel: packageLabel,
      assumptions: assumptions,
    );
  }

  /// Ligne dont l'achat provient d'un plan de coupe : la perte réelle est
  /// déjà dans le nombre de longueurs.
  factory EstimateLine.fromCuts({
    required String materialId,
    required Bi label,
    required Iterable<Quantity> pieces,
    required Quantity stock,
    required Quantity kerf,
    required Bi formula,
    Rational? extra,
    List<Bi> assumptions = const [],
  }) {
    final net = pieces.fold(
      Quantity.zero(Dimension.linear),
      (Quantity s, p) => s + p,
    );
    final plan = planCuts(pieces, stock: stock, kerf: kerf);
    final w = extra ?? Rational.zero;
    final bars = ceilInt(Rational.fromInt(plan.barCount) * (Rational.one + w));
    return EstimateLine(
      materialId: materialId,
      label: label,
      net: net,
      waste: w,
      gross: net.scale(Rational.one + w),
      formula: formula,
      packageSize: stock,
      packages: bars,
      packageLabel: const Bi('longueur', 'length'),
      assumptions: [
        ...assumptions,
        const Bi(
          'Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.',
          'Purchase from an actual cut plan (saw kerf included); the extra applies to the number of lengths.',
        ),
      ],
    );
  }

  EstimateLine renamed(String materialId, Bi label) => EstimateLine(
    materialId: materialId,
    label: label,
    net: net,
    waste: waste,
    gross: gross,
    formula: formula,
    packageSize: packageSize,
    packages: packages,
    packageLabel: packageLabel,
    assumptions: assumptions,
  );

  final String materialId;
  final Bi label;
  final Quantity net;

  /// Fraction : 0,10 pour 10 %.
  final Rational waste;
  final Quantity gross;
  final Quantity? packageSize;
  final int? packages;
  final Bi? packageLabel;
  final Bi formula;
  final List<Bi> assumptions;

  /// Quantité achetée. Sans emballage connu : dénombrable arrondi vers le
  /// haut, sinon la quantité brute.
  Quantity get purchased {
    if (packages != null) return packageSize!.scale(packages!);
    if (gross.dimension == Dimension.scalar) {
      return Quantity.count(ceilInt(gross.si));
    }
    return gross;
  }

  Map<String, Object?> toJson() => {
    'materialId': materialId,
    'label': label.toJson(),
    'net': net.toJson(),
    'waste': encodeRational(waste),
    'gross': gross.toJson(),
    if (packageSize != null) 'packageSize': packageSize!.toJson(),
    if (packages != null) 'packages': packages,
    if (packageLabel != null) 'packageLabel': packageLabel!.toJson(),
    'formula': formula.toJson(),
    'assumptions': [for (final a in assumptions) a.toJson()],
  };

  static EstimateLine fromJson(Map<String, Object?> j) => EstimateLine(
    materialId: j['materialId']! as String,
    label: _bi(j['label'])!,
    net: _q(j['net'])!,
    waste: decodeRational(j['waste']! as String),
    gross: _q(j['gross'])!,
    packageSize: _q(j['packageSize']),
    packages: j['packages'] as int?,
    packageLabel: _bi(j['packageLabel']),
    formula: _bi(j['formula'])!,
    assumptions: _bis(j['assumptions']),
  );
}

Bi? _bi(Object? j) =>
    j == null ? null : Bi.fromJson((j as Map).cast<String, Object?>());
Quantity? _q(Object? j) =>
    j == null ? null : Quantity.fromJson((j as Map).cast<String, Object?>());
List<Bi> _bis(Object? j) => [for (final a in j! as List) _bi(a)!];

/// Résultat complet : conserve entrées, version, hypothèses et avertissements.
@immutable
class EstimateResult {
  const EstimateResult({
    required this.calculatorId,
    required this.version,
    required this.inputs,
    required this.lines,
    this.warnings = const [],
    this.status = ResultStatus.estimate,
  });

  final String calculatorId;
  final int version;
  final Map<String, Object?> inputs;
  final List<EstimateLine> lines;
  final List<Bi> warnings;
  final ResultStatus status;

  EstimateResult copyWith({List<EstimateLine>? lines, List<Bi>? warnings}) =>
      EstimateResult(
        calculatorId: calculatorId,
        version: version,
        inputs: inputs,
        lines: lines ?? this.lines,
        warnings: warnings ?? this.warnings,
        status: status,
      );

  EstimateLine line(String materialId) =>
      lines.firstWhere((l) => l.materialId == materialId);

  Map<String, Object?> toJson() => {
    'calculatorId': calculatorId,
    'version': version,
    'inputs': inputs,
    'lines': [for (final l in lines) l.toJson()],
    'warnings': [for (final w in warnings) w.toJson()],
    'status': status.name,
  };

  static EstimateResult fromJson(Map<String, Object?> j) => EstimateResult(
    calculatorId: j['calculatorId']! as String,
    version: j['version']! as int,
    inputs: (j['inputs']! as Map).cast<String, Object?>(),
    lines: [
      for (final l in j['lines']! as List)
        EstimateLine.fromJson((l as Map).cast<String, Object?>()),
    ],
    warnings: _bis(j['warnings']),
    status: ResultStatus.values.byName(j['status']! as String),
  );
}
