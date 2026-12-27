import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';

import 'plan_editor.dart';

/// Ce qu'une poignée modifie.
enum HandleKind {
  /// L'élément sélectionné lui-même.
  body,
  node,

  /// Mur d'une pièce sélectionnée, tiré perpendiculairement.
  side,
  openingStart,
  openingEnd,
  openingTop,
  openingBottom,
  itemLeft,
  itemRight,
  itemFront,
  itemBack,
  itemTop,
  itemTurn,

  /// Hauteur du plafond, depuis le haut d'un mur.
  ceiling,

  /// Tire une nouvelle pièce hors d'un mur extérieur.
  extend;

  /// Poignée qui n'agit qu'en hauteur : sans objet sur le plan 2D.
  bool get vertical => switch (this) {
    openingTop || openingBottom || itemTop || ceiling => true,
    _ => false,
  };
}

@immutable
class Handle {
  const Handle(this.kind, this.at, {this.id});
  final HandleKind kind;

  /// Position en mètres.
  final V3 at;

  /// Nœud ou mur concerné; sinon l'élément sélectionné.
  final String? id;
}

V3 _v(Pt p, [Rational? z]) =>
    V3(p.x.toDouble(), p.y.toDouble(), z?.toDouble() ?? 0);

/// Direction du dehors pour un mur extérieur; `null` s'il est mitoyen.
Pt? outwardOf(Plan plan, String wallId) {
  final owners = plan.roomsOf(wallId);
  if (owners.length != 1) return null;
  final r = owners.single;
  final i = plan.wallsOf(r).indexWhere((w) => w.id == wallId);
  final a = plan.nodes[r.nodeIds[i]]!;
  final b = plan.nodes[r.nodeIds[(i + 1) % r.nodeIds.length]]!;
  return -(b - a).unit.left;
}

/// Poignées de l'élément sélectionné, communes aux vues 2D et 3D.
List<Handle> handlesOf(Plan plan, Selection s) {
  if (plan.items[s.item] case final i?) {
    final f = ItemFrame(i);
    final mid = (i.elevation + i.height / rat(2)).toDouble();
    V3 at(double x, double y, [double? z]) {
      final (a, b) = f.at(x, y);
      return V3(a, b, z ?? mid);
    }

    return [
      Handle(HandleKind.itemLeft, at(0, .5)),
      Handle(HandleKind.itemRight, at(1, .5)),
      Handle(HandleKind.itemFront, at(.5, 0)),
      if (i.wallId == null) Handle(HandleKind.itemBack, at(.5, 1)),
      Handle(
        HandleKind.itemTop,
        at(.5, .5, (i.elevation + i.height).toDouble()),
      ),
      if (i.wallId == null || itemType(i.type).mount == Mount.floor)
        Handle(HandleKind.itemTurn, at(.5, -.45 / f.d)),
    ];
  }
  if (plan.openings[s.opening] case final o?) {
    final w = plan.walls[o.wallId]!, a = plan.start(w);
    final u = (plan.end(w) - a).unit;
    final mid = o.sill + o.height / rat(2);
    final c = a + u * (o.offset + o.width / rat(2));
    return [
      Handle(HandleKind.openingStart, _v(a + u * o.offset, mid)),
      Handle(HandleKind.openingEnd, _v(a + u * o.end, mid)),
      Handle(HandleKind.openingTop, _v(c, o.top)),
      if (o.kind == OpeningKind.window)
        Handle(HandleKind.openingBottom, _v(c, o.sill)),
    ];
  }
  if (plan.walls[s.wall] case final w?) {
    final out = outwardOf(plan, w.id);
    final mid = (plan.start(w) + plan.end(w)) * rat('1/2');
    return [
      Handle(HandleKind.node, _v(plan.start(w)), id: w.a),
      Handle(HandleKind.node, _v(plan.end(w)), id: w.b),
      Handle(HandleKind.ceiling, _v(mid, w.height)),
      if (out != null)
        Handle(HandleKind.extend, _v(mid + out * rat('6/10')), id: w.id),
    ];
  }
  if (plan.rooms[s.room] case final r?) {
    return [
      for (final f in plan.interior(r).faces)
        Handle(HandleKind.side, _v((f.from + f.to) * rat('1/2')), id: f.wallId),
    ];
  }
  return const [];
}

/// Traduit les gestes, en mètres, en modifications du plan.
class PlanTools {
  PlanTools(this.editor);
  final PlanEditor editor;

