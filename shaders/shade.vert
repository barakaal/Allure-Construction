#version 460 core
uniform View {
  mat4 clip;
  mat4 shade;
  vec4 eye;
  mat4 pose;
} view;
in vec3 position;
out float v_depth;
void main() {
  gl_Position = view.shade * (view.pose * vec4(position, 1.0));
  v_depth = gl_Position.z;
}
