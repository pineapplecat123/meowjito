class_name Shockwave3D
extends MultiMeshInstance3D
## True 3D same-layer procedural pixel-art sonic-boom shockwave renderer (1-2 batched Draw Calls).
## Lives inside PerspectiveStage3D._world_root:
##   1. Primary ground-plane sonic-boom MultiMesh (1 DC, flat XZ PlaneMesh at y = 0.022,
##      render_priority = -2, strictly below cat & enemy feet/shadows, shaders/shockwave_procedural.gdshader)
##      - 4-beat synchronized sonic-boom rhythm: center pixel starburst flash, fast-burst/hard-brake
##        wavefront with razor bright blade + 1px ink rim + noise-torn airwake tail & arc breakup,
##        secondary echo pressure ring (~0.72x radius), and 10 seeded radial air-streak speed lines.
##   2. Ground-hugging rolling pixel dust puffs MultiMesh (1 DC, billboarded QuadMesh with true 3D depth
##      test reusing shaders/bomb_pixel_puff.gdshader): 6-8 seeded low-saturation paper-white/light-gray
##      dust puffs pushed radially outward along the ground and braking hard over 0.02..0.42s.

const WORLD_SCALE := 0.01
const MAX_SHOCKWAVES := 48
const MAX_PUFFS := 256
const GROUND_Y := 0.022
const GROUND_RENDER_PRIORITY := -2
const DEFAULT_LIFE := 0.42
const QUAD_RADIUS_MUL := 2.55
const PUFF_QUAD_SIZE_3D := 0.66
const DUST_AIR_DRAG := 7.2

const STYLE_SHOCKWAVE := 0
const STYLE_STUN_QUAKE := 1

const SHADER_RES: Shader = preload("res://shaders/shockwave_procedural.gdshader")
const PUFF_SHADER_RES: Shader = preload("res://shaders/bomb_pixel_puff.gdshader")

var _mat: ShaderMaterial = null
var _puff_mm: MultiMeshInstance3D = null
var _puff_mat: ShaderMaterial = null

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _active: Array[Dictionary] = []
var _puffs: Array[Dictionary] = []
var _spawned_total: int = 0
var _puffs_spawned_total: int = 0
var _last_seed: int = 0


func _init() -> void:
	name = "Shockwave3D"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 48.0

	var pm := PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = pm
	mm.instance_count = MAX_SHOCKWAVES
	mm.visible_instance_count = 0
	multimesh = mm

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER_RES
	_mat.render_priority = GROUND_RENDER_PRIORITY
	material_override = _mat

	_init_dust_puff_layer()
	_rng.randomize()
	visible = false


func _init_dust_puff_layer() -> void:
	_puff_mm = MultiMeshInstance3D.new()
	_puff_mm.name = "ShockwaveDustPuffs3D"
	_puff_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puff_mm.extra_cull_margin = 48.0
	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = qm
	mm.instance_count = MAX_PUFFS
	mm.visible_instance_count = 0
	_puff_mm.multimesh = mm
	_puff_mat = ShaderMaterial.new()
	_puff_mat.shader = PUFF_SHADER_RES
	_puff_mat.render_priority = 0
	_puff_mm.material_override = _puff_mat
	_puff_mm.visible = false
	add_child(_puff_mm)


func spawn_shockwave(world_pos: Vector2, radius_px: float = 150.0, style: int = STYLE_SHOCKWAVE, seed_i: int = -1, life: float = DEFAULT_LIFE) -> int:
	# Deduplicate near-identical spawns within 0.03s at the same point
	for e in _active:
		if float(e["age"]) < 0.03 and int(e["style"]) == style:
			if (e["pos"] as Vector2).distance_squared_to(world_pos) < 225.0:
				return int(e["seed_i"])
	while _active.size() >= MAX_SHOCKWAVES:
		_active.pop_front()
	var s_i: int = seed_i if seed_i >= 0 else _rng.randi()
	if s_i == _last_seed:
		s_i += 7919
	_last_seed = s_i
	var seed_f: float = float((s_i & 0xFFFF) + 1) * 0.137 + float((s_i >> 16) & 0xFF) * 0.019
	var r_px := clampf(radius_px, 48.0, 420.0)
	var lf := clampf(life, 0.24, 0.90)
	_active.append({
		"pos": world_pos,
		"radius_px": r_px,
		"radius_world": r_px * WORLD_SCALE,
		"style": style,
		"seed_i": s_i,
		"seed_f": seed_f,
		"age": 0.0,
		"life": lf,
	})
	_spawned_total += 1
	_spawn_dust_puffs(world_pos, r_px * WORLD_SCALE, style, s_i)
	_upload_all_multimeshes()
	return s_i


