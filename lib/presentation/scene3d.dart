import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/rendering.dart';

import 'plan_painter.dart';

/// Caméra en perspective : en orbite autour de [target], ou à hauteur d'yeux.
@immutable
class Camera3 {
  const Camera3({
    this.target = const V3(0, 0, 1),
    this.distance = 10,
    this.yaw = -.6,
    this.pitch = .85,
    this.walking = false,
  });

  /// Cadre [plan] dans la vue.
  factory Camera3.fit(
    Plan plan, {
    double yaw = -.6,
    double pitch = .85,
    double aspect = 1,
  }) {
    return Camera3.around(
      [(plan, 0, 1.8)],
      yaw: yaw,
      pitch: pitch,
      aspect: aspect,
    );
  }

  /// Cadre des plans posés entre deux hauteurs : (plan, bas, haut).
  factory Camera3.around(
    List<(Plan, double, double)> pile, {
    double yaw = -.6,
    double pitch = .85,
    double aspect = 1,
  }) {
    final nodes = [for (final (p, _, _) in pile) ...p.nodes.values];
    if (nodes.isEmpty) return Camera3(yaw: yaw, pitch: pitch);
    final xs = nodes.map((n) => n.x.toDouble());
    final ys = nodes.map((n) => n.y.toDouble());
    final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
    final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
    final z0 = pile.map((l) => l.$2).reduce(math.min);
    final z1 = pile.map((l) => l.$3).reduce(math.max);
    final radius = V3(x1 - x0, y1 - y0, math.max(2.4, z1 - z0)).length / 2;
    return Camera3(
      target: V3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
      distance:
          radius / math.sin(_fov / 2) / (aspect < 1 ? aspect : 1 / aspect),
      yaw: yaw,
      pitch: pitch,
    );
  }

  static const _fov = .72;
  static const eyeHeight = 1.6;

  final V3 target;
  final double distance, yaw, pitch;
  final bool walking;

  V3 get toEye {
    final cp = math.cos(pitch);
    return V3(math.sin(yaw) * cp, -math.cos(yaw) * cp, math.sin(pitch));
  }

  V3 get right => V3(math.cos(yaw), math.sin(yaw), 0);
  V3 get up {
    final sp = math.sin(pitch);
    return V3(-math.sin(yaw) * sp, math.cos(yaw) * sp, math.cos(pitch));
  }

  V3 get eye => walking ? target : target + toEye * distance;

  /// Vue intermédiaire; l'angle prend le chemin le plus court.
  static Camera3 lerp(Camera3 a, Camera3 b, double t) {
    var turn = (b.yaw - a.yaw) % (2 * math.pi);
    if (turn > math.pi) turn -= 2 * math.pi;
    return Camera3(
      target: a.target + (b.target - a.target) * t,
      distance: a.distance + (b.distance - a.distance) * t,
      yaw: a.yaw + turn * t,
      pitch: a.pitch + (b.pitch - a.pitch) * t,
      walking: b.walking,
    );
  }

  Camera3 copyWith({
    V3? target,
    double? distance,
    double? yaw,
    double? pitch,
    bool? walking,
  }) => Camera3(
    target: target ?? this.target,
    distance: distance ?? this.distance,
    yaw: yaw ?? this.yaw,
    pitch: pitch ?? this.pitch,
    walking: walking ?? this.walking,
  );

  /// La scène suit le doigt : en orbite, la face proche va dans le sens du
  /// geste, donc l'œil tourne à l'opposé; en visite, le regard aussi.
  Camera3 orbit(Offset d) => copyWith(
    yaw: walking ? yaw + d.dx * .005 : yaw - d.dx * .01,
    pitch: walking
        ? (pitch - d.dy * .005).clamp(-.9, .9)
        : (pitch + d.dy * .01).clamp(.06, math.pi / 2 - .001),
  );

  Camera3 zoom(double k) =>
      walking ? this : copyWith(distance: (distance / k).clamp(1.2, 200));

  /// Déplacement au sol, en pixels à l'écran.
  Camera3 pan(Offset d, Size size) {
    final k = (walking ? 4 : distance) / focal(size);
    final ahead = V3(-math.sin(yaw), math.cos(yaw), 0);
    return copyWith(
      target:
          target +
          right * (-d.dx * k) +
          ahead * (d.dy * k / math.max(.35, walking ? 1 : math.sin(pitch))),
    );
  }

