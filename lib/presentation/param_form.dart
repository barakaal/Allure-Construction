import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';

/// Valeurs saisies ou première erreur par champ.
class ParamFormState {
  const ParamFormState(this.values, this.errors);
  final Map<String, Object?> values;
  final Map<String, Bi> errors;
  bool get complete => errors.isEmpty;
}

/// Formulaire généré à partir des paramètres déclarés par un calculateur.
class ParamForm extends StatefulWidget {
  const ParamForm({
    super.key,
    required this.specs,
    required this.fmt,
    required this.onChanged,
    this.initial = const {},
  });
  final List<ParamSpec> specs;
  final Fmt fmt;
  final Map<String, Object?> initial;
  final ValueChanged<ParamFormState> onChanged;

  @override
  State<ParamForm> createState() => _ParamFormState();
}

class _Field {
  _Field(this.spec, this.controller, this.original, this.originalText);
  final ParamSpec spec;
  final TextEditingController controller;

  /// Valeur exacte conservée tant que le texte n'est pas modifié.
  final Quantity? original;
  final String originalText;
  bool touched = false;
}

class _ParamFormState extends State<ParamForm> {
  final _fields = <String, _Field>{};
  final _other = <String, Object?>{};

  Unit _unit(ParamSpec s) => widget.fmt.imperial ? s.imperial : s.metric;

  @override
  void initState() {
    super.initState();
    for (final s in widget.specs) {
      final v = widget.initial.containsKey(s.key)
          ? widget.initial[s.key]
          : s.initial;
      if (s.kind == ParamKind.choice || s.kind == ParamKind.flag) {
        _other[s.key] = v;
      } else {
        final q = v as Quantity?;
        final text = q == null ? '' : widget.fmt.input(q, _unit(s));
        _fields[s.key] = _Field(s, TextEditingController(text: text), q, text);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChanged(_read());
    });
  }

  @override
  void dispose() {
    for (final f in _fields.values) {
      f.controller.dispose();
    }
    super.dispose();
  }

  Quantity? _parse(_Field f) {
    final text = f.controller.text.trim();
    if (text.isEmpty) return null;
    if (text == f.originalText) return f.original;
    final unit = _unit(f.spec);
    return f.spec.dimension == Dimension.linear
        ? parseLength(text, defaultUnit: unit)
        : Quantity.of(parseNumber(text), unit);
  }

  Bi? _error(_Field f) {
    try {
      // Mêmes règles que le moteur : une seule source de validation.
      Params.validate([f.spec], {f.spec.key: _parse(f)});
      return null;
    } on EngineException catch (e) {
      return e.message;
    }
  }

  ParamFormState _read() {
    final values = {..._other};
    final errors = <String, Bi>{};
    for (final f in _fields.values) {
      final e = _error(f);
      if (e == null) {
        values[f.spec.key] = _parse(f);
      } else {
        errors[f.spec.key] = e;
      }
    }
    return ParamFormState(values, errors);
  }

  void _changed() {
    setState(() {});
    widget.onChanged(_read());
  }

  Future<void> _fromDimensions(_Field f) async {
    final q = await showDialog<Quantity>(
      context: context,
      builder: (_) => _DimensionsDialog(spec: f.spec, fmt: widget.fmt),
    );
    if (q == null) return;
    f
      ..touched = true
      ..controller.text = widget.fmt.input(q, _unit(f.spec));
    _changed();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (final s in widget.specs) _build(context, s)],
  );

  Widget _build(BuildContext context, ParamSpec s) {
    final label = context.bi(s.label);
    if (s.kind == ParamKind.flag) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: _other[s.key]! as bool,
        onChanged: (v) {
          _other[s.key] = v;
          _changed();
        },
      );
    }
    if (s.kind == ParamKind.choice) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DropdownButtonFormField<String>(
          initialValue: _other[s.key]! as String,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final e in s.choices.entries)
              DropdownMenuItem(value: e.key, child: Text(context.bi(e.value))),
          ],
          onChanged: (v) {
            _other[s.key] = v;
            _changed();
          },
        ),
      );
    }
    final f = _fields[s.key]!, unit = _unit(s), l = context.l;
    final error = f.touched ? _error(f) : null;
    final helper = switch (s.source) {
      ParamSource.manufacturer => l.sourceManufacturer,
      ParamSource.hypothesis => l.sourceHypothesis,
      ParamSource.approvedPlan => l.sourceApprovedPlan,
      ParamSource.measurement => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        key: ValueKey('param-${s.key}'),
        controller: f.controller,
        keyboardType: s.dimension == Dimension.linear
            ? TextInputType.text
            : const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: s.optional ? '$label (${l.optional})' : label,
          helperText: helper,
          helperMaxLines: 3,
          errorText: error == null ? null : context.bi(error),
          errorMaxLines: 3,
          suffixText: unit.symbol(context.lang),
          suffixIcon: s.plan == null && s.key != 'area'
              ? null
              : IconButton(
                  tooltip: l.fromDimensions,
                  icon: const Icon(Icons.straighten),
                  onPressed: () => _fromDimensions(f),
                ),
        ),
        onChanged: (_) {
          f.touched = true;
          _changed();
        },
      ),
    );
  }
}

