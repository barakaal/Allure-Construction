#version 460 core
precision highp float;
#include "light.glsl"
uniform sampler2D shade_map;
uniform sampler2D floor_map;
uniform sampler2D before_map;   // carte de lumière des grandes faces
uniform sampler2D after_map;
uniform samplerCube room_map;   // ce que voit le centre de la pièce

centroid in vec3 v_at;
centroid in vec3 v_normal;
centroid in vec2 v_uv;
centroid in vec3 v_color;
in vec3 v_kind;
centroid in vec3 v_light;
centroid in vec3 v_shade;
in vec4 v_clip;
out vec4 color;

vec3 tint;
vec3 soft;     // lumière indirecte reçue ici
float rough, coat, relief;
// Taille d'un pixel dans la trame : les motifs trop fins s'effacent au lieu
// de scintiller.
float px;

float fine(float period) { return clamp(1.4 - 2.2 * px / period, 0.0, 1.0); }
// Trait de largeur w au bord d, adouci sur un pixel.
float line(float d, float w) {
  return clamp((w - d) / max(px, 1e-5) + 0.5, 0.0, 1.0) * clamp(2.0 * w / max(px, 1e-5), 0.0, 1.0);
}

void grain(vec2 p, float seed, float strong) {
  // Cernes serrés d'un côté, étirés dans le sens du fil; fibres et pores.
  float w = fbm(vec2(p.x * 0.9 + seed * 7.3, p.y * 6.0 + seed * 3.1));
  float t = fract(p.y * 30.0 + w * 6.0 + seed);
  float ring = mix(0.33, t < 0.82 ? t * t / 0.6724 : (1.0 - t) / 0.18, fine(0.03));
  float f = mix(0.5, noise(vec2(p.x * 9.0 + seed, p.y * 420.0)), fine(0.0035));
  float pore = clamp((noise(vec2(p.x * 26.0, p.y * 900.0 + seed)) - 0.66) * 5.0, 0.0, 1.0) * fine(0.002);
  float k = 1.0 - strong * (0.2 * ring * (0.35 + w) + 0.16 * (f - 0.5) + 0.16 * pore + 0.2 * (w - 0.45));
  tint *= k * vec3(1.0, 1.0 - 0.05 * strong * ring, 1.0 - 0.1 * strong * ring);
  relief += (f - 0.5) * 0.00006 * strong;
}

void painting(vec2 p, float seed) {
  vec3 c = vec3(0.86, 0.78, 0.66);
  float cx = 0.3 + 0.4 * hash(vec2(seed, 1.0));
  vec2 d = p - vec2(cx, 0.7);
  if (dot(d, d) < 0.012) c = mod(seed, 2.0) < 0.5 ? vec3(0.76, 0.24, 0.1) : vec3(0.86, 0.52, 0.18);
  for (int i = 0; i < 4; i++) {
    float f = float(i);
    float h = 0.62 - f * 0.15 + 0.22 * (fbm(vec2(p.x * (1.6 + f) + seed + f * 9.0, f * 5.0)) - 0.5);
    float w = mod(seed + f * 2.0 + 1.0, 6.0);
    vec3 q = w < 0.5 ? vec3(0.76, 0.24, 0.1)
        : w < 1.5 ? vec3(0.86, 0.52, 0.18)
        : w < 2.5 ? vec3(0.12, 0.27, 0.33)
        : w < 3.5 ? vec3(0.05, 0.12, 0.2)
        : w < 4.5 ? vec3(0.62, 0.42, 0.3) : vec3(0.3, 0.4, 0.28);
    if (p.y < h) c = q;
  }
  tint = c * (0.85 + 0.3 * fbm(p * vec2(40.0, 9.0)));
}