  /// Un pas en visite : avance de [m] mètres dans la direction du regard.
  Camera3 step(double m) =>
      copyWith(target: target + V3(-math.sin(yaw), math.cos(yaw), 0) * m);

  double focal(Size s) =>
      math.max(s.width, s.height) / 2 / math.tan((walking ? 1.55 : _fov) / 2);

  /// Position à l'écran, ou `null` derrière l'œil.
  Offset? project(V3 p, Size size) {
    final q = p - eye, depth = -q.dot(toEye);
    if (depth < near) return null;
    final f = focal(size) / depth;
    return Offset(
      size.width / 2 + q.dot(right) * f,
      size.height / 2 - q.dot(up) * f,
    );
  }

  static const near = .05;

  /// Direction (non unitaire) du rayon passant par le pixel [at].
  V3 ray(Offset at, Size size) {
    final f = focal(size);
    return right * ((at.dx - size.width / 2) / f) +
        up * ((size.height / 2 - at.dy) / f) -
        toEye;
  }

  /// Rencontre du rayon avec le plan passant par [origin], de normale [n].
  V3? onPlane(Offset at, Size size, V3 origin, V3 n) {
    final d = ray(at, size), k = d.dot(n);
    if (k.abs() < 1e-6) return null;
    final t = (origin - eye).dot(n) / k;
    return t < near ? null : eye + d * t;
  }

  @override
  bool operator ==(Object other) =>
      other is Camera3 &&
      other.target.x == target.x &&
      other.target.y == target.y &&
      other.target.z == target.z &&
      other.distance == distance &&
      other.yaw == yaw &&
      other.pitch == pitch &&
      other.walking == walking;
  @override
  int get hashCode =>
      Object.hash(target.x, target.y, target.z, distance, yaw, pitch, walking);
}

/// Un pas de visite. On traverse un mur seulement par une ouverture au sol; de
/// biais, on glisse le long. Une pièce sans porte ne retient personne.
Camera3 walkStep(Plan plan, Camera3 c, double metres) {
  final n = _wallStep(plan, c, metres), a = c.target, d = n.target - a;
  final l = d.length;
  if (l < 1e-9) return n;
  // Un meuble à hauteur d'yeux arrête aussi, sauf si l'on s'y trouve déjà.
  final q = a + d * ((l + .15) / l);
  for (final i in plan.items.values) {
    if (!atEyes(i)) continue;
    final f = ItemFrame(i);
    if (f.contains(q.x, q.y) && !f.contains(a.x, a.y)) return c;
  }
  return n;
}

/// Vrai si [i] occupe la hauteur des yeux d'un visiteur.
bool atEyes(Item i) {
  if (isStairs(i.type)) return false;
  final low = i.elevation.toDouble(), high = low + i.height.toDouble();
  return low < Camera3.eyeHeight + .15 && high > Camera3.eyeHeight - .25;
}

Camera3 _wallStep(Plan plan, Camera3 c, double metres) {
  final next = c.step(metres), a = c.target;
  final room = plan.roomAt(Pt(fromDouble(a.x), fromDouble(a.y)));
  bool door(Opening o) => o.sill == Rational.zero;
  if (room == null ||
      !plan.wallsOf(room).any((w) => plan.openingsOf(w.id).any(door))) {
    return next;
  }
  bool free(V3 b) {
    // Garde une petite distance avec le mur.
    final d = b - a, l = d.length;
    if (l < 1e-9) return true;
    final q = b + d * (.2 / l);
    for (final w in plan.walls.values) {
      final p = plan.start(w), u = (plan.end(w) - p).unit;
      final ux = u.x.toDouble(), uy = u.y.toDouble();
      (double, double) local(V3 v) {
        final x = v.x - p.x.toDouble(), y = v.y - p.y.toDouble();
        return (x * ux + y * uy, x * -uy + y * ux);
      }

      final (s0, t0) = local(a);
      final (s1, t1) = local(q);
      if ((t0 > 0) == (t1 > 0)) continue;
      final s = s0 + (s1 - s0) * t0 / (t0 - t1);
      if (s < 0 || s > plan.wallLength(w).toDouble()) continue;
      if (!plan
          .openingsOf(w.id)
          .any(
            (o) => door(o) && s > o.offset.toDouble() && s < o.end.toDouble(),
          )) {
        return false;
      }
    }
    return true;
  }

  for (final b in [
    next.target,
    V3(next.target.x, a.y, a.z),
    V3(a.x, next.target.y, a.z),
  ]) {
    if (free(b)) return c.copyWith(target: b);
  }
  return c;
}

