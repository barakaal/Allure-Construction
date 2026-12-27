import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';

import 'database.dart';
import 'repository.dart';

/// Ce que l'utilisateur ajoute ou retire des listes automatiques d'un plan.
@immutable
class ListChoices {
  const ListChoices({
    this.on = const {},
    this.off = const {},
    this.without = const {},
  });

  factory ListChoices.fromJson(Map<String, Object?> j) {
    Set<String> read(String k) => {
      for (final v in j[k] as List? ?? const []) v as String,
    };
    return ListChoices(
      on: read('on'),
      off: read('off'),
      without: read('without'),
    );
  }

  /// Listes proposées puis retenues; listes d'office puis retirées.
  final Set<String> on, off;

  /// Matériaux retirés, peu importe leur liste.
  final Set<String> without;

  bool get isEmpty => on.isEmpty && off.isEmpty && without.isEmpty;

  static Set<String> _set(Set<String> s, String k, bool present) =>
      present ? {...s, k} : ({...s}..remove(k));

  ListChoices list(String key, {required bool included}) => ListChoices(
    on: _set(on, key, included),
    off: _set(off, key, !included),
    without: without,
  );

  ListChoices material(String id, {required bool included}) =>
      ListChoices(on: on, off: off, without: _set(without, id, !included));

  Map<String, Object?> toJson() => {
    'on': [...on]..sort(),
    'off': [...off]..sort(),
    'without': [...without]..sort(),
  };
}

/// Une liste de matériaux affichable : déduite du plan, ou réglée à la main.
class MaterialList {
  const MaterialList({
    required this.id,
    required this.calculatorId,
    this.plan,
    this.row,
    this.spec,
    this.result,
    this.problem,
    this.included = true,
    this.without = const {},
  });

  /// Unique dans le projet.
  final String id;
  final String calculatorId;
  final PlanRow? plan;

  /// Calcul enregistré par l'utilisateur, s'il a pris le relais.
  final EstimateRow? row;
  final MaterialSpec? spec;
  final EstimateResult? result;

  /// Valeur manquante ou calcul périmé.
  final Bi? problem;
  final bool included;
  final Set<String> without;

  Calculator get calculator => anyCalculator(calculatorId);
  bool get custom => row != null;

  /// Lignes comptées, sans les matériaux retirés.
  List<EstimateLine> get lines => [
    for (final l in result?.lines ?? const <EstimateLine>[])
      if (!without.contains(l.materialId)) l,
  ];

  String title(String lang, {bool withPlan = false}) =>
      row?.name ??
      (spec?.key == 'floor_carpet'
                  ? const Bi('Tapis', 'Carpet')
                  : calculator.name)
              .of(lang) +
          (withPlan && plan != null ? ' · ${plan!.name}' : '');
}

/// Toutes les listes de [plan]. [stored] : calculs enregistrés du projet.
List<MaterialList> listsOf(
  PlanRow row,
  Plan plan, {
  required Building house,
  required List<EstimateRow> stored,
  ListChoices choices = const ListChoices(),
}) {
  if (plan.rooms.isEmpty) return const [];
  final within = Storeys.of(house, row.id, plan);
  final mine = [
    for (final e in stored)
      if (e.planId == row.id) e,
  ];
  // Pièces dont le plancher est déjà réglé à la main.
  final floored = {
    for (final e in mine)
      if (e.calculatorId == 'floor_covering' || e.calculatorId == 'tile')
        ...e.rooms,
  };
  MaterialList custom(EstimateRow e) => MaterialList(
    id: e.id,
    calculatorId: e.calculatorId,
    plan: row,
    row: e,
    result: e.value,
    problem: e.staleReason,
    without: choices.without,
  );
  final out = <MaterialList>[], done = <String>{};
  for (var s in materialSpecs(plan, within: within)) {
    for (final e in mine) {
      if (e.calculatorId == s.calculatorId && done.add(e.id)) {
        out.add(custom(e));
      }
    }
    if (s.calculatorId == 'floor_covering' || s.calculatorId == 'tile') {
      final left = [
        for (final r in s.rooms)
          if (!floored.contains(r)) r,
      ];
      if (left.isEmpty) continue;
      s = MaterialSpec(
        s.key,
        s.calculatorId,
        rooms: left,
        values: s.values,
        preset: s.preset,
      );
    } else if (stored.any(
      (e) =>
          // Un sous-sol déjà calculé à la main remplace la fondation dessinée.
          (e.calculatorId == s.calculatorId ||
              (s.calculatorId == 'foundation_build' &&
                  e.calculatorId == 'foundation')) &&
          // Une enveloppe calculée sans plan vaut pour toute la maison.
          (e.planId == row.id || envelopeCalculators.contains(e.calculatorId)),
    )) {
      continue;
    }
    final included = s.preset
        ? !choices.off.contains(s.key)
        : choices.on.contains(s.key);
    EstimateResult? result;
    Bi? problem;
    if (included) {
      try {
        result = s.run(plan, within: within);
      } on EngineException catch (e) {
        if (nothingToCount(e)) continue;
        problem = e.message;
      }
    }
    out.add(
      MaterialList(
        id: '${row.id}/${s.key}',
        calculatorId: s.calculatorId,
        plan: row,
        spec: s,
        result: result,
        problem: problem,
        included: included,
        without: choices.without,
      ),
    );
  }
  for (final e in mine) {
    if (done.add(e.id)) out.add(custom(e));
  }
  return out;
}
