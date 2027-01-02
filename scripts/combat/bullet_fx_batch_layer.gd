class_name BulletFxBatchLayer
extends Node2D

## Single-node batched _draw() renderer for multi-effect bullet overlays,
## cocktail color mixer, flying oil drips, and pooled enemy-hit elemental FX.
## Zero per-bullet child nodes, zero runtime instantiate().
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

## High-bit packing flags for INSTANCE_CUSTOM.a in bullet_liquid_sprite.gdshader.
const SHADER_BIT_HEAVY_OUTLINE := 32
const SHADER_BIT_PIERCE_SPEAR := 64
const SHADER_BIT_HOMING_GLOW := 128
const SHADER_BIT_BOMB_BLACK := 256
const SHADER_BIT_OIL_DARK := 512

const HIT_FX_SUPPORTED_MASK := FX_FIRE | FX_POISON | FX_ICE | FX_FRAGILE | FX_BOMB
const MAX_OIL_DRIPS := 48
const MAX_HIT_FX := 40
const LOD2_MAX_HIT_FX := 18
const MAX_SCORCH_MARKS := 36
const LOD2_MAX_SCORCH_MARKS := 16


static func pack_shader_variant(base_variant: int, fx_flags: int) -> int:
	var v := base_variant & 31
	if (fx_flags & FX_HEAVY) != 0:
		v |= SHADER_BIT_HEAVY_OUTLINE
	if (fx_flags & FX_PIERCE) != 0:
		v |= SHADER_BIT_PIERCE_SPEAR
	if (fx_flags & FX_HOMING) != 0:
		v |= SHADER_BIT_HOMING_GLOW
	if (fx_flags & FX_BOMB) != 0:
		v |= SHADER_BIT_BOMB_BLACK
	if (fx_flags & FX_OIL) != 0:
		v |= SHADER_BIT_OIL_DARK
	return v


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
const FIRE_GLOW := Color("#FF4A14")
const FIRE_OUTER := Color("#FF3B14")
const FIRE_MID := Color("#FF8C1A")
const FIRE_CORE := Color("#FFF07A")
const TOXIC_EDGE := Color("#2CE63B")
const TOXIC_BUBBLE := Color("#8CFF2E")
const TOXIC_CYAN := Color("#00E896")
const OIL_BASE := Color("#121016")
const OIL_DEEP := Color("#1D1A22")
const OIL_SHEEN := Color("#788AA6")
const ICE_BLUE := Color("#7AA7FF")
const ICE_CORE := Color("#EAF3FF")
const VOLT_GOLD := Color("#FFE84A")
const VOLT_CORE := Color("#FFFFFF")
const CHARM_PINK := Color("#FF3B9A")
const CHARM_LIGHT := Color("#FF85C2")
const BLOOD_RED := Color("#E01428")
const BLOOD_DARK := Color("#8A0B18")
const GRAVITY_VIOLET := Color("#7A4DFF")
const REPEL_CYAN := Color("#29E0FF")
const VORTEX_PLUM := Color("#A96BFF")
const VORTEX_LIGHT := Color("#D9B8FF")
const HOMING_PURPLE := Color("#C84BFF")
const HOMING_GLOW := Color("#DF6BFF")
const BOMB_RED := Color("#FF3622")
const BOMB_SPARK := Color("#FFCC33")
const BOMB_SMOKE := Color("#24222B")
const FUSE_CORD := Color("#C8A878")

var _entries: Array = []
var _lod_level: int = 0
var _anim_time: float = 0.0
var _oil_drips: Array = []
var _oil_emit_timers: Dictionary = {}
var _hit_fx: Array = []
var _hit_fx_spawned_total: int = 0
var _scorch_marks: Array = []
var _scorch_spawned_total: int = 0
var _oil_drips_spawned_total: int = 0
var _rng := RandomNumberGenerator.new()
var _quality_rev: int = -1
var _max_scorch_marks: int = MAX_SCORCH_MARKS
var _max_hit_fx: int = MAX_HIT_FX
var _max_draw_calls: int = 300
var _world_projector: Callable = Callable()
var last_draw_call_estimate: int = 0
var _max_oil_drips: int = MAX_OIL_DRIPS
var _tri_pts: PackedVector2Array = PackedVector2Array()
var _tri_cols: PackedColorArray = PackedColorArray()
var _tri_idx: PackedInt32Array = PackedInt32Array()
var last_tri_count: int = 0
var scorch_marks_routed_to_3d: bool = false

var last_draw_stats: Dictionary = {
	"entry_count": 0,
	"lod_level": 0,
	"body_drawn": 0,
	"deco_drawn": 0,
	"field_drawn": 0,
	"shape_drawn": 0,
	"micro_details_drawn": 0,
	"accent_glints_drawn": 0,
	"oil_drips_active": 0,
	"oil_drips_spawned_total": 0,
	"hit_fx_active": 0,
	"hit_fx_spawned_total": 0,
}


func _init() -> void:
	_rng.seed = 20261230
	_sync_quality_caps()


func set_world_projector(proj: Callable) -> void:
	_world_projector = proj


func uses_world_space() -> bool:
	return _world_projector.is_valid()


func _resolve_draw_point(pos: Vector2, base_scale: float, cull_on: bool, cull_rect: Rect2) -> Dictionary:
	if _world_projector.is_valid():
		var pr: Variant = _world_projector.call(pos)
		if pr is Dictionary and bool((pr as Dictionary).get("ok", false)):
			var scr: Vector2 = (pr as Dictionary)["screen"]
			if cull_on and not cull_rect.has_point(scr):
				return {"ok": false}
			return {
				"ok": true,
				"pos": scr,
				"scale": base_scale * float((pr as Dictionary).get("scale", 1.0)),
			}
		return {"ok": false}
	if cull_on and not cull_rect.has_point(pos):
		return {"ok": false}
	return {"ok": true, "pos": pos, "scale": base_scale}


func _sync_quality_caps() -> void:
	var rev := GameSettings.get_quality_revision()
	if rev == _quality_rev:
		return
	_quality_rev = rev
	var prof := GameSettings.get_quality_profile()
	_max_scorch_marks = maxi(4, int(prof.get("max_scorch_marks", MAX_SCORCH_MARKS)))
	_max_hit_fx = maxi(6, int(prof.get("max_hit_fx", MAX_HIT_FX)))
	_max_draw_calls = clampi(int(prof.get("max_vfx_draw_calls", 300)), 80, 300)
	var q := str(prof.get("id", "high"))
	_max_oil_drips = MAX_OIL_DRIPS if q == "high" else (32 if q == "standard" else 18)
	while _scorch_marks.size() > _max_scorch_marks:
		_scorch_marks.pop_front()
	while _hit_fx.size() > _max_hit_fx:
		_hit_fx.pop_front()
	while _oil_drips.size() > _max_oil_drips:
		_oil_drips.pop_front()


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
## - 2..4 colors -> NEVER averages RGB; selects the highest-contrast pair.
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


## Advance pooled oil drips & enemy-hit elemental FX (zero child nodes).
func step_pools(dt: float) -> void:
	var step_dt := clampf(dt, 0.0, 0.05)
	if step_dt <= 0.0:
		return
	var changed := false
	if not _oil_drips.is_empty():
		var kept_drips: Array = []
		for d_var in _oil_drips:
			var d: Dictionary = d_var
			var age := float(d["age"]) + step_dt
			if age >= float(d["life"]):
				continue
			var vel: Vector2 = d["vel"]
			vel.y += 340.0 * step_dt
			d["vel"] = vel
			d["pos"] = (d["pos"] as Vector2) + vel * step_dt
			d["age"] = age
			kept_drips.append(d)
		_oil_drips = kept_drips
		changed = true

	if not _hit_fx.is_empty():
		var kept_hits: Array = []
		for h_var in _hit_fx:
			var h: Dictionary = h_var
			var age := float(h["age"]) + step_dt
			if age >= float(h["life"]):
				continue
			h["age"] = age
			kept_hits.append(h)
		_hit_fx = kept_hits
		changed = true

	if not _scorch_marks.is_empty():
		var kept_scorch: Array = []
		for sc_var in _scorch_marks:
			var sm_d: Dictionary = sc_var
			var age := float(sm_d["age"]) + step_dt
			if age >= float(sm_d["life"]):
				continue
			sm_d["age"] = age
			kept_scorch.append(sm_d)
		_scorch_marks = kept_scorch
		changed = true

	if changed:
		last_draw_stats["oil_drips_active"] = _oil_drips.size()
		last_draw_stats["hit_fx_active"] = _hit_fx.size()
		last_draw_stats["scorch_marks_active"] = _scorch_marks.size()
		visible = (not _entries.is_empty()) or (not _oil_drips.is_empty()) or (not _hit_fx.is_empty()) or (not _scorch_marks.is_empty()) or (not _scorch_marks.is_empty()) or (not _scorch_marks.is_empty())
		if visible:
			queue_redraw()


## Spawn pooled enemy-hit elemental FX in this layer's local coordinate space.
func spawn_hit_fx(pos: Vector2, fx_flags: int, bullet_dir: Vector2 = Vector2.RIGHT, scale_mul: float = 1.0) -> void:
	var masked := fx_flags & HIT_FX_SUPPORTED_MASK
	if masked == 0:
		return
	# Deduplicate near-identical spawns within 0.04s so engine + splash fallback never double-spawn.
	for h_var in _hit_fx:
		var h: Dictionary = h_var
		if float(h["age"]) < 0.04 and (int(h["flags"]) & masked) == masked:
			if (h["pos"] as Vector2).distance_squared_to(pos) < 400.0:
				return
	_sync_quality_caps()
	var dir := bullet_dir.normalized() if bullet_dir.length_squared() > 0.0001 else Vector2.RIGHT
	var cap := mini(_max_hit_fx, LOD2_MAX_HIT_FX) if _lod_level >= 2 else _max_hit_fx
	while _hit_fx.size() >= cap:
		_hit_fx.pop_front()
	var life := 0.56
	if (masked & FX_FIRE) != 0 or (masked & FX_FRAGILE) != 0:
		life = 0.66
	elif (masked & FX_POISON) != 0:
		life = 0.62
	elif (masked & FX_BOMB) != 0:
		life = 0.92
	elif (masked & FX_ICE) != 0:
		life = 0.48
	_hit_fx.append({
		"pos": pos,
		"dir": dir,
		"flags": masked,
		"age": 0.0,
		"life": life,
		"scale": clampf(scale_mul, 0.55, 2.0),
		"seed": _rng.randi(),
	})
	_hit_fx_spawned_total += 1
	if (masked & FX_BOMB) != 0:
		_spawn_scorch_mark(pos, clampf(scale_mul, 0.55, 2.0))
	last_draw_stats["hit_fx_active"] = _hit_fx.size()
	last_draw_stats["hit_fx_spawned_total"] = _hit_fx_spawned_total
	last_draw_stats["scorch_marks_active"] = _scorch_marks.size()
	last_draw_stats["scorch_marks_spawned_total"] = _scorch_spawned_total
	visible = true
	queue_redraw()


