#!/usr/bin/env python3
"""
Generate a 4x4 (16-frame) 1024x1024 comic paper-ink Bomb v5 Flipbook PNG
(assets/vfx/bomb_v5_flipbook.png) matching the Pinterest anime/comic explosion style:
- Volumetric hemispherical "cauliflower-dome" fireball (16 tightly packed bulbous lobes)
  with inverted cel-shading (incandescent #FFF8D6 bottom/crevices -> #FFD23F/#FF7A1A yellow-orange mid-band
  -> #1A120E/#000000 charred dark ink top/outer caps).
- Base upward-curling "jagged shockwave crown" (bowl-shaped splash skirt with bright #FFF8D6
  outer edge + torn #000000 inner shadow + flaring left/right wing spikes, F2-F6).
- Soft ground-hugging rolling base smoke + rising ember sparks.
- F8-F16 chew-out internal alpha erosion (irregular holes eaten from inside out, breaking into
  rising shrinking ink-rimmed wisps that dry out cleanly, NEVER uniform alpha fade).
"""
import math
import os
import numpy as np
from PIL import Image, ImageFilter, ImageDraw

CELL = 256
GRID = 4
SIZE = CELL * GRID

lin = np.linspace(-1.0, 1.0, CELL, dtype=np.float32)
XX, YY = np.meshgrid(lin, lin)
# Ground baseline around y = +0.46 so the hemispherical cauliflower dome rises boldly upward
BASE_Y = 0.44


def _hash2(ix: np.ndarray, iy: np.ndarray, seed: int) -> np.ndarray:
    n = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return (n.astype(np.float32) / 4294967295.0)


def value_noise(x: np.ndarray, y: np.ndarray, freq: float, seed: int) -> np.ndarray:
    fx = x * freq
    fy = y * freq
    ix = np.floor(fx).astype(np.int32)
    iy = np.floor(fy).astype(np.int32)
    tx = fx - ix
    ty = fy - iy
    ux = tx * tx * tx * (tx * (tx * 6.0 - 15.0) + 10.0)
    uy = ty * ty * ty * (ty * (ty * 6.0 - 15.0) + 10.0)
    v00 = _hash2(ix, iy, seed)
    v10 = _hash2(ix + 1, iy, seed)
    v01 = _hash2(ix, iy + 1, seed)
    v11 = _hash2(ix + 1, iy + 1, seed)
    nx0 = v00 * (1.0 - ux) + v10 * ux
    nx1 = v01 * (1.0 - ux) + v11 * ux
    return nx0 * (1.0 - uy) + nx1 * uy


def fbm(x: np.ndarray, y: np.ndarray, base_freq: float, octaves: int, seed: int) -> np.ndarray:
    val = np.zeros_like(x, dtype=np.float32)
    amp = 0.5
    freq = base_freq
    norm = 0.0
    for o in range(octaves):
        val += amp * value_noise(x, y, freq, seed + o * 97)
        norm += amp
        amp *= 0.50
        freq *= 2.02
    return val / norm


def dilate_mask(mask: np.ndarray, radius_px: int) -> np.ndarray:
    if radius_px <= 0:
        return mask
    img = Image.fromarray((mask.astype(np.uint8) * 255), mode="L")
    out = img.filter(ImageFilter.MaxFilter(size=radius_px * 2 + 1))
    return (np.asarray(out) > 127)


def smooth_alpha(mask_bool: np.ndarray) -> np.ndarray:
    img = Image.fromarray((mask_bool.astype(np.uint8) * 255), mode="L")
    soft = img.filter(ImageFilter.GaussianBlur(radius=0.6))
    arr = np.asarray(soft, dtype=np.float32)
    arr = np.clip((arr - 75.0) * (255.0 / 120.0), 0.0, 255.0)
    return arr.astype(np.uint8)


