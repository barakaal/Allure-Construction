import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

/// Qualité du suivi telle que rapportée par la plateforme, jamais convertie
/// en pourcentage de confiance.
enum TrackingQuality { unknown, limited, normal }

enum MeasurementStatus { draft, confirmed }

/// Mesure isolée. La valeur brute n'est jamais écrasée par une correction.
@immutable
class Measurement {
  const Measurement({
    required this.id,
    required this.raw,
    required this.provenance,
    required this.takenAt,
    required this.device,
    this.corrected,
    this.quality = TrackingQuality.unknown,
    this.uncertainty,
    this.status = MeasurementStatus.draft,
  });
  final String id, device;
  final Quantity raw;
  final Quantity? corrected;
  final Provenance provenance;

  /// Instant UTC fourni par l'appelant (le moteur ne lit pas l'horloge).
  final DateTime takenAt;
  final TrackingQuality quality;

  /// Seulement si elle provient d'essais documentés; null sinon.
  final Quantity? uncertainty;
  final MeasurementStatus status;

  Quantity get value => corrected ?? raw;

  /// Corrige et confirme : la confirmation est toujours un geste explicite.
  Measurement confirm({Quantity? corrected}) => Measurement(
    id: id,
    raw: raw,
    provenance: provenance,
    takenAt: takenAt,
    device: device,
    corrected: corrected ?? this.corrected,
    quality: quality,
    uncertainty: uncertainty,
    status: MeasurementStatus.confirmed,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'raw': raw.toJson(),
    if (corrected != null) 'corrected': corrected!.toJson(),
    'provenance': provenance.name,
    'takenAt': takenAt.toUtc().toIso8601String(),
    'device': device,
    'quality': quality.name,
    if (uncertainty != null) 'uncertainty': uncertainty!.toJson(),
    'status': status.name,
  };

  static Measurement fromJson(Map<String, Object?> j) {
    Quantity? q(String k) => j[k] == null
        ? null
        : Quantity.fromJson((j[k]! as Map).cast<String, Object?>());
    return Measurement(
      id: j['id']! as String,
      raw: q('raw')!,
      corrected: q('corrected'),
      provenance: Provenance.values.byName(j['provenance']! as String),
      takenAt: DateTime.parse(j['takenAt']! as String),
      device: j['device']! as String,
      quality: TrackingQuality.values.byName(j['quality']! as String),
      uncertainty: q('uncertainty'),
      status: MeasurementStatus.values.byName(j['status']! as String),
    );
  }
}

/// Ouverture relevée sur le côté [side] (du coin side au coin side + 1).
@immutable
class SurveyOpening {
  const SurveyOpening({
    required this.side,
    required this.kind,
    required this.offset,
    required this.width,
    required this.height,
    required this.sill,
  });
  final int side;
  final OpeningKind kind;
  final Quantity offset, width, height, sill;

  Map<String, Object?> toJson() => {
    'side': side,
    'kind': kind.name,
    'offset': offset.toJson(),
    'width': width.toJson(),
    'height': height.toJson(),
    'sill': sill.toJson(),
  };
  static SurveyOpening fromJson(Map<String, Object?> j) {
    Quantity q(String k) =>
        Quantity.fromJson((j[k]! as Map).cast<String, Object?>());
    return SurveyOpening(
      side: j['side']! as int,
      kind: OpeningKind.values.byName(j['kind']! as String),
      offset: q('offset'),
      width: q('width'),
      height: q('height'),
      sill: q('sill'),
    );
  }
}

/// Relevé d'une pièce : coins intérieurs successifs, au sol, en mètres.
@immutable
class Survey {
  const Survey({
    required this.id,
    required this.startedAt,
    required this.device,
    required this.provenance,
    required this.corners,
    required this.height,
    this.returnPoint,
    this.openings = const [],
    this.measurements = const [],
    this.quality = TrackingQuality.unknown,
    this.scale,
  });

