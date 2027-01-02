class_name BombExplosion3D
extends MultiMeshInstance3D
## True 3D same-layer procedural pixel-art bomb explosion renderer (up to 4 batched Draw Calls).
## Renders up to MAX_BOMBS simultaneous explosions + 3 rich same-3D-stage pixel layers inside
## PerspectiveStage3D._world_root, sharing exact 3D depth occlusion with PlayerCat3D & enemies:
##   1. Main procedural pixel fireball/smoke MultiMesh (1 DC, shaders/bomb_procedural_pixel.gdshader)
##   2. Layer A: 3D parabolic 2-bounce pixel debris chunks + warm yellow-orange embers (1 DC, shaders/bomb_pixel_debris.gdshader)
##      + flat-XZ ground pixel shadow dots beneath airborne chunks (1 DC, shaders/bomb_pixel_shadow.gdshader)
##   3. Layer B & C: Ground-hugging outward pixel dust puff ring (t=0.03..0.45s) +
##      delayed slow-rising aftermath smoke puffs (t=0.25..1.25s) (1 DC, shaders/bomb_pixel_puff.gdshader)

const WORLD_SCALE := 0.01
const MAX_BOMBS := 48
const MAX_DEBRIS := 384
const MAX_SHADOWS := 256
const MAX_PUFFS := 256
const BASE_QUAD_SIZE_3D := 3.60
const DEBRIS_QUAD_SIZE_3D := 0.32
const SHADOW_QUAD_SIZE_3D := 0.20
const PUFF_QUAD_SIZE_3D := 0.92
const DEFAULT_LIFE := 0.80
const DEBRIS_GRAVITY := 12.5
const DEBRIS_GROUND_Y := 0.03
const DEBRIS_BOUNCE_RESTITUTION := 0.38
const DEBRIS_BOUNCE_FRICTION := 0.62
const DEBRIS_MAX_BOUNCES := 2
const DUST_AIR_DRAG := 6.5

const SHADER_RES: Shader = preload("res://shaders/bomb_procedural_pixel.gdshader")
const DEBRIS_SHADER_RES: Shader = preload("res://shaders/bomb_pixel_debris.gdshader")
const SHADOW_SHADER_RES: Shader = preload("res://shaders/bomb_pixel_shadow.gdshader")
const PUFF_SHADER_RES: Shader = preload("res://shaders/bomb_pixel_puff.gdshader")

var _mat: ShaderMaterial = null
var _debris_mm: MultiMeshInstance3D = null
var _debris_mat: ShaderMaterial = null
var _shadow_mm: MultiMeshInstance3D = null
var _shadow_mat: ShaderMaterial = null
var _puff_mm: MultiMeshInstance3D = null
var _puff_mat: ShaderMaterial = null

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _active: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _puffs: Array[Dictionary] = []
var _spawned_total: int = 0
var _debris_spawned_total: int = 0
var _puffs_spawned_total: int = 0
var _last_seed: int = 0


func _init() -> void:
	name = "BombExplosion3D"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 48.0

	var qm := QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = qm
	mm.instance_count = MAX_BOMBS
	mm.visible_instance_count = 0
	multimesh = mm

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER_RES
	_mat.render_priority = 0
	material_override = _mat

	_init_child_layers()
	_rng.randomize()
	visible = false