# 16 tightly packed hemispherical cauliflower-dome lobes:
# (x_base, y_rel_above_base, radius, rise_speed, spread_speed, heat_bias)
# Note: y_rel is negative (upward from BASE_Y).
DOME_LOBES = [
    # Inner incandescent core & lower dome
    ( 0.00, -0.16, 0.30, 0.14, 0.02, 0.25),
    (-0.20, -0.14, 0.24, 0.12, 0.10, 0.16),
    ( 0.21, -0.15, 0.25, 0.12, 0.11, 0.16),
    # Mid cauliflower tier (tightly overlapping)
    (-0.34, -0.28, 0.23, 0.18, 0.16, 0.04),
    (-0.14, -0.34, 0.26, 0.22, 0.06, 0.10),
    ( 0.13, -0.35, 0.27, 0.23, 0.07, 0.10),
    ( 0.35, -0.29, 0.23, 0.18, 0.16, 0.04),
    # Upper crown cauliflower billows (bold dark-capped ridges)
    (-0.28, -0.50, 0.22, 0.28, 0.12, -0.05),
    (-0.04, -0.56, 0.26, 0.31, 0.03, -0.02),
    ( 0.23, -0.51, 0.23, 0.29, 0.11, -0.05),
    # Outer side bulbous puffs
    (-0.47, -0.17, 0.18, 0.11, 0.22, -0.06),
    ( 0.48, -0.18, 0.19, 0.11, 0.22, -0.06),
    (-0.42, -0.40, 0.17, 0.22, 0.18, -0.08),
    ( 0.43, -0.41, 0.18, 0.23, 0.18, -0.08),
    # Topmost asymmetric peak cauliflower knobs
    (-0.14, -0.68, 0.17, 0.34, 0.06, -0.10),
    ( 0.12, -0.66, 0.16, 0.33, 0.07, -0.10),
]

# Soft ground-hugging smoke puffs rolling outward along the ground base
GROUND_PUFFS = [
    (-0.56, -0.03, 0.15, -0.28),
    (-0.36,  0.02, 0.14, -0.18),
    ( 0.37,  0.02, 0.14,  0.18),
    ( 0.58, -0.03, 0.15,  0.28),
    (-0.68, -0.08, 0.12, -0.34),
    ( 0.69, -0.08, 0.12,  0.34),
]

# Deterministic rising embers above the dome: (x0, y0, vx, vy, size, life_end)
EMBERS = [
    (-0.52, -0.36, -0.26, -0.34, 0.018, 9),
    (-0.34, -0.54, -0.19, -0.38, 0.013, 11),
    (-0.11, -0.68, -0.04, -0.28, 0.016, 10),
    ( 0.16, -0.62,  0.12, -0.36, 0.019, 12),
    ( 0.44, -0.48,  0.25, -0.30, 0.014, 10),
    ( 0.62, -0.28,  0.28, -0.32, 0.015, 8),
    (-0.22, -0.46, -0.11, -0.42, 0.011, 8),
    ( 0.31, -0.58,  0.18, -0.34, 0.012, 9),
]


def render_shockwave_crown(fi: int, billow_noise: np.ndarray, detail_noise: np.ndarray):
    """
    Build the upward-curling bowl-shaped jagged comic shockwave skirt around the base (F1..F5).
    Returns (outer_white_mask, inner_black_mask, outline_mask).
    """
    empty = np.zeros_like(XX, dtype=bool)
    if fi < 1 or fi > 5:
        return empty, empty, empty

    t = (fi - 1) / 4.0  # 0.0 at F2 .. 1.0 at F6
    # Bowl expands sharply outward & curls upward like a splash skirt ripping out of the ground
    half_w = 0.58 + 0.34 * (1.0 - math.exp(-3.0 * (t + 0.15)))
    bowl_y = BASE_Y + 0.04 - 0.06 * t
    # Parabolic upward-curling rim curve: dips at center bottom, flares sharply UP on left & right!
    x_norm = np.abs(XX) / max(0.25, half_w)
    # Wing curl rises rapidly past |x| > 0.45 * half_w
    curl_up = (x_norm ** 2.35) * (0.48 + 0.16 * t)
    rim_y = bowl_y - curl_up

    # Jagged comic wing spikes flaring outward-upward along the rim
    jag = (
        np.sin(XX * 26.0 + fi * 0.9) * 0.032
        + np.cos(XX * 43.0 - fi * 1.3) * 0.022
        + (detail_noise - 0.5) * 0.065
    )
    # Extra razor-sharp flaring side wing tips around x_norm ~ 0.85..1.12
    wing_flare = np.exp(-((x_norm - 0.96) / 0.18) ** 2) * (0.14 + 0.08 * np.sin(YY * 34.0 + 0.5))

    # Signed band thickness around the bowl curve
    dy = YY - (rim_y + jag)
    band_thick = (0.13 - 0.045 * t) * np.clip(1.15 - 0.25 * x_norm, 0.35, 1.15) + wing_flare * 0.55

    # Horizontal span mask (with sharp jagged tips at edges)
    tip_limit = 1.04 + (detail_noise - 0.5) * 0.22 + np.maximum(0.0, -dy) * 0.45
    in_span = (x_norm < tip_limit) & (YY < BASE_Y + 0.18)

    # Outer bright white splash skirt + torn black inner shadow band
    crown_outer = in_span & (dy > -band_thick * 0.65) & (dy < band_thick * 0.95)
    # Tear holes in the crown on F5-F6 as it breaks up
    if fi >= 4:
        tear_th = 0.38 if fi == 4 else 0.56
        crown_outer = crown_outer & (billow_noise > tear_th)

    # Inner dark torn shadow sits slightly above/inside the bright outer rim
    crown_inner = crown_outer & (dy < band_thick * (0.30 - 0.08 * t) + (detail_noise - 0.5) * 0.06) & (x_norm > 0.22)
    crown_outline = dilate_mask(crown_outer, 3)
    return crown_outer, crown_inner, crown_outline