/// Scène triable. Un élément déplacé est inséré à la volée : l'arbre de tri
/// n'est reconstruit que lorsque les changements s'accumulent.
class Scene3 {
  Scene3._(
    this.plan,
    this._groups,
    this.structure, [
    this.holes = const [],
    this.top,
    this.depth = .3,
  ]) : _tree = BspTree(_groups.values.expand((g) => g)),
       _base = _groups,
       extra = const [],
       below = BspTree(depth > 0 ? wellFaces(holes, depth) : const []);

  Scene3._moved(
    this.plan,
    this._groups,
    this._tree,
    this._base,
    this.extra,
    this.holes,
    this.top,
    this.depth,
  ) : structure = null,
      below = BspTree(depth > 0 ? wellFaces(holes, depth) : const []);

  Scene3.structure(this.plan, StructureModel m)
    : structure = m,
      _groups = {'': m.faces},
      _base = const {},
      holes = const [],
      top = null,
      depth = .3,
      extra = const [],
      _tree = BspTree(m.faces.where((f) => !_under(f))),
      below = BspTree(m.faces.where(_under));

  static bool _under(Face3 f) => f.points.every((p) => p.z <= .001);

  /// Vue finition de [plan]; réutilise [previous] pour ce qui n'a pas bougé.
  ///
  /// [more] : faces fixes ajoutées, par exemple le bandeau d'un plancher.
  /// [top] : plancher suivant, où s'arrêtent les objets. [depth] : épaisseur
  /// du plancher dans les trémies.
  factory Scene3.finish(
    Plan plan, [
    Scene3? previous,
    List<List<(double, double)>> holes = const [],
    List<Face3> more = const [],
    double? top,
    double depth = .3,
  ]) {
    final old = previous?.structure == null ? previous : null;
    final groups = <String, List<Face3>>{if (more.isNotEmpty) '+': more};
    for (final w in plan.walls.values) {
      final g = wallMesh(plan, w).toList();
      final o = old?._groups[w.id];
      groups[w.id] = o != null && _same(o, g) ? o : g;
    }
    for (final i in plan.items.values) {
      final o = old?._groups[i.id];
      groups[i.id] =
          o != null && identical(old!.plan.items[i.id], i) && old.top == top
          ? o
          : _lower(itemMesh(i), top).toList();
    }
    if (old == null) return Scene3._(plan, groups, null, holes, top, depth);
    final base = old._base;
    final moved = [
      for (final e in groups.entries)
        if (!identical(base[e.key], e.value)) e.key,
    ];
    final gone = base.keys.where((k) => !groups.containsKey(k));
    final stale = {...moved, ...gone}.where(base.containsKey).toSet();
    final count = moved.fold(0, (n, k) => n + groups[k]!.length);
    if (count > 1200) return Scene3._(plan, groups, null, holes, top, depth);
    final kept = stale.isEmpty
        ? base
        : {
            for (final e in base.entries)
              if (!stale.contains(e.key)) e.key: e.value,
          };
    return Scene3._moved(
      plan,
      groups,
      stale.isEmpty ? old._tree : BspTree(kept.values.expand((g) => g)),
      kept,
      [for (final k in moved) ...groups[k]!],
      holes,
      top,
      depth,
    );
  }

  /// Ce qui reste sous [top]; le reste se peint avec l'étage du dessus.
  static Iterable<Face3> _lower(Iterable<Face3> faces, double? top) sync* {
    for (final f in faces) {
      if (top == null || f.points.every((v) => v.z <= top + 1e-6)) {
        yield f;
        continue;
      }
      final p = betweenHeights(f.points, double.negativeInfinity, top);
      if (p.length > 2) yield f.withPoints(p);
    }
  }

