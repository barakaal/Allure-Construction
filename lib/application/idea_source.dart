import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Fournisseur d'idées de décoration. Il reçoit un plan en lecture et rend des
/// apparences : [DecorIdea] ne sait rien décrire d'autre.
///
/// Aucun service en ligne n'est branché : il faudrait une clé, un budget et
/// l'accord du propriétaire. Une idée venue d'un assistant externe passe par
/// [ideaRequest] et [readIdea], à la main.
abstract interface class IdeaSource {
  Future<List<DecorIdea>> ideas(Plan plan, List<String> rooms);
}

/// Ambiances calculées sur l'appareil, hors ligne.
class LocalIdeas implements IdeaSource {
  const LocalIdeas();
  @override
  Future<List<DecorIdea>> ideas(Plan plan, List<String> rooms) async => [
    for (final m in decorMoods) moodIdea(plan, m, rooms),
  ];
}

final ideaSourceProvider = Provider<IdeaSource>((_) => const LocalIdeas());
