#version 460 core
precision highp float;
// Profondeur sur 24 bits : tous les appareils savent dessiner en RGBA8.
in float v_depth;
out vec4 color;
void main() {
  vec3 e = fract(clamp(v_depth, 0.0, 0.99999) * vec3(1.0, 255.0, 65025.0));
  color = vec4(e - e.yzz * vec3(1.0 / 255.0, 1.0 / 255.0, 0.0), 1.0);
}
