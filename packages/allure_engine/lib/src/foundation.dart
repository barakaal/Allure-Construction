import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'framing.dart';
import 'geometry.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'text.dart';

final Rational _pi = rat('3.14159265358979');
final Rational _zero = Rational.zero, _two = rat(2);

/// Surface et tour du bâtiment, repoussés d'une distance quelconque sans
/// redessiner le contour : exact tant que deux parois ne se rejoignent pas.
@immutable
class OutlineMeasure {
  factory OutlineMeasure(List<List<Pt>> loops) {
    var area = _zero, around = _zero, corners = _zero;
    for (final l in loops) {
      area += signedArea(l);
      around += perimeterOf(l);
      for (var i = 0; i < l.length; i++) {
        final u = (l[i] - l[(i + l.length - 1) % l.length]).unit;
        final v = (l[(i + 1) % l.length] - l[i]).unit;
        // Tangente du demi-angle : ce qu'ajoute un coin à angle vif.
        corners += u.cross(v) / (Rational.one + u.dot(v));
      }
    }
    return OutlineMeasure._(area, around, corners);
  }
  const OutlineMeasure._(this._area, this._around, this._corners);
  final Rational _area, _around, _corners;

  Rational around([Rational? d]) =>
      maxR(_zero, _around + (d ?? _zero) * _corners * _two);
  Rational area([Rational? d]) {
    final k = d ?? _zero;
    // Vers l'intérieur, tout finit par se rejoindre.
    if (k.signum < 0 && around(k).signum <= 0) return _zero;
    return maxR(_zero, _area + _around * k + _corners * k * k);
  }

  /// Bande comprise entre deux décalages.
  Rational ring(Rational outer, Rational inner) => area(outer) - area(inner);
}

/// Volume entre deux hauteurs quand la surface varie au plus au carré : la
/// formule de Simpson est alors exacte.
Rational _between(Rational height, Rational Function(Rational) area) =>
    height.signum <= 0
    ? _zero
    : height *
          (area(_zero) + rat(4) * area(height / _two) + area(height)) /
          rat(6);

typedef FoundationPart = ({
  MemberKind kind,
  List<List<V3>> faces,
  double? length,
});

/// Fondation du niveau le plus bas. Hauteurs depuis son plancher fini.
class FoundationModel {
  FoundationModel._(this.plan, this.spec, this.type, this.toZero)
    : loops = outlines(plan) {
    measure = OutlineMeasure(loops);
    final s = spec;
    grade = toZero - s.exposed;
    if (type == FoundationType.full) {
      footTop = -s.slab - (s.foam ?? _zero);
      bottom = footTop - s.footingHeight;
      wallTop = plan.ceiling;
    } else {
      bottom = grade - s.depth;
      wallTop = type.onGround ? _zero : -s.floor;
      footTop = switch (type) {
        FoundationType.slab => minR(-s.slab, bottom + s.footingHeight),
        FoundationType.screws => bottom,
        _ => bottom + s.footingHeight,
      };
    }
  }

  final Plan plan;
  final FoundationSpec spec;
  final FoundationType type;

  /// Du plancher de ce niveau à celui du rez-de-chaussée.
  final Rational toZero;
  final List<List<Pt>> loops;
  late final OutlineMeasure measure;

  /// Terrain fini, dessous et dessus de la semelle, haut du mur ou du pilier.
  late final Rational grade, bottom, footTop, wallTop;

  /// Profondeur du dessous de la semelle sous le terrain.
  Rational get depth => grade - bottom;
  Rational get wallHeight => maxR(_zero, wallTop - footTop);

  /// Débord de la semelle de chaque côté du mur.
  Rational get _toe => maxR(_zero, (spec.footingWidth - spec.wall) / _two);

  /// Dessous de la dalle, puis du lit de pose.
  Rational get _bed => -spec.slab - (spec.foam ?? _zero) - spec.gravel;

  Rational get _openings {
    var s = _zero;
    if (type != FoundationType.full) return s;
    for (final w in plan.walls.values) {
      if (plan.roomsOf(w.id).length != 1) continue;
      for (final o in plan.openingsOf(w.id)) {
        s += o.area;
      }
    }
    return s;
  }

  // ---------------------------------------------------------------- Béton

  Rational get footingVolume => switch (type) {
    FoundationType.slab =>
      measure.ring(_zero, -spec.footingWidth) *
          maxR(_zero, -spec.slab - bottom),
    FoundationType.piers =>
      rat(posts.length) *
          spec.footingWidth *
          spec.footingWidth *
          spec.footingHeight,
    FoundationType.screws => _zero,
    _ => measure.ring(_toe, -spec.wall - _toe) * spec.footingHeight,
  };

  Rational get _shaft => _pi * spec.wall * spec.wall / rat(4);

  Rational get wallVolume => switch (type) {
    FoundationType.slab || FoundationType.screws => _zero,
    FoundationType.piers => rat(posts.length) * _shaft * wallHeight,
    _ => maxR(
      _zero,
      measure.ring(_zero, -spec.wall) * wallHeight - _openings * spec.wall,
    ),
  };

  Rational get slabArea => switch (type) {
    FoundationType.full || FoundationType.frostWall => measure.area(-spec.wall),
    FoundationType.slab => measure.area(),
    _ => _zero,
  };
  Rational get slabVolume => slabArea * spec.slab;
  Rational get concrete => footingVolume + wallVolume + slabVolume;

  // ------------------------------------------- Coffrage, sol et isolation

  Rational get footingForms => switch (type) {
    FoundationType.slab => measure.around() * maxR(_zero, -bottom),
    FoundationType.piers =>
      rat(posts.length * 4) * spec.footingWidth * spec.footingHeight,
    FoundationType.screws => _zero,
    _ =>
      (measure.around(_toe) + measure.around(-spec.wall - _toe)) *
          spec.footingHeight,
  };

