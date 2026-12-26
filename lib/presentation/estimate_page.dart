import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'calculator_page.dart';
import 'format.dart';
import 'param_form.dart';
import 'widgets.dart';

/// Création ou modification d'une estimation enregistrée dans un projet,
/// manuelle ou liée à un plan.
class EstimatePage extends ConsumerStatefulWidget {
  const EstimatePage({
    super.key,
    required this.projectId,
    this.estimateId,
    this.calculatorId,
    this.planId,
    this.list,
    this.manual,
  });

  /// Valeurs déjà relevées, pour un calcul sans plan.
  final Map<String, Object?>? manual;
  final String projectId;
  final String? estimateId;

  /// Choix de départ d'une nouvelle estimation.
  final String? calculatorId, planId;

  /// Liste automatique dont partir : ses pièces et ses réglages.
  final String? list;
  @override
  ConsumerState<EstimatePage> createState() => _EstimatePageState();
}

class _EstimatePageState extends ConsumerState<EstimatePage> {
  bool _loaded = false;
  String? _calculator, _planId, _name;
  Set<String> _rooms = {};
  Map<String, Object?> _initial = const {};
  ParamFormState? _form;

  void _load(ProjectBundle b) {
    if (_loaded) return;
    _loaded = true;
    final e = b.estimates.where((e) => e.id == widget.estimateId).firstOrNull;
    if (e == null) {
      final drawn = b.plans.where((p) => p.plan.rooms.isNotEmpty);
      _planId =
          (drawn.where((p) => p.id == widget.planId).firstOrNull ??
                  drawn.firstOrNull)
              ?.id;
      _calculator = widget.calculatorId;
      if (widget.manual case final m?) {
        _planId = null;
        _initial = m;
      }
      if (_planId != null) _rooms = _roomsOf(b, _planId!);
      if (widget.list != null && _planId != null) {
        final from = b
            .listsFor(_planId!)
            .where((x) => x.spec?.key == widget.list)
            .firstOrNull;
        if (from != null) {
          _rooms = from.spec!.rooms.toSet();
          _initial = from.spec!.values;
          _name = from.title(context.lang, withPlan: b.plans.length > 1);
        }
      }
      return;
    }
    _calculator = e.calculatorId;
    _planId = e.planId;
    _name = e.name;
    _rooms = e.planId == null
        ? {}
        : e.rooms.toSet().intersection(_roomsOf(b, e.planId!));
    _initial = e.inputs;
  }

  Set<String> _roomsOf(ProjectBundle b, String planId) =>
      b.plans.firstWhere((p) => p.id == planId).plan.rooms.keys.toSet();

  Future<void> _save() async {
    final c = anyCalculator(_calculator!);
    final name = await askText(
      context,
      title: context.l.estimateName,
      initial: _name ?? context.bi(c.name),
    );
    if (name == null || !mounted) return;
    final router = GoRouter.of(context);
    final ok = await guard(
      context,
      () => ref
          .read(repositoryProvider)
          .saveEstimate(
            id: widget.estimateId,
            projectId: widget.projectId,
            name: name,
            calculatorId: c.id,
            params: _form!.values,
            planId: _planId,
            roomIds: _rooms.toList(),
          ),
    );
    if (ok) router.go('/project/${widget.projectId}');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final bundle = ref.watch(projectProvider(widget.projectId)).value;
    if (bundle == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    _load(bundle);
    final plans = {
      for (final p in bundle.plans)
        if (p.plan.rooms.isNotEmpty) p.id: p,
    };
    final row = plans[_planId], plan = row?.plan;
    final within = plan == null
        ? null
        : Storeys.of(bundle.house, _planId!, plan);
    final choices = plan == null
        ? catalog
        : [
            ...planCalculators,
            if (envelopeCalculators.contains(_calculator))
              anyCalculator(_calculator!),
          ];
    if (!choices.any((c) => c.id == _calculator)) _calculator = null;
    final c = _calculator == null ? null : anyCalculator(_calculator!);
    final outcome = c == null
        ? const Outcome()
        : computeOutcome(
            _form,
            (v) => plan == null
                ? c.run(v)
                : runOnPlan(c, plan, _rooms, v, within: within),
          );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.estimateId == null ? l.newEstimate : _name ?? ''),
        actions: [
          IconButton(
            tooltip: l.save,
            icon: const Icon(Icons.save_outlined),
            onPressed: outcome.result == null ? null : _save,
          ),
        ],
      ),
      body: PageBody(
        children: [
          if (plans.isNotEmpty)
            DropdownButtonFormField<String?>(
              initialValue: plan == null ? null : _planId,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.measurementSource),
              items: [
                DropdownMenuItem(child: Text(l.manualEntry)),
                for (final p in plans.values)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(l.fromPlan(p.name)),
                  ),
              ],
              onChanged: (v) => setState(() {
                _planId = v;
                _rooms = v == null ? {} : _roomsOf(bundle, v);
                _form = null;
              }),
            ),
          if (plan != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final r in plan.rooms.values)
                    FilterChip(
                      label: Text(r.name),
                      selected: _rooms.contains(r.id),
                      onSelected: (on) => setState(() {
                        _rooms = {..._rooms};
                        on ? _rooms.add(r.id) : _rooms.remove(r.id);
                      }),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('calc-$_planId'),
            initialValue: _calculator,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.calculator),
            items: [
              for (final x in choices)
                DropdownMenuItem(value: x.id, child: Text(context.bi(x.name))),
            ],
            onChanged: (v) => setState(() {
              _calculator = v;
              _initial = const {};
              _form = null;
            }),
          ),
          if (c != null) ...[
            ParamForm(
              key: ValueKey((c.id, _planId, fmt.imperial)),
              specs: plan == null ? c.params : planParams(c),
              fmt: fmt,
              initial: _form?.values ?? _initial,
              onChanged: (s) => setState(() => _form = s),
            ),
            SectionTitle(l.results),
            OutcomeView(outcome, fmt: fmt),
          ],
        ],
      ),
    );
  }
}
