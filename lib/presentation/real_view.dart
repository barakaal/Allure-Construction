import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../application/real_bake.dart';
import '../application/real_render.dart';
import 'format.dart';
import 'plan_canvas.dart';
import 'real_gpu.dart';
import 'scene3d.dart';

/// Réglages du mode réel, conservés d'une vue à l'autre.
class RealSettings extends ChangeNotifier {
  Mood _mood = Mood.day;
  bool _fine = false;
  bool? _lights;
  Mood get mood => _mood;
  bool get fine => _fine;

  /// Lampes allumées; selon l'heure tant que rien n'est choisi.
  bool get lights => _lights ?? _mood != Mood.day;

  void set({Mood? mood, bool? fine, bool? lights}) {
    if (mood != null && mood != _mood) _lights = null;
    _mood = mood ?? _mood;
    _fine = fine ?? _fine;
    _lights = lights ?? _lights;
    notifyListeners();
  }
}

final realSettings = RealSettings();

TraceView traceView(Camera3 c, Size s) =>
    TraceView(c.eye, c.right, c.up, c.toEye * -1, c.focal(s) / s.width);

/// Image réaliste par-dessus la vue 3D. La puce graphique la redessine à
/// chaque image, en pleine définition; « HD » l'affine une fois la vue posée.
/// Sans puce graphique utilisable, tout est calculé.
class RealLayer extends StatefulWidget {
  const RealLayer({
    super.key,
    required this.camera,
    required this.subject,
    required this.size,
    this.level = 0,
  });
  final Camera3 camera;
  final RealSubject subject;
  final Size size;

  /// Hauteur du plancher où l'on se trouve.
  final double level;
  @override
  State<RealLayer> createState() => _RealLayerState();
}