  static bool _same(List<Face3> a, List<Face3> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final p = a[i], q = b[i];
      if (p.color != q.color || p.ref != q.ref) return false;
      for (var k = 0; k < p.points.length; k++) {
        final u = p.points[k], v = q.points[k];
        if (u.x != v.x || u.y != v.y || u.z != v.z) return false;
      }
    }
    return true;
  }

  final Plan plan;
  final StructureModel? structure;
  final Map<String, List<Face3>> _groups, _base;
  final BspTree _tree, below;
  final List<Face3> extra;
  final List<List<(double, double)>> holes;
  final double? top;
  final double depth;

  Iterable<Face3> get faces => _groups.values.expand((g) => g);

  late final List<Face3> floors = floorFaces(plan, holes: holes).toList();

  /// Plafonds, vus en visite; ouverts là où un escalier monte.
  late List<Face3> ceilings = floorFaces(plan).toList();

  /// Murs extérieurs situés entre l'œil et l'intérieur.
  Set<String> cutWalls(V3 eye) {
    final out = <String>{};
    for (final r in plan.rooms.values) {
      final ws = plan.wallsOf(r);
      for (var i = 0; i < ws.length; i++) {
        if (plan.roomsOf(ws[i].id).length > 1) continue;
        final p = plan.nodes[r.nodeIds[i]]!;
        final q = plan.nodes[r.nodeIds[(i + 1) % r.nodeIds.length]]!;
        final dx = (q.x - p.x).toDouble(), dy = (q.y - p.y).toDouble();
        final ex = eye.x - p.x.toDouble(), ey = eye.y - p.y.toDouble();
        // Intérieur à gauche de p→q : l'œil à droite voit la face extérieure.
        if (dx * ey - dy * ex < 0) out.add(ws[i].id);
      }
    }
    return out;
  }

  /// [open] : portes et fenêtres ouvertes de ce niveau, de 0 à 1. Leurs
  /// vantaux sont retirés de l'arbre et remis à leur place du moment.
  List<Face3> ordered(
    V3 eye,
    bool Function(Face3) visible, [
    Map<String, double> open = const {},
  ]) => open.isEmpty
      ? _tree.fromEye(eye, visible: visible, extra: extra)
      : _tree.fromEye(
          eye,
          visible: (f) => _settled(f, open) && visible(f),
          extra: [...extra, ..._swung(open)],
        );

  /// Un vantail déplacé ne porte plus de rang : il n'est pas retiré.
  static bool _settled(Face3 f, Map<String, double> open) =>
      f.leaf == null || !open.containsKey(f.ref);

  Map<String, double> _open = const {};
  List<Face3> _leaves = const [];
  List<Face3> _swung(Map<String, double> open) {
    if (identical(open, _open)) return _leaves;
    _open = open;
    return _leaves = [
      for (final id in open.keys)
        if (plan.openings[id] case final o?)
          for (final f in swung(plan, _groups[o.wallId] ?? const [], {
            id: open[id]!,
          }))
            f.fixed,
    ];
  }

  /// Face la plus proche sur un rayon.
  (Face3, V3)? pick(
    V3 eye,
    V3 dir,
    bool Function(Face3) visible, [
    bool Function(Face3)? among,
    Map<String, double> open = const {},
  ]) {
    (Face3, V3)? best;
    var nearest = double.infinity;
    final all = open.isEmpty
        ? faces
        : faces.where((f) => _settled(f, open)).followedBy(_swung(open));
    for (final f in all) {
      if (!visible(f) || (among != null && !among(f))) continue;
      final n = f.normal, d = n.dot(dir);
      if (d >= -1e-12) continue;
      final t = n.dot(f.points.first - eye) / d;
      if (t < Camera3.near || t >= nearest) continue;
      final q = eye + dir * t;
      var inside = true;
      for (var i = 0; i < f.points.length && inside; i++) {
        final a = f.points[i], b = f.points[(i + 1) % f.points.length];
        inside = (b - a).cross(q - a).dot(n) >= -1e-9;
      }
      if (inside) (best, nearest) = ((f, q), t);
    }
    return best;
  }
}