def render_frame(fi: int) -> np.ndarray:
    rgba = np.zeros((CELL, CELL, 4), dtype=np.uint8)
    edge_guard = np.clip((0.97 - np.maximum(np.abs(XX), np.abs(YY))) / 0.08, 0.0, 1.0)

    advect_t = fi * 0.08
    wx = (fbm(XX + advect_t * 0.3, YY - advect_t * 0.65, 2.8, 3, 101) - 0.5) * 0.16
    wy = (fbm(XX - advect_t * 0.25, YY + advect_t * 0.55, 2.8, 3, 211) - 0.5) * 0.16
    nx = XX + wx
    ny = YY + wy

    billow_noise = fbm(nx, ny - advect_t * 0.55, 3.8, 4, 307)
    detail_noise = fbm(nx * 1.4, ny * 1.4 - advect_t * 0.95, 6.2, 3, 409)
    chew_noise = fbm(XX + wx * 0.5, YY + wy * 0.5 - advect_t * 0.45, 4.4, 4, 521)

    # ---------------- F0 (Frame 1): Dark Contrast Anticipation / Implosion ----------------
    if fi == 0:
        dy0 = YY - (BASE_Y - 0.18)
        rr0 = np.sqrt(XX * XX + dy0 * dy0)
        ang0 = np.arctan2(dy0, XX)
        sp = np.abs(np.sin(ang0 * 8.0 + 0.3)) * 0.11 + np.abs(np.cos(ang0 * 13.0 - 0.5)) * 0.07
        r_eff = rr0 * (1.0 + (billow_noise - 0.5) * 0.25) - sp
        ink_m = (r_eff < 0.22) & (edge_guard > 0.1)
        red_m = (r_eff < 0.10)
        wh_m = (rr0 < 0.042)
        rgba[ink_m] = [26, 18, 14, 255]
        rgba[red_m] = [255, 122, 26, 255]
        rgba[wh_m] = [255, 248, 214, 255]
        rgba[:, :, 3] = smooth_alpha(ink_m)
        return rgba

    # ---------------- F1..F15 (Frames 2..16): Cauliflower Dome + Shockwave Crown + Chew-out ----------------
    # Non-linear dome expansion: instant snap on F1-F2, air-drag braking F3-F7, slow rise F8-F15
    if fi == 1:
        dome_scale = 0.88
        u = 0.0
    elif fi == 2:
        dome_scale = 1.00
        u = 0.08
    else:
        u = (fi - 2) / 13.0
        dome_scale = 1.02 + 0.12 * (1.0 - math.exp(-4.0 * u))

    # Fire temperature drops smoothly from F1 (incandescent) -> F6 (cooling embers) -> F7+ (smoke)
    if fi <= 2:
        fire_temp = 1.00 if fi == 1 else 0.94
    elif fi <= 6:
        fire_temp = {3: 0.78, 4: 0.58, 5: 0.36, 6: 0.16}[fi]
    else:
        fire_temp = 0.0

    # Evaluate 16 tightly packed bulbous cauliflower lobes + track 1st & 2nd highest lobe for crevice glow!
    d1 = np.zeros_like(XX)
    d2 = np.zeros_like(XX)
    lobe_heat = np.zeros_like(XX)
    lobe_id = np.zeros_like(XX, dtype=np.int32)

    for idx, (lx, ly_rel, lrad, lrise, lspread, hbias) in enumerate(DOME_LOBES):
        wisp_sep = 1.0 + 0.18 * max(0.0, (fi - 6) / 9.0)
        late_shrink = 1.0 - 0.32 * max(0.0, (fi - 9) / 6.0)
        lobe_fade = 1.0
        if fi >= 9:
            stagger = (idx % 5) * 0.12
            lobe_fade = max(0.14, 1.0 - max(0.0, (fi - 8.5) / 6.5 - stagger * 0.55) * 0.70)

        cx = lx * dome_scale * (1.0 + lspread * u) * wisp_sep
        cy = BASE_Y + (ly_rel * dome_scale - lrise * (0.28 + 0.72 * u))
        rad = lrad * dome_scale * (1.0 + 0.10 * min(1.0, u * 2.5)) * late_shrink

        dx = nx - cx
        dy = ny - cy
        dist = np.sqrt(dx * dx + dy * dy)
        # Plump bulbous dome lobe profile
        val = np.clip(1.0 - (dist / max(0.05, rad)) ** 1.45, 0.0, 1.0) * lobe_fade

        # INVERTED CEL-SHADING per lobe:
        # Hottest at the bottom & inward side of each lobe, darkest (#1A120E) at the top/outer cap!
        out_dir_x = lx / max(0.12, math.hypot(lx, ly_rel))
        out_dir_y = -0.85  # top cap is dark
        cap_dot = (dx * out_dir_x * 0.55 + dy * out_dir_y * 0.85) / max(0.06, rad)
        # cap_dot is HIGH (+0.8) on top/outer cap, LOW (-0.8) on bottom/inner face
        # So heat_lobe is HIGH at bottom/inner and LOW on top/outer cap!
        heat_lobe = np.clip(0.56 - cap_dot * 0.52 + hbias, 0.0, 1.15)

        better1 = val > d1
        d2 = np.where(better1, d1, np.maximum(d2, val))
        d1 = np.where(better1, val, d1)
        lobe_heat = np.where(better1, heat_lobe, lobe_heat)
        lobe_id = np.where(better1, idx + 1, lobe_id)

    # Crevice glow where two cauliflower lobes overlap tightly!
    crevice_boost = np.clip(d2 * 1.15, 0.0, 0.45)

    # Ground-hugging low smoke puffs rolling outward left & right
    g_smoke = np.zeros_like(XX)
    g_lit = np.zeros_like(XX)
    for pidx, (gx, gy_rel, grad, gvx) in enumerate(GROUND_PUFFS):
        if fi < 2:
            continue
        gu = (fi - 2) / 13.0
        g_fade = 1.0 if fi < 10 else max(0.12, 1.0 - (fi - 9.5) / 5.5)
        cx = gx * (0.78 + 0.35 * (1.0 - math.exp(-3.2 * gu))) + gvx * gu * 0.45
        cy = BASE_Y + gy_rel - 0.05 * gu
        rad = grad * (0.85 + 0.25 * min(1.0, gu * 2.5)) * (1.0 - 0.25 * max(0.0, (fi - 10) / 5.0))
        dx = nx - cx
        dy = (ny - cy) * 1.25  # slightly squashed ground-hugging ellipse
        d = np.sqrt(dx * dx + dy * dy)
        val = np.clip(1.0 - (d / max(0.05, rad)) ** 1.4, 0.0, 1.0) * g_fade
        lit = np.clip(0.55 - (dx * 0.35 + dy * 0.85) / max(0.06, rad), 0.0, 1.0)
        better = val > g_smoke
        g_smoke = np.where(better, val, g_smoke)
        g_lit = np.where(better, lit, g_lit)

    # Combine cauliflower dome field (clip cleanly near ground baseline so it feels grounded)
    ground_clip = np.clip((BASE_Y + 0.10 - YY) / 0.10, 0.0, 1.0)
    dome_cloud = (d1 + (billow_noise - 0.46) * 0.24 + (detail_noise - 0.5) * 0.09) * edge_guard * ground_clip
    base_cloud = (g_smoke + (billow_noise - 0.46) * 0.22) * edge_guard * np.clip((BASE_Y + 0.16 - YY) / 0.08, 0.0, 1.0)

    # Chew-out internal alpha erosion starting at F7 (Frame 8) through F15 (Frame 16)!
    if fi >= 7:
        e_u = (fi - 6) / 9.0
        # Hollow out from the lower-center dome core outward!
        core_dist = np.sqrt(XX * XX + (YY - (BASE_Y - 0.28)) ** 2)
        core_hole = np.exp(-((core_dist / (0.42 + 0.26 * e_u)) ** 2.2)) * (0.68 + 0.50 * e_u)
        chew_field = (chew_noise * 0.68 + detail_noise * 0.32) * (0.56 + 0.92 * core_hole)
        chew_strength = (0.42 + 0.78 * (e_u ** 0.92))
        dome_cloud = dome_cloud - chew_field * chew_strength
        base_cloud = base_cloud - chew_field * (chew_strength * 1.05)

    thresh = 0.22 if fi < 13 else (0.245 if fi == 13 else (0.275 if fi == 14 else 0.315))
    dome_mask = dome_cloud > thresh
    base_mask = (base_cloud > thresh) & (~dome_mask)
    any_cloud = dome_mask | base_mask

    outline_px = 4 if fi <= 10 else (3 if fi <= 13 else 2)
    outline_mask = dilate_mask(any_cloud, outline_px)

    # Global bottom-core incandescent heat gradient
    base_heat = np.clip(1.0 - np.sqrt(XX * XX + ((YY - (BASE_Y - 0.14)) * 1.15) ** 2) / 0.72, 0.0, 1.0)

    # Paint outer ink silhouette
    rgba[outline_mask] = [0, 0, 0, 255]

    # Paint ground-hugging low smoke puffs (soft comic light/mid/dark gray)
    if np.any(base_mask):
        gs = g_lit * 0.65 + billow_noise * 0.25 + base_heat * 0.20 * fire_temp
        g_dark = base_mask & (gs <= 0.34)
        g_mid = base_mask & (gs > 0.34) & (gs <= 0.56)
        g_hi = base_mask & (gs > 0.56)
        rgba[g_dark] = [42, 37, 34, 255]
        rgba[g_mid] = [214, 210, 202, 255]
        rgba[g_hi] = [245, 242, 236, 255]
        # Warm rim light on ground puffs during peak flash
        if fire_temp > 0.4:
            g_warm = base_mask & (base_heat > 0.42) & (gs > 0.46)
            rgba[g_warm] = [255, 210, 63, 255]

    # Paint cauliflower dome with INVERTED CEL-SHADING during fire frames (F1..F6)
    # transitioning into heavy dark-capped comic billowing smoke (F7..F15)
    if np.any(dome_mask):
        if fire_temp > 0.01:
            # Inverted heat map: hottest at bottom + crevices, darkest charred cap at top/outer!
            heat = (
                lobe_heat * 0.58
                + base_heat * 0.42
                + crevice_boost * 0.65
                + (detail_noise - 0.5) * 0.14
            ) * (0.48 + 0.62 * fire_temp)

            # 4 crisp cel-shaded bands matching the Pinterest cauliflower fireball:
            # 1) Deep charred dark ink cap (#1A120E) on top/outer of every lobe
            # 2) Fiery orange band (#FF7A1A)
            # 3) Bright golden-yellow flame band (#FFD23F)
            # 4) Warm cream-yellow incandescent bottom/crevice core (#FFF8D6)
            rgba[dome_mask] = [26, 18, 14, 255]
            m_crimson = dome_mask & (heat > 0.36)
            m_orange = dome_mask & (heat > 0.52)
            m_white = dome_mask & (heat > 0.68)

            # As fire cools (F4..F6), outer charred caps lighten into billowing comic smoke tones!
            if fi >= 4:
                smoke_mix = (fi - 3) / 4.0  # 0.25 .. 0.75
                sm_shade = (1.0 - lobe_heat) * 0.45 + billow_noise * 0.35 + (1.0 - base_heat) * 0.20
                sm_char = dome_mask & (~m_crimson)
                sm_mid = sm_char & (sm_shade > 0.40)
                sm_lit = sm_char & (sm_shade > 0.58)
                rgba[sm_char] = [42, 37, 34, 255]
                if smoke_mix >= 0.45:
                    rgba[sm_mid] = [214, 210, 202, 255]
                    rgba[sm_lit] = [245, 242, 236, 255]
                else:
                    rgba[sm_mid] = [42, 37, 34, 255]
                    rgba[sm_lit] = [214, 210, 202, 255]

            rgba[m_crimson] = [255, 122, 26, 255]
            rgba[m_orange] = [255, 210, 63, 255]
            rgba[m_white] = [255, 248, 214, 255]
        else:
            # Pure cel-shaded comic billowing smoke (F7..F15) with dark underside & crisp white top
            sm_shade = (1.0 - lobe_heat) * 0.52 + billow_noise * 0.30 + (1.0 - base_heat) * 0.18
            rgba[dome_mask] = [42, 37, 34, 255]
            rgba[dome_mask & (sm_shade > 0.34)] = [214, 210, 202, 255]
            rgba[dome_mask & (sm_shade > 0.54)] = [245, 242, 236, 255]

        # Crisp comic ink fold creases between cauliflower lobes
        if fi <= 10:
            sx = np.roll(lobe_id, 2, axis=1)
            sy = np.roll(lobe_id, 2, axis=0)
            crease = dome_mask & ((lobe_id != sx) | (lobe_id != sy)) & (detail_noise > 0.44)
            # Don't ink over the blinding white incandescent core on F1-F2
            if fi <= 2:
                crease = crease & (base_heat < 0.72)
            rgba[crease] = [0, 0, 0, 255]

    # Overlay the Base Upward-Curling "Jagged Shockwave Crown" (F1..F5 = Frames 2..6)
    c_out, c_in, c_edge = render_shockwave_crown(fi, billow_noise, detail_noise)
    if np.any(c_edge):
        rgba[c_edge] = [0, 0, 0, 255]
        rgba[c_out] = [255, 248, 214, 255]
        rgba[c_in] = [0, 0, 0, 255]
        # Fiery orange accent along the inner tear of the crown on F1-F3
        if fi <= 3:
            c_red = c_in & (detail_noise > 0.56)
            rgba[c_red] = [255, 122, 26, 255]
        outline_mask = outline_mask | c_edge

    # Add tiny bright rising ember sparks above the dome (F1..F12)
    ember_alpha_mask = np.zeros_like(outline_mask)
    if 1 <= fi <= 12:
        eu = (fi - 1) / 11.0
        for ex0, ey0, evx, evy, esz, elife in EMBERS:
            if fi > elife:
                continue
            ex = ex0 + evx * eu
            ey = ey0 + evy * eu - 0.04 * (eu ** 2)
            er = esz * (1.0 - 0.45 * (fi / float(elife)))
            ed = np.sqrt((XX - ex) ** 2 + (YY - ey) ** 2)
            # Elongated radial spark streak (more dynamic than round beads)
            ang_e = math.atan2(evy, evx)
            ca, sa = math.cos(ang_e), math.sin(ang_e)
            dx_e = XX - ex
            dy_e = YY - ey
            par = dx_e * ca + dy_e * sa
            perp = -dx_e * sa + dy_e * ca
            ed_s = np.sqrt((par / 1.8) ** 2 + (perp * 1.15) ** 2)
            e_out = (ed_s < er + 0.009) & (edge_guard > 0.2)
            e_in = (ed_s < er) & (edge_guard > 0.2)
            rgba[e_out] = [0, 0, 0, 255]
            rgba[e_in] = [255, 248, 214, 255] if fi <= 2 else ([255, 210, 63, 255] if fi <= 4 else [255, 122, 26, 255])
            ember_alpha_mask = ember_alpha_mask | e_out

    final_mask = outline_mask | ember_alpha_mask
    rgba[:, :, 3] = smooth_alpha(final_mask)
    return rgba


