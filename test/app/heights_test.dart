import 'package:allure_construction/application/plan_editor.dart';
import 'package:allure_construction/application/plan_tools.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/item_library.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Les objets gardent leur hauteur quand le doigt les déplace.
void main() {
  final room = Plan.empty.addRectangle(
    name: 'P',
    length: ft(18),
    width: ft(14),
    height: ft(8),
    thickness: inch(6),
  );
  Plan put(Plan p, String type, Pt at) => p.addItem(
    placeItem(p, newItem(itemType(type), p), at, step: rat('1/40')),
  );

  test('tableau : de côté, hors du mur, puis vers le haut', () {
    final e = PlanEditor(put(room, 'art', Pt.of(2, 0)), onCommit: (_) {});
    final t = PlanTools(e);
    Item art() => e.plan.items.values.single;
    final was = art().elevation;
    e.select(Selection(item: art().id));
    void drag(V3 by) {
      t
        ..grab(
          const Handle(HandleKind.body, V3(2, 0, 1.5)),
          const V3(2, 0, 1.5),
        )
        ..drag(const V3(2, 0, 1.5) + by);
    }

    drag(const V3(1, 0, -.1));
    expect(art().elevation, was);
    expect(art().at.x.toDouble(), closeTo(3, .05));
    // Le doigt passe sous le plancher : l'objet n'y tombe pas.
    drag(const V3(1, 0, -2.4));
    expect(art().elevation, was);
    // Au-delà du coin de la pièce.
    drag(const V3(5.5, 0, -.9));
    expect(art().elevation, was);
    // Un geste franchement vertical change bien la hauteur.
    drag(const V3(.02, 0, .3));
    expect((art().elevation - was).toDouble(), closeTo(.3, .03));
    drag(const V3(.02, 0, -.6));
    expect((art().elevation - was).toDouble(), closeTo(-.6, .03));
  });

  test('lampe : suit sa table, et reste dessus près du bord', () {
    var p = put(room, 'side_table', Pt.of(3, 2));
    p = put(p, 'table_lamp', Pt.of(3, 2));
    final e = PlanEditor(p, onCommit: (_) {}), t = PlanTools(e);
    final [table, lamp] = p.items.values.toList();
    void drag(Item i, V3 by) {
      e.select(Selection(item: i.id));
      t
        ..grab(const Handle(HandleKind.body, V3(3, 2, 0)), const V3(3, 2, 0))
        ..drag(const V3(3, 2, 0) + by)
        ..drop(keep: true);
    }

    drag(table, const V3(1, .5, 0));
    expect(e.plan.items[lamp.id]!.at, e.plan.items[table.id]!.at);
    drag(e.plan.items[lamp.id]!, const V3(.3, 0, 0));
    expect(e.plan.items[lamp.id]!.elevation, lamp.elevation);
    expect(lamp.elevation.toDouble(), greaterThan(.5));
  });

  testWidgets('en 3D, toucher une table y pose l’objet', (t) async {
    late String plan;
    final h = await Harness.start(
      t,
      seed: (r) async {
        plan = await r.createPlan(await r.createProject('P'), 'RDC');
        await r.savePlan(plan, put(room, 'dining_table', Pt.of(3, 2)));
      },
    );
    lastItemCategory = ItemCategory.decor;
    await h.tapText('P');
    await h.tapText('RDC');
    await h.tapText('3D');
    await h.tapText('Objets');
    await h.tapText('Vase et fleurs');
    final view = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is Scene3Painter,
    );
    final eye =
        ((t.widget(view) as CustomPaint).painter! as Scene3Painter).camera;
    final p = (await h.run(() => h.repo.loadPlan(plan)))!.plan;
    final table = p.items.values.single;
    await t.tapAt(
      t.getTopLeft(view) +
          eye.project(
            V3(
              table.at.x.toDouble(),
              table.at.y.toDouble(),
              table.height.toDouble(),
            ),
            t.getSize(view),
          )!,
    );
    await h.settle();
    final after = (await h.run(() => h.repo.loadPlan(plan)))!.plan;
    expect(after.items.values.last.type, 'vase');
    expect(after.items.values.last.elevation, table.height);
    await h.stop();
  });
}
