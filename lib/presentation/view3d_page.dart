import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'widgets.dart';

/// Vue 3D simplifiée, extrudée du plan 2D : finition ou structure.
class View3dPage extends ConsumerStatefulWidget {
  const View3dPage({super.key, required this.planId});
  final String planId;
  @override
  ConsumerState<View3dPage> createState() => _View3dPageState();
}

class _View3dPageState extends ConsumerState<View3dPage> {
  bool _structure = false;
  double _yaw = -0.6, _pitch = 0.85, _zoom = 1, _lastScale = 1;
  Offset _pan = Offset.zero;

  // Le maillage dépend du plan et du mode, pas de la caméra.
  late final Future<Plan?> _plan = ref
      .read(repositoryProvider)
      .loadPlan(widget.planId)
      .then((r) => r?.plan);
  final _meshes = <bool, _Mesh>{};
  Bi? _error;

  _Mesh _mesh(Plan plan) => _meshes[_structure] ??= () {
    try {
      _error = null;
      return _Mesh(_structure ? _framing(plan) : finishMesh(plan));
    } on EngineException catch (e) {
      _error = e.message;
      return _Mesh(finishMesh(plan));
    }
  }();

  static List<Face3> _framing(Plan plan) {
    final p = Params.validate(framingCommonParams, const {});
    return structureMesh(
      plan,
      (w) => framePlanWall(plan, w, p),
      memberDepth: Quantity.of('7/2', Unit.inch),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.view3d)),
      body: SafeArea(
        child: FutureBuilder(
          future: _plan,
          builder: (context, snap) {
            final plan = snap.data;
            if (plan == null) {
              return Center(
                child: snap.connectionState == ConnectionState.done
                    ? Text(l.planMissing)
                    : const CircularProgressIndicator(),
              );
            }
            final mesh = _mesh(plan);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, label: Text(l.finishView)),
                      ButtonSegment(value: true, label: Text(l.structureView)),
                    ],
                    selected: {_structure},
                    onSelectionChanged: (v) =>
                        setState(() => _structure = v.single),
                  ),
                ),
                if (_structure)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Notice(
                      _error == null ? l.structureNotice : context.bi(_error!),
                      icon: Icons.warning_amber,
                      error: _error != null,
                    ),
                  ),
                Expanded(
                  child: Semantics(
                    label: l.view3dLabel(plan.rooms.length, plan.walls.length),
                    image: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (_) => _lastScale = 1,
                      onScaleUpdate: (d) => setState(() {
                        if (d.pointerCount > 1) {
                          _zoom = (_zoom * d.scale / _lastScale).clamp(0.3, 8);
                          _lastScale = d.scale;
                          _pan += d.focalPointDelta;
                        } else {
                          _yaw += d.focalPointDelta.dx * 0.01;
                          _pitch = (_pitch + d.focalPointDelta.dy * 0.01).clamp(
                            0.1,
                            math.pi / 2,
                          );
                        }
                      }),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _MeshPainter(mesh, _yaw, _pitch, _zoom, _pan),
                      ),
                    ),
                  ),
                ),
                OverflowBar(
                  alignment: MainAxisAlignment.center,
                  children: [
                    for (final (icon, text, f) in [
                      (Icons.rotate_left, l.rotateLeft, () => _yaw -= 0.3),
                      (Icons.rotate_right, l.rotateRight, () => _yaw += 0.3),
                      (
                        Icons.zoom_in,
                        l.zoomIn,
                        () => _zoom = math.min(8, _zoom * 1.25),
                      ),
                      (
                        Icons.zoom_out,
                        l.zoomOut,
                        () => _zoom = math.max(0.3, _zoom / 1.25),
                      ),
                    ])
                      IconButton(
                        tooltip: text,
                        icon: Icon(icon),
                        onPressed: () => setState(f),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    l.view3dNotice,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Faces préparées : arbre de tri exact, centre et rayon pour le cadrage.
class _Mesh {
  _Mesh(List<Face3> source)
    : floors = source.where((f) => f.kind == FaceKind.floor).toList(),
      solids = BspTree(source.where((f) => f.kind != FaceKind.floor)) {
    final all = source.expand((f) => f.points);
    if (all.isEmpty) return;
    double lo(double Function(V3) k) => all.map(k).reduce(math.min);
    double hi(double Function(V3) k) => all.map(k).reduce(math.max);
    final x0 = lo((p) => p.x), x1 = hi((p) => p.x);
    final y0 = lo((p) => p.y), y1 = hi((p) => p.y), z1 = hi((p) => p.z);
    center = V3((x0 + x1) / 2, (y0 + y1) / 2, z1 / 2);
    radius = V3(x1 - x0, y1 - y0, z1).length / 2;
  }

  final List<Face3> floors;
  final BspTree solids;
  V3 center = const V3(0, 0, 0);
  double radius = 1;
}

extension on V3 {
  double get length => math.sqrt(dot(this));
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.mesh, this.yaw, this.pitch, this.zoom, this.pan);
  final _Mesh mesh;
  final double yaw, pitch, zoom;
  final Offset pan;

  static const _light = V3(0.35, -0.55, 0.76);

  static Color _base(Face3 f) => switch (f.kind) {
    FaceKind.floor => const Color(0xFFC9A877),
    FaceKind.wall => const Color(0xFFE9EDF1),
    FaceKind.wallEdge => const Color(0xFFB4BFCA),
    FaceKind.glass => const Color(0xFF7FB6D9),
    FaceKind.door => const Color(0xFF8A5A34),
    FaceKind.member => switch (f.member) {
      MemberKind.header => const Color(0xFFD9822B),
      MemberKind.king || MemberKind.jack => const Color(0xFFE0B06A),
      MemberKind.bottomPlate ||
      MemberKind.topPlate ||
      MemberKind.sill => const Color(0xFFCDA35E),
      _ => const Color(0xFFEBCB92),
    },
  };

  static Color _shade(Face3 f) {
    final n = f.normal, k = n.length;
    final light = k == 0 ? 0.0 : math.max(0.0, n.dot(_light) / k);
    return Color.lerp(Colors.black, _base(f), 0.62 + 0.38 * light)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..drawColor(const Color(0xFF223548), BlendMode.src);
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    // Caméra orthographique : axe vers l'observateur.
    final toEye = V3(sy * cp, -cy * cp, sp);
    final scale = size.shortestSide / 2.1 / mesh.radius * zoom;
    Offset project(V3 p) {
      final q = p - mesh.center;
      final x = q.x * cy + q.y * sy;
      final up = (-q.x * sy + q.y * cy) * sp + q.z * cp;
      return Offset(
        size.width / 2 + pan.dx + x * scale,
        size.height / 2 + pan.dy - up * scale,
      );
    }

    for (final f in mesh.floors) {
      canvas.drawPath(
        Path()..addPolygon(f.points.map(project).toList(), true),
        Paint()..color = _shade(f),
      );
    }
    final positions = <double>[], colors = <int>[];
    for (final f in mesh.solids.backToFront(toEye)) {
      final p = f.points.map(project).toList();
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

  @override
  bool shouldRepaint(_MeshPainter o) =>
      o.mesh != mesh ||
      o.yaw != yaw ||
      o.pitch != pitch ||
      o.zoom != zoom ||
      o.pan != pan;
}
