import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';

/// Réglages de l'application, enregistrés localement.
@immutable
class AppSettings {
  const AppSettings({
    this.language,
    this.imperial = true,
    this.gst = '5',
    this.qst = '9.975',
  });

  factory AppSettings.fromMap(Map<String, String> m) {
    String rate(String key, String fallback) {
      final v = m[key];
      return v != null && Rational.tryParse(v) != null ? v : fallback;
    }

    return AppSettings(
      language: const {'fr', 'en'}.contains(m['language'])
          ? m['language']
          : null,
      imperial: m['imperial'] != 'false',
      gst: rate('gst', '5'),
      qst: rate('qst', '9.975'),
    );
  }

  /// null = langue de l'appareil.
  final String? language;
  final bool imperial;

  /// Taux en pourcentage, modifiables : à vérifier par l'utilisateur.
  final String gst, qst;

  Map<String, String> toMap() => {
    'language': language ?? '',
    'imperial': '$imperial',
    'gst': gst,
    'qst': qst,
  };

  AppSettings copyWith({
    String? Function()? language,
    bool? imperial,
    String? gst,
    String? qst,
  }) => AppSettings(
    language: language == null ? this.language : language(),
    imperial: imperial ?? this.imperial,
    gst: gst ?? this.gst,
    qst: qst ?? this.qst,
  );

  List<TaxRate> taxes(String lang) => [
    TaxRate(lang == 'en' ? 'GST' : 'TPS', rat(gst) / rat(100)),
    TaxRate(lang == 'en' ? 'QST' : 'TVQ', rat(qst) / rat(100)),
  ];
}
