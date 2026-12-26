import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/database.dart';
import 'format.dart';
import 'param_form.dart';
import 'result_view.dart';
import 'widgets.dart';

/// Calcul rapide, sans projet ni connexion.
class CalculatorPage extends ConsumerStatefulWidget {
  const CalculatorPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends ConsumerState<CalculatorPage> {
  late final Calculator _c = calculatorById(widget.id);
  ParamFormState? _form;

  Future<void> _save() async {
    final l = context.l, messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(repositoryProvider);
    final projects = await ref.read(projectsProvider.future);
    if (!mounted) return;
    final target = await showDialog<Object>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(l.saveToProject),
        children: [
          for (final p in projects)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, p),
              child: Text(p.name),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, true),
            child: Row(
              children: [
                const Icon(Icons.add),
                const SizedBox(width: 8),
                Text(l.newProject),
              ],
            ),
          ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    String? projectId = target is ProjectRow ? target.id : null;
    if (projectId == null) {
      final name = await askText(context, title: l.projectName);
      if (name == null) return;
      projectId = await repo.createProject(name);
    }
    if (!mounted) return;
    final name = await askText(
      context,
      title: l.estimateName,
      initial: context.bi(_c.name),
    );
    if (name == null || !mounted) return;
    final ok = await guard(
      context,
      () => repo.saveEstimate(
        projectId: projectId!,
        name: name,
        calculatorId: _c.id,
        params: _form!.values,
      ),
    );
    if (ok) messenger.showSnackBar(SnackBar(content: Text(l.saved)));
  }

  @override
  Widget build(BuildContext context) {
    // Garde la liste des projets chargée pour l'enregistrement.
    ref.watch(projectsProvider);
    final fmt = fmtOf(context, ref), outcome = computeOutcome(_form, _c.run);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.bi(_c.name)),
        actions: [
          IconButton(
            tooltip: context.l.saveToProject,
            icon: const Icon(Icons.save_outlined),
            onPressed: outcome.result == null ? null : _save,
          ),
        ],
      ),
      body: PageBody(
        children: [
          ParamForm(
            key: ValueKey(fmt.imperial),
            specs: _c.params,
            fmt: fmt,
            initial: _form?.values ?? const {},
            onChanged: (s) => setState(() => _form = s),
          ),
          SectionTitle(context.l.results),
          OutcomeView(outcome, fmt: fmt),
        ],
      ),
    );
  }
}

/// Résultat, erreur métier, ou saisie incomplète.
class Outcome {
  const Outcome({this.result, this.error});
  final EstimateResult? result;
  final Bi? error;
}

Outcome computeOutcome(
  ParamFormState? form,
  EstimateResult Function(Map<String, Object?>) run,
) {
  if (form == null || !form.complete) return const Outcome();
  try {
    return Outcome(result: run(form.values));
  } on EngineException catch (e) {
    return Outcome(error: e.message);
  }
}

class OutcomeView extends StatelessWidget {
  const OutcomeView(this.outcome, {super.key, required this.fmt});
  final Outcome outcome;
  final Fmt fmt;

  @override
  Widget build(BuildContext context) {
    if (outcome.result != null) return ResultView(outcome.result!, fmt: fmt);
    if (outcome.error != null) {
      return Notice(
        context.bi(outcome.error!),
        icon: Icons.error_outline,
        error: true,
      );
    }
    return Text(context.l.completeFields);
  }
}
