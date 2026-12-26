import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// La scène suit toujours le doigt.
void main() {
  const size = Size(400, 700);
  for (final yaw in [-2.5, -.6, 0.0, 1.0, 3.0]) {
    final c = Camera3(
      target: const V3(2, 3, 0),
      distance: 12,
      yaw: yaw,
      pitch: .6,
    );
    // Point du sol du côté de l'observateur.
    final near = c.target + V3(c.toEye.x, c.toEye.y, 0) * 2;

    Offset move(Camera3 after, V3 p) =>
        after.project(p, size)! - c.project(p, size)!;

    test('orbite $yaw : la face proche va dans le sens du doigt', () {
      expect(move(c.orbit(const Offset(20, 0)), near).dx, greaterThan(1));
      expect(move(c.orbit(const Offset(-20, 0)), near).dx, lessThan(-1));
      expect(move(c.orbit(const Offset(0, 20)), near).dy, greaterThan(1));
      expect(move(c.orbit(const Offset(0, -20)), near).dy, lessThan(-1));
    });

    test('deux doigts $yaw : le plan glisse avec eux', () {
      expect(
        move(c.pan(const Offset(20, 0), size), c.target).dx,
        closeTo(20, 1),
      );
      expect(
        move(c.pan(const Offset(0, 20), size), c.target).dy,
        greaterThan(10),
      );
    });

    test('visite $yaw : ce qu’on regarde suit le doigt', () {
      final w = Camera3(target: const V3(0, 0, 1.6), yaw: yaw, walking: true);
      final ahead = w.eye - w.toEye * 4;
      Offset at(Camera3 k) => k.project(ahead, size)!;
      expect(at(w.orbit(const Offset(20, 0))).dx, greaterThan(at(w).dx));
      expect(at(w.orbit(const Offset(0, 20))).dy, greaterThan(at(w).dy));
    });
  }
}
