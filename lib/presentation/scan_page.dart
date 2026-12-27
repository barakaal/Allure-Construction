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
import 'trials_page.dart';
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

  /// Identifiant de la mesure en cours, pour le journal d'essais.
  String _shot = newId();

  /// Mesures de la page déjà comparées au ruban.
  final _logged = <String>{};
  PointDistance? _distance;
  TrialCondition _condition = TrialCondition.normal;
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

  Map<String, String> _labels() {
    final l = context.l;
    return {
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
      'firstPoint': l.scanFirstPoint,
      'secondPoint': l.scanSecondPoint,
      'aimPoint': l.scanAimPoint,
      'takePoint': l.scanTakePoint,
      'door': l.scanDoor,
      'window': l.scanWindow,
      'aimWall': l.scanAimWall,
      'openingLow': l.scanOpeningLow,
      'openingHigh': l.scanOpeningHigh,
      'badOpening': l.scanBadOpening,
      'closeFirst': l.scanCloseFirst,
      'addOpenings': l.scanAddOpenings,
    };
  }

  /// Ajoute un essai au journal. [measured] nul : la mesure a échoué.
  Future<void> _log(
    TrialKind kind,
    String part, {
    Quantity? measured,
    Quantity? reference,
    Provenance source = Provenance.ar,
    String? device,
  }) => ref
      .read(repositoryProvider)
      .saveTrial(
        ScanTrial(
          id: '$_shot-$part',
          at: DateTime.now(),
          device:
              device ?? ref.read(scanCapabilitiesProvider).value?.device ?? '',
          source: source,
          kind: kind,
          condition: _condition,
          measured: measured,
          reference: reference,
        ),
      );

  /// Ouvre la caméra; un échec, contrairement à une annulation, est noté.
  Future<void> _camera(
    TrialKind kind,
    Provenance source,
    Future<void> Function() measure,
  ) async {
    final l = context.l;
    ScaffoldMessenger.of(context).clearSnackBars();
    _shot = newId();
    try {
      await measure();
    } on EngineException catch (e) {
      await _log(kind, 'failed', source: source);
      if (mounted) _message(context.bi(e.message));
    } on FormatException {
      await _log(kind, 'failed', source: source);
      if (mounted) _message(l.scanFailed);
    } on PlatformException catch (e) {
      if (e.code == 'failed') await _log(kind, 'failed', source: source);
      if (!mounted) return;
      _message(switch (e.code) {
        'permission_denied' => l.scanPermissionDenied,
        'unsupported' => l.scanManualOnly,
        _ => l.scanFailed,
      });
    }
  }

  Future<void> _twoPoints(bool imperial) =>
      _camera(TrialKind.distance, Provenance.ar, () async {
        final d = await ref
            .read(scanBridgeProvider)
            .distance(imperial: imperial, labels: _labels());
        if (d != null && mounted) setState(() => _distance = d);
      });

  Future<void> _scan(ScanSupport mode, bool imperial) => _camera(
    TrialKind.side,
    mode == ScanSupport.roomCapture ? Provenance.lidar : Provenance.ar,
    () async {
      final c = await ref
          .read(scanBridgeProvider)
          .capture(mode, imperial: imperial, labels: _labels());
      if (c == null || !mounted) return;
      final back = c.returnPoint;
      if (back != null) {
        var path = (back - c.corners.last).norm;
        for (var i = 1; i < c.corners.length; i++) {
          path += (c.corners[i] - c.corners[i - 1]).norm;
        }
        await _log(
          TrialKind.closure,
          'closure',
          measured: Quantity((back - c.corners.first).norm, Dimension.linear),
          reference: Quantity(path, Dimension.linear),
          source: c.provenance,
          device: c.device,
        );
        if (!mounted) return;
      }
      setState(() {
        _distance = null;
        _capture = c;
        _reference = null;
        _distribute = false;
        _useHeight(c.height);
      });
    },
  );

  /// Demande la longueur au ruban d'une mesure et la note au journal.
  Future<void> _compareTape(
    Fmt fmt,
    String title,
    TrialKind kind,
    String part,
    Quantity measured, {
    required Provenance source,
    required String device,
    void Function(Quantity real)? then,
  }) async {
    Quantity? real;
    await showParamDialog(
      context,
      title: title,
      fmt: fmt,
      specs: [
        lengthParam('real', 'Longueur réelle au ruban', 'Actual tape length'),
      ],
      onSubmit: (v) => real = v['real']! as Quantity,
    );
    final tape = real;
    if (tape == null) return;
    await _log(
      kind,
      part,
      measured: measured,
      reference: tape,
      source: source,
      device: device,
    );
    if (!mounted) return;
    // Dit sous la mesure : le bas de l'écran reste libre pour les boutons.
    setState(() => _logged.add('$_shot-$part'));
    then?.call(tape);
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

  Future<void> _calibrate(Fmt fmt, int side) {
    final c = _capture!;
    final raw = c
        .toSurvey(
          id: _id,
          takenAt: _started,
          height: Quantity.of(1, Unit.metre),
        )
        .sideLength(side);
    return _compareTape(
      fmt,
      context.l.calibrateSide(side + 1),
      TrialKind.side,
      'side-${side + 1}',
      raw,
      source: c.provenance,
      device: c.device,
      then: (real) => setState(() {
        _reference = (side, real);
        _useHeight(c.height?.scale((real / raw).si));
      }),
    );
  }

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
      appBar: AppBar(
        title: Text(l.scan),
        actions: [
          IconButton(
            tooltip: l.trials,
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const TrialsPage())),
          ),
        ],
      ),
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
            OutlinedButton.icon(
              onPressed: () => _twoPoints(fmt.imperial),
              icon: const Icon(Icons.linear_scale),
              label: Text(l.scanTwoPoints),
            ),
            if (_distance case final d?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${l.scanLastDistance} : ${fmt.length(d.length)}'),
                subtitle: Text(
                  _logged.contains('$_shot-distance')
                      ? l.trialLogged
                      : l.scanTapToCompare,
                ),
                trailing: const Icon(Icons.straighten),
                onTap: () => _compareTape(
                  fmt,
                  l.scanLastDistance,
                  TrialKind.distance,
                  'distance',
                  d.length,
                  source: d.provenance,
                  device: d.device,
                ),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TrialCondition>(
              initialValue: _condition,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.trialCondition),
              items: [
                for (final c in TrialCondition.values)
                  DropdownMenuItem(value: c, child: Text(context.bi(c.label))),
              ],
              onChanged: (v) => setState(() => _condition = v!),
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
                onTap: () => _calibrate(fmt, i),
              ),
            if (_capture!.height case final h?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.height)),
                title: Text(fmt.length(h)),
                subtitle: Text(
                  [
                    l.scanCeilingMeasured,
                    if (_logged.contains('$_shot-height')) l.trialLogged,
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.straighten),
                onTap: () => _compareTape(
                  fmt,
                  l.scanCeilingMeasured,
                  TrialKind.height,
                  'height',
                  h,
                  source: _capture!.provenance,
                  device: _capture!.device,
                  then: (real) => setState(() => _useHeight(real)),
                ),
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
                    length: fmt.length,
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
  SurveyPainter(this.survey, this.color, this.accent, {this.length});

  /// Met les cotes en forme; sans elle, seuls les numéros sont dessinés.
  final String Function(Quantity)? length;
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
    // Portes et fenêtres relevées, à leur place sur le côté.
    for (final o in survey.openings) {
      final a = pts[o.side], b = pts[(o.side + 1) % pts.length];
      final along = (b - a) / (b - a).distance;
      final from = a + along * o.offset.si.toDouble();
      canvas.drawLine(
        v.toScreen(from),
        v.toScreen(from + along * o.width.si.toDouble()),
        Paint()
          ..color = accent
          ..strokeWidth = o.kind == OpeningKind.window ? 5 : 9,
      );
    }
    void write(String text, Offset at, Color color, {bool centred = false}) {
      final t = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t
        ..paint(canvas, centred ? at - t.size.center(Offset.zero) : at)
        ..dispose();
    }

    for (final (i, p) in pts.indexed) {
      write('${i + 1}', v.toScreen(p) + const Offset(4, 4), accent);
    }
    final format = length;
    if (format == null) return;
    // Cotes à l'intérieur du contour, à côté du milieu de chaque trait.
    final middle = v.toScreen(box.center);
    for (var i = 0; i < pts.length; i++) {
      final at = v.toScreen((pts[i] + pts[(i + 1) % pts.length]) / 2);
      final inward = middle - at;
      if (inward.distance < 48) continue;
      write(
        format(survey.sideLength(i)),
        at + inward / inward.distance * 26,
        color,
        centred: true,
      );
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