  /// Deux faces de coffrage; une seule mesure pour les coffrages isolants.
  Rational get wallForms => !type.walls
      ? _zero
      : spec.icf
      ? maxR(_zero, measure.around() * wallHeight - _openings)
      : (measure.around() + measure.around(-spec.wall)) * wallHeight;

  Rational get tubes =>
      type == FoundationType.piers ? rat(posts.length) * wallHeight : _zero;

  Rational get _underground =>
      maxR(_zero, minR(grade, wallTop) - footTop) * measure.around();
  bool get _damp => type == FoundationType.full || type == FoundationType.crawl;
  Rational get coating => _damp ? _underground : _zero;
  Rational get drain => _damp && spec.drain ? measure.around(_toe) : _zero;

  /// Feuille sous la dalle, ou sur le sol du vide sanitaire.
  Rational get sheet =>
      type == FoundationType.crawl ? measure.area(-spec.wall) : slabArea;

  Rational get gravelVolume => switch (type) {
    FoundationType.slab => measure.area(-spec.footingWidth) * spec.gravel,
    FoundationType.piers || FoundationType.screws => _zero,
    _ => measure.area(-spec.wall) * spec.gravel,
  };

  Rational get wallFoam =>
      spec.foam == null || spec.icf || !type.walls ? _zero : _underground;
  Rational get slabFoam => spec.foam == null
      ? _zero
      : type == FoundationType.slab
      ? measure.area(-spec.footingWidth)
      : slabArea;
  Rational get wingFoam =>
      spec.wing == null || type.posts ? _zero : measure.ring(spec.wing!, _zero);

  // ------------------------------------------------------------ Excavation

  Rational get _dig => maxR(_zero, grade - bottom);

  /// Terre sortie de la fouille, en place, avant foisonnement.
  Rational get excavation => switch (type) {
    FoundationType.full || FoundationType.crawl => _pit,
    FoundationType.frostWall => _trench + _strip * measure.area(-spec.wall),
    FoundationType.slab =>
      measure.area(spec.clearance) * _strip +
          measure.ring(_zero, -spec.footingWidth) *
              maxR(_zero, minR(grade, _bed) - bottom),
    FoundationType.piers =>
      rat(posts.length) *
          _between(_dig, (z) {
            final side =
                spec.footingWidth +
                (spec.clearance + z * spec.sideSlope) * _two;
            return side * side;
          }),
    FoundationType.screws => _zero,
  };

  /// Décapage sous une dalle sur sol.
  Rational get _strip => maxR(_zero, grade - _bed);
  Rational get _pit => _between(
    _dig,
    (z) => measure.area(_toe + spec.clearance + z * spec.sideSlope),
  );
  Rational get _trench {
    Rational inner(Rational z) =>
        -spec.wall - _toe - spec.clearance - z * spec.sideSlope;
    // Les parois intérieures se rejoignent : autant tout ouvrir.
    if (measure.area(inner(_dig)).signum <= 0) return _pit;
    return _between(
      _dig,
      (z) => measure.ring(_toe + spec.clearance + z * spec.sideSlope, inner(z)),
    );
  }

  /// Terre ou remblai remis en place autour et sous la dalle.
  Rational get backfill {
    final down = maxR(_zero, minR(grade, wallTop) - footTop);
    final raise = maxR(_zero, _bed - grade);
    return maxR(_zero, switch (type) {
      FoundationType.full || FoundationType.crawl =>
        excavation -
            measure.area(_toe) * minR(spec.footingHeight, _dig) -
            measure.area() * maxR(_zero, grade - footTop),
      FoundationType.frostWall =>
        excavation -
            footingVolume -
            measure.ring(_zero, -spec.wall) * down -
            measure.area(-spec.wall) * _strip +
            measure.area(-spec.wall) * raise,
      FoundationType.slab =>
        measure.ring(spec.clearance, _zero) * _strip + measure.area() * raise,
      FoundationType.piers =>
        excavation - footingVolume - rat(posts.length) * _shaft * down,
      FoundationType.screws => _zero,
    });
  }

  // ----------------------------------------------------------------- Hiver

  /// Coulées distinctes : semelles, murs ou piliers, dalle.
  int get pours => switch (type) {
    FoundationType.full || FoundationType.frostWall => 3,
    FoundationType.crawl || FoundationType.piers => 2,
    FoundationType.slab => 1,
    FoundationType.screws => 0,
  };

  /// Surfaces à couvrir, coulée par coulée.
  List<Rational> get exposedSurfaces => [
    if (type.walls) ...[
      measure.ring(_toe, -spec.wall - _toe) + footingForms,
      (measure.around() + measure.around(-spec.wall)) * wallHeight +
          measure.ring(_zero, -spec.wall),
    ],
    if (type == FoundationType.piers) ...[
      rat(posts.length) * spec.footingWidth * spec.footingWidth + footingForms,
      rat(posts.length) * (_pi * spec.wall * wallHeight + _shaft),
    ],
    if (type.onGround)
      type == FoundationType.slab
          ? slabArea + measure.around() * maxR(_zero, -grade)
          : slabArea,
  ];

  /// Toile d'un abri de hauteur [height] tout autour, dessus compris.
  Rational shelter(Rational height) =>
      measure.area(spec.clearance) + measure.around(spec.clearance) * height;

  // ----------------------------------------------------------------- Avis