func _spawn_scorch_mark(pos: Vector2, scale_mul: float) -> void:
	_sync_quality_caps()
	var cap := mini(_max_scorch_marks, LOD2_MAX_SCORCH_MARKS) if _lod_level >= 2 else _max_scorch_marks
	while _scorch_marks.size() >= cap:
		_scorch_marks.pop_front()
	_scorch_marks.append({
		"pos": pos,
		"radius": clampf(48.0 * scale_mul, 30.0, 92.0),
		"age": 0.0,
		"life": 2.8 if _lod_level >= 2 else 4.6,
		"seed": _rng.randi(),
	})
	_scorch_spawned_total += 1


func _maybe_emit_oil_drip(seed_i: int, pos: Vector2, r: float, dir: Vector2) -> void:
	var interval := 0.11 if _lod_level == 0 else (0.18 if _lod_level == 1 else 0.30)
	var last_t := float(_oil_emit_timers.get(seed_i, -10.0))
	if _anim_time - last_t < interval:
		return
	_oil_emit_timers[seed_i] = _anim_time
	while _oil_drips.size() >= _max_oil_drips:
		_oil_drips.pop_front()
	var jx := sin(float(seed_i % 53) + _anim_time * 17.0) * (r * 0.32)
	var start_p := pos + Vector2(jx, r * 0.72)
	var drop_r := clampf(r * (0.20 + 0.08 * fposmod(float(seed_i) * 0.31 + _anim_time, 1.0)), 1.8, 4.2)
	_oil_drips.append({
		"pos": start_p,
		"vel": Vector2(dir.x * 18.0 + jx * 2.5, 42.0 + r * 3.0),
		"radius": drop_r,
		"age": 0.0,
		"life": 0.38 if _lod_level < 2 else 0.26,
	})
	_oil_drips_spawned_total += 1


func set_entries(entries: Array, lod_level: int, anim_time: float) -> void:
	_sync_quality_caps()
	_entries = entries
	_lod_level = clampi(lod_level, 0, 2)
	_anim_time = anim_time
	var body_drawn := 0
	var deco_drawn := 0
	var field_drawn := 0
	var shape_drawn := 0
	var micro_drawn := 0
	var accent_drawn := 0
	var active_oil_seeds := {}
	for e_var in _entries:
		var e: Dictionary = e_var
		var bm := int(e.get("body_mask", 0))
		var dm := int(e.get("deco_mask", 0))
		var fm := int(e.get("field_mask", 0))
		var sm := int(e.get("shape_mask", 0))
		if _lod_level >= 1 and (bm != 0 or dm != 0):
			var capped := _cap_element_masks_for_lod(bm, dm, 2 if _lod_level == 1 else 1)
			bm = int(capped.x)
			dm = int(capped.y)
		if bm != 0:
			body_drawn += 1
			if _lod_level == 0 and (bm & (BODY_FIRE | BODY_TOXIC | BODY_OIL)) != 0:
				micro_drawn += 1
			if (bm & BODY_OIL) != 0:
				var sid := int(e.get("seed", 0))
				active_oil_seeds[sid] = true
				var oil_p: Vector2 = e.get("world_pos", e["pos"]) if _world_projector.is_valid() else e["pos"]
				var oil_d: Vector2 = e.get("world_dir", e["dir"]) if _world_projector.is_valid() else e["dir"]
				var oil_r: float = maxf(float(e.get("world_radius", e.get("radius", 10.0))), 3.0) if _world_projector.is_valid() else maxf(float(e.get("radius", 10.0)), 3.0)
				_maybe_emit_oil_drip(sid, oil_p, oil_r, oil_d)
		if dm != 0:
			deco_drawn += 1
			if _lod_level == 0 and (dm & (DECO_ICE | DECO_LIGHTNING | DECO_CHARM)) != 0:
				micro_drawn += 1
		if fm != 0:
			field_drawn += 1
		if sm != 0:
			shape_drawn += 1
		if int(e.get("color_count", 0)) >= 3 and _lod_level < 2:
			accent_drawn += 1
	if _oil_emit_timers.size() > active_oil_seeds.size() + 16:
		for k in _oil_emit_timers.keys():
			if not active_oil_seeds.has(k):
				_oil_emit_timers.erase(k)
	last_draw_stats = {
		"entry_count": _entries.size(),
		"lod_level": _lod_level,
		"body_drawn": body_drawn,
		"deco_drawn": deco_drawn,
		"field_drawn": field_drawn,
		"shape_drawn": shape_drawn,
		"micro_details_drawn": micro_drawn,
		"accent_glints_drawn": accent_drawn,
		"oil_drips_active": _oil_drips.size(),
		"oil_drips_spawned_total": _oil_drips_spawned_total,
		"hit_fx_active": _hit_fx.size(),
		"hit_fx_spawned_total": _hit_fx_spawned_total,
	}
	visible = (not _entries.is_empty()) or (not _oil_drips.is_empty()) or (not _hit_fx.is_empty()) or (not _scorch_marks.is_empty())
	if visible:
		queue_redraw()


func clear_entries() -> void:
	var has_pools := (not _oil_drips.is_empty()) or (not _hit_fx.is_empty()) or (not _scorch_marks.is_empty())
	if _entries.is_empty() and not has_pools and not visible:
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
		"oil_drips_active": _oil_drips.size(),
		"oil_drips_spawned_total": _oil_drips_spawned_total,
		"hit_fx_active": _hit_fx.size(),
		"hit_fx_spawned_total": _hit_fx_spawned_total,
	}
	visible = has_pools
	if visible:
		queue_redraw()


func _draw() -> void:
	last_draw_call_estimate = 0
	last_tri_count = 0
	if _entries.is_empty() and _oil_drips.is_empty() and _hit_fx.is_empty() and _scorch_marks.is_empty():
		return
	_tri_pts.clear()
	_tri_cols.clear()
	_tri_idx.clear()
	var ink_col := IFUITheme.palette_color("ink", INK)
	var dc_budget := mini(_max_draw_calls, 55) if _lod_level >= 2 else (mini(_max_draw_calls, 90) if _lod_level == 1 else _max_draw_calls)
	var dc_used := 0
	var vr := get_viewport_rect()
	var cull_on := vr.size.x > 64.0 and vr.size.y > 64.0
	var cull_rect := vr.grow(80.0) if cull_on else Rect2()

	# 0. Persistent charred ground scorch marks (2D fallback only when not routed to 3D ground mesh)
	if not _scorch_marks.is_empty() and not scorch_marks_routed_to_3d:
		_draw_scorch_marks(cull_on, cull_rect)

	# 1. Falling oil drips (drawn beneath bullets for clean layering)
	if not _oil_drips.is_empty():
		_draw_oil_drips(ink_col, cull_on, cull_rect)

	# 2. Per-bullet batched overlays (hard-capped to <= 300/220/140 draw calls per frame for mobile 60-120fps)
	dc_used += _scorch_marks.size() * 6 + _oil_drips.size() * 2 + _hit_fx.size() * 8
	for e_var in _entries:
		if dc_used >= dc_budget:
			break
		var e: Dictionary = e_var
		var pos: Vector2 = e["pos"]
		if cull_on and not cull_rect.has_point(pos):
			continue
		var dir: Vector2 = e["dir"]
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		else:
			dir = dir.normalized()
		var r := maxf(float(e.get("radius", 10.0)), 2.8)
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
			_b_circle(dot_p, maxf(2.2, r * 0.24), Color(ink_col.r, ink_col.g, ink_col.b, 0.80 * alpha))
			_b_circle(dot_p, maxf(1.4, r * 0.16), ac)

		# Channel 4: Geometric Shape modifiers
		if sm != 0:
			var urgency := clampf(float(e.get("bomb_urgency", 0.0)), 0.0, 1.0)
			var fuse_ratio := clampf(float(e.get("fuse_ratio", 1.0 - urgency)), 0.0, 1.0)
			_draw_shape_channel(pos, dir, r, sm, alpha, phase, primary, urgency, fuse_ratio, ink_col)

		# Channel 2: Close Micro-Decorations
		if dm != 0:
			_draw_deco_channel(pos, dir, r, dm, alpha, phase, ink_col)

		var est := 0
		if fm != 0: est += 6
		if bm != 0: est += (5 if _lod_level >= 1 else 9)
		if sm != 0: est += 4
		if dm != 0: est += (4 if _lod_level >= 1 else 8)
		dc_used += maxi(2, est)
	# 3. Pooled enemy-hit elemental FX (fire burn, poison splash/bubbles, ice burst, fragile bleed, bomb explosion)
	if not _hit_fx.is_empty():
		_draw_hit_fx_pool(ink_col)
	if not _tri_idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _tri_idx, _tri_pts, _tri_cols)
		last_tri_count = _tri_idx.size() / 3
	last_draw_call_estimate = 1 if not _tri_idx.is_empty() else 0



