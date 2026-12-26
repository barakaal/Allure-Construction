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
    if (plan.nodes.isEmpty) return Camera3(yaw: yaw, pitch: pitch);
    final xs = plan.nodes.values.map((n) => n.x.toDouble());
    final ys = plan.nodes.values.map((n) => n.y.toDouble());
    final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
    final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
    final radius = V3(x1 - x0, y1 - y0, 2.4).length / 2;
    return Camera3(
      target: V3((x0 + x1) / 2, (y0 + y1) / 2, .9),
      distance:
          radius /
          math.sin(_fov / 2) /
          (aspect < 1 ? aspect : 1 / aspect) *
          .92,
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

  Camera3 orbit(Offset d) => copyWith(
    yaw: yaw + d.dx * (walking ? .005 : .01),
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
  Scene3._(this.plan, this._groups, this.structure, [this.holes = const []])
    : _tree = BspTree(_groups.values.expand((g) => g)),
      _base = _groups,
      extra = const [],
      below = BspTree(wellFaces(holes, .3));

  Scene3._moved(
    this.plan,
    this._groups,
    this._tree,
    this._base,
    this.extra,
    this.holes,
  ) : structure = null,
      below = BspTree(wellFaces(holes, .3));

  Scene3.structure(this.plan, StructureModel m)
    : structure = m,
      _groups = {'': m.faces},
      _base = const {},
      holes = const [],
      extra = const [],
      _tree = BspTree(m.faces.where((f) => !_under(f))),
      below = BspTree(m.faces.where(_under));

  static bool _under(Face3 f) => f.points.every((p) => p.z <= .001);

  /// Vue finition de [plan]; réutilise [previous] pour ce qui n'a pas bougé.
  ///
  /// [more] : faces fixes ajoutées, par exemple le bandeau d'un plancher.
  factory Scene3.finish(
    Plan plan, [
    Scene3? previous,
    List<List<(double, double)>> holes = const [],
    List<Face3> more = const [],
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
      groups[i.id] = o != null && identical(old!.plan.items[i.id], i)
          ? o
          : itemMesh(i).toList();
    }
    if (old == null) return Scene3._(plan, groups, null, holes);
    final base = old._base;
    final moved = [
      for (final e in groups.entries)
        if (!identical(base[e.key], e.value)) e.key,
    ];
    final gone = base.keys.where((k) => !groups.containsKey(k));
    final stale = {...moved, ...gone}.where(base.containsKey).toSet();
    final count = moved.fold(0, (n, k) => n + groups[k]!.length);
    if (count > 1200) return Scene3._(plan, groups, null, holes);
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
    );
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

  Iterable<Face3> get faces => _groups.values.expand((g) => g);

  late final List<Face3> floors = floorFaces(plan, holes: holes).toList();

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

  List<Face3> ordered(V3 eye, bool Function(Face3) visible) =>
      _tree.fromEye(eye, visible: visible, extra: extra);

  /// Face la plus proche sur un rayon.
  (Face3, V3)? pick(
    V3 eye,
    V3 dir,
    bool Function(Face3) visible, [
    bool Function(Face3)? among,
  ]) {
    (Face3, V3)? best;
    var nearest = double.infinity;
    for (final f in faces) {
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

const memberColors = <MemberKind, Color>{
  MemberKind.stud: Color(0xFFE9C78E),
  MemberKind.king: Color(0xFFD59B4E),
  MemberKind.jack: Color(0xFFC07F3A),
  MemberKind.cripple: Color(0xFFF3DDB2),
  MemberKind.extra: Color(0xFF9FB48A),
  MemberKind.bottomPlate: Color(0xFFC9A05F),
  MemberKind.topPlate: Color(0xFFBF9150),
  MemberKind.header: Color(0xFFE0702E),
  MemberKind.sill: Color(0xFFCB8A5E),
  MemberKind.blocking: Color(0xFFB7A98C),
  MemberKind.joist: Color(0xFFDDBB82),
  MemberKind.rimJoist: Color(0xFFB98B4C),
  MemberKind.nail: Color(0xFF2B2F33),
  MemberKind.strap: Color(0xFF8C99A5),
  MemberKind.hanger: Color(0xFF7E8C99),
  MemberKind.anchor: Color(0xFF5C6873),
  MemberKind.deviceBox: Color(0xFF2F6FB3),
  MemberKind.cable: Color(0xFFF2C230),
  MemberKind.pipeCold: Color(0xFF2E86D1),
  MemberKind.pipeHot: Color(0xFFD1412E),
  MemberKind.drain: Color(0xFF6B7177),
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
    final v = light >= 0 ? .74 + .26 * light : .74 + .16 * light;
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

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.clipRect(area);
    _backdrop(canvas, size);
    final eye = camera.eye, back = camera.toEye;
    final visible = visibility(scene, camera, cut: cut, kinds: kinds);
    List<Offset> clip(List<V3> p) => _clip(p, eye, back, size);
    void solids(List<Face3> faces) {
      final positions = <double>[], colors = <int>[];
      for (final f in faces) {
        final p = clip(f.points);
        if (p.length < 3) continue;
        final color = _shade(f).toARGB32();
        for (var k = 1; k < p.length - 1; k++) {
          for (final o in [p[0], p[k], p[k + 1]]) {
            positions
              ..add(o.dx)
              ..add(o.dy);
            colors.add(color);
          }
        }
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
    for (final f in scene.floors) {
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
    solids(scene.ordered(eye, visible));
    overlay?.call(canvas, size);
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
    final edge = clip(floor.points);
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
    for (final f in scene.floors) {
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