  List<Bi> get notes => [
    if (spec.frost == null && type != FoundationType.screws)
      const Bi(
        'Profondeur de gel inconnue : demandez-la à la municipalité, puis inscrivez-la.',
        'Unknown frost depth: ask the municipality, then enter it.',
      )
    else if (spec.frost != null && depth < spec.frost!)
      const Bi(
        'La fondation s’arrête au-dessus du gel indiqué : descendez-la, ou faites concevoir une protection contre le gel.',
        'The foundation stops above the frost line entered: go deeper, or have a frost protection designed.',
      ),
    if (bottom >= grade)
      const Bi(
        'La semelle sort de terre : baissez la fondation ou montez le terrain.',
        'The footing is out of the ground: lower the foundation or raise the grade.',
      ),
    if (wallTop <= footTop && type != FoundationType.slab)
      const Bi(
        'Il ne reste aucune hauteur de mur entre la semelle et le plancher.',
        'No wall height is left between footing and floor.',
      ),
    if (type.walls && spec.footingWidth < spec.wall)
      const Bi(
        'La semelle est plus étroite que le mur : relisez le plan approuvé.',
        'The footing is narrower than the wall: check the approved plan.',
      ),
    if ((type == FoundationType.full
                ? toZero - plan.shell.floorAbove
                : wallTop) <
            grade &&
        !(type.onGround && type != FoundationType.full))
      const Bi(
        'Le plancher de bois touche le sol : montez la maison ou baissez le terrain.',
        'The wood floor touches the ground: raise the house or lower the grade.',
      ),
    if (spec.isWinter)
      const Bi(
        'Coulée d’hiver : ne coulez jamais sur un sol gelé; durée et température de protection à confirmer avec le fournisseur de béton.',
        'Winter pour: never pour on frozen ground; confirm protection time and temperature with the concrete supplier.',
      ),
  ];

  // --------------------------------------------------------------- Dessin

  List<(double, double)> _loop(List<Pt> l, Rational d) => [
    for (final p in grown(l, d)) (p.x.toDouble(), p.y.toDouble()),
  ];

  /// Piliers ou pieux : aux coins, le long des murs, puis en grille.
  late final List<(double, double)> posts = () {
    if (!type.posts) return const <(double, double)>[];
    final out = <(double, double)>[], gap = spec.spacing.toDouble();
    final loops = [for (final l in this.loops) _loop(l, -spec.wall / _two)];
    void add(double x, double y) {
      if (out.length < 400 &&
          !out.any((p) => _dist(p, (x, y)) < spec.wall.toDouble())) {
        out.add((x, y));
      }
    }

    for (final l in loops) {
      for (var i = 0; i < l.length; i++) {
        final a = l[i], b = l[(i + 1) % l.length];
        final n = math.max(1, (_dist(a, b) / gap - 1e-6).ceil());
        for (var k = 0; k < n; k++) {
          add(a.$1 + (b.$1 - a.$1) * k / n, a.$2 + (b.$2 - a.$2) * k / n);
        }
      }
    }
    final all = [for (final l in loops) ...l];
    if (all.isEmpty) return out;
    final x0 = all.map((p) => p.$1).reduce(math.min);
    final x1 = all.map((p) => p.$1).reduce(math.max);
    final y0 = all.map((p) => p.$2).reduce(math.min);
    final y1 = all.map((p) => p.$2).reduce(math.max);
    final nx = math.max(1, ((x1 - x0) / gap - 1e-6).ceil());
    final ny = math.max(1, ((y1 - y0) / gap - 1e-6).ceil());
    for (var i = 1; i < nx; i++) {
      for (var j = 1; j < ny; j++) {
        final p = (x0 + (x1 - x0) * i / nx, y0 + (y1 - y0) * j / ny);
        if (_inside(p, loops) && !loops.any((l) => _near(p, l, gap * .4))) {
          add(p.$1, p.$2);
        }
      }
    }
    return out;
  }();