## Cap combined body+deco elemental overlays under high bullet density (LOD 1 -> 2, LOD 2 -> 1)
## while preserving gameplay-critical force-field and geometric-shape channels.
static func _cap_element_masks_for_lod(bm: int, dm: int, max_layers: int) -> Vector2i:
	var kept_bm := 0
	var kept_dm := 0
	var count := 0
	for bit in [BODY_FIRE, BODY_TOXIC, BODY_OIL, BODY_HEAVY]:
		if (bm & bit) != 0 and count < max_layers:
			kept_bm |= bit
			count += 1
	for bit in [DECO_LIGHTNING, DECO_ICE, DECO_CHARM, DECO_FRAGILE]:
		if (dm & bit) != 0 and count < max_layers:
			kept_dm |= bit
			count += 1
	return Vector2i(kept_bm, kept_dm)


func _draw_oil_drips(ink: Color, cull_on: bool = false, cull_rect: Rect2 = Rect2()) -> void:
	for d_var in _oil_drips:
		var d: Dictionary = d_var
		var rp := _resolve_draw_point(d["pos"], 1.0, cull_on, cull_rect)
		if not bool(rp["ok"]):
			continue
		var p: Vector2 = rp["pos"]
		var sc: float = float(rp["scale"])
		var vel: Vector2 = d["vel"]
		var t := clampf(float(d["age"]) / maxf(float(d["life"]), 0.01), 0.0, 1.0)
		var dr := float(d["radius"]) * sc * (1.0 - t * 0.45)
		var a := (1.0 - smoothstep(0.60, 1.0, t)) * 0.95
		if dr < 0.7 or a < 0.05:
			continue
		var stretch := clampf(1.0 + vel.y / 220.0, 1.0, 2.2)
		var tip := p + Vector2(0.0, -dr * stretch * 1.35)
		var left := p + Vector2(-dr * 0.85, dr * 0.25)
		var bot := p + Vector2(0.0, dr * 1.05)
		var right := p + Vector2(dr * 0.85, dr * 0.25)
		var poly := PackedVector2Array([tip, right, bot, left])
		_b_polygon(poly, Color(OIL_BASE.r, OIL_BASE.g, OIL_BASE.b, a))
		_b_circle(p + Vector2(-dr * 0.22, dr * 0.12), maxf(0.8, dr * 0.26), Color(OIL_SHEEN.r, OIL_SHEEN.g, OIL_SHEEN.b, a * 0.65))


func _draw_body_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.90 * alpha)

	# BODY_HEAVY: thickened black outline is rendered 100% synchronously inside
	# bullet_liquid_sprite.gdshader (SHADER_BIT_HEAVY_OUTLINE) so it deforms with squash/stretch.

	# BODY_OIL: glossy pitch-black oil-film rim + dark slate sheen (body darkened in shader, drips pooled)
	if (mask & BODY_OIL) != 0:
		var base_ang := dir.angle() - 0.65
		_b_arc(pos, r * 0.95, base_ang, base_ang + 1.65, 10, Color(OIL_BASE.r, OIL_BASE.g, OIL_BASE.b, 0.94 * alpha), maxf(2.2, r * 0.24), false)
		_b_arc(pos, r * 0.78, base_ang + 0.16, base_ang + 1.15, 8, Color(OIL_SHEEN.r, OIL_SHEEN.g, OIL_SHEEN.b, 0.78 * alpha), maxf(1.3, r * 0.12), false)

	# BODY_FIRE: warm glowing fire halo + dynamic layered tongues hugging & fusing with the water bead
	if (mask & BODY_FIRE) != 0:
		var back := -dir
		var perp := Vector2(-dir.y, dir.x)
		var glow_pulse := 0.88 + 0.14 * sin(_anim_time * 16.0 + phase)
		# Soft warm orange-red fire glow hugging the bead
		_b_circle(pos + back * (r * 0.15), r * 1.48 * glow_pulse, Color(FIRE_GLOW.r, FIRE_GLOW.g, FIRE_GLOW.b, 0.22 * alpha))
		_b_circle(pos + back * (r * 0.10), r * 1.18 * glow_pulse, Color(FIRE_MID.r, FIRE_MID.g, FIRE_MID.b, 0.28 * alpha))
		# Dynamic flickering flame tongues tightly fused to the bead rim
		var tuft_count := 5 if _lod_level == 0 else (3 if _lod_level == 1 else 2)
		for i in tuft_count:
			var frac := (float(i) / maxf(float(tuft_count - 1), 1.0)) * 2.0 - 1.0
			var sway := sin(_anim_time * 22.0 + phase + float(i) * 1.9)
			var flick := 0.80 + 0.38 * sin(_anim_time * 19.0 + phase * 1.3 + float(i) * 2.3)
			var rim_dir := (back * (0.85 - absf(frac) * 0.35) + perp * frac * 0.92).normalized()
			var base_p := pos + rim_dir * (r * 0.76)
			var flame_dir := (back * 0.82 + perp * (frac * 0.42 + sway * 0.24) + Vector2(0.0, -0.26)).normalized()
			var flame_len := r * (0.82 - absf(frac) * 0.22) * flick
			var tip_p := base_p + flame_dir * flame_len
			var side := Vector2(-flame_dir.y, flame_dir.x) * (r * (0.34 - absf(frac) * 0.06))
			var poly := PackedVector2Array([base_p - side, tip_p, base_p + side])
			_b_polygon(poly, Color(FIRE_OUTER.r, FIRE_OUTER.g, FIRE_OUTER.b, 0.92 * alpha))
			var mid_tip := base_p.lerp(tip_p, 0.70)
			var mid_poly := PackedVector2Array([base_p - side * 0.64, mid_tip, base_p + side * 0.64])
			_b_polygon(mid_poly, Color(FIRE_MID.r, FIRE_MID.g, FIRE_MID.b, 0.95 * alpha))
			if _lod_level < 2:
				var core_tip := base_p.lerp(tip_p, 0.44)
				_b_circle(core_tip, maxf(1.5, r * 0.16), Color(FIRE_CORE.r, FIRE_CORE.g, FIRE_CORE.b, 0.96 * alpha))

	# BODY_TOXIC: vivid acid-green corroded rim + continuous stream of rising toxic bubbles
	if (mask & BODY_TOXIC) != 0:
		var tox_c := Color(TOXIC_EDGE.r, TOXIC_EDGE.g, TOXIC_EDGE.b, 0.96 * alpha)
		var cyan_c := Color(TOXIC_CYAN.r, TOXIC_CYAN.g, TOXIC_CYAN.b, 0.88 * alpha)
		_b_circle(pos, r * 1.18, Color(TOXIC_EDGE.r, TOXIC_EDGE.g, TOXIC_EDGE.b, 0.16 * alpha))
		var segs := 5 if _lod_level < 2 else 3
		for i in segs:
			var a0 := _anim_time * 2.8 + phase + float(i) * (TAU / float(segs))
			_b_arc(pos, r * 1.03, a0, a0 + 0.62, 5, tox_c if i % 2 == 0 else cyan_c, maxf(2.0, r * 0.19), false)
		var bubble_count := 5 if _lod_level == 0 else (3 if _lod_level == 1 else 2)
		for b_idx in bubble_count:
			var bt := fposmod(_anim_time * (1.7 + float(b_idx % 3) * 0.28) + phase * 0.43 + float(b_idx) / float(bubble_count), 1.0)
			var spread_x := sin(phase + float(b_idx) * 2.15 + bt * 2.6) * (r * 0.72)
			var rise_y := -r * (0.45 + bt * 1.45)
			var bp := pos + Vector2(spread_x, rise_y)
			var size_mul := 0.22 + 0.08 * float(b_idx % 3)
			var br := maxf(1.8, r * size_mul * sin(bt * PI * 0.88 + 0.15))
			var ba := (1.0 - smoothstep(0.74, 1.0, bt)) * alpha
			if ba < 0.06:
				continue
			_b_circle(bp, br + 0.9, Color(ink.r, ink.g, ink.b, 0.92 * ba))
			_b_circle(bp, br, Color(TOXIC_BUBBLE.r, TOXIC_BUBBLE.g, TOXIC_BUBBLE.b, 0.96 * ba))
			_b_circle(bp + Vector2(-br * 0.30, -br * 0.30), maxf(0.7, br * 0.32), Color(PAPER.r, PAPER.g, PAPER.b, 0.95 * ba))