def main() -> None:
    sheet = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    coverage = []
    for fi in range(16):
        r = fi // GRID
        c = fi % GRID
        frame = render_frame(fi)
        sheet[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = frame
        cov = float(np.mean(frame[:, :, 3] > 20)) * 100.0
        coverage.append((fi, cov))

    out_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "vfx", "bomb_v5_flipbook.png")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(sheet, mode="RGBA").save(out_path, optimize=True)

    bg = Image.new("RGBA", (SIZE, SIZE), (240, 236, 226, 255))
    bg.alpha_composite(Image.fromarray(sheet, mode="RGBA"))
    prev = bg.convert("RGB")
    draw = ImageDraw.Draw(prev)
    for i in range(1, GRID):
        draw.line([(i * CELL, 0), (i * CELL, SIZE)], fill=(180, 175, 165), width=2)
        draw.line([(0, i * CELL), (SIZE, i * CELL)], fill=(180, 175, 165), width=2)
    for fi in range(16):
        r = fi // GRID
        c = fi % GRID
        draw.text((c * CELL + 8, r * CELL + 6), f"F{fi+1} ({coverage[fi][1]:.1f}%)", fill=(42, 37, 34))
    prev.save("/tmp/bomb_v5_flipbook_preview_v3.png")

    print("Saved:", out_path, "bytes:", os.path.getsize(out_path))
    for fi, cov in coverage:
        print(f"  F{fi+1:02d}: {cov:5.1f}% opaque")


if __name__ == "__main__":
    main()