func _init_child_layers() -> void:
	# Layer A: 3D parabolic 2-bounce pixel debris + warm yellow-orange sparks (1 DC)
	_debris_mm = MultiMeshInstance3D.new()
	_debris_mm.name = "BombDebris3D"
	_debris_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_debris_mm.extra_cull_margin = 48.0
	var d_qm := QuadMesh.new()
	d_qm.size = Vector2(1.0, 1.0)
	var d_mm := MultiMesh.new()
	d_mm.transform_format = MultiMesh.TRANSFORM_3D
	d_mm.use_custom_data = true
	d_mm.mesh = d_qm
	d_mm.instance_count = MAX_DEBRIS
	d_mm.visible_instance_count = 0
	_debris_mm.multimesh = d_mm
	_debris_mat = ShaderMaterial.new()
	_debris_mat.shader = DEBRIS_SHADER_RES
	_debris_mat.render_priority = 0
	_debris_mm.material_override = _debris_mat
	_debris_mm.visible = false
	add_child(_debris_mm)

	# Layer A-shadow: Flat-XZ ground pixel shadow dots underneath airborne debris (1 DC)
	_shadow_mm = MultiMeshInstance3D.new()
	_shadow_mm.name = "BombDebrisShadows3D"
	_shadow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow_mm.extra_cull_margin = 48.0
	var s_pm := PlaneMesh.new()
	s_pm.size = Vector2(1.0, 1.0)
	var s_mm := MultiMesh.new()
	s_mm.transform_format = MultiMesh.TRANSFORM_3D
	s_mm.use_custom_data = true
	s_mm.mesh = s_pm
	s_mm.instance_count = MAX_SHADOWS
	s_mm.visible_instance_count = 0
	_shadow_mm.multimesh = s_mm
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = SHADOW_SHADER_RES
	_shadow_mat.render_priority = -1
	_shadow_mm.material_override = _shadow_mat
	_shadow_mm.visible = false
	add_child(_shadow_mm)

	# Layer B & C: Ground-hugging outward pixel dust puff ring + delayed slow-rising aftermath smoke (1 DC)
	_puff_mm = MultiMeshInstance3D.new()
	_puff_mm.name = "BombPuffs3D"
	_puff_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puff_mm.extra_cull_margin = 48.0
	var p_qm := QuadMesh.new()
	p_qm.size = Vector2(1.0, 1.0)
	var p_mm := MultiMesh.new()
	p_mm.transform_format = MultiMesh.TRANSFORM_3D
	p_mm.use_custom_data = true
	p_mm.mesh = p_qm
	p_mm.instance_count = MAX_PUFFS
	p_mm.visible_instance_count = 0
	_puff_mm.multimesh = p_mm
	_puff_mat = ShaderMaterial.new()
	_puff_mat.shader = PUFF_SHADER_RES
	_puff_mat.render_priority = 0
	_puff_mm.material_override = _puff_mat
	_puff_mm.visible = false
	add_child(_puff_mm)


func spawn_explosion(world_pos: Vector2, scale_mul: float = 1.0, seed_i: int = -1, life: float = DEFAULT_LIFE) -> int:
	# Deduplicate near-identical spawns within 0.04s
	for e in _active:
		if float(e["age"]) < 0.04:
			if (e["pos"] as Vector2).distance_squared_to(world_pos) < 400.0:
				return int(e["seed_i"])
	while _active.size() >= MAX_BOMBS:
		_active.pop_front()
	var s_i: int = seed_i if seed_i >= 0 else _rng.randi()
	# Guarantee consecutive spawns never accidentally collide on seed
	if s_i == _last_seed:
		s_i += 7919
	_last_seed = s_i
	var seed_f: float = float((s_i & 0xFFFF) + 1) * 0.137 + float((s_i >> 16) & 0xFF) * 0.019
	var sc := clampf(scale_mul, 0.35, 2.2)
	var lf := clampf(life, 0.25, 2.0)
	_active.append({
		"pos": world_pos,
		"scale": sc,
		"seed_i": s_i,
		"seed_f": seed_f,
		"age": 0.0,
		"life": lf,
	})
	_spawned_total += 1
	_spawn_explosion_layers(world_pos, sc, s_i)
	_upload_all_multimeshes()
	return s_i