func _draw_deco_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.88 * alpha)

	# DECO_ICE: frost-blue #7AA7FF rim glint + orbiting small pixel ice crystals
	if (mask & DECO_ICE) != 0:
		var ice_c := Color(ICE_BLUE.r, ICE_BLUE.g, ICE_BLUE.b, 0.94 * alpha)
		var core_c := Color(ICE_CORE.r, ICE_CORE.g, ICE_CORE.b, 0.96 * alpha)
		_b_arc(pos, r * 1.02, -2.4, -0.8, 8, ice_c, maxf(1.6, r * 0.14), false)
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
			_b_polygon(d, ice_c)
			_b_polyline(PackedVector2Array([d[0], d[1], d[2], d[3], d[0]]), ink_a, 1.2, false)
			if _lod_level == 0:
				_b_circle(cp, cs * 0.32, core_c)

	# DECO_LIGHTNING: prominent multi-segment jagged zigzag arcs + branching forks (never a straight line)
	if (mask & DECO_LIGHTNING) != 0:
		var bolt_c := Color(VOLT_GOLD.r, VOLT_GOLD.g, VOLT_GOLD.b, 0.98 * alpha)
		var core_c := Color(VOLT_CORE.r, VOLT_CORE.g, VOLT_CORE.b, 0.96 * alpha)
		var arcs := 2 if _lod_level < 2 else 1
		var tick := floorf(_anim_time * 26.0 + phase * 3.7)
		for i in arcs:
			var a_mid := dir.angle() + (PI * 0.5 if i == 0 else -PI * 0.5) + sin(tick * 1.9 + float(i) * 3.3) * 0.42
			var steps := 5 if _lod_level == 0 else 4
			var pts := PackedVector2Array()
			for s_i in steps + 1:
				var u := float(s_i) / float(steps)
				var ang := a_mid + (u - 0.5) * 1.85
				var zigzag := 0.0
				if s_i > 0 and s_i < steps:
					var sign_f := 1.0 if ((s_i + int(tick) + i) % 2 == 0) else -1.0
					zigzag = sign_f * (0.34 + 0.14 * absf(sin(tick * 2.7 + float(s_i) * 1.7)))
				var rad_m := 1.26 + zigzag
				pts.append(pos + Vector2.from_angle(ang) * (r * rad_m))
			_b_polyline(pts, ink_a, 4.0, false)
			_b_polyline(pts, bolt_c, 2.5, false)
			_b_polyline(pts, core_c, 1.2, false)
			# Branching fork off a middle kink
			if _lod_level < 2 and pts.size() >= 4:
				var branch_idx := 2 if (int(tick) + i) % 2 == 0 else 3
				var b_origin := pts[branch_idx]
				var out_d := (b_origin - pos).normalized()
				var b_mid := b_origin + out_d.rotated(0.45 if i == 0 else -0.45) * (r * 0.42)
				var b_tip := b_mid + out_d.rotated(-0.35 if i == 0 else 0.35) * (r * 0.34)
				var fork := PackedVector2Array([b_origin, b_mid, b_tip])
				_b_polyline(fork, ink_a, 2.8, false)
				_b_polyline(fork, bolt_c, 1.7, false)
				_b_polyline(fork, core_c, 0.85, false)

	# DECO_CHARM: multiple varied-size magenta/pink pixel hearts continuously floating up & fading
	if (mask & DECO_CHARM) != 0:
		var heart_count := 4 if _lod_level == 0 else (3 if _lod_level == 1 else 2)
		for h_idx in heart_count:
			var ht := fposmod(_anim_time * (1.15 + float(h_idx % 2) * 0.25) + phase * 0.31 + float(h_idx) / float(heart_count), 1.0)
			var lat := sin(phase + float(h_idx) * 2.35 + ht * 2.2) * (r * 0.95)
			var rise := -r * (0.72 + ht * 1.65)
			var hp := pos + Vector2(lat, rise)
			var hs := maxf(2.2, r * (0.20 + 0.08 * float(h_idx % 3)) * (1.0 - ht * 0.22))
			var ha := (1.0 - smoothstep(0.68, 1.0, ht)) * alpha
			if ha < 0.06:
				continue
			var heart := PackedVector2Array([
				hp + Vector2(0.0, hs * 0.95),
				hp + Vector2(-hs * 0.95, -hs * 0.15),
				hp + Vector2(-hs * 0.50, -hs * 0.78),
				hp + Vector2(0.0, -hs * 0.25),
				hp + Vector2(hs * 0.50, -hs * 0.78),
				hp + Vector2(hs * 0.95, -hs * 0.15),
			])
			var fill_c := CHARM_PINK if h_idx % 2 == 0 else CHARM_LIGHT
			_b_polygon(heart, Color(fill_c.r, fill_c.g, fill_c.b, 0.96 * ha))
			var outline := heart.duplicate()
			outline.append(heart[0])
			_b_polyline(outline, Color(ink.r, ink.g, ink.b, 0.90 * ha), 1.3, false)
			if _lod_level == 0:
				_b_circle(hp + Vector2(-hs * 0.34, -hs * 0.32), maxf(0.7, hs * 0.20), Color(PAPER.r, PAPER.g, PAPER.b, 0.92 * ha))

	# DECO_FRAGILE: cross-hair highlight removed per user feedback; bleeding triggers on enemy hit.


func _draw_field_channel(pos: Vector2, r: float, mask: int, alpha: float, phase: float, ink: Color) -> void:
	# FIELD_GRAVITY (09 force_attract): approved — keep inward-contracting dashed pixel ring intact
	if (mask & FIELD_GRAVITY) != 0:
		var t := fposmod(_anim_time * 1.45 + phase * 0.21, 1.0)
		var rr := r * lerpf(1.92, 1.18, t)
		var fa := (0.35 + 0.65 * sin(t * PI)) * alpha
		var gc := Color(GRAVITY_VIOLET.r, GRAVITY_VIOLET.g, GRAVITY_VIOLET.b, fa)
		var segs := 8 if _lod_level < 2 else 6
		var step := TAU / float(segs)
		for i in segs:
			var a0 := float(i) * step + _anim_time * 0.8
			_b_arc(pos, rr, a0, a0 + step * 0.48, 3, gc, 1.8, false)

	# FIELD_REPEL (10 force_repel): smooth radial gradient pulse ring (WebGL2-batched, zero AA overhead)
	if (mask & FIELD_REPEL) != 0:
		var wave_count := 2 if _lod_level == 0 else 1
		var segs := 18 if _lod_level == 0 else (14 if _lod_level == 1 else 10)
		var hi_col := REPEL_CYAN.lerp(PAPER, 0.56)
		for w_idx in wave_count:
			var t2 := fposmod(_anim_time * 1.35 + phase * 0.33 + float(w_idx) * 0.5, 1.0)
			var ease_t := 1.0 - pow(1.0 - t2, 1.65)
			var rr2 := r * lerpf(1.22, 2.52, ease_t)
			var env := smoothstep(0.0, 0.16, t2) * (1.0 - smoothstep(0.32, 1.0, t2))
			var fa2 := env * alpha
			if fa2 <= 0.02:
				continue
			# Merged soft radial aura band (replaces 2 separate AA bands with 1 wider soft halo)
			_b_arc(pos, rr2, 0.0, TAU, segs, Color(REPEL_CYAN.r, REPEL_CYAN.g, REPEL_CYAN.b, fa2 * 0.22), maxf(5.2, r * 0.64), false)
			# Smooth main force-field ring
			_b_arc(pos, rr2, 0.0, TAU, segs, Color(REPEL_CYAN.r, REPEL_CYAN.g, REPEL_CYAN.b, fa2 * 0.74), maxf(2.0, r * 0.21), false)
			# Bright translucent leading-edge highlight (LOD0/1)
			if _lod_level < 2:
				_b_arc(pos, rr2 * 1.02, 0.0, TAU, segs, Color(hi_col.r, hi_col.g, hi_col.b, fa2 * 0.62), maxf(1.0, r * 0.09), false)

	# FIELD_VORTEX (11 force_vortex): batched gradient spiral ribbons + gravitational-lens space warp
	if (mask & FIELD_VORTEX) != 0:
		var base_a := _anim_time * 4.6 + phase
		var warp_dark := Color(0.20, 0.08, 0.42, 0.16 * alpha)
		var warp_core := Color(0.12, 0.04, 0.28, 0.20 * alpha)
		var refract_hi := Color(0.84, 0.86, 1.0, 1.0)

		# 1. Soft dark-violet gravitational-lens warp field
		_b_circle(pos, r * 2.38, warp_dark)
		if _lod_level < 2:
			_b_circle(pos, r * 1.56, warp_core)

		# 2. Inward-pulling space-distortion refraction ripples (gently warped closed rings)
		var ripple_count := 2 if _lod_level == 0 else 1
		var ring_pts := 18 if _lod_level == 0 else (14 if _lod_level == 1 else 10)
		for rw in ripple_count:
			var rt := fposmod(_anim_time * 1.45 + phase * 0.29 + float(rw) * 0.5, 1.0)
			var pull_r := r * lerpf(2.58, 1.12, pow(rt, 0.85))
			var r_env := smoothstep(0.0, 0.22, rt) * (1.0 - smoothstep(0.68, 1.0, rt))
			var ra := r_env * alpha
			if ra <= 0.02:
				continue
			var poly := PackedVector2Array()
			poly.resize(ring_pts + 1)
			var inv_pts := TAU / float(ring_pts)
			for pi in ring_pts + 1:
				var a := float(pi) * inv_pts
				var lens_mod := 1.0 + 0.095 * sin(a * 3.0 - base_a * 1.35) + 0.045 * cos(a * 2.0 + base_a * 0.9)
				poly[pi] = pos + Vector2.from_angle(a) * (pull_r * lens_mod)
			_b_polyline(poly, Color(VORTEX_PLUM.r, VORTEX_PLUM.g, VORTEX_PLUM.b, ra * 0.24), maxf(3.0, r * 0.34), false)
			_b_polyline(poly, Color(refract_hi.r, refract_hi.g, refract_hi.b, ra * 0.48), maxf(1.1, r * 0.11), false)

		# 3. Inner micro-refraction lensing ring hugging the vortex core
		var lens_pulse := 1.0 + 0.06 * sin(_anim_time * 7.5 + phase)
		_b_arc(pos, r * 1.14 * lens_pulse, 0.0, TAU, ring_pts, Color(refract_hi.r, refract_hi.g, refract_hi.b, 0.54 * alpha), maxf(1.2, r * 0.12), false)

		# 4. Batched smooth gradient spiral flow ribbons (draw_polyline_colors: ~12x fewer draw calls)
		var arm_count := 3 if _lod_level < 2 else 2
		var steps_per_arm := 10 if _lod_level == 0 else (8 if _lod_level == 1 else 6)
		var fil_col := VORTEX_LIGHT.lerp(PAPER, 0.46)
		var aura_w := maxf(3.0, r * 0.42)
		var rib_w := maxf(1.6, r * 0.22)
		var fil_w := maxf(0.9, r * 0.10)
		for arm in arm_count:
			var arm_off := float(arm) * (TAU / float(arm_count))
			var pts := PackedVector2Array()
			var aura_cols := PackedColorArray()
			var rib_cols := PackedColorArray()
			pts.resize(steps_per_arm)
			aura_cols.resize(steps_per_arm)
			rib_cols.resize(steps_per_arm)
			for k in steps_per_arm:
				var u := float(k) / float(steps_per_arm - 1)
				var ang := base_a + arm_off - u * 2.55
				var sr := r * lerpf(2.44, 1.10, pow(u, 0.92))
				pts[k] = pos + Vector2.from_angle(ang) * sr
				var seg_env := smoothstep(0.0, 0.25, u) * (1.0 - smoothstep(0.86, 1.0, u) * 0.35)
				var seg_a := seg_env * alpha
				aura_cols[k] = Color(VORTEX_PLUM.r, VORTEX_PLUM.g, VORTEX_PLUM.b, seg_a * 0.26)
				var rib_c := VORTEX_PLUM.lerp(VORTEX_LIGHT, u * 0.65)
				rib_cols[k] = Color(rib_c.r, rib_c.g, rib_c.b, seg_a * 0.80)
			_b_polyline_colors(pts, aura_cols, aura_w, false)
			_b_polyline_colors(pts, rib_cols, rib_w, false)
			if _lod_level == 0 and steps_per_arm >= 4:
				var fil_pts := pts.slice(steps_per_arm / 3)
				_b_polyline(fil_pts, Color(fil_col.r, fil_col.g, fil_col.b, 0.56 * alpha), fil_w, false)

