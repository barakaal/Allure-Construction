import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:allure_engine/allure_engine.dart';

import 'real_render.dart' show RealSubject;

/// Lumière d'une scène, prête pour la puce graphique. Elle ne dépend pas du
/// point de vue : la caméra bouge sans rien recalculer.
class BakedLight {
  const BakedLight(
    this.job,
    this.light,
    this.map,
    this.probes,
    this.done, {
    this.scene,
  });
  final int job;

  /// Lumière indirecte de chaque sommet (3 par sommet), ou sa place dans la
  /// carte : u, v, puis -1.
  final Float32List light;

  /// Carte de lumière des grandes faces, en demi-précision (4 par point).
  final Uint16List map;

  /// Points témoins pour régler l'exposition : position (3), normale (3),
  /// réflectance (3) et lumière totale (3).
  final Float32List probes;

  /// Avancement de 0 à 1.
  final double done;

  /// Maillage, joint au premier envoi de chaque scène.
  final BakedScene? scene;
}

class BakedScene {
  const BakedScene(
    this.vertices,
    this.index,
    this.ranges,
    this.low,
    this.high, {
    required this.mapSize,
    required this.rooms,
    required this.closed,
    required this.lamps,
    required this.mood,
    required this.sun,
  });
  final Float32List vertices;
  final Uint32List index;
  final List<MeshRange> ranges;
  final V3 low, high;

  /// Largeur et hauteur de la carte de lumière.
  final (int, int) mapSize;

  /// Boîte intérieure de chaque pièce : bas (3), haut (3).
  final List<(V3, V3)> rooms;
  final bool closed, lamps;
  final Mood mood;

  /// Force et direction du soleil.
  final (double, V3) sun;
}

class _Order {
  const _Order(this.id, this.subject);
  final int id;
  final RealSubject subject;
}

/// Prépare la scène et sa lumière en arrière-plan : un premier résultat
/// presque aussitôt, puis des versions de plus en plus fines.
class RealBake {
  RealBake._(this._isolate, this._to, this._from, this.results);

  static Future<RealBake> start() async {
    final from = ReceivePort(), ready = Completer<SendPort>();
    final out = StreamController<BakedLight>.broadcast();
    from.listen((m) {
      if (m is SendPort) ready.complete(m);
      if (m is BakedLight) out.add(m);
    }, onDone: out.close);
    final cores = Platform.numberOfProcessors;
    final isolate = await Isolate.spawn(_lead, (
      from.sendPort,
      (cores - 2).clamp(1, 6),
    ));
    return RealBake._(isolate, await ready.future, from, out.stream);
  }

  final Isolate _isolate;
  final SendPort _to;
  final ReceivePort _from;
  final Stream<BakedLight> results;
  int _id = 0;

  /// Demande une nouvelle scène; la précédente est abandonnée.
  int bake(RealSubject subject) {
    _to.send(_Order(++_id, subject));
    return _id;
  }

  void dispose() {
    _to.send(null);
    _from.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }

  /// Tirages par cellule et adoucissement (m) de chaque passe.
  /// La première suit les rayons de rebond en rebond; les suivantes relisent
  /// la lumière déjà trouvée ([LightCache]), presque sans grain.
  static const _passes = [(4, 1.2), (16, .7), (32, .5), (48, .4), (80, .35)];

  /// Point de vue sans objet : seule la lumière compte ici.
  static const _nowhere = TraceView(
    V3(0, 0, 1),
    V3(1, 0, 0),
    V3(0, 0, 1),
    V3(0, 1, 0),
    1,
  );

