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
    this.region = Region.qc,
    this.city = '',
    this.simulatePrices = true,
    this.store,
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
      region: Region.values.asNameMap()[m['region']] ?? Region.qc,
      city: m['city'] ?? '',
      simulatePrices: m['webPrices'] != 'false',
      store: Store.values.asNameMap()[m['store']],
    );
  }

  /// null = langue de l'appareil.
  final String? language;
  final bool imperial;

  /// Taux en pourcentage, modifiables : à vérifier par l'utilisateur.
  final String gst, qst;

  /// Région des prix en ligne et des taxes proposées.
  final Region region;

  /// Ville, facultative : précise seulement les recherches en ligne.
  final String city;

  /// Combler les prix manquants par des prix relevés en ligne.
  final bool simulatePrices;

  /// Quincaillerie dont les prix passent d'abord; null = aucune préférée.
  final Store? store;

  Map<String, String> toMap() => {
    'language': language ?? '',
    'imperial': '$imperial',
    'gst': gst,
    'qst': qst,
    'region': region.name,
    'city': city,
    'webPrices': '$simulatePrices',
    'store': store?.name ?? '',
  };

  AppSettings copyWith({
    String? Function()? language,
    bool? imperial,
    String? gst,
    String? qst,
    String? city,
    bool? simulatePrices,
    Store? Function()? store,
  }) => AppSettings(
    language: language == null ? this.language : language(),
    imperial: imperial ?? this.imperial,
    gst: gst ?? this.gst,
    qst: qst ?? this.qst,
    region: region,
    city: city ?? this.city,
    simulatePrices: simulatePrices ?? this.simulatePrices,
    store: store == null ? this.store : store(),
  );

  /// Change de région et propose ses taux de taxe.
  AppSettings inRegion(Region r) => AppSettings(
    language: language,
    imperial: imperial,
    gst: r.federal,
    qst: r.provincial,
    region: r,
    city: r == region ? city : '',
    simulatePrices: simulatePrices,
    store: store != null && store!.serves(r) ? store : null,
  );

  List<TaxRate> taxes(String lang) => [
    TaxRate(region.federalName.of(lang), rat(gst) / rat(100)),
    if (region.provincialName case final name?)
      TaxRate(name.of(lang), rat(qst) / rat(100)),
  ];
}