  /// Relevé manuel au ruban : longueurs successives et virages à gauche en
  /// degrés à la fin de chaque côté (90 = angle droit intérieur).
  factory Survey.traverse({
    required String id,
    required DateTime startedAt,
    required String device,
    required List<(Quantity, Rational)> sides,
    required Quantity height,
    List<SurveyOpening> openings = const [],
    Provenance provenance = Provenance.manual,
  }) {
    var p = Pt.of(0, 0);
    var dir = Pt.of(1, 0);
    final corners = <Pt>[];
    for (final (length, turn) in sides) {
      if (length.dimension != Dimension.linear || length.si.signum <= 0) {
        throw planError(
          'invalid_dimension',
          'Chaque côté doit être positif.',
          'Each side must be positive.',
        );
      }
      corners.add(p);
      p = p + dir * length.si;
      dir = _turn(dir, turn);
    }
    return Survey(
      id: id,
      startedAt: startedAt,
      device: device,
      provenance: provenance,
      corners: corners,
      returnPoint: p,
      height: height,
      openings: openings,
    );
  }

  static Pt _turn(Pt d, Rational degrees) {
    if (degrees == rat(90)) return d.left;
    if (degrees == rat(-90)) return -d.left;
    if (degrees == Rational.zero) return d;
    final a = degrees.toDouble() * math.pi / 180;
    final c = fromDouble(math.cos(a), decimals: 9);
    final s = fromDouble(math.sin(a), decimals: 9);
    return Pt(d.x * c - d.y * s, d.x * s + d.y * c);
  }

  final String id, device;
  final DateTime startedAt;
  final Provenance provenance;
  final List<Pt> corners;

  /// Premier coin mesuré une seconde fois en fin de parcours.
  final Pt? returnPoint;
  final Quantity height;
  final List<SurveyOpening> openings;
  final List<Measurement> measurements;
  final TrackingQuality quality;

  /// Facteur de calibration déjà appliqué, s'il y en a un.
  final Rational? scale;

  Survey _with({
    List<Pt>? corners,
    Pt? Function()? returnPoint,
    Quantity? height,
    List<SurveyOpening>? openings,
    Rational? scale,
  }) => Survey(
    id: id,
    startedAt: startedAt,
    device: device,
    provenance: provenance,
    corners: corners ?? this.corners,
    returnPoint: returnPoint == null ? this.returnPoint : returnPoint(),
    height: height ?? this.height,
    openings: openings ?? this.openings,
    measurements: measurements,
    quality: quality,
    scale: scale ?? this.scale,
  );

  Survey withHeight(Quantity height) => _with(height: height);

  /// Écart entre le premier coin et son second relevé; null si non mesuré.
  Quantity? get closureError => returnPoint == null || corners.isEmpty
      ? null
      : Quantity((returnPoint! - corners.first).norm, Dimension.linear);

  Quantity sideLength(int i) => Quantity(
    (corners[(i + 1) % corners.length] - corners[i]).norm,
    Dimension.linear,
  );

  /// Répartit l'erreur de fermeture au prorata de la distance parcourue.
  /// Proposition à accepter : le relevé d'origine reste inchangé.
  Survey distributeClosure() {
    final back = returnPoint;
    if (back == null || corners.length < 3) return this;
    final error = back - corners.first;
    final path = [...corners, back];
    final run = <Rational>[Rational.zero];
    for (var i = 1; i < path.length; i++) {
      run.add(run.last + (path[i] - path[i - 1]).norm);
    }
    return _with(
      corners: [
        for (var i = 0; i < corners.length; i++)
          corners[i] - error * (run[i] / run.last),
      ],
      returnPoint: () => null,
    );
  }

