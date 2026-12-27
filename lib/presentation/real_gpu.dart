import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart' show Vector4;

import '../application/real_bake.dart';

/// Dessin du mode réel par la puce graphique : pleine définition à chaque
/// image, ombres du soleil et reflet dans les planchers compris.
class RealGpu {
  RealGpu._(gpu.ShaderLibrary lib)
    : _scene = _pipe(lib, 'Scene', _full),
      _shade = _pipe(lib, 'Shade', _bare),
      _sky = _pipe(lib, 'Sky', _flat),
      _blur = _pipe(lib, 'Blur', _flat),
      _screen = _upload(Float32List.fromList([-1, -1, 3, -1, -1, 3]));

  static Future<RealGpu?>? _shared;

  /// `null` si l'appareil ne s'y prête pas : l'image calculée prend le relais.
  static Future<RealGpu?> load() => _shared ??= () async {
    try {
      final c = gpu.gpuContext;
      if (!c.doesSupportOffscreenMSAA) return null;
      final lib = await gpu.ShaderLibrary.fromAsset(
        'assets/shaders/real.shaderbundle',
      );
      return lib == null ? null : RealGpu._(lib);
    } catch (e) {
      debugPrint('Mode réel sans puce graphique : $e');
      return null;
    }
  }();

  static const _mesh = gpu.VertexBuffer(
    strideInBytes: RealMesh.stride * 4,
    attributes: [
      gpu.VertexAttribute(name: 'position', format: gpu.VertexFormat.float32x3),
      gpu.VertexAttribute(
        name: 'fold',
        format: gpu.VertexFormat.float32,
        offsetInBytes: 12,
      ),
      gpu.VertexAttribute(
        name: 'uv',
        format: gpu.VertexFormat.float32x2,
        offsetInBytes: 16,
      ),
      gpu.VertexAttribute(
        name: 'matter',
        format: gpu.VertexFormat.float32x3,
        offsetInBytes: 24,
      ),
    ],
  );
  static const _full = gpu.VertexLayout(
    buffers: [
      _mesh,
      gpu.VertexBuffer(
        strideInBytes: 12,
        attributes: [
          gpu.VertexAttribute(
            name: 'before',
            format: gpu.VertexFormat.float32x3,
          ),
        ],
      ),
      gpu.VertexBuffer(
        strideInBytes: 12,
        attributes: [
          gpu.VertexAttribute(
            name: 'after',
            format: gpu.VertexFormat.float32x3,
          ),
        ],
      ),
    ],
  );
  static const _bare = gpu.VertexLayout(
    buffers: [
      gpu.VertexBuffer(
        strideInBytes: RealMesh.stride * 4,
        attributes: [
          gpu.VertexAttribute(
            name: 'position',
            format: gpu.VertexFormat.float32x3,
          ),
        ],
      ),
    ],
  );

  static const _flat = gpu.VertexLayout(
    buffers: [
      gpu.VertexBuffer(
        strideInBytes: 8,
        attributes: [
          gpu.VertexAttribute(
            name: 'position',
            format: gpu.VertexFormat.float32x2,
          ),
        ],
      ),
    ],
  );

  static gpu.RenderPipeline _pipe(
    gpu.ShaderLibrary lib,
    String name,
    gpu.VertexLayout layout,
  ) => gpu.gpuContext.createRenderPipeline(
    lib['${name}Vertex']!,
    lib['${name}Fragment']!,
    vertexLayout: layout,
  );

  static gpu.BufferView _upload(TypedData data) {
    final b = ByteData.sublistView(data);
    return gpu.BufferView(
      gpu.gpuContext.createDeviceBufferWithCopy(b),
      offsetInBytes: 0,
      lengthInBytes: b.lengthInBytes,
    );
  }

  final gpu.RenderPipeline _scene, _shade, _sky, _blur;
  final gpu.BufferView _screen;
}