void surface(int m, vec2 p, float seed, float pitch) {
  tint = v_color;
  relief = 0.0;
  rough = 0.5;
  coat = 1.0;
  if (m == 0) { // peinture
    rough = 0.55; coat = 0.35;
    relief = noise(p * 260.0) * 0.00006;
  } else if (m == 1) { // laque
    rough = 0.22;
  } else if (m == 2) { // bois
    rough = 0.3; coat = 0.8;
    grain(p, seed, 1.0);
  } else if (m == 3 || m == 27) { // tissu, abat-jour éteint
    coat = 0.0;
    // Fils de chaîne et de trame, un peu irréguliers.
    float k = fine(0.003);
    float a = mix(0.5, noise(vec2(p.x * 90.0 + seed, p.y * 760.0)), k);
    float c = mix(0.5, noise(vec2(p.x * 760.0, p.y * 90.0 + seed)), k);
    float w = sin(p.x * 1900.0) * sin(p.y * 1900.0) * clamp(1.2 - px / 0.0008, 0.0, 1.0);
    tint *= 0.82 + 0.16 * a + 0.16 * c + 0.06 * noise(p * 9.0) + 0.07 * w;
    relief = (a + c) * 0.00022 + w * 0.00012;
  } else if (m == 4) { // tapis
    coat = 0.0;
    float a = mix(0.5, noise(p * 170.0), fine(0.006));
    tint *= 0.6 + 0.5 * a + 0.2 * fbm(p * 4.0);
    relief = a * 0.003;
  } else if (m == 5) { // métal
    rough = 0.2;
  } else if (m == 6) { // céramique
    rough = 0.05;
  } else if (m == 7) { // pierre
    rough = 0.12;
    float a = fbm(p * 3.0 + seed);
    float v = 1.0 - abs(2.0 * fbm(p * 1.7 + vec2(4.0, seed)) - 1.0);
    tint *= 0.88 + 0.16 * a - 0.26 * pow(v, 14.0);
    tint *= 0.96 + 0.08 * mix(0.5, hash(floor(p * 500.0)), fine(0.002));
  } else if (m == 10) { // feuille
    rough = 0.35; coat = 0.5;
    float id = floor(p.x), y = abs(p.y);
    // Nervures claires et teinte propre à chaque feuille.
    float vein = max(0.0, 1.0 - y * 14.0) + 0.35 * max(0.0, sin(((p.x - id) * 9.0 - y * 1.6) * 6.28) - 0.8);
    tint *= 0.78 + 0.4 * hash(vec2(seed, id)) + 0.35 * vein;
  } else if (m == 11 || m == 18) { // lames
    float w = m == 11 ? 0.14 : pitch;
    vec2 q = m == 11 ? p : p.yx;
    float row = floor(q.y / w);
    float shift = q.x / 1.8 + hash(vec2(row, 7.0 + seed));
    float col = floor(shift);
    float k = row * 31.0 + col;
    grain(vec2(q.x + hash(vec2(k, 3.0)) * 9.0, q.y - row * w + hash(vec2(k, 5.0))), mod(k, 64.0), 0.9);
    tint *= 0.82 + 0.3 * hash(vec2(k, 11.0));
    float e = min(q.y - row * w, (row + 1.0) * w - q.y);
    if (m == 11) e = min(e, min(shift - col, col + 1.0 - shift) * 1.8);
    float deep = m == 11 ? 0.0014 : 0.004;
    tint *= 1.0 - 0.6 * line(e, deep);
    rough = m == 11 ? 0.27 : 0.6;
    coat = m == 11 ? 0.9 : 0.3;
  } else if (m == 13) { // chevron
    float col = floor(p.x / 0.42);
    float x = p.x - col * 0.42;
    bool even = mod(col, 2.0) < 0.5;
    float a = even ? p.y + x : p.y - x + 0.42;
    float row = floor(a / 0.13);
    float k = row * 17.0 + col;
    grain(vec2((even ? x - p.y : x + p.y) * 0.7 + hash(vec2(k, 3.0)) * 5.0, a - row * 0.13 + k), mod(k, 64.0), 0.9);
    tint *= 0.8 + 0.32 * hash(vec2(k, 11.0));
    float e = min(min(a - row * 0.13, (row + 1.0) * 0.13 - a) * 0.7, min(x, 0.42 - x));
    tint *= 1.0 - 0.55 * line(e, 0.0014);
    rough = 0.27;
  } else if (m == 12) { // carreaux
    vec2 i = floor(p / pitch);
    vec2 f = p - i * pitch;
    float e = min(min(f.x, pitch - f.x), min(f.y, pitch - f.y));
    float j = line(e, 0.0018);
    tint *= 0.9 + 0.08 * hash(i) + 0.1 * fbm(p * 5.0 + i * 3.0);
    tint = mix(tint, vec3(0.42), j);
    rough = mix(0.1, 0.8, j);
    coat = 1.0 - j;
    relief = -max(0.0, 0.005 - e) * 0.25;
  } else if (m == 14) { // béton
    rough = 0.4; coat = 0.5;
    tint *= 0.78 + 0.4 * fbm(p * 1.5) + 0.05 * mix(0.5, noise(p * 90.0), fine(0.011));
  } else if (m == 15 || m == 16) { // briques, blocs
    bool block = m == 16;
    float h = block ? 0.19 : 0.067, l = block ? 0.42 : 0.21;
    float row = floor(p.y / h);
    float sh = p.x + (mod(row, 2.0) < 0.5 ? 0.0 : l * 0.5) + (block ? hash(vec2(row, 2.0)) * l : 0.0);
    float col = floor(sh / l);
    float e = min(min(p.y - row * h, (row + 1.0) * h - p.y), min(sh - col * l, (col + 1.0) * l - sh));
    float n = mix(0.5, fbm(p * 45.0), fine(0.022));
    float j = line(e, 0.005);
    tint *= 0.68 + 0.42 * hash(vec2(row, col)) + 0.3 * (n - 0.5);
    tint = mix(tint, vec3(0.4 + 0.1 * n), j);
    relief = n * 0.002 - max(0.0, 0.009 - e) * 0.5;
    rough = 0.8; coat = 0.1;
  } else if (m == 17) { // clin
    float f = fract(p.y / pitch);
    rough = 0.5; coat = 0.4;
    float e = (1.0 - f) * pitch;
    tint *= 1.0 - 0.5 * line(e, 0.007);
    tint *= 0.96 + 0.08 * fbm(p * vec2(2.0, 60.0));
  } else if (m == 19) { // bardeaux
    float row = floor(p.y / pitch), l = pitch * 1.6;
    float sh = p.x + hash(vec2(row, 5.0)) * l;
    float col = floor(sh / l);
    float f = p.y - row * pitch, g = sh - col * l;
    coat = 0.05; rough = 0.9;
    tint *= 0.68 + 0.5 * hash(vec2(row, col)) + 0.3 * mix(0.0, noise(p * 300.0) - 0.5, fine(0.0035));
    tint *= 1.0 - 0.5 * max(line(f, 0.07 * pitch), line(g, 0.03 * l));
  } else if (m == 20) { // tôle à joints
    float f = fract(p.x / pitch) * pitch;
    rough = 0.3; coat = 2.0;
    tint *= 1.0 + 0.25 * line(abs(f - 0.0075), 0.0075) - 0.45 * line(abs(f - 0.0225), 0.0075);
  } else if (m == 21) { // herbe
    coat = 0.0;
    float a = fbm(p * 0.35);
    float b = mix(0.5, noise(p * 70.0), fine(0.014));
    float c = mix(0.5, noise(p * vec2(23.0, 31.0)), fine(0.04));
    tint = vec3(0.05, 0.072, 0.026) + a * vec3(0.045, 0.04, 0.01) + b * vec3(0.03, 0.038, 0.018);
    tint *= 0.75 + 0.5 * c;
    relief = b * 0.006;
  } else if (m == 22) { // miroir
    rough = 0.0;
  } else if (m == 23) { // écran
    rough = 0.06;
    tint *= 0.12;
  } else if (m == 24) { // toile
    coat = 0.1;
    painting(p, seed);
  } else if (m == 25) { // eau
    rough = 0.02;
    relief = fbm(p * 5.0) * 0.004;
  } else if (m == 26) { // crépi
    coat = 0.1;
    tint *= 0.94 + 0.1 * noise(p * 3.0);
    relief = mix(0.5, noise(p * 60.0), fine(0.016)) * 0.0016;
  }
}