  /// Met à l'échelle à partir d'une distance de référence mesurée à part.
  Survey calibrate({required Quantity reference, required Quantity measured}) {
    if (reference.si.signum <= 0 || measured.si.signum <= 0) {
      throw planError(
        'invalid_dimension',
        'La référence doit être positive.',
        'The reference must be positive.',
      );
    }
    final k = (reference / measured).si;
    return _with(
      corners: [for (final c in corners) c * k],
      returnPoint: () => returnPoint == null ? null : returnPoint! * k,
      height: height.scale(k),
      openings: [
        for (final o in openings)
          SurveyOpening(
            side: o.side,
            kind: o.kind,
            offset: o.offset.scale(k),
            width: o.width.scale(k),
            height: o.height.scale(k),
            sill: o.sill.scale(k),
          ),
      ],
      scale: (scale ?? Rational.one) * k,
    );
  }

  /// Même relevé, coins dans le sens antihoraire.
  Survey get counterClockwise {
    if (signedArea(corners).signum >= 0) return this;
    final n = corners.length;
    // Le nouveau coin i est l'ancien (n - i) % n; le côté i, l'ancien n-1-i.
    return _with(
      corners: [for (var i = 0; i < n; i++) corners[(n - i) % n]],
      returnPoint: () => null,
      openings: [
        for (final o in openings)
          SurveyOpening(
            side: n - 1 - o.side,
            kind: o.kind,
            offset: sideLength(o.side) - o.offset - o.width,
            width: o.width,
            height: o.height,
            sill: o.sill,
          ),
      ],
    );
  }

  /// Problèmes à montrer avant toute utilisation. Aucun n'est corrigé en
  /// silence.
  List<SurveyIssue> issues({required Quantity closureTolerance}) {
    final e = closureError;
    return [
      if (corners.length < 3)
        const SurveyIssue(
          'too_few_corners',
          true,
          Bi(
            'Au moins trois coins sont requis.',
            'At least three corners are required.',
          ),
        )
      else if (!isSimplePolygon(corners))
        const SurveyIssue(
          'crossing',
          true,
          Bi(
            'Le contour se croise : reprenez les coins.',
            'The outline crosses itself: retake the corners.',
          ),
        ),
      if (height.si.signum <= 0)
        const SurveyIssue(
          'missing_height',
          true,
          Bi('La hauteur est manquante.', 'The height is missing.'),
        ),
      if (e == null)
        const SurveyIssue(
          'closure_unknown',
          false,
          Bi(
            'Fermeture non vérifiée : mesurez de nouveau le premier coin.',
            'Closure not checked: measure the first corner again.',
          ),
        )
      else if (e > closureTolerance)
        const SurveyIssue(
          'closure_error',
          false,
          Bi(
            'L’erreur de fermeture dépasse la tolérance choisie.',
            'The closure error exceeds the chosen tolerance.',
          ),
        ),
      if (quality == TrackingQuality.limited)
        const SurveyIssue(
          'limited_tracking',
          false,
          Bi(
            'Suivi spatial limité pendant le relevé : vérifiez les cotes au ruban.',
            'Limited spatial tracking during the survey: check dimensions with a tape.',
          ),
        ),
      if (provenance == Provenance.fixture)
        const SurveyIssue(
          'fixture',
          false,
          Bi(
            'Données de démonstration simulées, sans aucune mesure réelle.',
            'Simulated demonstration data, not a real measurement.',
          ),
        ),
    ];
  }

  static const schema = 'allure.survey';
  static const schemaVersion = 1;

  Map<String, Object?> toJson() => {
    'schema': schema,
    'version': schemaVersion,
    'id': id,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'device': device,
    'provenance': provenance.name,
    'corners': [for (final c in corners) c.toJson()],
    if (returnPoint != null) 'returnPoint': returnPoint!.toJson(),
    'height': height.toJson(),
    'openings': [for (final o in openings) o.toJson()],
    'measurements': [for (final m in measurements) m.toJson()],
    'quality': quality.name,
    if (scale != null) 'scale': encodeRational(scale!),
  };

