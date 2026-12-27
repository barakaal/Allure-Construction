import 'package:meta/meta.dart';

/// Texte bilingue porté par le moteur (libellés, formules, hypothèses).
@immutable
class Bi {
  const Bi(this.fr, this.en);

  /// Même texte dans les deux langues.
  const Bi.same(String text) : fr = text, en = text;
  final String fr;
  final String en;

  String of(String languageCode) => languageCode == 'en' ? en : fr;

  Map<String, Object?> toJson() => {'fr': fr, 'en': en};
  static Bi fromJson(Map<String, Object?> j) =>
      Bi(j['fr']! as String, j['en']! as String);

  @override
  bool operator ==(Object other) =>
      other is Bi && other.fr == fr && other.en == en;
  @override
  int get hashCode => Object.hash(fr, en);
  @override
  String toString() => fr;
}

/// Erreur métier : entrée refusée par le moteur, avec message affichable.
class EngineException implements Exception {
  const EngineException(this.code, this.message, {this.field});
  final String code;
  final Bi message;

  /// Clé du paramètre fautif, si applicable.
  final String? field;

  @override
  String toString() => 'EngineException($code): ${message.fr}';
}