  static Future<void> _lead((SendPort, int) init) async {
    final (up, count) = init;
    final rx = ReceivePort();
    final crew = <SendPort>[], team = <Isolate>[];
    RealSubject? last;
    RealMesh? mesh;
    TraceScene? scene;
    var known = <int, (double, double, double)>{};
    var sum = Float32List(0), weight = 0.0;
    var trust = Float32List(0), deep = Float32List(0);
    var most = Float32List(0), shown = Float32List(0);
    var from = 0;
    var id = -1, pass = 0, waiting = 0, sent = false;
    var picks = Int32List(0), suns = Float32List(0), tones = Float32List(0);

    void next() {
      waiting = crew.length;
      for (var i = 0; i < crew.length; i++) {
        crew[i].send((
          id,
          (pass, from),
          _passes[pass].$1,
          i,
          crew.length,
          most,
          pass == 0 ? null : shown,
        ));
      }
    }

    /// Développe la somme en lumière par sommet et l'envoie.
    void report(double reach, double done) {
      final m = mesh!, s = scene!;
      final raw = Float32List(sum.length), k = 1 / weight;
      for (var i = 0; i < raw.length; i++) {
        raw[i] = sum[i] * k;
      }
      final cells = shown = m.soften(raw, reach, trust);
      // Les premiers jets, plus grenus, sont lissés plus largement.
      final map = m.chart(cells, trust, wide: math.max(1, reach * 2));
      final light = m.spread(cells);
      for (var i = 0; i < most.length; i++) {
        // Au plus quinze fois la clarté du lieu.
        final l = cells[i * 3] + cells[i * 3 + 1] + cells[i * 3 + 2];
        most[i] = (l * 5).clamp(.004, 4);
      }
      final probes = Float32List(picks.length * 12);
      final (power, _) = Tracer(s, _nowhere, 1, 1).sun;
      final warm = s.mood == Mood.evening;
      for (var i = 0; i < picks.length; i++) {
        final c = picks[i], sun = suns[i] * power;
        final color = tones[i].toInt();
        for (var a = 0; a < 6; a++) {
          probes[i * 12 + a] = m.cells[c * 6 + a];
        }
        for (var a = 0; a < 3; a++) {
          final q = (color >> (8 * a) & 255) / 255;
          probes[i * 12 + 6 + a] = q * q;
          probes[i * 12 + 9 + a] =
              cells[c * 3 + a] +
              sun *
                  (a == 0
                      ? 1
                      : (warm ? const [0, .62, .3] : const [0, .94, .84])[a]);
        }
      }
      up.send(
        BakedLight(
          id,
          light,
          map,
          probes,
          done,
          scene: sent
              ? null
              : BakedScene(
                  m.vertices,
                  m.index,
                  m.ranges,
                  m.low,
                  m.high,
                  mapSize: (m.map.width, m.map.height),
                  rooms: [
                    for (final (k, r) in s.rooms.indexed) _box(r, s.heights[k]),
                  ],
                  closed: s.closed,
                  lamps: s.lamps.isNotEmpty,
                  mood: s.mood,
                  sun: Tracer(s, _nowhere, 1, 1).sun,
                ),
        ),
      );
      sent = true;
    }

    void keep() {
      final m = mesh, s = last;
      if (m == null || s == null || weight == 0) return;
      known = {
        for (var i = 0; i < m.cellCount; i++)
          m.keys[i]: (
            sum[i * 3] / weight,
            sum[i * 3 + 1] / weight,
            sum[i * 3 + 2] / weight,
          ),
      };
    }

    void begin(_Order o) {
      final old = last;
      if (old != null &&
          old.mood == o.subject.mood &&
          old.lights == o.subject.lights &&
          old.closed == o.subject.closed) {
        keep();
      } else {
        known = {};
      }
      id = o.id;
      last = o.subject;
      final s = scene = o.subject.build(), m = mesh = RealMesh.of(s);
      // Quatre mesures voisines sur quatre se partagent les directions : leur
      // moyenne en voit seize fois plus, sans tache d'un endroit à l'autre.
      final w = m.map.width;
      final seeds = Int32List.fromList([
        for (var c = 0; c < m.first; c++) c * 8 + 1,
        for (final at in m.spot) (at % w & 3) + (at ~/ w & 3) * 4 + 1,
      ]);
      for (final c in crew) {
        c.send((s, m.cells, seeds));
      }
      sum = Float32List(m.cellCount * 3);
      trust = Float32List(m.cellCount)..fillRange(0, m.cellCount, 1);
      deep = Float32List(m.cellCount);
      most = Float32List(m.cellCount)..fillRange(0, m.cellCount, 4);
      weight = 0;
      pass = from = 0;
      sent = false;
      // Points témoins : au hasard, mais toujours les mêmes.
      final rng = math.Random(7), t = Tracer(s, _nowhere, 1, 1);
      (picks, tones) = _witnesses(m, rng);
      suns = Float32List.fromList([
        for (final c in picks) t.sunAt(_at(m, c, 0), _at(m, c, 3)),
      ]);
      if (known.isNotEmpty) {
        // Seul ce qui a changé manque : le reste garde sa lumière.
        var r = 0.0, g = 0.0, b = 0.0;
        for (final (x, y, z) in known.values) {
          r += x;
          g += y;
          b += z;
        }
        final k = 1 / known.length;
        const trust = 12.0;
        for (var i = 0; i < m.cellCount; i++) {
          final (x, y, z) = known[m.keys[i]] ?? (r * k, g * k, b * k);
          sum[i * 3] = x * trust;
          sum[i * 3 + 1] = y * trust;
          sum[i * 3 + 2] = z * trust;
        }
        weight = trust;
        report(.3, .1);
        pass = 1;
      }
      next();
    }

    _Order? queued;
    var busy = false;
    Future<void> work() async {
      if (busy) return;
      busy = true;
      while (queued != null) {
        // Pendant un déplacement, seule la dernière demande compte.
        await Future<void>.delayed(Duration.zero);
        final o = queued!;
        queued = null;
        begin(o);
      }
      busy = false;
    }

    final started = Completer<void>();
    rx.listen((e) {
      switch (e) {
        case final SendPort p:
          crew.add(p);
          if (crew.length == count) started.complete();
        case final _Order o:
          queued = o;
          for (final c in crew) {
            c.send(o.id);
          }
          unawaited(work());
        case (
          final int job,
          final int step,
          final int first,
          final Float32List part,
        ):
          if (job != id || step != pass || queued != null) return;
          final n = _passes[pass].$1.toDouble(), all = crew.length;
          final m = mesh!;
          for (var i = 0; i * 4 < part.length; i++) {
            final c = first + i * all;
            sum[c * 3] += part[i * 4] * n;
            sum[c * 3 + 1] += part[i * 4 + 1] * n;
            sum[c * 3 + 2] += part[i * 4 + 2] * n;
            // Part enfouie, moyennée sur les passes.
            deep[c] += (part[i * 4 + 3] - deep[c]) / (pass + 1);
            trust[c] = deep[c] > .3 || m.rooms[c] == RealMesh.hidden ? 0 : 1;
          }
          if (--waiting > 0) return;
          weight += n;
          report(_passes[pass].$2, (pass + 1) / _passes.length);
          from += _passes[pass].$1;
          if (pass < 2) {
            // Les deux premiers jets ne servent qu'à nourrir les suivants.
            sum.fillRange(0, sum.length, 0);
            weight = 0;
          }
          if (++pass < _passes.length) next();
        case null:
          for (final t in team) {
            t.kill(priority: Isolate.beforeNextEvent);
          }
          rx.close();
      }
    });
    for (var i = 0; i < count; i++) {
      team.add(await Isolate.spawn(_work, rx.sendPort));
    }
    await started.future;
    up.send(rx.sendPort);
  }

