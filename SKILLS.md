# Skills du projet

Claude Code lit `.claude/skills`, Codex et les autres agents lisent `.agents/skills`. Les fichiers n'existent qu'une fois; le reste est fait de liens.

## Skills maison (`skills/`)
| Skill | Pour |
|---|---|
| `architectural-interior-design` | proportions, circulation, styles, implantation |
| `photorealistic-rendering` | rendu, exposition, bruit, inspection |
| `realistic-materials-pbr` | bois, tissu, céramique, métal, verre |
| `architectural-lighting` | jour, soir, nuit, luminaires |
| `paint-and-color-simulation` | palettes, finis, mur par mur, avant/après |
| `furniture-and-decoration` | meubles et objets aux dimensions réelles |
| `3d-mobile-optimization` | fluidité, poids, mémoire, essais |

En cas de contradiction, les règles de `CLAUDE.md`, puis les skills maison, passent avant les skills tiers.

## Skills tiers (`.agents/skills/`), copiés tels quels
| Origine | Version | Licence | Copiés |
|---|---|---|---|
| [EL4CTEO/blender-skills](https://github.com/EL4CTEO/blender-skills) | 2.1.2, commit `04fbfe6` | MIT | 17 sur 28 : core, scene-setup, pbr-materials, lighting-lookdev, rendering, camera-framing, compositing, geometry-nodes, hardsurface-modeling, retopology-uv, texture-baking, environment-kits, weather-fx, export-pipelines, game-optimization, asset-qa, pipeline-automation |
| [CloudAI-X/threejs-skills](https://github.com/CloudAI-X/threejs-skills) | commit `9dd1234`, vise three r188 | MIT | 14 sur 18 : fundamentals, geometry, materials, lighting, textures, animation, loaders, shaders, postprocessing, interaction, performance, react-three-fiber, asset-pipeline, webxr |

Inspection avant copie : aucun crochet automatique, aucun accès réseau, aucune consigne suspecte. Les scripts Blender ne lancent que Blender. Les skills Three.js sont du texte seul.

Mise à jour : relire les changements du nouveau commit, recopier, puis changer la version ci-dessus. Ne pas modifier les copies.

## Compatibilité
| Outil | Exige | Constat |
|---|---|---|
| Skills Blender 2.1.2 | Blender 5.2 LTS ou 5.3 | module `bpy` 5.2.6 utilisé ici. **Blender 5 n'existe pas pour Mac Intel** : sur un tel Mac, rester en 4.5 LTS et prendre ces skills comme conseils, sans leurs scripts |
| Skills Three.js | three 0.188 | version fixée dans `tool/studio/web` |
| [MCP for Blender](https://github.com/ahujasid/mcp-for-blender) | Blender 3.0 ou plus, `uv` | essayé avec Blender 4.5.17. Licence GPL-3.0 : outil externe, jamais intégré à l'application |

## Installer ailleurs
```bash
# Claude Code
/plugin marketplace add EL4CTEO/blender-skills
/plugin install blender-agent-skills@blender-agent-skills
claude mcp add blender -e BLENDER_MCP_SAFE_MODE=1 -e DISABLE_TELEMETRY=true -- uvx mcp-for-blender
# Codex
codex plugin marketplace add EL4CTEO/blender-skills
codex plugin add blender-agent-skills@blender-agent-skills
codex mcp add blender --env BLENDER_MCP_SAFE_MODE=1 --env DISABLE_TELEMETRY=true -- uvx mcp-for-blender
# Module Blender, une fois
uvx mcp-for-blender install-addon
```
Vérifier d'abord ce qui est déjà installé (`codex plugin marketplace list`, `codex mcp list`) pour éviter les doublons.
