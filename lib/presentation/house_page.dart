import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../application/real_render.dart';
import '../data/repository.dart';
import 'decor_sheets.dart';
import 'doors.dart';
import 'format.dart';
import 'foundation_sheet.dart';
import 'house_sheets.dart';
import 'plan_canvas.dart';
import 'real_view.dart';
import 'scene3d.dart';
import 'share_shot.dart';
import 'walk.dart';
import 'widgets.dart';

/// Ce qui est affiché de la maison.
@immutable
class HouseView {
  const HouseView({
    this.top,
    this.roofs = true,
    this.ground = true,
    this.inside = false,
    this.apart = false,
    this.columns = 0,
  });

  /// Visite : tous les niveaux, plafonds posés, escaliers ouverts.
  static const visit = HouseView(ground: false, inside: true);

  /// Dernier niveau montré; `null` = toute la maison.
  final String? top;
  final bool roofs;

  /// Terrain en place : les sous-sols sont enterrés.
  final bool ground;
  final bool inside;

  /// Étages écartés, chacun ouvert vers l'avant.
  final bool apart;

  /// Tous les niveaux sur un même plan, en tant de colonnes; 0 = empilés.
  final int columns;
  bool get flat => columns > 0;

  @override
  bool operator ==(Object other) =>
      other is HouseView &&
      other.top == top &&
      other.roofs == roofs &&
      other.ground == ground &&
      other.inside == inside &&
      other.apart == apart &&
      other.columns == columns;
  @override
  int get hashCode => Object.hash(top, roofs, ground, inside, apart, columns);
}

/// Maison prête à peindre, tranche par tranche.
class HouseScene {
  factory HouseScene(Building b, HouseView v, [HouseScene? old]) {
    final kept = old?.flat;
    final flat = !v.flat
        ? null
        : identical(kept?.house, b) && kept!.columns == v.columns
        ? kept
        : FlatHouse(b, v.columns);
    return HouseScene._(b, v, flat, old);
  }

  HouseScene._(this.building, this.view, this.flat, HouseScene? old) {
    final all = flat != null
        ? [HouseSlice(Level('*', '', flat!.plan, Rational.zero), flat!.wells)]
        : houseSlices(
            building,
            top: _top(building, view),
            roofs: view.roofs && view.top == null && !view.apart,
            inside: view.inside,
            spread: view.apart,
          );
    final whole = !view.ground || view.apart || _buried(building, view);
    slices = [
      for (final s in all)
        if (whole || !s.level.basement) s,
    ];
    _sunk = [
      for (final s in all)
        if (!slices.contains(s)) s,
    ];
    // Le terrain cache le sous-sol, sauf par la trémie de son escalier.
    buried = open && !view.flat && slices.first.wells.isNotEmpty
        ? _sunk
        : const [];
    for (final s in [...buried, ...slices]) {
      final before = old?.scenes[s.level.id];
      scenes[s.level.id] = Scene3.finish(
        s.level.plan,
        before?.plan == s.level.plan ? null : before,
        s.wells,
        // Les plafonds sont triés avec le reste : ils cachent ce qui est
        // au-dessus, sauf dans les trémies.
        [...s.shell, ...s.raised, if (view.inside) ..._ceilings(s.level)],
        s.top,
        s.depth,
      );
      if (view.inside) scenes[s.level.id]!.ceilings = const [];
    }
    if (_under.isNotEmpty) {
      footings = Scene3.finish(Plan.empty, null, const [], _under);
    }
  }

  /// Fondation, et haut du sous-sol au-dessus du terrain.
  Scene3? footings;

  /// Terrain fini, dans le repère de la maison.
  late final double grade = grass ? building.grade : 0;

  /// La fondation s'écarte avec les étages.
  double get footingsBase => view.apart ? -1.6 : 0;

  /// Montrer une fondation, tant que la vue garde le bas de la maison.
  bool get _based =>
      building.foundation != null &&
      !view.flat &&
      slices.first.level == building.levels.first;

  static List<Face3> _raise(Iterable<Face3> faces, double dz) => [
    for (final f in faces)
      f.withPoints([for (final v in f.points) V3(v.x, v.y, v.z + dz)]),
  ];

  /// Faces de la fondation, plancher du rez-de-chaussée à zéro.
  late final List<Face3> _concrete = () {
    final f = building.foundation;
    if (f == null || view.flat || (!grass && !_based)) return const <Face3>[];
    return [
      ..._raise(
        f.faces(above: grass ? f.grade.toDouble() : null),
        building.levels.first.base.toDouble(),
      ),
      // Les portes sont à l'étage, pas au sous-sol.
      if (grass && building.levels.first.basement)
        for (final l in building.levels.where((l) => !l.basement).take(1))
          for (final p in doorSteps(l.plan, f.spec.exposed.toDouble()))
            Face3(
              FaceKind.wall,
              p,
              color: claddings['concrete']!.color,
              finish: claddings['concrete'],
            ),
    ];
  }();

  /// Haut du sous-sol, laissé hors de terre.
  late final List<Face3> _cellar = [
    if (grade < 0) ...[
      for (final s in _sunk)
        for (final f in _raise([
          for (final w in s.level.plan.walls.values)
            if (s.level.plan.roomsOf(w.id).length < 2)
              ...wallSkin(s.level.plan, w),
          ...s.shell,
        ], s.base))
          if (betweenHeights(f.points, grade, double.infinity) case final p
              when p.length > 2)
            f.withPoints(p),
      // Derrière ses fenêtres, l'ombre plutôt que l'herbe.
      if (_sunk.isNotEmpty && buried.isEmpty)
        for (final p in _pits)
          Face3(FaceKind.wall, [
            for (final (x, y) in p) V3(x, y, grade + .01),
          ], color: 0xFF2C3034),
    ],
  ];
  late final List<Face3> _under = [..._concrete, ..._cellar];

