#!/usr/bin/env python3
"""Bake 512x512 RGBA bomb_scorch_decal.png: asymmetric organic soft-feathered charred soot
smudge (#1E1D1C deep charcoal centre -> soft feathered soot lobes -> alpha 0) with subtle
ordered Bayer dither stipple. No hard border, no cracks."""
import os
import numpy as np
from PIL import Image

N = 512
lin = np.linspace(-1.0, 1.0, N, dtype=np.float32)
XX, YY = np.meshgrid(lin, lin)
PX = np.arange(N)
PXX, PYY = np.meshgrid(PX, PX)


def _hash2(ix, iy, seed):
    n = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return n.astype(np.float32) / 4294967295.0


def value_noise(x, y, freq, seed):
    fx = x * freq
    fy = y * freq
    ix = np.floor(fx).astype(np.int32)
    iy = np.floor(fy).astype(np.int32)
    tx = fx - ix
    ty = fy - iy
    ux = tx * tx * tx * (tx * (tx * 6.0 - 15.0) + 10.0)
    uy = ty * ty * ty * (ty * (ty * 6.0 - 15.0) + 10.0)
    v00 = _hash2(ix, iy, seed); v10 = _hash2(ix + 1, iy, seed)
    v01 = _hash2(ix, iy + 1, seed); v11 = _hash2(ix + 1, iy + 1, seed)
    return (v00 * (1 - ux) + v10 * ux) * (1 - uy) + (v01 * (1 - ux) + v11 * ux) * uy


def fbm(x, y, f, oct, seed):
    v = np.zeros_like(x); a = 0.5; fr = f; n = 0.0
    for o in range(oct):
        v += a * value_noise(x, y, fr, seed + o * 97); n += a; a *= 0.5; fr *= 2.03
    return v / n


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


B8 = np.array([[0,32,8,40,2,34,10,42],[48,16,56,24,50,18,58,26],[12,44,4,36,14,46,6,38],[60,28,52,20,62,30,54,22],
               [3,35,11,43,1,33,9,41],[51,19,59,27,49,17,57,25],[15,47,7,39,13,45,5,37],[63,31,55,23,61,29,53,21]], dtype=np.float32)
BAYER = (B8[PYY % 8, PXX % 8] + 0.5) / 64.0

# asymmetric lobes: (cx, cy, rx, ry, weight)
LOBES = [
    (-0.05, 0.02, 0.46, 0.40, 1.00),
    (0.26, -0.12, 0.30, 0.26, 0.86),
    (-0.30, 0.16, 0.27, 0.22, 0.80),
    (0.10, 0.28, 0.30, 0.20, 0.74),
    (-0.18, -0.28, 0.24, 0.20, 0.70),
    (0.40, 0.18, 0.16, 0.13, 0.55),
    (-0.44, -0.12, 0.14, 0.12, 0.50),
    (0.02, -0.42, 0.15, 0.11, 0.48),
]

wx = (fbm(XX, YY, 2.2, 4, 17) - 0.5) * 0.30
wy = (fbm(XX, YY, 2.2, 4, 53) - 0.5) * 0.30
nx = XX + wx
ny = YY + wy
field = np.zeros_like(XX)
for cx, cy, rx, ry, w in LOBES:
    d = np.sqrt(((nx - cx) / rx) ** 2 + ((ny - cy) / ry) ** 2)
    field = np.maximum(field, np.clip(1.0 - d, 0.0, 1.0) * w)
grain = fbm(nx, ny, 6.0, 4, 91)
field = field + (grain - 0.5) * 0.22 * np.clip(field / 0.3, 0, 1)
edge = np.clip((0.97 - np.maximum(np.abs(XX), np.abs(YY))) / 0.05, 0, 1)
field *= edge

alpha = ss(0.02, 0.78, field) * 0.86
# subtle dither stipple on the feathered fringe and mid tones
levels = 9.0
q = np.clip(np.floor(alpha * levels + BAYER) / levels, 0, 1)
w = 0.55 * (1 - ss(0.70, 0.86, alpha)) * ss(0.02, 0.10, alpha)
alpha = alpha * (1 - w) + q * w
alpha = np.where(alpha < 0.03, 0.0, alpha)

# colour: deep charcoal centre, slightly lighter warm soot toward fringe
core = ss(0.25, 0.85, field)
c_deep = np.array([0x1E, 0x1D, 0x1C], dtype=np.float32)
c_soft = np.array([0x3A, 0x36, 0x33], dtype=np.float32)
rgb = c_soft[None, None, :] * (1 - core[..., None]) + c_deep[None, None, :] * core[..., None]

out = np.zeros((N, N, 4), dtype=np.uint8)
out[..., :3] = np.clip(rgb, 0, 255).astype(np.uint8)
out[..., 3] = np.clip(alpha * 255 + 0.5, 0, 255).astype(np.uint8)
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
path = os.path.join(root, "assets", "vfx", "bomb_scorch_decal.png")
Image.fromarray(out, "RGBA").save(path, optimize=True)
bg = Image.new("RGBA", (N, N), (234, 232, 228, 255))
bg.alpha_composite(Image.fromarray(out, "RGBA"))
bg.convert("RGB").save("/workspace/bomb-v6-work/scorch_preview.png")
print("saved", path, os.path.getsize(path), "alpha max", out[..., 3].max())