  static Survey fromJson(Map<String, Object?> j) {
    if (j['schema'] != schema || j['version'] != schemaVersion) {
      throw const FormatException('Relevé non pris en charge');
    }
    Iterable<Map<String, Object?>> items(String k) =>
        (j[k]! as List).map((e) => (e as Map).cast<String, Object?>());
    return Survey(
      id: j['id']! as String,
      startedAt: DateTime.parse(j['startedAt']! as String),
      device: j['device']! as String,
      provenance: Provenance.values.byName(j['provenance']! as String),
      corners: items('corners').map(Pt.fromJson).toList(),
      returnPoint: j['returnPoint'] == null
          ? null
          : Pt.fromJson((j['returnPoint']! as Map).cast()),
      height: Quantity.fromJson((j['height']! as Map).cast()),
      openings: items('openings').map(SurveyOpening.fromJson).toList(),
      measurements: items('measurements').map(Measurement.fromJson).toList(),
      quality: TrackingQuality.values.byName(j['quality']! as String),
      scale: j['scale'] == null ? null : decodeRational(j['scale']! as String),
    );
  }

  /// Crée une pièce **brouillon** à partir du relevé.
  Plan addTo(
    Plan plan, {
    required String name,
    required Quantity thickness,
    Pt? at,
  }) {
    final s = counterClockwise;
    final shift = at ?? Pt.of(0, 0);
    final points = [for (final c in s.corners) c + shift];
    var next = plan.addInteriorPolygon(
      name: name,
      interior: points,
      height: height,
      thickness: thickness,
      status: RoomStatus.draft,
      provenance: provenance,
    );
    final room = next.rooms.keys.last;
    for (final o in s.openings) {
      next = _place(next, room, points, o);
    }
    return next;
  }
}

@immutable
class SurveyIssue {
  const SurveyIssue(this.code, this.blocking, this.message);
  final String code;
  final bool blocking;
  final Bi message;
}

/// Pose une ouverture relevée entre deux coins intérieurs de [points].
Plan _place(
  Plan plan,
  String roomId,
  List<Pt> points,
  SurveyOpening o, {
  String? replace,
}) {
  final a = points[o.side], b = points[(o.side + 1) % points.length];
  final dir = (b - a).unit;
  final p = a + dir * o.offset.si, q = p + dir * o.width.si;
  for (final f in plan.interior(plan.rooms[roomId]!).faces) {
    final w = plan.walls[f.wallId]!, s = plan.start(w);
    final u = (plan.end(w) - s).unit;
    if (u.cross(dir).abs() > rat('1/1000')) continue;
    // Même face : le point est à moins d'un millimètre de la ligne.
    if ((p - f.from).cross(u).abs() > rat('1/1000')) continue;
    final x = (p - s).dot(u), y = (q - s).dot(u);
    final lo = roundTo(minR(x, y), 6);
    if (lo < f.s0 || lo + o.width.si > f.s1) continue;
    if (replace != null) {
      return plan.updateOpening(
        plan.openings[replace]!.copyWith(
          wallId: w.id,
          offset: lo,
          width: o.width.si,
          height: o.height.si,
          sill: o.sill.si,
          kind: o.kind,
        ),
      );
    }
    return plan.addOpening(
      wallId: w.id,
      kind: o.kind,
      offset: Quantity(lo, Dimension.linear),
      width: o.width,
      height: o.height,
      sill: o.sill,
    );
  }
  throw planError(
    'opening_outside_wall',
    'Une ouverture relevée ne tient sur aucun mur.',
    'A surveyed opening does not fit on any wall.',
  );
}

// ------------------------------------------------------------------ Recalage

/// Déplacement rigide (rotation puis translation), sans mise à l'échelle.
@immutable
class RigidTransform {
  const RigidTransform(this.cos, this.sin, this.dx, this.dy, this.residuals);
  final double cos, sin, dx, dy;