// Pente de la surface vue du soleil, pour ne pas s'ombrer elle-même.
vec2 lean() {
  vec3 a = dFdx(v_shade), b = dFdy(v_shade);
  float d = a.x * b.y - a.y * b.x;
  if (abs(d) < 1e-14) return vec2(0.0);
  return clamp(vec2(b.y * a.z - a.y * b.z, a.x * b.z - b.x * a.z) / d, -4.0, 4.0);
}

float depthAt(vec2 p) {
  return dot(texture(shade_map, p).rgb, vec3(1.0, 1.0 / 255.0, 1.0 / 65025.0));
}

float lit(vec2 at, float z) { return step(z, depthAt(at)); }

// Ombre douce : seize points de la carte, pesés pour glisser sans grain.
float sunlit(vec3 n, vec2 tilt) {
  vec3 q = v_shade;
  if (max(abs(q.x), abs(q.y)) > 0.995 || q.z > 0.999) return 1.0;
  vec2 c = (vec2(q.x, -q.y) * 0.5 + 0.5) * 2048.0 - 0.5;
  vec2 i = floor(c), f = c - i;
  float slope = clamp(1.0 - abs(dot(n, light.sun.xyz)), 0.0, 1.0);
  float z = q.z - light.floor_.w * (1.0 + 2.0 * slope);
  // Profondeur du plan de la surface, d'un point de la carte au suivant.
  vec2 g = tilt * vec2(1.0, -1.0) * 2.0 / 2048.0;
  #define TAP(x, y) lit((i + vec2(x, y) + 0.5) / 2048.0, z + dot(vec2(x, y) - f, g))
  float a = TAP(-1.0, -1.0), b = TAP(2.0, -1.0), d = TAP(-1.0, 2.0), e = TAP(2.0, 2.0);
  // Tout au soleil ou tout à l'ombre : inutile d'insister.
  float s = a + b + d + e;
  if (s < 0.5 || s > 3.5) {
    float m = TAP(0.0, 0.0) + TAP(1.0, 1.0);
    if (abs(m - s * 0.5) < 0.5) return s * 0.25;
  }
  vec4 x = vec4(1.0 - f.x, 1.0, 1.0, f.x), y = vec4(1.0 - f.y, 1.0, 1.0, f.y);
  float t = y.x * (x.x * a + TAP(0.0, -1.0) + TAP(1.0, -1.0) + x.w * b);
  t += x.x * TAP(-1.0, 0.0) + TAP(0.0, 0.0) + TAP(1.0, 0.0) + x.w * TAP(2.0, 0.0);
  t += x.x * TAP(-1.0, 1.0) + TAP(0.0, 1.0) + TAP(1.0, 1.0) + x.w * TAP(2.0, 1.0);
  t += y.w * (x.x * d + TAP(0.0, 2.0) + TAP(1.0, 2.0) + x.w * e);
  return smoothstep(0.0, 1.0, t / 9.0);
}

