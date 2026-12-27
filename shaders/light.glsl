// Réglages communs au ciel et aux surfaces.
uniform Light {
  vec4 eye;       // œil (xyz), reflet au sol disponible
  vec4 sun;       // direction (xyz) et force
  vec4 warm;      // couleur du soleil (rgb), ambiance : 0 jour, 1 soir, 2 nuit
  vec4 expo;      // exposition et balance des blancs (rgb), scène fermée
  vec4 floor_;    // hauteur du sol reflété, passe de reflet, lampes, pas d'ombre
  vec4 right;     // axes de l'image, à l'échelle du champ; fondu des lumières
  vec4 up;        // w : lumière brute, sans développement (sonde de reflets)
  vec4 ahead;     // w : sonde de reflets prête
  vec4 probe;     // centre de la sonde
  vec4 low;       // boîte de la pièce qu'elle voit
  vec4 high;
} light;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float a = hash(i), b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0)), d = hash(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Trois octaves : assez pour l'œil, léger pour la puce.
float fbm(vec2 p) {
  float s = 0.571 * noise(p);
  p = p * 2.03 + vec2(17.1, 9.7);
  s += 0.286 * noise(p);
  p = p * 2.01 + vec2(9.7, 17.1);
  return s + 0.143 * noise(p);
}

vec3 sky(vec3 d, bool detail) {
  if (light.warm.w > 1.5) {
    return (d.z > 0.0 ? 0.012 : 0.004) * vec3(0.5, 0.7, 1.4);
  }
  bool evening = light.warm.w > 0.5;
  if (d.z < 0.0) return vec3(0.5, 0.48, 0.42) * (evening ? 0.1 : 0.3);
  float h = 1.0 - d.z;
  h *= h;
  h *= h;
  vec3 c;
  if (evening) {
    float s = max(0.0, dot(d, light.sun.xyz));
    float g = s * s * s * h;
    c = vec3(0.16 + 0.75 * h + 0.7 * g, 0.2 + 0.4 * h + 0.25 * g, 0.42 + 0.22 * h);
  } else {
    c = vec3(0.38 + 0.56 * h, 0.54 + 0.42 * h, 0.86 + 0.14 * h);
  }
  if (!detail) return c;
  if (d.z > 0.02) {
    vec2 u = d.xy / (d.z + 0.12) * 1.6;
    float a = clamp((fbm(u) - 0.5) * 3.4, 0.0, 1.0) * min(1.0, d.z * 6.0);
    vec3 w = evening ? vec3(0.82, 0.56, 0.52) : vec3(1.35, 1.35, 1.38);
    c = mix(c, w, a * 0.8);
  }
  if (d.z < 0.11) {
    // Lisière d'arbres au loin, voilée par la distance.
    vec2 q = normalize(d.xy);
    float top = 0.012 + 0.055 * fbm(q * 5.0 + vec2(3.0, 7.0)) + 0.02 * fbm(q * 60.0);
    float k = (evening ? 0.28 : 0.8) * (0.8 + 0.4 * noise(vec2(q.x * 90.0, d.z * 160.0)));
    vec3 t = vec3(0.16, 0.22, 0.15) * k + c * vec3(0.07, 0.08, 0.1);
    c = mix(t, c, smoothstep(top - 0.002, top + 0.002, d.z));
  }
  return c;
}

float curve(float x) {
  return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

// Même développement que l'image calculée (tracer.dart).
vec3 develop(vec3 c) {
  if (light.up.w > 0.5) return min(c, vec3(60.0));
  c *= light.expo.rgb;
  float y = dot(c, vec3(0.2126, 0.7152, 0.0722));
  float g = curve(y);
  vec3 v = vec3(curve(c.r), curve(c.g), curve(c.b));
  vec3 l = clamp(c / max(y, 1e-6) * g, 0.0, 1.0);
  v = 0.55 * v + 0.45 * mix(l, vec3(g), 0.25);
  vec3 lo = v * 12.92, hi = 1.055 * pow(max(v, vec3(1e-5)), vec3(1.0 / 2.4)) - 0.055;
  v = mix(hi, lo, step(v, vec3(0.0031308)));
  return v + (hash(gl_FragCoord.xy) - 0.5) / 255.0;
}
