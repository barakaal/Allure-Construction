import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/plan_ops.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import '../platform/scan_bridge.dart';
import 'format.dart';
import 'param_form.dart';
import 'plan_panel.dart';
import 'plan_painter.dart';
import 'widgets.dart';

/// Tolérance de comparaison proposée par défaut : hypothèse modifiable, sans
/// lien avec une précision mesurée d'appareil.
final _tolerance = lengthParam(
  'tolerance',
  'Écart ignoré',
  'Ignored difference',
  fallback: ('1/2', Unit.inch),
  imperial: Unit.inch,
  metric: Unit.millimetre,
  source: ParamSource.hypothesis,
);

final _height = lengthParam(
  'height',
  'Hauteur du plafond',
  'Ceiling height',
  fallback: ('8', Unit.foot),
);

/// Allure Scan : relevé par caméra si l'appareil le permet, sinon au ruban,
/// puis contrôle de fermeture, pièce brouillon ou comparaison.
class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key, required this.projectId, required this.planId});
  final String projectId, planId;
  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  final _sides = <(Quantity, Rational)>[];
  final _id = newId();
  final _started = DateTime.now();
  ParamFormState? _options;
  bool _distribute = false, _fixture = false;
  Plan? _plan;

  /// Relevé par caméra; remplace les côtés au ruban tant qu'il est présent.
  Capture? _capture;
  (int, Quantity)? _reference;
  int _formVersion = 0;

  @override
  void initState() {
    super.initState();
    ref.read(repositoryProvider).loadPlan(widget.planId).then((r) {
      if (mounted) setState(() => _plan = r?.plan);
    });
  }

  Survey? get _raw {
    final o = _options, c = _capture;
    if (c != null && o != null && o.complete) {
      return c.toSurvey(
        id: _id,
        takenAt: _started,
        height: o.values['height']! as Quantity,
        reference: _reference,
      );
    }
    if (_sides.isEmpty || o == null || !o.complete) return null;
    return Survey.traverse(
      id: _id,
      startedAt: _started,
      device: _fixture ? 'fixture' : 'manual',
      provenance: _fixture ? Provenance.fixture : Provenance.manual,
      sides: _sides,
      height: o.values['height']! as Quantity,
    );
  }

  Future<void> _scan(ScanSupport mode, bool imperial) async {
    final l = context.l;
    ScaffoldMessenger.of(context).clearSnackBars();
    try {
      final c = await ref
          .read(scanBridgeProvider)
          .capture(
            mode,
            imperial: imperial,
            labels: {
              'close': l.cancel,
              'aimFloor': l.scanAimFloor,
              'aimNext': l.scanAimNext,
              'searching': l.scanSearching,
              'addCorner': l.scanAddCorner,
              'undo': l.undo,
              'ceiling': l.scanCeiling,
              'aimCeiling': l.scanAimCeiling,
              'closeLoop': l.scanCloseLoop,
              'done': l.scanDone,
              'height': l.scanHeight,
              'closure': l.scanClosure,
              'indicative': l.scanIndicative,
              'scanFloor': l.scanFindFloor,
              'takeHeight': l.scanTakeHeight,
              'ceilingReady': l.scanCeilingReady,
              'holdStill': l.scanHoldStill,
              'unstable': l.scanUnstable,
              'tooFar': l.scanTooFar,
              'tooClose': l.scanTooClose,
              'cornerFound': l.scanCornerFound,
              'magnet': l.scanMagnet,
              'tooDark': l.scanTooDark,
              'tooFast': l.scanTooFast,
              'tooPlain': l.scanTooPlain,
            },
          );
      if (c == null || !mounted) return;
      setState(() {
        _capture = c;
        _reference = null;
        _distribute = false;
        _useHeight(c.height);
      });
    } on EngineException catch (e) {
      if (mounted) _message(context.bi(e.message));
    } on FormatException {
      if (mounted) _message(l.scanFailed);
    } on PlatformException catch (e) {
      if (!mounted) return;
      _message(switch (e.code) {
        'permission_denied' => l.scanPermissionDenied,
        'unsupported' => l.scanManualOnly,
        _ => l.scanFailed,
      });
    }
  }

  void _message(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Reporte une hauteur mesurée dans le formulaire, où elle reste modifiable.
  void _useHeight(Quantity? h) {
    final o = _options;
    if (h == null || o == null) return;
    _options = ParamFormState({...o.values, 'height': h}, o.errors);
    _formVersion++;
  }

  Future<void> _calibrate(Fmt fmt, int side, Quantity measured) =>
      showParamDialog(
        context,
        title: context.l.calibrateSide(side + 1),
        fmt: fmt,
        specs: [
          lengthParam('real', 'Longueur réelle au ruban', 'Actual tape length'),
        ],
        initial: {'real': measured},
        onSubmit: (v) => setState(() {
          final real = v['real']! as Quantity, c = _capture!;
          final raw = c
              .toSurvey(id: _id, takenAt: _started, height: measured)
              .sideLength(side);
          _reference = (side, real);
          _useHeight(c.height?.scale((real / raw).si));
        }),
      );

  Future<void> _editSide(Fmt fmt, [int? index]) async {
    final old = index == null ? null : _sides[index];
    await showParamDialog(
      context,
      title: context.l.sideNumber((index ?? _sides.length) + 1),
      fmt: fmt,
      specs: [
        lengthParam('length', 'Longueur au ruban', 'Tape length'),
        const ParamSpec.quantity(
          'angle',
          Bi(
            'Angle intérieur au coin suivant (degrés)',
            'Interior angle at the next corner (degrees)',
          ),
          imperial: Unit.each,
          metric: Unit.each,
          dimension: Dimension.scalar,
          fallback: ('90', Unit.each),
        ),
      ],
      initial: old == null
          ? const {}
          : {'length': old.$1, 'angle': Quantity.count(rat(180) - old.$2)},
      onSubmit: (v) {
        final angle = (v['angle']! as Quantity).si;
        if (angle >= rat(360)) {
          throw planError(
            'invalid_angle',
            'L’angle doit être inférieur à 360°.',
            'The angle must be below 360°.',
          );
        }
        final side = (v['length']! as Quantity, rat(180) - angle);
        setState(() {
          index == null ? _sides.add(side) : _sides[index] = side;
        });
      },
    );
  }

  Future<void> _save(Plan next, Survey survey, String reason) async {
    final repo = ref.read(repositoryProvider);
    await repo.saveSurvey(widget.projectId, survey);
    await repo.savePlan(widget.planId, next, revision: reason);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref), raw = _raw, plan = _plan;
    final support =
        ref.watch(scanCapabilitiesProvider).value?.support ??
        ScanSupport.manualOnly;
    final tolerance = _options?.values['tolerance'] as Quantity?;
    final issues = raw == null || tolerance == null
        ? const <SurveyIssue>[]
        : raw.issues(closureTolerance: tolerance);
    final survey = _distribute ? raw?.distributeClosure() : raw;
    final ready =
        survey != null && plan != null && !issues.any((i) => i.blocking);
    return Scaffold(
      appBar: AppBar(title: Text(l.scan)),
      body: PageBody(
        children: [
          if (support == ScanSupport.manualOnly)
            Notice(l.scanManualOnly)
          else ...[
            Notice(l.scanIndicative, icon: Icons.warning_amber),
            if (support == ScanSupport.roomCapture)
              FilledButton.icon(
                onPressed: () => _scan(ScanSupport.roomCapture, fmt.imperial),
                icon: const Icon(Icons.view_in_ar),
                label: Text(l.scanRoom),
              ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () => _scan(ScanSupport.guidedPoints, fmt.imperial),
              icon: const Icon(Icons.control_point),
              label: Text(l.scanCorners),
            ),
            const SizedBox(height: 8),
          ],
          if (_capture != null && raw != null) ...[
            SectionTitle(l.scanMeasured),
            for (final w in _capture!.warnings)
              Notice(context.bi(w), icon: Icons.warning_amber),
            for (var i = 0; i < raw.corners.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(fmt.length(raw.sideLength(i))),
                subtitle: _reference?.$1 == i ? Text(l.calibrated) : null,
                trailing: const Icon(Icons.straighten),
                onTap: () => _calibrate(fmt, i, raw.sideLength(i)),
              ),
            Text(l.calibrateHint),
            TextButton.icon(
              onPressed: () => setState(() {
                _capture = null;
                _reference = null;
              }),
              icon: const Icon(Icons.delete_outline),
              label: Text(l.discardCapture),
            ),
          ],
          if (_capture == null) Text(l.traverseHint),
          if (_capture == null)
            for (final (i, s) in _sides.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text(fmt.length(s.$1)),
                subtitle: Text(l.nextAngle(fmt.number(rat(180) - s.$2))),
                onTap: () => _editSide(fmt, i),
                trailing: IconButton(
                  tooltip: l.delete,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _sides.removeAt(i)),
                ),
              ),
          if (_capture == null)
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _editSide(fmt),
                  icon: const Icon(Icons.add),
                  label: Text(l.addSide),
                ),
                if (kDebugMode && _sides.isEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      _fixture = true;
                      _sides.addAll([
                        for (final (len, turn) in const [
                          ('12', 90),
                          ('5', 90),
                          ('7', -90),
                          ('5', 90),
                          ('5', 90),
                          ('9.95', 90),
                        ])
                          (Quantity.of(len, Unit.foot), rat(turn)),
                      ]);
                    }),
                    child: Text(l.loadFixture),
                  ),
              ],
            ),
          ParamForm(
            key: ValueKey((fmt.imperial, _formVersion)),
            fmt: fmt,
            specs: [_height, thicknessParam(), _tolerance],
            initial: _options?.values ?? const {},
            onChanged: (s) => setState(() => _options = s),
          ),
          if (survey != null) ...[
            SectionTitle(l.preview),
            SizedBox(
              height: 240,
              child: Semantics(
                label: l.preview,
                image: true,
                child: CustomPaint(
                  painter: SurveyPainter(
                    survey,
                    Theme.of(context).colorScheme.onSurface,
                    Theme.of(context).colorScheme.secondary,
                  ),
                ),
              ),
            ),
            if (raw!.closureError != null)
              Text(l.closure(fmt.length(raw.closureError!))),
            for (final i in issues)
              Notice(
                context.bi(i.message),
                error: i.blocking,
                icon: i.blocking ? Icons.error_outline : Icons.warning_amber,
              ),
            if (!issues.any((i) => i.blocking) &&
                !(raw.closureError?.isZero ?? true))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.distributeClosure),
                subtitle: Text(l.distributeClosureHint),
                value: _distribute,
                onChanged: (v) => setState(() => _distribute = v),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: !ready
                  ? null
                  : () => guard(context, () async {
                      await _save(
                        survey.addTo(
                          plan,
                          name: l.roomNumber(plan.rooms.length + 1),
                          thickness: _options!.values['thickness']! as Quantity,
                          at: _spotFor(plan, survey),
                        ),
                        survey,
                        l.revisionBeforeScan,
                      );
                    }),
              icon: const Icon(Icons.add_home_outlined),
              label: Text(l.createDraftRoom),
            ),
            if (plan != null && plan.rooms.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: !ready || tolerance == null
                    ? null
                    : () async {
                        final next = await Navigator.of(context).push<Plan>(
                          MaterialPageRoute(
                            builder: (_) => ComparePage(
                              plan: plan,
                              survey: survey,
                              tolerance: tolerance,
                            ),
                          ),
                        );
                        if (next != null && context.mounted) {
                          await _save(next, survey, l.revisionBeforeScan);
                        }
                      },
                icon: const Icon(Icons.compare_arrows),
                label: Text(l.compareWithRoom),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Décale le relevé pour que tout son contour soit à droite du plan.
  static Pt _spotFor(Plan plan, Survey s) {
    final spot = freeSpot(plan);
    final x = s.corners.map((c) => c.x).reduce(minR);
    final y = s.corners.map((c) => c.y).reduce(minR);
    return Pt(spot.x - x, spot.y - y);
  }
}