// Ce que la pièce renvoie dans la direction r, plus flou si c'est rugueux. La
// sonde est au centre : on vise le point du mur que le rayon touche vraiment.
vec3 around(vec3 r, float rough) {
  vec3 a = (light.high.xyz - v_at) / r, b = (light.low.xyz - v_at) / r;
  vec3 m = max(a, b);
  float t = max(0.0, min(m.x, min(m.y, m.z)));
  // Hors de la pièce sondée, la direction seule compte.
  vec3 out_ = max(light.low.xyz - v_at, v_at - light.high.xyz);
  float in_ = 1.0 - smoothstep(0.0, 0.3, max(out_.x, max(out_.y, out_.z)));
  vec3 d = mix(r, normalize(v_at + r * t - light.probe.xyz), light.probe.w * in_);
  return textureLod(room_map, d, sqrt(rough) * 5.5).rgb;
}

void main() {
  bool echo = light.floor_.y > 0.5;
  if (echo && v_at.z < light.floor_.x + 0.004) discard;
  int m = int(v_kind.x + 0.5);
  soft = v_light;
  if (v_light.z < -0.5) {
    soft = mix(textureLod(before_map, v_light.xy, 0.0).rgb, textureLod(after_map, v_light.xy, 0.0).rgb, light.right.w);
  }
  vec3 view = v_at - light.eye.xyz;
  float far = length(view);
  view /= far;
  vec3 n = normalize(v_normal);
  if (dot(n, view) > 0.0) n = -n;

  if (m == 8) { // vitrage
    float c = 1.0 - abs(dot(n, view));
    float f = 0.05 + 0.95 * c * c * c * c * c;
    vec3 r = reflect(view, n);
    vec3 s = sky(r, false) * (light.expo.w > 0.5 ? 0.35 : 1.0);
    float a = clamp(f + 0.05, 0.0, 1.0);
    color = vec4(develop(s) * a, a);
    return;
  }
  if (m == 9 || (m == 27 && light.floor_.z > 0.5)) { // source lumineuse
    float l = light.floor_.z > 0.5 ? (light.warm.w < 0.5 ? 2.2 : 1.9) : 0.7;
    if (m == 27) {
      // Abat-jour allumé : plus clair à hauteur de l'ampoule et de face.
      float h = v_uv.x - 0.45, c = abs(dot(n, view));
      vec2 q = v_uv * vec2(260.0, 900.0);
      float thread = mix(1.0, 0.94 + 0.12 * noise(q), clamp(1.4 - 2.2 * max(length(dFdx(q)), length(dFdy(q))), 0.0, 1.0));
      l *= (0.3 + 0.75 * exp(-h * h * 9.0)) * (0.62 + 0.38 * c) * thread;
    }
    color = vec4(develop(v_color * l), 1.0);
    return;
  }

  vec2 dx = dFdx(v_uv), dy = dFdy(v_uv);
  px = max(length(dx), length(dy));
  surface(m, v_uv, v_kind.y, v_kind.z);
  if (relief != 0.0 && !echo) {
    // Pente du relief d'un pixel à l'autre.
    vec3 px3 = dFdx(v_at), py3 = dFdy(v_at);
    vec3 r1 = cross(py3, n), r2 = cross(n, px3);
    float det = dot(px3, r1);
    vec3 g = sign(det) * (dFdx(relief) * r1 + dFdy(relief) * r2);
    float k = clamp(1.0 - far / 14.0, 0.0, 1.0);
    // Une arête du relief ne doit pas retourner la surface.
    g *= min(1.0, 0.7 * abs(det) / max(length(g), 1e-20));
    vec3 b = abs(det) * n - g * k;
    if (dot(b, b) > 1e-20) n = normalize(b);
  }
  tint = clamp(tint, 0.0, 0.92);

  vec3 e = soft;
  float c = max(0.02, -dot(n, view));
  vec2 tilt = lean();
  if (light.sun.w > 0.0) {
    float s = dot(n, light.sun.xyz);
    if (s > 0.0) e += light.sun.w * s * light.warm.rgb * sunlit(n, tilt);
    // Une feuille à contre-jour laisse passer un vert plus jaune.
    else if (m == 10) e += light.sun.w * -s * 0.45 * light.warm.rgb * vec3(1.1, 1.0, 0.5) * sunlit(-n, tilt);
  }

  // Ce que la surface reflète : le ciel si elle le voit, sinon la pièce.
  vec3 r = reflect(view, n);
  vec3 open = sky(vec3(r.xy, max(r.z, 0.02)), false);
  float seen = clamp(dot(soft, vec3(0.7)) - 0.35, 0.0, 1.0);
  if (light.expo.w > 0.5) seen *= 0.4;
  float shine = 1.0 - rough;
  vec3 room = soft * (0.55 + 0.35 * r.z + 0.25 * shine * noise(r.xy * 4.0 + r.z * 3.0));
  vec3 echoed = mix(room, r.z > 0.0 ? open : room, seen);
  if (light.ahead.w > 0.5) {
    // Un recoin sombre reçoit aussi moins de reflets.
    float hush = clamp(dot(soft, vec3(0.2126, 0.7152, 0.0722)) / max(light.low.w, 1e-4), 0.0, 1.0);
    echoed = around(r, rough) * mix(0.35, 1.0, hush);
  }

  bool metal = m == 5 || m == 22;
  // Un métal brossé mêle tout ce qui l'entoure : il garde peu du bleu du ciel.
  if (metal && light.ahead.w < 0.5) echoed = mix(vec3(dot(echoed, vec3(0.3, 0.55, 0.15))), echoed, 0.35);
  bool ground = !echo && light.eye.w > 0.5 && n.z > 0.95 && abs(v_at.z - light.floor_.x) < 0.012;
  float a = 1.0 - c;
  float f = coat * (0.04 + 0.96 * a * a * a * a * a * (1.0 - rough * 0.8));
  vec3 done;
  if (metal) {
    // À contre-jour, tout métal blanchit.
    done = mix(tint, vec3(0.9), a * a * a * a * a) * echoed;
  } else {
    done = tint * e * (1.0 - clamp(f, 0.0, 1.0)) + echoed * f;
    // Duvet des tissus : un voile clair aux contours.
    if (m == 3 || m == 4 || m == 27) done += (0.35 * tint + 0.02) * soft * a * a * a;
    if (light.sun.w > 0.0 && rough < 0.6) {
      float h = max(0.0, dot(r, light.sun.xyz));
      done += light.warm.rgb * light.sun.w * pow(h, 8.0 / (rough * rough + 0.01)) * f * 0.6 * clamp(dot(e - soft, vec3(1.0)), 0.0, 1.0);
    }
  }
  // Vu d'une pièce, le dehors est retenu, comme sur une photo bien exposée.
  if (light.expo.w > 0.5 && m == 21) done *= 0.3;
  done = develop(done);
  if (ground && coat > 0.2) {
    // Reflet de la pièce dans le plancher, flouté par sa rugosité.
    vec2 q = v_clip.xy / v_clip.w * vec2(0.5, -0.5) + 0.5 + (n.xy * 0.03);
    float w = 0.0015 + rough * rough * 0.12 / max(1.0, far);
    vec3 s = vec3(0.0);
    float t0 = hash(gl_FragCoord.xy) * 6.2832;
    for (int i = 0; i < 6; i++) {
      float t = t0 + float(i) * 2.39996;
      s += texture(floor_map, q + vec2(cos(t), 1.6 * sin(t)) * w * sqrt((float(i) + 0.5) / 6.0)).rgb;
    }
    s /= 6.0;
    float k = coat * (0.05 + 0.75 * a * a * a) * shine;
    done = mix(done, max(done * 0.55, s), clamp(k, 0.0, 0.6));
  }
  color = vec4(done, 1.0);
}
