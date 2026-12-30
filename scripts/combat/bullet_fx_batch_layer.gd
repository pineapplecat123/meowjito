class_name BulletFxBatchLayer
extends Node2D

## Single-node batched _draw() renderer for multi-effect bullet overlays +
## cocktail color mixer. Zero per-bullet child nodes, zero runtime instantiate().
##
## Orthogonal 4-channel bitmasks (aligned with LiquidFxProfile):
##   fx_body_mask  : BODY_FIRE (1), BODY_TOXIC (2), BODY_OIL (4), BODY_HEAVY (8)
##   fx_deco_mask  : DECO_ICE (1), DECO_LIGHTNING (2), DECO_CHARM (4), DECO_FRAGILE (8)
##   fx_field_mask : FIELD_GRAVITY (1), FIELD_REPEL (2), FIELD_VORTEX (4)
##   fx_shape_mask : SHAPE_PIERCE (1), SHAPE_HOMING (2), SHAPE_PRESSURE (4), SHAPE_TIMED_BOMB (8)

const BODY_FIRE := 1
const BODY_TOXIC := 2
const BODY_OIL := 4
const BODY_HEAVY := 8

const DECO_ICE := 1
const DECO_LIGHTNING := 2
const DECO_CHARM := 4
const DECO_FRAGILE := 8

const FIELD_GRAVITY := 1
const FIELD_REPEL := 2
const FIELD_VORTEX := 4

const SHAPE_PIERCE := 1
const SHAPE_HOMING := 2
const SHAPE_PRESSURE := 4
const SHAPE_TIMED_BOMB := 8

## Unified 15-bit fx_flags constants (100% compatible with both fx_flags and 4-channel masks).
const FX_FIRE := 1 << 0
const FX_POISON := 1 << 1
const FX_OIL := 1 << 2
const FX_HEAVY := 1 << 3
const FX_ICE := 1 << 4
const FX_LIGHTNING := 1 << 5
const FX_CHARM := 1 << 6
const FX_FRAGILE := 1 << 7
const FX_ATTRACT := 1 << 8
const FX_REPEL := 1 << 9
const FX_VORTEX := 1 << 10
const FX_PIERCE := 1 << 11
const FX_HOMING := 1 << 12
const FX_PRESSURE := 1 << 13
const FX_BOMB := 1 << 14


static func unpack_fx_masks(fx: Dictionary) -> Dictionary:
	var flags := int(fx.get("fx_flags", 0))
	var bm := int(fx.get("fx_body_mask", 0))
	var dm := int(fx.get("fx_deco_mask", 0))
	var fm := int(fx.get("fx_field_mask", 0))
	var sm := int(fx.get("fx_shape_mask", 0))
	if flags != 0:
		bm |= (flags & 0xF)
		dm |= ((flags >> 4) & 0xF)
		fm |= ((flags >> 8) & 0x7)
		sm |= ((flags >> 11) & 0xF)
	return {
		"body_mask": bm,
		"deco_mask": dm,
		"field_mask": fm,
		"shape_mask": sm,
		"fx_flags": flags | (bm & 0xF) | ((dm & 0xF) << 4) | ((fm & 0x7) << 8) | ((sm & 0xF) << 11),
	}

const INK := Color(0.086, 0.086, 0.086, 1.0)
const PAPER := Color(0.980, 0.965, 0.929, 1.0)
const FIRE_OUTER := Color("#FF5A1F")
const FIRE_CORE := Color("#FFD24A")
const TOXIC_EDGE := Color("#47D147")
const TOXIC_BUBBLE := Color("#B6F23A")
const OIL_BASE := Color("#1A1B22")
const OIL_SHEEN := Color("#7F90AA")
const ICE_BLUE := Color("#7AA7FF")
const ICE_CORE := Color("#EAF3FF")
const VOLT_GOLD := Color("#FFE84A")
const VOLT_CORE := Color("#FFFFFF")
const CHARM_PINK := Color("#E84A98")
const FRAGILE_RED := Color("#FF4B5C")
const GRAVITY_VIOLET := Color("#7A4DFF")
const REPEL_CYAN := Color("#29C7E8")
const VORTEX_PLUM := Color("#9A6BFF")
const BOMB_RED := Color("#E02828")