  /// Sous la maison, là où l'herbe s'ouvre.
  late final List<List<(double, double)>> _pits = [
    if (grade < 0)
      for (final level in building.levels.where((l) => !l.basement).take(1))
        for (final l in outlines(level.plan))
          if (signedArea(l).signum > 0)
            for (final t in triangulate(l))
              [for (final p in t) (p.x.toDouble(), p.y.toDouble())],
  ];

  Iterable<Face3> _ceilings(Level l) sync* {
    final open = building.above(l.id) == null
        ? const <List<(double, double)>>[]
        : stairWells(l.plan);
    final wells = [for (final w in open) column(w)];
    for (final r in l.plan.rooms.values) {
      final z = r.ceilingHeight.toDouble();
      // Morceaux convexes : une pièce en L ne l'est pas.
      for (final t in triangulate(l.plan.interior(r).points)) {
        for (final p in outsideAll([
          for (final q in t.reversed) V3(q.x.toDouble(), q.y.toDouble(), z),
        ], wells)) {
          yield Face3(FaceKind.trim, p, color: 0xFFFAFAF8);
        }
      }
    }
  }

  /// Plancher d'une tranche, vu de la plus haute : le repère des portes.
  double doorBase(HouseSlice s) => s.base - slices.last.base;

  /// Hauteur à l'écran d'une tranche.
  double baseOf(HouseSlice s) =>
      s.base + (view.apart ? slices.indexOf(s) * 2.4 : 0);

  static int? _top(Building b, HouseView v) {
    final i = v.top == null ? -1 : b.indexOf(v.top!);
    return i < 0 ? null : i;
  }

  /// Choisir un sous-sol, ou n'avoir que cela, retire le terrain.
  static bool _buried(Building b, HouseView v) {
    final i = _top(b, v);
    return b.levels.every((l) => l.basement) ||
        (i != null && b.levels[i].basement);
  }

  final Building building;
  final HouseView view;

  /// Niveaux réunis, quand la vue les met sur un même plan.
  final FlatHouse? flat;
  late final List<HouseSlice> slices;

  /// Sous-sols sous le terrain, vus seulement par la trémie de l'escalier.
  late final List<HouseSlice> buried;
  late final List<HouseSlice> _sunk;
  final Map<String, Scene3> scenes = {};

  /// Réseaux des niveaux affichés, avec la place de chacun.
  late final List<(V3, Networks)> networks = () {
    final all = houseNetworks(building);
    return [
      if (flat case final f?)
        for (final (i, (x, y)) in f.shifts.indexed) (V3(x, y, 0), all[i])
      else
        for (final s in slices)
          (V3(0, 0, baseOf(s)), all[building.indexOf(s.level.id)]),
    ];
  }();

  /// La maison est ouverte par le dessus : murs avant escamotés.
  bool get open => view.top != null || !view.roofs || view.apart || view.flat;
  bool get grass =>
      view.inside ||
      (view.ground &&
          !slices.any((s) => s.level.basement) &&
          // Étages écartés : la fondation se montre en entier.
          !(view.apart && building.foundation != null));

  Camera3 fit(double aspect) => Camera3.around(
    [
      for (final s in slices)
        (
          s.level.plan,
          baseOf(s),
          baseOf(s) +
              s.level.plan.ceiling.toDouble() +
              (s == slices.last && !open ? 1.2 : 0),
        ),
      if (footings != null && !grass)
        (
          slices.first.level.plan,
          footingsBase +
              slices.first.level.base.toDouble() +
              building.foundation!.bottom.toDouble(),
          baseOf(slices.first),
        ),
    ],
    yaw: view.flat ? 0 : -.6,
    pitch: view.flat ? 1.05 : (open ? .8 : .32),
    aspect: aspect,
  );

  /// Cadre serré : les étages remplissent l'écran, noms compris.
  Camera3 fill(double aspect, Size size) {
    var c = fit(aspect);
    final pts = [
      for (final s in slices)
        for (final n in s.level.plan.nodes.values)
          for (final z in [0.0, s.level.plan.ceiling.toDouble()])
            V3(n.x.toDouble(), n.y.toDouble(), baseOf(s) + z),
    ];
    for (var k = 0; k < 5; k++) {
      final p = [for (final q in pts) ?c.project(q, size)];
      if (p.length < pts.length) return c;
      var box = Rect.fromPoints(p.first, p.first);
      for (final q in p) {
        box = box.expandToInclude(Rect.fromPoints(q, q));
      }
      // Sous les commandes du haut, au-dessus du nom du premier rang.
      final free = Rect.fromLTRB(
        12,
        size.height * .1,
        // Les étages superposés montent jusqu'aux boutons de droite.
        size.width - (view.apart ? 64 : 12),
        size.height * .93,
      );
      c = c
          .pan(free.center - box.center, size)
          .zoom(math.min(free.width / box.width, free.height / box.height));
    }
    return c;
  }

