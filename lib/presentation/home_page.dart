import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'plan_thumb.dart';
import 'widgets.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.appTitle),
        actions: [
          IconButton(
            tooltip: l.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
      body: _tab == 0 ? const _Projects() : const _Calculators(),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add),
              label: Text(l.newProject),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_work_outlined),
            label: l.projects,
          ),
          NavigationDestination(
            icon: const Icon(Icons.calculate_outlined),
            label: l.quickCalc,
          ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context) async {
    final name = await askText(context, title: context.l.projectName);
    if (name == null) return;
    final id = await ref.read(repositoryProvider).createProject(name);
    if (context.mounted) context.go('/project/$id');
  }
}

class _Projects extends ConsumerWidget {
  const _Projects();

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l;
    try {
      final bytes = await ref.read(fileGatewayProvider).pick();
      if (bytes == null) return;
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map) throw const FormatException();
      final id = await ref
          .read(repositoryProvider)
          .importProject(json.cast<String, Object?>());
      if (context.mounted) context.go('/project/$id');
    } on FormatException {
      messenger.showSnackBar(SnackBar(content: Text(l.importFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, t = Theme.of(context).textTheme;
    final projects = ref.watch(projectsProvider);
    return PageBody(
      children: [
        Column(
          children: [
            // Logo original, affiché à sa taille native, sans déformation.
            Image.asset(
              'assets/branding/logo-original.png',
              width: 96,
              height: 96,
              semanticLabel: l.appTitle,
            ),
            const SizedBox(height: 8),
            Text(l.slogan, style: t.titleMedium, textAlign: TextAlign.center),
          ],
        ),
        SectionTitle(
          l.projects,
          trailing: TextButton.icon(
            onPressed: () => _import(context, ref),
            icon: const Icon(Icons.file_open_outlined),
            label: Text(l.importProject),
          ),
        ),
        ...switch (projects) {
          AsyncData(:final value) when value.isEmpty => [Text(l.noProjects)],
          AsyncData(:final value) => [
            for (final p in value)
              () {
                final b = ref.watch(projectProvider(p.id)).value;
                final plan = b?.plans
                    .map((r) => r.plan)
                    .where((x) => x.rooms.isNotEmpty)
                    .firstOrNull;
                void open() => context.go('/project/${p.id}');
                return PlanCard(
                  plan: plan,
                  house: b?.house,
                  name: p.name,
                  onTap: open,
                  child: ListTile(
                    title: Text(p.name),
                    subtitle: Text(
                      l.updatedAt(fmtOf(context, ref).date(p.updatedAt)),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: open,
                  ),
                );
              }(),
          ],
          AsyncError() => [Notice(l.loadError, error: true)],
          _ => [const Center(child: CircularProgressIndicator())],
        },
        const SizedBox(height: 16),
        // Avis exigé par Google dès l'accueil pour toute application ARCore.
        if (defaultTargetPlatform == TargetPlatform.android)
          Text(
            l.privacyArcore,
            style: t.bodySmall,
            textAlign: TextAlign.center,
          ),
        TextButton(
          onPressed: () => context.go('/settings'),
          child: Text(l.privacy),
        ),
        const SizedBox(height: 80),
      ],
    );
  }
}

IconData familyIcon(Family f) => switch (f) {
  Family.floors => Icons.grid_on,
  Family.wallsCeilings => Icons.format_paint_outlined,
  Family.trim => Icons.door_front_door_outlined,
  Family.framing => Icons.carpenter_outlined,
  Family.insulation => Icons.layers_outlined,
  Family.concrete => Icons.foundation,
  Family.exterior => Icons.roofing,
  Family.technical => Icons.plumbing,
  Family.furnishing => Icons.chair_outlined,
};

class _Calculators extends StatefulWidget {
  const _Calculators();
  @override
  State<_Calculators> createState() => _CalculatorsState();
}

class _CalculatorsState extends State<_Calculators> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final found = catalog
        .where(
          (c) => '${context.bi(c.name)} ${context.bi(c.family.label)}'
              .toLowerCase()
              .contains(_query),
        )
        .toList();
    return PageBody(
      children: [
        TextField(
          decoration: InputDecoration(
            labelText: context.l.search,
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.l.noResult),
          ),
        for (final f in Family.values)
          if (found.any((c) => c.family == f)) ...[
            SectionTitle(context.bi(f.label)),
            for (final c in found.where((c) => c.family == f))
              Card(
                child: ListTile(
                  leading: Icon(familyIcon(f)),
                  title: Text(context.bi(c.name)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/calc/${c.id}'),
                ),
              ),
          ],
      ],
    );
  }
}