var _entries: Array = []
var _lod_level: int = 0
var _anim_time: float = 0.0
var last_draw_stats: Dictionary = {
	"entry_count": 0,
	"lod_level": 0,
	"body_drawn": 0,
	"deco_drawn": 0,
	"field_drawn": 0,
	"shape_drawn": 0,
	"micro_details_drawn": 0,
	"accent_glints_drawn": 0,
}


## Keep effect colors vivid and readable on both light paper (#F2EFE6) and dark themes.
static func _vivid_cocktail_ink(c: Color) -> Color:
	var out := Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0), 1.0)
	var s := out.s
	var v := out.v
	if s >= 0.12:
		s = clampf(maxf(s, 0.56), 0.0, 0.96)
		v = clampf(v, 0.44, 0.96)
		out = Color.from_hsv(out.h, s, v, 1.0)
	else:
		# Neutral/achromatic ink: keep readable without collapsing into invisible white or pure black.
		v = clampf(v, 0.24, 0.88)
		out = Color(v, v, v, 1.0)
	return out


static func _color_pair_contrast(a: Color, b: Color) -> float:
	var dh := absf(a.h - b.h)
	dh = minf(dh, 1.0 - dh) * 2.0
	var dv := absf(a.v - b.v)
	var ds := absf(a.s - b.s)
	var rgb_dist := Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
	return dh * 1.35 + dv * 0.45 + ds * 0.20 + rgb_dist * 0.35


static func _is_valid_color(v: Variant) -> bool:
	return v is Color and (v as Color).a > 0.01


## Pure cocktail color resolver:
## - 0 colors -> ThemePalette bullet_primary (or default_color)
## - 1 color  -> vivid primary + subtle same-hue secondary for water-bead depth
## - 2..4 colors -> NEVER averages RGB (which turns red+green into muddy brown/gray);
##   selects the highest-contrast pair as primary/secondary and preserves a 3rd distinct
##   accent color for stratified cocktail rendering.
static func resolve_cocktail_colors(
	fx_colors: Variant,
	primary_hint: Variant = null,
	secondary_hint: Variant = null,
	default_color: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> Dictionary:
	var fallback := default_color
	if fallback.a <= 0.001:
		fallback = IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON)
	fallback = Color(fallback.r, fallback.g, fallback.b, 1.0)

	var cols: Array[Color] = []
	if fx_colors is PackedColorArray:
		for c in (fx_colors as PackedColorArray):
			if c.a > 0.01:
				var vc := _vivid_cocktail_ink(c)
				if not _has_near_color(cols, vc):
					cols.append(vc)
					if cols.size() >= 4:
						break
	elif fx_colors is Array:
		for item in (fx_colors as Array):
			if item is Color and (item as Color).a > 0.01:
				var vc := _vivid_cocktail_ink(item as Color)
				if not _has_near_color(cols, vc):
					cols.append(vc)
					if cols.size() >= 4:
						break

	var has_p := _is_valid_color(primary_hint)
	var has_s := _is_valid_color(secondary_hint)

	if cols.is_empty():
		if has_p and has_s:
			var p := _vivid_cocktail_ink(primary_hint as Color)
			var s := _vivid_cocktail_ink(secondary_hint as Color)
			var distinct := _color_pair_contrast(p, s) > 0.14
			return {
				"primary": p,
				"secondary": s,
				"accent": s,
				"has_multi": distinct,
				"color_count": 2 if distinct else 1,
			}
		if has_p:
			var p1 := _vivid_cocktail_ink(primary_hint as Color)
			var s1 := p1.lightened(0.14) if p1.v < 0.72 else p1.darkened(0.14)
			return {
				"primary": p1,
				"secondary": s1,
				"accent": s1,
				"has_multi": false,
				"color_count": 1,
			}
		return {
			"primary": fallback,
			"secondary": fallback,
			"accent": fallback,
			"has_multi": false,
			"color_count": 0,
		}

	if cols.size() == 1:
		var p_only := _vivid_cocktail_ink(primary_hint as Color) if has_p else cols[0]
		var s_only := _vivid_cocktail_ink(secondary_hint as Color) if has_s else (
			p_only.lightened(0.14) if p_only.v < 0.72 else p_only.darkened(0.14)
		)
		var distinct_single := has_s and _color_pair_contrast(p_only, s_only) > 0.18
		return {
			"primary": p_only,
			"secondary": s_only,
			"accent": s_only,
			"has_multi": distinct_single,
			"color_count": 2 if distinct_single else 1,
		}

	# 2..4 colors: pick the highest-contrast pair (never RGB-averaged).
	var p_col: Color
	var s_col: Color
	var best_i := 0
	var best_j := 1
	if has_p and has_s and _color_pair_contrast(primary_hint as Color, secondary_hint as Color) > 0.14:
		p_col = _vivid_cocktail_ink(primary_hint as Color)
		s_col = _vivid_cocktail_ink(secondary_hint as Color)
	else:
		var best_score := -1.0
		for i in cols.size():
			for j in range(i + 1, cols.size()):
				var sc := _color_pair_contrast(cols[i], cols[j])
				if sc > best_score:
					best_score = sc
					best_i = i
					best_j = j
		p_col = cols[best_i]
		s_col = cols[best_j]

	var accent_col := s_col
	if cols.size() >= 3:
		var best_accent_score := -1.0
		for k in cols.size():
			var c_k := cols[k]
			var min_d := minf(_color_pair_contrast(c_k, p_col), _color_pair_contrast(c_k, s_col))
			if min_d > best_accent_score:
				best_accent_score = min_d
				accent_col = c_k

	return {
		"primary": p_col,
		"secondary": s_col,
		"accent": accent_col,
		"has_multi": true,
		"color_count": cols.size(),
	}


