"""Salon de validation d'Allure Construction, construit par programme.

Unités : mètres, Z vers le haut. Chaque dimension est une dimension réelle.
Coordonnées de texture en mètres, ramenées à la taille de chaque matière.
"""

import math
import os
import random

import bpy  # avant bmesh, qu'il fournit
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector

from textures import SIZES

# Pièce : intérieur fini.
LONG, WIDE, HIGH, WALL = 5.2, 4.4, 2.5, 0.16
WINDOWS = [(0.75, 2.05), (2.95, 4.25)]  # x de début et de fin
SILL, HEAD = 0.55, 2.10
DOOR = (0.28, 1.10, 2.03)  # y début, y fin, hauteur

PAINTS = {
    # nom : (couleur sRGB, rugosité)
    "blanc": ("#EDE8DF", 0.55),
    "sauge": ("#8E9C84", 0.55),
    "nuit": ("#2F4256", 0.45),
}
FLOORS = {"chene": ("oak", 0.45), "noyer": ("walnut", 0.45), "gres": ("tile", 0.5)}
# Fini de peinture : rugosité du film.
SHEENS = {"mat": 0.75, "velours": 0.55, "satin": 0.38, "semi-brillant": 0.24, "brillant": 0.10}


def linear(hexa):
    v = [int(hexa[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    return [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]


class Studio:
    def __init__(self, textures, seed=7):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.tex = os.path.abspath(textures)
        self.rng = random.Random(seed)
        self.scene = bpy.context.scene
        self.scene.unit_settings.system = "METRIC"
        self.mats = {}
        self.groups = {}
        self.group = "coque"

    # ------------------------------------------------------------ Matériaux
    def _image(self, name, tag):
        img = bpy.data.images.load(
            os.path.join(self.tex, f"{name}_{tag}.png"), check_existing=True
        )
        img.colorspace_settings.name = "sRGB" if tag == "color" else "Non-Color"
        return img

    def mat(self, key, color=None, tex=None, rough=0.5, metal=0.0, bump=1.0,
            sheen=0.0, coat=0.0, through=0.0, glass=False, emit=None, map_rough=True):
        if key in self.mats:
            return self.mats[key]
        m = bpy.data.materials.new(key)
        m.use_nodes = True
        nt = m.node_tree
        b = nt.nodes["Principled BSDF"]
        rgb = linear(color) if isinstance(color, str) else color
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        if rgb:
            b.inputs["Base Color"].default_value = (*rgb, 1)
        if tex:
            def node(tag):
                t = nt.nodes.new("ShaderNodeTexImage")
                t.image = self._image(tex, tag)
                return t
            if tex != "plaster":
                t = node("color")
                if rgb:
                    # La teinte multiplie la matière.
                    x = nt.nodes.new("ShaderNodeMix")
                    x.data_type, x.blend_type = "RGBA", "MULTIPLY"
                    x.inputs[0].default_value = 1
                    x.inputs[7].default_value = (*rgb, 1)
                    nt.links.new(t.outputs[0], x.inputs[6])
                    nt.links.new(x.outputs[2], b.inputs["Base Color"])
                else:
                    nt.links.new(t.outputs[0], b.inputs["Base Color"])
                if map_rough:
                    nt.links.new(node("rough").outputs[0], b.inputs["Roughness"])
            n = nt.nodes.new("ShaderNodeNormalMap")
            n.inputs["Strength"].default_value = bump
            nt.links.new(node("normal").outputs[0], n.inputs["Color"])
            nt.links.new(n.outputs[0], b.inputs["Normal"])
        if sheen:
            b.inputs["Sheen Weight"].default_value = sheen
            b.inputs["Sheen Roughness"].default_value = 0.5
        if coat:
            b.inputs["Coat Weight"].default_value = coat
            b.inputs["Coat Roughness"].default_value = 0.12
        if emit:
            b.inputs["Emission Color"].default_value = (*linear(emit[0]), 1)
            b.inputs["Emission Strength"].default_value = emit[1]
        if through or glass:
            out = nt.nodes["Material Output"]
            mix = nt.nodes.new("ShaderNodeMixShader")
            if glass:
                # Vitre mince : laisse passer la lumière sans caustiques.
                clear = nt.nodes.new("ShaderNodeBsdfTransparent")
                shine = nt.nodes.new("ShaderNodeBsdfGlossy")
                shine.inputs["Roughness"].default_value = 0
                f = nt.nodes.new("ShaderNodeFresnel")
                f.inputs["IOR"].default_value = 1.45
                nt.links.new(f.outputs[0], mix.inputs[0])
                nt.links.new(clear.outputs[0], mix.inputs[1])
                nt.links.new(shine.outputs[0], mix.inputs[2])
            else:
                t = nt.nodes.new("ShaderNodeBsdfTranslucent")
                t.inputs["Color"].default_value = (*(rgb or (0.8, 0.78, 0.74)), 1)
                mix.inputs[0].default_value = through
                nt.links.new(b.outputs[0], mix.inputs[1])
                nt.links.new(t.outputs[0], mix.inputs[2])
            nt.links.new(mix.outputs[0], out.inputs["Surface"])
        m["tex"] = tex or ""
        self.mats[key] = m
        return m

    # ------------------------------------------------------------ Géométrie
    def add(self, name, bm, mat, at=(0, 0, 0), turn=0.0, smooth=True, uv=True, swirl=False):
        """Objet à partir d'un bmesh; texture projetée à l'échelle réelle."""
        me = bpy.data.meshes.new(name)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if uv:
            size = SIZES.get(mat["tex"], 1.0)
            layer = bm.loops.layers.uv.verify()
            dx, dy = self.rng.random(), self.rng.random()
            if not swirl:
                dx = dy = 0 if name.startswith(("sol", "mur", "plafond")) else dx
            for f in bm.faces:
                n = f.normal
                a = max(range(3), key=lambda i: abs(n[i]))
                for lp in f.loops:
                    p = lp.vert.co
                    q = ((p.y, p.z), (p.x, p.z), (p.x, p.y))[a]
                    if swirl and a != 2 and abs(n.z) < 0.7:
                        q = (p.z, p.x if a == 1 else p.y)
                    lp[layer].uv = (q[0] / size + dx, q[1] / size + dy)
        for f in bm.faces:
            f.smooth = smooth
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new(name, me)
        ob.location, ob.rotation_euler = at, (0, 0, turn)
        me.materials.append(mat)
        self.scene.collection.objects.link(ob)
        ob["groupe"] = self.group
        if smooth:
            me.set_sharp_from_angle(angle=math.radians(38))
        return ob

    def box(self, name, size, at, mat, bevel=0.003, turn=0.0, seg=2, swirl=False):
        """Boîte posée sur [at] (centre de la base), arêtes adoucies."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
        bmesh.ops.translate(bm, vec=(0, 0, size[2] / 2), verts=bm.verts)
        if bevel:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bevel, min(size) * 0.45),
                            segments=seg, profile=0.5, affect="EDGES")
        return self.add(name, bm, mat, at, turn, swirl=swirl)

    def lathe(self, name, profile, at, mat, steps=48, uv=True):
        """Solide de révolution; profil [(rayon, hauteur)]."""
        bm = bmesh.new()
        rings = []
        for r, z in profile:
            if r < 1e-5:
                rings.append([bm.verts.new((0, 0, z))])
            else:
                rings.append([
                    bm.verts.new((r * math.cos(t), r * math.sin(t), z))
                    for t in (2 * math.pi * i / steps for i in range(steps))
                ])
        for a, b in zip(rings, rings[1:]):
            for i in range(steps):
                j = (i + 1) % steps
                q = [a[i % len(a)], a[j % len(a)], b[j % len(b)], b[i % len(b)]]
                q = list(dict.fromkeys(q))
                if len(q) > 2:
                    bm.faces.new(q)
        return self.add(name, bm, mat, at, uv=uv)

    def tube(self, name, points, radius, mat, steps=10, at=(0, 0, 0), taper=1.0, loop=False):
        """Tube le long des points; [loop] le referme sans recouvrement."""
        bm = bmesh.new()
        pts = [Vector(p) for p in points]
        n = len(pts)
        rings, side = [], None
        for i, p in enumerate(pts):
            if loop:
                d = (pts[(i + 1) % n] - pts[i - 1]).normalized()
            else:
                d = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.orthogonal().normalized()
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            r = radius * (1 + (taper - 1) * i / (n - 1))
            rings.append([
                bm.verts.new(p + (side * math.cos(t) + up * math.sin(t)) * r)
                for t in (2 * math.pi * k / steps for k in range(steps))
            ])
        for a, b in zip(rings, rings[1:] + (rings[:1] if loop else [])):
            for i in range(steps):
                bm.faces.new((a[i], a[(i + 1) % steps], b[(i + 1) % steps], b[i]))
        if not loop:
            bm.faces.new(rings[0])
            bm.faces.new(rings[-1])
        return self.add(name, bm, mat, at)

    def cushion(self, name, size, at, mat, puff=0.10, turn=0.0, tilt=0.0, sag=0.0,
                seed=0, piping=True, pinch=0.0):
        """Coussin rembourré : faces bombées, coins pincés, plis légers, passepoil."""
        w, d, h = size
        n = 26
        rng = np.random.default_rng(seed)
        ph = rng.uniform(0, 6.28, 8)
        bm = bmesh.new()

        def point(u, v, s):
            # u, v dans [-1, 1]; bord arrondi (superellipse).
            e = 1 - pinch * (1 - u * u) * 0.0
            x, y = u * w / 2 * e, v * d / 2 * e
            r = 0.16
            cu, cv = max(abs(u) - (1 - r), 0) / r, max(abs(v) - (1 - r), 0) / r
            k = math.hypot(cu, cv)
            if k > 1:
                x = math.copysign(w / 2 * ((1 - r) + r * cu / k), u)
                y = math.copysign(d / 2 * ((1 - r) + r * cv / k), v)
            fall = min(1, max(0, 1 - max(abs(u), abs(v)) ** 7))
            dome = (1 - u * u) * (1 - v * v)
            z = h / 2 * (0.62 + 0.38 * fall**0.5) + puff * dome ** 0.7 * (0.5 if s < 0 else 1)
            fold = 0.0035 * math.sin(5 * u + ph[0] + 2.2 * v) * math.sin(4 * v + ph[1])
            fold += 0.0022 * math.sin(11 * u * v + ph[2]) * (abs(u * v)) ** 0.4
            z += fold - sag * math.exp(-((u - 0.15) ** 2 + (v + 0.1) ** 2) * 3) * (s > 0)
            in_ = pinch * (1 - (u * u)) * (abs(v) ** 3) * d * 0.5
            y -= math.copysign(in_, v)
            in_ = pinch * (1 - (v * v)) * (abs(u) ** 3) * w * 0.5
            x -= math.copysign(in_, u)
            return Vector((x, y, s * z))

        grid = {}
        for s in (1, -1):
            for i in range(n + 1):
                for j in range(n + 1):
                    # Points resserrés vers les bords.
                    u = math.sin((i / n - 0.5) * math.pi)
                    v = math.sin((j / n - 0.5) * math.pi)
                    grid[s, i, j] = bm.verts.new(point(u, v, s))
            for i in range(n):
                for j in range(n):
                    q = [grid[s, i, j], grid[s, i + 1, j], grid[s, i + 1, j + 1], grid[s, i, j + 1]]
                    bm.faces.new(q if s > 0 else q[::-1])
        rim = [(i, 0) for i in range(n)] + [(n, j) for j in range(n)]
        rim += [(i, n) for i in range(n, 0, -1)] + [(0, j) for j in range(n, 0, -1)]
        for k, a in enumerate(rim):
            b = rim[(k + 1) % len(rim)]
            bm.faces.new((grid[1, *a], grid[-1, *a], grid[-1, *b], grid[1, *b]))
        seam = [grid[1, *a].co.copy() for a in rim]
        turnm = Matrix.Translation(at) @ Euler((tilt, 0, turn)).to_matrix().to_4x4()
        turnm = turnm @ Matrix.Translation((0, 0, h / 2))
        ob = self.add(name, bm, mat)
        ob.matrix_world = turnm
        if piping:
            for s in (1,):
                line = [p + Vector((p.x, p.y, 0)).normalized() * 0.001 for p in seam]
                # Aux coins, des points plus serrés que le rayon se replieraient.
                kept = line[:1]
                for p in line[1:]:
                    if (p - kept[-1]).length > 0.008 and (p - kept[0]).length > 0.008:
                        kept.append(p)
                line = kept
                t = self.tube(name + ".passepoil", line, 0.0035, mat, 6, loop=True)
                t.matrix_world = turnm
        return ob

    def book(self, x, y, z, t, h, d, color, turn=0.0, flat=False):
        c = self.mat("livre " + color, color, rough=0.62)
        page = self.mat("pages", "#E9E1CF", rough=0.9)
        obs = []
        for n, s, o, m in (
            ("plat", (0.0025, d, h), (-t / 2, 0, 0), c),
            ("plat", (0.0025, d, h), (t / 2, 0, 0), c),
            ("dos", (t, 0.003, h), (0, -d / 2, 0), c),
            ("pages", (t - 0.003, d - 0.008, h - 0.008), (0, 0.001, 0.004), page),
        ):
            obs.append(self.box("livre." + n, s, (0, 0, 0), m, 0.0008, seg=1))
            obs[-1].location = o
        turnm = Matrix.Translation((x, y, z)) @ Matrix.Rotation(turn, 4, "Z")
        if flat:
            turnm = turnm @ Matrix.Translation((h / 2, 0, t / 2)) @ Matrix.Rotation(-math.pi / 2, 4, "Y")
        for o in obs:
            o.matrix_world = turnm @ Matrix.Translation(o.location)

    # ------------------------------------------------------------ Bâtiment
    def shell(self, paint, floor, sheen=None):
        color, rough = PAINTS.get(paint, (paint, 0.55))
        rough = SHEENS.get(sheen, rough)
        self.group = "murs"
        wall = self.mat("peinture", color, "plaster", rough, map_rough=False)
        self.group = "coque"
        trim = self.mat("boiserie", "#F0EDE6", rough=0.32)
        white = self.mat("plafond", "#F2F0EB", "plaster", 0.85, map_rough=False)
        L, W, H, t = LONG, WIDE, HIGH, WALL

        def slab(name, x0, x1, y0, y1, z0, z1, m):
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=1)
            bmesh.ops.scale(bm, vec=(x1 - x0, y1 - y0, z1 - z0), verts=bm.verts)
            bmesh.ops.translate(
                bm, vec=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), verts=bm.verts)
            return self.add(name, bm, m, smooth=False)

        tex, _ = FLOORS[floor]
        self.group = "sol"
        slab("sol", 0, L, 0, W, -0.02, 0, self.mat("sol", None, tex))
        self.group = "coque"
        slab("sol.assise", -t, L + t, -t, W + t, -0.2, -0.02, trim)
        slab("plafond", -t, L + t, -t, W + t, H, H + 0.2, white)
        self.group = "murs"
        slab("mur.ouest", -t, 0, -t, W + t, 0, H, wall)
        slab("mur.sud", 0, L, -t, 0, 0, H, wall)
        a, b, top = DOOR
        slab("mur.est", L, L + t, b, W + t, 0, H, wall)
        slab("mur.est", L, L + t, -t, a, 0, H, wall)
        slab("mur.est", L, L + t, a, b, top, H, wall)
        x = 0
        for x0, x1 in WINDOWS:
            slab("mur.nord", x, x0, W, W + t, 0, H, wall)
            slab("mur.nord", x0, x1, W, W + t, 0, SILL, wall)
            slab("mur.nord", x0, x1, W, W + t, HEAD, H, wall)
            x = x1
        slab("mur.nord", x, L, W, W + t, 0, H, wall)

        self.group = "coque"
        # Plinthes de 12 cm, interrompues à la porte.
        p, ph = 0.014, 0.12
        for n, s, at in (
            ("N", (L, p, ph), (L / 2, W - p / 2, 0)),
            ("S", (L, p, ph), (L / 2, p / 2, 0)),
            ("O", (p, W, ph), (p / 2, W / 2, 0)),
            ("E", (p, W - b - 0.07, ph), (L - p / 2, (W + b + 0.07) / 2, 0)),
            ("E", (p, a - 0.07, ph), (L - p / 2, (a - 0.07) / 2, 0)),
        ):
            self.box("plinthe." + n, s, at, trim, 0.005)

        for x0, x1 in WINDOWS:
            self.window(x0, x1, trim)
        self.door(a, b, top, trim)

    def window(self, x0, x1, trim):
        W, t, c = WIDE, WALL, (x0 + x1) / 2
        w, h = x1 - x0, HEAD - SILL
        glass = self.mat("vitre", glass=True)
        y = W + t - 0.055
        f = 0.055
        for s, at in (
            ((f, 0.07, h), (x0 + f / 2, y, SILL)),
            ((f, 0.07, h), (x1 - f / 2, y, SILL)),
            ((w - 2 * f, 0.07, f), (c, y, SILL)),
            ((w - 2 * f, 0.07, f), (c, y, HEAD - f)),
            ((0.045, 0.06, h - 2 * f), (c, y, SILL + f)),
        ):
            self.box("fenetre", s, at, trim, 0.004)
        g = self.box("vitre", (w - 2 * f, 0.004, h - 2 * f), (c, y, SILL + f), glass, 0)
        g.visible_shadow = False
        # Moulures de 7 cm et tablette saillante.
        k = 0.07
        for s, at in (
            ((k, 0.018, h + k), (x0 - k / 2, W - 0.009, SILL)),
            ((k, 0.018, h + k), (x1 + k / 2, W - 0.009, SILL)),
            ((w, 0.018, k), (c, W - 0.009, HEAD)),
            ((w + 2 * k + 0.04, 0.05 + t - 0.09, 0.025), (c, W + (t - 0.09 - 0.05) / 2, SILL - 0.025)),
        ):
            self.box("moulure", s, at, trim, 0.004)

    def door(self, a, b, top, trim):
        L, t = LONG, WALL
        c, w = (a + b) / 2, b - a
        k = 0.07
        for s, at in (
            ((0.018, k, top + k), (L - 0.009, a - k / 2, 0)),
            ((0.018, k, top + k), (L - 0.009, b + k / 2, 0)),
            ((0.018, w, k), (L - 0.009, c, top)),
        ):
            self.box("chambranle", s, at, trim, 0.004)
        # Porte à deux panneaux : cadre plein, panneaux en retrait.
        x, th = L + 0.035, 0.036
        self.box("porte.fond", (0.016, w - 0.01, top - 0.02), (x, c, 0.008), trim, 0)
        st = 0.115
        for s, at in (
            ((th, st, top - 0.02), (x, a + 0.005 + st / 2, 0.008)),
            ((th, st, top - 0.02), (x, b - 0.005 - st / 2, 0.008)),
            ((th, w - 2 * st, 0.20), (x, c, 0.008)),
            ((th, w - 2 * st, 0.13), (x, c, 0.90)),
            ((th, w - 2 * st, 0.12), (x, c, top - 0.132)),
        ):
            self.box("porte.cadre", s, at, trim, 0.006, seg=3)
        # Palier fermé derrière la porte : aucun jour ne passe par le jeu.
        self.box("palier", (0.04, w + 0.3, top + 0.15), (L + t + 0.021, c, -0.02), trim, 0)
        brass = self.mat("laiton", "#B58F55", rough=0.28, metal=1)
        ky, kz = b - 0.065, 0.95
        self.lathe("rosace", [(0, 0), (0.026, 0), (0.026, 0.005), (0.022, 0.008), (0, 0.008)],
                   (0, 0, 0), brass).matrix_world = (
            Matrix.Translation((x - th / 2, ky, kz)) @ Matrix.Rotation(-math.pi / 2, 4, "Y"))
        x1 = x - th / 2
        self.tube("poignee", [(x1, ky, kz), (x1 - 0.035, ky, kz), (x1 - 0.046, ky - 0.006, kz),
                              (x1 - 0.05, ky - 0.02, kz), (x1 - 0.05, ky - 0.115, kz)], 0.008, brass, 14)

    # ------------------------------------------------------------ Mobilier
    def sofa(self, x, y):
        """Canapé trois places, 2,16 × 0,92 × 0,80 m, dos au mur est."""
        self.group = "canape"
        cloth = self.mat("canape", "#CFC6B6", "linen", bump=0.9, sheen=0.35)
        leg = self.mat("noyer", None, "furniture")
        w, d, arm = 2.16, 0.92, 0.17
        n0 = len(bpy.data.objects)
        # Repère local : largeur selon y, assise vers -x.
        def cush(name, size, at, **k):
            return self.cushion(name, size, (x + at[0], y + at[1], at[2]), cloth, **k)

        self.box("canape.base", (d - 0.06, w - 0.02, 0.15), (x, y, 0.135), cloth, 0.03, seg=4)
        self.box("canape.dos", (0.17, w - 2 * arm + 0.02, 0.50), (x + d / 2 - 0.095, y, 0.24), cloth, 0.055, seg=6)
        for s in (-1, 1):
            self.box("canape.bras", (d - 0.02, arm, 0.44), (x, y + s * (w - arm) / 2, 0.135),
                     cloth, 0.05, seg=6)
            for q in (-1, 1):
                self.lathe("canape.pied", [(0, 0), (0.013, 0), (0.021, 0.135), (0, 0.135)],
                           (x + q * 0.38, y + s * (w / 2 - 0.10), 0), leg, 24)
        seat = (w - 2 * arm) / 3
        for i in (-1, 0, 1):
            cush("canape.assise", (0.70, seat - 0.006, 0.15), (-0.10, i * seat, 0.285),
                 puff=0.026, sag=0.008, seed=i + 5)
            b = cush("canape.dossier", (seat - 0.012, 0.42, 0.15), (0, 0, 0), puff=0.045,
                     seed=i + 15, pinch=0.02)
            # Dressé contre le dos, incliné de 12°.
            m = Matrix.Translation((x + 0.235, y + i * seat, 0.655)) @ Matrix.Rotation(
                math.radians(-90), 4, "Z") @ Matrix.Rotation(math.radians(78), 4, "X")
            for o in (b, bpy.data.objects[-1]):
                pass
            for o in [o for o in bpy.data.objects if o.name.startswith("canape.dossier") and not o.get("place")]:
                o.matrix_world = m
                o["place"] = 1
        # Coussins décoratifs.
        for k, (yy, col, size, lean, spin) in enumerate((
            (-0.70, "#A65F3E", 0.46, 66, 14), (0.72, "#5E6B52", 0.48, 66, -12),
            (0.40, "#D9CDB8", 0.40, 60, 9),
        )):
            m = self.mat("coussin " + col, col, "boucle" if k == 2 else "linen", bump=1.1, sheen=0.4)
            self.cushion(f"deco{k}", (size, size, 0.05), (0, 0, 0), m, puff=0.075,
                         seed=40 + k, pinch=0.07)
            at = Matrix.Translation((x + 0.015 - 0.07 * (k == 2), y + yy, 0.45 + 0.030 + size / 2 * math.sin(math.radians(lean)))) \
                @ Matrix.Rotation(math.radians(-90 + spin), 4, "Z") @ Matrix.Rotation(math.radians(lean), 4, "X")
            for o in [o for o in bpy.data.objects if o.name.startswith(f"deco{k}")]:
                o.matrix_world = at

    def table(self, x, y):
        """Table basse ovale en noyer, 1,15 × 0,62 × 0,38 m."""
        self.group = "table"
        wood = self.mat("noyer", None, "furniture")
        a, b, n = 1.15 / 2, 0.62 / 2, 72
        bm = bmesh.new()
        rings = []
        for inset, z in ((0.03, 0.346), (0.006, 0.352), (0, 0.362), (0, 0.370), (0.004, 0.377), (0.012, 0.38)):
            ring = []
            for i in range(n):
                t = 2 * math.pi * i / n
                c, s = math.cos(t), math.sin(t)
                q = 2 / 2.6
                ring.append(bm.verts.new((
                    math.copysign(abs(s) ** q, s) * (b - inset),
                    math.copysign(abs(c) ** q, c) * (a - inset), z)))
            rings.append(ring)
        for p, q in zip(rings, rings[1:]):
            for i in range(n):
                bm.faces.new((p[i], p[(i + 1) % n], q[(i + 1) % n], q[i]))
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
        for f in bm.faces:
            f.normal_update()
        self.add("table.plateau", bm, wood, (x, y, 0), swirl=True)
        self.box("table.ceinture", (0.34, 0.80, 0.045), (x, y, 0.302), wood, 0.004, swirl=True)
        for sx in (-1, 1):
            for sy in (-1, 1):
                top, foot = Vector((sx * 0.15, sy * 0.36, 0.345)), Vector((sx * 0.215, sy * 0.45, 0.005))
                self.tube("table.pied", [foot, foot.lerp(top, 0.5), top], 0.012, wood, 18,
                          (x, y, 0), taper=1.6)
        # Dessus : livres, bol et bougie.
        z = 0.381
        self.group = "objets"
        self.book(x - 0.13, y - 0.20, z, 0.024, 0.27, 0.20, "#3C4A57", 1.65, True)
        self.book(x - 0.115, y - 0.19, z + 0.026, 0.018, 0.23, 0.17, "#C9BCA4", 1.45, True)
        clay = self.mat("gres emaille", "#D8D2C6", rough=0.28)
        self.lathe("bol", [(0, 0.0), (0.045, 0), (0.05, 0.004), (0.085, 0.035), (0.108, 0.066),
                           (0.110, 0.069), (0.107, 0.070), (0.080, 0.038), (0.045, 0.012), (0, 0.010)],
                   (x + 0.02, y + 0.21, z), clay)
        glass = self.mat("verre fume", "#6B4A2E", rough=0.08, coat=0.6)
        self.lathe("bougie", [(0, 0), (0.034, 0), (0.037, 0.004), (0.037, 0.082), (0.035, 0.084),
                              (0.034, 0.080), (0.034, 0.055), (0, 0.055)], (x + 0.07, y - 0.33, z), glass)

    def rug(self, x, y):
        self.group = "tapis"
        m = self.mat("tapis", "#D9CFBD", "rug", bump=1.2, sheen=0.5)
        w, d = 1.75, 2.55
        self.box("tapis", (w, d, 0.013), (x, y, 0.0005), m, 0.006, seg=3)
        # Filets tissés, à fleur du velours.
        ink = self.mat("tapis filet", "#6F6455", "rug", bump=1.2, sheen=0.4)
        for inset, wide in ((0.10, 0.022), (0.145, 0.007)):
            for q in (-1, 1):
                self.box("tapis.filet", (w - 2 * inset, wide, 0.0008), (x, y + q * (d / 2 - inset), 0.0135), ink, 0)
                self.box("tapis.filet", (wide, d - 2 * inset - wide, 0.0008), (x + q * (w / 2 - inset), y, 0.0135), ink, 0)

    def curtains(self):
        """Voilages de lin, plis réguliers légèrement irréguliers, tringle."""
        self.group = "rideaux"
        cloth = self.mat("rideau", "#FCF8F0", "linen", bump=0.7, through=0.6)
        rod = self.mat("metal noir", "#1B1A19", rough=0.42, metal=1)
        for x0, x1 in WINDOWS:
            z, y = 2.30, WIDE - 0.085
            self.tube("tringle", [(x0 - 0.36, y, z), (x1 + 0.36, y, z)], 0.0095, rod, 16)
            for e in (x0 - 0.36, x1 + 0.36):
                self.lathe("embout", [(0, -0.02), (0.014, -0.016), (0.019, 0), (0.014, 0.016), (0, 0.02)],
                           (e, y, z), rod, 24)
            for e in (x0 - 0.30, x1 + 0.30):
                self.tube("support", [(e, WIDE, z - 0.004), (e, y, z - 0.004)], 0.006, rod, 10)
            for side in (0, 1):
                a, b = (x0 - 0.32, x0 + 0.13) if side == 0 else (x1 - 0.13, x1 + 0.32)
                folds, nx, nz = 7, 150, 34
                ph = [self.rng.uniform(-0.5, 0.5) for _ in range(folds + 2)]
                bm = bmesh.new()
                g = []
                for j in range(nz + 1):
                    v = j / nz
                    zz = 0.015 + (z - 0.03 - 0.015) * (1 - v)
                    row = []
                    for i in range(nx + 1):
                        u = i / nx
                        k = u * folds
                        wob = ph[int(k)] * (1 - k % 1) + ph[int(k) + 1] * (k % 1)
                        depth = 0.034 + 0.012 * v + 0.006 * wob
                        t = 2 * math.pi * (k + 0.10 * wob * v)
                        yy = y + depth * math.sin(t) + 0.006 * math.sin(3 * v + 5 * u) * v
                        xx = a + (b - a) * u + 0.011 * math.sin(2 * t) + 0.015 * wob * v
                        row.append(bm.verts.new((xx, min(yy, WIDE - 0.024), zz)))
                    g.append(row)
                for p, q in zip(g, g[1:]):
                    for i in range(nx):
                        bm.faces.new((p[i], p[i + 1], q[i + 1], q[i]))
                size = SIZES["linen"]
                layer = bm.loops.layers.uv.verify()
                for f in bm.faces:
                    for lp in f.loops:
                        c = lp.vert.index
                bm.verts.index_update()
                for f in bm.faces:
                    for lp in f.loops:
                        j, i = divmod(lp.vert.index, nx + 1)
                        lp[layer].uv = (i / nx * 1.05 / size, j / nz * 2.27 / size)
                self.add("rideau", bm, cloth, uv=False)
                for i in range(folds + 1):
                    rx = a + (b - a) * (i / folds)
                    bm = bmesh.new()
                    bmesh.ops.create_circle(bm, segments=20, radius=0.0145)
                    pts = [(0, 0.0145 * math.cos(t), 0.0145 * math.sin(t))
                           for t in (2 * math.pi * q / 20 for q in range(20))]
                    bm.free()
                    self.tube("anneau", pts, 0.0018, rod, 6, (rx, y, z - 0.004), loop=True)

    def plant(self, x, y, height, leaves, pot, seed):
        """Ficus : tiges courbes, feuilles nervurées pliées, pot et terreau."""
        self.group = "plantes"
        rng = random.Random(seed)
        c = self.mat("pot " + pot, pot, "plaster", 0.6, bump=2.0, map_rough=False)
        r = 0.15 * (height / 1.4) ** 0.5
        h = r * 1.75
        self.lathe("pot", [(0, 0), (r * 0.72, 0), (r * 0.76, 0.006), (r, h - 0.01), (r * 0.99, h),
                           (r * 0.93, h), (r * 0.90, h - 0.035), (0, h - 0.035)], (x, y, 0), c, 56)
        soil = self.mat("terreau", "#2B1F17", "boucle", bump=2.0)
        self.lathe("terreau", [(r * 0.905, h - 0.034), (r * 0.5, h - 0.024), (0, h - 0.020)], (x, y, 0), soil, 40)
        bark = self.mat("tige", "#5B4633", rough=0.85)
        green = self.mat("feuille", None, "leaf", bump=1.0, through=0.28, coat=0.25)
        stems = 4
        for s in range(stems):
            t0 = 2 * math.pi * s / stems + rng.uniform(-0.4, 0.4)
            top = height * rng.uniform(0.72, 1.0)
            lean = rng.uniform(0.05, 0.15) * height
            path = []
            for i in range(9):
                k = i / 8
                path.append(Vector((
                    math.cos(t0) * (0.03 + lean * k**1.6) + 0.012 * math.sin(6 * k + s),
                    math.sin(t0) * (0.03 + lean * k**1.6) + 0.012 * math.cos(5 * k + s),
                    h - 0.03 + (top - h) * k)))
            self.tube("tige", path, 0.0085, bark, 10, (x, y, 0), taper=0.45)
            count = leaves // stems
            for i in range(count):
                k = 0.22 + 0.78 * i / (count - 1)
                p = path[0].lerp(path[-1], 0)
                q = k * 8
                a = min(int(q), 7)
                p = path[a].lerp(path[a + 1], q - a)
                turn = t0 + i * 2.39996 + rng.uniform(-0.3, 0.3)
                up = math.radians(12 + 48 * k + rng.uniform(-10, 10))
                size = (0.20 - 0.07 * k) * (height / 1.4) ** 0.45 * rng.uniform(0.85, 1.12)
                self.leaf(Vector((x, y, 0)) + p, turn, up, size, green, bark, rng)

    def leaf(self, at, turn, up, size, green, bark, rng):
        stalk = size * 0.28
        # Une feuille qui toucherait un mur ou un rideau pousse ailleurs.
        for _ in range(12):
            d = Vector((math.cos(turn), math.sin(turn), 0))
            base = at + d * stalk * math.cos(up) + Vector((0, 0, stalk * math.sin(up)))
            reach = base + d * size
            if 0.04 < reach.x < LONG - 0.04 and 0.04 < reach.y < WIDE - 0.16:
                break
            turn += 0.55
        else:
            return
        self.tube("petiole", [at, at.lerp(base, 0.6) + Vector((0, 0, -0.004)), base], 0.0022, bark, 5)
        bm = bmesh.new()
        layer = bm.loops.layers.uv.verify()
        nu, nv = 12, 6
        bend, fold = rng.uniform(0.5, 1.0), rng.uniform(0.25, 0.45)
        side = Vector((-d.y, d.x, 0))
        g = []
        for i in range(nu + 1):
            k = i / nu
            half = size * 0.33 * math.sin(math.pi * min(1, k**0.78)) ** 0.75 * (1 - 0.15 * k)
            half = max(half, 0.0008)
            pitch = up - bend * k * 1.15
            fwd = size * k
            c = base + d * (fwd * math.cos(up - bend * k * 0.55)) + Vector((0, 0, fwd * math.sin(up - bend * k * 0.6)))
            nrm = Vector((0, 0, 1)) * math.cos(pitch) - d * math.sin(pitch)
            row = []
            for j in range(nv + 1):
                v = j / nv * 2 - 1
                lift = fold * abs(v) * half + 0.04 * size * math.sin(7 * k + 2 * v) * abs(v) * 0.4
                row.append((bm.verts.new(c + side * half * v + nrm * lift), (0.5 + v / 2, k)))
            g.append(row)
        for p, q in zip(g, g[1:]):
            for j in range(nv):
                vs = (p[j], p[j + 1], q[j + 1], q[j])
                f = bm.faces.new([v[0] for v in vs])
                for lp, v in zip(f.loops, vs):
                    lp[layer].uv = v[1]
        self.add("feuille", bm, green, uv=False)

    # ------------------------------------------------------------ Luminaires
    def lamps(self):
        """Lampadaire, lampe d'appoint et suspension; ampoules à 2700 K."""
        self.group = "luminaires"
        black = self.mat("metal noir", "#1B1A19", rough=0.42, metal=1)
        brass = self.mat("laiton", "#B58F55", rough=0.28, metal=1)
        shade = self.mat("abat-jour", "#E6DAC4", "linen", bump=0.6, through=0.45)
        self.bulbs = []

        def drum(name, at, r0, r1, h):
            t = 0.002
            self.lathe(name, [(r0, 0), (r1, h), (r1 - t, h), (r0 - t, 0), (r0, 0)], at, shade, 64)
            self.tube(name + ".cercle", [(math.cos(a) * r0, math.sin(a) * r0, 0)
                      for a in (2 * math.pi * i / 48 for i in range(48))], 0.0022, black, 6, at, loop=True)
            self.bulb((at[0], at[1], at[2] + h * 0.45))

        # Lampadaire, 1,58 m.
        x, y = 4.84, 4.04
        self.lathe("lampadaire.base", [(0, 0), (0.135, 0), (0.14, 0.004), (0.14, 0.014), (0.13, 0.019), (0, 0.019)],
                   (x, y, 0), black, 56)
        self.tube("lampadaire.tige", [(x, y, 0.015), (x, y, 0.8), (x, y, 1.40)], 0.0085, black, 16)
        drum("lampadaire.abat-jour", (x, y, 1.30), 0.19, 0.145, 0.27)

        # Table d'appoint et sa lampe, 0,52 + 0,46 m.
        x, y = 4.80, 1.43
        wood = self.mat("noyer", None, "furniture")
        self.group = "table"
        self.lathe("appoint.plateau", [(0, 0.498), (0.19, 0.498), (0.198, 0.504), (0.2, 0.512), (0.198, 0.518), (0.192, 0.52), (0, 0.52)],
                   (x, y, 0), wood, 64)
        for i in range(3):
            t = 2 * math.pi * i / 3 + 0.4
            self.tube("appoint.pied", [(x + 0.17 * math.cos(t), y + 0.17 * math.sin(t), 0),
                                       (x + 0.12 * math.cos(t), y + 0.12 * math.sin(t), 0.5)], 0.011, wood, 16, taper=1.4)
        self.group = "luminaires"
        clay = self.mat("terre cuite", "#B9A58C", "plaster", 0.5, bump=2.5, map_rough=False)
        self.lathe("lampe.corps", [(0, 0), (0.048, 0), (0.056, 0.01), (0.082, 0.07), (0.080, 0.12), (0.045, 0.19),
                                   (0.018, 0.215), (0.014, 0.235), (0, 0.235)], (x, y, 0.52), clay, 56)
        self.tube("lampe.col", [(x, y, 0.74), (x, y, 0.80)], 0.006, brass, 12)
        drum("lampe.abat-jour", (x, y, 0.785), 0.145, 0.105, 0.19)

        # Suspension au-dessus de la table basse.
        x, y, z = 2.95, 2.55, 1.86
        self.lathe("suspension.patere", [(0, 0), (0.055, 0), (0.055, -0.018), (0.05, -0.022), (0, -0.022)],
                   (x, y, HIGH), brass, 40)
        self.tube("suspension.fil", [(x, y, HIGH - 0.021), (x, y, z + 0.17)], 0.0028, black, 8)
        opal = self.mat("opale", "#F6F1E6", rough=0.25, emit=("#FFA957", 0))
        r = 0.15
        self.lathe("suspension.globe", [(r * math.sin(t), r * math.cos(t)) for t in
                   (math.pi * (0.06 + 0.94 * i / 28) for i in range(29))][::-1], (x, y, z), opal, 56)
        self.lathe("suspension.culot", [(0, 0.17), (0.02, 0.17), (0.03, 0.155), (0.034, 0.135), (0, 0.135)],
                   (x, y, z), brass, 32)
        self.opal = opal

    def bulb(self, at):
        d = bpy.data.lights.new("ampoule", "POINT")
        d.shadow_soft_size = 0.028
        o = bpy.data.objects.new("ampoule", d)
        o.location = at
        self.scene.collection.objects.link(o)
        self.bulbs.append(d)

    # ------------------------------------------------------------ Décor
    def shelf(self):
        """Bibliothèque ouverte contre le mur ouest, 1,50 × 0,32 × 1,85 m."""
        self.group = "bibliotheque"
        wood = self.mat("noyer", None, "furniture")
        w, d, h, t = 1.5, 0.32, 1.85, 0.024
        x, y = 0.016 + d / 2, 2.45
        for s in (-1, 1):
            self.box("biblio.cote", (d, t, h), (x, y + s * (w - t) / 2, 0), wood, 0.002, swirl=True)
        self.box("biblio.fond", (0.008, w - 2 * t, h - 0.07), (0.021, y, 0.06), wood, 0)
        levels = [0.06, 0.42, 0.78, 1.14, 1.48, h - t]
        for z in levels:
            self.box("biblio.tablette", (d - 0.022, w - 2 * t, t), (x + 0.009, y, z), wood, 0.002)
        self.box("biblio.socle", (0.012, w - 2 * t, 0.06), (x + d / 2 - 0.05, y, 0), wood, 0)
        tones = ["#7A3B2E", "#2F4256", "#C7B79A", "#59654C", "#E2DACB", "#8C6A44", "#3A3734", "#A9553A", "#9AA7A8"]
        rng = random.Random(3)
        clay = self.mat("gres emaille", "#D8D2C6", rough=0.28)
        for k, z in enumerate(levels[:-1]):
            yy, end = y - w / 2 + 0.05, y + w / 2 - 0.05
            z += t + 0.0006
            clear = levels[k + 1] - z
            while yy < end - 0.05:
                if rng.random() < 0.13 and end - yy > 0.24:
                    s = min(1.0, (clear - 0.04) / 0.24) * rng.uniform(0.75, 1)
                    self.lathe("vase", [(0, 0), (0.04 * s, 0), (0.075 * s, 0.05 * s), (0.08 * s, 0.10 * s),
                                        (0.04 * s, 0.17 * s), (0.026 * s, 0.20 * s), (0.034 * s, 0.23 * s),
                                        (0.030 * s, 0.23 * s), (0.022 * s, 0.20 * s), (0, 0.19 * s)],
                               (x + 0.02, yy + 0.11, z), rng.choice([clay, self.mat("terre cuite", "#B9A58C", "plaster", 0.5, bump=2.5, map_rough=False)]), 40)
                    yy += 0.25
                    continue
                for _ in range(rng.randint(3, 8)):
                    th = rng.uniform(0.014, 0.036)
                    if yy + th > end:
                        break
                    hh = min(clear - 0.02, rng.uniform(0.19, 0.29))
                    self.book(x + 0.03, yy + th / 2, z, th, hh, 0.17, rng.choice(tones), math.pi / 2)
                    yy += th + 0.0035
                yy += rng.uniform(0.03, 0.12)

    def art(self):
        """Toile abstraite de 0,90 × 0,70 m, cadre de chêne, passe-partout."""
        self.group = "objets"
        from PIL import Image

        rng = np.random.default_rng(12)
        W, H = 1100, 840
        yy, xx = np.mgrid[0:H, 0:W] / H
        img = np.ones((H, W, 3)) * np.array([232, 224, 208.0])
        from textures import noise

        rag = noise(1100, 3, 2.2, high=200)[:H, :W] * 0.006
        grainy = noise(1100, 4, 0.6)[:H, :W]
        for cx, cy, rx, ry, col in (
            (0.42, 0.58, 0.30, 0.24, (166, 95, 62)), (0.86, 0.42, 0.30, 0.31, (47, 66, 86)),
            (0.70, 0.74, 0.40, 0.10, (201, 164, 98)), (0.36, 0.25, 0.085, 0.085, (142, 156, 132)),
        ):
            f = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2) + rag / min(rx, ry)
            k = np.clip((1 - f) / 0.012, 0, 1)[..., None] * (0.93 + 0.03 * grainy[..., None])
            img = img * (1 - k) + np.array(col, float) * k
        img *= 1 + 0.012 * grainy[..., None]
        path = os.path.join(self.tex, "toile_color.png")
        Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(path)
        m = self.mat("toile", None, rough=0.8)
        nt = m.node_tree
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(path)
        nt.links.new(t.outputs[0], nt.nodes["Principled BSDF"].inputs["Base Color"])
        oak = self.mat("noyer", None, "furniture")
        w, h, y, z, x = 0.98, 0.76, 2.72, 1.18, LONG
        f = 0.022
        for s, at in (((0.03, f, h), (x - 0.015, y - w / 2 + f / 2, z)), ((0.03, f, h), (x - 0.015, y + w / 2 - f / 2, z)),
                      ((0.03, w - 2 * f, f), (x - 0.015, y, z)), ((0.03, w - 2 * f, f), (x - 0.015, y, z + h - f))):
            self.box("cadre", s, at, oak, 0.0015, seg=1)
        bm = bmesh.new()
        layer = bm.loops.layers.uv.verify()
        a, b, c, d = y - w / 2 + f, y + w / 2 - f, z + f, z + h - f
        vs = [bm.verts.new((x - 0.014, *q)) for q in ((b, c), (a, c), (a, d), (b, d))]
        face = bm.faces.new(vs)
        for lp, q in zip(face.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            lp[layer].uv = q
        ob = self.add("toile", bm, m, uv=False, smooth=False)
        if ob.data.polygons[0].normal.x > 0:
            ob.data.flip_normals()

    def outside(self):
        """Dehors sobre : terrain, haie et arbres lointains, vus par les vitres."""
        self.group = "dehors"
        grass = self.mat("gazon", "#455A2C", rough=0.95)
        bm = bmesh.new()
        bmesh.ops.create_grid(bm, x_segments=2, y_segments=2, size=60)
        self.add("terrain", bm, grass, (LONG / 2, 62, -0.45), smooth=False)
        rng = np.random.default_rng(5)
        bark = self.mat("tige", "#5B4633", rough=0.85)
        crowns = []
        for k, tone in enumerate(("#4C6232", "#5A6E3A", "#40562C")):
            m = self.mat("arbre " + tone, tone, rough=0.7, through=0.35)
            n = 26000
            # Houppier : amas de touffes, plus dense en surface.
            tufts = rng.normal(size=(46, 3))
            tufts /= np.linalg.norm(tufts, axis=1, keepdims=True)
            tufts *= rng.uniform(0.45, 1.0, (46, 1)) * np.array([1.0, 1.0, 1.15])
            c = tufts[rng.integers(46, size=n)]
            v = rng.normal(size=(n, 3))
            v /= np.linalg.norm(v, axis=1, keepdims=True)
            p = c + v * rng.uniform(0.5, 1, (n, 1)) ** 0.5 * 0.36
            a = rng.normal(size=(n, 3))
            a /= np.linalg.norm(a, axis=1, keepdims=True)
            b = np.cross(a, v)
            b /= np.linalg.norm(b, axis=1, keepdims=True) + 1e-9
            a, b = a * 0.030, b * 0.016
            q = np.stack([p - a, p + b, p + a, p - b], 1).reshape(-1, 3)
            me = bpy.data.meshes.new("houppier")
            me.from_pydata(q.tolist(), [], np.arange(4 * n).reshape(-1, 4).tolist())
            me.materials.append(m)
            crowns.append(me)
        for i in range(30):
            o = bpy.data.objects.new("arbre", crowns[i % 3])
            r = rng.uniform(1.9, 3.1)
            x, y = -24 + i * 1.75 + rng.uniform(-0.8, 0.8), rng.uniform(17, 30)
            o.location = (x, y, r * 1.35 - 0.2)
            o.scale, o.rotation_euler = (r, r, r), (0, 0, rng.uniform(0, 6))
            o["groupe"] = self.group
            self.scene.collection.objects.link(o)
            self.tube("tronc", [(x, y, -0.5), (x, y, r * 0.8), (x + 0.1, y, r * 1.4)], 0.12, bark, 10)

    # ------------------------------------------------------------ Lumière
    def light(self, mood):
        world = bpy.data.worlds.new(mood)
        self.scene.world = world
        world.use_nodes = True
        nt = world.node_tree
        bg = nt.nodes["Background"]
        night = mood == "nuit"
        if night:
            bg.inputs[0].default_value = (0.012, 0.022, 0.055, 1)
            bg.inputs[1].default_value = 0.55
        else:
            sky = nt.nodes.new("ShaderNodeTexSky")
            sky.sky_type = "MULTIPLE_SCATTERING"
            sky.sun_disc = False
            sky.sun_elevation = math.radians(38)
            sky.sun_rotation = math.radians(-28)
            nt.links.new(sky.outputs[0], bg.inputs[0])
            bg.inputs[1].default_value = 0.42
            # Soleil par les fenêtres : bas, venant de la gauche du salon.
            d = bpy.data.lights.new("soleil", "SUN")
            d.energy, d.angle = 7.0, math.radians(0.9)
            d.color = (1.0, 0.92, 0.80)
            o = bpy.data.objects.new("soleil", d)
            o.rotation_euler = Vector((0.42, -1.0, -0.80)).to_track_quat("-Z", "Y").to_euler()
            self.scene.collection.objects.link(o)
        for x0, x1 in WINDOWS:
            # Portail : guide les rayons vers le ciel, n'ajoute aucune lumière.
            d = bpy.data.lights.new("portail", "AREA")
            d.shape, d.size, d.size_y = "RECTANGLE", x1 - x0, HEAD - SILL
            d.cycles.is_portal = True
            o = bpy.data.objects.new("portail", d)
            o.location = ((x0 + x1) / 2, WIDE + WALL + 0.02, (SILL + HEAD) / 2)
            o.rotation_euler = (math.radians(-90), 0, 0)
            self.scene.collection.objects.link(o)
        for b, w in zip(self.bulbs, (34, 20)):
            b.use_temperature, b.temperature = True, 2700
            b.energy = w if night else 0
        self.opal.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 4.0 if night else 0
        view = self.scene.view_settings
        view.exposure = 1.15 if night else 2.25
        # L'oeil s'adapte : on règle la balance des blancs, pas les ampoules.
        view.use_white_balance = True
        view.white_balance_temperature = 3300 if night else 6100
        view.white_balance_tint = -20 if night else 10

    def cameras(self):
        for name, at, to, lens in (
            ("salon", (0.62, 0.30, 1.32), (3.75, 3.35, 0.86), 21),
            ("biblio", (4.55, 3.75, 1.35), (0.75, 2.15, 0.92), 24),
            ("detail", (3.05, 1.35, 0.98), (4.55, 2.85, 0.55), 35),
        ):
            d = bpy.data.cameras.new(name)
            d.lens, d.clip_start = lens, 0.02
            o = bpy.data.objects.new(name, d)
            o.location = at
            aim = (Vector(to) - Vector(at))
            aim.z = 0 if name != "detail" else aim.z  # verticales droites
            o.rotation_euler = aim.to_track_quat("-Z", "Y").to_euler()
            if name != "detail":
                d.shift_y = -0.075
            self.scene.collection.objects.link(o)


def build(textures, paint="blanc", floor="chene", mood="jour", sheen=None):
    s = Studio(textures)
    s.shell(paint, floor, sheen)
    s.sofa(4.70, 2.72)
    s.rug(3.05, 2.55)
    s.table(3.15, 2.62)
    s.curtains()
    s.lamps()
    s.plant(0.50, 3.75, 1.62, 60, "#C9C2B6", 4)
    s.plant(2.50, 3.90, 1.05, 48, "#A9674A", 9)
    s.shelf()
    s.art()
    s.outside()
    s.light(mood)
    s.cameras()
    bpy.context.view_layer.update()
    return s
