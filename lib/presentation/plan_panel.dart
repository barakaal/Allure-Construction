import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_editor.dart';
import '../application/plan_ops.dart';
import 'format.dart';
import 'item_library.dart';
import 'param_form.dart';
import 'widgets.dart';

ParamSpec thicknessParam() => lengthParam(
  'thickness',
  'Épaisseur totale des murs',
  'Total wall thickness',
  fallback: ('9/2', Unit.inch),
  imperial: Unit.inch,
  metric: Unit.millimetre,
  source: ParamSource.hypothesis,
);

/// Saisies précises, partagées par le panneau et les barres d'actions.
class PlanForms {
  const PlanForms(this.editor);
  final PlanEditor editor;
  Plan get plan => editor.plan;

  Future<void> addRoom(BuildContext context, Fmt fmt) => showParamDialog(
    context,
    title: context.l.addRoom,
    fmt: fmt,
    specs: [
      lengthParam('length', 'Longueur intérieure', 'Interior length'),
      lengthParam('width', 'Largeur intérieure', 'Interior width'),
      lengthParam(
        'height',
        'Hauteur du plafond',
        'Ceiling height',
        fallback: ('8', Unit.foot),
      ),
      thicknessParam(),
    ],
    onSubmit: (v) {
      editor.apply(
        (p) => p.addRectangle(
          name: context.l.roomNumber(p.rooms.length + 1),
          length: v['length']! as Quantity,
          width: v['width']! as Quantity,
          height: v['height']! as Quantity,
          thickness: v['thickness']! as Quantity,
          origin: freeSpot(p),
        ),
      );
      editor.select(Selection(room: plan.rooms.keys.last));
    },
  );

  Future<void> split(BuildContext context, Room r, Fmt fmt) {
    final l = context.l, walls = plan.wallsOf(r);
    return showParamDialog(
      context,
      title: l.splitRoom,
      fmt: fmt,
      specs: [
        ParamSpec.choice(
          'wall',
          const Bi('Perpendiculaire au mur', 'Perpendicular to wall'),
          choices: {
            for (final (i, w) in walls.indexed)
              w.id: Bi(
                'Mur ${i + 1} (${fmt.length(plan.sideLength(r.id, w.id))})',
                'Wall ${i + 1} (${fmt.length(plan.sideLength(r.id, w.id))})',
              ),
          },
          fallback: walls.first.id,
        ),
        lengthParam(
          'at',
          'Distance intérieure depuis le début du mur',
          'Interior distance from the start of the wall',
        ),
        thicknessParam(),
      ],
      onSubmit: (v) => editor.apply(
        (p) => splitPerpendicular(
          p,
          r.id,
          v['wall']! as String,
          v['at']! as Quantity,
          v['thickness']! as Quantity,
          l.roomNumber(p.rooms.length + 1),
        ),
      ),
    );
  }

  Future<void> adjacent(BuildContext context, Wall w, Quantity side, Fmt fmt) =>
      showParamDialog(
        context,
        title: context.l.adjacentRoom,
        fmt: fmt,
        specs: [
          lengthParam('depth', 'Profondeur intérieure', 'Interior depth'),
          lengthParam(
            'length',
            'Longueur le long du mur (vide = mur entier)',
            'Length along the wall (blank = full wall)',
            optional: true,
          ),
          const ParamSpec.flag(
            'fromEnd',
            Bi('Aligner sur la fin du mur', 'Align to the end of the wall'),
          ),
          thicknessParam(),
        ],
        onSubmit: (v) {
          editor.apply(
            (p) => p.addAdjacent(
              wallId: w.id,
              name: context.l.roomNumber(p.rooms.length + 1),
              depth: v['depth']! as Quantity,
              length: v['length'] as Quantity?,
              fromEnd: v['fromEnd']! as bool,
              thickness: v['thickness']! as Quantity,
            ),
          );
          editor.select(Selection(room: plan.rooms.keys.last));
        },
      );