func _draw_shape_channel(pos: Vector2, dir: Vector2, r: float, mask: int, alpha: float, phase: float, primary: Color, urgency: float, fuse_ratio: float, ink: Color) -> void:
	var ink_a := Color(ink.r, ink.g, ink.b, 0.92 * alpha)
	var perp := Vector2(-dir.y, dir.x)

	# SHAPE_PIERCE (12 kin_pierce): bullet body itself is warped into a razor spearhead
	# directly in bullet_liquid_sprite.gdshader (SHADER_BIT_PIERCE_SPEAR) — no pasted triangle!

	# SHAPE_HOMING (13 kin_homing): bright fluorescent purple aura + glowing directional chevron
	if (mask & SHAPE_HOMING) != 0:
		var pulse := 0.86 + 0.16 * sin(_anim_time * 12.0 + phase)
		_b_circle(pos, r * 1.52 * pulse, Color(HOMING_GLOW.r, HOMING_GLOW.g, HOMING_GLOW.b, 0.24 * alpha))
		var nose := pos + dir * (r * 1.44)
		var wing_l := pos + dir * (r * 0.96) - perp * (r * 0.44)
		var wing_r := pos + dir * (r * 0.96) + perp * (r * 0.44)
		var chev := PackedVector2Array([wing_l, nose, wing_r])
		_b_polyline(chev, Color(HOMING_PURPLE.r, HOMING_PURPLE.g, HOMING_PURPLE.b, 0.88 * alpha), 3.4, false)
		_b_polyline(chev, Color(HOMING_GLOW.r, HOMING_GLOW.g, HOMING_GLOW.b, 0.96 * alpha), 1.8, false)
		_b_polyline(chev, Color(PAPER.r, PAPER.g, PAPER.b, 0.92 * alpha), 0.9, false)

	# SHAPE_PRESSURE (14 geo_compress / grow): compact high-pressure white core with rapid micro-jitter
	if (mask & SHAPE_PRESSURE) != 0:
		var jx := sin(_anim_time * 42.0 + phase) * maxf(0.6, r * 0.09)
		var jy := cos(_anim_time * 37.0 + phase * 1.3) * maxf(0.6, r * 0.09)
		var cp := pos + Vector2(jx, jy)
		var cr := maxf(1.8, r * 0.30)
		_b_circle(cp, cr + 0.9, ink_a)
		_b_circle(cp, cr, Color(1.0, 1.0, 1.0, 0.96 * alpha))

	# SHAPE_TIMED_BOMB (15 dmg_delayed_detonate): black bomb body (in shader) + burning top fuse
	# that shortens with fuse_ratio + flickering orange-white sparks at the burning tip!
	if (mask & SHAPE_TIMED_BOMB) != 0:
		var cap_p := pos + Vector2(0.0, -r * 0.90)
		var cap_w := maxf(3.0, r * 0.46)
		var cap_h := maxf(2.0, r * 0.24)
		_b_rect(Rect2(cap_p - Vector2(cap_w * 0.5, cap_h * 0.8), Vector2(cap_w, cap_h)), ink_a, true)
		var fr := clampf(fuse_ratio, 0.0, 1.0)
		var max_len := maxf(7.0, r * 1.25)
		var cur_len := max_len * maxf(fr, 0.08)
		var fuse_pts := PackedVector2Array()
		var segs := 5
		for k in segs + 1:
			var u := float(k) / float(segs)
			var dist := cur_len * u
			var bend_x := sin(u * 1.65) * (r * 0.42 * fr + 1.5)
			var pt := cap_p + Vector2(bend_x, -dist)
			fuse_pts.append(pt)
		_b_polyline(fuse_pts, ink_a, maxf(2.8, r * 0.24), false)
		_b_polyline(fuse_pts, Color(FUSE_CORD.r, FUSE_CORD.g, FUSE_CORD.b, 0.96 * alpha), maxf(1.6, r * 0.14), false)
		# Burning spark burst at the fuse tip
		var tip := fuse_pts[fuse_pts.size() - 1]
		var spark_freq := lerpf(16.0, 34.0, 1.0 - fr)
		var spark_pulse := 0.78 + 0.36 * sin(_anim_time * spark_freq + phase)
		var sr := maxf(2.6, r * (0.28 + 0.14 * (1.0 - fr))) * spark_pulse
		_b_circle(tip, sr * 1.45, Color(BOMB_RED.r, BOMB_RED.g, BOMB_RED.b, 0.55 * alpha))
		_b_circle(tip, sr * 0.92, Color(BOMB_SPARK.r, BOMB_SPARK.g, BOMB_SPARK.b, 0.96 * alpha))
		_b_circle(tip, sr * 0.45, Color(1.0, 1.0, 1.0, 0.98 * alpha))
		var ray_n := 4 if _lod_level < 2 else 2
		var ray_a0 := _anim_time * 18.0 + phase
		for ri in ray_n:
			var ra := ray_a0 + float(ri) * (TAU / float(ray_n))
			var rp := tip + Vector2.from_angle(ra) * (sr * 1.65)
			_b_line(tip, rp, Color(BOMB_SPARK.r, BOMB_SPARK.g, BOMB_SPARK.b, 0.92 * alpha), 1.4, false)


