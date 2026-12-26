"""Rendus Cycles du salon : python render.py <textures> <sortie> --help"""

import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy

import salon


def main():
    p = argparse.ArgumentParser()
    p.add_argument("textures")
    p.add_argument("out")
    p.add_argument("--shots", default="jour:blanc:chene:salon",
                   help="ambiance:peinture:sol:camera, séparés par des virgules")
    p.add_argument("--size", default="1440x900")
    p.add_argument("--samples", type=int, default=192)
    p.add_argument("--save", action="store_true")
    a = p.parse_args()
    w, h = map(int, a.size.split("x"))
    os.makedirs(a.out, exist_ok=True)
    built = None
    for shot in a.shots.split(","):
        mood, paint, floor, cam = shot.split(":")
        start = time.time()
        if built != (mood, paint, floor):
            salon.build(a.textures, paint, floor, mood)
            built = (mood, paint, floor)
        s = bpy.context.scene
        s.render.engine = "CYCLES"
        c = s.cycles
        c.device = "GPU" if gpu() else "CPU"
        c.samples, c.use_adaptive_sampling, c.adaptive_threshold = a.samples, True, 0.015
        c.use_denoising, c.denoiser = True, "OPENIMAGEDENOISE"
        c.denoising_input_passes = "RGB_ALBEDO_NORMAL"
        c.max_bounces, c.diffuse_bounces, c.glossy_bounces = 12, 8, 4
        c.transparent_max_bounces, c.transmission_bounces = 12, 6
        c.sample_clamp_indirect, c.caustics_reflective, c.caustics_refractive = 6, False, False
        s.view_settings.view_transform = "AgX"
        s.view_settings.look = "AgX - Base Contrast"
        s.render.resolution_x, s.render.resolution_y = w, h
        s.render.image_settings.file_format = "PNG"
        s.camera = bpy.data.objects[cam]
        path = os.path.abspath(os.path.join(a.out, f"{mood}_{paint}_{floor}_{cam}.png"))
        s.render.filepath = path
        if a.save:
            bpy.ops.wm.save_as_mainfile(filepath=path[:-3] + "blend")
        ready = time.time()
        bpy.ops.render.render(write_still=True)
        print(json.dumps({"image": path, "appareil": c.device, "scene_s": round(ready - start, 1),
                          "rendu_s": round(time.time() - ready, 1)}), flush=True)


def gpu():
    """Active OptiX, CUDA, HIP ou Metal si une carte répond; sinon processeur."""
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA", "HIP", "METAL", "ONEAPI"):
        try:
            prefs.compute_device_type = kind
        except TypeError:
            continue
        prefs.get_devices()
        found = [d for d in prefs.devices if d.type == kind]
        if found:
            for d in prefs.devices:
                d.use = d.type == kind
            return kind
    return None


main()