/// Assistant : surface ou périmètre à partir des dimensions d'une pièce.
class _DimensionsDialog extends StatefulWidget {
  const _DimensionsDialog({required this.spec, required this.fmt});
  final ParamSpec spec;
  final Fmt fmt;
  @override
  State<_DimensionsDialog> createState() => _DimensionsDialogState();
}

class _DimensionsDialogState extends State<_DimensionsDialog> {
  final _state = ValueNotifier<ParamFormState?>(null);

  bool get _walls => widget.spec.plan == PlanMeasure.wallGrossArea;
  bool get _linear => widget.spec.dimension == Dimension.linear;

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  Quantity? _value(ParamFormState? s) {
    if (s == null || !s.complete) return null;
    final l = s.values['l']! as Quantity, w = s.values['w']! as Quantity;
    if (_walls) return (l + w).scale(2) * (s.values['h']! as Quantity);
    return _linear ? (l + w).scale(2) : l * w;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(l.fromDimensions),
      content: SingleChildScrollView(
        child: ParamForm(
          fmt: widget.fmt,
          specs: [
            lengthParam('l', 'Longueur', 'Length'),
            lengthParam('w', 'Largeur', 'Width'),
            if (_walls)
              lengthParam('h', 'Hauteur', 'Height', fallback: ('8', Unit.foot)),
          ],
          onChanged: (s) => _state.value = s,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        ValueListenableBuilder(
          valueListenable: _state,
          builder: (context, s, _) {
            final v = _value(s);
            return FilledButton(
              onPressed: v == null ? null : () => Navigator.pop(context, v),
              child: Text(
                v == null ? l.ok : l.useValue(widget.fmt.quantity(v)),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Boîte de dialogue générique autour d'un [ParamForm]. [onSubmit] peut lever
/// une [EngineException], affichée dans la boîte sans la fermer.
Future<bool> showParamDialog(
  BuildContext context, {
  required String title,
  required Fmt fmt,
  required List<ParamSpec> specs,
  required void Function(Map<String, Object?> values) onSubmit,
  Map<String, Object?> initial = const {},
  String? action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ParamDialog(title, fmt, specs, initial, onSubmit, action),
    ) ??
    false;

class _ParamDialog extends StatefulWidget {
  const _ParamDialog(
    this.title,
    this.fmt,
    this.specs,
    this.initial,
    this.onSubmit,
    this.action,
  );
  final String title;
  final Fmt fmt;
  final List<ParamSpec> specs;
  final Map<String, Object?> initial;
  final void Function(Map<String, Object?>) onSubmit;
  final String? action;
  @override
  State<_ParamDialog> createState() => _ParamDialogState();
}

class _ParamDialogState extends State<_ParamDialog> {
  ParamFormState? _state;
  Bi? _error;

  void _submit() {
    try {
      widget.onSubmit(_state!.values);
      Navigator.pop(context, true);
    } on EngineException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ParamForm(
              specs: widget.specs,
              initial: widget.initial,
              fmt: widget.fmt,
              onChanged: (s) => setState(() {
                _state = s;
                _error = null;
              }),
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  context.bi(_error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l.cancel),
      ),
      FilledButton(
        onPressed: _state?.complete ?? false ? _submit : null,
        child: Text(widget.action ?? context.l.ok),
      ),
    ],
  );
}