/// Couleurs franches autour des ouvertures (linteau vert, poteau d'appui jaune,
/// montant pleine hauteur rouge, petit montant violet), bois pour le reste.
const memberColors = <MemberKind, Color>{
  MemberKind.header: Color(0xFF3BE320),
  MemberKind.jack: Color(0xFFFFEB2E),
  MemberKind.king: Color(0xFFE8132F),
  MemberKind.cripple: Color(0xFF6A12B0),
  MemberKind.sill: Color(0xFFFF8A1F),
  MemberKind.spacer: Color(0xFF9DEB8C),
  MemberKind.stud: Color(0xFFEBCB94),
  MemberKind.extra: Color(0xFF17A8A0),
  MemberKind.topPlate: Color(0xFFB9854A),
  MemberKind.bottomPlate: Color(0xFF8F6236),
  MemberKind.blocking: Color(0xFFF08DB4),
  MemberKind.joist: Color(0xFFE0BE86),
  MemberKind.rimJoist: Color(0xFFA5743C),
  MemberKind.trimmer: Color(0xFF2F7FE0),
  MemberKind.bridging: Color(0xFFF2A7C3),
  MemberKind.stringer: Color(0xFFE8562A),
  MemberKind.tread: Color(0xFFF2D27A),
  MemberKind.riser: Color(0xFF58B8D8),
  MemberKind.stairHanger: Color(0xFF7A4FC4),
  MemberKind.landingJoist: Color(0xFF2FA866),
  MemberKind.landingPost: Color(0xFFD13B7A),
  MemberKind.landingDeck: Color(0xFFC79A5E),
  MemberKind.subfloor: Color(0xFF9A7446),
  MemberKind.rafter: Color(0xFFDDB677),
  MemberKind.ridge: Color(0xFFC2452D),
  MemberKind.fascia: Color(0xFF7D93A8),
  MemberKind.nail: Color(0xFF23272B),
  MemberKind.anchor: Color(0xFF5C6873),
  MemberKind.deviceBox: Color(0xFF2F6FB3),
  MemberKind.cable: Color(0xFFF2C230),
  MemberKind.pipeCold: Color(0xFF2E86D1),
  MemberKind.pipeHot: Color(0xFFD1412E),
  MemberKind.drain: Color(0xFF6B7177),
  MemberKind.duct: Color(0xFFE08A5A),
  MemberKind.ductReturn: Color(0xFF7FA8C9),
  MemberKind.exhaust: Color(0xFFB9C0C6),
  MemberKind.refrigerant: Color(0xFF3FA79A),
  MemberKind.hydronic: Color(0xFFB03A6B),
  MemberKind.trussChord: Color(0xFFE3B86E),
  MemberKind.trussTie: Color(0xFFCB9550),
  MemberKind.trussWeb: Color(0xFF4FA3A0),
  // Le béton laisse voir son armature.
  MemberKind.excavation: Color(0x66A98B68),
  MemberKind.footing: Color(0xB08E959B),
  MemberKind.foundationWall: Color(0xA0B4B9BD),
  MemberKind.pier: Color(0xB0B4B9BD),
  MemberKind.screwPile: Color(0xFF6E767D),
  MemberKind.concreteSlab: Color(0xA0C9CDD0),
  MemberKind.rebar: Color(0xFFB2431F),
  MemberKind.gravel: Color(0xFF8D8A84),
  MemberKind.rigidFoam: Color(0xFFE59AAE),
  MemberKind.drainTile: Color(0xFF2B2E33),
  MemberKind.blanket: Color(0x703F86C9),
};

class Scene3Painter extends CustomPainter {
  Scene3Painter({
    required this.scene,
    required this.camera,
    required this.selected,
    required this.accent,
    required this.dark,
    required this.cut,
    this.kinds,
    this.overlay,
    this.open = const {},
    this.backdrop = true,
    super.repaint,
  });
  final Scene3 scene;
  final Camera3 camera;

  /// Identifiants mis en évidence.
  final Set<String> selected;
  final Color accent;
  final bool dark, cut;

  /// Pièces de bois affichées; `null` = toutes.
  final Set<MemberKind>? kinds;

  /// Portes et fenêtres ouvertes, de 0 à 1.
  final Map<String, double> open;