class SurveyPainter extends CustomPainter {
  SurveyPainter(this.survey, this.color, this.accent);
  final Survey survey;
  final Color color, accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = survey.corners.map(toOffset).toList();
    final back = survey.returnPoint;
    final open = [...pts, if (back != null) toOffset(back) else pts.first];
    var box = Rect.fromPoints(open.first, open.first);
    for (final p in open) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    if (box.longestSide == 0) return;
    final v = PlanViewport.fit(
      box.inflate(0.05),
      size,
      padding: const EdgeInsets.all(24),
    );
    canvas.drawPath(
      Path()..addPolygon(open.map(v.toScreen).toList(), false),
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke,
    );
    // Écart de fermeture : trait reliant le dernier point au premier.
    canvas.drawLine(
      v.toScreen(open.last),
      v.toScreen(open.first),
      Paint()
        ..color = accent
        ..strokeWidth = 3,
    );
    for (final (i, p) in pts.indexed) {
      final t = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(color: accent, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t
        ..paint(canvas, v.toScreen(p) + const Offset(4, 4))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(SurveyPainter o) =>
      o.survey != survey || o.color != color || o.accent != accent;
}

/// Revue des différences : chaque changement est accepté ou refusé.
class ComparePage extends ConsumerStatefulWidget {
  const ComparePage({
    super.key,
    required this.plan,
    required this.survey,
    required this.tolerance,
  });
  final Plan plan;
  final Survey survey;
  final Quantity tolerance;
  @override
  ConsumerState<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends ConsumerState<ComparePage> {
  late String _room = widget.plan.rooms.keys.first;
  int _first = 0;
  int? _anchor = 0;
  List<ProposedChange> _changes = const [];
  Bi? _error;

  @override
  void initState() {
    super.initState();
    _compare();
  }

  void _compare() {
    try {
      _error = null;
      _changes = compareSurvey(
        widget.plan,
        _room,
        widget.survey,
        tolerance: widget.tolerance,
        firstCorner: _first,
        anchorSide: _anchor,
      );
    } on EngineException catch (e) {
      _error = e.message;
      _changes = const [];
    }
  }

  void _decideAll(ChangeDecision d) => setState(
    () => _changes = [
      for (final c in _changes) c.conflict == null ? c.decide(d) : c,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final n = roomCorners(widget.plan, _room).length;
    final accepted = _changes.any((c) => c.decision == ChangeDecision.accepted);
    final pending = _changes.any(
      (c) => c.decision == ChangeDecision.pending && c.conflict == null,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.compareWithRoom)),
      body: PageBody(
        children: [
          DropdownButtonFormField<String>(
            initialValue: _room,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.room),
            items: [
              for (final r in widget.plan.rooms.values)
                DropdownMenuItem(value: r.id, child: Text(r.name)),
            ],
            onChanged: (v) => setState(() {
              _room = v!;
              _first = 0;
              _anchor = 0;
              _compare();
            }),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: CustomPaint(
              painter: SurveyPainter(
                Survey(
                  id: 'plan',
                  startedAt: widget.survey.startedAt,
                  device: 'plan',
                  provenance: Provenance.manual,
                  corners: roomCorners(widget.plan, _room),
                  height: widget.survey.height,
                ),
                Theme.of(context).colorScheme.onSurface,
                Theme.of(context).colorScheme.secondary,
              ),
            ),
          ),
          DropdownButtonFormField<int>(
            key: ValueKey('first-$_room'),
            initialValue: _first,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.matchingCorner),
            items: [
              for (var i = 0; i < n; i++)
                DropdownMenuItem(value: i, child: Text(l.cornerNumber(i + 1))),
            ],
            onChanged: (v) => setState(() {
              _first = v!;
              _compare();
            }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: ValueKey('anchor-$_room'),
            initialValue: _anchor,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.anchorSide),
            items: [
              DropdownMenuItem(child: Text(l.anchorNone)),
              for (var i = 0; i < n; i++)
                DropdownMenuItem(value: i, child: Text(l.wallNumber(i + 1))),
            ],
            onChanged: (v) => setState(() {
              _anchor = v;
              _compare();
            }),
          ),
          SectionTitle(l.proposedChanges),
          if (_error != null)
            Notice(context.bi(_error!), error: true, icon: Icons.error_outline)
          else if (_changes.isEmpty)
            Text(l.noDifference)
          else ...[
            Text(l.proposedChangesHint),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _decideAll(ChangeDecision.accepted),
                  child: Text(l.acceptAll),
                ),
                TextButton(
                  onPressed: () => _decideAll(ChangeDecision.rejected),
                  child: Text(l.rejectAll),
                ),
              ],
            ),
          ],
          for (final (i, c) in _changes.indexed) _change(context, i, c, fmt),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: accepted && !pending
                ? () => guard(context, () async {
                    Navigator.pop(context, applyChanges(widget.plan, _changes));
                  })
                : null,
            child: Text(l.applyAccepted),
          ),
        ],
      ),
    );
  }

  Widget _change(BuildContext context, int i, ProposedChange c, Fmt fmt) {
    final l = context.l;
    final values = [
      if (c.before != null) fmt.length(c.before!),
      if (c.after != null) fmt.length(c.after!),
    ].join(' → ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.bi(c.label),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(values),
            Text(l.affects(c.affectedRooms.join(', '))),
            if (c.conflict != null)
              Notice(
                l.conflict(context.bi(c.conflict!.message)),
                error: true,
                icon: Icons.block,
              )
            else
              SegmentedButton<ChangeDecision>(
                emptySelectionAllowed: true,
                segments: [
                  ButtonSegment(
                    value: ChangeDecision.accepted,
                    label: Text(l.accept),
                  ),
                  ButtonSegment(
                    value: ChangeDecision.rejected,
                    label: Text(l.reject),
                  ),
                ],
                selected: {
                  if (c.decision != ChangeDecision.pending) c.decision,
                },
                onSelectionChanged: (v) => setState(() {
                  _changes = [..._changes];
                  _changes[i] = c.decide(
                    v.isEmpty ? ChangeDecision.pending : v.single,
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }
}
