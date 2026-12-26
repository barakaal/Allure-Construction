import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'application/providers.dart';
import 'l10n/app_localizations.dart';
import 'presentation/calculator_page.dart';
import 'presentation/estimate_page.dart';
import 'presentation/home_page.dart';
import 'presentation/house_page.dart';
import 'presentation/levels_page.dart';
import 'presentation/plan_editor_page.dart';
import 'presentation/project_page.dart';
import 'presentation/scan_page.dart';
import 'presentation/settings_page.dart';
import 'presentation/theme.dart';

GoRouter buildRouter() => GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const HomePage(),
      routes: [
        GoRoute(
          path: 'calc/:id',
          builder: (_, s) => CalculatorPage(id: s.pathParameters['id']!),
        ),
        GoRoute(path: 'settings', builder: (_, _) => const SettingsPage()),
        GoRoute(
          path: 'project/:project',
          builder: (_, s) => ProjectPage(id: s.pathParameters['project']!),
          routes: [
            GoRoute(
              path: 'estimate/:estimate',
              builder: (_, s) => EstimatePage(
                projectId: s.pathParameters['project']!,
                estimateId: s.pathParameters['estimate'] == 'new'
                    ? null
                    : s.pathParameters['estimate'],
                calculatorId: s.uri.queryParameters['calc'],
                planId: s.uri.queryParameters['plan'],
                list: s.uri.queryParameters['list'],
                manual: s.extra as Map<String, Object?>?,
              ),
            ),
            GoRoute(
              path: 'house',
              builder: (_, s) =>
                  HousePage(projectId: s.pathParameters['project']!),
            ),
            GoRoute(
              path: 'levels',
              builder: (_, s) =>
                  LevelsPage(projectId: s.pathParameters['project']!),
            ),
            GoRoute(
              path: 'plan/:plan',
              builder: (_, s) => PlanEditorPage(
                key: ValueKey(s.pathParameters['plan']),
                projectId: s.pathParameters['project']!,
                planId: s.pathParameters['plan']!,
              ),
              routes: [
                GoRoute(
                  path: 'scan',
                  builder: (_, s) => ScanPage(
                    projectId: s.pathParameters['project']!,
                    planId: s.pathParameters['plan']!,
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

class AllureApp extends ConsumerStatefulWidget {
  const AllureApp({super.key});
  @override
  ConsumerState<AllureApp> createState() => _AllureAppState();
}

class _AllureAppState extends ConsumerState<AllureApp> {
  final _router = buildRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(settingsProvider.select((s) => s.language));
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (c) => AppLocalizations.of(c).appTitle,
      routerConfig: _router,
      theme: allureTheme(Brightness.light),
      darkTheme: allureTheme(Brightness.dark),
      locale: language == null ? null : Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    );
  }
}