  /// Pièces de la fondation. [bars] : armature; [winter] : protections;
  /// [earth] : parois de la fouille.
  List<FoundationPart> parts({
    bool concrete = true,
    bool bars = true,
    bool winter = false,
    bool earth = false,
  }) {
    final out = <FoundationPart>[], s = spec;
    final t = s.wall, foam = s.foam ?? _zero;
    void ring(
      MemberKind kind,
      Rational outer,
      Rational inner,
      Rational z0,
      Rational z1, {
      List<(double, double, double, double)> Function(int loop, int side)? cuts,
    }) {
      if (z1 <= z0 || outer <= inner) return;
      for (final (k, l) in loops.indexed) {
        final o = _loop(l, outer), n = _loop(l, inner);
        for (var i = 0; i < o.length; i++) {
          final j = (i + 1) % o.length;
          out.add((
            kind: kind,
            faces: _wall(
              o[i],
              o[j],
              n[i],
              n[j],
              z0.toDouble(),
              z1.toDouble(),
              cuts?.call(k, i) ?? const [],
            ),
            length: _dist(o[i], o[j]),
          ));
        }
      }
    }

    void sheet(MemberKind kind, Rational d, Rational z0, Rational z1) {
      if (z1 <= z0) return;
      final holes = [
        for (final l in loops)
          if (signedArea(l).signum < 0)
            for (final p in triangulate(grown(l, d)))
              column([for (final q in p) (q.x.toDouble(), q.y.toDouble())]),
      ];
      final faces = <List<V3>>[], lo = z0.toDouble(), hi = z1.toDouble();
      for (final l in loops) {
        final p = _loop(l, d);
        for (var i = 0; i < p.length; i++) {
          final a = p[i], b = p[(i + 1) % p.length];
          faces.add([_v(a, lo), _v(b, lo), _v(b, hi), _v(a, hi)]);
        }
        if (signedArea(l).signum < 0) continue;
        for (final c in _convex(grown(l, d))) {
          faces
            ..addAll(outsideAll([for (final q in c) _v(q, hi)], holes))
            ..addAll(
              outsideAll([for (final q in c.reversed) _v(q, lo)], holes),
            );
        }
      }
      out.add((kind: kind, faces: faces, length: null));
    }

    if (concrete) {
      switch (type) {
        case FoundationType.slab:
          ring(
            MemberKind.footing,
            _zero,
            -s.footingWidth,
            bottom,
            maxR(bottom, -s.slab),
          );
        case FoundationType.piers:
          final h = (s.footingWidth / _two).toDouble();
          for (final (x, y) in posts) {
            out.add((
              kind: MemberKind.footing,
              faces: _prism(
                [
                  (x - h, y - h),
                  (x + h, y - h),
                  (x + h, y + h),
                  (x - h, y + h),
                ],
                bottom.toDouble(),
                footTop.toDouble(),
              ),
              length: null,
            ));
          }
        case FoundationType.screws:
          break;
        case _:
          ring(MemberKind.footing, _toe, -t - _toe, bottom, footTop);
      }
      if (type.walls) {
        ring(
          MemberKind.foundationWall,
          _zero,
          -t,
          footTop,
          wallTop,
          cuts: type == FoundationType.full ? _cuts : null,
        );
      }
      if (type.posts) {
        final r = (t / _two).toDouble();
        for (final p in posts) {
          final lo = footTop.toDouble(), hi = wallTop.toDouble();
          if (hi - lo < .01) continue;
          out.add((
            kind: type == FoundationType.piers
                ? MemberKind.pier
                : MemberKind.screwPile,
            faces: [
              ..._prism(_circle(p, r, 12), lo, hi),
              // Hélice, à titre visuel.
              if (type == FoundationType.screws)
                ..._prism(_circle(p, r * 3, 12), lo + .1, lo + .115),
            ],
            length: hi - lo,
          ));
        }
      }
      if (type == FoundationType.slab) {
        sheet(MemberKind.concreteSlab, _zero, -s.slab, _zero);
      } else if (type.onGround) {
        sheet(MemberKind.concreteSlab, -t, -s.slab, _zero);
      }

      // Isolant et lit de pose.
      final edge = type == FoundationType.slab ? -s.footingWidth : -t;
      if (type.onGround && foam.signum > 0) {
        sheet(MemberKind.rigidFoam, edge, -s.slab - foam, -s.slab);
      }
      if (!type.posts && s.gravel.signum > 0) {
        // Contre une semelle, le lit s'arrête à son bord.
        final (d, top) = type == FoundationType.crawl
            ? (-t - _toe, minR(footTop, bottom + s.gravel))
            : type == FoundationType.full
            ? (-t - _toe, footTop)
            : (edge, -s.slab - foam);
        sheet(MemberKind.gravel, d, top - s.gravel, top);
      }
      if (type.walls && s.icf) {
        final side = rat('635/10000');
        ring(MemberKind.rigidFoam, side, _zero, footTop, wallTop, cuts: _cuts);
        ring(
          MemberKind.rigidFoam,
          -t,
          -t - side,
          footTop,
          wallTop,
          cuts: _cuts,
        );
      } else if (type.walls && foam.signum > 0) {
        ring(
          MemberKind.rigidFoam,
          foam,
          _zero,
          footTop,
          minR(grade, wallTop),
          cuts: _cuts,
        );
      }
      if (s.wing != null && !type.posts) {
        final low = maxR(bottom, grade - rat('3/10'));
        final from = type.walls ? (s.icf ? rat('635/10000') : foam) : _zero;
        ring(MemberKind.rigidFoam, s.wing!, from, low, low + rat('5/100'));
      }
      if (drain.signum > 0) {
        final z = bottom.toDouble() + .05;
        for (final l in loops) {
          final a = _loop(l, _toe + rat('3/100'));
          final b = _loop(l, _toe + rat('13/100'));
          for (var i = 0; i < a.length; i++) {
            final j = (i + 1) % a.length;
            out.add((
              kind: MemberKind.drainTile,
              faces: _pipe(a[i], b[i], a[j], b[j], z, .05),
              length: _dist(b[i], b[j]),
            ));
          }
        }
      }
    }
    if (bars) out.addAll(_bars());
    if (earth && type != FoundationType.screws) out.addAll(_earth());
    if (winter && s.isWinter) out.addAll(_winter());
    return out;
  }

  /// Ouvertures du mur extérieur que longe ce côté : début et fin le long du
  /// côté, puis bas et haut.
  List<(double, double, double, double)> _cuts(int loop, int side) {
    if (type != FoundationType.full) return const [];
    final l = loops[loop], a = l[side], b = l[(side + 1) % l.length];
    final u = (b - a).unit, len = (b - a).norm.toDouble();
    final out = <(double, double, double, double)>[];
    for (final w in plan.walls.values) {
      if (plan.roomsOf(w.id).length != 1) continue;
      final p = plan.start(w), q = plan.end(w), v = (q - p).unit;
      if (u.cross(v).toDouble().abs() > 1e-6) continue;
      final away = u.cross(p - a).toDouble();
      if ((away - w.thickness.toDouble() / 2).abs() > .01) continue;
      for (final o in plan.openingsOf(w.id)) {
        final s0 = (p + v * o.offset - a).dot(u).toDouble();
        final s1 = (p + v * (o.offset + o.width) - a).dot(u).toDouble();
        final lo = math.min(s0, s1), hi = math.max(s0, s1);
        if (hi < .01 || lo > len - .01) continue;
        out.add((lo, hi, o.sill.toDouble(), (o.sill + o.height).toDouble()));
      }
    }
    return out..sort((x, y) => x.$1.compareTo(y.$1));
  }