  /// Même maison pour le rendu réaliste, dans le repère du dernier niveau.
  RealSubject subject(Camera3 c, [Map<String, double> doors = const {}]) {
    final last = slices.last, z = last.base;
    return RealSubject(
      last.level.plan,
      closed: view.inside,
      holes: flat == null ? const [] : slices.single.wells,
      grade: grass ? grade - z : null,
      pits: _pits,
      hidden: open
          ? scenes[last.level.id]!.cutWalls(c.eye - V3(0, 0, z))
          : const {},
      others: _others,
      extra: _extra,
      mood: realSettings.mood,
      lights: realSettings.lights,
      open: doors,
    );
  }

  late final _others = [
    for (final s in [...buried, ...slices])
      if (s != slices.last) (s.level.plan, s.base - slices.last.base),
  ];
  late final _extra = [
    for (final s in [...buried, ...slices])
      if (s.shell.isNotEmpty) (s.shell, s.base - slices.last.base),
    if (_concrete.isNotEmpty) (_concrete, -slices.last.base),
    // Un sous-sol visible par sa trémie est déjà dessiné au complet.
    if (_cellar.isNotEmpty && buried.isEmpty) (_cellar, -slices.last.base),
  ];
}

class HousePage extends ConsumerStatefulWidget {
  const HousePage({super.key, required this.projectId});
  final String projectId;
  @override
  ConsumerState<HousePage> createState() => _HousePageState();
}

