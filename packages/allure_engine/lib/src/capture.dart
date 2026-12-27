import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'geometry.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'survey.dart';
import 'text.dart';

typedef _P = ({double x, double y});

double _dist(_P a, _P b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

/// Distance mesurée entre deux points visés par l'utilisateur.
@immutable
class PointDistance {
  const PointDistance(this.length, this.provenance, this.device, this.quality);
  final Quantity length;
  final Provenance provenance;
  final String device;
  final TrackingQuality quality;

  factory PointDistance.fromJson(Map<Object?, Object?> j) {
    final d = j['distance'];
    if (j['schema'] != Capture.schema ||
        j['version'] != 1 ||
        d is! num ||
        !d.isFinite ||
        d <= 0) {
      throw const FormatException('Mesure native non prise en charge');
    }
    return PointDistance(
      Capture._length(d.toDouble()),
      _source(j['source']),
      j['device'] as String? ?? '',
      TrackingQuality.values.asNameMap()[j['quality']] ??
          TrackingQuality.unknown,
    );
  }
}

Provenance _source(Object? v) => switch (v) {
  'ar' => Provenance.ar,
  'lidar' => Provenance.lidar,
  'fixture' => Provenance.fixture,
  _ => throw const FormatException('Provenance inconnue'),
};

/// Données brutes d'un adaptateur natif, en mètres, projetées au sol (x vers
/// la droite, y vers le haut du plan). Deux formes : coins successifs pointés
/// par l'utilisateur, ou murs reconstruits par la plateforme.
///
/// Les capteurs donnent des `double`; ils sont arrondis explicitement au
/// dixième de millimètre, ce qui ne dit rien de la précision de la mesure.
@immutable
class Capture {
  const Capture._({
    required this.provenance,
    required this.device,
    required this.quality,
    required this.corners,
    required this.returnPoint,
    required this.height,
    required this.openings,
    required this.warnings,
  });

  static const schema = 'allure.capture';

  final Provenance provenance;
  final String device;
  final TrackingQuality quality;
  final List<Pt> corners;
  final Pt? returnPoint;

  /// Hauteur mesurée, null si l'utilisateur ne l'a pas relevée.
  final Quantity? height;
  final List<SurveyOpening> openings;

  /// Éléments écartés ou ajustés, à montrer à l'utilisateur.
  final List<Bi> warnings;

  /// Écart maximal entre deux murs voisins pour former un coin.
  static const maxGap = 0.5;

  factory Capture.fromJson(Map<Object?, Object?> j) {
    if (j['schema'] != schema || j['version'] != 1) {
      throw const FormatException('Relevé natif non pris en charge');
    }
    double number(Object? v) {
      final d = (v! as num).toDouble();
      if (!d.isFinite) throw const FormatException('Mesure non finie');
      return d;
    }

    _P point(Object? v) {
      final [x, y] = v! as List;
      return (x: number(x), y: number(y));
    }

    Iterable<Map<Object?, Object?>> maps(String k) =>
        (j[k] as List? ?? const []).cast<Map<Object?, Object?>>();

    final warnings = <Bi>[];
    final walls = [
      for (final w in maps('walls')) (a: point(w['a']), b: point(w['b'])),
    ];
    final List<_P> corners;
    if (walls.isEmpty) {
      corners = [for (final c in j['corners'] as List? ?? const []) point(c)];
    } else {
      final (outline, unused) = _outline(walls);
      corners = outline;
      if (unused > 0) {
        warnings.add(
          Bi(
            '$unused mur(s) hors du contour ignoré(s) : ajoutez-les dans le plan.',
            '$unused wall(s) outside the outline ignored: add them in the plan.',
          ),
        );
      }
    }
    if (corners.length < 3) {
      throw planError(
        'too_few_corners',
        'Au moins trois coins sont requis.',
        'At least three corners are required.',
      );
    }
    final heights = [
      if (j['height'] != null) number(j['height']),
      if (j['height'] == null)
        for (final w in maps('walls'))
          if (w['height'] != null) number(w['height']),
    ]..sort();
    final height = heights.isEmpty ? null : heights[heights.length ~/ 2];
    return Capture._(
      provenance: _source(j['source']),
      device: j['device'] as String? ?? '',
      quality:
          TrackingQuality.values.asNameMap()[j['quality']] ??
          TrackingQuality.unknown,
      corners: corners.map(_pt).toList(),
      returnPoint: j['returnPoint'] == null
          ? null
          : _pt(point(j['returnPoint'])),
      height: height == null ? null : _length(height),
      openings: [
        for (final o in maps('openings'))
          ?_opening(
            corners,
            OpeningKind.values.byName(o['kind']! as String),
            point(o['a']),
            point(o['b']),
            number(o['sill']),
            number(o['height']),
            height,
            warnings,
          ),
      ],
      warnings: warnings,
    );
  }

  static Pt _pt(_P p) =>
      Pt(fromDouble(p.x, decimals: 4), fromDouble(p.y, decimals: 4));
  static Quantity _length(double v) =>
      Quantity(fromDouble(v, decimals: 4), Dimension.linear);

  /// Enchaîne les murs en un contour fermé. Un vide trop grand n'est pas
  /// comblé : une surface non vue n'est jamais inventée.
  static (List<_P>, int) _outline(List<({_P a, _P b})> walls) {
    final left = [...walls];
    // Partir du mur le plus long : il appartient presque toujours au contour.
    left.sort((p, q) => _dist(q.a, q.b).compareTo(_dist(p.a, p.b)));
    final path = [left.removeAt(0)];
    var closed = false;
    while (left.isNotEmpty && !closed) {
      final end = path.last.b;
      var best = -1, flip = false;
      var gap = path.length > 2 ? _dist(end, path.first.a) : double.infinity;
      closed = gap <= maxGap;
      for (final (i, w) in left.indexed) {
        for (final f in const [false, true]) {
          final d = _dist(end, f ? w.b : w.a);
          if (d < gap) {
            gap = d;
            best = i;
            flip = f;
            closed = false;
          }
        }
      }
      if (closed) break;
      if (best < 0 || gap > maxGap) throw _incomplete;
      final w = left.removeAt(best);
      path.add(flip ? (a: w.b, b: w.a) : w);
    }
    if (path.length < 3 || _dist(path.last.b, path.first.a) > maxGap) {
      throw _incomplete;
    }
    final n = path.length;
    return (
      [for (var i = 0; i < n; i++) _corner(path[(i + n - 1) % n], path[i])],
      left.length,
    );
  }

  static final _incomplete = planError(
    'incomplete_outline',
    'Contour incomplet : un mur n’a pas été vu. Reprenez le relevé.',
    'Incomplete outline: a wall was not seen. Scan the room again.',
  );

  /// Intersection des deux murs, ou milieu du vide s'ils sont presque alignés.
  static _P _corner(({_P a, _P b}) p, ({_P a, _P b}) q) {
    final ux = p.b.x - p.a.x, uy = p.b.y - p.a.y;
    final vx = q.b.x - q.a.x, vy = q.b.y - q.a.y;
    final cross = ux * vy - uy * vx;
    final mid = (x: (p.b.x + q.a.x) / 2, y: (p.b.y + q.a.y) / 2);
    final sine = cross.abs() / (_dist(p.a, p.b) * _dist(q.a, q.b));
    if (!(sine > 0.17)) return mid; // Environ 10 degrés.
    final t = ((q.a.x - p.a.x) * vy - (q.a.y - p.a.y) * vx) / cross;
    final hit = (x: p.a.x + ux * t, y: p.a.y + uy * t);
    return _dist(hit, mid) <= maxGap ? hit : mid;
  }

  static SurveyOpening? _opening(
    List<_P> corners,
    OpeningKind kind,
    _P a,
    _P b,
    double sill,
    double height,
    double? ceiling,
    List<Bi> warnings,
  ) {
    final mid = (x: (a.x + b.x) / 2, y: (a.y + b.y) / 2);
    var side = -1, best = 0.3, s0 = 0.0, s1 = 0.0;
    for (var i = 0; i < corners.length; i++) {
      final p = corners[i], q = corners[(i + 1) % corners.length];
      final len = _dist(p, q);
      if (len == 0) continue;
      final ux = (q.x - p.x) / len, uy = (q.y - p.y) / len;
      double along(_P r) => (r.x - p.x) * ux + (r.y - p.y) * uy;
      final away = ((mid.x - p.x) * uy - (mid.y - p.y) * ux).abs();
      final m = along(mid);
      if (away >= best || m < 0 || m > len) continue;
      // Perpendiculaire au côté : l'ouverture appartient à un autre mur.
      if ((along(a) - along(b)).abs() < _dist(a, b) * 0.7) continue;
      best = away;
      side = i;
      s0 = math.max(0, math.min(along(a), along(b)));
      s1 = math.min(len, math.max(along(a), along(b)));
    }
    final base = kind == OpeningKind.window ? math.max(0.0, sill) : 0.0;
    var top = kind == OpeningKind.window ? sill + height : height;
    if (ceiling != null) top = math.min(top, ceiling);
    if (side < 0 || s1 - s0 < 0.05 || top - base < 0.05) {
      warnings.add(
        const Bi(
          'Une ouverture n’a pu être placée sur aucun mur : ajoutez-la dans le plan.',
          'An opening could not be placed on any wall: add it in the plan.',
        ),
      );
      return null;
    }
    final offset = _length(s0);
    return SurveyOpening(
      side: side,
      kind: kind,
      offset: offset,
      // Arrondi vers le bas : l'ouverture ne dépasse jamais le côté.
      width: _length(((s1 - s0) * 10000 - 1).floorToDouble() / 10000),
      height: _length(top - base),
      sill: _length(base),
    );
  }

  /// Relevé exploitable par le reste du moteur. [height] est la hauteur
  /// retenue par l'utilisateur. [reference] recale l'échelle sur la longueur
  /// réelle d'un côté; les longueurs brutes restent dans les mesures.
  Survey toSurvey({
    required String id,
    required DateTime takenAt,
    required Quantity height,
    (int, Quantity)? reference,
  }) {
    final raw = Survey(
      id: id,
      startedAt: takenAt,
      device: device,
      provenance: provenance,
      corners: corners,
      returnPoint: returnPoint,
      height: height,
      openings: openings,
      quality: quality,
    );
    final measured = Survey(
      id: id,
      startedAt: takenAt,
      device: device,
      provenance: provenance,
      corners: corners,
      returnPoint: returnPoint,
      height: height,
      openings: openings,
      quality: quality,
      measurements: [
        for (var i = 0; i < corners.length; i++)
          Measurement(
            id: '$id-${i + 1}',
            raw: raw.sideLength(i),
            corrected: reference?.$1 == i ? reference!.$2 : null,
            provenance: provenance,
            takenAt: takenAt,
            device: device,
            quality: quality,
          ),
      ],
    );
    if (reference == null) return measured;
    final (side, real) = reference;
    return measured
        .calibrate(reference: real, measured: raw.sideLength(side))
        .withHeight(height);
  }
}