static func _has_near_color(list: Array[Color], target: Color) -> bool:
	for c in list:
		if Vector3(c.r - target.r, c.g - target.g, c.b - target.b).length() < 0.08:
			return true
	return false


func set_entries(entries: Array, lod_level: int, anim_time: float) -> void:
	_entries = entries
	_lod_level = clampi(lod_level, 0, 2)
	_anim_time = anim_time
	var body_drawn := 0
	var deco_drawn := 0
	var field_drawn := 0
	var shape_drawn := 0
	var micro_drawn := 0
	var accent_drawn := 0
	for e_var in _entries:
		var e: Dictionary = e_var
		var bm := int(e.get("body_mask", 0))
		var dm := int(e.get("deco_mask", 0))
		var fm := int(e.get("field_mask", 0))
		var sm := int(e.get("shape_mask", 0))
		if bm != 0:
			body_drawn += 1
			if _lod_level == 0 and (bm & (BODY_FIRE | BODY_TOXIC)) != 0:
				micro_drawn += 1
		if dm != 0:
			deco_drawn += 1
			if _lod_level == 0 and (dm & (DECO_ICE | DECO_LIGHTNING)) != 0:
				micro_drawn += 1
		if fm != 0:
			field_drawn += 1
		if sm != 0:
			shape_drawn += 1
		if int(e.get("color_count", 0)) >= 3 and _lod_level < 2:
			accent_drawn += 1
	last_draw_stats = {
		"entry_count": _entries.size(),
		"lod_level": _lod_level,
		"body_drawn": body_drawn,
		"deco_drawn": deco_drawn,
		"field_drawn": field_drawn,
		"shape_drawn": shape_drawn,
		"micro_details_drawn": micro_drawn,
		"accent_glints_drawn": accent_drawn,
	}
	visible = not _entries.is_empty()
	if visible:
		queue_redraw()


func clear_entries() -> void:
	if _entries.is_empty() and not visible:
		return
	_entries = []
	last_draw_stats = {
		"entry_count": 0,
		"lod_level": _lod_level,
		"body_drawn": 0,
		"deco_drawn": 0,
		"field_drawn": 0,
		"shape_drawn": 0,
		"micro_details_drawn": 0,
		"accent_glints_drawn": 0,
	}
	visible = false


