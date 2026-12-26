"""Prépare le salon pour le web : maillage, lumière cuite et panoramas.

python bake.py <textures> <sortie> --part piece [--size 2048] [--samples 96]
python bake.py <textures> <sortie> --part panoramas [--samples 32]

La lumière est additive : le jour et les lampes sont cuits séparément, sans
la couleur des surfaces. La visionneuse les additionne avec leurs gradateurs.
Les cartes sont enregistrées en racine cubique, échelles dans piece.json et panoramas.json.
"""

import argparse
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # avant bmesh, qu'il fournit
import bmesh
import numpy as np
from PIL import Image

import salon
from denoise import denoise
from salon import HIGH, LONG, WALL, WIDE

p = argparse.ArgumentParser()
p.add_argument("textures")
p.add_argument("out")
p.add_argument("--size", type=int, default=2048)
p.add_argument("--samples", type=int, default=96)
p.add_argument("--percentile", type=float, default=99.95)
p.add_argument("--part", choices=("piece", "panoramas"), default="piece",
               help="les deux parties sont indépendantes et peuvent tourner ensemble")
a = p.parse_args()
os.makedirs(a.out, exist_ok=True)
start = time.time()


def log(*x):
    print(f"[{time.time() - start:5.0f}s]", *x, flush=True)


def encode(px, name, quality=90):
    """Racine cubique sur 8 bits; retourne l'échelle."""
    top = float(np.percentile(px, a.percentile))
    # Un éclat trop fort est ramené au maximum sans changer de teinte.
    px = px * np.minimum(1, top / np.maximum(px.max(-1, keepdims=True), 1e-9))
    v = np.clip(px / top, 0, 1) ** (1 / 3)
    Image.fromarray((v * 255 + 0.5).astype(np.uint8)).save(
        os.path.join(a.out, name), quality=quality, method=6)
    return round(top, 5)


def fill(px):
    """Bouche les texels vides par leurs voisins : aucun liseré noir aux coutures."""
    levels = [(px, (px.sum(-1, keepdims=True) > 0).astype(np.float32))]
    while levels[-1][0].shape[0] > 1:
        c, k = levels[-1]
        h = c.shape[0] // 2
        k2 = k.reshape(h, 2, h, 2, 1).sum((1, 3))
        c2 = (c * k).reshape(h, 2, h, 2, 3).sum((1, 3)) / np.maximum(k2, 1e-9)
        levels.append((c2, (k2 > 0).astype(np.float32)))
    out = levels.pop()[0]
    while levels:
        c, k = levels.pop()
        out = c * k + out.repeat(2, 0).repeat(2, 1) * (1 - k)
    return out


studio = salon.build(a.textures, "blanc", "chene", "jour")
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = a.samples
scene.cycles.use_adaptive_sampling = False
scene.cycles.diffuse_bounces, scene.cycles.max_bounces = 8, 12
scene.cycles.sample_clamp_indirect = 6
scene.cycles.caustics_reflective = scene.cycles.caustics_refractive = False
bg = scene.world.node_tree.nodes["Background"]
sun = bpy.data.objects["soleil"].data
glow = studio.opal.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"]
sky_power, sun_power = bg.inputs[1].default_value, sun.energy


def lights(day, lamp):
    bg.inputs[1].default_value = sky_power * day
    sun.energy = sun_power * day
    for b, w in zip(studio.bulbs, (34, 20)):
        b.energy = w * lamp
    glow.default_value = 4.0 * lamp


info = {}


def finish():
    with open(os.path.join(a.out, a.part + ".json"), "w") as f:
        json.dump(info, f, indent=1)
    log("fini", info)