  /// Barres placées au milieu du béton. Nombre et maille viennent du plan
  /// approuvé; ni diamètre, ni recouvrement ne sont choisis ici.
  List<FoundationPart> _bars() {
    final out = <FoundationPart>[], s = spec, gap = s.barSpacing?.toDouble();
    const r = .008;
    void bar(V3 a, V3 b) {
      final u = b - a, len = u.length;
      if (len < .1) return;
      final d = u * (1 / len);
      final x = d.z.abs() > .9
          ? const V3(1, 0, 0)
          : const V3(0, 0, 1).cross(d) *
                (1 / const V3(0, 0, 1).cross(d).length);
      final y = d.cross(x);
      List<V3> cut(V3 at) => [
        at - x * r - y * r,
        at + x * r - y * r,
        at + x * r + y * r,
        at - x * r + y * r,
      ];
      final p = cut(a), q = cut(b);
      out.add((
        kind: MemberKind.rebar,
        faces: [
          for (var i = 0; i < 4; i++)
            [p[i], p[(i + 1) % 4], q[(i + 1) % 4], q[i]],
          p.reversed.toList(),
          q,
        ],
        length: len,
      ));
    }

    void loop(Rational d, double z) {
      for (final l in loops) {
        final p = _loop(l, d);
        for (var i = 0; i < p.length; i++) {
          bar(_v(p[i], z), _v(p[(i + 1) % p.length], z));
        }
      }
    }

    if (type.walls || type == FoundationType.slab) {
      final wide = s.footingWidth;
      final out0 = type == FoundationType.slab ? _zero : _toe;
      for (var k = 1; k <= s.footingBars; k++) {
        loop(
          out0 - wide * rat(k) / rat(s.footingBars + 1),
          bottom.toDouble() + math.min(.075, depth.toDouble().abs() / 2),
        );
      }
    }
    if (gap == null) return out;
    if (type.walls && wallHeight.signum > 0) {
      final lo = footTop.toDouble(), hi = wallTop.toDouble() - .05;
      final mid = -s.wall / _two;
      for (final (k, l) in loops.indexed) {
        final p = _loop(l, mid), face = _loop(l, _zero);
        for (var i = 0; i < p.length; i++) {
          final a = p[i], b = p[(i + 1) % p.length], len = _dist(a, b);
          if (len < .2) continue;
          final ux = (b.$1 - a.$1) / len, uy = (b.$2 - a.$2) / len;
          // Les ouvertures sont repérées sur la face, pas au milieu.
          final off = (a.$1 - face[i].$1) * ux + (a.$2 - face[i].$2) * uy;
          final cuts = [
            for (final (s0, s1, z0, z1) in _cuts(k, i))
              (s0 - off - .05, s1 - off + .05, z0 - .05, z1 + .05),
          ];
          V3 at(double x, double z) => V3(a.$1 + ux * x, a.$2 + uy * x, z);
          final n = math.max(1, ((len - .1) / gap).ceil());
          for (var j = 0; j <= n; j++) {
            final x = .05 + (len - .1) * j / n;
            for (final (z0, z1) in _free(lo - .1, hi, [
              for (final c in cuts)
                if (x > c.$1 && x < c.$2) (c.$3, c.$4),
            ])) {
              bar(at(x, z0), at(x, z1));
            }
          }
          final m = math.max(1, ((hi - lo - .1) / gap).ceil());
          for (var j = 0; j <= m; j++) {
            final z = lo + .1 + (hi - lo - .1) * j / m;
            for (final (x0, x1) in _free(0, len, [
              for (final c in cuts)
                if (z > c.$3 && z < c.$4) (c.$1, c.$2),
            ])) {
              bar(at(x0, z), at(x1, z));
            }
          }
        }
      }
    }
    if (type == FoundationType.piers) {
      final k = s.wall.toDouble() * .28;
      for (final (x, y) in posts) {
        for (final (dx, dy) in [(-k, -k), (k, -k), (k, k), (-k, k)]) {
          bar(
            V3(x + dx, y + dy, bottom.toDouble() + .075),
            V3(x + dx, y + dy, wallTop.toDouble() - .05),
          );
        }
      }
    }
    if (type.onGround) {
      final d = type == FoundationType.slab ? _zero : -s.wall;
      final all = [for (final l in loops) _loop(l, d - rat('5/100'))];
      final z = -s.slab.toDouble() / 2;
      for (final along in [true, false]) {
        double on((double, double) p) => along ? p.$2 : p.$1;
        double off((double, double) p) => along ? p.$1 : p.$2;
        final c = [for (final l in all) ...l.map(on)];
        if (c.isEmpty) continue;
        final lo = c.reduce(math.min), hi = c.reduce(math.max);
        final n = math.max(1, ((hi - lo) / gap).ceil());
        for (var i = 0; i <= n; i++) {
          final at = (lo + (hi - lo) * i / n).clamp(lo + 1e-4, hi - 1e-4);
          final hits = <double>[];
          for (final l in all) {
            for (var k = 0; k < l.length; k++) {
              final a = l[k], b = l[(k + 1) % l.length];
              if ((on(a) > at) == (on(b) > at)) continue;
              hits.add(
                off(a) + (off(b) - off(a)) * (at - on(a)) / (on(b) - on(a)),
              );
            }
          }
          hits.sort();
          for (var k = 0; k + 1 < hits.length; k += 2) {
            final h = z + (along ? r : -r);
            bar(
              along ? V3(hits[k], at, h) : V3(at, hits[k], h),
              along ? V3(hits[k + 1], at, h) : V3(at, hits[k + 1], h),
            );
          }
        }
      }
    }
    return out;
  }

