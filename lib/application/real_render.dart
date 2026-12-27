import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:allure_engine/allure_engine.dart';

/// Ce qu'il faut pour construire la scène, hors du fil d'affichage.
class RealSubject {
  const RealSubject(
    this.plan, {
    this.closed = false,
    this.hidden = const {},
    this.holes = const [],
    this.extra = const [],
    this.others = const [],
    this.mood = Mood.day,
    this.lights,
    this.grade,
    this.pits = const [],
    this.open = const {},
  });
  final Plan plan;
  final bool closed;

  /// Murs escamotés, en vue d'ensemble. Ils dépendent du point de vue, pas de
  /// la scène : la caméra tourne sans rien reconstruire.
  final Set<String> hidden;
  final List<List<(double, double)>> holes;
  final List<(List<Face3>, double)> extra;
  final List<(Plan, double)> others;
  final Mood mood;
  final bool? lights;

  /// Hauteur du terrain; sinon au pied du niveau le plus bas.
  final double? grade;

  /// Sous la maison, l'herbe s'arrête aux murs de fondation.
  final List<List<(double, double)>> pits;

  /// Portes et fenêtres ouvertes, de 0 à 1 (voir [leafRef]). La puce
  /// graphique les déplace; seule l'image calculée les reconstruit.
  final Map<String, double> open;

  TraceScene build() => RealScene.of(
    plan,
    closed: closed,
    holes: holes,
    extra: extra,
    others: others,
    mood: mood,
    lights: lights,
    grade: grade,
    pits: pits,
    open: open,
  );

  bool sees(RealSubject o) =>
      hidden.length == o.hidden.length && hidden.containsAll(o.hidden);

  /// Copie avec d'autres portes ouvertes.
  RealSubject swung(Map<String, double> open) => RealSubject(
    plan,
    closed: closed,
    hidden: hidden,
    holes: holes,
    extra: extra,
    others: others,
    mood: mood,
    lights: lights,
    grade: grade,
    pits: pits,
    open: open,
  );

  /// Place de chaque vantail ouvert, par [leafName].
  Map<String, Pose> get poses => {
    for (final (plan, dz) in [(plan, 0.0), ...others])
      for (final o in plan.openings.values)
        if (open[leafRef(dz, o.id)] case final t?)
          for (final (k, p) in leafPoses(plan, o, t).indexed)
            leafName(leafRef(dz, o.id), k): p.lifted(dz),
  };

  /// Même scène, quel que soit le point de vue.
  bool same(RealSubject o) =>
      identical(plan, o.plan) &&
      closed == o.closed &&
      mood == o.mood &&
      lights == o.lights &&
      grade == o.grade &&
      identical(pits, o.pits) &&
      identical(holes, o.holes) &&
      identical(extra, o.extra) &&
      identical(others, o.others);
}

/// Image en cours d'affinage.
class RealImage {
  const RealImage(
    this.job,
    this.width,
    this.height,
    this.samples,
    this.goal,
    this.rgba,
  );
  final int job, width, height, samples, goal;
  final Uint8List rgba;

  /// Image de mouvement.
  bool get live => goal == 0;
  bool get done => !live && samples >= goal;
}

class _Job {
  const _Job(
    this.id,
    this.view,
    this.hidden,
    this.width,
    this.height,
    this.goal, {
    this.subject,
  });
  final int id, width, height, goal;
  final TraceView view;
  final Set<String> hidden;

  /// Nouvelle scène à construire avant de calculer.
  final RealSubject? subject;

  /// Image de mouvement : vite faite, jamais affinée.
  bool get live => goal == 0;

  _Job on(RealSubject? s) => subject != null || s == null
      ? this
      : _Job(id, view, hidden, width, height, goal, subject: s);
}

class _Stop {
  const _Stop(this.id);
  final int id;
}

/// Calcul d'images réalistes en arrière-plan. Un chef d'équipe construit la
/// scène, additionne les passes de ses ouvriers et développe l'image;
/// l'affichage ne fait que recevoir des pixels.
class RealRender {
  RealRender._(this._isolate, this._to, this._from);

  static Future<RealRender> start() async {
    final from = ReceivePort(), ready = Completer<SendPort>();
    final out = StreamController<RealImage>.broadcast();
    from.listen((m) {
      if (m is SendPort) ready.complete(m);
      if (m is RealImage) out.add(m);
    }, onDone: out.close);
    final cores = Platform.numberOfProcessors;
    final isolate = await Isolate.spawn(_lead, (
      from.sendPort,
      (cores - 2).clamp(1, 6),
    ));
    return RealRender._(isolate, await ready.future, from)
      .._images = out.stream;
  }

  final Isolate _isolate;
  final SendPort _to;
  final ReceivePort _from;
  late final Stream<RealImage> _images;
  Stream<RealImage> get images => _images;

  RealSubject? _subject;
  int _id = 0;