if a.part == "panoramas":
    # Panoramas : reflets (au centre de la pièce) et paysage (devant les fenêtres).
    scene.cycles.use_denoising = True
    scene.cycles.use_adaptive_sampling, scene.cycles.adaptive_threshold = True, 0.03
    scene.render.image_settings.file_format = "OPEN_EXR"
    d = bpy.data.cameras.new("pano")
    d.type, d.panorama_type = "PANO", "EQUIRECTANGULAR"
    eye = bpy.data.objects.new("pano", d)
    eye.rotation_euler = (math.radians(90), 0, math.radians(-90))
    scene.collection.objects.link(eye)
    scene.camera = eye
    for name, day, lamp, at, w in (
        ("reflets_jour", 1, 0, (2.1, 1.7, 1.25), 512),
        ("reflets_lampe", 0, 1, (2.1, 1.7, 1.25), 512),
        ("paysage", 1, 0, (LONG / 2, WIDE + 1.0, 1.35), 2048),
    ):
        lights(day, lamp)
        eye.location = at
        scene.render.resolution_x, scene.render.resolution_y = w, w // 2
        path = os.path.join(os.path.abspath(a.out), "brut_" + name + ".exr")
        scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(path)
        px = np.empty(w * w // 2 * 4, np.float32)
        img.pixels.foreach_get(px)
        info[name] = encode(px.reshape(w // 2, w, 4)[::-1, :, :3], name + ".webp", 88)
        log("panorama", name)
    finish()
    sys.exit()

# Chaque mur reçoit sa peinture, pour peindre un seul mur dans la visionneuse.
paint = studio.mats["peinture"]
for o in list(scene.collection.objects):
    if o.name.startswith("mur."):
        side = "peinture." + o.name.split(".")[1]
        m = bpy.data.materials.get(side) or paint.copy()
        m.name = side
        o.data.materials[0] = m

# Les faces cachées derrière les murs ne servent ni au web ni à la lumière.
for o in scene.collection.objects:
    if o.type == "MESH" and o.name.startswith(("mur.", "sol", "plafond")):
        me = o.data
        drop = []
        for f in me.polygons:
            c = f.center
            if (c.x < -0.1 or c.x > LONG + WALL - 0.01 or c.y < -0.1 or c.y > WIDE + WALL - 0.01
                    or c.z < -0.001 or c.z > HIGH + 0.001):
                drop.append(f.index)
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in drop], context="FACES")
        bm.to_mesh(me)
        bm.free()

inside = [o for o in scene.collection.objects if o.type == "MESH" and o["groupe"] != "dehors"]
inside = [o for o in inside if len(o.data.polygons) and not o.name.startswith("palier")]
panes = [o for o in inside if o.name.startswith("vitre")]
solid = [o for o in inside if o not in panes]
for o in solid:
    uv = o.data.uv_layers
    if not uv:
        uv.new(name="UVMap")
    uv[0].name = "UVMap"


def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    return ob


glass = join(panes, "vitres")
# Les grandes surfaces portent le regard : elles reçoivent 64 % de l'atlas.
BIG = ("mur.", "sol", "plafond", "canape.", "deco", "tapis", "table.plateau", "toile", "porte.")
cloth = [o for o in solid if o.active_material.name == "rideau"]
big = [o for o in solid if o.name.startswith(BIG) and "passepoil" not in o.name and "filet" not in o.name]
small = [o for o in solid if o not in big and o not in cloth]
parts = []
# Les rideaux se déplient d'un seul tenant malgré leurs plis.
for objects, low, high, fold in ((big, 0.0, 0.64, 60), (cloth, 0.642, 0.76, 89), (small, 0.762, 1.0, 60)):
    ob = join(objects, "piece")
    ob.data.uv_layers.active = ob.data.uv_layers.new(name="lumiere")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(fold), island_margin=0.0015, area_weight=0)
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = np.empty(len(ob.data.loops) * 2, np.float32)
    ob.data.uv_layers["lumiere"].data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    uv[:, 1] = low + uv[:, 1] * (high - low)
    ob.data.uv_layers["lumiere"].data.foreach_set("uv", uv.ravel())
    parts.append(ob)
room = join(parts, "piece")
log(len(solid), "objets,", sum(len(f.vertices) - 2 for f in room.data.polygons), "triangles")

room.data.uv_layers.active = room.data.uv_layers["lumiere"]
log("dépliage terminé")

image = bpy.data.images.new("cuisson", a.size, a.size, float_buffer=True, is_data=True)
for slot in room.material_slots:
    nt = slot.material.node_tree
    n = nt.nodes.new("ShaderNodeTexImage")
    n.name, n.image = "cuisson", image
    nt.nodes.active = n

for name, day, lamp in (("jour", 1, 0), ("lampe", 0, 1)):
    lights(day, lamp)
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"}, margin=8, margin_type="EXTEND", use_clear=True)
    px = np.empty(a.size * a.size * 4, np.float32)
    image.pixels.foreach_get(px)
    px = denoise(fill(px.reshape(a.size, a.size, 4)[::-1, :, :3]))
    np.save(os.path.join(a.out, f"brut_{name}.npy"), px.astype(np.float16))
    info["carte_" + name] = encode(px, f"lumiere_{name}.webp")
    log("lumière", name, info["carte_" + name])

# Un maillage par matériau, puis GLB.
for m in bpy.data.materials:
    # glTF ne connaît que le shader Principled : on l'expose directement.
    if m.use_nodes and "Principled BSDF" in m.node_tree.nodes:
        nt = m.node_tree
        nt.links.new(nt.nodes["Principled BSDF"].outputs[0], nt.nodes["Material Output"].inputs["Surface"])
for slot in room.material_slots:
    nt = slot.material.node_tree
    nt.nodes.remove(nt.nodes["cuisson"])
room.data.uv_layers.active_index = 0
room.data.uv_layers[0].active_render = True
bpy.ops.object.select_all(action="DESELECT")
room.select_set(True)
bpy.context.view_layer.objects.active = room
bpy.ops.mesh.separate(type="MATERIAL")
bpy.ops.object.select_all(action="DESELECT")
for o in scene.collection.objects:
    if o.type == "MESH" and (o == glass or o.name.startswith("piece")):
        o.name = o.data.materials[o.data.polygons[0].material_index].name
        o.select_set(True)
        for k in list(o.keys()):
            del o[k]
bpy.ops.export_scene.gltf(
    filepath=os.path.join(os.path.abspath(a.out), "brut_salon.glb"), export_format="GLB",
    use_selection=True, export_yup=True, export_apply=False, export_animations=False,
    export_extras=False, export_image_format="AUTO")
finish()