  /// Faux pour une tranche de maison posée sur une autre.
  final bool backdrop;

  /// Poignées et tracés dessinés par-dessus.
  final void Function(Canvas canvas, Size size)? overlay;

  static bool Function(Face3) visibility(
    Scene3 s,
    Camera3 c, {
    required bool cut,
    Set<MemberKind>? kinds,
  }) {
    final hidden = cut && !c.walking ? s.cutWalls(c.eye) : const <String>{};
    return (f) =>
        !hidden.contains(f.host) &&
        (kinds == null || f.member == null || kinds.contains(f.member));
  }

  static const _light = V3(.36, -.48, .8);

  Color _base(Face3 f) => f.color != null
      ? Color(f.color!)
      : f.kind == FaceKind.wallEdge
      ? const Color(0xFF3C4B5A)
      : memberColors[f.member] ?? const Color(0xFFE9EDF1);

  Color _shade(Face3 f) {
    final n = f.normal, k = n.length;
    final light = k == 0 ? 0.0 : n.dot(_light) / k;
    final base = _base(f);
    // Vu de l'intérieur, un plafond blanc reste clair.
    final v = camera.walking && k > 0 && n.z < -.99 * k
        ? .96
        : light >= 0
        ? .74 + .26 * light
        : .74 + .16 * light;
    var c = Color.lerp(Colors3.shadow, base, v)!.withValues(alpha: base.a);
    if (f.ref != null && selected.contains(f.ref)) {
      c = Color.lerp(c, accent, .5)!.withValues(alpha: math.max(.7, base.a));
    }
    return c;
  }

  /// Partie de [p] devant l'œil, projetée.
  List<Offset> _clip(List<V3> p, V3 eye, V3 back, Size size) {
    double depth(V3 v) => -(v - eye).dot(back) - Camera3.near * 1.01;
    var all = true;
    for (final v in p) {
      if (depth(v) < 0) all = false;
    }
    final out = <V3>[];
    if (all) {
      out.addAll(p);
    } else {
      for (var i = 0; i < p.length; i++) {
        final a = p[i], b = p[(i + 1) % p.length];
        final da = depth(a), db = depth(b);
        if (da >= 0) out.add(a);
        if ((da >= 0) != (db >= 0)) out.add(a + (b - a) * (da / (da - db)));
      }
    }
    return [for (final v in out) ?camera.project(v, size)];
  }

