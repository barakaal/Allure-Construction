import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';

/// Élément sélectionné; un mur ou une ouverture garde la pièce d'où il est vu.
@immutable
class Selection {
  const Selection({this.room, this.wall, this.opening, this.item});
  final String? room, wall, opening, item;
  static const none = Selection();
  bool get isEmpty =>
      room == null && wall == null && opening == null && item == null;

  /// Identifiant de l'élément le plus précis.
  String? get id => item ?? opening ?? wall ?? room;

  @override
  bool operator ==(Object other) =>
      other is Selection &&
      other.room == room &&
      other.wall == wall &&
      other.opening == opening &&
      other.item == item;
  @override
  int get hashCode => Object.hash(room, wall, opening, item);
}

enum EditorTool {
  select,

  /// Trait à main levée, redressé en murs et en pièces.
  freehand,
  room,
  outline,
  partition,
  opening,
  item,
}

/// État d'édition d'un plan : outil, sélection, historique et aperçu. Partagé
/// par le dessin 2D, la vue 3D et les panneaux.
class PlanEditor extends ChangeNotifier {
  PlanEditor(Plan initial, {required this.onCommit})
    : _history = History(initial);

  /// Appelé après chaque modification validée, annulation ou rétablissement.
  final void Function(Plan plan) onCommit;

  History<Plan> _history;
  Plan? _preview;
  Selection _selection = Selection.none;

  Plan get plan => _preview ?? _history.present;

  /// Dernier plan validé, sans l'aperçu en cours.
  Plan get committed => _history.present;
  bool get previewing => _preview != null;
  Selection get selection => _selection;
  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;

  // ---- Outil actif

  EditorTool _tool = EditorTool.select;
  EditorTool get tool => _tool;

  /// Modèle posé par les outils « ouverture » et « objet ».
  OpeningStyle style = openingStyles.first;
  ItemType? itemModel;

  /// Mur extérieur choisi, sur lequel les outils de dessin ajoutent une pièce.
  String? anchor;

  /// Trait brut du doigt, montré pendant le geste.
  List<Pt> ink = const [];

  /// Sommets déjà posés d'un contour libre.
  List<Pt> points = const [];

  /// Tracé en cours, affiché tant que le plan ne peut pas l'accepter.
  List<Pt> draft = const [];

  /// Raison pour laquelle le geste en cours n'est pas applicable.
  Bi? problem;

  void use(EditorTool t, {OpeningStyle? opening, ItemType? item, String? on}) {
    _tool = t;
    anchor = on;
    style = opening ?? style;
    itemModel = item ?? itemModel;
    points = const [];
    _reset();
    if (t != EditorTool.select) _selection = Selection.none;
    notifyListeners();
  }

  void showDraft(List<Pt> outline, {Bi? because, List<Pt> stroke = const []}) {
    draft = outline;
    ink = stroke;
    problem = because;
    _preview = null;
    notifyListeners();
  }

  void setPoints(List<Pt> p) {
    points = p;
    draft = const [];
    ink = const [];
    problem = null;
    notifyListeners();
  }

  void _reset() {
    _preview = null;
    draft = const [];
    ink = const [];
    problem = null;
  }

  // ---- Sélection et modifications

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
    _reset();
    _clean();
    onCommit(h.present);
    notifyListeners();
  }

  /// Aperçu pendant un glissement : un état invalide garde le dernier valide.
  void preview(Plan Function(Plan) change) {
    try {
      _preview = change(_history.present);
      problem = null;
      draft = const [];
    } on EngineException catch (e) {
      if (problem == e.message) return;
      problem = e.message;
    }
    notifyListeners();
  }

  void endPreview({required bool keep}) {
    final p = _preview;
    _reset();
    if (p != null && keep && !identical(p, _history.present)) {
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
      item: p.items.containsKey(s.item) ? s.item : null,
    );
  }
}
