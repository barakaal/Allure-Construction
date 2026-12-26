import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../application/real_render.dart';
import 'format.dart';
import 'scene3d.dart';
import 'plan_canvas.dart';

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

/// Image réaliste par-dessus la vue 3D. Elle ne s'efface jamais : quand la
/// caméra ou le plan bouge, des images rapides se suivent; quand la vue se
/// pose, la dernière s'affine.
class RealLayer extends StatefulWidget {
  const RealLayer({
    super.key,
    required this.camera,
    required this.subject,
    required this.size,
  });
  final Camera3 camera;
  final RealSubject subject;
  final Size size;
  @override
  State<RealLayer> createState() => _RealLayerState();
}

class _RealLayerState extends State<RealLayer> {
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
  void didUpdateWidget(RealLayer old) {
    super.didUpdateWidget(old);
    if (old.camera != widget.camera ||
        old.size != widget.size ||
        !old.subject.sees(widget.subject) ||
        !old.subject.same(widget.subject)) {
      _restart();
    }
  }

  void _restart() {
    _wait?.cancel();
    final s = widget.size;
    if (_render == null || s.isEmpty) return;
    _refining = false;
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
        if (_image == null || (_refining && _samples < _goal))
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
