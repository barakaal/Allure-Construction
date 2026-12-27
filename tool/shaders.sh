#!/bin/sh
# Compile les shaders du mode réel pour Vulkan, Metal et OpenGL ES.
# À relancer après toute modification de shaders/ ou un changement de Flutter.
set -e
cd "$(dirname "$0")/.."
root=${FLUTTER_ROOT:-$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")}
engine=$(ls "$root"/bin/cache/artifacts/engine/*/impellerc | head -1)
out=${1:-assets/shaders/real.shaderbundle}
"$engine" --gles-language-version=300 --sl="$out" --include=shaders \
  --include="$(dirname "$engine")/shader_lib" --shader-bundle='{
  "SceneVertex":{"type":"vertex","file":"shaders/scene.vert"},
  "SceneFragment":{"type":"fragment","file":"shaders/scene.frag"},
  "ShadeVertex":{"type":"vertex","file":"shaders/shade.vert"},
  "ShadeFragment":{"type":"fragment","file":"shaders/shade.frag"},
  "BlurVertex":{"type":"vertex","file":"shaders/blur.vert"},
  "BlurFragment":{"type":"fragment","file":"shaders/blur.frag"},
  "SkyVertex":{"type":"vertex","file":"shaders/sky.vert"},
  "SkyFragment":{"type":"fragment","file":"shaders/sky.frag"}}'