  /// Lance un calcul et renvoie son numéro; le précédent est abandonné.
  int draw(
    RealSubject subject,
    TraceView view, {
    required int width,
    required int height,
    required int goal,
  }) {
    final fresh =
        _subject == null ||
        !_subject!.same(subject) ||
        !identical(_subject!.open, subject.open);
    _subject = subject;
    _to.send(
      _Job(
        ++_id,
        view,
        subject.hidden,
        width,
        height,
        goal,
        subject: fresh ? subject : null,
      ),
    );
    return _id;
  }

  /// Image rapide pendant un mouvement. Celle en cours se termine toujours,
  /// puis seule la dernière demande compte : l'affichage suit sans se vider.
  int follow(RealSubject subject, TraceView view, int width, int height) =>
      draw(subject, view, width: width, height: height, goal: 0);

  void stop() => _to.send(_Stop(++_id));

  void dispose() {
    _to.send(null);
    _from.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }

  static Future<void> _lead((SendPort, int) init) async {
    final (up, count) = init;
    final rx = ReceivePort();
    final crew = <SendPort>[], team = <Isolate>[];
    TraceScene? scene;
    _Job? job, next;
    TraceFrame? sum;
    var shown = 0, coarse = false;
    // Points par image de mouvement, réglés sur la vitesse de l'appareil.
    var pace = 14000.0;
    final watch = Stopwatch()..start();

    void begin(_Job j, {required bool preview}) {
      // Un premier jet au tiers de la taille donne le ton presque aussitôt.
      coarse = preview;
      sum = null;
      shown = 0;
      watch.reset();
      final k = j.live
          ? math.max(1.0, math.sqrt(j.width * j.height / pace))
          : (preview ? 3.0 : 1.0);
      for (var i = 0; i < crew.length; i++) {
        crew[i].send((
          j.id * 2 + (preview ? 0 : 1),
          j.view,
          j.hidden,
          math.max(8, (j.width / k).round()),
          math.max(8, (j.height / k).round()),
          i,
          crew.length,
          preview ? math.max(4, crew.length) : j.goal,
        ));
      }
    }

    void take(_Job j) {
      job = j;
      next = null;
      if (j.subject case final s?) {
        scene = s.build();
        for (final c in crew) {
          c.send(scene);
        }
      }
      begin(j, preview: true);
    }

    void frame(int id, TraceFrame f) {
      final j = job;
      if (j == null || id != j.id * 2 + (coarse ? 0 : 1)) return;
      sum == null ? sum = f : sum!.add(f);
      final n = sum!.samples;
      final goal = coarse ? math.max(4, crew.length) : j.goal;
      // Développer à chaque quart de plus, et toujours à la fin.
      if (n < goal && (j.live || n < math.max(4, (shown * 1.6).ceil()))) return;
      shown = n;
      final rgba = develop(sum!, mood: scene!.mood);
      up.send(
        RealImage(j.id, sum!.width, sum!.height, coarse ? 0 : n, j.goal, rgba),
      );
      if (j.live) {
        final ms = math.max(1, watch.elapsedMilliseconds);
        pace = (pace * (80 / ms).clamp(.6, 1.35)).clamp(5000, 60000);
        job = null;
        if (next case final n?) take(n);
      } else if (coarse && n >= goal) {
        begin(j, preview: false);
      }
    }

    final started = Completer<void>();
    rx.listen((m) {
      switch (m) {
        case final SendPort p:
          crew.add(p);
          if (crew.length == count) started.complete();
        case final _Job j:
          // Une scène demandée mais pas encore construite ne se perd pas.
          final want = j.on(next?.subject);
          j.live && (job?.live ?? false) ? next = want : take(want);
        case final _Stop s:
          job = next = null;
          for (final c in crew) {
            c.send(s.id * 2);
          }
        case (final int id, final TraceFrame f):
          frame(id, f);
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

  static void _work(SendPort up) {
    final rx = ReceivePort();
    TraceScene? scene;
    var job = -1;
    rx.listen((m) async {
      switch (m) {
        case final TraceScene s:
          scene = s;
          job = -1;
        case final int id:
          job = id;
        case (
          final int id,
          final TraceView view,
          final Set<String> hidden,
          final int w,
          final int h,
          final int first,
          final int step,
          final int goal,
        ):
          job = id;
          final t = Tracer(scene!, view, w, h, hidden: hidden);
          for (var i = first; i < goal; i += step) {
            for (var y = 0; y < h; y += 24) {
              t.rows(i, y, math.min(h, y + 24));
              // Laisse passer un nouveau point de vue ou un arrêt.
              await Future<void>.delayed(Duration.zero);
              if (job != id) return;
            }
            t.frame.samples = 1;
            up.send((id, t.frame));
            t.frame = TraceFrame(w, h);
          }
      }
    });
    up.send(rx.sendPort);
  }
}