func _draw_hit_fx_pool(ink: Color) -> void:
	var vr := get_viewport_rect()
	var cull_on := vr.size.x > 64.0 and vr.size.y > 64.0
	var cull_rect := vr.grow(96.0) if cull_on else Rect2()
	for h_var in _hit_fx:
		var h: Dictionary = h_var
		var rp := _resolve_draw_point(h["pos"], float(h.get("scale", 1.0)), cull_on, cull_rect)
		if not bool(rp["ok"]):
			continue
		var pos: Vector2 = rp["pos"]
		var dir: Vector2 = h["dir"]
		var flags := int(h["flags"])
		var age := float(h["age"])
		var life := maxf(float(h["life"]), 0.01)
		var t := clampf(age / life, 0.0, 1.0)
		var sc := clampf(float(rp["scale"]), 0.45, 2.4)
		var seed_i := int(h.get("seed", 0))
		var phase := float(seed_i % 113) * 0.37
		var fade := 1.0 - smoothstep(0.58, 1.0, t)

		# 1. FX_FIRE: persistent burning flames + rising glowing embers
		if (flags & FX_FIRE) != 0:
			var r_f := 16.0 * sc
			_b_circle(pos + Vector2(0.0, -4.0 * sc), r_f * (1.15 - 0.35 * t), Color(FIRE_GLOW.r, FIRE_GLOW.g, FIRE_GLOW.b, 0.28 * fade))
			var flames := 5 if _lod_level < 2 else 3
			for i in flames:
				var fx_off := (float(i) - float(flames - 1) * 0.5) * 5.2 * sc
				var flick := 0.78 + 0.35 * sin(_anim_time * 24.0 + phase + float(i) * 1.7)
				var base_p := pos + Vector2(fx_off, 2.0 * sc)
				var h_len := (13.0 + float(i % 2) * 5.0) * sc * flick * (1.0 - t * 0.45)
				var sway := sin(_anim_time * 20.0 + phase + float(i) * 2.1) * 3.5 * sc
				var tip_p := base_p + Vector2(sway, -h_len)
				var sw := 3.8 * sc * (1.0 - t * 0.35)
				_b_polygon(PackedVector2Array([base_p + Vector2(-sw, 0), tip_p, base_p + Vector2(sw, 0)]), Color(FIRE_OUTER.r, FIRE_OUTER.g, FIRE_OUTER.b, 0.92 * fade))
				_b_polygon(PackedVector2Array([base_p + Vector2(-sw * 0.55, 0), base_p.lerp(tip_p, 0.62), base_p + Vector2(sw * 0.55, 0)]), Color(FIRE_CORE.r, FIRE_CORE.g, FIRE_CORE.b, 0.95 * fade))
			# Rising embers
			var embers := 5 if _lod_level == 0 else 3
			for ei in embers:
				var ex := sin(phase + float(ei) * 2.4) * (10.0 + 14.0 * t) * sc
				var ey := -(6.0 + 28.0 * t + float(ei % 3) * 6.0 * t) * sc
				_b_circle(pos + Vector2(ex, ey), maxf(1.2, 2.2 * sc * (1.0 - t * 0.6)), Color(FIRE_CORE.r, FIRE_CORE.g, FIRE_CORE.b, 0.95 * fade))

		# 2. FX_POISON: toxic splash droplets + rising popping poison bubbles
		if (flags & FX_POISON) != 0:
			var r_p := 18.0 * sc
			_b_arc(pos, r_p * (0.45 + 0.95 * t), 0.0, TAU, 14, Color(TOXIC_EDGE.r, TOXIC_EDGE.g, TOXIC_EDGE.b, 0.85 * fade), 2.4 * sc, false)
			var bubbles := 6 if _lod_level < 2 else 3
			for bi in bubbles:
				var ba := phase + float(bi) * (TAU / float(bubbles))
				var bx := cos(ba) * (7.0 + 15.0 * t) * sc
				var by := (sin(ba) * 6.0 - 22.0 * t - float(bi % 3) * 5.0 * t) * sc
				var bp := pos + Vector2(bx, by)
				var br := maxf(1.8, (3.4 + float(bi % 2) * 1.4) * sc * (1.0 - t * 0.35))
				_b_circle(bp, br + 0.9, Color(ink.r, ink.g, ink.b, 0.90 * fade))
				_b_circle(bp, br, Color(TOXIC_BUBBLE.r, TOXIC_BUBBLE.g, TOXIC_BUBBLE.b, 0.96 * fade))
				_b_circle(bp + Vector2(-br * 0.28, -br * 0.28), maxf(0.7, br * 0.30), Color(PAPER.r, PAPER.g, PAPER.b, 0.95 * fade))

		# 3. FX_ICE: frost burst — flying sharp ice crystal shards + shatter ring + cold-white flash
		if (flags & FX_ICE) != 0:
			var r_i := 24.0 * sc
			if t < 0.35:
				var flash_a := (1.0 - t / 0.35) * 0.90
				_b_circle(pos, r_i * (0.45 + t * 0.9), Color(ICE_CORE.r, ICE_CORE.g, ICE_CORE.b, flash_a))
			_b_arc(pos, r_i * (0.35 + 1.05 * t), 0.0, TAU, 16, Color(ICE_BLUE.r, ICE_BLUE.g, ICE_BLUE.b, 0.92 * fade), 2.8 * sc * (1.0 - t * 0.4), false)
			var shards := 7 if _lod_level < 2 else 4
			for si in shards:
				var sa := phase + float(si) * (TAU / float(shards)) + 0.2
				var sd := Vector2.from_angle(sa)
				var sp := Vector2(-sd.y, sd.x)
				var dist := (6.0 + 28.0 * pow(t, 0.72)) * sc
				var sc_p := pos + sd * dist
				var sl := (6.5 + float(si % 2) * 2.5) * sc * (1.0 - t * 0.35)
				var sw := sl * 0.42
				var shard := PackedVector2Array([sc_p + sd * sl, sc_p + sp * sw, sc_p - sd * (sl * 0.6), sc_p - sp * sw])
				_b_polygon(shard, Color(ICE_BLUE.r, ICE_BLUE.g, ICE_BLUE.b, 0.95 * fade))
				_b_polyline(PackedVector2Array([shard[0], shard[1], shard[2], shard[3], shard[0]]), Color(ink.r, ink.g, ink.b, 0.88 * fade), 1.2, false)
				_b_circle(sc_p, maxf(1.0, sw * 0.55), Color(ICE_CORE.r, ICE_CORE.g, ICE_CORE.b, 0.96 * fade))

		# 4. FX_FRAGILE: bleeding effect — crimson blood spray + heavy downward dripping blood drops
		if (flags & FX_FRAGILE) != 0:
			var drops := 8 if _lod_level < 2 else 4
			for di in drops:
				var spread := (float(di) / maxf(float(drops - 1), 1.0) - 0.5) * 2.2
				var base_v := dir.rotated(spread) * (36.0 + float(di % 3) * 18.0) * sc
				var grav := Vector2(0.0, 145.0 * sc)
				var dp := pos + base_v * t + 0.5 * grav * t * t
				var dr := maxf(1.6, (2.6 + float(di % 3) * 0.9) * sc * (1.0 - t * 0.35))
				var bc := BLOOD_RED if di % 2 == 0 else BLOOD_DARK
				_b_circle(dp, dr + 0.7, Color(ink.r, ink.g, ink.b, 0.82 * fade))
				_b_circle(dp, dr, Color(bc.r, bc.g, bc.b, 0.96 * fade))
				# Trailing bleed streak on downward drops
				if di % 2 == 0 and t > 0.12:
					var tail := dp - (base_v + grav * t).normalized() * (dr * 2.0)
					_b_line(dp, tail, Color(BLOOD_RED.r, BLOOD_RED.g, BLOOD_RED.b, 0.75 * fade), maxf(1.2, dr * 0.8), false)

		# 5. FX_BOMB v4: Massive comic high-contrast blast (~1.8x scale) + billowing smoke puffs + parabolic flying debris (all 1-dc batched)
		if (flags & FX_BOMB) != 0:
			var r_b := 112.0 * sc
			var pop := 1.0 - pow(1.0 - clampf(t * 3.4, 0.0, 1.0), 3.0)
			var bias_ang := phase * 2.31
			var bias_dir := Vector2.from_angle(bias_ang)
			var crim := Color("#FF1A38")
			var pure_w := Color(1.0, 1.0, 1.0, 1.0)
			var pure_k := Color(0.0, 0.0, 0.0, 1.0)
			var smoke_w := Color("#F2F2F2")
			var smoke_g := Color("#D8D8D8")
			var smoke_dk := Color("#222222")

			# Layer 1 (0.00-0.068s): Massive high-contrast inverted impact frame (blinding white core + jagged black spikes)
			if age <= 0.068:
				var blk_poly := _build_jagged_blast_poly(pos + bias_dir * (9.0 * sc), r_b * 1.48, 18, phase, 0.56, 0.94)
				_b_polygon(blk_poly, pure_k)
				var wht_poly := _build_jagged_blast_poly(pos - bias_dir * (6.0 * sc), r_b * 1.02, 14, phase + 1.7, 0.48, 0.94)
				_b_polygon(wht_poly, pure_w)
				var red_flash := _build_jagged_blast_poly(pos + bias_dir * (3.0 * sc), r_b * 0.54, 10, phase + 3.1, 0.45, 0.94)
				_b_polygon(red_flash, crim)
				var slam_n := 7 if _lod_level < 2 else 4
				for si in slam_n:
					var sa := phase * 1.3 + float(si) * (TAU / float(slam_n)) + sin(phase + float(si) * 7.1) * 0.35
					var sd := Vector2.from_angle(sa)
					_b_line(pos + sd * (r_b * 0.22), pos + sd * (r_b * 1.95), pure_k, maxf(4.0, 7.0 * sc), false)

			# Layer 2 (t 0.02..0.64): Massive asymmetric chaotic jagged blast clouds (Black / Crimson / White torn overlap)
			if t < 0.64:
				var cloud_a := 1.0 - smoothstep(0.28, 0.64, t)
				var grow := 0.52 + 0.88 * pop
				var seg_n := 16 if _lod_level < 2 else 10
				# Back tear: heavy pitch-black jagged blast mass shifted along bias
				var p_blk := _build_jagged_blast_poly(pos + bias_dir * (r_b * 0.22 * pop), r_b * 1.24 * grow, seg_n, phase * 1.1, 0.46, 0.86)
				_b_polygon(p_blk, Color(pure_k.r, pure_k.g, pure_k.b, cloud_a * 0.95))
				# Mid tear: violent crimson jagged burst counter-shifted for chaotic tearing contrast
				var p_red := _build_jagged_blast_poly(pos - bias_dir * (r_b * 0.18 * pop) + Vector2(0.0, -6.0 * sc), r_b * 1.02 * grow, seg_n, phase * 1.9 + 2.4, 0.50, 0.90)
				_b_polygon(p_red, Color(crim.r, crim.g, crim.b, cloud_a * 0.96))
				# Core flash: sharp pure-white jagged core shard
				if t < 0.30:
					var core_a := (1.0 - t / 0.30) * 0.98
					var p_wht := _build_jagged_blast_poly(pos + bias_dir * (r_b * 0.06), r_b * 0.64 * (0.68 + 0.52 * pop), 12, phase * 2.7 + 0.8, 0.44, 0.92)
					_b_polygon(p_wht, Color(1.0, 1.0, 1.0, core_a))
				# Bold asymmetric radial ink spikes bursting far out of the tear
				var spike_n := 9 if _lod_level == 0 else (6 if _lod_level == 1 else 4)
				for ki in spike_n:
					var kh := sin(phase * 4.3 + float(ki) * 11.7)
					var ka := bias_ang + float(ki) * (TAU / float(spike_n)) + kh * 0.42
					var kd := Vector2.from_angle(ka)
					var kp := Vector2(-kd.y, kd.x)
					var inner_r := r_b * (0.36 + 0.34 * pop)
					var outer_r := r_b * (1.30 + 0.78 * absf(kh)) * (0.55 + 0.72 * pop)
					var base_w := maxf(3.0, (7.8 + 4.2 * absf(kh)) * sc * (1.0 - t * 0.55))
					var sp_poly := PackedVector2Array([
						pos + kd * inner_r - kp * base_w,
						pos + kd * outer_r,
						pos + kd * inner_r + kp * base_w,
					])
					var sc_col := pure_k if (ki % 2 == 0) else crim
					_b_polygon(sp_poly, Color(sc_col.r, sc_col.g, sc_col.b, cloud_a * 0.95))

			# Layer 3 (t 0.02..0.48): Fractured high-speed shockwave shards (broken asymmetric arcs, not tidy rings)
			if t < 0.48:
				var sw_a := (1.0 - smoothstep(0.14, 0.48, t)) * 0.96
				var sw_r := r_b * (0.45 + 1.85 * pow(t / 0.48, 0.55))
				var arc_n := 6 if _lod_level < 2 else 3
				for ai in arc_n:
					var ah := sin(phase * 3.7 + float(ai) * 8.9)
					var a0 := phase * 1.1 + float(ai) * (TAU / float(arc_n)) + ah * 0.28
					var span := lerpf(0.38, 0.84, absf(ah))
					var rr := sw_r * (0.90 + 0.18 * ah)
					var w := maxf(2.6, (7.8 - t * 9.5) * sc)
					var acol := pure_k if (ai % 2 == 0) else crim
					_b_arc(pos, rr, a0, a0 + span, 6, Color(acol.r, acol.g, acol.b, sw_a), w, false)

			# Layer 4 (t 0.09..1.0): 5-7 thick rolling comic smoke clouds (billowing white/light-gray + deep charcoal with bold ink outline)
			if t >= 0.09:
				var puff_n := 7 if _lod_level == 0 else (5 if _lod_level == 1 else 4)
				for pi in puff_n:
					var ph1 := sin(phase * 2.9 + float(pi) * 6.73)
					var ph2 := cos(phase * 4.7 + float(pi) * 11.19)
					var delay := 0.09 + 0.08 * absf(ph2)
					if t <= delay:
						continue
					var st := clampf((t - delay) / maxf(0.15, 1.0 - delay), 0.0, 1.0)
					var sa_in := smoothstep(0.0, 0.14, st)
					var sa_out := 1.0 - smoothstep(0.54, 1.0, st)
					var s_alpha := sa_in * sa_out
					if s_alpha <= 0.02:
						continue
					var pa := bias_ang + float(pi) * (TAU / float(puff_n)) + ph1 * 0.42
					var drift_ease := 1.0 - pow(1.0 - st, 2.2)
					var drift_r := r_b * (0.28 + (0.76 + 0.36 * absf(ph1)) * drift_ease)
					var rise := r_b * (0.22 + 0.18 * absf(ph2)) * st
					var p_center := pos + Vector2(cos(pa) * drift_r, sin(pa) * drift_r * 0.72 - rise)
					var puff_r := r_b * (0.22 + 0.14 * absf(ph2)) * (0.62 + 0.78 * drift_ease)
					var rim_w := maxf(2.6, 3.8 * sc)
					var lobes := 10 if _lod_level < 2 else 8
					var puff_seed := phase * 1.7 + float(pi) * 3.13 + st * 0.35
					var out_poly := _build_comic_smoke_poly(p_center, puff_r + rim_w, lobes, puff_seed)
					_b_polygon(out_poly, Color(pure_k.r, pure_k.g, pure_k.b, s_alpha * 0.90))
					var fill_poly := _build_comic_smoke_poly(p_center, puff_r, lobes, puff_seed)
					var fill_col := smoke_dk if (pi % 3 == 1) else (smoke_w if (pi % 2 == 0) else smoke_g)
					_b_polygon(fill_poly, Color(fill_col.r, fill_col.g, fill_col.b, s_alpha * 0.94))

			# Layer 5 (t 0.02..0.98): 8-12 deterministic flying jagged debris shards with parabolic height arc & ground shadow
			if t >= 0.02 and t < 0.98:
				var shard_n := 12 if _lod_level == 0 else (9 if _lod_level == 1 else 6)
				for di in shard_n:
					var dh1 := sin(phase * 5.13 + float(di) * 9.37)
					var dh2 := cos(phase * 3.41 + float(di) * 14.23)
					var da := bias_ang + float(di) * (TAU / float(shard_n)) + dh1 * 0.38
					var d_dir := Vector2(cos(da), sin(da) * 0.72)
					var v_xy := r_b * (1.28 + 1.05 * absf(dh1))
					var v_z := r_b * (1.75 + 1.15 * absf(dh2))
					var grav := r_b * 7.2
					var t_air := (2.0 * v_z) / maxf(1.0, grav)
					var d_alpha := 1.0 - smoothstep(maxf(t_air + 0.08, 0.68), 0.98, t)
					if d_alpha <= 0.02:
						continue
					var airborne := t < t_air
					var t_fly := minf(t, t_air)
					var skid := 0.0 if airborne else (1.0 - exp(-6.0 * (t - t_air))) * 0.14
					var g_pos := pos + d_dir * (v_xy * (t_fly + skid))
					var z_h := maxf(0.0, v_z * t - 0.5 * grav * t * t) if airborne else 0.0
					var s_pos := g_pos - Vector2(0.0, z_h)
					var sz := maxf(4.2, (8.0 + 6.5 * absf(dh2)) * sc)
					if airborne:
						var sh_scale := clampf(1.0 - (z_h / maxf(1.0, r_b * 1.4)) * 0.45, 0.45, 1.0)
						var sh_rx := sz * 0.68 * sh_scale
						var sh_ry := sz * 0.34 * sh_scale
						var sh_poly := PackedVector2Array([
							g_pos + Vector2(-sh_rx, 0.0),
							g_pos + Vector2(0.0, -sh_ry),
							g_pos + Vector2(sh_rx, 0.0),
							g_pos + Vector2(0.0, sh_ry),
						])
						_b_polygon(sh_poly, Color(0.0, 0.0, 0.0, 0.34 * d_alpha * sh_scale))
					var spin := (6.5 + 5.5 * dh1) * (1.0 if (di % 2 == 0) else -1.0)
					var rot := phase + float(di) * 1.9 + t_fly * spin
					var rx := Vector2.from_angle(rot)
					var ry := Vector2(-rx.y, rx.x)
					var shard_poly := PackedVector2Array([
						s_pos + rx * (sz * 1.15),
						s_pos + ry * (sz * 0.46) - rx * (sz * 0.12),
						s_pos - rx * (sz * 0.85) - ry * (sz * 0.22),
						s_pos - ry * (sz * 0.56) + rx * (sz * 0.24),
					])
					var is_red := (di % 3 == 1)
					var d_col := crim if is_red else pure_k
					_b_polygon(shard_poly, Color(d_col.r, d_col.g, d_col.b, d_alpha * 0.96))
					if not is_red and (di % 2 == 0):
						var glint_poly := PackedVector2Array([
							s_pos + rx * (sz * 0.65),
							s_pos + ry * (sz * 0.22),
							s_pos - rx * (sz * 0.18),
						])
						_b_polygon(glint_poly, Color(1.0, 1.0, 1.0, d_alpha * 0.85))

