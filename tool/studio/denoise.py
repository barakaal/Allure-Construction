"""Débruite une image linéaire avec OpenImageDenoise, sans puce graphique.

Le compositeur de Blender demande EGL. Ici, l'image éclaire un plan vu de
face, un texel par pixel, et le débruiteur de Cycles fait le reste.
"""

import os
import tempfile

import bpy
import numpy as np


def denoise(px):
    """px : hauteur × largeur × 3, ligne 0 en haut. Retourne la même forme."""
    h, w = px.shape[:2]
    scene = bpy.data.scenes.new("debruitage")
    src = bpy.data.images.new("bruit", w, h, float_buffer=True, is_data=True)
    rgba = np.ones((h, w, 4), np.float32)
    rgba[..., :3] = px[::-1]
    src.pixels.foreach_set(rgba.ravel())
    m = bpy.data.materials.new("bruit")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image, t.interpolation = src, "Closest"
    e = nt.nodes.new("ShaderNodeEmission")
    o = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(t.outputs[0], e.inputs[0])
    nt.links.new(e.outputs[0], o.inputs[0])
    me = bpy.data.meshes.new("plan")
    x, y = 0.5, 0.5 * h / w
    me.from_pydata([(-x, -y, 0), (x, -y, 0), (x, y, 0), (-x, y, 0)], [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new()
    for i, c in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
        uv.data[i].uv = c
    me.materials.append(m)
    cam = bpy.data.cameras.new("face")
    cam.type, cam.ortho_scale = "ORTHO", 1
    eye = bpy.data.objects.new("face", cam)
    eye.location.z = 1
    scene.collection.objects.link(bpy.data.objects.new("plan", me))
    scene.collection.objects.link(eye)
    scene.camera = eye
    r = scene.render
    r.engine = "CYCLES"
    r.resolution_x, r.resolution_y, r.resolution_percentage = w, h, 100
    c = scene.cycles
    c.samples, c.use_adaptive_sampling, c.pixel_filter_type = 1, False, "BOX"
    c.filter_width = 0.01
    c.use_denoising, c.denoiser, c.denoising_input_passes = True, "OPENIMAGEDENOISE", "RGB"
    r.image_settings.file_format = "OPEN_EXR"
    r.filepath = os.path.join(tempfile.mkdtemp(), "net.exr")
    bpy.ops.render.render(write_still=True, scene=scene.name)
    img = bpy.data.images.load(r.filepath)
    out = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(out)
    bpy.data.images.remove(img)
    bpy.data.images.remove(src)
    bpy.data.scenes.remove(scene)
    return np.clip(out.reshape(h, w, 4)[::-1, :, :3], 0, None)