  /// Pas d'aimantation : le pouce ou le centimètre.
  bool imperial = true;
  Rational get step =>
      Quantity.of(1, imperial ? Unit.inch : Unit.centimetre).si;
  Rational get _coarse => step * rat(imperial ? 3 : 5);

  static final Quantity thickness = Quantity.of('9/2', Unit.inch);
  static final Quantity height = Quantity.of(8, Unit.foot);

  /// Nom de la prochaine pièce, fourni par l'interface.
  String Function(int n) roomName = (n) => '$n';

  static Pt _pt(double x, double y) =>
      Pt(fromDouble(x, decimals: 5), fromDouble(y, decimals: 5));

  String get _nextName => roomName(editor.committed.rooms.length + 1);

  // ---- Création

  Pt? _from;

  /// Vrai si l'outil actif dessine en glissant.
  bool get draws => editor.tool != EditorTool.select;

  /// Traits à main levée déjà faits, en attente de la suite.
  List<Pt> _ink = const [];
  List<Pt> _stroke = [];
  InkDraft? _read;

  void begin(double x, double y) {
    _from = _pt(x, y);
    _stroke = [_from!];
    _read = null;
    // L'outil a pu être quitté entre-temps.
    if (editor.points.isEmpty) _ink = const [];
  }

  void draw(double x, double y, double reach) {
    final from = _from, to = _pt(x, y);
    if (from == null) return;
    final r = fromDouble(reach);
    switch (editor.tool) {
      case EditorTool.select || EditorTool.outline:
        return;
      case EditorTool.freehand:
        final last = _stroke.last;
        if (math.sqrt((to - last).norm2.toDouble()) < reach * .12) return;
        _stroke.add(to);
        final all = _joined;
        _read = readInk(
          editor.committed,
          all,
          thickness: thickness.si,
          step: _coarse,
          reach: r,
          wallId: _anchor,
          chained: _ink.isNotEmpty,
        );
        editor.showDraft(_read?.points ?? const [], stroke: all);
      case EditorTool.room when _anchor != null:
        final p = editor.committed;
        final axis = draftOnWall(
          p,
          _anchor!,
          from,
          to,
          thickness: thickness.si,
          step: _coarse,
          reach: r,
        );
        _attempt(axis, (p) => _polygon(p, axis));
      case EditorTool.room:
        final d = draftRectangle(
          editor.committed,
          from,
          to,
          thickness: thickness.si,
          step: _coarse,
          reach: r,
        );
        if (!d.usable) {
          editor.showDraft(d.axis);
          return;
        }
        _attempt(d.axis, (p) => _polygon(p, d.axis));
      case EditorTool.partition:
        final p = editor.committed;
        final room =
            p.roomAt((from + to) * rat('1/2')) ??
            p.roomAt(from) ??
            p.roomAt(to);
        final cut = room == null
            ? null
            : draftPartition(
                p,
                room.id,
                from,
                to,
                thickness: thickness.si,
                step: step,
              );
        if (cut == null) {
          editor.showDraft([from, to]);
          return;
        }
        _attempt(
          [cut.$1, cut.$2],
          (p) => p.splitRoom(
            room!.id,
            cut.$1,
            cut.$2,
            newName: _nextName,
            thickness: thickness,
          ),
        );
      case EditorTool.opening:
        editor.preview((p) => _opening(p, to));
      case EditorTool.item:
        editor.preview((p) => _item(p, to));
    }
  }

  /// Mur choisi, s'il donne encore sur l'extérieur.
  String? get _anchor {
    final a = editor.anchor, p = editor.committed;
    return p.walls.containsKey(a) && p.roomsOf(a!).length == 1 ? a : null;
  }

  /// Le trait en cours, mis bout à bout avec les précédents.
  List<Pt> get _joined {
    if (_ink.isEmpty) return _stroke;
    double d(Pt a, Pt b) => math.sqrt((a - b).norm2.toDouble());
    final a = _ink.first, b = _ink.last;
    final s = _stroke.first, e = _stroke.last;
    final ways = [
      (d(b, s), () => [..._ink, ..._stroke]),
      (d(b, e), () => [..._ink, ..._stroke.reversed]),
      (d(a, e), () => [..._stroke, ..._ink]),
      (d(a, s), () => [..._stroke.reversed, ..._ink]),
    ]..sort((x, y) => x.$1.compareTo(y.$1));
    return ways.first.$2();
  }

