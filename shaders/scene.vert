#version 460 core
// Scène réaliste : déplie les sommets de RealMesh (voir real_mesh.dart).
uniform View {
  mat4 clip;      // monde -> écran
  mat4 shade;     // monde -> carte d'ombre
  vec4 eye;       // œil (xyz), fondu de l'ancienne à la nouvelle lumière
  mat4 pose;      // place d'un vantail ouvert, sinon l'identité
} view;

in vec3 position;
in float fold;
in vec2 uv;
in vec3 matter;   // couleur repliée, matière + 32 x variante, pas
in vec3 before;
in vec3 after;

centroid out vec3 v_at;
centroid out vec3 v_normal;
centroid out vec2 v_uv;
centroid out vec3 v_color;
out vec3 v_kind;
centroid out vec3 v_light;
centroid out vec3 v_shade;
out vec4 v_clip;

void main() {
  vec4 at = view.pose * vec4(position, 1.0);
  gl_Position = view.clip * at;
  v_clip = gl_Position;
  v_at = at.xyz;
  float hi = floor(fold / 4096.0);
  vec2 f = vec2(fold - hi * 4096.0, hi) / 2047.0 - 1.0;
  vec3 n = vec3(f, 1.0 - abs(f.x) - abs(f.y));
  if (n.z < 0.0) {
    n.xy = (1.0 - abs(n.yx)) * vec2(n.x < 0.0 ? -1.0 : 1.0, n.y < 0.0 ? -1.0 : 1.0);
  }
  v_normal = normalize(mat3(view.pose) * n);
  v_uv = uv;
  float b = floor(matter.x / 65536.0);
  float g = floor((matter.x - b * 65536.0) / 256.0);
  vec3 c = vec3(matter.x - b * 65536.0 - g * 256.0, g, b) / 255.0;
  v_color = c * c;
  float seed = floor(matter.y / 32.0);
  v_kind = vec3(matter.y - seed * 32.0, seed, matter.z);
  v_light = mix(before, after, view.eye.w);
  v_shade = (view.shade * at).xyz;
}