func _spawn_explosion_layers(world_pos: Vector2, sc: float, s_i: int) -> void:
	var prng := RandomNumberGenerator.new()
	prng.seed = int(s_i) * 2654435761 + 1013904223
	var cx := world_pos.x * WORLD_SCALE
	var cz := world_pos.y * WORLD_SCALE
	var is_small := sc < 0.75

	# Layer A1: 10-14 varied 3D pixel char/rock debris chunks (scaled ~55% for meteor storm)
	var chunk_n := prng.randi_range(6, 7) if is_small else prng.randi_range(10, 14)
	for ci in range(chunk_n):
		while _debris.size() >= MAX_DEBRIS:
			_debris.pop_front()
		var base_ang := (float(ci) / float(chunk_n)) * TAU + prng.randf_range(-0.34, 0.34)
		var spd_xz := prng.randf_range(1.45, 3.35) * sc
		var vy0 := prng.randf_range(2.90, 5.10) * (0.72 + 0.28 * sc)
		var sz_n := prng.randf_range(0.05, 0.46) # < 0.5 => debris chunk (2x2..4x4 px)
		var q_sz := DEBRIS_QUAD_SIZE_3D * (0.85 + 0.35 * sc)
		_debris.append({
			"is_spark": false,
			"x": cx + cos(base_ang) * 0.14 * sc,
			"y": prng.randf_range(0.18, 0.42) * sc,
			"z": cz + sin(base_ang) * 0.14 * sc,
			"vx": cos(base_ang) * spd_xz,
			"vy": vy0,
			"vz": sin(base_ang) * spd_xz,
			"rot": prng.randf_range(0.0, TAU),
			"rot_vel": prng.randf_range(-11.0, 11.0),
			"kind": sz_n,
			"quad_sz": q_sz,
			"seed_f": prng.randf_range(1.0, 999.0),
			"age": 0.0,
			"life": prng.randf_range(0.78, 1.15),
			"bounces": 0,
		})
		_debris_spawned_total += 1

	# Layer A2: 6-8 warm yellow-orange glowing sparks/embers (scaled ~55% for meteor storm)
	var spark_n := prng.randi_range(3, 4) if is_small else prng.randi_range(6, 8)
	for si in range(spark_n):
		while _debris.size() >= MAX_DEBRIS:
			_debris.pop_front()
		var s_ang := (float(si) / float(spark_n)) * TAU + prng.randf_range(-0.42, 0.42)
		var s_spd := prng.randf_range(2.10, 4.40) * sc
		var s_vy := prng.randf_range(3.20, 5.60) * (0.72 + 0.28 * sc)
		var kind_s := prng.randf_range(0.55, 0.98) # >= 0.5 => glowing yellow-orange spark
		var q_sz_s := DEBRIS_QUAD_SIZE_3D * (0.78 + 0.28 * sc)
		_debris.append({
			"is_spark": true,
			"x": cx + cos(s_ang) * 0.10 * sc,
			"y": prng.randf_range(0.22, 0.52) * sc,
			"z": cz + sin(s_ang) * 0.10 * sc,
			"vx": cos(s_ang) * s_spd,
			"vy": s_vy,
			"vz": sin(s_ang) * s_spd,
			"rot": 0.0,
			"rot_vel": 0.0,
			"kind": kind_s,
			"quad_sz": q_sz_s,
			"seed_f": prng.randf_range(1.0, 999.0),
			"age": 0.0,
			"life": prng.randf_range(0.46, 0.74),
			"bounces": 0,
		})
		_debris_spawned_total += 1

	# Layer B: 5-7 ground-hugging outward pixel dust puff ring (t = 0.03..0.45s)
	var dust_n := prng.randi_range(3, 4) if is_small else prng.randi_range(5, 7)
	var dust_ang0 := prng.randf_range(0.0, TAU)
	for di in range(dust_n):
		while _puffs.size() >= MAX_PUFFS:
			_puffs.pop_front()
		var d_ang := dust_ang0 + (float(di) / float(dust_n)) * TAU + prng.randf_range(-0.28, 0.28)
		var d_spd := prng.randf_range(3.60, 5.40) * sc
		var d_r0 := prng.randf_range(0.22, 0.36) * sc
		_puffs.append({
			"is_smoke": false,
			"x": cx + cos(d_ang) * d_r0,
			"y": prng.randf_range(0.15, 0.26) * (0.75 + 0.25 * sc),
			"z": cz + sin(d_ang) * d_r0,
			"vx": cos(d_ang) * d_spd,
			"vy": prng.randf_range(0.08, 0.22),
			"vz": sin(d_ang) * d_spd,
			"sway_phase": prng.randf_range(0.0, TAU),
			"sway_amp": 0.0,
			"quad_sz": PUFF_QUAD_SIZE_3D * prng.randf_range(0.78, 1.12) * sc,
			"seed_f": prng.randf_range(1.0, 999.0),
			"delay": prng.randf_range(0.03, 0.07),
			"age": 0.0,
			"life": prng.randf_range(0.36, 0.44),
		})
		_puffs_spawned_total += 1

	# Layer C: 3-5 delayed slow-rising aftermath pixel smoke puffs (t = 0.25..1.25s)
	var smoke_n := prng.randi_range(2, 3) if is_small else prng.randi_range(3, 5)
	for ki in range(smoke_n):
		while _puffs.size() >= MAX_PUFFS:
			_puffs.pop_front()
		var k_ang := prng.randf_range(0.0, TAU)
		var k_rad := prng.randf_range(0.06, 0.38) * sc
		var delay_k := 0.25 + float(ki) * (0.30 / maxf(1.0, float(smoke_n))) + prng.randf_range(0.0, 0.07)
		_puffs.append({
			"is_smoke": true,
			"x": cx + cos(k_ang) * k_rad,
			"y": prng.randf_range(0.18, 0.32) * (0.75 + 0.25 * sc),
			"z": cz + sin(k_ang) * k_rad,
			"vx": cos(k_ang) * prng.randf_range(0.08, 0.24) * sc,
			"vy": prng.randf_range(0.58, 0.92) * (0.78 + 0.22 * sc),
			"vz": sin(k_ang) * prng.randf_range(0.08, 0.24) * sc,
			"sway_phase": prng.randf_range(0.0, TAU),
			"sway_amp": prng.randf_range(0.18, 0.34) * sc,
			"quad_sz": PUFF_QUAD_SIZE_3D * prng.randf_range(0.74, 1.08) * sc,
			"seed_f": prng.randf_range(1.0, 999.0),
			"delay": delay_k,
			"age": 0.0,
			"life": prng.randf_range(0.68, 0.92),
		})
		_puffs_spawned_total += 1


