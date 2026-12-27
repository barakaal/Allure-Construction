import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:allure_construction/presentation/house_page.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_construction/presentation/walk.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'houses.dart';

const _size = Size(480, 420);

/// Faces d'une maison dans l'ordre où elles sont peintes, à leur hauteur.
List<(Face3, double)> painted(HouseScene h, Camera3 c) {
  final slices = h.slices, z = c.eye.z;
  var own = 0;
  for (var i = 0; i < slices.length; i++) {
    if (h.baseOf(slices[i]) <= z) own = i;
  }
  final out = <(Face3, double)>[];
  if (h.footings case final f? when z > h.grade) {
    final eye = c.eye - V3(0, 0, h.footingsBase);
    out.addAll([
      for (final x in f.ordered(eye, (_) => true)) (x, h.footingsBase),
    ]);
  }
  for (final i in [
    for (var i = 0; i < own; i++) i,
    for (var i = slices.length - 1; i > own; i--) i,
    own,
  ]) {
    final s = h.scenes[slices[i].level.id]!, b = h.baseOf(slices[i]);
    final cam = c.copyWith(target: c.target - V3(0, 0, b)), eye = cam.eye;
    final visible = Scene3Painter.visibility(
      s,
      cam,
      cut: h.open && (h.view.apart || i == slices.length - 1),
    );
    out.addAll([
      for (final f in s.below.fromEye(eye, visible: visible)) (f, b),
      if (eye.z > 0)
        for (final f in s.floors) (f, b),
      for (final f in s.ordered(eye, visible)) (f, b),
    ]);
  }
  return out;
}

/// Distance le long du rayon, ou `null`; contour simple quelconque.
double? hit(Face3 f, V3 eye, V3 dir) {
  final n = f.normal, d = n.dot(dir);
  if (d >= -1e-12) return null;
  final t = n.dot(f.points.first - eye) / d;
  if (t < Camera3.near) return null;
  final q = eye + dir * t;
  final ax = n.x.abs(), ay = n.y.abs(), az = n.z.abs();
  (double, double) flat(V3 v) => az >= ax && az >= ay
      ? (v.x, v.y)
      : ax >= ay
      ? (v.y, v.z)
      : (v.x, v.z);
  final (x, y) = flat(q);
  var inside = false;
  final p = [for (final v in f.points) flat(v)];
  for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
    if ((p[i].$2 > y) != (p[j].$2 > y) &&
        x <
            (p[j].$1 - p[i].$1) * (y - p[i].$2) / (p[j].$2 - p[i].$2) +
                p[i].$1) {
      inside = !inside;
    }
  }
  return inside ? t : null;
}

/// Part des rayons où la dernière face peinte n'est pas la plus proche.
(double, String) wrong(HouseScene h, Camera3 c) {
  final faces = painted(h, c), why = <String, int>{};
  var bad = 0, all = 0;
  for (var y = 5.0; y < _size.height; y += 13) {
    for (var x = 5.0; x < _size.width; x += 13) {
      final dir = c.ray(Offset(x, y), _size);
      double? last, near;
      Face3? top, first;
      for (final (f, b) in faces) {
        final t = hit(f, c.eye - V3(0, 0, b), dir);
        if (t == null) continue;
        (last, top) = (t, f);
        if (near == null || t < near) (near, first) = (t, f);
      }
      if (last == null) continue;
      all++;
      if ((last - near!) * dir.length > .03) {
        bad++;
        final k =
            '${top!.kind.name}/${top.ref} sur ${first!.kind.name}/${first.ref}';
        why[k] = (why[k] ?? 0) + 1;
      }
    }
  }
  final worst = why.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return (
    all == 0 ? 0 : bad / all,
    worst.take(3).map((e) => '${e.value}× ${e.key}').join('; '),
  );
}

/// Une face est peinte en éventail : elle doit être convexe.
bool convex(Face3 f) {
  final n = f.normal, p = f.points;
  if (n.length < 1e-9) return true;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length], c = p[(i + 2) % p.length];
    if ((b - a).cross(c - b).dot(n) < -1e-7 * n.length) return false;
  }
  return true;
}

Set<String> _bent(HouseScene h, String view) => {
  for (final s in [...h.scenes.values, ?h.footings])
    for (final f in s.faces)
      if (!convex(f)) '$view : face non convexe ${f.kind.name}/${f.ref}',
};

void main() {
  final shots = Platform.environment['ALLURE_SHOTS'];
  for (final MapEntry(key: name, value: make) in houses.entries) {
    testWidgets('maison « $name » : rien ne passe devant ce qui le cache', (
      t,
    ) async {
      final b = make(), problems = <String>[];
      final views = <String, HouseView>{
        'entiere': const HouseView(),
        'ouverte': const HouseView(roofs: false),
        'ecartee': const HouseView(apart: true),
        for (final l in b.levels) 'jusqu_a_${l.id}': HouseView(top: l.id),
        if (b.foundation != null || b.levels.any((l) => l.basement))
          'sans_terrain': const HouseView(ground: false),
      };
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
      const looks = [(-.6, null), (2.4, .12), (.9, 1.2), (-2.2, .5)];
      for (final (row, e) in views.entries.indexed) {
        final h = HouseScene(b, e.value);
        problems.addAll(_bent(h, e.key));
        final base = e.value.apart
            ? h.fill(_size.height / _size.width, _size)
            : h.fit(_size.height / _size.width);
        for (final (col, (yaw, pitch)) in looks.indexed) {
          final c = base.copyWith(yaw: yaw, pitch: pitch);
          final (share, why) = wrong(h, c);
          if (share > .002) {
            problems.add(
              '${e.key} vue $col : ${(share * 100).toStringAsFixed(1)} % ($why)',
            );
          }
          canvas
            ..save()
            ..translate(col * _size.width, row * _size.height)
            ..clipRect(Offset.zero & _size);
          HousePainter(h, c, dark: false).paint(canvas, _size);
          canvas.restore();
        }
      }
      // Visite : chaque pièce, quatre regards.
      final h = HouseScene(b, HouseView.visit);
      problems.addAll(_bent(h, 'visite'));
      var row = views.length;
      for (final l in b.levels) {
        for (final r in l.plan.rooms.values) {
          final start = enterRoom(l.plan, r, l.base.toDouble());
          for (var k = 0; k < 4; k++) {
            final c = start.copyWith(yaw: start.yaw + k * math.pi / 2 + .3);
            final (share, why) = wrong(h, c);
            if (share > .002) {
              problems.add(
                'visite ${l.id}/${r.name} vue $k : '
                '${(share * 100).toStringAsFixed(1)} % ($why)',
              );
            }
            canvas
              ..save()
              ..translate(k * _size.width, row * _size.height)
              ..clipRect(Offset.zero & _size);
            HousePainter(h, c, dark: false).paint(canvas, _size);
            canvas.restore();
          }
          row++;
        }
      }
      if (shots != null) {
        await t.runAsync(() async {
          final image = await recorder.endRecording().toImage(
            (_size.width * 4).toInt(),
            (_size.height * row).toInt(),
          );
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$shots/maison_$name.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      expect(problems.join('\n'), isEmpty);
    });
  }
}
