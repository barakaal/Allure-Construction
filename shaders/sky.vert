#version 460 core
in vec2 position;
out vec2 v_at;
void main() {
  v_at = position;
  gl_Position = vec4(position, 1.0, 1.0); // derrière tout le reste
}
