import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'scene3d.dart';
import 'widgets.dart';

IconData categoryIcon(ItemCategory c) => switch (c) {
  ItemCategory.kitchen => Icons.kitchen_outlined,
  ItemCategory.bathroom => Icons.bathtub_outlined,
  ItemCategory.electrical => Icons.lightbulb_outline,
  ItemCategory.comfort => Icons.thermostat,
  ItemCategory.plumbing => Icons.plumbing,
  ItemCategory.utility => Icons.local_laundry_service_outlined,
  ItemCategory.living => Icons.weekend_outlined,
  ItemCategory.dining => Icons.dining_outlined,
  ItemCategory.bedroom => Icons.bed_outlined,
  ItemCategory.office => Icons.desk_outlined,
  ItemCategory.storage => Icons.stairs_outlined,
  ItemCategory.decor => Icons.local_florist_outlined,
  ItemCategory.outdoor => Icons.deck_outlined,
};

/// Choix d'un objet de la maison, avec aperçu 3D et recherche.
Future<ItemType?> pickItem(BuildContext context) =>
    showModalBottomSheet<ItemType>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const _Library(),
    );

/// Dernière catégorie ouverte, gardée d'un objet à l'autre.
ItemCategory? lastItemCategory = ItemCategory.kitchen;

class _Library extends ConsumerStatefulWidget {
  const _Library();
  @override
  ConsumerState<_Library> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<_Library> {
  ItemCategory? _category = lastItemCategory;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final found = [
      for (final t in itemCatalog)
        if (_query.isEmpty
            ? _category == null || t.category == _category
            : '${context.bi(t.name)} ${context.bi(t.category.label)}'
                  .toLowerCase()
                  .contains(_query))
          t,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .72,
      maxChildSize: .95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: l.searchObject(itemCatalog.length),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final c in ItemCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: Icon(categoryIcon(c), size: 18),
                      showCheckmark: false,
                      label: Text(context.bi(c.label)),
                      selected: _query.isEmpty && c == _category,
                      onSelected: (_) =>
                          setState(() => _category = lastItemCategory = c),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: found.isEmpty
                ? Center(child: Text(l.noResult))
                : GridView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.all(12),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 170,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      mainAxisExtent:
                          112 + MediaQuery.textScalerOf(context).scale(56),
                    ),
                    itemCount: found.length,
                    itemBuilder: (context, i) => _tile(context, found[i], fmt),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              l.genericSizes,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, ItemType t, Fmt fmt) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.pop(context, t),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Expanded(child: ItemThumb(t)),
            const SizedBox(height: 4),
            Text(
              context.bi(t.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(
              '${fmt.length(t.width)} × ${fmt.length(t.depth)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Aperçu 3D d'un modèle, tiré de la même géométrie que la scène.
class ItemThumb extends StatelessWidget {
  const ItemThumb(this.type, {super.key, this.color});
  final ItemType type;
  final String? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ThumbPainter(type, color),
      ),
    ),
  );
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.type, this.color);
  final ItemType type;
  final String? color;

  static final _cache = <(String, String?), BspTree>{};

  @override
  void paint(Canvas canvas, Size size) {
    final item = newItem(type)
        .copyWith(elevation: Rational.zero, color: () => color);
    final tree = _cache[(type.id, color)] ??= BspTree(itemMesh(item));
    final w = item.width.toDouble(), d = item.depth.toDouble();
    final h = item.height.toDouble();
    final radius = math.sqrt(w * w + d * d + h * h) / 2;
    // Un luminaire de plafond se regarde par-dessous.
    final below = type.mount == Mount.ceiling;
    final camera = Camera3(
      target: V3(0, 0, h / 2),
      distance: radius * 6.4,
      yaw: .55,
      pitch: below ? -.35 : .42,
    );
    // Focale longue : proportions fidèles, sans fuite marquée.
    final k = size.shortestSide / 2 / radius * .98;
    final e = camera.toEye, r = camera.right, u = camera.up;
    for (final f in tree.fromEye(camera.eye)) {
      final path = Path()
        ..addPolygon([
          for (final p in f.points)
            () {
              final q = p - camera.target;
              final s = k * 6.4 * radius / (6.4 * radius - q.dot(e));
              return Offset(
                size.width / 2 + q.dot(r) * s,
                size.height / 2 - q.dot(u) * s,
              );
            }(),
        ], true);
      final n = f.normal, l = math.sqrt(n.dot(n));
      final light = n.dot(const V3(.36, -.48, .8)) / l;
      final base = Color(f.color!);
      final c = Color.lerp(
        Colors3.shadow,
        base,
        .74 + (light > 0 ? .26 : .16) * light,
      )!.withValues(alpha: base.a);
      canvas
        ..drawPath(path, Paint()..color = c)
        // Filet de même teinte : pas de joint visible entre facettes.
        ..drawPath(
          path,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = .6,
        );
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter o) => o.type != type || o.color != color;
}
