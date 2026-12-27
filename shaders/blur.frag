#version 460 core
precision highp float;
// Floute une face de la sonde de reflets à partir du niveau précédent.
uniform Side {
  vec4 right;   // axes de la face; w : niveau lu
  vec4 up;
  vec4 ahead;   // w : ouverture du flou
} side;
uniform samplerCube from_map;
in vec2 v_at;
out vec4 color;
void main() {
  vec3 d = normalize(side.ahead.xyz + side.right.xyz * v_at.x + side.up.xyz * v_at.y);
  vec3 u = normalize(abs(d.z) < 0.9 ? cross(d, vec3(0.0, 0.0, 1.0)) : cross(d, vec3(1.0, 0.0, 0.0)));
  vec3 v = cross(d, u);
  vec3 s = vec3(0.0);
  float w = 0.0;
  for (int i = 0; i < 24; i++) {
    float r = sqrt((float(i) + 0.5) / 24.0), a = float(i) * 2.39996;
    float k = 1.0 - 0.7 * r * r;
    vec3 c = textureLod(from_map, d + (u * cos(a) + v * sin(a)) * r * side.ahead.w, side.right.w).rgb;
    // Une lampe nue ne doit pas laisser de points brillants.
    s += k * c / (1.0 + 0.15 * max(c.r, max(c.g, c.b)));
    w += k;
  }
  s /= w;
  color = vec4(s / max(1e-3, 1.0 - 0.15 * max(s.r, max(s.g, s.b))), 1.0);
}