func _draw() -> void:
	if _entries.is_empty():
		return
	var ink_col := IFUITheme.palette_color("ink", INK)
	for e_var in _entries:
		var e: Dictionary = e_var
		var pos: Vector2 = e["pos"]
		var dir: Vector2 = e["dir"]
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		else:
			dir = dir.normalized()
		var r := maxf(float(e.get("radius", 10.0)), 3.0)
		var alpha := clampf(float(e.get("alpha", 1.0)), 0.12, 1.0)
		var seed_i := int(e.get("seed", 0))
		var phase := float(seed_i % 97) * 0.41
		var bm := int(e.get("body_mask", 0))
		var dm := int(e.get("deco_mask", 0))
		var fm := int(e.get("field_mask", 0))
		var sm := int(e.get("shape_mask", 0))
		var primary: Color = e.get("primary", IFUITheme.CRIMSON)
		var accent: Color = e.get("accent", primary)
		var color_count := int(e.get("color_count", 0))

		# Channel 3: Outer Force Field (drawn first so bead & close deco stay crisp on top)
		if fm != 0:
			_draw_field_channel(pos, r, fm, alpha, phase, ink_col)

		# Channel 1: Body / Edge modifiers hugging the water bead
		if bm != 0:
			_draw_body_channel(pos, dir, r, bm, alpha, phase, ink_col)

		# 3rd-color cocktail accent crescent when carrying 3..4 distinct effect colors
		if color_count >= 3 and _lod_level < 2:
			var ac := Color(accent.r, accent.g, accent.b, 0.90 * alpha)
			var perp := Vector2(-dir.y, dir.x)
			var dot_p := pos - dir * (r * 0.42) + perp * (r * 0.52)
			draw_circle(dot_p, maxf(2.2, r * 0.24), Color(ink_col.r, ink_col.g, ink_col.b, 0.80 * alpha))
			draw_circle(dot_p, maxf(1.4, r * 0.16), ac)

		# Channel 4: Geometric Shape modifiers
		if sm != 0:
			var urgency := clampf(float(e.get("bomb_urgency", 0.0)), 0.0, 1.0)
			_draw_shape_channel(pos, dir, r, sm, alpha, phase, primary, urgency, ink_col)

		# Channel 2: Close Micro-Decorations
		if dm != 0:
			_draw_deco_channel(pos, dir, r, dm, alpha, phase, ink_col)


