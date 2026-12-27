import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'csv.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

/// Ce qui a été mesuré pendant un essai d'Allure Scan.
enum TrialKind {
  distance(Bi('Distance entre deux points', 'Distance between two points')),
  side(Bi('Côté d’une pièce', 'Room side')),
  height(Bi('Hauteur', 'Height')),

  /// Retour au premier coin : l'écart mesure la dérive sur le parcours.
  closure(Bi('Dérive au retour au coin 1', 'Drift back at corner 1'));

  const TrialKind(this.label);
  final Bi label;
}

/// Conditions demandées par ALLURE_SCAN.md.
enum TrialCondition {
  normal(Bi('Pièce ordinaire', 'Ordinary room')),
  lowLight(Bi('Faible lumière', 'Low light')),
  plainWalls(Bi('Murs blancs unis', 'Plain white walls')),
  mirror(Bi('Miroir ou vitre', 'Mirror or glass')),
  furnished(Bi('Pièce encombrée', 'Cluttered room'));

  const TrialCondition(this.label);
  final Bi label;
}

/// Un essai physique : la mesure par caméra et sa référence au ruban ou au
/// laser. Une mesure absente est un échec, compté comme tel.
@immutable
class ScanTrial {
  const ScanTrial({
    required this.id,
    required this.at,
    required this.device,
    required this.source,
    required this.kind,
    this.condition = TrialCondition.normal,
    this.reference,
    this.measured,
  });
  final String id, device;
  final DateTime at;
  final Provenance source;
  final TrialKind kind;
  final TrialCondition condition;

  /// Longueur vraie; pour [TrialKind.closure], longueur du parcours.
  final Quantity? reference;

  /// Valeur brute de la caméra; pour [TrialKind.closure], l'écart au retour.
  final Quantity? measured;

  bool get failed => measured == null;

  /// Erreur signée : positive si la caméra mesure trop long.
  Rational? get error {
    final m = measured, r = reference;
    if (m == null || r == null) return null;
    return kind == TrialKind.closure ? m.si : m.si - r.si;
  }

  Rational? get relative {
    final e = error;
    return e == null || reference!.si.signum <= 0
        ? null
        : e.abs() / reference!.si;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toUtc().toIso8601String(),
    'device': device,
    'source': source.name,
    'kind': kind.name,
    'condition': condition.name,
    if (reference != null) 'reference': reference!.toJson(),
    if (measured != null) 'measured': measured!.toJson(),
  };

  static ScanTrial fromJson(Map<String, Object?> j) {
    Quantity? q(String k) => j[k] == null
        ? null
        : Quantity.fromJson((j[k]! as Map).cast<String, Object?>());
    return ScanTrial(
      id: j['id']! as String,
      at: DateTime.parse(j['at']! as String),
      device: j['device']! as String,
      source: Provenance.values.byName(j['source']! as String),
      kind: TrialKind.values.byName(j['kind']! as String),
      condition: TrialCondition.values.byName(j['condition']! as String),
      reference: q('reference'),
      measured: q('measured'),
    );
  }
}

/// Bilan d'un appareil pour un type de mesure. Des constats sur les essais
/// faits, jamais une précision annoncée.
@immutable
class TrialSummary {
  const TrialSummary._({
    required this.device,
    required this.kind,
    required this.count,
    required this.failures,
    this.meanAbs,
    this.maxAbs,
    this.bias,
    this.maxRelative,
  });
  final String device;
  final TrialKind kind;
  final int count, failures;

  /// Erreurs absolues moyenne et maximale, et erreur signée moyenne, en
  /// mètres; null sans essai réussi.
  final Rational? meanAbs, maxAbs, bias, maxRelative;
}

List<TrialSummary> summarizeTrials(Iterable<ScanTrial> trials) {
  final groups = <(String, TrialKind), List<ScanTrial>>{};
  for (final t in trials) {
    (groups[(t.device, t.kind)] ??= []).add(t);
  }
  return [
    for (final MapEntry(key: (device, kind), :value) in groups.entries)
      () {
        final e = [for (final t in value) ?t.error];
        final r = [for (final t in value) ?t.relative];
        Rational mean(Iterable<Rational> l) =>
            l.reduce((a, b) => a + b) / rat(l.length);
        return TrialSummary._(
          device: device,
          kind: kind,
          count: value.length,
          failures: value.where((t) => t.failed).length,
          meanAbs: e.isEmpty ? null : mean(e.map((x) => x.abs())),
          maxAbs: e.isEmpty ? null : e.map((x) => x.abs()).reduce(maxR),
          bias: e.isEmpty ? null : mean(e),
          maxRelative: r.isEmpty ? null : r.reduce(maxR),
        );
      }(),
  ];
}

/// Tableau des essais, en millimètres. [number] met les nombres en forme.
String trialsCsv(
  Iterable<ScanTrial> trials,
  String lang, {
  required String Function(Rational) number,
}) {
  final fr = lang != 'en';
  String mm(Rational? v) => v == null ? '' : number(v * rat(1000));
  return toCsv([
    fr
        ? const [
            'Date (UTC)',
            'Appareil',
            'Source',
            'Mesure',
            'Conditions',
            'Référence (mm)',
            'Caméra (mm)',
            'Erreur (mm)',
            'Erreur (%)',
            'Résultat',
          ]
        : const [
            'Date (UTC)',
            'Device',
            'Source',
            'Measurement',
            'Conditions',
            'Reference (mm)',
            'Camera (mm)',
            'Error (mm)',
            'Error (%)',
            'Outcome',
          ],
    for (final t in trials)
      [
        t.at.toUtc().toIso8601String(),
        t.device,
        t.source.name,
        t.kind.label.of(lang),
        t.condition.label.of(lang),
        mm(t.reference?.si),
        mm(t.measured?.si),
        mm(t.error),
        t.relative == null ? '' : number(t.relative! * rat(100)),
        t.failed ? (fr ? 'échec' : 'failed') : 'ok',
      ],
  ], separator: fr ? ';' : ',');
}