func _build_comic_smoke_poly(center: Vector2, base_r: float, verts: int, seed_phase: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(verts)
	for i in verts:
		var a := seed_phase + (float(i) / float(verts)) * TAU
		var h := sin(seed_phase * 2.1 + float(i) * 5.7)
		var lobe := 1.0 + 0.18 * sin(float(i) * PI) + 0.10 * h
		var rr := maxf(3.0, base_r * lobe)
		pts[i] = center + Vector2(cos(a) * rr, sin(a) * rr * 0.88)
	return pts


func _build_jagged_blast_poly(center: Vector2, base_r: float, verts: int, seed_phase: float, jag_amp: float, y_squash: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(verts)
	for i in verts:
		var a := seed_phase + (float(i) / float(verts)) * TAU
		var h1 := sin(seed_phase * 3.17 + float(i) * 13.37)
		var h2 := cos(seed_phase * 5.41 + float(i) * 7.89)
		var spike := (1.0 + jag_amp * (0.55 + 0.45 * absf(h1))) if (i % 2 == 0) else (1.0 - jag_amp * (0.48 + 0.35 * absf(h2)))
		var rr := maxf(4.0, base_r * spike)
		pts[i] = center + Vector2(cos(a) * rr, sin(a) * rr * y_squash)
	return pts


func active_scorch_marks() -> Array:
	return _scorch_marks


func _draw_scorch_marks(cull_on: bool = false, cull_rect: Rect2 = Rect2()) -> void:
	for sc_var in _scorch_marks:
		var sm: Dictionary = sc_var
		var rp := _resolve_draw_point(sm["pos"], 1.0, cull_on, cull_rect)
		if not bool(rp["ok"]):
			continue
		var pos: Vector2 = rp["pos"]
		var r: float = float(sm["radius"]) * clampf(float(rp["scale"]), 0.45, 2.2)
		var age: float = float(sm["age"])
		var life: float = maxf(float(sm["life"]), 0.01)
		var fade_in := smoothstep(0.0, 0.08, age)
		var fade_out := 1.0 - smoothstep(maxf(0.0, life - 1.25), life, age)
		var a := fade_in * fade_out
		if a <= 0.02:
			continue
		var sd := float(int(sm["seed"]) % 113) * 0.37
		var y_sq := 0.72
		# Layer 4: Torn asymmetric charred ink crater + sharp radial ground cracks (6 draw calls, world-pinned)
		var outer_poly := _build_jagged_blast_poly(pos, r * 1.18, 12, sd, 0.36, y_sq)
		_b_polygon(outer_poly, Color(0.06, 0.05, 0.07, 0.54 * a))
		var pit_poly := _build_jagged_blast_poly(pos + Vector2(sin(sd) * 2.5, cos(sd) * 1.5), r * 0.62, 10, sd + 1.4, 0.32, y_sq)
		_b_polygon(pit_poly, Color(0.0, 0.0, 0.0, 0.84 * a))
		var cracks := 6 if _lod_level < 2 else 3
		for ci in cracks:
			var ch := sin(sd * 4.1 + float(ci) * 9.7)
			var ca := sd * 1.3 + float(ci) * (TAU / float(cracks)) + ch * 0.42
			var cd := Vector2(cos(ca), sin(ca) * y_sq)
			var p0 := pos + cd * (r * 0.42)
			var pm := pos + cd * (r * 1.02) + Vector2(-cd.y, cd.x) * (ch * r * 0.24)
			var p1 := pos + cd * (r * (1.52 + 0.36 * absf(ch)))
			_b_polyline(PackedVector2Array([p0, pm, p1]), Color(0.0, 0.0, 0.0, 0.84 * a), maxf(2.0, r * 0.072), false)


## Deterministic-per-flicker-step jagged lightning bolt + 1-2 branching sub-forks between two points.
## Shared by BulletLiquidField (3D perspective overlay) and IFCombatEngine (2D fallback) for volt chain arcs.
static func build_lightning_bolt(p1: Vector2, p2: Vector2, seed_val: float, segments: int = 6) -> Dictionary:
	var delta := p2 - p1
	var dist := delta.length()
	var main := PackedVector2Array()
	var forks: Array = []
	if dist <= 1.0:
		main.append(p1)
		main.append(p2)
		return {"main": main, "forks": forks}
	var dir := delta / dist
	var perp := Vector2(-dir.y, dir.x)
	var segs := clampi(segments, 4, 8)
	var jitter_amp := clampf(dist * 0.16, 9.0, 32.0)
	main.append(p1)
	for i in range(1, segs):
		var frac := float(i) / float(segs)
		var env := sin(frac * PI)
		var h1 := sin(seed_val * 12.9898 + float(i) * 78.233) * 43758.5453
		var r1 := (h1 - floorf(h1)) * 2.0 - 1.0
		var sign_bias := 1.0 if (i % 2 == 0) else -1.0
		var offset := (sign_bias * 0.55 + r1 * 0.65) * jitter_amp * (0.45 + 0.55 * env)
		var along_j := ((sin(seed_val * 3.7 + float(i) * 19.1) * 0.5) * 0.06) * dist
		main.append(p1 + dir * (dist * frac + along_j) + perp * offset)
	main.append(p2)

	# 1-2 branching fine electric forks crawling off interior vertices
	var fork_count := 2 if dist >= 48.0 else 1
	for fi in range(fork_count):
		var idx := clampi(1 + int(floorf(float(fi + 1) * float(segs - 2) / float(fork_count + 1))), 1, segs - 1)
		var start_p: Vector2 = main[idx]
		var fh := sin(seed_val * 27.13 + float(fi) * 91.7) * 19341.3
		var fr := fh - floorf(fh)
		var f_side := 1.0 if ((fi + int(floorf(seed_val))) % 2 == 0) else -1.0
		var f_ang := dir.angle() + f_side * lerpf(0.45, 1.05, fr)
		var f_len := clampf(dist * lerpf(0.22, 0.36, fr), 14.0, 56.0)
		var f_dir := Vector2.from_angle(f_ang)
		var f_perp := Vector2(-f_dir.y, f_dir.x)
		var f_pts := PackedVector2Array()
		f_pts.append(start_p)
		var mid_p := start_p + f_dir * (f_len * 0.52) + f_perp * (f_side * f_len * 0.24)
		var end_p := start_p + f_dir * f_len - f_perp * (f_side * f_len * 0.14)
		f_pts.append(mid_p)
		f_pts.append(end_p)
		forks.append(f_pts)

	return {"main": main, "forks": forks}



func _b_rect(rect: Rect2, color: Color, _filled: bool = true) -> void:
	if color.a <= 0.004:
		return
	var p := rect.position
	var s := rect.size
	var base := _tri_pts.size()
	_tri_pts.append(p)
	_tri_pts.append(Vector2(p.x + s.x, p.y))
	_tri_pts.append(p + s)
	_tri_pts.append(Vector2(p.x, p.y + s.y))
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_idx.append(base)
	_tri_idx.append(base + 1)
	_tri_idx.append(base + 2)
	_tri_idx.append(base)
	_tri_idx.append(base + 2)
	_tri_idx.append(base + 3)


func _b_circle(center: Vector2, radius: float, color: Color) -> void:
	if radius <= 0.15 or color.a <= 0.004:
		return
	var segs := 8 if radius < 6.0 else (12 if radius < 18.0 else 16)
	var base := _tri_pts.size()
	_tri_pts.append(center)
	_tri_cols.append(color)
	var step := TAU / float(segs)
	for i in range(segs):
		var a := float(i) * step
		_tri_pts.append(center + Vector2(cos(a) * radius, sin(a) * radius))
		_tri_cols.append(color)
	for i in range(segs):
		_tri_idx.append(base)
		_tri_idx.append(base + 1 + i)
		_tri_idx.append(base + 1 + ((i + 1) % segs))


func _b_polygon(pts: PackedVector2Array, color: Color) -> void:
	var n := pts.size()
	if n < 3 or color.a <= 0.004:
		return
	var cx := 0.0
	var cy := 0.0
	for i in range(n):
		cx += pts[i].x
		cy += pts[i].y
	var inv_n := 1.0 / float(n)
	var base := _tri_pts.size()
	_tri_pts.append(Vector2(cx * inv_n, cy * inv_n))
	_tri_cols.append(color)
	for i in range(n):
		_tri_pts.append(pts[i])
		_tri_cols.append(color)
	for i in range(n):
		_tri_idx.append(base)
		_tri_idx.append(base + 1 + i)
		_tri_idx.append(base + 1 + ((i + 1) % n))


func _b_line(a: Vector2, b: Vector2, color: Color, width: float = 1.0, _aa: bool = false) -> void:
	if color.a <= 0.004:
		return
	var d := b - a
	var lsq := d.length_squared()
	if lsq < 0.0001:
		return
	var inv_l := maxf(width, 1.0) * 0.5 / sqrt(lsq)
	var n := Vector2(-d.y * inv_l, d.x * inv_l)
	var base := _tri_pts.size()
	_tri_pts.append(a + n)
	_tri_pts.append(b + n)
	_tri_pts.append(b - n)
	_tri_pts.append(a - n)
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_cols.append(color)
	_tri_idx.append(base)
	_tri_idx.append(base + 1)
	_tri_idx.append(base + 2)
	_tri_idx.append(base)
	_tri_idx.append(base + 2)
	_tri_idx.append(base + 3)


func _b_polyline(pts: PackedVector2Array, color: Color, width: float = 1.0, _aa: bool = false) -> void:
	var n := pts.size()
	if n < 2 or color.a <= 0.004:
		return
	var hw := maxf(width, 1.0) * 0.5
	for i in range(n - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var d := b - a
		var lsq := d.length_squared()
		if lsq < 0.0001:
			continue
		var inv_l := hw / sqrt(lsq)
		var perp := Vector2(-d.y * inv_l, d.x * inv_l)
		var base := _tri_pts.size()
		_tri_pts.append(a + perp)
		_tri_pts.append(b + perp)
		_tri_pts.append(b - perp)
		_tri_pts.append(a - perp)
		_tri_cols.append(color)
		_tri_cols.append(color)
		_tri_cols.append(color)
		_tri_cols.append(color)
		_tri_idx.append(base)
		_tri_idx.append(base + 1)
		_tri_idx.append(base + 2)
		_tri_idx.append(base)
		_tri_idx.append(base + 2)
		_tri_idx.append(base + 3)


func _b_polyline_colors(pts: PackedVector2Array, cols: PackedColorArray, width: float = 1.0, _aa: bool = false) -> void:
	var n := mini(pts.size(), cols.size())
	if n < 2:
		return
	var hw := maxf(width, 1.0) * 0.5
	for i in range(n - 1):
		var ca := cols[i]
		var cb := cols[i + 1]
		if ca.a <= 0.004 and cb.a <= 0.004:
			continue
		var a := pts[i]
		var b := pts[i + 1]
		var d := b - a
		var lsq := d.length_squared()
		if lsq < 0.0001:
			continue
		var inv_l := hw / sqrt(lsq)
		var perp := Vector2(-d.y * inv_l, d.x * inv_l)
		var base := _tri_pts.size()
		_tri_pts.append(a + perp)
		_tri_pts.append(b + perp)
		_tri_pts.append(b - perp)
		_tri_pts.append(a - perp)
		_tri_cols.append(ca)
		_tri_cols.append(cb)
		_tri_cols.append(cb)
		_tri_cols.append(ca)
		_tri_idx.append(base)
		_tri_idx.append(base + 1)
		_tri_idx.append(base + 2)
		_tri_idx.append(base)
		_tri_idx.append(base + 2)
		_tri_idx.append(base + 3)


func _b_arc(center: Vector2, radius: float, start_angle: float, end_angle: float, point_count: int, color: Color, width: float = 1.0, _aa: bool = false) -> void:
	if radius <= 0.1 or color.a <= 0.004:
		return
	var segs := maxi(3, point_count - 1)
	var hw := maxf(width, 1.0) * 0.5
	var r_in := maxf(0.1, radius - hw)
	var r_out := radius + hw
	var base := _tri_pts.size()
	var step := (end_angle - start_angle) / float(segs)
	for i in range(segs + 1):
		var a := start_angle + float(i) * step
		var ca := cos(a)
		var sa := sin(a)
		_tri_pts.append(center + Vector2(ca * r_in, sa * r_in))
		_tri_pts.append(center + Vector2(ca * r_out, sa * r_out))
		_tri_cols.append(color)
		_tri_cols.append(color)
	for i in range(segs):
		var v := base + i * 2
		_tri_idx.append(v)
		_tri_idx.append(v + 1)
		_tri_idx.append(v + 3)
		_tri_idx.append(v)
		_tri_idx.append(v + 3)
		_tri_idx.append(v + 2)


static func draw_lightning_bolt(canvas: CanvasItem, p1: Vector2, p2: Vector2, base_w: float, alpha: float, seed_val: float) -> void:
	if canvas == null or alpha <= 0.02:
		return
	var bolt := build_lightning_bolt(p1, p2, seed_val, 6)
	var main: PackedVector2Array = bolt["main"]
	var forks: Array = bolt["forks"]
	var w := maxf(1.6, base_w)
	var ink_c := Color(INK.r, INK.g, INK.b, alpha * 0.72)
	var glow_c := Color(VOLT_GOLD.r, VOLT_GOLD.g, VOLT_GOLD.b, alpha * 0.42)
	var mid_c := Color(VOLT_GOLD.r, VOLT_GOLD.g, VOLT_GOLD.b, alpha * 0.96)
	var core_c := Color(1.0, 0.985, 0.86, minf(1.0, alpha * 1.05))

	# Main jagged trunk: ink backing + electric-yellow outer glow + vivid yellow bolt + yellow-white core
	canvas.draw_polyline(main, ink_c, w + 2.4, false)
	canvas.draw_polyline(main, glow_c, w * 2.1, false)
	canvas.draw_polyline(main, mid_c, w, false)
	canvas.draw_polyline(main, core_c, maxf(1.1, w * 0.46), false)

	# Branching electric sub-forks
	var fw := maxf(1.1, w * 0.56)
	var f_ink := Color(INK.r, INK.g, INK.b, alpha * 0.52)
	var f_mid := Color(VOLT_GOLD.r, VOLT_GOLD.g, VOLT_GOLD.b, alpha * 0.86)
	var f_core := Color(1.0, 0.98, 0.84, alpha * 0.90)
	for f_raw in forks:
		var fp: PackedVector2Array = f_raw
		canvas.draw_polyline(fp, f_ink, fw + 1.6, false)
		canvas.draw_polyline(fp, f_mid, fw, false)
		canvas.draw_polyline(fp, f_core, maxf(0.9, fw * 0.45), false)