  Future<void> editOpening(
    BuildContext context,
    Room r,
    Wall w,
    Fmt fmt, {
    OpeningKind? kind,
    Opening? edit,
  }) {
    final k = edit?.kind ?? kind!;
    final window = k == OpeningKind.window;
    return showParamDialog(
      context,
      title: openingName(context, k),
      fmt: fmt,
      specs: [
        lengthParam(
          'offset',
          'Distance depuis le début du mur, face intérieure',
          'Distance from the start of the wall, interior face',
          allowZero: true,
        ),
        lengthParam(
          'width',
          'Largeur',
          'Width',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          fallback: (window ? '36' : '32', Unit.inch),
        ),
        lengthParam(
          'height',
          'Hauteur',
          'Height',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          fallback: (window ? '48' : '80', Unit.inch),
        ),
        lengthParam(
          'sill',
          'Hauteur d’allège',
          'Sill height',
          imperial: Unit.inch,
          metric: Unit.centimetre,
          allowZero: true,
          fallback: (window ? '36' : '0', Unit.inch),
        ),
      ],
      initial: edit == null
          ? const {}
          : {
              'offset': _q(faceOffset(plan, r, edit)),
              'width': _q(edit.width),
              'height': _q(edit.height),
              'sill': _q(edit.sill),
            },
      onSubmit: (v) {
        Quantity q(String key) => v[key]! as Quantity;
        editor.apply((p) {
          final at = axisOffset(
            p,
            p.rooms[r.id]!,
            w.id,
            q('offset').si,
            q('width').si,
          );
          return edit == null
              ? p.addOpening(
                  wallId: w.id,
                  kind: k,
                  offset: _q(at),
                  width: q('width'),
                  height: q('height'),
                  sill: q('sill'),
                )
              : p.updateOpening(
                  edit.copyWith(
                    offset: at,
                    width: q('width').si,
                    height: q('height').si,
                    sill: q('sill').si,
                  ),
                );
        });
      },
    );
  }

  Future<void> editSide(BuildContext context, Room r, String wall, Fmt fmt) =>
      showParamDialog(
        context,
        title: context.l.interiorLength(r.name),
        fmt: fmt,
        specs: [lengthParam('l', 'Longueur', 'Length')],
        initial: {'l': plan.sideLength(r.id, wall)},
        onSubmit: (v) => editor.apply(
          (p) => p.setSideLength(r.id, wall, v['l']! as Quantity),
        ),
      );

  Future<void> editCeiling(BuildContext context, Room r, Fmt fmt) =>
      showParamDialog(
        context,
        title: context.l.ceilingHeight,
        fmt: fmt,
        specs: [lengthParam('h', 'Hauteur', 'Height')],
        initial: {'h': _feet(r.ceilingHeight)},
        onSubmit: (v) => editor.apply(
          (p) => p.updateRoom(r.id, ceilingHeight: v['h']! as Quantity),
        ),
      );

  Future<void> rename(BuildContext context, Room r) async {
    final n = await askText(
      context,
      title: context.l.roomName,
      initial: r.name,
    );
    if (n != null && context.mounted) {
      await guard(
        context,
        () async => editor.apply((p) => p.updateRoom(r.id, name: n)),
      );
    }
  }

  Future<void> editItem(BuildContext context, Item i, Fmt fmt) {
    ParamSpec size(String key, String fr, String en, {bool zero = false}) =>
        lengthParam(
          key,
          fr,
          en,
          imperial: Unit.inch,
          metric: Unit.centimetre,
          allowZero: zero,
        );
    return showParamDialog(
      context,
      title: context.bi(itemType(i.type).name),
      fmt: fmt,
      specs: [
        size('width', 'Largeur', 'Width'),
        size('depth', 'Profondeur', 'Depth'),
        size('height', 'Hauteur', 'Height'),
        size(
          'elevation',
          'Hauteur au-dessus du plancher',
          'Height above the floor',
          zero: true,
        ),
      ],
      initial: {
        'width': _q(i.width),
        'depth': _q(i.depth),
        'height': _q(i.height),
        'elevation': _q(i.elevation),
      },
      onSubmit: (v) {
        Rational q(String k) => (v[k]! as Quantity).si;
        editor.apply(
          (p) => carryItem(
            p,
            // Adossé, le dos reste contre le mur; sinon le centre est gardé.
            (i.wallId == null
                    ? i.copyWith(depth: q('depth'))
                    : stretchItem(i, ItemEdge.front, q('depth')))
                .copyWith(
                  width: q('width'),
                  height: q('height'),
                  elevation: q('elevation'),
                ),
          ),
        );
      },
    );
  }
}

