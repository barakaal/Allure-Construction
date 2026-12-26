"""Matières PBR générées : couleur (sRGB), normale (+Y) et rugosité.

Chaque texture est raccordable et couvre une taille réelle en mètres, donnée
par SIZES : les coordonnées de texture de la scène sont donc en mètres.
Aucune image externe, donc aucune licence à suivre. Même graine, même image.
"""

import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

SIZES = {
    "oak": 2.4,
    "walnut": 2.4,
    "tile": 2.4,
    "furniture": 1.2,
    "linen": 0.24,
    "boucle": 0.30,
    "rug": 0.40,
    "plaster": 1.2,
    "leaf": 1.0,
}


def noise(n, seed, beta=2.0, stretch=(1.0, 1.0), low=0.0, high=1e9):
    """Bruit raccordable centré, écart type 1; stretch étire selon (x, y)."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(n) * n
    fx, fy = np.meshgrid(f * stretch[0], f * stretch[1])
    r = np.hypot(fx, fy)
    r[0, 0] = 1
    amp = np.where((r >= low) & (r <= high), r ** (-beta / 2), 0)
    amp[0, 0] = 0
    z = np.fft.fft2(rng.standard_normal((n, n))) * amp
    out = np.real(np.fft.ifft2(z))
    return out / (out.std() + 1e-9)


def ramp(t, stops):
    """Dégradé entre couleurs sRGB 0-255."""
    t = np.clip(t, 0, 1)
    xs = [s[0] for s in stops]
    return np.stack(
        [np.interp(t, xs, [s[1][c] / 255 for s in stops]) for c in range(3)], -1
    )


def normal(height, size):
    """Normale tangente d'un relief en mètres."""
    step = size / height.shape[0]
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * step)
    # Les lignes d'image descendent, V monte.
    dy = -(np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * step)
    v = np.stack([-dx, -dy, np.ones_like(dx)], -1)
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v * 0.5 + 0.5


def grain(n, seed, rows=1):
    """Fil du bois le long de x : cernes, fibres et pores."""
    y = np.arange(n)[:, None] / n
    warp = noise(n, seed, 2.6, (6, 1), high=60)
    rings = 0.5 + 0.5 * np.sin(2 * np.pi * (y * 14 * rows + warp * 0.55))
    fibre = noise(n, seed + 1, 1.1, (26, 1), low=20)
    pores = np.clip(noise(n, seed + 2, 0.5, (38, 1), low=90) - 1.5, 0, 1)
    return rings, fibre, pores


def planks(n, size, width, seed, stops, spread):
    """Lames de largeur [width] m, joints décalés, chacune d'un arbre distinct."""
    rng = np.random.default_rng(seed)
    rows = round(size / width)
    pitch = n / rows
    row = (np.arange(n) / pitch).astype(int)
    across = np.arange(n) / pitch - row
    base = [grain(n, seed + 10 * k) for k in range(3)]
    tone = np.zeros((n, n))
    pores = np.zeros((n, n))
    lift = np.zeros((n, n))
    gap = np.zeros((n, n))
    line = 0.0009 / width
    gap[(across < line) | (across > 1 - line)] = 1
    for r in range(rows):
        sel = np.where(row == r)[0]
        # Aucune lame de moins de 0,9 m environ.
        first = rng.uniform(0.02, 0.5)
        cuts = np.array([first, first + rng.uniform(0.40, 0.58)])
        cuts = (cuts * n).astype(int)
        for a, b in ((cuts[0], cuts[1]), (cuts[1], cuts[0] + n)):
            xs = np.arange(a, b) % n
            rings, fibre, por = base[rng.integers(3)]
            sy = (sel + rng.integers(n)) % n
            sx = (np.arange(a, b) + rng.integers(n)) % n
            pick = np.ix_(sy, sx)
            t = 0.42 + 0.20 * (rings[pick] - 0.5) + 0.075 * fibre[pick]
            tone[np.ix_(sel, xs)] = t + rng.normal(0, spread)
            pores[np.ix_(sel, xs)] = por[pick]
            lift[np.ix_(sel, xs)] = rng.uniform(-1, 1) * 0.00015
            edge = max(1, round(0.0009 / size * n))
            gap[np.ix_(sel, np.arange(a - edge, a + edge) % n)] = 1
    color = ramp(tone, stops)
    color *= (1 - 0.30 * pores)[..., None] * (1 - 0.72 * gap)[..., None]
    height = lift - 0.0011 * gap - 0.00006 * pores + 0.00002 * tone
    rough = 0.42 + 0.10 * pores + 0.05 * (0.5 - tone) + 0.35 * gap
    rough += 0.025 * noise(n, seed + 7, 2.2, high=30)
    return color, height, rough


def weave(n, size, count, seed, stops, puff, slub):
    """Toile : [count] fils sur la tuile dans chaque sens."""
    u = np.arange(n) / n * count
    x, y = np.meshgrid(u, u)
    over = ((np.floor(x) + np.floor(y)) % 2) == 0
    sx, sy = np.sin(np.pi * (x % 1)), np.sin(np.pi * (y % 1))
    h = np.where(over, sx**0.6 * (0.55 + 0.45 * sy), sy**0.6 * (0.55 + 0.45 * sx))
    fuzz = noise(n, seed, 0.9, low=40)
    thread = np.where(
        over,
        noise(n, seed + 1, 1.0, (1, 24)),
        noise(n, seed + 2, 1.0, (24, 1)),
    )
    t = 0.30 + 0.42 * h + slub * thread + 0.03 * fuzz
    return ramp(t, stops), puff * (h + 0.10 * fuzz), 0.88 + 0.03 * fuzz