  Iterable<FoundationPart> _earth() sync* {
    if (_dig.signum <= 0) return;
    final k = spec.sideSlope, lo = bottom.toDouble(), hi = grade.toDouble();
    List<List<V3>> bank(List<(double, double)> a, List<(double, double)> b) => [
      for (var i = 0; i < a.length; i++)
        () {
          final j = (i + 1) % a.length;
          // Tournée vers la fouille.
          return [_v(a[j], lo), _v(a[i], lo), _v(b[i], hi), _v(b[j], hi)];
        }(),
    ];
    if (type == FoundationType.piers) {
      for (final (x, y) in posts) {
        final a = (spec.footingWidth / _two + spec.clearance).toDouble();
        final b = a + (_dig * k).toDouble();
        List<(double, double)> sq(double h) => [
          (x - h, y - h),
          (x + h, y - h),
          (x + h, y + h),
          (x - h, y + h),
        ];
        yield (
          kind: MemberKind.excavation,
          faces: [
            for (final f in bank(sq(a), sq(b))) f,
            [for (final p in sq(a)) _v(p, lo)],
          ],
          length: null,
        );
      }
      return;
    }
    final d = (type == FoundationType.slab ? _zero : _toe) + spec.clearance;
    for (final l in loops) {
      if (signedArea(l).signum < 0) continue;
      final a = grown(l, d), b = grown(l, d + _dig * k);
      if (!isSimplePolygon(a) || !isSimplePolygon(b)) continue;
      List<(double, double)> f(List<Pt> p) => [
        for (final q in p) (q.x.toDouble(), q.y.toDouble()),
      ];
      yield (
        kind: MemberKind.excavation,
        faces: [
          ...bank(f(a), f(b)),
          for (final c in _convex(a)) [for (final q in c) _v(q, lo - .002)],
        ],
        length: null,
      );
    }
  }

  Iterable<FoundationPart> _winter() sync* {
    if (spec.winter == WinterMode.shelter) {
      final p = [for (final l in loops) ..._loop(l, spec.clearance)];
      final x0 = p.map((q) => q.$1).reduce(math.min);
      final x1 = p.map((q) => q.$1).reduce(math.max);
      final y0 = p.map((q) => q.$2).reduce(math.min);
      final y1 = p.map((q) => q.$2).reduce(math.max);
      final lo = grade.toDouble();
      final hi = math.max(lo, wallTop.toDouble()) + 2.1;
      final wide = x1 - x0 > y1 - y0, top = hi + 1;
      final my = (y0 + y1) / 2, mx = (x0 + x1) / 2;
      V3 v(double x, double y, double z) => V3(x, y, z);
      yield (
        kind: MemberKind.blanket,
        faces: [
          [v(x0, y0, lo), v(x1, y0, lo), v(x1, y0, hi), v(x0, y0, hi)],
          [v(x1, y1, lo), v(x0, y1, lo), v(x0, y1, hi), v(x1, y1, hi)],
          [v(x0, y1, lo), v(x0, y0, lo), v(x0, y0, hi), v(x0, y1, hi)],
          [v(x1, y0, lo), v(x1, y1, lo), v(x1, y1, hi), v(x1, y0, hi)],
          if (wide) ...[
            [v(x0, y0, hi), v(x1, y0, hi), v(x1, my, top), v(x0, my, top)],
            [v(x1, y1, hi), v(x0, y1, hi), v(x0, my, top), v(x1, my, top)],
            [v(x0, y1, hi), v(x0, y0, hi), v(x0, my, top)],
            [v(x1, y0, hi), v(x1, y1, hi), v(x1, my, top)],
          ] else ...[
            [v(x0, y1, hi), v(x0, y0, hi), v(mx, y0, top), v(mx, y1, top)],
            [v(x1, y0, hi), v(x1, y1, hi), v(mx, y1, top), v(mx, y0, top)],
            [v(x0, y0, hi), v(x1, y0, hi), v(mx, y0, top)],
            [v(x1, y1, hi), v(x0, y1, hi), v(mx, y1, top)],
          ],
        ],
        length: null,
      );
      return;
    }
    // Couvertures posées sur le béton, à deux doigts de lui.
    final near = rat('4/100'), hi = wallTop.toDouble();
    if (type == FoundationType.piers) {
      for (final p in posts) {
        yield (
          kind: MemberKind.blanket,
          faces: _prism(
            _circle(p, spec.wall.toDouble() / 2 + .04, 12),
            grade.toDouble(),
            hi + .04,
          ),
          length: null,
        );
      }
      return;
    }
    final foam = type.walls
        ? (spec.icf ? rat('635/10000') : spec.foam ?? _zero)
        : _zero;
    for (final l in loops) {
      final o = _loop(l, foam + near), lo = math.min(grade.toDouble(), hi);
      final n = _loop(l, -spec.wall - near);
      final top = type.onGround && type != FoundationType.full ? .04 : hi + .04;
      final faces = <List<V3>>[];
      for (var i = 0; i < o.length; i++) {
        final j = (i + 1) % o.length;
        faces.add([_v(o[i], lo), _v(o[j], lo), _v(o[j], top), _v(o[i], top)]);
        if (type == FoundationType.full || type == FoundationType.crawl) {
          faces.add([
            _v(o[i], top),
            _v(o[j], top),
            _v(n[j], top),
            _v(n[i], top),
          ]);
        }
      }
      if (type.onGround &&
          type != FoundationType.full &&
          signedArea(l).signum > 0) {
        for (final c in _convex(grown(l, foam + near))) {
          faces.add([for (final q in c) _v(q, top)]);
        }
      }
      yield (kind: MemberKind.blanket, faces: faces, length: null);
    }
  }