  /// Écart restant à chaque point homologue, en mètres.
  final List<double> residuals;

  double get maxResidual => residuals.fold(0, math.max);

  /// Résultat arrondi au centième de millimètre.
  Pt apply(Pt p) {
    final x = p.x.toDouble(), y = p.y.toDouble();
    return Pt(
      fromDouble(cos * x - sin * y + dx, decimals: 5),
      fromDouble(sin * x + cos * y + dy, decimals: 5),
    );
  }
}

/// Aligne [source] sur [target] par moindres carrés (points homologues).
RigidTransform alignPoints(List<Pt> source, List<Pt> target) {
  if (source.length != target.length || source.length < 2) {
    throw planError(
      'not_enough_points',
      'Au moins deux paires de points homologues sont requises.',
      'At least two pairs of matching points are required.',
    );
  }
  final n = source.length;
  double mean(List<Pt> l, Rational Function(Pt) f) =>
      l.fold(0.0, (s, p) => s + f(p).toDouble()) / n;
  final sx = mean(source, (p) => p.x), sy = mean(source, (p) => p.y);
  final tx = mean(target, (p) => p.x), ty = mean(target, (p) => p.y);
  var dot = 0.0, cross = 0.0;
  for (var i = 0; i < n; i++) {
    final ax = source[i].x.toDouble() - sx, ay = source[i].y.toDouble() - sy;
    final bx = target[i].x.toDouble() - tx, by = target[i].y.toDouble() - ty;
    dot += ax * bx + ay * by;
    cross += ax * by - ay * bx;
  }
  final h = math.sqrt(dot * dot + cross * cross);
  if (h < 1e-12) {
    throw planError(
      'degenerate_alignment',
      'Points confondus : alignement impossible.',
      'Coincident points: cannot align.',
    );
  }
  final c = dot / h, s = cross / h;
  final dx = tx - (c * sx - s * sy), dy = ty - (s * sx + c * sy);
  return RigidTransform(c, s, dx, dy, [
    for (var i = 0; i < n; i++)
      () {
        final x = source[i].x.toDouble(), y = source[i].y.toDouble();
        final ex = c * x - s * y + dx - target[i].x.toDouble();
        final ey = s * x + c * y + dy - target[i].y.toDouble();
        return math.sqrt(ex * ex + ey * ey);
      }(),
  ]);
}

// ------------------------------------------------------------ Modifications

enum ChangeKind {
  moveSide,
  moveCorner,
  ceilingHeight,
  addOpening,
  updateOpening,
}

enum ChangeDecision { pending, accepted, rejected }

/// Différence proposée entre un plan et un relevé. Rien n'est appliqué sans
/// une décision explicite.
@immutable
class ProposedChange {
  const ProposedChange({
    required this.id,
    required this.kind,
    required this.targetId,
    required this.label,
    required this.affectedRooms,
    required this.apply,
    this.before,
    this.after,
    this.conflict,
    this.decision = ChangeDecision.pending,
  });
  final String id, targetId;
  final ChangeKind kind;
  final Bi label;
  final Quantity? before, after;

  /// Noms des pièces touchées, y compris les voisines.
  final List<String> affectedRooms;

  /// Raison pour laquelle la modification échouerait appliquée seule.
  final EngineException? conflict;
  final ChangeDecision decision;
  final Plan Function(Plan) apply;

  ProposedChange decide(ChangeDecision d) => ProposedChange(
    id: id,
    kind: kind,
    targetId: targetId,
    label: label,
    affectedRooms: affectedRooms,
    apply: apply,
    before: before,
    after: after,
    conflict: conflict,
    decision: d,
  );
}