func step(delta: float) -> void:
	if _active.is_empty() and _debris.is_empty() and _puffs.is_empty():
		if visible:
			_hide_all()
		return
	var dt := maxf(0.0, delta)

	# Step main procedural fireballs
	if not _active.is_empty():
		var kept_b: Array[Dictionary] = []
		for e in _active:
			var next_age := float(e["age"]) + dt
			if next_age < float(e["life"]):
				e["age"] = next_age
				kept_b.append(e)
		_active = kept_b

	# Step Layer A: 3D parabolic 2-bounce debris chunks + sparks
	if not _debris.is_empty():
		var kept_d: Array[Dictionary] = []
		var ground_damp := pow(0.06, dt)
		for d in _debris:
			var next_age := float(d["age"]) + dt
			if next_age >= float(d["life"]):
				continue
			d["age"] = next_age
			var x := float(d["x"]) + float(d["vx"]) * dt
			var y := float(d["y"]) + float(d["vy"]) * dt
			var z := float(d["z"]) + float(d["vz"]) * dt
			var vy := float(d["vy"]) - DEBRIS_GRAVITY * dt
			var vx := float(d["vx"])
			var vz := float(d["vz"])
			var rot := float(d["rot"]) + float(d["rot_vel"]) * dt
			var rot_vel := float(d["rot_vel"])
			var bounces := int(d["bounces"])

			if y <= DEBRIS_GROUND_Y:
				y = DEBRIS_GROUND_Y
				if vy < -0.15 and bounces < DEBRIS_MAX_BOUNCES:
					vy = -vy * DEBRIS_BOUNCE_RESTITUTION
					vx *= DEBRIS_BOUNCE_FRICTION
					vz *= DEBRIS_BOUNCE_FRICTION
					rot_vel *= 0.55
					bounces += 1
				else:
					vy = 0.0
					vx *= ground_damp
					vz *= ground_damp
					rot_vel = 0.0

			d["x"] = x
			d["y"] = y
			d["z"] = z
			d["vx"] = vx
			d["vy"] = vy
			d["vz"] = vz
			d["rot"] = rot
			d["rot_vel"] = rot_vel
			d["bounces"] = bounces
			kept_d.append(d)
		_debris = kept_d

	# Step Layer B & C: ground dust ring (hard air-drag brake) + slow-rising aftermath smoke
	if not _puffs.is_empty():
		var kept_p: Array[Dictionary] = []
		var dust_drag := exp(-DUST_AIR_DRAG * dt)
		for pf in _puffs:
			var delay := float(pf["delay"])
			if delay > 0.0:
				var rem := delay - dt
				if rem > 0.0:
					pf["delay"] = rem
					kept_p.append(pf)
					continue
				else:
					pf["delay"] = 0.0
					# Advance by leftover sub-step
					var sub_dt := -rem
					pf["age"] = float(pf["age"]) + sub_dt
			else:
				pf["age"] = float(pf["age"]) + dt

			var age := float(pf["age"])
			if age >= float(pf["life"]):
				continue

			if bool(pf["is_smoke"]):
				# Slow-rising aftermath smoke with gentle sinusoidal XZ sway
				var phase := float(pf["sway_phase"])
				var amp := float(pf["sway_amp"])
				var sway_vx := cos(age * 4.2 + phase) * amp
				var sway_vz := sin(age * 3.5 + phase * 1.3) * amp * 0.65
				pf["x"] = float(pf["x"]) + (float(pf["vx"]) + sway_vx) * dt
				pf["y"] = float(pf["y"]) + float(pf["vy"]) * dt
				pf["z"] = float(pf["z"]) + (float(pf["vz"]) + sway_vz) * dt
			else:
				# Fast-kick, hard-brake ground dust puff ring
				var vx := float(pf["vx"]) * dust_drag
				var vz := float(pf["vz"]) * dust_drag
				pf["vx"] = vx
				pf["vz"] = vz
				pf["x"] = float(pf["x"]) + vx * dt
				pf["y"] = float(pf["y"]) + float(pf["vy"]) * dt * dust_drag
				pf["z"] = float(pf["z"]) + vz * dt

			kept_p.append(pf)
		_puffs = kept_p

	_upload_all_multimeshes()


