import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../application/real_render.dart';
import '../data/repository.dart';
import 'format.dart';
import 'house_sheets.dart';
import 'plan_canvas.dart';
import 'real_view.dart';
import 'scene3d.dart';
import 'share_shot.dart';
import 'widgets.dart';

/// Ce qui est affiché de la maison.
@immutable
class HouseView {
  const HouseView({this.top, this.roofs = true, this.ground = true});

  /// Dernier niveau montré; `null` = toute la maison.
  final String? top;
  final bool roofs;

  /// Terrain en place : les sous-sols sont enterrés.
  final bool ground;

  @override
  bool operator ==(Object other) =>
      other is HouseView &&
      other.top == top &&
      other.roofs == roofs &&
      other.ground == ground;
  @override
  int get hashCode => Object.hash(top, roofs, ground);
}

/// Maison prête à peindre, tranche par tranche.
class HouseScene {
  HouseScene(this.building, this.view, [HouseScene? old])
    : slices = houseSlices(
        building,
        top: _top(building, view),
        roofs: view.roofs && view.top == null,
        basements: !view.ground || _buried(building, view),
      ) {
    for (final s in slices) {
      final before = old?.scenes[s.level.id];
      scenes[s.level.id] = Scene3.finish(
        s.level.plan,
        before?.plan == s.level.plan ? null : before,
        s.wells,
        s.shell,
      );
    }
  }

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
  final List<HouseSlice> slices;
  final Map<String, Scene3> scenes = {};

  /// Réseaux des niveaux affichés, avec la hauteur de chacun.
  late final List<(double, Networks)> networks = () {
    final all = houseNetworks(building);
    return [
      for (final s in slices) (s.base, all[building.indexOf(s.level.id)]),
    ];
  }();

  /// La maison est ouverte par le dessus : murs avant escamotés.
  bool get open => view.top != null || !view.roofs;
  bool get grass => view.ground && !slices.any((s) => s.level.basement);

  Camera3 fit(double aspect) => Camera3.around(
    [
      for (final s in slices)
        (
          s.level.plan,
          s.base,
          s.base +
              s.level.plan.ceiling.toDouble() +
              (s == slices.last && !open ? 1.2 : 0),
        ),
    ],
    pitch: open ? .8 : .32,
    aspect: aspect,
  );

  /// Même maison pour le rendu réaliste, dans le repère du dernier niveau.
  RealSubject subject(Camera3 c) {
    final last = slices.last, z = last.base;
    return RealSubject(
      last.level.plan,
      hidden: open
          ? scenes[last.level.id]!.cutWalls(c.eye - V3(0, 0, z))
          : const {},
      others: _others,
      extra: _extra,
      mood: realSettings.mood,
      lights: realSettings.lights,
    );
  }

  late final _others = [
    for (final s in slices)
      if (s != slices.last) (s.level.plan, s.base - slices.last.base),
  ];
  late final _extra = [
    for (final s in slices)
      if (s.shell.isNotEmpty) (s.shell, s.base - slices.last.base),
  ];
}

class HousePage extends ConsumerStatefulWidget {
  const HousePage({super.key, required this.projectId});
  final String projectId;
  @override
  ConsumerState<HousePage> createState() => _HousePageState();
}

class _HousePageState extends ConsumerState<HousePage> {
  HouseView _view = const HouseView();
  HouseScene? _scene;
  String _key = '';
  Camera3? _camera;
  RealSubject? _subject;
  Size _size = Size.zero;
  bool _real = false, _wired = false;
  double _zoom = 1;
  final _shot = GlobalKey();

  HouseScene? _build(ProjectBundle b) {
    final key = [
      for (final p in b.plans) ...[p.id, p.name, p.document],
    ].join('|');
    if (_scene != null && key == _key && _scene!.view == _view) return _scene;
    final building = key == _key && _scene != null
        ? _scene!.building
        : Building([for (final p in b.plans) (p.id, p.name, p.plan)]);
    _key = key;
    if (building.levels.isEmpty) return _scene = null;
    if (_view.top != null && building.indexOf(_view.top!) < 0) {
      _view = const HouseView();
    }
    return _scene = HouseScene(building, _view, _scene);
  }

  void _show(HouseView v) => setState(() {
    _view = v;
    _camera = null;
  });

  RealSubject _real3(HouseScene s) {
    final next = s.subject(_camera!);
    return _subject != null && _subject!.same(next) && _subject!.sees(next)
        ? _subject!
        : _subject = next;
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
                  _bar(context, b, scene),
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
        final camera = _camera ??= scene.fit(aspect);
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
            Positioned(
              left: 8,
              top: 8,
              right: 64,
              child: RealSwitch(
                real: _real,
                onChanged: (v) => setState(() {
                  _real = v;
                  if (v) _wired = false;
                }),
              ),
            ),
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
                    IconButton(
                      tooltip: l.showRoof,
                      isSelected: _view.roofs && _view.top == null,
                      icon: const Icon(Icons.roofing),
                      onPressed: () => _show(
                        HouseView(
                          roofs: !(_view.roofs && _view.top == null),
                          ground: _view.ground,
                        ),
                      ),
                    ),
                    if (scene.building.levels.any((x) => x.basement))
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
                  ChoiceChip(
                    label: Text(l.wholeHouse),
                    selected: _view.top == null,
                    onSelected: (_) => _show(HouseView(ground: _view.ground)),
                  ),
                  for (final x in building.levels.reversed)
                    ChoiceChip(
                      label: Text(x.name),
                      selected: _view.top == x.id,
                      onSelected: (_) =>
                          _show(HouseView(top: x.id, ground: _view.ground)),
                    ),
                  IconButton(
                    tooltip: l.addLevel,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => addLevel(context, ref, b),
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
  });
  final HouseScene house;
  final Camera3 camera;
  final bool dark;

  /// Montrer câbles, tuyaux et conduits à travers les murs.
  final bool networks;

  @override
  void paint(Canvas canvas, Size size) {
    final slices = house.slices, z = camera.eye.z;
    var own = 0;
    for (var i = 0; i < slices.length; i++) {
      if (slices[i].base <= z) own = i;
    }
    _sky(canvas, size);
    if (house.grass) _lawn(canvas, size);
    for (final i in [
      for (var i = 0; i < own; i++) i,
      for (var i = slices.length - 1; i > own; i--) i,
      own,
    ]) {
      final s = slices[i];
      Scene3Painter(
        scene: house.scenes[s.level.id]!,
        camera: camera.copyWith(target: camera.target - V3(0, 0, s.base)),
        selected: const {},
        accent: const Color(0xFFE0702E),
        dark: dark,
        cut: house.open && i == slices.length - 1,
        backdrop: false,
      ).paint(canvas, size);
    }
    if (networks) _networks(canvas, size);
  }

  void _networks(Canvas canvas, Size size) {
    final f = camera.focal(size) / camera.distance;
    for (final (base, n) in house.networks) {
      for (final r in n.runs) {
        V3 at(Pt p, Rational z) =>
            V3(p.x.toDouble(), p.y.toDouble(), base + z.toDouble());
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
          ?c.project(V3(q.x.toDouble() + .5, q.y.toDouble() + .5, 0), size),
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