/// Coins finis d'une pièce, sans les points intermédiaires alignés.
List<Pt> roomCorners(Plan plan, String roomId) {
  final p = plan.interior(plan.rooms[roomId]!).points;
  return [
    for (var i = 0; i < p.length; i++)
      if (orient(
            p[(i + p.length - 1) % p.length],
            p[i],
            p[(i + 1) % p.length],
          ) !=
          Rational.zero)
        p[i],
  ];
}

/// Compare un relevé à une pièce existante.
///
/// [firstCorner] : coin du plan correspondant au premier coin du relevé remis
/// dans le sens antihoraire. [anchorSide] : côté du plan supposé inchangé, sur
/// lequel le relevé est calé; sans lui, l'écart est réparti sur tous les coins.
/// Les écarts sous [tolerance] sont ignorés.
List<ProposedChange> compareSurvey(
  Plan plan,
  String roomId,
  Survey survey, {
  required Quantity tolerance,
  int firstCorner = 0,
  int? anchorSide,
}) {
  final room =
      plan.rooms[roomId] ??
      (throw planError(
        'unknown_room',
        'Pièce introuvable.',
        'Room not found.',
      ));
  final s = survey.counterClockwise;
  final target = roomCorners(plan, roomId);
  final n = target.length;
  if (s.corners.length != n) {
    throw planError(
      'corner_count_mismatch',
      'Le relevé a ${s.corners.length} coins et le plan $n : ajustez l’un des deux avant de comparer.',
      'The survey has ${s.corners.length} corners and the plan $n: adjust one before comparing.',
    );
  }
  // ordered[k] correspond au coin k du plan.
  final ordered = [
    for (var k = 0; k < n; k++) s.corners[(k - firstCorner) % n],
  ];
  final RigidTransform t;
  if (anchorSide == null) {
    t = alignPoints(ordered, target);
  } else {
    // Même premier coin et même direction de côté.
    final k = anchorSide, m = (k + 1) % n;
    final reach = (target[m] - target[k]).norm / (ordered[m] - ordered[k]).norm;
    final aligned =
        target[k] + (target[m] - target[k]) * (Rational.one / reach);
    t = alignPoints([ordered[k], ordered[m]], [target[k], aligned]);
  }
  final moved = ordered.map(t.apply).toList();

  final changes = <ProposedChange>[];
  List<String> names(Iterable<String> wallIds) => {
    for (final w in wallIds)
      for (final r in plan.roomsOf(w)) r.name,
  }.toList();
  void propose(
    ChangeKind kind,
    String target,
    Bi label,
    List<String> rooms,
    Plan Function(Plan) apply, {
    Quantity? before,
    Quantity? after,
  }) {
    EngineException? conflict;
    try {
      apply(plan);
    } on EngineException catch (e) {
      conflict = e;
    }
    changes.add(
      ProposedChange(
        id: 'c${changes.length + 1}',
        kind: kind,
        targetId: target,
        label: label,
        before: before,
        after: after,
        affectedRooms: rooms,
        conflict: conflict,
        apply: apply,
      ),
    );
  }

  final faces = plan.interior(room).faces;
  final corners = <int>{};
  for (var k = 0; k < n; k++) {
    final a = target[k], b = target[(k + 1) % n];
    final outward = -(b - a).unit.left;
    final d0 = (moved[k] - a).dot(outward);
    final d1 = (moved[(k + 1) % n] - b).dot(outward);
    if (d0.abs() <= tolerance.si && d1.abs() <= tolerance.si) continue;
    if ((d0 - d1).abs() > tolerance.si) {
      corners.addAll([k, (k + 1) % n]);
      continue;
    }
    final shift = roundTo((d0 + d1) / rat(2), 4);
    final wallId = faces
        .firstWhere((f) => onSegment(f.from, a, b) && onSegment(f.to, a, b))
        .wallId;
    propose(
      ChangeKind.moveSide,
      wallId,
      Bi(
        'Déplacer le côté ${k + 1} vers ${shift.signum > 0 ? 'l’extérieur' : 'l’intérieur'}',
        'Move side ${k + 1} ${shift.signum > 0 ? 'outward' : 'inward'}',
      ),
      names([wallId]),
      (p) => p.moveWall(wallId, outward * shift),
      after: Quantity(shift.abs(), Dimension.linear),
    );
  }
  for (final k in corners.toList()..sort()) {
    final delta = moved[k] - target[k];
    if (delta.norm <= tolerance.si) continue;
    final node = _nodeNear(plan, room, target[k]);
    propose(
      ChangeKind.moveCorner,
      node,
      Bi('Déplacer le coin ${k + 1}', 'Move corner ${k + 1}'),
      names([
        for (final w in plan.walls.values)
          if (w.a == node || w.b == node) w.id,
      ]),
      (p) => p.moveNode(node, p.nodes[node]! + delta),
      after: Quantity(delta.norm, Dimension.linear),
    );
  }
  final h = Quantity(room.ceilingHeight, Dimension.linear);
  if ((survey.height.si - h.si).abs() > tolerance.si) {
    propose(
      ChangeKind.ceilingHeight,
      roomId,
      const Bi('Modifier la hauteur du plafond', 'Change ceiling height'),
      [room.name],
      (p) => p.updateRoom(roomId, ceilingHeight: survey.height),
      before: h,
      after: survey.height,
    );
  }
  for (final o in s.openings) {
    final side = (o.side + firstCorner) % n;
    final a = target[side], b = target[(side + 1) % n], u = (b - a).unit;
    Opening? match;
    for (final f in faces) {
      if (!onSegment(f.from, a, b) || !onSegment(f.to, a, b)) continue;
      final w = plan.walls[f.wallId]!, base = plan.start(w);
      final wu = (plan.end(w) - base).unit;
      for (final e in plan.openingsOf(w.id)) {
        final x = (base + wu * e.offset - a).dot(u);
        final y = (base + wu * e.end - a).dot(u);
        if (minR(x, y) < (o.offset + o.width).si && maxR(x, y) > o.offset.si) {
          match = e;
        }
      }
    }
    final found = SurveyOpening(
      side: side,
      kind: o.kind,
      offset: o.offset,
      width: o.width,
      height: o.height,
      sill: o.sill,
    );
    final existing = match;
    if (existing == null) {
      propose(
        ChangeKind.addOpening,
        roomId,
        Bi(
          'Ajouter une ouverture au côté ${side + 1}',
          'Add an opening on side ${side + 1}',
        ),
        [room.name],
        (p) => _place(p, roomId, roomCorners(p, roomId), found),
        after: o.width,
      );
    } else if ((existing.width - o.width.si).abs() > tolerance.si ||
        (existing.height - o.height.si).abs() > tolerance.si ||
        (existing.sill - o.sill.si).abs() > tolerance.si) {
      propose(
        ChangeKind.updateOpening,
        existing.id,
        Bi(
          'Redimensionner une ouverture du côté ${side + 1}',
          'Resize an opening on side ${side + 1}',
        ),
        names([existing.wallId]),
        (p) => _place(
          p,
          roomId,
          roomCorners(p, roomId),
          found,
          replace: existing.id,
        ),
        before: Quantity(existing.width, Dimension.linear),
        after: o.width,
      );
    }
  }
  return changes;
}

String _nodeNear(Plan plan, Room room, Pt corner) =>
    (room.nodeIds.toList()..sort(
          (a, b) => (plan.nodes[a]! - corner).norm2.compareTo(
            (plan.nodes[b]! - corner).norm2,
          ),
        ))
        .first;

/// Applique uniquement les modifications acceptées, dans l'ordre. Tout échoue
/// ensemble : le plan d'origine n'est jamais modifié.
Plan applyChanges(Plan plan, Iterable<ProposedChange> changes) => changes
    .where((c) => c.decision == ChangeDecision.accepted)
    .fold(plan, (p, c) => c.apply(p));