  /// La même fondation pour les vues de la maison, sans ce qui est noyé dans
  /// le béton. [above] : seulement ce qui dépasse de cette hauteur.
  List<Face3> faces({double? above}) {
    final out = <Face3>[], shell = plan.shell;
    void add(List<V3> p, FaceKind kind, int color, [SurfaceFinish? finish]) {
      final q = above == null ? p : _over(p, above);
      if (q.length > 2) out.add(Face3(kind, q, color: color, finish: finish));
    }

    final plain = claddings['concrete']!;
    for (final part in parts(bars: false)) {
      // Les murs d'un sous-sol sont déjà ceux du plan.
      if (type == FoundationType.full &&
          part.kind == MemberKind.foundationWall) {
        continue;
      }
      for (final f in part.faces) {
        // Le plancher fini recouvre la dalle.
        if (f.every((v) => v.z > -1e-6)) continue;
        final lifted =
            type == FoundationType.full && part.kind == MemberKind.concreteSlab
            ? [for (final v in f) V3(v.x, v.y, math.min(v.z, -.012))]
            : f;
        switch (part.kind) {
          case MemberKind.rigidFoam:
            add(lifted, FaceKind.wall, 0xFFE59AAE);
          case MemberKind.gravel:
            add(lifted, FaceKind.wall, 0xFF8D8A84);
          case MemberKind.drainTile:
            add(lifted, FaceKind.wall, 0xFF2B2E33);
          case MemberKind.screwPile:
            add(lifted, FaceKind.wall, 0xFF6E767D);
          default:
            add(lifted, FaceKind.wall, plain.color, plain);
        }
      }
    }
    if (!type.onGround && spec.floor.signum > 0) {
      // Rive du plancher de bois, habillée comme la façade.
      final lo = wallTop.toDouble();
      for (final l in loops) {
        final p = _loop(l, _zero);
        for (var i = 0; i < p.length; i++) {
          final a = p[i], b = p[(i + 1) % p.length];
          add(
            [_v(a, lo), _v(b, lo), _v(b, 0), _v(a, 0)],
            FaceKind.wall,
            claddingColor(shell),
            claddings[shell.cladding],
          );
        }
        if (type.posts && signedArea(l).signum > 0) {
          for (final c in _convex(l)) {
            add(
              [for (final q in c.reversed) _v(q, lo)],
              FaceKind.wall,
              0xFFB08A5B,
            );
          }
        }
      }
    }
    if (type != FoundationType.full) {
      for (final f in _steps()) {
        add(f, FaceKind.wall, plain.color, plain);
      }
    }
    return out;
  }

  /// Marches devant les portes extérieures, à titre visuel : sans elles, une
  /// maison montée au-dessus du terrain aurait des portes dans le vide.
  Iterable<List<V3>> _steps() => doorSteps(plan, spec.exposed.toDouble());

  Quantity volume(Rational r) => Quantity(r, Dimension.volume);
}

/// Marches de béton descendant de [drop] devant chaque porte extérieure.
Iterable<List<V3>> doorSteps(Plan plan, double drop) sync* {
  if (drop < .05) return;
  final n = (drop / .19).ceil();
  for (final w in plan.walls.values) {
    final rooms = plan.roomsOf(w.id).toList();
    if (rooms.length != 1) continue;
    final ids = rooms.single.nodeIds, i = ids.indexOf(w.a);
    // La pièce est à gauche du mur parcouru dans son sens.
    final left = i >= 0 && ids[(i + 1) % ids.length] == w.b;
    final f = LineFrame(
      left ? plan.start(w) : plan.end(w),
      left
          ? (plan.end(w) - plan.start(w)).unit
          : (plan.start(w) - plan.end(w)).unit,
    );
    final len = plan.wallLength(w).toDouble(), h = w.thickness.toDouble() / 2;
    for (final o in plan.openingsOf(w.id)) {
      if (o.sill.signum > 0 || o.kind == OpeningKind.window) continue;
      final a = o.offset.toDouble(), b = a + o.width.toDouble();
      final (s0, s1) = left
          ? (a - .15, b + .15)
          : (len - b - .15, len - a + .15);
      for (var k = 0; k < n; k++) {
        // Un palier devant la porte, puis des girons.
        final d0 = k == 0 ? 0.0 : .9 + .28 * (k - 1), d1 = .9 + .28 * k;
        yield* [
          for (final x in f.box(
            s0,
            s1,
            -h - d1,
            -h - d0,
            -drop,
            -.02 - (drop - .02) * k / n,
            kind: FaceKind.wall,
          ))
            x.points,
        ];
      }
    }
  }
}

/// Fondation choisie pour [plan], s'il est le niveau le plus bas. [toZero] :
/// de son plancher à celui du rez-de-chaussée.
FoundationModel? foundationModel(Plan plan, {Rational? toZero}) {
  final s = plan.shell, f = s.foundation;
  if (f == null || plan.rooms.isEmpty) return null;
  return FoundationModel._(
    plan,
    f,
    s.base!,
    toZero ?? (s.role == LevelRole.basement ? plan.storeyHeight : _zero),
  );
}

V3 _v((double, double) p, double z) => V3(p.$1, p.$2, z);

double _dist((double, double) a, (double, double) b) =>
    math.sqrt((a.$1 - b.$1) * (a.$1 - b.$1) + (a.$2 - b.$2) * (a.$2 - b.$2));

bool _inside((double, double) p, List<List<(double, double)>> loops) {
  var odd = false;
  for (final l in loops) {
    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = l[(i + 1) % l.length];
      if ((a.$2 > p.$2) != (b.$2 > p.$2) &&
          p.$1 < a.$1 + (b.$1 - a.$1) * (p.$2 - a.$2) / (b.$2 - a.$2)) {
        odd = !odd;
      }
    }
  }
  return odd;
}

