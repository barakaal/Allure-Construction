import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

/// Une longueur commerciale et les pièces qui y sont coupées.
@immutable
class CutBar {
  const CutBar(this.pieces, this.offcut);
  final List<Quantity> pieces;
  final Quantity offcut;
}

@immutable
class CutPlan {
  const CutPlan(this.stock, this.bars);
  final Quantity stock;
  final List<CutBar> bars;

  int get barCount => bars.length;
  Quantity get purchased => stock.scale(barCount);
  Quantity get offcut =>
      bars.fold(Quantity.zero(Dimension.linear), (s, b) => s + b.offcut);
}

/// Plan de coupe déterministe « premier ajustement décroissant ».
///
/// Chaque chute n'est réutilisée que si une pièce entière (trait de scie
/// compris) y entre réellement. Heuristique : pas forcément l'optimum.
CutPlan planCuts(
  Iterable<Quantity> pieces, {
  required Quantity stock,
  required Quantity kerf,
}) {
  if (stock.si.signum <= 0 || kerf.isNegative) {
    throw const EngineException(
      'invalid_stock',
      Bi('Longueur commerciale invalide.', 'Invalid stock length.'),
    );
  }
  final sorted = pieces.toList()..sort((a, b) => b.compareTo(a));
  final open = <(List<Quantity>, Rational)>[];
  // Une pièce égale à la précédente ne peut pas mieux entrer dans les barres
  // déjà refusées : reprendre là où la précédente s'est arrêtée.
  Quantity? last;
  var from = 0;
  for (final piece in sorted) {
    if (last == null || piece.si != last.si) from = 0;
    last = piece;
    if (piece.si.signum <= 0) {
      throw const EngineException(
        'invalid_piece',
        Bi('Longueur de pièce invalide.', 'Invalid piece length.'),
      );
    }
    if (piece > stock) {
      throw const EngineException(
        'piece_too_long',
        Bi(
          'Une pièce dépasse la longueur commerciale choisie.',
          'A piece is longer than the chosen stock length.',
        ),
      );
    }
    var placed = false;
    for (var i = from; i < open.length; i++) {
      final (cut, left) = open[i];
      // Un trait de scie sépare la nouvelle pièce de la précédente.
      final need = piece.si + kerf.si;
      if (left >= need) {
        cut.add(piece);
        open[i] = (cut, left - need);
        placed = true;
        from = i;
        break;
      }
    }
    if (!placed) {
      from = open.length;
      open.add(([piece], stock.si - piece.si));
    }
  }
  return CutPlan(stock, [
    for (final (cut, left) in open)
      CutBar(List.unmodifiable(cut), Quantity(left, Dimension.linear)),
  ]);
}

/// Débite une longueur continue (lisse, plinthe) en longueurs commerciales
/// aboutées plus un reste.
List<Quantity> splitRun(Quantity run, Quantity stock) {
  if (run.isZero) return const [];
  if (run.isNegative || stock.si.signum <= 0) {
    throw const EngineException(
      'invalid_piece',
      Bi('Longueur de pièce invalide.', 'Invalid piece length.'),
    );
  }
  final full = ceilInt(run.si / stock.si) - 1;
  return [for (var i = 0; i < full; i++) stock, run - stock.scale(full)];
}
