import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../data/repository.dart';
import '../export/file_gateway.dart';
import '../platform/scan_bridge.dart';
import 'settings.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider(
  (ref) => ProjectRepository(ref.watch(databaseProvider)),
);

/// Réglages lus avant le démarrage de l'interface (voir main.dart).
final initialSettingsProvider = Provider((_) => const AppSettings());

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(initialSettingsProvider);

  Future<void> update(AppSettings next) async {
    final before = state.toMap();
    state = next;
    for (final e in next.toMap().entries) {
      if (before[e.key] != e.value) {
        await ref.read(repositoryProvider).saveSetting(e.key, e.value);
      }
    }
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

final projectsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchProjects(),
);

final projectProvider = StreamProvider.autoDispose.family(
  (ref, String id) => ref.watch(repositoryProvider).watchProject(id),
);

final revisionsProvider = StreamProvider.autoDispose.family(
  (ref, String planId) => ref.watch(repositoryProvider).watchRevisions(planId),
);

final trialsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchTrials(),
);

/// Vérifications de règles consignées sur cet appareil.
final reviewsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchReviews(),
);

/// Dernière sauvegarde complète partagée.
final backupProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(repositoryProvider).watchBackup(),
);

final fileGatewayProvider = Provider<FileGateway>((_) => const FileGateway());

final scanBridgeProvider = Provider<ScanBridge>((_) => const ScanBridge());

final scanCapabilitiesProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(scanBridgeProvider).capabilities(),
);