  /// Fin d'un trait : pièce, cloison, ou mur qui attend la suite.
  Bi? _inkDone() {
    final read = _read, all = _joined, before = editor.committed;
    _read = null;
    if (read == null) {
      editor.setPoints(editor.points);
      return const Bi(
        'Trait trop court : dessinez un mur ou une pièce.',
        'Stroke too short: draw a wall or a room.',
      );
    }
    if (read.kind == InkKind.open) {
      _ink = all;
      editor.setPoints(read.points);
      return null;
    }
    final points = editor.points, anchored = _anchor != null;
    try {
      editor.apply(
        (p) => applyInk(
          p,
          read,
          name: _nextName,
          height: height,
          thickness: thickness,
        ),
      );
    } on EngineException catch (e) {
      editor.setPoints(points);
      return e.message;
    }
    onTick?.call();
    if (anchored) {
      _selectNew(before, editor.tool);
    } else {
      // On garde le crayon : la pièce suivante se dessine à la suite.
      _ink = const [];
      editor.setPoints(const []);
    }
    return null;
  }

  void _attempt(List<Pt> outline, Plan Function(Plan) change) {
    try {
      final next = change(editor.committed);
      editor.preview((_) => next);
    } on EngineException catch (e) {
      editor.showDraft(outline, because: e.message);
    }
  }

  Plan _polygon(Plan p, List<Pt> axis) => p.addPolygon(
    name: _nextName,
    axis: axis,
    height: height,
    thickness: thickness,
  );

  Plan _opening(Plan p, Pt at) {
    final w = nearestWall(p, at);
    if (w == null) {
      throw planError(
        'needs_wall',
        'Dessinez d’abord une pièce.',
        'Draw a room first.',
      );
    }
    return addOpeningAt(p, editor.style, w.wallId, w.s, step: step);
  }

  /// Un escalier fait partie de la structure dès sa pose; on peut l'en sortir.
  Plan _item(Plan p, Pt at) => p.addItem(
    builtIn(placeItem(p, newItem(editor.itemModel!, p), at, step: step)),
  );

  /// Termine le tracé. Renvoie l'erreur à afficher si rien n'a été ajouté.
  Bi? finish({required bool keep}) {
    final before = editor.committed, tool = editor.tool;
    if (tool == EditorTool.freehand) {
      _from = null;
      if (keep) return _inkDone();
      editor.setPoints(editor.points);
      return null;
    }
    final problem = editor.previewing ? null : editor.problem;
    _from = null;
    editor.endPreview(keep: keep);
    if (keep) _selectNew(before, tool);
    return keep ? problem : null;
  }

  /// Un toucher simple : pose une ouverture, un objet ou un sommet.
  Bi? tap(double x, double y, double reach) {
    if (editor.tool == EditorTool.outline) return _vertex(_pt(x, y), reach);
    if (editor.tool != EditorTool.opening && editor.tool != EditorTool.item) {
      return null;
    }
    begin(x, y);
    draw(x, y, reach);
    final problem = editor.problem;
    return finish(keep: true) ?? problem;
  }

  Bi? _vertex(Pt p, double reach) {
    final placed = editor.points;
    if (placed.length >= 3 &&
        math.sqrt((p - placed.first).norm2.toDouble()) < reach * 1.6) {
      return closeOutline();
    }
    final v = snapVertex(
      editor.committed,
      p,
      placed,
      step: _coarse,
      reach: fromDouble(reach),
    );
    if (!placed.contains(v)) editor.setPoints([...placed, v]);
    return null;
  }

  Bi? closeOutline() {
    final before = editor.committed, points = editor.points;
    try {
      editor.apply((p) => _polygon(p, points));
      _ink = const [];
      _selectNew(before, EditorTool.outline);
      return null;
    } on EngineException catch (e) {
      return e.message;
    }
  }

  /// Sélectionne ce qui vient d'apparaître. Pièces et cloisons rendent la
  /// main; portes et objets peuvent être posés en série.
  void _selectNew(Plan before, EditorTool tool) {
    final p = editor.committed;
    if (identical(p, before)) return;
    final room = p.rooms.keys.where((k) => !before.rooms.containsKey(k));
    final opening = p.openings.keys.where(
      (k) => !before.openings.containsKey(k),
    );
    final item = p.items.keys.where((k) => !before.items.containsKey(k));
    if (room.isNotEmpty) {
      editor
        ..use(EditorTool.select)
        ..select(Selection(room: room.last));
    } else if (opening.isNotEmpty) {
      editor
        ..use(EditorTool.select)
        ..select(openingSelection(p, opening.last));
    } else if (item.isNotEmpty) {
      editor
        ..use(EditorTool.select)
        ..select(Selection(item: item.last));
    }
  }