func _draw_body_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.90 * alpha)
	# BODY_HEAVY: thickened bold ink outline for visual weight
	if (mask & BODY_HEAVY) != 0:
		draw_arc(pos, r * 1.04, 0.0, TAU, 16 if _lod_level < 2 else 12, ink_a, maxf(2.2, r * 0.20), false)

	# BODY_OIL: glossy black oil-film arc + slate sheen highlight
	if (mask & BODY_OIL) != 0:
		var base_ang := dir.angle() - 0.55
		draw_arc(pos, r * 0.92, base_ang, base_ang + 1.45, 10, Color(OIL_BASE.r, OIL_BASE.g, OIL_BASE.b, 0.88 * alpha), maxf(2.0, r * 0.22), false)
		draw_arc(pos, r * 0.78, base_ang + 0.18, base_ang + 1.10, 8, Color(OIL_SHEEN.r, OIL_SHEEN.g, OIL_SHEEN.b, 0.82 * alpha), maxf(1.2, r * 0.11), false)

	# BODY_FIRE: flickering pixel flame tongues along the leeward/top rim
	if (mask & BODY_FIRE) != 0:
		var back := -dir
		var perp := Vector2(-dir.y, dir.x)
		var tuft_count := 3 if _lod_level == 0 else 2
		for i in tuft_count:
			var lat := (float(i) - float(tuft_count - 1) * 0.5) * 0.72
			var flick := 0.82 + 0.32 * sin(_anim_time * 18.0 + phase + float(i) * 2.1)
			var base_p := pos + (back * 0.72 + perp * lat * 0.78).normalized() * (r * 0.92)
			var tip_p := base_p + (back * 0.85 + perp * lat * 0.35).normalized() * (r * 0.58 * flick)
			var side := perp * (r * 0.26)
			var poly := PackedVector2Array([base_p - side, tip_p, base_p + side])
			draw_colored_polygon(poly, Color(FIRE_OUTER.r, FIRE_OUTER.g, FIRE_OUTER.b, 0.92 * alpha))
			draw_polyline(PackedVector2Array([base_p - side, tip_p, base_p + side]), ink_a, 1.3, false)
			if _lod_level == 0:
				var inner_tip := base_p.lerp(tip_p, 0.58)
				draw_circle(inner_tip, maxf(1.3, r * 0.13), Color(FIRE_CORE.r, FIRE_CORE.g, FIRE_CORE.b, 0.95 * alpha))

	# BODY_TOXIC: corroded acid rim arcs + micro-bubbles (bubbles off at LOD 1/2)
	if (mask & BODY_TOXIC) != 0:
		var tox_c := Color(TOXIC_EDGE.r, TOXIC_EDGE.g, TOXIC_EDGE.b, 0.92 * alpha)
		var segs := 4 if _lod_level < 2 else 3
		for i in segs:
			var a0 := _anim_time * 2.4 + phase + float(i) * (TAU / float(segs))
			draw_arc(pos, r * 1.03, a0, a0 + 0.52, 5, tox_c, maxf(1.6, r * 0.15), false)
		if _lod_level == 0:
			for b_idx in 2:
				var bt := fposmod(_anim_time * 1.9 + phase * 0.37 + float(b_idx) * 0.5, 1.0)
				var bang := phase + float(b_idx) * 2.6 + bt * 0.7
				var bp := pos + Vector2.from_angle(bang) * (r * (0.98 + bt * 0.42))
				var br := maxf(1.4, r * (0.16 - bt * 0.06))
				draw_circle(bp, br + 0.7, ink_a)
				draw_circle(bp, br, Color(TOXIC_BUBBLE.r, TOXIC_BUBBLE.g, TOXIC_BUBBLE.b, (1.0 - bt * 0.6) * alpha))


