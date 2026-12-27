import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import 'house_page.dart';
import 'scene3d.dart';

/// Carte d'un plan ou d'un projet, avec sa maquette en miniature.
class PlanCard extends StatelessWidget {
  const PlanCard({
    super.key,
    required this.plan,
    this.house,
    required this.name,
    required this.onTap,
    required this.child,
  });
  final Plan? plan;

  /// Maison à montrer entière, étages empilés, si elle en a plusieurs.
  final Building? house;
  final String name;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final drawn = plan != null && plan!.rooms.isNotEmpty;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (drawn)
            // La ligne en dessous porte déjà l'action et le nom.
            ExcludeSemantics(
              child: GestureDetector(
                onTap: onTap,
                child: SizedBox(
                  height: 168,
                  child: house != null && house!.levels.length > 1
                      ? HouseThumb(house!)
                      : PlanThumb(plan!),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Maquette 3D fixe; recalculée seulement si le plan change.
class PlanThumb extends StatefulWidget {
  const PlanThumb(this.plan, {super.key});
  final Plan plan;
  @override
  State<PlanThumb> createState() => _PlanThumbState();
}

class _PlanThumbState extends State<PlanThumb> {
  late Scene3 _scene = Scene3.finish(widget.plan);

  @override
  void didUpdateWidget(PlanThumb old) {
    super.didUpdateWidget(old);
    if (old.plan != widget.plan) _scene = Scene3.finish(widget.plan);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (_, box) => RepaintBoundary(
        child: CustomPaint(
          size: box.biggest,
          painter: Scene3Painter(
            scene: _scene,
            camera: Camera3.fit(
              widget.plan,
              aspect: box.biggest.shortestSide / box.biggest.longestSide,
            ),
            selected: const {},
            accent: theme.colorScheme.secondary,
            dark: theme.brightness == Brightness.dark,
            cut: true,
          ),
        ),
      ),
    );
  }
}

/// Maison entière en miniature : étages l'un sur l'autre, toit ouvert.
class HouseThumb extends StatefulWidget {
  const HouseThumb(this.house, {super.key});
  final Building house;
  @override
  State<HouseThumb> createState() => _HouseThumbState();
}

class _HouseThumbState extends State<HouseThumb> {
  static const _view = HouseView(roofs: false);
  late HouseScene _scene = HouseScene(widget.house, _view);

  @override
  void didUpdateWidget(HouseThumb old) {
    super.didUpdateWidget(old);
    if (old.house != widget.house) {
      _scene = HouseScene(widget.house, _view, _scene);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (_, box) => RepaintBoundary(
        child: CustomPaint(
          size: box.biggest,
          painter: HousePainter(
            _scene,
            _scene.fit(box.biggest.shortestSide / box.biggest.longestSide),
            dark: dark,
          ),
        ),
      ),
    );
  }
}