func clear_all() -> void:
	_active.clear()
	_debris.clear()
	_puffs.clear()
	_hide_all()


func _hide_all() -> void:
	if multimesh != null:
		multimesh.visible_instance_count = 0
	if _debris_mm != null and _debris_mm.multimesh != null:
		_debris_mm.multimesh.visible_instance_count = 0
		_debris_mm.visible = false
	if _shadow_mm != null and _shadow_mm.multimesh != null:
		_shadow_mm.multimesh.visible_instance_count = 0
		_shadow_mm.visible = false
	if _puff_mm != null and _puff_mm.multimesh != null:
		_puff_mm.multimesh.visible_instance_count = 0
		_puff_mm.visible = false
	visible = false


func active_count() -> int:
	return _active.size()


func active_debris_count() -> int:
	return _debris.size()


func active_puff_count() -> int:
	return _puffs.size()


func spawned_total() -> int:
	return _spawned_total


func debris_spawned_total() -> int:
	return _debris_spawned_total


func puffs_spawned_total() -> int:
	return _puffs_spawned_total


func active_entries() -> Array[Dictionary]:
	return _active


func active_debris_entries() -> Array[Dictionary]:
	return _debris


func active_puff_entries() -> Array[Dictionary]:
	return _puffs


func debris_multimesh() -> MultiMeshInstance3D:
	return _debris_mm


func shadow_multimesh() -> MultiMeshInstance3D:
	return _shadow_mm


func puff_multimesh() -> MultiMeshInstance3D:
	return _puff_mm


func last_draw_call_estimate() -> int:
	if not visible:
		return 0
	var dc := 0
	if multimesh != null and multimesh.visible_instance_count > 0:
		dc += 1
	if _debris_mm != null and _debris_mm.visible and _debris_mm.multimesh != null and _debris_mm.multimesh.visible_instance_count > 0:
		dc += 1
	if _shadow_mm != null and _shadow_mm.visible and _shadow_mm.multimesh != null and _shadow_mm.multimesh.visible_instance_count > 0:
		dc += 1
	if _puff_mm != null and _puff_mm.visible and _puff_mm.multimesh != null and _puff_mm.multimesh.visible_instance_count > 0:
		dc += 1
	return dc