/// Panneau d'édition. Tout ce que permet le dessin y est accessible par
/// listes et champs, y compris au lecteur d'écran.
class PlanPanel extends ConsumerWidget {
  const PlanPanel({super.key, required this.editor});
  final PlanEditor editor;

  Plan get plan => editor.plan;
  PlanForms get forms => PlanForms(editor);

  void _try(BuildContext context, Plan Function(Plan) f) =>
      guard(context, () async => editor.apply(f));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = editor.selection, fmt = fmtOf(context, ref);
    final room = plan.rooms[s.room];
    final List<Widget> children;
    if (plan.items[s.item] case final i?) {
      children = _item(context, i, fmt);
    } else if (s.opening != null && plan.openings.containsKey(s.opening)) {
      children = _opening(context, plan.openings[s.opening]!, fmt);
    } else if (s.wall != null && room != null) {
      children = _wall(context, room, plan.walls[s.wall]!, fmt);
    } else if (room != null) {
      children = _room(context, room, fmt);
    } else {
      children = _overview(context, fmt);
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(
        key: ValueKey(s),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: children,
      ),
    );
  }

  Widget _title(BuildContext context, String text, Selection back) => Row(
    children: [
      IconButton(
        tooltip: context.l.back,
        icon: const Icon(Icons.arrow_back),
        onPressed: () => editor.select(back),
      ),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
    ],
  );

  Widget _value(String k, String v, {VoidCallback? onTap}) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(k),
    subtitle: Text(v),
    trailing: onTap == null ? null : const Icon(Icons.edit_outlined),
    onTap: onTap,
  );

  // ---- Vue d'ensemble

  List<Widget> _overview(BuildContext context, Fmt fmt) {
    final l = context.l;
    return [
      SectionTitle(l.rooms),
      if (plan.rooms.isEmpty) Text(l.noRooms),
      for (final r in plan.rooms.values)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.crop_square),
          title: Text(r.name),
          subtitle: Text(
            [
              fmt.area(RoomTakeoff.of(plan, r).floorArea),
              if (r.status == RoomStatus.draft) l.draft,
            ].join(' · '),
          ),
          onTap: () => editor.select(Selection(room: r.id)),
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => forms.addRoom(context, fmt),
        icon: const Icon(Icons.add),
        label: Text(l.addRoom),
      ),
      if (plan.rooms.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l.editorHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ];
  }

  // ---- Pièce

  List<Widget> _room(BuildContext context, Room r, Fmt fmt) {
    final l = context.l, t = RoomTakeoff.of(plan, r);
    final walls = plan.wallsOf(r);
    return [
      _title(context, r.name, Selection.none),
      if (r.status == RoomStatus.draft) ...[
        Notice(l.draftRoom, icon: Icons.edit_note, error: true),
        FilledButton.icon(
          onPressed: () => _try(
            context,
            (p) => p.updateRoom(r.id, status: RoomStatus.confirmed),
          ),
          icon: const Icon(Icons.check),
          label: Text(l.confirmRoom),
        ),
      ],
      _value(l.floorArea, fmt.area(t.floorArea)),
      _value(l.perimeter, fmt.length(t.perimeter)),
      _value(
        l.wallArea,
        l.netOfGross(fmt.area(t.wallNetArea), fmt.area(t.wallGrossArea)),
      ),
      _value(
        l.ceilingHeight,
        fmt.length(Quantity(r.ceilingHeight, Dimension.linear)),
        onTap: () => forms.editCeiling(context, r, fmt),
      ),
      SectionTitle(l.walls),
      for (final (i, w) in walls.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(w.locked ? Icons.lock_outline : Icons.horizontal_rule),
          title: Text(l.wallNumber(i + 1)),
          subtitle: Text(
            [
              fmt.length(plan.sideLength(r.id, w.id)),
              if (plan.roomsOf(w.id).length > 1) l.shared,
              if (plan.openingsOf(w.id).isNotEmpty)
                l.openingCount(plan.openingsOf(w.id).length),
            ].join(' · '),
          ),
          onTap: () => editor.select(Selection(room: r.id, wall: w.id)),
        ),
      if (plan.itemsIn(r).isNotEmpty) ...[
        SectionTitle(l.objects),
        for (final i in plan.itemsIn(r))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: SizedBox.square(
              dimension: 36,
              child: ItemThumb(itemType(i.type), color: i.color),
            ),
            title: Text(context.bi(itemType(i.type).name)),
            subtitle: Text(itemSize(i, fmt)),
            onTap: () => editor.select(Selection(item: i.id)),
          ),
      ],
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => forms.rename(context, r),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.rename),
          ),
          OutlinedButton.icon(
            onPressed: () => forms.split(context, r, fmt),
            icon: const Icon(Icons.vertical_split_outlined),
            label: Text(l.splitRoom),
          ),
          OutlinedButton.icon(
            onPressed: () => _try(context, (p) => p.removeRoom(r.id)),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.delete),
          ),
        ],
      ),
    ];
  }

  // ---- Mur

  List<Widget> _wall(BuildContext context, Room r, Wall w, Fmt fmt) {
    final l = context.l;
    final index = plan.wallsOf(r).indexWhere((x) => x.id == w.id);
    final rooms = plan.roomsOf(w.id), side = plan.sideLength(r.id, w.id);
    return [
      _title(
        context,
        '${l.wallNumber(index + 1)} · ${rooms.map((x) => x.name).join(' / ')}',
        Selection(room: r.id),
      ),
      _value(
        l.interiorLength(r.name),
        fmt.length(side),
        onTap: () => forms.editSide(context, r, w.id, fmt),
      ),
      _value(
        l.thickness,
        fmt.length(Quantity(w.thickness, Dimension.linear)),
        onTap: () => showParamDialog(
          context,
          title: l.thickness,
          fmt: fmt,
          specs: [thicknessParam()],
          initial: {'thickness': Quantity(w.thickness, Dimension.linear)},
          onSubmit: (v) => editor.apply(
            (p) => p.updateWall(w.id, thickness: v['thickness']! as Quantity),
          ),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.lockDimension),
        value: w.locked,
        onChanged: (v) => _try(context, (p) => p.updateWall(w.id, locked: v)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.loadBearing),
        subtitle: Text(l.loadBearingHint),
        value: w.loadBearing,
        onChanged: (v) =>
            _try(context, (p) => p.updateWall(w.id, loadBearing: v)),
      ),
      SectionTitle(l.openings),
      for (final o in plan.openingsOf(w.id))
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(openingIcon(o.kind)),
          title: Text(context.bi(styleOf(o).name)),
          subtitle: Text(
            '${fmt.length(_q(o.width))} × ${fmt.length(_q(o.height))}',
          ),
          onTap: () =>
              editor.select(Selection(room: r.id, wall: w.id, opening: o.id)),
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final k in OpeningKind.values)
            FilledButton.tonalIcon(
              onPressed: () => forms.editOpening(context, r, w, fmt, kind: k),
              icon: Icon(openingIcon(k)),
              label: Text(openingName(context, k)),
            ),
          if (rooms.length == 1)
            OutlinedButton.icon(
              onPressed: () => forms.adjacent(context, w, side, fmt),
              icon: const Icon(Icons.add_home_outlined),
              label: Text(l.adjacentRoom),
            ),
        ],
      ),
    ];
  }

  // ---- Objet

  List<Widget> _item(BuildContext context, Item i, Fmt fmt) {
    final l = context.l, t = itemType(i.type), room = plan.roomAt(i.at);
    return [
      _title(context, context.bi(t.name), Selection(room: room?.id)),
      _value(l.width, fmt.length(_q(i.width))),
      _value(l.depth, fmt.length(_q(i.depth))),
      _value(l.height, fmt.length(_q(i.height))),
      _value(l.elevation, fmt.length(_q(i.elevation))),
      if (isStairs(i.type)) ..._stairs(context, i, fmt),
      Text(l.genericSizes, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          FilledButton.tonalIcon(
            onPressed: () => forms.editItem(context, i, fmt),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.edit),
          ),
          OutlinedButton.icon(
            onPressed: () => _try(context, (p) => p.removeItem(i.id)),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.delete),
          ),
        ],
      ),
    ];
  }

  /// Marches réglables; la hauteur à monter suit celle de l'étage.
  List<Widget> _stairs(BuildContext context, Item i, Fmt fmt) {
    final l = context.l, s = stairLayout(i);
    void set(int n) =>
        _try(context, (p) => p.updateItem(i.copyWith(steps: () => n)));
    void build(int? n) =>
        _try(context, (p) => p.updateItem(i.copyWith(stringers: () => n)));
    return [
      Row(
        children: [
          Expanded(child: Text(l.risers(s.risers))),
          IconButton(
            tooltip: l.fewerSteps,
            icon: const Icon(Icons.remove),
            onPressed: s.risers > 2 ? () => set(s.risers - 1) : null,
          ),
          IconButton(
            tooltip: l.moreSteps,
            icon: const Icon(Icons.add),
            onPressed: s.risers < 40 ? () => set(s.risers + 1) : null,
          ),
        ],
      ),
      _value(l.riserHeight, fmt.length(_q(s.riser))),
      if (s.run != null) _value(l.treadRun, fmt.length(_q(s.run!))),
      if (canFrameStairs(i.type)) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.structuralStairs),
          subtitle: Text(l.structuralStairsHint),
          value: i.stringers != null,
          onChanged: (on) => build(on ? defaultStringers(i) : null),
        ),
        if (i.stringers case final n?) ...[
          Row(
            children: [
              Expanded(child: Text(l.stringers(n))),
              IconButton(
                tooltip: l.fewerStringers,
                icon: const Icon(Icons.remove),
                onPressed: n > 2 ? () => build(n - 1) : null,
              ),
              IconButton(
                tooltip: l.moreStringers,
                icon: const Icon(Icons.add),
                onPressed: n < 6 ? () => build(n + 1) : null,
              ),
            ],
          ),
          if (stringerThroat(i) case final t)
            t > 0
                ? _value(l.stringerThroat, fmt.length(_q(fromDouble(t))))
                : Text(
                    l.stairsTooSteep,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
          Text(
            l.structuralStairsNotice,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ] else
        Text(l.spiralPrefab, style: Theme.of(context).textTheme.bodySmall),
      Text(l.stairsNotice, style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  // ---- Ouverture

  List<Widget> _opening(BuildContext context, Opening o, Fmt fmt) {
    final l = context.l, w = plan.walls[o.wallId]!;
    final room = plan.rooms[editor.selection.room] ?? plan.roomsOf(w.id).first;
    return [
      _title(
        context,
        context.bi(styleOf(o).name),
        Selection(room: room.id, wall: w.id),
      ),
      _value(l.width, fmt.length(_q(o.width))),
      _value(l.height, fmt.length(_q(o.height))),
      _value(l.sill, fmt.length(_q(o.sill))),
      _value(l.offset, fmt.length(_q(faceOffset(plan, room, o)))),
      Wrap(
        spacing: 8,
        children: [
          FilledButton.tonalIcon(
            onPressed: () => forms.editOpening(context, room, w, fmt, edit: o),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.edit),
          ),
          OutlinedButton.icon(
            onPressed: () => _try(context, (p) => p.removeOpening(o.id)),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.delete),
          ),
        ],
      ),
    ];
  }
}

String itemSize(Item i, Fmt fmt) => [
  for (final v in [i.width, i.depth, i.height]) fmt.length(_q(v)),
].join(' × ');

Quantity _q(Rational r) => Quantity(r, Dimension.linear);
Quantity _feet(Rational r) => Quantity(r, Dimension.linear, unit: Unit.foot);

IconData openingIcon(OpeningKind k) => switch (k) {
  OpeningKind.door => Icons.door_front_door_outlined,
  OpeningKind.window => Icons.window_outlined,
  OpeningKind.passage => Icons.sensor_door_outlined,
};

String openingName(BuildContext context, OpeningKind k) => switch (k) {
  OpeningKind.door => context.l.door,
  OpeningKind.window => context.l.window,
  OpeningKind.passage => context.l.passage,
};
