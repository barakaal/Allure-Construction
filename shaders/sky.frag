#version 460 core
precision highp float;
#include "light.glsl"
in vec2 v_at;
out vec4 color;
void main() {
  vec3 d = normalize(light.ahead.xyz + light.right.xyz * v_at.x + light.up.xyz * v_at.y);
  if (light.floor_.y > 0.5) d.z = -d.z;
  vec3 c = sky(d, true);
  // Dehors est bien plus clair que la pièce : on le retient un peu.
  if (light.expo.w > 0.5) c *= 0.35;
  color = vec4(develop(c), 1.0);
}