class _Targets {
  _Targets(this.width, this.height)
    : surface = gpu.gpuContext.createImageSurface(width, height),
      depth = gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        width,
        height,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        sampleCount: 4,
        enableShaderReadUsage: false,
      ) {
    final c = gpu.gpuContext;
    color = c.createTexture(
      gpu.StorageMode.deviceTransient,
      width,
      height,
      format: surface.format,
      sampleCount: 4,
      enableShaderReadUsage: false,
    );
    final w = math.max(1, width ~/ 2), h = math.max(1, height ~/ 2);
    echo = c.createTexture(gpu.StorageMode.devicePrivate, w, h);
    echoDepth = c.createTexture(
      gpu.StorageMode.deviceTransient,
      w,
      h,
      format: c.defaultDepthStencilFormat,
      enableShaderReadUsage: false,
    );
  }
  final int width, height;
  final gpu.GpuImageSurface surface;
  final gpu.Texture depth;
  late final gpu.Texture color, echo, echoDepth;
}

/// Ce que voit le centre d'une pièce dans les six directions, de plus en plus
/// flou d'un niveau à l'autre : de quoi refléter la pièce dans ses objets.
class _Room {
  _Room() {
    final c = gpu.gpuContext;
    gpu.Texture cube(int size, int levels) => c.createTexture(
      gpu.StorageMode.devicePrivate,
      size,
      size,
      format: gpu.PixelFormat.r16g16b16a16Float,
      textureType: gpu.TextureType.textureCube,
      mipLevelCount: levels,
    );
    all = cube(size, levels);
    steps = [for (var k = 0; k < levels - 1; k++) cube(size >> k, 1)];
    depth = c.createTexture(
      gpu.StorageMode.deviceTransient,
      size,
      size,
      format: c.defaultDepthStencilFormat,
      enableShaderReadUsage: false,
    );
  }
  static const size = 128, levels = 6;

  /// Axes de chaque face : droite, haut, devant.
  static const faces = [
    (V3(0, 0, -1), V3(0, 1, 0), V3(1, 0, 0)),
    (V3(0, 0, 1), V3(0, 1, 0), V3(-1, 0, 0)),
    (V3(1, 0, 0), V3(0, 0, -1), V3(0, 1, 0)),
    (V3(1, 0, 0), V3(0, 0, 1), V3(0, -1, 0)),
    (V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)),
    (V3(-1, 0, 0), V3(0, 1, 0), V3(0, 0, -1)),
  ];

  /// Lu par les objets; et chaque niveau à part, pour préparer le suivant.
  late final gpu.Texture all, depth;
  late final List<gpu.Texture> steps;
}

/// Une scène chargée sur la puce graphique, et sa lumière du moment.
class RealStage {
  RealStage(this._gpu);
  final RealGpu _gpu;
  final _host = gpu.gpuContext.createHostBuffer(blockLengthInBytes: 16384);

  BakedScene? _scene;
  gpu.BufferView? _vertices, _index, _before, _after;
  Float32List _probes = Float32List(0);
  gpu.Texture? _shadeMap, _shadeDepth;
  gpu.Texture? _mapBefore, _mapAfter;

  /// Sonde de reflets : pièce sondée, et si sa lumière a changé depuis.
  _Room? _room;
  int _seen = -1;
  bool _stale = true;
  double _mean = 1;
  static gpu.Texture? _noRoom;
  Set<String>? _shaded;
  Map<String, Pose> _shadedPoses = const {};
  bool _swinging = false;
  final _targets = <(int, int), _Targets>{};
  static const _shadeSize = 2048;

  /// Fondu de l'ancienne lumière à la nouvelle, de 0 à 1.
  double mix = 1;
  V3? _expo;

  /// L'exposition a rejoint sa cible.
  bool settled = false;

  bool get ready => _scene != null;

  /// La scène dessinée est celle d'une visite, plafonds compris.
  bool? get closed => _scene?.closed;
  int get triangles => (_index?.lengthInBytes ?? 0) ~/ 12;

  void show(BakedLight l) {
    if (l.scene case final s?) {
      // Entrer ou sortir est une coupe : l'œil est déjà fait à la lumière.
      if (_scene?.closed != s.closed) _expo = null;
      _scene = s;
      _vertices = RealGpu._upload(s.vertices);
      _index = RealGpu._upload(s.index);
      _before = _after = RealGpu._upload(l.light);
      _mapBefore = _mapAfter = _chart(l.map);
      _shaded = null;
      mix = 1;
    } else {
      // Un fondu interrompu repart de la lumière la plus récente.
      _before = _after;
      _after = RealGpu._upload(l.light);
      _mapBefore = _mapAfter;
      _mapAfter = _chart(l.map);
      mix = 0;
    }
    _probes = l.probes;
    _stale = true;
    var sum = 0.0;
    for (var i = 0; i < _probes.length; i += 12) {
      sum +=
          .2126 * _probes[i + 9] +
          .7152 * _probes[i + 10] +
          .0722 * _probes[i + 11];
    }
    _mean = _probes.isEmpty ? 1 : sum / (_probes.length / 12);
  }