func _draw_deco_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.88 * alpha)
	# DECO_ICE: frost-blue #7AA7FF rim glint + orbiting small pixel ice crystals
	if (mask & DECO_ICE) != 0:
		var ice_c := Color(ICE_BLUE.r, ICE_BLUE.g, ICE_BLUE.b, 0.94 * alpha)
		var core_c := Color(ICE_CORE.r, ICE_CORE.g, ICE_CORE.b, 0.96 * alpha)
		draw_arc(pos, r * 1.02, -2.4, -0.8, 8, ice_c, maxf(1.6, r * 0.14), false)
		var crystal_count := 2 if _lod_level < 2 else 1
		for i in crystal_count:
			var ang := _anim_time * 3.1 + phase + float(i) * PI
			var cp := pos + Vector2.from_angle(ang) * (r * 1.24)
			var cs := maxf(2.4, r * 0.28)
			var d := PackedVector2Array([
				cp + Vector2(0.0, -cs),
				cp + Vector2(cs * 0.72, 0.0),
				cp + Vector2(0.0, cs),
				cp + Vector2(-cs * 0.72, 0.0),
			])
			draw_colored_polygon(d, ice_c)
			draw_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), ink_a, 1.2, false)
			if _lod_level == 0:
				draw_circle(cp, cs * 0.32, core_c)

	# DECO_LIGHTNING: 2 jagged pixel lightning arcs hugging opposite flanks
	if (mask & DECO_LIGHTNING) != 0:
		var bolt_c := Color(VOLT_GOLD.r, VOLT_GOLD.g, VOLT_GOLD.b, 0.96 * alpha)
		var core_c := Color(VOLT_CORE.r, VOLT_CORE.g, VOLT_CORE.b, 0.92 * alpha)
		var arcs := 2 if _lod_level < 2 else 1
		var tick := floorf(_anim_time * 22.0 + phase * 3.0)
		for i in arcs:
			var a_mid := dir.angle() + (PI * 0.5 if i == 0 else -PI * 0.5) + sin(tick * 1.7 + float(i) * 3.1) * 0.28
			var pts := PackedVector2Array()
			var steps := 4 if _lod_level == 0 else 3
			for s_i in steps + 1:
				var u := float(s_i) / float(steps)
				var ang := a_mid + (u - 0.5) * 1.35
				var jag := (1.0 if (s_i % 2 == 0) else -1.0) * (0.14 if s_i > 0 and s_i < steps else 0.0)
				pts.append(pos + Vector2.from_angle(ang) * (r * (1.16 + jag)))
			draw_polyline(pts, ink_a, 3.0, false)
			draw_polyline(pts, bolt_c, 1.8, false)
			if _lod_level == 0:
				draw_polyline(pts, core_c, 0.9, false)

	# DECO_CHARM: compact magenta pixel heart hovering near upper rim
	if (mask & DECO_CHARM) != 0:
		var bob := sin(_anim_time * 5.2 + phase) * (r * 0.12)
		var hp := pos + Vector2(0.0, -r * 1.28 + bob)
		var hs := maxf(2.6, r * 0.30)
		var heart := PackedVector2Array([
			hp + Vector2(0.0, hs * 0.95),
			hp + Vector2(-hs * 0.95, -hs * 0.15),
			hp + Vector2(-hs * 0.50, -hs * 0.78),
			hp + Vector2(0.0, -hs * 0.25),
			hp + Vector2(hs * 0.50, -hs * 0.78),
			hp + Vector2(hs * 0.95, -hs * 0.15),
		])
		draw_colored_polygon(heart, Color(CHARM_PINK.r, CHARM_PINK.g, CHARM_PINK.b, 0.96 * alpha))
		var outline := heart.duplicate()
		outline.append(heart[0])
		draw_polyline(outline, ink_a, 1.3, false)

	# DECO_FRAGILE: pulsing cross-hair highlight glint
	if (mask & DECO_FRAGILE) != 0:
		var pulse := 0.65 + 0.35 * sin(_anim_time * 11.0 + phase)
		var arm := r * (0.68 + 0.28 * pulse)
		var fc := Color(FRAGILE_RED.r, FRAGILE_RED.g, FRAGILE_RED.b, 0.92 * alpha)
		var pc := Color(PAPER.r, PAPER.g, PAPER.b, 0.95 * alpha)
		draw_line(pos + Vector2(-arm, 0.0), pos + Vector2(arm, 0.0), fc, 2.2, false)
		draw_line(pos + Vector2(0.0, -arm), pos + Vector2(0.0, arm), fc, 2.2, false)
		draw_line(pos + Vector2(-arm * 0.65, 0.0), pos + Vector2(arm * 0.65, 0.0), pc, 1.1, false)
		draw_line(pos + Vector2(0.0, -arm * 0.65), pos + Vector2(0.0, arm * 0.65), pc, 1.1, false)


