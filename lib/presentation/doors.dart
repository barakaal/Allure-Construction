import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'scene3d.dart';

/// Porte ou fenêtre d'un niveau affiché. [base] : hauteur de son plancher dans
/// la scène.
@immutable
class DoorAt {
  const DoorAt(this.plan, this.opening, [this.base = 0]);
  final Plan plan;
  final Opening opening;
  final double base;
  String get ref => leafRef(base, opening.id);
}

/// Portes et fenêtres ouvertes pendant la visite. Le plan n'est jamais
/// modifié : tout se referme en quittant la visite.
class DoorSwing extends ChangeNotifier {
  DoorSwing(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }
  late final Ticker _ticker;

  /// Vrai si l'appareil demande moins d'animations.
  bool still = false;
  final _at = <String, double>{}, _goal = <String, double>{};
  Duration _last = Duration.zero;

  /// Ouverture de chaque vantail, de 0 à 1, par [leafRef]. Une nouvelle
  /// instance à chaque mouvement, la même sinon.
  Map<String, double> open = const {};

  /// Les mêmes, par identifiant, pour le niveau [base].
  Map<String, double> level(double base) {
    if (!identical(_seen, open)) {
      _seen = open;
      _levels.clear();
    }
    return _levels[base] ??= () {
      final head = leafRef(base, '');
      return {
        for (final e in open.entries)
          if (e.key.startsWith(head)) e.key.substring(head.length): e.value,
      };
    }();
  }

  Map<String, double> _seen = const {};
  final _levels = <double, Map<String, double>>{};

  bool isOpen(DoorAt d) => (_goal[d.ref] ?? 0) > 0;

  void toggle(DoorAt d) => _move(d, !isOpen(d));

  void _move(DoorAt d, bool on) {
    if (leafCount(d.opening) == 0) return;
    _goal[d.ref] = on ? 1 : 0;
    if (still) {
      _at[d.ref] = on ? 1 : 0;
      _publish();
      return;
    }
    _at[d.ref] ??= 0;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Le visiteur est allé de [from] à [to] : la porte qui est juste devant lui
  /// s'ouvre. Une porte refermée derrière lui le reste.
  void walked(Plan plan, double base, V3 from, V3 to) {
    final dx = to.x - from.x, dy = to.y - from.y;
    final l = math.sqrt(dx * dx + dy * dy);
    if (l < 1e-4) return;
    final k = _ahead / l;
    // Depuis le point de départ : un grand pas ne saute pas la porte.
    final o = doorAhead(plan, from.x, from.y, dx + dx * k, dy + dy * k);
    if (o == null) return;
    final d = DoorAt(plan, o, base);
    if (!isOpen(d)) _move(d, true);
  }

  /// Distance à laquelle une porte s'ouvre, en mètres.
  static const _ahead = 1.3;

  void closeAll() {
    _ticker.stop();
    _at.clear();
    _goal.clear();
    if (open.isNotEmpty) _publish();
  }

  void _tick(Duration t) {
    final dt = math.min(.05, (t - _last).inMicroseconds / 1e6);
    _last = t;
    var busy = false;
    for (final e in _goal.entries) {
      final now = _at[e.key]!, d = e.value - now;
      if (d == 0) continue;
      // Un peu plus de sept dixièmes de seconde pour s'ouvrir.
      final next = now + d.sign * math.min(d.abs(), dt / .72);
      _at[e.key] = next;
      if (next != e.value) busy = true;
    }
    if (!busy) _ticker.stop();
    _publish();
  }

  void _publish() {
    open = {
      for (final e in _at.entries)
        if (e.value > 0) e.key: Curves.easeInOutCubic.transform(e.value),
    };
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Porte ou fenêtre devant le visiteur, assez près pour la toucher.
DoorAt? doorInSight(Plan plan, Camera3 c, [double base = 0]) {
  final e = c.target;
  final room = plan.roomAt(Pt(fromDouble(e.x), fromDouble(e.y)));
  if (room == null) return null;
  final ax = -math.sin(c.yaw), ay = math.cos(c.yaw);
  DoorAt? best;
  var least = 3.2;
  for (final w in plan.wallsOf(room)) {
    final a = plan.start(w), u = (plan.end(w) - a).unit;
    for (final o in plan.openingsOf(w.id)) {
      if (leafCount(o) == 0) continue;
      final m = a + u * (o.offset + o.width / rat(2));
      final x = m.x.toDouble() - e.x, y = m.y.toDouble() - e.y;
      final d = math.sqrt(x * x + y * y);
      // Tout près, elle peut être un peu de côté.
      if (d >= least || x * ax + y * ay < d * (d < 1 ? .2 : .78)) continue;
      (best, least) = (DoorAt(plan, o, base), d);
    }
  }
  return best;
}

/// Bouton qui ouvre ou ferme ce qui se trouve devant soi.
class DoorButton extends StatelessWidget {
  const DoorButton({super.key, required this.swing, required this.door});
  final DoorSwing swing;
  final DoorAt door;

  @override
  Widget build(BuildContext context) {
    final l = context.l, on = swing.isOpen(door);
    final window = door.opening.kind == OpeningKind.window;
    return FilledButton.tonalIcon(
      onPressed: () => swing.toggle(door),
      icon: Icon(
        window
            ? (on ? Icons.window : Icons.window_outlined)
            : (on ? Icons.meeting_room : Icons.door_front_door_outlined),
      ),
      label: Text(
        window
            ? (on ? l.closeWindow : l.openWindow)
            : (on ? l.closeDoor : l.openDoor),
      ),
    );
  }
}