  /// Agrandit une face d'un tiers de point : le tri coupe les murs en morceaux
  /// et de petits trous apparaîtraient aux joints.
  static List<Offset> _spread(List<Offset> p) {
    var c = Offset.zero;
    for (final o in p) {
      c += o;
    }
    c = c / p.length.toDouble();
    return [
      for (final o in p)
        if ((o - c).distance case final d when d > .01)
          o + (o - c) * (.35 / d)
        else
          o,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.clipRect(area);
    if (backdrop) _backdrop(canvas, size);
    final eye = camera.eye, back = camera.toEye;
    final visible = visibility(scene, camera, cut: cut, kinds: kinds);
    List<Offset> clip(List<V3> p) => _clip(p, eye, back, size);
    void solids(List<Face3> faces) {
      final positions = <double>[], colors = <int>[];
      for (final f in faces) {
        var p = clip(f.points);
        if (p.length < 3) continue;
        final color = _shade(f).toARGB32();
        if (color >>> 24 == 0xFF) p = _spread(p);
        for (var k = 1; k < p.length - 1; k++) {
          for (final o in [p[0], p[k], p[k + 1]]) {
            positions
              ..add(o.dx)
              ..add(o.dy);
            colors.add(color);
          }
        }
        if (f.finish != null) _trace(f, eye, size, clip, positions, colors);
      }
      if (positions.isEmpty) return;
      canvas.drawVertices(
        ui.Vertices.raw(
          ui.VertexMode.triangles,
          Float32List.fromList(positions),
          colors: Int32List.fromList(colors),
        ),
        BlendMode.dst,
        Paint(),
      );
    }

    final framing = scene.structure != null;
    solids(scene.below.fromEye(eye, visible: visible));
    for (final f in eye.z > 0 ? scene.floors : const <Face3>[]) {
      final p = clip(f.points);
      if (p.length < 3) continue;
      final path = Path()..addPolygon(p, true);
      final base = selected.contains(f.ref)
          ? Color.lerp(Color(f.color!), accent, .4)!
          : Color(f.color!);
      if (framing) {
        canvas.drawPath(path, Paint()..color = base.withValues(alpha: .28));
        continue;
      }
      canvas
        ..drawPath(path, Paint()..color = base)
        ..save()
        ..clipPath(path);
      _joints(canvas, f, clip);
      _shadows(canvas, f, clip);
      canvas.restore();
    }
    if (camera.walking && !framing) _ceilings(canvas, clip);
    solids(scene.ordered(eye, visible, open));
    overlay?.call(canvas, size);
  }

  /// Joints du revêtement : déclin, planches, briques, bardeaux, nervures. Ils
  /// suivent la même trame partout, même sur une face découpée par le tri.
  void _trace(
    Face3 f,
    V3 eye,
    Size size,
    List<Offset> Function(List<V3>) clip,
    List<double> positions,
    List<int> colors,
  ) {
    final s = f.finish!;
    if (s.texture == Texture.plain) return;
    final raw = f.normal, n = raw * (1 / raw.length);
    if (n.z.abs() > .999) return;
    var u = const V3(0, 0, 1).cross(n);
    u = u * (1 / u.length);
    final v = n.cross(u);
    var a0 = double.infinity, a1 = -double.infinity, b0 = a0, b1 = a1;
    var near = double.infinity;
    for (final p in f.points) {
      final a = p.dot(u), b = p.dot(v);
      a0 = math.min(a0, a);
      a1 = math.max(a1, a);
      b0 = math.min(b0, b);
      b1 = math.max(b1, b);
      near = math.min(near, (p - eye).length);
    }
    // Écartement à l'écran, le même pour toute la maison; trop serrés, les
    // joints ne feraient que du bruit : on en saute.
    final far = camera.walking ? near : camera.distance;
    final facing = camera.walking
        ? (n.dot(f.points.first - eye) / near).abs()
        : n.dot(camera.toEye).abs();
    var step = s.pitch;
    var gap =
        step * camera.focal(size) / math.max(.5, far) * math.max(.12, facing);
    if (gap < .4) return;
    while (gap < 5) {
      gap *= 2;
      step *= 2;
    }
    final d = f.points.first.dot(n);
    final color = const Color(0xFF14181C)
        .withValues(alpha: (.1 + .012 * gap).clamp(0, .26))
        .toARGB32();
    V3 at(double a, double b) => u * a + v * b + n * d;
    void line(V3 p, V3 q) {
      // Segment coupé par le polygone convexe de la face.
      var t0 = 0.0, t1 = 1.0;
      final e = q - p;
      for (var i = 0; i < f.points.length; i++) {
        final a = f.points[i], b = f.points[(i + 1) % f.points.length];
        final m = n.cross(b - a), k = m.dot(e), h = m.dot(p - a);
        if (k.abs() < 1e-12) {
          if (h < 0) return;
          continue;
        }
        final t = -h / k;
        k > 0 ? t0 = math.max(t0, t) : t1 = math.min(t1, t);
      }
      if (t1 - t0 < 1e-6) return;
      final o = clip([p + e * t0, p + e * t1]);
      if (o.length < 2) return;
      final w = o[1] - o[0], l = w.distance;
      if (l < .5) return;
      final h = Offset(-w.dy, w.dx) / l * .55;
      for (final c in [
        o[0] - h, o[0] + h, o[1] + h, //
        o[0] - h, o[1] + h, o[1] - h,
      ]) {
        positions
          ..add(c.dx)
          ..add(c.dy);
        colors.add(color);
      }
    }

    if (s.texture == Texture.boards || s.texture == Texture.seams) {
      for (var k = (a0 / step).ceil(); k * step < a1; k++) {
        line(at(k * step, b0), at(k * step, b1));
      }
      return;
    }
    final staggered = s.texture != Texture.laps && gap > 7;
    final wide = step * (s.texture == Texture.shingles ? 2 : 2.6);
    for (var k = (b0 / step).floor(); k * step < b1; k++) {
      final b = k * step;
      if (b > b0) line(at(a0, b), at(a1, b));
      if (!staggered) continue;
      final shift = k.isEven ? 0.0 : wide / 2;
      for (var j = ((a0 - shift) / wide).ceil(); j * wide + shift < a1; j++) {
        final a = j * wide + shift;
        line(at(a, math.max(b, b0)), at(a, math.min(b + step, b1)));
      }
    }
  }

  void _backdrop(Canvas canvas, Size size) {
    final colors = dark
        ? const [Color(0xFF1B2733), Color(0xFF2B3A48)]
        : const [Color(0xFFDDE8F0), Color(0xFFF5F6F3)];
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          colors,
        ),
    );
    // Trame au sol, tous les mètres, estompée au loin.
    if (camera.walking) return;
    final c = camera.target, r = math.min(40.0, camera.distance * 1.4);
    final paint = Paint()
      ..color = (dark ? const Color(0xFFFFFFFF) : const Color(0xFF16283B))
          .withValues(alpha: .07)
      ..strokeWidth = 1;
    final x0 = (c.x - r).floorToDouble(), y0 = (c.y - r).floorToDouble();
    final step = r > 20 ? 2.0 : 1.0;
    for (var k = 0.0; k <= 2 * r; k += step) {
      for (final (a, b) in [
        (V3(x0 + k, y0, 0), V3(x0 + k, y0 + 2 * r, 0)),
        (V3(x0, y0 + k, 0), V3(x0 + 2 * r, y0 + k, 0)),
      ]) {
        final p = _clip([a, b], camera.eye, camera.toEye, size);
        if (p.length > 1) canvas.drawLine(p[0], p[1], paint);
      }
    }
  }

  void _joints(
    Canvas canvas,
    Face3 floor,
    List<Offset> Function(List<V3>) clip,
  ) {
    final finish =
        floorFinishes[scene.plan.rooms[floor.ref]?.floor] ??
        floorFinishes[defaultFloor]!;
    final paint = Paint()
      ..color = const Color(0xFF2A2016).withValues(alpha: .16)
      ..strokeWidth = 1;
    final outline = [for (final p in floor.points) Offset(p.x, p.y)];
    for (final (a, b) in floorLines(finish.pattern, outline)) {
      final p = clip([V3(a.dx, a.dy, 0), V3(b.dx, b.dy, 0)]);
      if (p.length > 1) canvas.drawLine(p[0], p[1], paint);
    }
  }

  /// Ombre douce sous les objets posés, et au pied des murs.
  void _shadows(
    Canvas canvas,
    Face3 floor,
    List<Offset> Function(List<V3>) clip,
  ) {
    final soft = Paint()
      ..color = const Color(0x40101820)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (final i in scene.plan.items.values) {
      if (i.elevation.toDouble() > .5 || i.height.toDouble() < .05) continue;
      final p = clip([
        for (final (x, y) in ItemFrame(i).corners) V3(x + .05, y + .05, 0),
      ]);
      if (p.length > 2) canvas.drawPath(Path()..addPolygon(p, true), soft);
    }
    // Le long des murs seulement : un plancher percé est en morceaux.
    final room = scene.plan.rooms[floor.ref];
    final edge = clip([
      if (room == null)
        ...floor.points
      else
        for (final p in scene.plan.interior(room).points)
          V3(p.x.toDouble(), p.y.toDouble(), 0),
    ]);
    canvas.drawPath(
      Path()..addPolygon(edge, true),
      Paint()
        ..color = const Color(0x30101820)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
  }

  void _ceilings(Canvas canvas, List<Offset> Function(List<V3>) clip) {
    for (final f in scene.ceilings) {
      final z = scene.plan.rooms[f.ref]!.ceilingHeight.toDouble();
      final p = clip([for (final v in f.points) V3(v.x, v.y, z)]);
      if (p.length < 3) continue;
      canvas.drawPath(
        Path()..addPolygon(p, true),
        Paint()..color = const Color(0xFFF7F7F5),
      );
    }
  }

  @override
  bool shouldRepaint(Scene3Painter o) => true;
}

abstract final class Colors3 {
  static const shadow = Color(0xFF26303A);
}