func _spawn_dust_puffs(world_pos: Vector2, radius_world: float, style: int, s_i: int) -> void:
	var prng := RandomNumberGenerator.new()
	prng.seed = int(s_i) * 2654435761 + 2246822519
	var cx := world_pos.x * WORLD_SCALE
	var cz := world_pos.y * WORLD_SCALE
	var puff_count := prng.randi_range(6, 8)
	var base_rot := prng.randf() * TAU
	var sc := clampf(radius_world / 1.50, 0.55, 1.55)
	if style == STYLE_STUN_QUAKE:
		sc *= 1.12

	for i in range(puff_count):
		while _puffs.size() >= MAX_PUFFS:
			_puffs.pop_front()
		var ang := base_rot + (float(i) + prng.randf_range(-0.26, 0.26)) * (TAU / float(puff_count))
		var start_r := radius_world * prng.randf_range(0.18, 0.34)
		var out_spd := radius_world * prng.randf_range(3.6, 5.2)
		var sz := PUFF_QUAD_SIZE_3D * sc * prng.randf_range(0.72, 1.12)
		var start_y := prng.randf_range(0.10, 0.20)
		_puffs.append({
			"pos": Vector3(cx + cos(ang) * start_r, start_y, cz + sin(ang) * start_r),
			"vel": Vector3(cos(ang) * out_spd, prng.randf_range(0.20, 0.45), sin(ang) * out_spd),
			"size": sz,
			"seed_f": float((prng.randi() & 0xFFFF) + 1) * 0.173,
			"age": -prng.randf_range(0.015, 0.045),
			"life": prng.randf_range(0.34, 0.43),
		})
		_puffs_spawned_total += 1


func step(delta: float) -> void:
	if delta <= 0.0:
		return
	var any_active := not _active.is_empty() or not _puffs.is_empty()
	if not any_active:
		if visible:
			visible = false
			if multimesh != null:
				multimesh.visible_instance_count = 0
		if _puff_mm != null and _puff_mm.visible:
			_puff_mm.visible = false
			if _puff_mm.multimesh != null:
				_puff_mm.multimesh.visible_instance_count = 0
		return

	var i := _active.size() - 1
	while i >= 0:
		var e: Dictionary = _active[i]
		e["age"] = float(e["age"]) + delta
		if float(e["age"]) >= float(e["life"]):
			_active.remove_at(i)
		i -= 1

	var drag_mul := exp(-DUST_AIR_DRAG * delta)
	var j := _puffs.size() - 1
	while j >= 0:
		var p: Dictionary = _puffs[j]
		var age := float(p["age"]) + delta
		p["age"] = age
		if age >= float(p["life"]):
			_puffs.remove_at(j)
		elif age >= 0.0:
			var pos: Vector3 = p["pos"]
			var vel: Vector3 = p["vel"]
			pos += vel * delta
			vel.x *= drag_mul
			vel.z *= drag_mul
			vel.y *= exp(-5.0 * delta)
			pos.y = maxf(0.09, pos.y)
			p["pos"] = pos
			p["vel"] = vel
		j -= 1

	_upload_all_multimeshes()


func _upload_all_multimeshes() -> void:
	if multimesh != null:
		var cnt := mini(_active.size(), MAX_SHOCKWAVES)
		multimesh.visible_instance_count = cnt
		for idx in range(cnt):
			var e: Dictionary = _active[idx]
			var wp: Vector2 = e["pos"]
			var r_world := float(e["radius_world"])
			var life := maxf(0.01, float(e["life"]))
			var progress := clampf(float(e["age"]) / life, 0.0, 1.0)
			var quad_dim := maxf(1.2, r_world * QUAD_RADIUS_MUL)
			var xform := Transform3D(
				Basis.from_scale(Vector3(quad_dim, 1.0, quad_dim)),
				Vector3(wp.x * WORLD_SCALE, GROUND_Y, wp.y * WORLD_SCALE)
			)
			multimesh.set_instance_transform(idx, xform)
			multimesh.set_instance_custom_data(idx, Color(
				float(e["seed_f"]),
				progress,
				r_world,
				float(int(e["style"]))
			))
		visible = cnt > 0

	if _puff_mm != null and _puff_mm.multimesh != null:
		var p_cnt := 0
		for p in _puffs:
			if p_cnt >= MAX_PUFFS:
				break
			var age := float(p["age"])
			if age < 0.0:
				continue
			var t := clampf(age / maxf(0.01, float(p["life"])), 0.0, 1.0)
			var sz := float(p["size"]) * (0.68 + 0.50 * t)
			var pos: Vector3 = p["pos"]
			var xform := Transform3D(Basis.from_scale(Vector3(sz, sz, sz)), pos)
			_puff_mm.multimesh.set_instance_transform(p_cnt, xform)
			# puff_kind = 0.0 -> ground-hugging outward dust puff in bomb_pixel_puff.gdshader
			_puff_mm.multimesh.set_instance_custom_data(p_cnt, Color(
				float(p["seed_f"]),
				t,
				0.0,
				sz
			))
			p_cnt += 1
		_puff_mm.multimesh.visible_instance_count = p_cnt
		_puff_mm.visible = p_cnt > 0
		if p_cnt > 0:
			visible = true


func clear_all() -> void:
	_active.clear()
	_puffs.clear()
	if multimesh != null:
		multimesh.visible_instance_count = 0
	if _puff_mm != null and _puff_mm.multimesh != null:
		_puff_mm.multimesh.visible_instance_count = 0
		_puff_mm.visible = false
	visible = false


func active_count() -> int:
	return _active.size()


func active_puff_count() -> int:
	return _puffs.size()


func total_spawned_count() -> int:
	return _spawned_total


func draw_call_estimate() -> int:
	var dc := 0
	if multimesh != null and multimesh.visible_instance_count > 0:
		dc += 1
	if _puff_mm != null and _puff_mm.multimesh != null and _puff_mm.multimesh.visible_instance_count > 0:
		dc += 1
	return dc


func get_active_snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _active:
		out.append({
			"pos": e["pos"],
			"radius_px": float(e["radius_px"]),
			"style": int(e["style"]),
			"seed_i": int(e["seed_i"]),
			"age": float(e["age"]),
			"life": float(e["life"]),
		})
	return out