func _upload_all_multimeshes() -> void:
	# 1. Main procedural pixel fireballs
	var n_b := mini(_active.size(), MAX_BOMBS)
	if multimesh != null:
		multimesh.visible_instance_count = n_b
		for i in range(n_b):
			var e: Dictionary = _active[i]
			var pos: Vector2 = e["pos"]
			var sc: float = float(e["scale"])
			var quad_sz := BASE_QUAD_SIZE_3D * sc
			var t := clampf(float(e["age"]) / maxf(0.001, float(e["life"])), 0.0, 1.0)
			var xf := Transform3D(
				Basis.from_scale(Vector3(quad_sz, quad_sz, 1.0)),
				Vector3(pos.x * WORLD_SCALE, 0.0, pos.y * WORLD_SCALE)
			)
			multimesh.set_instance_transform(i, xf)
			multimesh.set_instance_custom_data(i, Color(float(e["seed_f"]), t, sc, 0.0))

	# 2. Layer A: 3D parabolic debris chunks + glowing embers, and their flat-XZ ground shadows
	var n_d := mini(_debris.size(), MAX_DEBRIS)
	var n_sh := 0
	if _debris_mm != null and _debris_mm.multimesh != null:
		var dmm := _debris_mm.multimesh
		var smm := _shadow_mm.multimesh if (_shadow_mm != null) else null
		dmm.visible_instance_count = n_d
		_debris_mm.visible = n_d > 0
		for i in range(n_d):
			var d: Dictionary = _debris[i]
			var q_sz := float(d["quad_sz"])
			var t := clampf(float(d["age"]) / maxf(0.001, float(d["life"])), 0.0, 1.0)
			var dx := float(d["x"])
			var dy := float(d["y"])
			var dz := float(d["z"])
			var xf := Transform3D(
				Basis.from_scale(Vector3(q_sz, q_sz, 1.0)),
				Vector3(dx, dy, dz)
			)
			dmm.set_instance_transform(i, xf)
			dmm.set_instance_custom_data(i, Color(float(d["kind"]), float(d["rot"]), t, float(d["seed_f"])))

			# Project smooth procedural soft shadow directly below airborne debris chunks
			if smm != null and (not bool(d["is_spark"])) and dy > 0.04 and n_sh < MAX_SHADOWS:
				var h_norm := clampf(dy / 2.2, 0.0, 1.0)
				var sh_scale := lerpf(1.18, 1.48, h_norm) * SHADOW_QUAD_SIZE_3D * (q_sz / DEBRIS_QUAD_SIZE_3D)
				var sh_alpha := (1.0 - smoothstep(0.74, 1.0, t)) * 0.46
				var sxf := Transform3D(
					Basis.from_scale(Vector3(sh_scale, 1.0, sh_scale)),
					Vector3(dx, 0.025, dz)
				)
				smm.set_instance_transform(n_sh, sxf)
				smm.set_instance_custom_data(n_sh, Color(h_norm, 0.52, sh_alpha, 0.84))
				n_sh += 1
		if smm != null:
			smm.visible_instance_count = n_sh
			_shadow_mm.visible = n_sh > 0

	# 3. Layer B & C: Ground dust puff ring + slow-rising aftermath smoke
	var n_p := 0
	if _puff_mm != null and _puff_mm.multimesh != null:
		var pmm := _puff_mm.multimesh
		for pf in _puffs:
			if float(pf["delay"]) > 0.0:
				continue
			if n_p >= MAX_PUFFS:
				break
			var q_sz := float(pf["quad_sz"])
			var t := clampf(float(pf["age"]) / maxf(0.001, float(pf["life"])), 0.0, 1.0)
			var kind_f := 1.0 if bool(pf["is_smoke"]) else 0.0
			var pxf := Transform3D(
				Basis.from_scale(Vector3(q_sz, q_sz, 1.0)),
				Vector3(float(pf["x"]), float(pf["y"]), float(pf["z"]))
			)
			pmm.set_instance_transform(n_p, pxf)
			pmm.set_instance_custom_data(n_p, Color(float(pf["seed_f"]), t, kind_f, 1.0))
			n_p += 1
		pmm.visible_instance_count = n_p
		_puff_mm.visible = n_p > 0

	visible = (n_b > 0) or (n_d > 0) or (n_p > 0)
