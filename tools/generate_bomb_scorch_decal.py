#!/usr/bin/env python3
"""Bake 128x128 RGBA pixel-art Ordered Bayer Dither bomb_scorch_decal.png:
Asymmetric organic charred soot smudge matching the cat's pixel-dither foot shadow.
- Deep charcoal center (#221E1B) -> dithered mid soot (#36312C / #4E4842) -> Bayer dithered edge -> alpha 0.
- Crisp Nearest-neighbor pixel aesthetic, ZERO hard border, ZERO cracks."""
import os
import numpy as np
from PIL import Image

N = 128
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
    ux = tx * tx * (3.0 - 2.0 * tx)
    uy = ty * ty * (3.0 - 2.0 * ty)
    v00 = _hash2(ix, iy, seed)
    v10 = _hash2(ix + 1, iy, seed)
    v01 = _hash2(ix, iy + 1, seed)
    v11 = _hash2(ix + 1, iy + 1, seed)
    return (v00 * (1 - ux) + v10 * ux) * (1 - uy) + (v01 * (1 - ux) + v11 * ux) * uy


def fbm(x, y, f, oct, seed):
    v = np.zeros_like(x)
    a = 0.5
    fr = f
    n = 0.0
    for o in range(oct):
        v += a * value_noise(x, y, fr, seed + o * 97)
        n += a
        a *= 0.5
        fr *= 2.03
    return v / n


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# 8x8 Bayer ordered dither matrix
B8 = np.array([
    [0, 32, 8, 40, 2, 34, 10, 42],
    [48, 16, 56, 24, 50, 18, 58, 26],
    [12, 44, 4, 36, 14, 46, 6, 38],
    [60, 28, 52, 20, 62, 30, 54, 22],
    [3, 35, 11, 43, 1, 33, 9, 41],
    [51, 19, 59, 27, 49, 17, 57, 25],
    [15, 47, 7, 39, 13, 45, 5, 37],
    [63, 31, 55, 23, 61, 29, 53, 21],
], dtype=np.float32)
BAYER = (B8[PYY % 8, PXX % 8] + 0.5) / 64.0

# Asymmetric organic soot lobes
LOBES = [
    (-0.04, 0.03, 0.44, 0.38, 1.00),
    (0.26, -0.11, 0.29, 0.24, 0.86),
    (-0.29, 0.15, 0.26, 0.22, 0.82),
    (0.09, 0.27, 0.28, 0.20, 0.74),
    (-0.18, -0.26, 0.24, 0.19, 0.70),
    (0.39, 0.17, 0.16, 0.13, 0.54),
    (-0.42, -0.10, 0.14, 0.12, 0.48),
    (0.03, -0.40, 0.15, 0.11, 0.46),
]

wx = (fbm(XX, YY, 2.3, 3, 17) - 0.5) * 0.28
wy = (fbm(XX, YY, 2.3, 3, 53) - 0.5) * 0.28
nx = XX + wx
ny = YY + wy

field = np.zeros_like(XX)
for cx, cy, rx, ry, w in LOBES:
    d2 = ((nx - cx) / rx) ** 2 + ((ny - cy) / ry) ** 2
    field = np.maximum(field, w * np.exp(-d2 * 1.45))

# Add subtle mottled soot texture and clean circular outer fade
mottle = fbm(XX, YY, 5.0, 3, 131)
r_dist = np.sqrt(XX * XX + YY * YY)
outer_mask = 1.0 - ss(0.70, 0.96, r_dist)
density = np.clip(field * (0.82 + 0.32 * mottle) * outer_mask, 0.0, 1.0)

# Ordered Bayer dither quantization -> crisp pixel-art stippled soot!
# Core (>0.62): solid deep charcoal; mid (0.28..0.62): dithered soot; outer (0.06..0.28): sparse stipple
keep = density > (BAYER * 0.72 + 0.05)

# 3 stepped pixel charcoal tones (warm dark ash/soot, matches cat shadow)
R = np.zeros((N, N), dtype=np.uint8)
G = np.zeros((N, N), dtype=np.uint8)
B = np.zeros((N, N), dtype=np.uint8)
A = np.zeros((N, N), dtype=np.uint8)

core_mask = keep & (density > 0.56)
mid_mask = keep & (density > 0.30) & (~core_mask)
edge_mask = keep & (~core_mask) & (~mid_mask)

R[core_mask], G[core_mask], B[core_mask], A[core_mask] = 32, 29, 27, 200
R[mid_mask], G[mid_mask], B[mid_mask], A[mid_mask] = 52, 48, 44, 162
R[edge_mask], G[edge_mask], B[edge_mask], A[edge_mask] = 74, 69, 64, 122

# Guarantee outer border stays strictly transparent
A[0, :] = 0; A[-1, :] = 0; A[:, 0] = 0; A[:, -1] = 0

rgba = np.stack([R, G, B, A], axis=-1)
out_path = os.path.join(os.path.dirname(__file__), "..", "assets", "vfx", "bomb_scorch_decal.png")
out_path = os.path.abspath(out_path)
Image.fromarray(rgba, mode="RGBA").save(out_path)
print(f"Wrote pixel-dither scorch decal: {out_path} ({N}x{N}, nonzero px={int((A > 0).sum())})")