bool _near((double, double) p, List<(double, double)> l, double d) {
  for (var i = 0; i < l.length; i++) {
    final a = l[i], b = l[(i + 1) % l.length], len = _dist(a, b);
    if (len < 1e-9) continue;
    final t =
        (((p.$1 - a.$1) * (b.$1 - a.$1) + (p.$2 - a.$2) * (b.$2 - a.$2)) /
                (len * len))
            .clamp(0.0, 1.0);
    if (_dist(p, (a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t)) < d) {
      return true;
    }
  }
  return false;
}

/// Morceaux convexes antihoraires d'un contour simple.
List<List<(double, double)>> _convex(List<Pt> l) {
  final p = signedArea(l).signum < 0 ? l.reversed.toList() : l;
  final whole = [
    for (var i = 0; i < p.length; i++)
      orient(p[i], p[(i + 1) % p.length], p[(i + 2) % p.length]).signum,
  ].every((s) => s >= 0);
  return [
    for (final t in whole ? [p] : triangulate(p))
      [for (final q in t) (q.x.toDouble(), q.y.toDouble())],
  ];
}

List<(double, double)> _circle((double, double) c, double r, int n) => [
  for (var i = 0; i < n; i++)
    (
      c.$1 + r * math.cos(2 * math.pi * i / n),
      c.$2 + r * math.sin(2 * math.pi * i / n),
    ),
];

List<List<V3>> _prism(List<(double, double)> p, double z0, double z1) => [
  [for (final q in p) _v(q, z1)],
  [for (final q in p.reversed) _v(q, z0)],
  for (var i = 0; i < p.length; i++)
    [
      _v(p[i], z0),
      _v(p[(i + 1) % p.length], z0),
      _v(p[(i + 1) % p.length], z1),
      _v(p[i], z1),
    ],
];

/// Tuyau entre deux coupes biaises définies par leurs bords.
List<List<V3>> _pipe(
  (double, double) a0,
  (double, double) a1,
  (double, double) b0,
  (double, double) b1,
  double z,
  double r,
) {
  const n = 8;
  List<V3> cut((double, double) p, (double, double) q) => [
    for (var i = 0; i < n; i++)
      () {
        final k = math.cos(2 * math.pi * i / n) / 2;
        return V3(
          (p.$1 + q.$1) / 2 + (q.$1 - p.$1) * k,
          (p.$2 + q.$2) / 2 + (q.$2 - p.$2) * k,
          z + r * math.sin(2 * math.pi * i / n),
        );
      }(),
  ];
  final a = cut(a0, a1), b = cut(b0, b1);
  return [
    for (var i = 0; i < n; i++) [a[(i + 1) % n], a[i], b[i], b[(i + 1) % n]],
  ];
}

/// Ce qui reste de [lo, hi] hors des [gaps].
List<(double, double)> _free(
  double lo,
  double hi,
  List<(double, double)> gaps,
) {
  var out = [(lo, hi)];
  for (final (a, b) in gaps) {
    out = [
      for (final (p, q) in out) ...[
        if (math.min(q, a) - p > .05) (p, math.min(q, a)),
        if (q - math.max(p, b) > .05) (math.max(p, b), q),
      ],
    ];
  }
  return out;
}

/// Pan de mur entre deux coupes d'onglet, percé de ses ouvertures.
List<List<V3>> _wall(
  (double, double) oa,
  (double, double) ob,
  (double, double) na,
  (double, double) nb,
  double z0,
  double z1,
  List<(double, double, double, double)> cuts,
) {
  final out = <List<V3>>[], len = _dist(oa, ob);
  if (len < 1e-6) return out;
  final ux = (ob.$1 - oa.$1) / len, uy = (ob.$2 - oa.$2) / len;
  final off = (na.$1 - oa.$1) * ux + (na.$2 - oa.$2) * uy;
  (double, double) o(double s) => (oa.$1 + ux * s, oa.$2 + uy * s);
  (double, double) n(double s) =>
      (na.$1 + ux * (s - off), na.$2 + uy * (s - off));
  void piece(
    (double, double) a,
    (double, double) b,
    (double, double) c,
    (double, double) d,
    double lo,
    double hi,
  ) {
    if (hi - lo < 1e-6) return;
    out
      ..add([_v(a, lo), _v(b, lo), _v(b, hi), _v(a, hi)])
      ..add([_v(d, lo), _v(c, lo), _v(c, hi), _v(d, hi)])
      ..add([_v(a, hi), _v(b, hi), _v(d, hi), _v(c, hi)])
      ..add([_v(c, lo), _v(d, lo), _v(b, lo), _v(a, lo)]);
  }

  var at = oa, inn = na, from = 0.0;
  for (final (s0, s1, lo, hi) in cuts) {
    if (s0 < from - 1e-6 || s1 > len + 1e-6) continue;
    final a = o(s0), b = o(s1), c = n(s0), d = n(s1);
    piece(at, a, inn, c, z0, z1);
    piece(a, b, c, d, z0, math.max(z0, lo));
    piece(a, b, c, d, math.min(z1, hi), z1);
    final l = math.max(z0, lo), h = math.min(z1, hi);
    if (h > l) {
      out
        ..add([_v(a, l), _v(c, l), _v(c, h), _v(a, h)])
        ..add([_v(d, l), _v(b, l), _v(b, h), _v(d, h)]);
    }
    (at, inn, from) = (b, d, s1);
  }
  piece(at, ob, inn, nb, z0, z1);
  return out;
}

/// Partie d'un polygone convexe au-dessus de [z].
List<V3> _over(List<V3> p, double z) {
  if (p.every((v) => v.z >= z - 1e-7)) return p;
  final out = <V3>[];
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    if (a.z >= z) out.add(a);
    if ((a.z > z && b.z < z) || (a.z < z && b.z > z)) {
      out.add(a + (b - a) * ((z - a.z) / (b.z - a.z)));
    }
  }
  return out;
}
