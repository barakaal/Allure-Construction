import 'package:meta/meta.dart';

import 'text.dart';

/// Grandes étapes d'un chantier résidentiel, dans leur ordre habituel. Cet
/// ordre est une aide-mémoire, pas une exigence.
enum SiteStage {
  prepare(Bi('Préparer', 'Prepare')),
  foundation(Bi('Fondation', 'Foundation')),
  structure(Bi('Structure', 'Structure')),
  shell(Bi('Toit et extérieur', 'Roof & exterior')),
  services(Bi('Plomberie, électricité, air', 'Plumbing, electrical, air')),
  walls(Bi('Isolation et murs', 'Insulation & walls')),
  finish(Bi('Finition', 'Finishing')),
  handover(Bi('Terminer', 'Wrap up'));

  const SiteStage(this.label);
  final Bi label;
}

/// Étape proposée quand le projet contient un des calculs de [from].
@immutable
class SiteStep {
  const SiteStep(this.id, this.stage, this.title, [this.from = const {}]);

  /// Stable : retient ce que l'utilisateur en a fait.
  final String id;
  final SiteStage stage;
  final Bi title;

  /// Calculs dont les matériaux servent à cette étape; vide : toujours.
  final Set<String> from;
}

const List<SiteStep> siteSteps = [
  SiteStep(
    'permits',
    SiteStage.prepare,
    Bi(
      'Demander à la municipalité quels permis sont requis',
      'Ask the municipality which permits are required',
    ),
  ),
  SiteStep(
    'measures',
    SiteStage.prepare,
    Bi('Contrôler les mesures au ruban', 'Check measurements with a tape'),
  ),
  SiteStep(
    'excavation',
    SiteStage.foundation,
    Bi(
      'Localiser les services enfouis, puis excaver',
      'Locate buried services, then excavate',
    ),
    {'foundation_earth'},
  ),
  SiteStep(
    'winter_concrete',
    SiteStage.foundation,
    Bi(
      'Hiver : garder le sol hors gel et préparer la protection avant la coulée',
      'Winter: keep the ground from freezing and get protection ready before the pour',
    ),
    {'foundation_winter'},
  ),
  SiteStep(
    'foundation',
    SiteStage.foundation,
    Bi('Fondation et béton', 'Foundation and concrete'),
    {
      'foundation',
      'foundation_build',
      'concrete_linear',
      'concrete_slab',
      'rebar',
      'aggregate',
    },
  ),
  SiteStep(
    'backfill',
    SiteStage.foundation,
    Bi(
      'Vérifier drain et imperméabilisation, puis remblayer',
      'Check drain and waterproofing, then backfill',
    ),
    {'foundation_earth'},
  ),
  SiteStep(
    'floors',
    SiteStage.structure,
    Bi('Charpente des planchers', 'Floor framing'),
    {'floor_framing'},
  ),
  SiteStep(
    'walls',
    SiteStage.structure,
    Bi('Ossature des murs', 'Wall framing'),
    {'wall_framing', 'nails', 'sheathing'},
  ),
  SiteStep('stairs', SiteStage.structure, Bi('Escaliers', 'Stairs'), {
    'stair_framing',
    'stairs',
  }),
  SiteStep(
    'roof_frame',
    SiteStage.structure,
    Bi('Charpente du toit', 'Roof framing'),
    {'roof_framing'},
  ),
  SiteStep(
    'roofing',
    SiteStage.shell,
    Bi('Couverture du toit et gouttières', 'Roofing and gutters'),
    {'roofing', 'roof_edges', 'roof_cold', 'eaves', 'downspouts'},
  ),
  SiteStep(
    'openings',
    SiteStage.shell,
    Bi('Portes et fenêtres', 'Doors and windows'),
    {'openings'},
  ),
  SiteStep(
    'siding',
    SiteStage.shell,
    Bi('Revêtement extérieur', 'Exterior siding'),
    {'siding', 'siding_trim'},
  ),
  SiteStep('deck', SiteStage.shell, Bi('Terrasse', 'Deck'), {
    'decking',
    'deck_framing',
  }),
  SiteStep('plumbing', SiteStage.services, Bi('Plomberie', 'Plumbing'), {
    'net_plumbing',
  }),
  SiteStep(
    'electrical',
    SiteStage.services,
    Bi('Fils et boîtes électriques', 'Wiring and electrical boxes'),
    {'net_electrical'},
  ),
  SiteStep(
    'hvac',
    SiteStage.services,
    Bi('Chauffage et ventilation', 'Heating and ventilation'),
    {'net_hvac', 'technical_run'},
  ),
  SiteStep(
    'photos',
    SiteStage.services,
    Bi(
      'Photographier tuyaux et fils avant de fermer les murs',
      'Photograph pipes and wires before closing the walls',
    ),
    {'net_plumbing', 'net_electrical', 'net_hvac'},
  ),
  SiteStep(
    'insulation',
    SiteStage.walls,
    Bi('Isolant et membranes', 'Insulation and membranes'),
    {'insulation', 'membrane', 'sealing', 'furring'},
  ),
  SiteStep(
    'drywall',
    SiteStage.walls,
    Bi('Gypse et joints', 'Drywall and joints'),
    {'drywall', 'suspended_ceiling'},
  ),
  SiteStep('paint', SiteStage.finish, Bi('Peinture', 'Painting'), {'paint'}),
  SiteStep(
    'flooring',
    SiteStage.finish,
    Bi('Revêtements de sol', 'Floor coverings'),
    {'floor_covering', 'tile', 'transitions', 'adhesive'},
  ),
  SiteStep(
    'trim',
    SiteStage.finish,
    Bi('Plinthes, cadrages et moulures', 'Baseboards, casings and moldings'),
    {'baseboard', 'casing', 'molding'},
  ),
  SiteStep(
    'fixtures',
    SiteStage.finish,
    Bi('Armoires, appareils et mobilier', 'Cabinets, fixtures and furniture'),
    {'furnishings'},
  ),
  SiteStep(
    'inspection',
    SiteStage.handover,
    Bi(
      'Faire le tour et noter les corrections',
      'Walk through and list corrections',
    ),
  ),
  SiteStep(
    'papers',
    SiteStage.handover,
    Bi('Ranger factures et garanties', 'File invoices and warranties'),
  ),
];

/// Étapes utiles à un projet qui contient les [calculators] indiqués.
List<SiteStep> stepsFor(Set<String> calculators) => [
  for (final s in siteSteps)
    if (s.from.isEmpty || s.from.any(calculators.contains)) s,
];
