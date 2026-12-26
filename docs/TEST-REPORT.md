# Rapport d'essais 3D — 2026-12-26 (en cours)

## Outils
| Essai | Résultat |
|---|---|
| Module `bpy` 5.2.6, Cycles sur processeur | fonctionne |
| Carte graphique, serveur Ubuntu, stockage réseau | **Non testé** : non accessibles |
| MCP for Blender avec Blender 4.5.17 | connexion, création d'objet, matière, lumière, caméra et rendu acceptés; écoute sur `127.0.0.1` seulement; script système refusé par le mode sécurisé |
| Même essai, aspect de la matière | **Non prouvé** : l'objet était caché par le cube de départ dans l'image; l'essai n'a pas été refait |
| Contrôles des skills Blender (`qa_check`, `scene_audit`) | fonctionnent; restent signalés des contacts sans effet visible (coins de coussins, tapis et filets) |

## Rendus (1280 × 800, 96 échantillons, processeur à 4 cœurs)
| Image | Temps | Inspection |
|---|---|---|
| `renders/jour_blanc_chene_salon.jpg` | 248 s | regardée |
| `renders/nuit_blanc_chene_salon.jpg` | 417 s | regardée |
| `renders/jour_sauge_chene_salon.jpg` | 355 s | regardée |
| Bleu nuit, noyer, grès, détail du canapé | en calcul | — |

D'autres calculs tournaient en même temps : ces temps sont des maximums. Ces images précèdent les corrections marquées * plus bas, de quelques millimètres.

## Visionneuse
12 contrôles automatiques sur 12 réussis dans Chromium, **avec une lumière d'essai de basse qualité** (`tool/studio/web/check.mjs`). La lumière finale est en cuisson. Safari, iPhone et téléphone réel : **Non testé**.

## Anomalies corrigées
| Anomalie | Correction |
|---|---|
| Scène trop sombre | exposition, ciel et soleil |
| Trait de lumière autour de la porte | palier fermé derrière |
| Arbres à facettes | houppiers en petites feuilles |
| Plantes dégarnies | les feuilles se tournent vers la pièce |
| Nuit orange, puis rose | ampoules à 2700 K, blancs réglés par mesure du mur |
| Vert sauge trop foncé | contraste de base |
| Lames de plancher très courtes | longueur minimale d'environ 0,9 m |
| Passepoils repliés, livres qui se touchent, fil dans la patère, pieds de table enfoncés * | géométrie corrigée |
| Lumière cuite bruitée, liserés noirs, rideaux tachetés, abat-jour verdâtres | débruitage, remplissage des vides, dépliage d'un tenant, écrêtage sans changement de teinte; à confirmer avec la lumière finale |
| Quatre murs peints ensemble par erreur | noms de matières conservés à la compression |

Défaut restant : pelouse trop bleutée dans les vues de jour.