class _HousePageState extends ConsumerState<HousePage>
    with TickerProviderStateMixin {
  HouseView _view = const HouseView();

  /// Première ouverture : les étages d'une maison, l'un au-dessus de l'autre.
  bool _fresh = true;
  HouseScene? _scene;
  String _key = '';
  Camera3? _camera;
  RealSubject? _subject;
  Size _size = Size.zero;
  bool _real = false, _wired = false;

  /// Une feuille est ouverte : la maison se tient au-dessus.
  bool _lifted = false;
  Rational? _bottom;
  double _zoom = 1;

  /// Vue et caméra d'avant la visite.
  (HouseView, Camera3?)? _before;
  Glide? _glide;
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool get _walking => _view.inside;
  final _shot = GlobalKey();

  HouseScene? _build(ProjectBundle b) {
    final key = [
      for (final p in b.plans) ...[p.id, p.name, p.document],
    ].join('|');
    if (_scene != null && key == _key && _scene!.view == _view && !_view.flat) {
      return _scene;
    }
    final building = key == _key && _scene != null
        ? _scene!.building
        : Building([for (final p in b.plans) (p.id, p.name, p.plan)]);
    _key = key;
    if (building.levels.isEmpty) return _scene = null;
    if (_view.top != null && building.indexOf(_view.top!) < 0) {
      _view = const HouseView();
    }
    final many = building.levels.length > 1;
    if (_fresh && many) _view = const HouseView(apart: true);
    _fresh = false;
    // L'écran a tourné ou un niveau s'est ajouté : on redispose.
    if (_view.flat) {
      final next = many ? _flatView(building) : const HouseView();
      if (next != _view) {
        _view = next;
        _camera = null;
      }
    }
    if (_scene?.view == _view && identical(_scene!.building, building)) {
      return _scene;
    }
    return _scene = HouseScene(building, _view, _scene);
  }

  HouseView _flatView(Building b) {
    final s = MediaQuery.sizeOf(context);
    return HouseView(columns: FlatHouse.columnsFor(b, s.width, s.height * .62));
  }

  void _show(HouseView v) => setState(() {
    _view = v;
    _camera = null;
  });

  // ---- Visite

  void _enter(Building b, [int? level, Room? room]) {
    final at = level ?? b.levels.indexWhere((l) => !l.basement);
    final l = b.levels[math.max(0, at)];
    setState(() {
      _before ??= (_view, _camera);
      _view = HouseView.visit;
      _wired = false;
      _glide = null;
      _camera = enterRoom(
        l.plan,
        room ?? l.plan.rooms.values.first,
        l.base.toDouble(),
      );
    });
  }

  void _leave() => setState(() {
    _doors.closeAll();
    final (view, camera) = _before ?? (const HouseView(), null);
    _view = view;
    _camera = camera;
    _before = null;
    _glide = null;
  });

  late final _doors = DoorSwing(this)..addListener(() => setState(() {}));

  /// Niveau où se trouve le visiteur, et le repère de ses portes.
  (Plan, double) _here(HouseScene s) {
    final l = s.building.levels[HouseWalk(s.building).levelOf(_camera!)];
    return (l.plan, l.base.toDouble() - s.slices.last.base);
  }

  DoorAt? _ahead(HouseScene s) {
    final (plan, base) = _here(s);
    return doorInSight(plan, _camera!, base);
  }

  /// Avance; la porte devant soi s'ouvre.
  void _moveTo(Camera3 to) {
    final from = _camera!;
    _camera = to;
    final (plan, base) = _here(_scene!);
    _doors.walked(plan, base, from.target, to.target);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _doors.still = MediaQuery.disableAnimationsOf(context);
  }

  void _go(Glide g) {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _camera = g.at(g.total, 9, _camera!));
      return;
    }
    _glide = g;
    _last = Duration.zero;
    _ticker
      ..stop()
      ..start();
  }

  void _tick(Duration t) {
    final g = _glide, now = _camera;
    if (g == null || now == null || !_walking) {
      _glide = null;
      return _ticker.stop();
    }
    final s = t.inMicroseconds / 1e6;
    final dt = math.min(.1, (t - _last).inMicroseconds / 1e6);
    _last = t;
    setState(() => _moveTo(g.at(s, dt, now)));
    if (s >= g.total) {
      _glide = null;
      _ticker.stop();
    }
  }

  /// Vrai si (x, y) est dans le polygone convexe [w].
  static bool _within(List<(double, double)> w, double x, double y) {
    for (var i = 0; i < w.length; i++) {
      final (ax, ay) = w[i];
      final (bx, by) = w[(i + 1) % w.length];
      if ((bx - ax) * (y - ay) - (by - ay) * (x - ax) < 0) return false;
    }
    return true;
  }

  /// Maison ouverte par le dessus : toucher une pièce y fait entrer.
  void _dive(HouseScene scene, Offset at) {
    if (!scene.open) return;
    for (final s in scene.slices.reversed) {
      final z = scene.baseOf(s);
      final p = _camera!.onPlane(at, _size, V3(0, 0, z), const V3(0, 0, 1));
      if (p == null) continue;
      final room = s.level.plan.roomAt(Pt(fromDouble(p.x), fromDouble(p.y)));
      if (room == null) continue;
      final (level, own) =
          scene.flat?.origin(room.id) ??
          (scene.building.indexOf(s.level.id), room);
      return _enter(scene.building, level, own);
    }
  }

  /// Va vers le point touché; un escalier touché se monte ou se descend.
  void _tap(HouseScene scene, Offset at) {
    if (!_walking || _glide != null) return;
    final c = _camera!, walk = HouseWalk(scene.building);
    final ray = c.ray(at, _size);
    V3? spot;
    String? ref;
    HouseSlice? on;
    var best = double.infinity;
    for (final s in scene.slices) {
      final eye = c.eye - V3(0, 0, s.base), view = scene.scenes[s.level.id]!;
      final hit = view.pick(
        eye,
        ray,
        (_) => true,
        null,
        _doors.level(scene.doorBase(s)),
      );
      if (hit != null) {
        final d = (hit.$2 - eye).length;
        if (d < best) (best, spot, ref, on) = (d, hit.$2, hit.$1.ref, s);
      }
      final floor = c
          .copyWith(target: eye)
          .onPlane(at, _size, const V3(0, 0, 0), const V3(0, 0, 1));
      if (floor != null &&
          eye.z > 0 &&
          (floor - eye).length < best - .01 &&
          s.level.plan.roomAt(Pt(fromDouble(floor.x), fromDouble(floor.y))) !=
              null &&
          !s.wells.any((w) => _within(w, floor.x, floor.y))) {
        (best, spot, ref, on) = ((floor - eye).length, floor, null, s);
      }
    }
    if (spot == null) return;
    final plan = on!.level.plan, item = plan.items[ref];
    final opening = plan.openings[ref];
    if (opening != null && leafCount(opening) > 0) {
      _doors.toggle(DoorAt(plan, opening, scene.doorBase(on)));
      return;
    }
    if (ref == HouseSlice.fromBelow || (item != null && isStairs(item.type))) {
      final r = walk.routes(c).firstOrNull;
      if (r != null) _go(Glide(c, r.points, end: r.facing));
      return;
    }
    // Devant un mur ou un meuble, on s'arrête un peu avant.
    final d = spot - c.eye, l = math.sqrt(d.x * d.x + d.y * d.y);
    if (l < .3) return;
    final keep = ref == null ? 1.0 : math.max(0, l - .7) / l;
    final to = walk.reach(c, c.target + V3(d.x * keep, d.y * keep, 0));
    if ((to.target - c.target).length < .05) return;
    _go(Glide(c, [to.target], turns: false));
  }

  FlatHouse? _small;
  FlatHouse _mini(Building b) => identical(_small?.house, b)
      ? _small!
      : _small = FlatHouse(b, FlatHouse.columnsFor(b, 1, 1));

  RealSubject _real3(HouseScene s) {
    final next = s.subject(_camera!, _walking ? _doors.open : const {});
    return _subject != null &&
            _subject!.same(next) &&
            _subject!.sees(next) &&
            identical(_subject!.open, next.open)
        ? _subject!
        : _subject = next;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _doors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final b = ref.watch(projectProvider(widget.projectId)).value;
    if (b == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final scene = _build(b);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.house),
        actions: [
          if (scene != null && scene.building.levels.length > 1)
            IconButton(
              tooltip: l.allLevels,
              icon: const Icon(Icons.layers_outlined),
              onPressed: () =>
                  context.go('/project/${widget.projectId}/levels'),
            ),
          if (scene != null)
            IconButton(
              tooltip: l.shareImage,
              icon: const Icon(Icons.share_outlined),
              onPressed: () => shareShot(context, ref, _shot, b.project.name),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: scene == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l.houseEmpty, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => addLevel(context, ref, b),
                        icon: const Icon(Icons.add),
                        label: Text(l.addLevel),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(child: _stage(context, scene)),
                  if (_lifted)
                    SizedBox(
                      height:
                          MediaQuery.sizeOf(context).height * lowSheetShare -
                          MediaQuery.paddingOf(context).bottom,
                    )
                  else
                    _walking
                        ? _visitBar(context, scene)
                        : _bar(context, b, scene),
                ],
              ),
      ),
    );
  }

  Widget _stage(BuildContext context, HouseScene scene) {
    final l = context.l, theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        final aspect = _size.shortestSide / _size.longestSide;
        // La fondation change sous la feuille ouverte : on la garde en vue,
        // sous le même angle.
        final bottom = scene.building.foundation?.bottom;
        if (_lifted && bottom != _bottom && _camera != null) {
          final c = _camera!;
          _camera = scene.fit(aspect).copyWith(yaw: c.yaw, pitch: c.pitch);
        }
        _bottom = bottom;
        final camera = _camera ??= scene.flat == null && !scene.view.apart
            ? scene.fit(aspect)
            : scene.fill(aspect, _size);
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                image: true,
                label: l.houseLabel(scene.building.levels.length),
                child: Listener(
                  onPointerSignal: (s) {
                    if (s is PointerScrollEvent) {
                      setState(
                        () => _camera = camera.zoom(
                          s.scrollDelta.dy > 0 ? .9 : 1.1,
                        ),
                      );
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _walking
                        ? _tap(scene, d.localPosition)
                        : _dive(scene, d.localPosition),
                    onScaleStart: (_) => _zoom = 1,
                    onScaleUpdate: (d) => setState(() {
                      if (d.pointerCount > 1) {
                        _camera = _camera!
                            .zoom(d.scale / _zoom)
                            .pan(d.focalPointDelta, _size);
                        _zoom = d.scale;
                      } else {
                        _camera = _camera!.orbit(d.focalPointDelta);
                      }
                    }),
                    child: RepaintBoundary(
                      key: _shot,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            size: Size.infinite,
                            painter: HousePainter(
                              scene,
                              camera,
                              dark: theme.brightness == Brightness.dark,
                              networks: _wired,
                              doors: _walking ? _doors : null,
                            ),
                          ),
                          if (_real)
                            ListenableBuilder(
                              listenable: realSettings,
                              builder: (_, _) => RealLayer(
                                camera: camera.copyWith(
                                  target:
                                      camera.target -
                                      V3(0, 0, scene.slices.last.base),
                                ),
                                subject: _real3(scene),
                                level: _walking
                                    ? scene
                                              .building
                                              .levels[HouseWalk(scene.building)
                                                  .levelOf(camera)]
                                              .base
                                              .toDouble() -
                                          scene.slices.last.base
                                    : 0,
                                size: _size,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (scene.flat != null || scene.view.apart)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _NamesPainter(
                      scene,
                      camera,
                      DefaultTextStyle.of(context).style,
                      MediaQuery.textScalerOf(context),
                    ),
                  ),
                ),
              ),
            if (_walking && _size.width > 330)
              Positioned(
                right: 12,
                bottom: 12,
                child: _MiniPlan(
                  house: _mini(scene.building),
                  level: HouseWalk(scene.building).levelOf(camera),
                  camera: camera,
                  onRoom: (i, r) => _enter(scene.building, i, r),
                ),
              ),
            Positioned(
              left: 8,
              top: 8,
              right: 64,
              child: RealSwitch(
                real: _real,
                onChanged: (v) => setState(() {
                  _real = v;
                  if (v) _wired = false;
                  // Les étages écartés n'existent qu'en dessin.
                  if (v && _view.apart) _show(const HouseView());
                }),
              ),
            ),
            if (_walking)
              Positioned(
                left: 12,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (_ahead(scene) case final d?)
                      DoorButton(swing: _doors, door: d),
                    WalkPad(
                      onStep: (m) => setState(() {
                        _glide = null;
                        _moveTo(HouseWalk(scene.building).step(_camera!, m));
                      }),
                      onTurn: (a) => setState(() {
                        _glide = null;
                        _camera = _camera!.copyWith(yaw: _camera!.yaw + a);
                      }),
                    ),
                  ],
                ),
              ),
            if (!_walking)
              Positioned(
                right: 8,
                top: 8,
                child: ToolSurface(
                  child: Column(
                    children: [
                      IconButton(
                        tooltip: l.fitView,
                        icon: const Icon(Icons.center_focus_strong),
                        onPressed: () => setState(() => _camera = null),
                      ),
                      IconButton(
                        tooltip: l.rotateRight,
                        icon: const Icon(Icons.rotate_right),
                        onPressed: () => setState(
                          () => _camera = _camera!.copyWith(
                            yaw: _camera!.yaw - math.pi / 4,
                          ),
                        ),
                      ),
                      if (scene.building.levels.any(
                        (x) => x.plan.items.isNotEmpty,
                      ))
                        IconButton(
                          tooltip: l.showNetworks,
                          isSelected: _wired,
                          icon: const Icon(Icons.cable),
                          onPressed: () => setState(() {
                            _wired = !_wired;
                            if (_wired) _real = false;
                          }),
                        ),
                      if (scene.building.levels.length > 1)
                        IconButton(
                          tooltip: l.apart,
                          isSelected: _view.apart,
                          icon: const Icon(Icons.unfold_more),
                          onPressed: () {
                            _show(HouseView(apart: !_view.apart));
                            if (_view.apart) _real = false;
                          },
                        ),
                      IconButton(
                        tooltip: l.showRoof,
                        isSelected: !scene.open,
                        icon: const Icon(Icons.roofing),
                        onPressed: () => _show(
                          HouseView(roofs: scene.open, ground: _view.ground),
                        ),
                      ),
                      if (scene.building.foundation != null ||
                          scene.building.levels.any((x) => x.basement))
                        IconButton(
                          tooltip: l.showGround,
                          isSelected: _view.ground,
                          icon: const Icon(Icons.grass),
                          onPressed: () => _show(
                            HouseView(
                              top: _view.top,
                              roofs: _view.roofs,
                              ground: !_view.ground,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _visitBar(BuildContext context, HouseScene scene) {
    final l = context.l, b = scene.building, walk = HouseWalk(b);
    final at = walk.levelOf(_camera!), here = b.levels[at];
    final room = walk.roomOf(_camera!)?.id;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  if (b.levels.length > 1)
                    for (final (i, x) in b.levels.indexed.toList().reversed)
                      ChoiceChip(
                        avatar: const Icon(Icons.layers_outlined, size: 18),
                        showCheckmark: false,
                        label: Text(x.name),
                        selected: i == at,
                        onSelected: (_) => _enter(b, i),
                      ),
                  for (final r in here.plan.rooms.values)
                    ChoiceChip(
                      label: Text(r.name),
                      selected: r.id == room,
                      onSelected: (_) => setState(() {
                        _glide = null;
                        _camera = enterRoom(here.plan, r, here.base.toDouble());
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _leave,
                    icon: const Icon(Icons.logout),
                    label: Text(l.leaveVisit),
                  ),
                  for (final r in walk.routes(_camera!))
                    OutlinedButton.icon(
                      onPressed: () =>
                          _go(Glide(_camera!, r.points, end: r.facing)),
                      icon: Icon(
                        r.up ? Icons.arrow_upward : Icons.arrow_downward,
                      ),
                      label: Text(
                        r.up ? l.goUp(r.to.name) : l.goDown(r.to.name),
                      ),
                    ),
                ],
              ),
            ),
            Text(l.visitHint, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  /// Le terrain s'efface pendant le choix : la fondation se voit au complet.
  Future<void> _foundation(BuildContext context) async {
    final before = _view;
    _show(const HouseView(ground: false));
    await _above(() => showFoundation(context, widget.projectId));
    if (mounted && _view == const HouseView(ground: false)) _show(before);
  }

  /// Garde la maison au-dessus de la feuille ouverte par [sheet].
  Future<void> _above(Future<void> Function() sheet) async {
    setState(() {
      _lifted = true;
      _camera = null;
    });
    await sheet();
    if (!mounted) return;
    setState(() {
      _lifted = false;
      _camera = null;
    });
  }

  Widget _bar(BuildContext context, ProjectBundle b, HouseScene scene) {
    final l = context.l, building = scene.building;
    final chosen = _view.top ?? building.levels.last.id;
    final notes = {
      ...building.warnings.map((w) => context.bi(w)),
      for (var i = 0; i < building.levels.length; i++)
        ...?building.roof(i)?.notes.map((n) => context.bi(n)),
    };
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (notes.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 96),
                child: SingleChildScrollView(child: Notice(notes.join('\n'))),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  if (building.levels.length > 1)
                    ChoiceChip(
                      avatar: const Icon(Icons.layers_outlined, size: 18),
                      showCheckmark: false,
                      label: Text(l.stackedHouse),
                      selected: _view.apart,
                      onSelected: (_) {
                        // Les étages écartés n'existent qu'en dessin.
                        _real = false;
                        _show(const HouseView(apart: true));
                      },
                    ),
                  ChoiceChip(
                    label: Text(l.wholeHouse),
                    selected: _view.top == null && !_view.flat && !_view.apart,
                    onSelected: (_) => _show(HouseView(ground: _view.ground)),
                  ),
                  for (final x in building.levels.reversed)
                    ChoiceChip(
                      label: Text(x.name),
                      selected: _view.top == x.id,
                      onSelected: (_) =>
                          _show(HouseView(top: x.id, ground: _view.ground)),
                    ),
                  if (building.levels.length > 1)
                    ChoiceChip(
                      avatar: const Icon(Icons.grid_view, size: 18),
                      showCheckmark: false,
                      label: Text(l.flatHouse),
                      selected: _view.flat,
                      onSelected: (_) => _show(_flatView(building)),
                    ),
                  IconButton(
                    tooltip: l.addLevel,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => addLevel(context, ref, b),
                  ),
                ],
              ),
            ),
            if (scene.open)
              Text(
                _view.apart ? l.stackedTip : l.flatHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => _enter(
                      building,
                      _view.top == null ? null : building.indexOf(chosen),
                    ),
                    icon: const Icon(Icons.directions_walk),
                    label: Text(l.visitHouse),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _above(
                      () => showShell(
                        context,
                        widget.projectId,
                        building.levels
                            .lastWhere(
                              (x) => x.plan.shell.roof != null,
                              orElse: () => building.levels.last,
                            )
                            .id,
                        roofOnly: true,
                      ),
                    ),
                    icon: const Icon(Icons.roofing),
                    label: Text(l.roof),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _foundation(context),
                    icon: const Icon(Icons.foundation),
                    label: Text(l.foundation),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        showShell(context, widget.projectId, chosen),
                    icon: const Icon(Icons.format_paint_outlined),
                    label: Text(l.exterior),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        showEnvelope(context, widget.projectId, building),
                    icon: const Icon(Icons.straighten),
                    label: Text(l.envelope),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        context.go('/project/${widget.projectId}/plan/$chosen'),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(
                      l.editLevel(
                        building.levels[building.indexOf(chosen)].name,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Peint les tranches de la plus éloignée de l'œil à celle où il se trouve.
class HousePainter extends CustomPainter {
  HousePainter(
    this.house,
    this.camera, {
    required this.dark,
    this.networks = false,
    this.doors,
  });
  final HouseScene house;

  /// Portes ouvertes en visitant.
  final DoorSwing? doors;
  final Camera3 camera;
  final bool dark;

  /// Montrer câbles, tuyaux et conduits à travers les murs.
  final bool networks;

  @override
  void paint(Canvas canvas, Size size) {
    final slices = house.slices, z = camera.eye.z;
    var own = 0;
    for (var i = 0; i < slices.length; i++) {
      if (house.baseOf(slices[i]) <= z) own = i;
    }
    _sky(canvas, size);
    if (house.grass) _lawn(canvas, size);
    if (house.buried.isNotEmpty && z > 0) {
      // Le sous-sol, découpé à l'ouverture de l'escalier.
      final holes = Path();
      for (final w in slices.first.wells) {
        final p = [for (final (x, y) in w) ?camera.project(V3(x, y, 0), size)];
        if (p.length == w.length) holes.addPolygon(p, true);
      }
      canvas
        ..save()
        ..clipPath(holes);
      for (final s in house.buried) {
        _slice(canvas, size, s, cut: false);
      }
      canvas.restore();
    }
    // Tout est sous le premier plancher montré : on le peint d'abord.
    if (house.footings case final f? when z > house.grade) {
      Scene3Painter(
        scene: f,
        camera: camera.copyWith(
          target: camera.target - V3(0, 0, house.footingsBase),
        ),
        selected: const {},
        accent: const Color(0xFFE0702E),
        dark: dark,
        cut: false,
        backdrop: false,
      ).paint(canvas, size);
    }
    for (final i in [
      for (var i = 0; i < own; i++) i,
      for (var i = slices.length - 1; i > own; i--) i,
      own,
    ]) {
      _slice(
        canvas,
        size,
        slices[i],
        cut: house.open && (house.view.apart || i == slices.length - 1),
      );
    }
    if (networks) _networks(canvas, size);
  }

  void _slice(Canvas canvas, Size size, HouseSlice s, {required bool cut}) =>
      Scene3Painter(
        scene: house.scenes[s.level.id]!,
        camera: camera.copyWith(
          target: camera.target - V3(0, 0, house.baseOf(s)),
        ),
        selected: const {},
        accent: const Color(0xFFE0702E),
        dark: dark,
        cut: cut,
        open: doors?.level(house.doorBase(s)) ?? const {},
        backdrop: false,
      ).paint(canvas, size);

  void _networks(Canvas canvas, Size size) {
    final f = camera.focal(size) / camera.distance;
    for (final (o, n) in house.networks) {
      for (final r in n.runs) {
        V3 at(Pt p, Rational z) =>
            V3(p.x.toDouble(), p.y.toDouble(), z.toDouble()) + o;
        final a = camera.project(at(r.a, r.za), size);
        final b = camera.project(at(r.b, r.zb), size);
        if (a == null || b == null) continue;
        final width = math.max(1.6, 2 * drawnRadius(r.kind) * f);
        for (final (color, extra) in [
          (const Color(0x99101820), 1.6),
          (memberColors[r.kind]!, 0.0),
        ]) {
          canvas.drawLine(
            a,
            b,
            Paint()
              ..color = color
              ..strokeWidth = width + extra
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }
  }

  void _sky(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const [Color(0xFF14202C), Color(0xFF33465A)]
            : const [Color(0xFFA9CDE8), Color(0xFFF1F5F4)],
      ).createShader(Offset.zero & size),
  );

  void _lawn(Canvas canvas, Size size) {
    // Bande jusqu'à l'horizon, dans l'axe du regard.
    final c = camera, f = c.focal(size);
    final horizon = size.height / 2 - f * math.tan(c.pitch);
    final top = math.max(0.0, horizon);
    if (top >= size.height) return;
    canvas.drawRect(
      Rect.fromLTRB(0, top, size.width, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF2C3B33), Color(0xFF24322A)]
              : const [Color(0xFFB9CDA6), Color(0xFF8FB077)],
        ).createShader(Rect.fromLTRB(0, top, size.width, size.height)),
    );
    // Ombre douce de la maison au sol.
    final ground = house.slices.first.level.plan;
    for (final o in outlines(ground)) {
      if (signedArea(o).signum < 0) continue;
      final p = [
        for (final q in o)
          ?c.project(
            V3(q.x.toDouble() + .5, q.y.toDouble() + .5, house.grade),
            size,
          ),
      ];
      if (p.length < 3) continue;
      canvas.drawPath(
        Path()..addPolygon(p, true),
        Paint()
          ..color = const Color(0x55101820)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
  }

  @override
  bool shouldRepaint(HousePainter o) =>
      o.house != house ||
      o.camera != camera ||
      o.dark != dark ||
      o.networks != networks;
}

/// Noms des niveaux et des pièces, posés sur les planchers.
class _NamesPainter extends CustomPainter {
  _NamesPainter(this.house, this.camera, this.style, this.scaler);
  final HouseScene house;
  final Camera3 camera;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final taken = <Rect>[];
    void name(String text, V3 at, {required bool title}) {
      final p = camera.project(at, size);
      if (p == null || !(Offset.zero & size).inflate(40).contains(p)) return;
      final t = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(
            color: const Color(0xFFFFFFFF),
            fontSize: title ? 15 : 12,
            fontWeight: title ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 180);
      var box = Rect.fromCenter(
        center: p,
        width: t.width + 14,
        height: t.height + 6,
      );
      if (title && box.left < 6) box = box.translate(6 - box.left, 0);
      if (!taken.any(box.overlaps)) {
        taken.add(box);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, Radius.circular(box.height / 2)),
          Paint()..color = Color(title ? 0xE6B4540A : 0xB0182028),
        );
        t.paint(canvas, box.topLeft + const Offset(7, 3));
      }
      t.dispose();
    }

    void level(Level l, double dx, double dy, double z) {
      final xs = l.plan.nodes.values.map((n) => n.x.toDouble());
      final ys = l.plan.nodes.values.map((n) => n.y.toDouble());
      name(
        l.name,
        V3(
          (xs.reduce(math.min) + xs.reduce(math.max)) / 2 + dx,
          ys.reduce(math.min) + dy - FlatHouse.gap / 2,
          z,
        ),
        title: true,
      );
    }

    void rooms(Plan plan, double z) {
      for (final r in plan.rooms.values) {
        final c = RoomCenter.of(plan, r);
        name(r.name, V3(c.dx, c.dy, z + .1), title: false);
      }
    }

    if (house.flat case final f?) {
      for (final (i, l) in f.house.levels.indexed) {
        level(l, f.shifts[i].$1, f.shifts[i].$2, 0);
      }
      rooms(f.plan, 0);
      return;
    }
    // Le plus haut d'abord : il cache en partie celui du dessous.
    for (final s in house.slices.reversed) {
      // Au coin gauche de son plancher : au milieu, il tomberait sur l'étage
      // du dessous.
      final corners = [
        for (final n in s.level.plan.nodes.values)
          V3(n.x.toDouble(), n.y.toDouble(), house.baseOf(s)),
      ];
      double left(V3 v) => camera.project(v, size)?.dx ?? double.infinity;
      name(
        s.level.name,
        corners.reduce((a, b) => left(b) < left(a) ? b : a),
        title: true,
      );
    }
    for (final s in house.slices.reversed) {
      rooms(s.level.plan, house.baseOf(s));
    }
  }

  @override
  bool shouldRepaint(_NamesPainter o) =>
      o.house != house || o.camera != camera || o.scaler != scaler;
}

/// Petit plan de tous les niveaux pendant la visite : où l'on est, où l'on
/// regarde, et une pièce touchée y mène.
class _MiniPlan extends StatelessWidget {
  const _MiniPlan({
    required this.house,
    required this.level,
    required this.camera,
    required this.onRoom,
  });
  final FlatHouse house;
  final int level;
  final Camera3 camera;
  final void Function(int level, Room room) onRoom;

  static const _side = 148.0;

  /// Échelle et origine : y vers le haut, comme sur le plan.
  static (double, Offset, Size) _fit(FlatHouse h) {
    final all = [
      for (final (_, p) in h.rooms)
        for (final (x, y) in p) Offset(x, y),
    ];
    var box = Rect.fromPoints(all.first, all.first);
    for (final p in all) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final s = (_side - 16) / math.max(box.width, box.height);
    return (s, box.bottomLeft, Size(box.width * s + 16, box.height * s + 16));
  }

  @override
  Widget build(BuildContext context) {
    final (s, low, size) = _fit(house);
    final c = Theme.of(context).colorScheme;
    return Semantics(
      image: true,
      label: context.l.miniPlan,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final p = d.localPosition;
          final room = house.plan.roomAt(
            Pt(
              fromDouble(low.dx + (p.dx - 8) / s),
              fromDouble(low.dy - (p.dy - 8) / s),
            ),
          );
          if (room == null) return;
          final (i, own) = house.origin(room.id);
          onRoom(i, own);
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: .86),
            borderRadius: BorderRadius.circular(12),
          ),
          child: CustomPaint(
            size: size,
            painter: _MiniPainter(house, level, camera, s, low, c),
          ),
        ),
      ),
    );
  }
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(
    this.house,
    this.level,
    this.camera,
    this.scale,
    this.low,
    this.colors,
  );
  final FlatHouse house;
  final int level;
  final Camera3 camera;
  final double scale;
  final Offset low;
  final ColorScheme colors;

  Offset _at(double x, double y) =>
      Offset((x - low.dx) * scale + 8, (low.dy - y) * scale + 8);

  @override
  void paint(Canvas canvas, Size size) {
    final (dx, dy) = house.shifts[level];
    final x = camera.target.x + dx, y = camera.target.y + dy;
    final here = house.plan.roomAt(Pt(fromDouble(x), fromDouble(y)))?.id;
    for (final (r, p) in house.rooms) {
      final path = Path()
        ..addPolygon([for (final (x, y) in p) _at(x, y)], true);
      canvas
        ..drawPath(
          path,
          Paint()
            ..color = r.id == here
                ? colors.primaryContainer
                : colors.surfaceContainerHighest,
        )
        ..drawPath(
          path,
          Paint()
            ..color = colors.onSurface
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
    }
    final p = _at(x, y);
    // Cône du regard : x' = -sin(yaw), y' = cos(yaw), y vers le haut.
    final way = math.atan2(-math.cos(camera.yaw), -math.sin(camera.yaw));
    canvas
      ..drawPath(
        Path()
          ..moveTo(p.dx, p.dy)
          ..arcTo(Rect.fromCircle(center: p, radius: 20), way - .5, 1, false)
          ..close(),
        Paint()..color = colors.primary.withValues(alpha: .35),
      )
      ..drawCircle(p, 5, Paint()..color = colors.surface)
      ..drawCircle(p, 4, Paint()..color = colors.primary);
  }

  @override
  bool shouldRepaint(_MiniPainter o) =>
      o.camera != camera || o.house != house || o.colors != colors;
}
