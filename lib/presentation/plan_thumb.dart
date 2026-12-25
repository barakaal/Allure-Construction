import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import 'scene3d.dart';

/// Carte d'un plan ou d'un projet, avec sa maquette en miniature.
class PlanCard extends StatelessWidget {
  const PlanCard({
    super.key,
    required this.plan,
    required this.name,
    required this.onTap,
    required this.child,
  });
  final Plan? plan;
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
                child: SizedBox(height: 168, child: PlanThumb(plan!)),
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