class _RealLayerState extends State<RealLayer> {
  RealGpu? _gpu;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      RealGpu.load().then((g) {
        if (mounted) {
          setState(() {
            _gpu = g;
            _asked = true;
          });
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_asked) return const SizedBox.shrink();
    final gpu = _gpu, w = widget;
    if (gpu == null) {
      return _TraceLayer(camera: w.camera, subject: w.subject, size: w.size);
    }
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _GpuLayer(
            gpu: gpu,
            camera: w.camera,
            subject: w.subject,
            size: w.size,
            level: w.level,
          ),
          ListenableBuilder(
            listenable: realSettings,
            builder: (_, _) => realSettings.fine
                ? _TraceLayer(
                    camera: w.camera,
                    subject: w.subject,
                    size: w.size,
                    still: true,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _GpuLayer extends StatefulWidget {
  const _GpuLayer({
    required this.gpu,
    required this.camera,
    required this.subject,
    required this.size,
    this.level = 0,
  });
  final RealGpu gpu;
  final Camera3 camera;
  final RealSubject subject;
  final Size size;

  /// Hauteur du plancher où l'on se trouve.
  final double level;
  @override
  State<_GpuLayer> createState() => _GpuLayerState();
}

class _GpuLayerState extends State<_GpuLayer>
    with SingleTickerProviderStateMixin {
  late final _stage = RealStage(widget.gpu);
  late final _ticker = createTicker(_tick);
  final _again = ValueNotifier(0);
  RealBake? _bake;
  StreamSubscription<BakedLight>? _sub;
  Timer? _rest;
  bool _gone = false, _moving = false;
  int _job = -1;
  double _done = 0;
  Duration _last = Duration.zero;

  /// Pixels dessinés pendant un geste, réglés sur la vitesse de l'appareil.
  static double _budget = 2.4e6;
  static const _most = 5.0e6;
  int _slow = 0, _fast = 0;

  /// Durée d'une image à l'écran : 1/120 s sur un téléphone récent.
  double _beat = 1 / 60;

  @override
  void initState() {
    super.initState();
    realSettings.addListener(_order);
    unawaited(
      RealBake.start().then((b) {
        if (_gone) return b.dispose();
        _bake = b;
        _sub = b.results.listen(_receive);
        _order();
      }),
    );
  }

  /// La lumière se calcule portes fermées; les ouvrir ne la refait pas.
  void _order() => _job = _bake?.bake(widget.subject.swung(const {})) ?? -1;

  /// Dernière vue de la scène dessinée. Entrer dans une pièce ou en sortir
  /// change de scène : la vue d'avant tient jusqu'à la nouvelle lumière, plutôt
  /// que de montrer la pièce sans son plafond.
  (Camera3, Set<String>, double)? _held;
  bool get _live => _stage.closed == widget.subject.closed;

  Map<String, double> _open = const {};
  Map<String, Pose> _poses = const {};
  Map<String, Pose> get poses {
    final s = widget.subject;
    if (identical(s.open, _open)) return _poses;
    _open = s.open;
    return _poses = s.poses;
  }

  void _receive(BakedLight l) {
    if (l.job != _job) return;
    _stage.show(l);
    setState(() => _done = l.done);
    _wake();
  }

  void _wake() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration t) {
    final dt = (t - _last).inMicroseconds / 1e6;
    if (_last != Duration.zero) {
      _stage.mix = math.min(1, _stage.mix + dt / .45);
      if (_moving) _tune(dt);
    }
    _last = t;
    _again.value++;
    // Encore un peu après le geste : l'exposition finit de s'adapter.
    if (!_moving && _stage.mix >= 1 && _stage.settled) _ticker.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rate = View.of(context).display.refreshRate;
    _beat = 1 / (rate.isFinite && rate > 0 ? rate.clamp(60, 120) : 60);
  }

  /// Baisse la définition si l'écran attend des images, la remonte s'il y a du
  /// jeu. Le but est le rythme de l'écran, pas une vitesse fixe.
  void _tune(double dt) {
    if (dt > .2) return;
    dt > _beat * 1.4 ? _slow++ : _slow = math.max(0, _slow - 1);
    dt < _beat * 1.15 ? _fast++ : _fast = 0;
    if (_slow > 8) {
      _budget = math.max(9e5, _budget * .82);
      _slow = _fast = 0;
    } else if (_fast > 300) {
      _budget = math.min(_most, _budget * 1.12);
      _fast = 0;
    }
  }

  @override
  void didUpdateWidget(_GpuLayer old) {
    super.didUpdateWidget(old);
    if (!old.subject.same(widget.subject)) _order();
    if (old.camera != widget.camera || old.size != widget.size) {
      _moving = true;
      _rest?.cancel();
      _rest = Timer(const Duration(milliseconds: 220), () {
        _moving = false;
        _wake();
      });
    }
    _wake();
  }

  @override
  void dispose() {
    _gone = true;
    realSettings.removeListener(_order);
    _rest?.cancel();
    _sub?.cancel();
    _bake?.dispose();
    _ticker.dispose();
    _again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // La barre d'attente s'anime sans faire redessiner la scène.
      RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('real-gpu'),
          painter: _GpuPainter(
            this,
            widget.camera,
            widget.subject.hidden,
            MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
      if (!_live)
        Align(
          alignment: Alignment.bottomCenter,
          child: LinearProgressIndicator(
            minHeight: 3,
            semanticsLabel: context.l.realRefining,
          ),
        )
      else if (_done < 1)
        Align(
          alignment: Alignment.bottomCenter,
          child: LinearProgressIndicator(
            minHeight: 2,
            value: _done,
            semanticsLabel: context.l.realRefining,
          ),
        ),
    ],
  );
}

class _GpuPainter extends CustomPainter {
  _GpuPainter(this.state, this.camera, this.hidden, this.ratio)
    : super(repaint: state._again);
  final _GpuLayerState state;
  final Camera3 camera;
  final Set<String> hidden;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (state._live) state._held = (camera, hidden, state.widget.level);
    final held = state._held;
    if (held == null) return;
    final most = state._moving ? _GpuLayerState._budget : _GpuLayerState._most;
    final k = math.min(ratio, math.sqrt(most / (size.width * size.height)));
    final image = state._stage.render(
      traceView(held.$1, size),
      (size.width * k).round(),
      (size.height * k).round(),
      hidden: held.$2,
      pace: .12,
      level: held.$3,
      poses: state.poses,
    );
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_GpuPainter old) =>
      old.camera != camera || old.ratio != ratio || old.hidden != hidden;
}

/// Image calculée. Elle ne s'efface jamais : quand la caméra ou le plan bouge,
/// des images rapides se suivent; quand la vue se pose, la dernière s'affine.
/// [still] : seulement une fois la vue posée, par-dessus la puce graphique.
class _TraceLayer extends StatefulWidget {
  const _TraceLayer({
    required this.camera,
    required this.subject,
    required this.size,
    this.still = false,
  });
  final Camera3 camera;
  final RealSubject subject;
  final Size size;
  final bool still;
  @override
  State<_TraceLayer> createState() => _TraceLayerState();
}

class _TraceLayerState extends State<_TraceLayer> {
  RealRender? _render;
  StreamSubscription<RealImage>? _sub;
  Timer? _wait;
  ui.Image? _image;
  int _job = -1, _samples = 0, _goal = 1;
  int _shown = -1;
  bool _refining = false, _gone = false;

  @override
  void initState() {
    super.initState();
    realSettings.addListener(_restart);
    unawaited(
      RealRender.start().then((r) {
        if (_gone) return r.dispose();
        _render = r;
        _sub = r.images.listen(_show);
        _restart();
      }),
    );
  }

  @override
  void didUpdateWidget(_TraceLayer old) {
    super.didUpdateWidget(old);
    if (old.camera != widget.camera ||
        old.size != widget.size ||
        !old.subject.sees(widget.subject) ||
        !identical(old.subject.open, widget.subject.open) ||
        !old.subject.same(widget.subject)) {
      _restart();
    }
  }

  void _restart() {
    _wait?.cancel();
    final s = widget.size;
    if (_render == null || s.isEmpty) return;
    _refining = false;
    if (widget.still) {
      // La puce graphique suit le geste; l'image fine attend l'arrêt.
      _render!.stop();
      _job = -1;
      if (_image != null) setState(() => _image = null);
      _wait = Timer(const Duration(milliseconds: 350), _draw);
      return;
    }
    // Suivre d'abord, affiner dès que la vue se pose.
    _job = _render!.follow(
      widget.subject,
      traceView(widget.camera, s),
      s.width.round(),
      s.height.round(),
    );
    _wait = Timer(const Duration(milliseconds: 180), _draw);
  }

  void _draw() {
    final s = widget.size, fine = realSettings.fine;
    final budget = fine ? 520000 : 190000;
    final k = math.min(
      fine ? 2.0 : 1.0,
      math.sqrt(budget / (s.width * s.height)),
    );
    _goal = fine ? 144 : 48;
    _samples = 0;
    _job = _render!.draw(
      widget.subject,
      traceView(widget.camera, s),
      width: (s.width * k).round(),
      height: (s.height * k).round(),
      goal: _goal,
    );
    setState(() => _refining = true);
  }

  void _show(RealImage i) {
    // Une image de mouvement un peu en retard vaut mieux qu'aucune.
    if (widget.still && i.samples < 24) return;
    bool late() => i.job < _shown || i.job > _job || (!i.live && i.job != _job);
    if (late()) return;
    ui.decodeImageFromPixels(
      i.rgba,
      i.width,
      i.height,
      ui.PixelFormat.rgba8888,
      (image) {
        if (!mounted || late()) return image.dispose();
        final old = _image;
        setState(() {
          _shown = i.job;
          _image = image;
          _samples = i.samples;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      },
    );
  }

  @override
  void dispose() {
    _gone = true;
    realSettings.removeListener(_restart);
    _wait?.cancel();
    _sub?.cancel();
    _render?.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (_image != null)
          RawImage(
            key: const ValueKey('real-image'),
            image: _image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          ),
        if ((_image == null && !widget.still) ||
            (_refining && _samples < _goal))
          Align(
            alignment: Alignment.bottomCenter,
            child: LinearProgressIndicator(
              minHeight: 3,
              value: _samples == 0 ? null : _samples / _goal,
              semanticsLabel: context.l.realRefining,
            ),
          ),
      ],
    ),
  );
}

/// Choix entre la vue dessinée et l'image réaliste.
class RealSwitch extends StatelessWidget {
  const RealSwitch({super.key, required this.real, required this.onChanged});
  final bool real;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: ToolSurface(
            child: SegmentedButton<bool>(
              style: SegmentedButton.styleFrom(
                textStyle: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(l.drawnView)),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(l.realView),
                ),
              ],
              selected: {real},
              onSelectionChanged: (v) => onChanged(v.single),
            ),
          ),
        ),
        if (real) ...[const SizedBox(height: 6), const RealBar()],
      ],
    );
  }
}

/// Ambiance, lampes et finesse du mode réel.
class RealBar extends StatelessWidget {
  const RealBar({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l, s = realSettings;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => ToolSurface(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (m, icon, text) in [
              (Mood.day, Icons.wb_sunny_outlined, l.moodDay),
              (Mood.evening, Icons.wb_twilight, l.moodEvening),
              (Mood.night, Icons.nightlight_outlined, l.moodNight),
            ])
              IconButton(
                tooltip: text,
                isSelected: s.mood == m,
                icon: Icon(icon),
                onPressed: () => s.set(mood: m),
              ),
            IconButton(
              tooltip: l.realLights,
              isSelected: s.lights,
              icon: const Icon(Icons.lightbulb_outline),
              selectedIcon: const Icon(Icons.lightbulb),
              onPressed: () => s.set(lights: !s.lights),
            ),
            IconButton(
              tooltip: l.realFine,
              isSelected: s.fine,
              icon: const Icon(Icons.hd_outlined),
              selectedIcon: const Icon(Icons.hd),
              onPressed: () => s.set(fine: !s.fine),
            ),
          ],
        ),
      ),
    );
  }
}
