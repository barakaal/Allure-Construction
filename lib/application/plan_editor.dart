import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';

/// Élément sélectionné; un mur ou une ouverture garde la pièce d'où il est vu.
@immutable
class Selection {
  const Selection({this.room, this.wall, this.opening});
  final String? room, wall, opening;
  static const none = Selection();
  bool get isEmpty => room == null && wall == null && opening == null;
}

/// État d'édition d'un plan : historique, sélection et aperçu de glissement.
class PlanEditor extends ChangeNotifier {
  PlanEditor(Plan initial, {required this.onCommit})
    : _history = History(initial);

  /// Appelé après chaque modification validée, annulation ou rétablissement.
  final void Function(Plan plan) onCommit;

  History<Plan> _history;
  Plan? _preview;
  Selection _selection = Selection.none;

  Plan get plan => _preview ?? _history.present;
  Selection get selection => _selection;
  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;

  void select(Selection s) {
    _selection = s;
    notifyListeners();
  }

  /// Applique [change] ou laisse le plan intact et propage l'erreur métier.
  void apply(Plan Function(Plan) change) =>
      _commit(_history.push(change(_history.present)));

  void undo() {
    if (canUndo) _commit(_history.undo());
  }

  void redo() {
    if (canRedo) _commit(_history.redo());
  }

  void _commit(History<Plan> h) {
    _history = h;
    _preview = null;
    _clean();
    onCommit(h.present);
    notifyListeners();
  }

  /// Aperçu pendant un glissement : un état invalide garde le dernier valide.
  void preview(Plan Function(Plan) change) {
    try {
      _preview = change(_history.present);
      notifyListeners();
    } on EngineException {
      return;
    }
  }

  void endPreview({required bool keep}) {
    final p = _preview;
    if (p == null) return;
    _preview = null;
    if (keep) {
      _commit(_history.push(p));
    } else {
      notifyListeners();
    }
  }

  void _clean() {
    final p = _history.present, s = _selection;
    _selection = Selection(
      room: p.rooms.containsKey(s.room) ? s.room : null,
      wall: p.walls.containsKey(s.wall) ? s.wall : null,
      opening: p.openings.containsKey(s.opening) ? s.opening : null,
    );
  }
}