  static Selection openingSelection(Plan p, String id) {
    final wall = p.openings[id]!.wallId;
    return Selection(
      room: p.roomsOf(wall).firstOrNull?.id,
      wall: wall,
      opening: id,
    );
  }

  // ---- Modification directe

  Handle? _handle;
  V3 _grab = const V3(0, 0, 0);
  bool get dragging => _handle != null;
  Handle? get handle => _handle;
  V3 get grabbed => _grab;

  /// Petit signal tactile : élément saisi, pièce accolée.
  void Function()? onTick;

  static int _shared(Plan p) =>
      p.walls.values.where((w) => p.roomsOf(w.id).length > 1).length;

  void grab(Handle h, V3 at) {
    onTick?.call();
    _handle = h;
    _grab = at;
  }

  /// Déplace la poignée saisie vers [to]. [wallId] : mur sous le doigt en 3D.
  void drag(V3 to, {String? wallId}) {
    final h = _handle, s = editor.selection;
    if (h == null) return;
    final d = to - _grab, room = s.id == s.room && h.kind == HandleKind.body;
    final joined = room ? _shared(editor.plan) : 0;
    editor.preview((p) => _drag(p, h, s, to, d, wallId));
    if (room && _shared(editor.plan) > joined) onTick?.call();
  }

  void drop({required bool keep}) {
    final before = editor.committed, pulled = _handle?.kind;
    _handle = null;
    editor.endPreview(keep: keep);
    if (pulled == HandleKind.extend) {
      if (keep) _selectNew(before, EditorTool.select);
      return;
    }
    // Une ouverture peut avoir changé de mur.
    final o = editor.selection.opening;
    if (o != null && editor.committed.openings.containsKey(o)) {
      editor.select(openingSelection(editor.committed, o));
    }
  }

  Rational _snap(double v) => snapTo(fromDouble(v), step);

  Plan _pull(Plan p, String wallId, V3 d) {
    final w = p.walls[wallId]!, n = (p.end(w) - p.start(w)).unit.left;
    final along = d.x * n.x.toDouble() + d.y * n.y.toDouble();
    return p.moveWall(wallId, n * _snap(along));
  }

  Plan _drag(Plan p, Handle h, Selection s, V3 to, V3 d, String? wallId) {
    if (h.kind == HandleKind.node) {
      final delta = Pt(_snap(d.x), _snap(d.y));
      return p.moveNode(h.id!, p.nodes[h.id!]! + delta);
    }
    if (h.kind == HandleKind.side) return _pull(p, h.id!, d);
    if (h.kind == HandleKind.extend) {
      final n = outwardOf(p, h.id!);
      if (n == null) return p;
      final out = d.x * n.x.toDouble() + d.y * n.y.toDouble();
      final deep = snapTo(fromDouble(out), _coarse);
      if (deep < rat('3/10')) return p;
      return p.addAdjacent(
        wallId: h.id!,
        name: _nextName,
        depth: Quantity(deep, Dimension.linear),
        thickness: thickness,
      );
    }
    if (p.items[s.item] case final i?) return _dragItem(p, h.kind, i, to, d);
    if (p.openings[s.opening] case final o?) {
      return _dragOpening(p, h.kind, o, to, d, wallId);
    }
    if (h.kind == HandleKind.ceiling) {
      var next = p;
      for (final r in p.roomsOf(s.wall!)) {
        final z = maxR(rat('1/2'), _snap(r.ceilingHeight.toDouble() + d.z));
        next = next.updateRoom(
          r.id,
          ceilingHeight: Quantity(z, Dimension.linear),
        );
      }
      return next;
    }
    if (s.wall != null) return _pull(p, s.wall!, d);
    // Près d'une voisine, la pièce s'y accole et partage le mur.
    return slideRoom(p, s.room!, _pt(d.x, d.y), step: step, reach: rat('1/5'));
  }