def make(name, n):
    size = SIZES[name]
    if name == "oak":
        return planks(n, size, 0.15, 11, [
            (0.0, (120, 84, 52)), (0.45, (176, 134, 90)), (1.0, (214, 178, 132)),
        ], 0.075)
    if name == "walnut":
        return planks(n, size, 0.15, 42, [
            (0.0, (44, 27, 18)), (0.45, (92, 60, 40)), (1.0, (142, 100, 68)),
        ], 0.085)
    if name == "furniture":
        rings, fibre, pores = grain(n, 77)
        t = 0.45 + 0.20 * (rings - 0.5) + 0.07 * fibre
        c = ramp(t, [(0, (84, 54, 34)), (0.5, (140, 95, 60)), (1, (184, 136, 92))])
        return c * (1 - 0.25 * pores)[..., None], -0.00004 * pores, 0.40 + 0.08 * pores
    if name == "tile":
        # Grès 60 × 60 cm, joint de 3 mm.
        k = np.arange(n) / n * 4
        x, y = np.meshgrid(k, k)
        d = np.minimum.reduce([x % 1, 1 - x % 1, y % 1, 1 - y % 1]) * 0.6
        joint = np.clip((0.0021 - d) / 0.0008, 0, 1)
        lip = np.clip((0.0042 - d) / 0.0021, 0, 1)
        rng = np.random.default_rng(3)
        shade = rng.normal(0, 0.035, (4, 4))[np.floor(y).astype(int), np.floor(x).astype(int)]
        cloud = noise(n, 5, 2.4, high=120)
        t = 0.55 + 0.07 * cloud + shade + 0.03 * noise(n, 8, 0.9, low=60)
        c = ramp(t, [(0, (142, 134, 124)), (0.5, (196, 189, 179)), (1, (226, 221, 213))])
        c = c * (1 - joint)[..., None] + np.array([148, 142, 134]) / 255 * joint[..., None]
        return c, -0.0014 * joint - 0.0005 * lip**2, 0.34 + 0.05 * cloud * 0.4 + 0.5 * joint
    if name == "linen":
        return weave(n, size, 160, 21, [(0, (150, 145, 136)), (1, (244, 240, 232))], 0.00016, 0.05)
    if name == "boucle":
        a = np.abs(noise(n, 31, 1.2, low=22, high=70))
        b = np.abs(noise(n, 32, 1.0, low=30, high=110))
        h = np.clip(1 - 0.55 * a - 0.25 * b, 0, 1)
        c = ramp(0.45 + 0.55 * h, [(0, (150, 144, 134)), (1, (246, 242, 234))])
        return c, 0.0011 * h, 0.94 * np.ones((n, n))
    if name == "rug":
        # Velours côtelé : rangs de 8 mm, brins irréguliers.
        y = np.arange(n)[:, None] / n * 50
        row = np.abs(np.sin(np.pi * (y + 0.06 * noise(n, 41, 2, high=60)))) ** 0.7
        tuft = noise(n, 42, 0.7, low=40, high=260)
        t = 0.28 + 0.45 * row + 0.09 * tuft + 0.05 * noise(n, 43, 2.4, high=12)
        c = ramp(t, [(0, (132, 122, 108)), (1, (236, 229, 216))])
        return c, 0.0016 * row + 0.0004 * tuft, 0.96 * np.ones((n, n))
    if name == "plaster":
        # Peinture au rouleau : la couleur vient du matériau.
        h = noise(n, 51, 1.2, low=90, high=330) + 0.5 * noise(n, 52, 2.6, high=8)
        return np.ones((n, n, 3)), 0.000022 * h, 0.5 * np.ones((n, n))
    if name == "leaf":
        u = np.arange(n) / n
        x, y = np.meshgrid(u, 1 - u)
        side = np.abs(x - 0.5) * 2
        rib = np.exp(-((side / 0.022) ** 2))
        k = (y * 9 - side * 2.2) % 1
        vein = np.exp(-(((k - 0.5) / 0.055) ** 2)) * np.clip(1 - side, 0, 1) ** 0.5
        m = 0.42 + 0.10 * noise(n, 61, 2.4, high=30) + 0.32 * np.maximum(rib, 0.55 * vein)
        c = ramp(m, [(0, (22, 48, 24)), (0.5, (52, 96, 46)), (1, (150, 176, 104))])
        bulge = np.sin(np.pi * k) * np.clip(1 - side, 0, 1)
        return c, 0.004 * bulge - 0.003 * np.maximum(rib, 0.5 * vein), 0.36 + 0.06 * (1 - m)
    raise KeyError(name)


def write(folder, sizes=None):
    os.makedirs(folder, exist_ok=True)
    jobs = [(folder, k, (sizes or {}).get(k, 2048 if v > 2 else 1024)) for k, v in SIZES.items()]
    with ProcessPoolExecutor() as pool:
        list(pool.map(_one, jobs))


def _one(job):
    folder, name, n = job
    color, height, rough = make(name, n)
    for tag, data in (
        ("color", color), ("normal", normal(height, SIZES[name])), ("rough", rough),
    ):
        data = (np.clip(data, 0, 1) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(data).save(os.path.join(folder, f"{name}_{tag}.png"))


if __name__ == "__main__":
    write(sys.argv[1])