func _draw_field_channel(pos: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	# FIELD_GRAVITY: inward-contracting dashed pixel ring
	if (mask & FIELD_GRAVITY) != 0:
		var t := fposmod(_anim_time * 1.45 + phase * 0.21, 1.0)
		var rr := r * lerpf(1.92, 1.18, t)
		var fa := (0.35 + 0.65 * sin(t * PI)) * alpha
		var gc := Color(GRAVITY_VIOLET.r, GRAVITY_VIOLET.g, GRAVITY_VIOLET.b, fa)
		var segs := 8 if _lod_level < 2 else 6
		var step := TAU / float(segs)
		for i in segs:
			var a0 := float(i) * step + _anim_time * 0.8
			draw_arc(pos, rr, a0, a0 + step * 0.48, 3, gc, 1.8, false)

	# FIELD_REPEL: outward-expanding crisp pulse ring
	if (mask & FIELD_REPEL) != 0:
		var t2 := fposmod(_anim_time * 1.65 + phase * 0.33, 1.0)
		var rr2 := r * lerpf(1.14, 2.02, t2)
		var fa2 := (1.0 - t2) * 0.88 * alpha
		var rc := Color(REPEL_CYAN.r, REPEL_CYAN.g, REPEL_CYAN.b, fa2)
		draw_arc(pos, rr2, 0.0, TAU, 16 if _lod_level < 2 else 10, rc, 1.8, false)

	# FIELD_VORTEX: 2 tight rotating pixel spiral arcs
	if (mask & FIELD_VORTEX) != 0:
		var vc := Color(VORTEX_PLUM.r, VORTEX_PLUM.g, VORTEX_PLUM.b, 0.86 * alpha)
		var ink_v := Color(ink.r, ink.g, ink.b, 0.65 * alpha)
		var base_a := _anim_time * 4.8 + phase
		var pts_per_arc := 6 if _lod_level < 2 else 4
		for arm in 2:
			var pts := PackedVector2Array()
			for k in pts_per_arc:
				var u := float(k) / float(pts_per_arc - 1)
				var ang := base_a + float(arm) * PI + u * 1.75
				var sr := r * lerpf(1.18, 1.78, u)
				pts.append(pos + Vector2.from_angle(ang) * sr)
			draw_polyline(pts, ink_v, 2.6, false)
			draw_polyline(pts, vc, 1.5, false)


func _draw_shape_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, primary: Color, urgency: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.92 * alpha)
	var perp := Vector2(-dir.y, dir.x)

	# SHAPE_PIERCE: sharp pixel spearhead / drill tip extending along velocity
	if (mask & SHAPE_PIERCE) != 0:
		var tip := pos + dir * (r * 1.76)
		var base_l := pos + dir * (r * 0.52) - perp * (r * 0.52)
		var base_r := pos + dir * (r * 0.52) + perp * (r * 0.52)
		var spear := PackedVector2Array([base_l, tip, base_r])
		var fill := primary.lightened(0.28)
		draw_colored_polygon(spear, Color(fill.r, fill.g, fill.b, 0.94 * alpha))
		draw_polyline(PackedVector2Array([base_l, tip, base_r]), ink_a, 1.8, false)

	# SHAPE_HOMING: compact directional aiming chevron ahead of the nose
	if (mask & SHAPE_HOMING) != 0:
		var nose := pos + dir * (r * 1.42)
		var wing_l := pos + dir * (r * 0.95) - perp * (r * 0.44)
		var wing_r := pos + dir * (r * 0.95) + perp * (r * 0.44)
		var chev := PackedVector2Array([wing_l, nose, wing_r])
		draw_polyline(chev, ink_a, 3.0, false)
		draw_polyline(chev, Color(PAPER.r, PAPER.g, PAPER.b, 0.96 * alpha), 1.5, false)

	# SHAPE_PRESSURE: high-pressure white core with rapid micro-jitter
	if (mask & SHAPE_PRESSURE) != 0:
		var jx := sin(_anim_time * 42.0 + phase) * maxf(0.8, r * 0.10)
		var jy := cos(_anim_time * 37.0 + phase * 1.3) * maxf(0.8, r * 0.10)
		var cp := pos + Vector2(jx, jy)
		var cr := maxf(2.2, r * 0.34)
		draw_circle(cp, cr + 1.0, ink_a)
		draw_circle(cp, cr, Color(1.0, 1.0, 1.0, 0.96 * alpha))

	# SHAPE_TIMED_BOMB: blinking warning ring accelerating with bomb_urgency
	if (mask & SHAPE_TIMED_BOMB) != 0:
		var freq := lerpf(3.5, 14.0, urgency)
		var blink_on := sin(_anim_time * TAU * freq + phase) >= 0.0
		var ring_col := Color(BOMB_RED.r, BOMB_RED.g, BOMB_RED.b, 0.95 * alpha) if blink_on else ink_a
		var rr := r * (1.28 + 0.12 * urgency)
		draw_arc(pos, rr, 0.0, TAU, 16 if _lod_level < 2 else 10, ring_col, 2.2 if blink_on else 1.6, false)