  Plan _dragItem(Plan p, HandleKind k, Item i, V3 to, V3 d) {
    final f = ItemFrame(i);
    Item stretch(ItemEdge e, double dx, double dy) {
      final along = d.x * dx + d.y * dy;
      final size = e == ItemEdge.left || e == ItemEdge.right
          ? i.width
          : i.depth;
      return stretchItem(i, e, _snap(size.toDouble() + along));
    }

    switch (k) {
      case HandleKind.itemRight:
        return carryItem(p, stretch(ItemEdge.right, f.c, f.s));
      case HandleKind.itemLeft:
        return carryItem(p, stretch(ItemEdge.left, -f.c, -f.s));
      case HandleKind.itemBack:
        return carryItem(p, stretch(ItemEdge.back, -f.s, f.c));
      case HandleKind.itemFront:
        return carryItem(p, stretch(ItemEdge.front, f.s, -f.c));
      case HandleKind.itemTop:
        final h = maxR(step, _snap(i.height.toDouble() + d.z));
        return carryItem(p, i.copyWith(height: h));
      case HandleKind.itemTurn:
        // La poignée est devant l'objet : son angle est celui de la façade.
        final a = math.atan2(to.y - f.y, to.x - f.x) * 180 / math.pi + 90;
        return carryItem(
          p,
          rotateItem(i, rat((a / 15).round() * 15) - i.angle),
        );
      default:
        final target = _pt(f.x + d.x, f.y + d.y);
        var n = placeItem(p, i, target, step: step);
        if (itemType(i.type).mount == Mount.wall && d.z != 0) {
          final room = p.roomAt(n.at);
          final ceiling = room?.ceilingHeight ?? height.si;
          final top = maxR(Rational.zero, ceiling - i.height);
          final mid = (i.elevation + i.height / rat(2)).toDouble() + d.z;
          final aside = math.sqrt(d.x * d.x + d.y * d.y);
          // Le doigt a quitté le mur (plancher, coin de pièce), ou glisse de
          // côté : l'objet garde sa hauteur.
          final off =
              mid < 0 ||
              mid > ceiling.toDouble() ||
              (nearestFace(p, target)?.$2 ?? 0) > .4;
          final level = d.z.abs() < .25 && d.z.abs() < aside * .35;
          if (!off && !level) {
            final z = _snap(i.elevation.toDouble() + d.z);
            n = n.copyWith(elevation: maxR(Rational.zero, minR(top, z)));
          }
        }
        return carryItem(p, n);
    }
  }

  Plan _dragOpening(
    Plan p,
    HandleKind k,
    Opening o,
    V3 to,
    V3 d,
    String? wallId,
  ) {
    final w = p.walls[o.wallId]!, a = p.start(w);
    final u = (p.end(w) - a).unit;
    final along = d.x * u.x.toDouble() + d.y * u.y.toDouble();
    Rational moved(Rational v, double by) => _snap(v.toDouble() + by);
    switch (k) {
      case HandleKind.openingStart:
        return stretchOpening(p, o.id, start: o.end - moved(o.width, -along));
      case HandleKind.openingEnd:
        return stretchOpening(p, o.id, end: o.offset + moved(o.width, along));
      case HandleKind.openingTop:
        return stretchOpening(p, o.id, top: moved(o.top, d.z));
      case HandleKind.openingBottom:
        return stretchOpening(p, o.id, bottom: moved(o.sill, d.z));
      default:
        final at = _pt(to.x, to.y);
        final near = nearestWall(p, at);
        // Changer de mur demande de s'éloigner franchement du premier.
        final here =
            ((at - a).dot(u.left)).toDouble().abs() < .6 &&
            along.abs() < p.wallLength(w).toDouble();
        final other = wallId ?? (here ? o.wallId : near?.wallId);
        final still = along.abs() < .03;
        final next = still && (other == null || other == o.wallId)
            // Un geste vertical ne décale pas l'ouverture.
            ? p
            : other == null || other == o.wallId
            ? slideOpening(
                p,
                o.id,
                o.wallId,
                o.offset + o.width / rat(2) + fromDouble(along),
                step: step,
              )
            : slideOpening(
                p,
                o.id,
                other,
                (at - p.start(p.walls[other]!)).dot(
                  (p.end(p.walls[other]!) - p.start(p.walls[other]!)).unit,
                ),
                step: step,
              );
        if (o.kind != OpeningKind.window || d.z == 0) return next;
        final n = next.openings[o.id]!;
        final top = openingCeiling(next, n.wallId) - n.height;
        final z = maxR(Rational.zero, minR(top, moved(o.sill, d.z)));
        return next.updateOpening(n.copyWith(sill: z));
    }
  }

  // ---- Actions rapides

  /// Copie posée juste à côté de l'original.
  void duplicate(Item i) {
    final f = ItemFrame(i);
    editor.apply((p) {
      final copy = i.wallId == null
          ? i.copyWith(at: _pt(f.x + f.w * f.c, f.y + f.w * f.s))
          : placeItem(
              p,
              i.copyWith(id: ''),
              _pt(f.x + f.w * f.c, f.y + f.w * f.s),
              step: step,
            );
      return p.addItem(copy);
    });
    editor.select(Selection(item: editor.committed.items.keys.last));
  }
}