  /// Boîte d'une pièce, d'après son contour et sa hauteur.
  static (V3, V3) _box(Float64List p, (double, double) z) {
    var x0 = 1e30, x1 = -1e30, y0 = 1e30, y1 = -1e30;
    for (var i = 0; i < p.length; i += 2) {
      x0 = math.min(x0, p[i]);
      x1 = math.max(x1, p[i]);
      y0 = math.min(y0, p[i + 1]);
      y1 = math.max(y1, p[i + 1]);
    }
    return (V3(x0, y0, z.$1), V3(x1, y1, z.$2));
  }

  /// Cellules tirées selon l'aire qu'elles couvrent, et leur couleur : un
  /// objet finement maillé ne pèse pas plus lourd qu'un grand mur.
  static (Int32List, Float32List) _witnesses(RealMesh m, math.Random rng) {
    final n = m.index.length ~/ 3, v = m.vertices, extra = m.spot.length;
    final sum = Float64List(n + extra + 1);
    V3 at(int i) {
      final o = m.index[i] * RealMesh.stride;
      return V3(v[o], v[o + 1], v[o + 2]);
    }

    for (var i = 0; i < n; i++) {
      final a = at(i * 3), b = at(i * 3 + 1), c = at(i * 3 + 2);
      // Le terrain lointain, immense, compte à peine plus qu'un pan de mur.
      sum[i + 1] =
          sum[i] +
          (m.cellOf[m.index[i * 3]] < 0
              ? 0
              : math.min(.05, (b - a).cross(c - a).length / 2));
    }
    for (var i = 0; i < extra; i++) {
      final c = m.map.charts[m.map.owner[m.spot[i]]];
      sum[n + i + 1] =
          sum[n + i] +
          (m.rooms[m.first + i] == RealMesh.hidden ? 0 : c.stepX * c.stepY);
    }
    final all = n + extra, count = math.min(all, 1600);
    final cells = Int32List(count), tones = Float32List(count);
    for (var k = 0; k < count; k++) {
      final t = rng.nextDouble() * sum[all];
      var lo = 0, hi = all - 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        sum[mid + 1] < t ? lo = mid + 1 : hi = mid;
      }
      if (lo >= n) {
        cells[k] = m.first + lo - n;
        tones[k] = m.tones[lo - n];
      } else {
        final i = m.index[lo * 3 + rng.nextInt(3)];
        cells[k] = math.max(0, m.cellOf[i]);
        tones[k] = v[i * RealMesh.stride + 6];
      }
    }
    return (cells, tones);
  }

  static V3 _at(RealMesh m, int cell, int o) {
    final c = cell * 6 + o;
    return V3(m.cells[c], m.cells[c + 1], m.cells[c + 2]);
  }

  static void _work(SendPort up) {
    final rx = ReceivePort();
    TraceScene? scene;
    var cells = Float32List(0), seeds = Int32List(0);
    var job = -1;
    rx.listen((m) async {
      switch (m) {
        case (final TraceScene s, final Float32List c, final Int32List d):
          scene = s;
          cells = c;
          seeds = d;
        case final int id:
          job = id;
        case (
          final int id,
          (final int pass, final int from),
          final int samples,
          final int first,
          final int step,
          final Float32List most,
          final Float32List? known,
        ):
          job = id;
          final t = Tracer(scene!, _nowhere, 1, 1), all = cells.length ~/ 6;
          final mine = cells, dice = seeds;
          final cache = known == null
              ? null
              : LightCache(mine, known, t.scene.roomAt);
          final out = Float32List(((all - first + step - 1) ~/ step) * 4);
          for (var i = 0; i * 4 < out.length; i++) {
            final c = first + i * step, o = c * 6;
            final at = V3(mine[o], mine[o + 1], mine[o + 2]);
            final up = V3(mine[o + 3], mine[o + 4], mine[o + 5]);
            final v = cache == null
                ? t.gather(at, up, samples, c * 8 + pass, most: most[c])
                : t.collect(
                    at,
                    up,
                    samples,
                    dice[c],
                    cache,
                    from: from,
                    most: most[c],
                  );
            out[i * 4] = v.x;
            out[i * 4 + 1] = v.y;
            out[i * 4 + 2] = v.z;
            out[i * 4 + 3] = t.buried;
            if (i % 200 == 199) {
              // Laisse passer une nouvelle demande.
              await Future<void>.delayed(Duration.zero);
              if (job != id) return;
            }
          }
          up.send((id, pass, first, out));
      }
    });
    up.send(rx.sendPort);
  }
}