  gpu.Texture _chart(Uint16List data) {
    final (w, h) = _scene!.mapSize;
    return gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      w,
      h,
      format: gpu.PixelFormat.r16g16b16a16Float,
      enableRenderTargetUsage: false,
    )..overwrite(ByteData.sublistView(data));
  }

  /// Exposition d'après ce qui se trouve devant l'œil, comme un appareil
  /// photo; elle s'adapte sans à-coup.
  V3 _expose(TraceView v, double aspect, double pace) {
    final p = _probes, s = _scene!;
    var log = 0.0, w = 0.0, r = 1e-6, g = 1e-6, b = 1e-6;
    final bright = <(double, double)>[];
    // Vu du dehors, l'intérieur couvert est caché : sa pénombre ne doit pas
    // éclaircir la façade.
    bool within((V3, V3) box, V3 q, double m) =>
        q.x > box.$1.x + m &&
        q.x < box.$2.x - m &&
        q.y > box.$1.y + m &&
        q.y < box.$2.y - m &&
        q.z > box.$1.z - .1 &&
        q.z < box.$2.z + .1;
    final covered = s.rooms.any((b) => within(b, v.eye, 0))
        ? const <(V3, V3)>[]
        : [
            for (final b in s.rooms)
              if (s.high.z > b.$2.z + .6) b,
          ];
    for (var i = 0; i < p.length; i += 12) {
      final x = p[i] - v.eye.x, y = p[i + 1] - v.eye.y, z = p[i + 2] - v.eye.z;
      final d = x * v.ahead.x + y * v.ahead.y + z * v.ahead.z;
      if (d < .1 || d > 60) continue;
      final a = (x * v.right.x + y * v.right.y + z * v.right.z) / d * v.focal;
      final c = (x * v.up.x + y * v.up.y + z * v.up.z) / d * v.focal;
      if (a.abs() > .6 || c.abs() > .6 / aspect) continue;
      final f = -(x * p[i + 3] + y * p[i + 4] + z * p[i + 5]);
      if (f <= 0) continue;
      final at = V3(p[i], p[i + 1], p[i + 2]);
      if (covered.any((b) => within(b, at, -.01))) continue;
      final d2 = x * x + y * y + z * z;
      // Part de l'image qu'occupe ce point; en pièce close, le proche domine.
      final q = f / math.sqrt(d2) / (s.closed ? d2 * d2 + 1 : d2 + 1);
      final er = p[i + 9], eg = p[i + 10], eb = p[i + 11];
      r += q * er;
      g += q * eg;
      b += q * eb;
      final l =
          .2126 * p[i + 6] * er + .7152 * p[i + 7] * eg + .0722 * p[i + 8] * eb;
      log += q * math.log(l.clamp(.0004, 3) + .0002);
      w += q;
      bright.add((l, q));
    }
    if (w > 0) {
      final grey = (r + g + b) / 3;
      double white(double t) => math.pow(grey / t, .6).toDouble();
      final most = switch (s.mood) {
        Mood.day => 60.0,
        Mood.evening => 40.0,
        Mood.night => 9.0,
      };
      var k = ((s.closed ? .22 : .16) / math.exp(log / w)).clamp(.25, most);
      // Une façade au soleil ne doit pas brûler parce que l'herbe est sombre.
      bright.sort((a, b) => a.$1.compareTo(b.$1));
      var part = 0.0, peak = 1.0;
      for (final (l, q) in bright) {
        part += q;
        peak = l;
        if (part > w * .92) break;
      }
      k = math.min(k, math.max(k * .4, .62 / (peak + 1e-6)));
      final aim = V3(k * white(r), k * white(g), k * white(b));
      final now = _expo;
      _expo = now == null ? aim : now + (aim - now) * pace;
      settled = (aim - _expo!).length < aim.length * .01;
    }
    return _expo ?? const V3(1, 1, 1);
  }

  static Float32List _matrix(V3 x, V3 y, V3 z, V3 at, List<double> m) {
    // Projection [m] (colonnes 4x4) appliquée au repère (x, y, z).
    final e = [
      [x.x, x.y, x.z, -x.dot(at)],
      [y.x, y.y, y.z, -y.dot(at)],
      [z.x, z.y, z.z, -z.dot(at)],
      [0.0, 0.0, 0.0, 1.0],
    ];
    final out = Float32List(16);
    for (var c = 0; c < 4; c++) {
      for (var r = 0; r < 4; r++) {
        var s = 0.0;
        for (var k = 0; k < 4; k++) {
          s += m[k * 4 + r] * e[k][c];
        }
        out[c * 4 + r] = s;
      }
    }
    return out;
  }

  /// Repère du soleil : projection et profondeur couverte, en mètres.
  (Float32List, double) _sunView(BakedScene s) {
    final z = s.sun.$2 * -1;
    final x = _unit(const V3(0, 0, 1).cross(z)), y = z.cross(x) * -1;
    final lo = s.low - const V3(1, 1, .1), hi = s.high + const V3(1, 1, .1);
    var x0 = 1e30, x1 = -1e30, y0 = 1e30, y1 = -1e30, z0 = 1e30, z1 = -1e30;
    for (var i = 0; i < 8; i++) {
      final p = V3(
        i & 1 == 0 ? lo.x : hi.x,
        i & 2 == 0 ? lo.y : hi.y,
        i & 4 == 0 ? lo.z : hi.z,
      );
      x0 = math.min(x0, p.dot(x));
      x1 = math.max(x1, p.dot(x));
      y0 = math.min(y0, p.dot(y));
      y1 = math.max(y1, p.dot(y));
      z0 = math.min(z0, p.dot(z));
      z1 = math.max(z1, p.dot(z));
    }
    // L'ombre portée au sol déborde de la maison.
    z1 += 20;
    final at = x * ((x0 + x1) / 2) + y * ((y0 + y1) / 2) + z * z0;
    final deep = z1 - z0;
    return (
      _matrix(x, y, z, at, [
        2 / (x1 - x0), 0, 0, 0, //
        0, 2 / (y1 - y0), 0, 0,
        0, 0, 1 / deep, 0,
        0, 0, 0, 1,
      ]),
      deep,
    );
  }

  static final _still = Pose.slide(const V3(0, 0, 0));

  static V3 _unit(V3 v) => v * (1 / math.max(1e-12, v.length));

  /// Vrai si la boîte (lo, hi) touche le champ de la projection [m].
  static bool _inView(Float32List m, V3 lo, V3 hi) {
    // Hors champ si ses huit coins sont du même mauvais côté d'un bord.
    var left = 0, right = 0, under = 0, over = 0, behind = 0;
    for (var i = 0; i < 8; i++) {
      final x = i & 1 == 0 ? lo.x : hi.x, y = i & 2 == 0 ? lo.y : hi.y;
      final z = i & 4 == 0 ? lo.z : hi.z;
      final a = m[0] * x + m[4] * y + m[8] * z + m[12];
      final b = m[1] * x + m[5] * y + m[9] * z + m[13];
      final w = m[3] * x + m[7] * y + m[11] * z + m[15];
      if (a < -w) left++;
      if (a > w) right++;
      if (b < -w) under++;
      if (b > w) over++;
      if (w <= 0) behind++;
    }
    return left < 8 && right < 8 && under < 8 && over < 8 && behind < 8;
  }

  /// Suites d'indices visibles, regroupées quand elles se touchent. [clip] :
  /// projection, pour laisser de côté ce qui est hors champ. [inner] : faces
  /// noyées seulement, ou sans elles; toutes par défaut.
  List<(int, int)> _runs(
    Set<String> hidden,
    bool glass, [
    Float32List? clip,
    bool? inner,
  ]) {
    final out = <(int, int)>[];
    for (final r in _scene!.ranges) {
      if (r.glass != glass || hidden.contains(r.host)) continue;
      if (inner != null && r.inner != inner) continue;
      if (_poses.isNotEmpty && _poses.containsKey(r.host)) continue;
      if (clip != null && !_inView(clip, r.low, r.high)) continue;
      if (out.isNotEmpty && out.last.$1 + out.last.$2 == r.first) {
        out.last = (out.last.$1, out.last.$2 + r.count);
      } else {
        out.add((r.first, r.count));
      }
    }
    return out;
  }

  /// Vantaux ouverts, chacun avec sa place.
  Map<String, Pose> _poses = const {};

  void _drawLeaves(gpu.RenderPass pass, bool glass, void Function(Pose) place) {
    if (_poses.isEmpty) return;
    for (final r in _scene!.ranges) {
      if (r.glass != glass) continue;
      final p = _poses[r.host];
      if (p == null) continue;
      place(p);
      _draw(pass, [(r.first, r.count)]);
    }
  }

  void _draw(gpu.RenderPass pass, List<(int, int)> runs) {
    for (final (first, count) in runs) {
      pass.bindIndexBuffer(
        gpu.BufferView(
          _index!.buffer,
          offsetInBytes: first * 4,
          lengthInBytes: count * 4,
        ),
        gpu.IndexType.int32,
      );
      pass.drawIndexed(count);
    }
  }

  /// Pièce où se trouve [eye], sinon la plus grande.
  int _roomFor(V3 eye) {
    final rooms = _scene!.rooms;
    var best = 0, size = 0.0;
    for (final (i, (lo, hi)) in rooms.indexed) {
      if (_scene!.closed &&
          eye.x > lo.x &&
          eye.x < hi.x &&
          eye.y > lo.y &&
          eye.y < hi.y &&
          eye.z > lo.z &&
          eye.z < hi.z) {
        return i;
      }
      final a = (hi.x - lo.x) * (hi.y - lo.y);
      if (a > size) (best, size) = (i, a);
    }
    return best;
  }

  /// Réglages d'une passe dont l'image sert longtemps (ombres, reflets) : pas
  /// dans [_host], réécrit quatre images plus tard même si la puce est en
  /// retard, ce qui fausserait l'image jusqu'au prochain changement.
  static gpu.BufferView _keep(ByteData d) => gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(d),
    offsetInBytes: 0,
    lengthInBytes: d.lengthInBytes,
  );

  /// Refait la sonde : les six faces, puis chaque niveau plus flou.
  void _probe(void Function(gpu.RenderPass, (V3, V3, V3)) draw) {
    final c = gpu.gpuContext, room = _room ??= _Room();
    for (final (k, side) in _Room.faces.indexed) {
      final cmd = c.createCommandBuffer();
      draw(
        cmd.createRenderPass(
          gpu.RenderTarget.singleColor(
            gpu.ColorAttachment(texture: room.steps.first, slice: k),
            depthStencilAttachment: gpu.DepthStencilAttachment(
              texture: room.depth,
              depthClearValue: 1,
            ),
          ),
        ),
        side,
      );
      cmd.submit();
    }
    void blur(gpu.Texture from, gpu.Texture to, int level, double wide) {
      for (final (k, side) in _Room.faces.indexed) {
        final cmd = c.createCommandBuffer();
        final (a, b, d) = side;
        const soft = gpu.MinMagFilter.linear;
        cmd.createRenderPass(
            gpu.RenderTarget.singleColor(
              gpu.ColorAttachment(texture: to, slice: k, mipLevel: level),
            ),
          )
          ..bindPipeline(_gpu._blur)
          ..bindVertexBuffer(_gpu._screen)
          ..bindUniform(
            _gpu._blur.fragmentShader.getUniformSlot('Side'),
            _keep(
              ByteData.sublistView(
                Float32List.fromList([
                  a.x, a.y, a.z, 0, //
                  b.x, b.y, b.z, 0,
                  d.x, d.y, d.z, wide,
                ]),
              ),
            ),
          )
          ..bindTexture(
            _gpu._blur.fragmentShader.getUniformSlot('from_map'),
            from,
            sampler: gpu.SamplerOptions(minFilter: soft, magFilter: soft),
          )
          ..draw(3);
        cmd.submit();
      }
    }

    const cones = [.004, .05, .11, .22, .42, .8];
    for (var k = 0; k < _Room.levels; k++) {
      final from = room.steps[math.max(0, k - 1)];
      blur(from, room.all, k, cones[k]);
      if (k > 0 && k < _Room.levels - 1) blur(from, room.steps[k], 0, cones[k]);
    }
  }

  /// Dessine la vue. [pace] : part du chemin que l'exposition parcourt;
  /// [level] : hauteur du plancher qui reflète; [poses] : vantaux ouverts, la
  /// même instance tant que rien ne bouge.
  ui.Image? render(
    TraceView v,
    int width,
    int height, {
    Set<String> hidden = const {},
    double pace = 1,
    double level = 0,
    Map<String, Pose> poses = const {},
  }) {
    final s = _scene;
    if (s == null || width < 1 || height < 1) return null;
    _poses = poses;
    final c = gpu.gpuContext;
    if (_targets.length > 1 && !_targets.containsKey((width, height))) {
      _targets.clear();
    }
    final t = _targets[(width, height)] ??= _Targets(width, height);
    final expo = _expose(v, width / height, pace);
    final fx = 2 * v.focal, fy = 2 * v.focal * width / height;
    // Assez près pour toucher un mur, assez loin pour l'horizon.
    final away = V3(
      math.max(0, math.max(s.low.x - v.eye.x, v.eye.x - s.high.x)),
      math.max(0, math.max(s.low.y - v.eye.y, v.eye.y - s.high.y)),
      math.max(0, math.max(s.low.z - v.eye.z, v.eye.z - s.high.z)),
    ).length;
    final near = math.max(.04, away * .4), far = 4000.0 + away;
    final p = far / (far - near);
    final lens = <double>[
      fx, 0, 0, 0, //
      0, fy, 0, 0,
      0, 0, p, 1,
      0, 0, -near * p, 0,
    ];
    final clip = _matrix(v.right, v.up, v.ahead, v.eye, lens);
    // Une face noyée dans un mur, vue par la tranche, n'a pas une profondeur
    // assez sûre : reculée d'un pixel, elle ne perce plus aux joints.
    final shy = [...lens]..[10] = p * (1 + 1 / (v.focal * width));
    final (shade, deep) = _sunView(s);
    final (power, sun) = s.sun;
    final echo = v.eye.z > level + .05;

    final (rooms, at) = (s.rooms, _roomFor(v.eye));
    final (low, high) = rooms.isEmpty ? (s.low, s.high) : rooms[at];
    final heart = V3(
      (low.x + high.x) / 2,
      (low.y + high.y) / 2,
      low.z + math.min(1.45, (high.z - low.z) * .6),
    );
    // Une sonde n'est possible que si la puce dessine dans les niveaux flous.
    final probed = c.doesSupportFramebufferRenderMipmap;

    ByteData view(Float32List clip, [Pose? pose]) => ByteData.sublistView(
      Float32List(52)
        ..setAll(0, clip)
        ..setAll(16, shade)
        ..setAll(32, [v.eye.x, v.eye.y, v.eye.z, mix.clamp(0, 1)])
        ..setAll(36, (pose ?? _still).matrix),
    );

    /// [side] : face de la sonde de reflets, au lieu de la vue.
    ByteData light(bool mirror, [(V3, V3, V3)? side]) {
      final warm = s.mood == Mood.evening ? (1, .62, .3) : (1, .94, .84);
      final a = side?.$1 ?? v.right * (1 / fx), b = side?.$2 ?? v.up * (1 / fy);
      final d = side?.$3 ?? v.ahead, e = side == null ? v.eye : heart;
      final flat = mirror || side != null;
      return ByteData.sublistView(
        Float32List.fromList([
          e.x, e.y, mirror ? 2 * level - e.z : e.z, //
          echo && side == null ? 1 : 0,
          sun.x, sun.y, sun.z, power,
          warm.$1.toDouble(), warm.$2, warm.$3, s.mood.index.toDouble(),
          expo.x, expo.y, expo.z, s.closed ? 1 : 0,
          side == null ? level : -1e6, flat ? 1 : 0, s.lamps ? 1 : 0,
          .006 / deep,
          a.x, a.y, a.z, mix.clamp(0, 1),
          b.x, b.y, b.z, side == null ? 0 : 1,
          d.x, d.y, d.z, probed && side == null ? 1 : 0,
          heart.x, heart.y, heart.z, s.closed && rooms.isNotEmpty ? 1 : 0,
          low.x, low.y, low.z, _mean,
          high.x, high.y, high.z, 0,
        ]),
      );
    }

    final solid = _runs(hidden, false);

    // Ombres : refaites seulement si la scène ou les murs escamotés changent.
    final map = _shadeMap ??= c.createTexture(
      gpu.StorageMode.devicePrivate,
      _shadeSize,
      _shadeSize,
    );
    final mapDepth = _shadeDepth ??= c.createTexture(
      gpu.StorageMode.deviceTransient,
      _shadeSize,
      _shadeSize,
      format: c.defaultDepthStencilFormat,
      enableShaderReadUsage: false,
    );
    final moved = !identical(_shadedPoses, poses);
    // Une porte vient de s'arrêter : les reflets de la pièce ont changé.
    if (!moved && _swinging) _stale = true;
    _swinging = moved;
    _shadedPoses = poses;
    if (power > 0 && (moved || !setEquals(_shaded, hidden)) ||
        _shaded == null) {
      // Un tampon par passe : deux passes dans le même font planter certains
      // pilotes (vérifié avec SwiftShader).
      final cmd = c.createCommandBuffer();
      final pass = cmd.createRenderPass(
        gpu.RenderTarget.singleColor(
          gpu.ColorAttachment(texture: map, clearValue: Vector4(1, 1, 1, 1)),
          depthStencilAttachment: gpu.DepthStencilAttachment(
            texture: mapDepth,
            depthClearValue: 1,
          ),
        ),
      );
      pass
        ..bindPipeline(_gpu._shade)
        ..setDepthWriteEnable(true)
        ..setDepthCompareOperation(gpu.CompareFunction.less)
        ..bindVertexBuffer(_vertices!)
        ..bindUniform(
          _gpu._shade.vertexShader.getUniformSlot('View'),
          _keep(view(clip)),
        );
      if (power > 0) {
        _draw(pass, solid);
        _drawLeaves(
          pass,
          false,
          (p) => pass.bindUniform(
            _gpu._shade.vertexShader.getUniformSlot('View'),
            _keep(view(clip, p)),
          ),
        );
      }
      cmd.submit();
      _shaded = {...hidden};
    }

    final blank = _noRoom ??= c.createTexture(
      gpu.StorageMode.devicePrivate,
      4,
      4,
      format: gpu.PixelFormat.r16g16b16a16Float,
      textureType: gpu.TextureType.textureCube,
    );
    void maps(gpu.RenderPass pass, gpu.Texture room) {
      final fs = _gpu._scene.fragmentShader;
      const soft = gpu.MinMagFilter.linear;
      final smooth = gpu.SamplerOptions(minFilter: soft, magFilter: soft);
      pass
        ..bindTexture(
          fs.getUniformSlot('before_map'),
          _mapBefore!,
          sampler: smooth,
        )
        ..bindTexture(
          fs.getUniformSlot('after_map'),
          _mapAfter!,
          sampler: smooth,
        )
        ..bindTexture(
          fs.getUniformSlot('room_map'),
          room,
          sampler: gpu.SamplerOptions(
            minFilter: soft,
            magFilter: soft,
            mipFilter: gpu.MipFilter.linear,
          ),
        );
    }

    void scene(gpu.RenderPass pass, bool mirror, [(V3, V3, V3)? side]) {
      final vs = _gpu._scene.vertexShader, fs = _gpu._scene.fragmentShader;
      gpu.BufferView put(ByteData d) =>
          side == null ? _host.emplace(d) : _keep(d);
      final lights = put(light(mirror, side));
      final lens2 = side == null
          ? clip
          : _matrix(side.$1, side.$2, side.$3, heart, const [
              1, 0, 0, 0, //
              0, 1, 0, 0,
              0, 0, 1.0001, 1,
              0, 0, -.050005, 0,
            ]);
      Float32List seen(List<double> lens) => mirror
          ? _matrix(
              V3(v.right.x, v.right.y, -v.right.z),
              V3(v.up.x, v.up.y, -v.up.z),
              V3(v.ahead.x, v.ahead.y, -v.ahead.z),
              V3(v.eye.x, v.eye.y, 2 * level - v.eye.z),
              lens,
            )
          : _matrix(v.right, v.up, v.ahead, v.eye, lens);
      final eye = mirror ? seen(lens) : lens2;
      const soft = gpu.MinMagFilter.linear;
      pass
        ..bindPipeline(_gpu._scene)
        ..setDepthWriteEnable(true)
        ..setDepthCompareOperation(gpu.CompareFunction.less)
        ..setColorBlendEnable(false)
        ..bindVertexBuffer(_vertices!)
        ..bindVertexBuffer(_before!, slot: 1)
        ..bindVertexBuffer(_after!, slot: 2)
        ..bindUniform(vs.getUniformSlot('View'), put(view(eye)))
        ..bindUniform(fs.getUniformSlot('Light'), lights)
        ..bindTexture(fs.getUniformSlot('shade_map'), map)
        ..bindTexture(
          fs.getUniformSlot('floor_map'),
          mirror || side != null ? map : t.echo,
          sampler: gpu.SamplerOptions(minFilter: soft, magFilter: soft),
        );
      maps(pass, side == null && probed ? _room!.all : blank);
      _draw(pass, _runs(hidden, false, eye, false));
      pass.bindUniform(
        vs.getUniformSlot('View'),
        put(view(side == null ? seen(shy) : eye)),
      );
      _draw(pass, _runs(hidden, false, eye, true));
      void place(Pose p) =>
          pass.bindUniform(vs.getUniformSlot('View'), put(view(eye, p)));
      _drawLeaves(pass, false, place);
      pass
        ..clearBindings()
        ..bindPipeline(_gpu._sky)
        ..setDepthWriteEnable(false)
        ..setDepthCompareOperation(gpu.CompareFunction.lessEqual)
        ..bindVertexBuffer(_gpu._screen)
        ..bindUniform(_gpu._sky.fragmentShader.getUniformSlot('Light'), lights)
        ..draw(3);
      final glass = _runs(hidden, true, eye);
      if (mirror || side != null || (glass.isEmpty && _poses.isEmpty)) return;
      pass
        ..clearBindings()
        ..bindPipeline(_gpu._scene)
        ..setColorBlendEnable(true)
        ..setColorBlendEquation(gpu.ColorBlendEquation())
        ..bindVertexBuffer(_vertices!)
        ..bindVertexBuffer(_before!, slot: 1)
        ..bindVertexBuffer(_after!, slot: 2)
        ..bindUniform(vs.getUniformSlot('View'), put(view(clip)))
        ..bindUniform(fs.getUniformSlot('Light'), lights)
        ..bindTexture(fs.getUniformSlot('shade_map'), map)
        ..bindTexture(fs.getUniformSlot('floor_map'), t.echo);
      maps(pass, probed ? _room!.all : blank);
      _draw(pass, glass);
      _drawLeaves(pass, true, place);
    }

    // Reflets : refaits quand on change de pièce ou que la lumière s'affine.
    if (probed && (_stale || _seen != at) && mix >= 1) {
      _seen = at;
      _stale = false;
      _probe((pass, side) => scene(pass, false, side));
    } else if (probed) {
      _room ??= _Room();
    }

    if (echo) {
      final cmd = c.createCommandBuffer();
      scene(
        cmd.createRenderPass(
          gpu.RenderTarget.singleColor(
            gpu.ColorAttachment(texture: t.echo),
            depthStencilAttachment: gpu.DepthStencilAttachment(
              texture: t.echoDepth,
              depthClearValue: 1,
            ),
          ),
        ),
        true,
      );
      cmd.submit();
    }
    final cmd = c.createCommandBuffer();
    final frame = t.surface.acquireNextFrame();
    scene(
      cmd.createRenderPass(
        gpu.RenderTarget.singleColor(
          gpu.ColorAttachment(
            texture: t.color,
            resolveTexture: frame.colorTexture,
            storeAction: gpu.StoreAction.multisampleResolve,
          ),
          depthStencilAttachment: gpu.DepthStencilAttachment(
            texture: t.depth,
            depthClearValue: 1,
          ),
        ),
      ),
      false,
    );
    frame.present(cmd);
    cmd.submit();
    _host.reset();
    return t.surface.currentImage;
  }
}
