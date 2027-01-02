class_name BombExplosion3D
extends MultiMeshInstance3D
## True 3D same-layer procedural pixel-art bomb explosion renderer (1 Draw Call).
## Renders up to MAX_BOMBS simultaneous explosions as camera-facing billboard quads
## inside PerspectiveStage3D._world_root using shaders/bomb_procedural_pixel.gdshader.
##
## Each quad is anchored on the ground plane (wx, 0.0, wz) and lifted along the
## billboard +Y axis inside the vertex shader, matching PlayerCat3D & enemy Sprite3D
## depth planes so real 3D depth occlusion works 100% accurately:
##   - Bomb behind cat (z < cat_z) -> cat occludes explosion
##   - Bomb in front of cat (z > cat_z) -> explosion occludes cat

const WORLD_SCALE := 0.01
const MAX_BOMBS := 48
const BASE_QUAD_SIZE_3D := 3.60
const DEFAULT_LIFE := 0.80

const SHADER_RES: Shader = preload("res://shaders/bomb_procedural_pixel.gdshader")

var _mat: ShaderMaterial = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _active: Array[Dictionary] = []
var _spawned_total: int = 0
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

	_rng.randomize()
	visible = false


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
	_upload_multimesh()
	return s_i


func step(delta: float) -> void:
	if _active.is_empty():
		if visible:
			visible = false
			if multimesh != null:
				multimesh.visible_instance_count = 0
		return
	var dt := maxf(0.0, delta)
	var kept: Array[Dictionary] = []
	for e in _active:
		var next_age := float(e["age"]) + dt
		if next_age < float(e["life"]):
			e["age"] = next_age
			kept.append(e)
	_active = kept
	_upload_multimesh()


func clear_all() -> void:
	_active.clear()
	if multimesh != null:
		multimesh.visible_instance_count = 0
	visible = false


func active_count() -> int:
	return _active.size()


func spawned_total() -> int:
	return _spawned_total


func active_entries() -> Array[Dictionary]:
	return _active


func last_draw_call_estimate() -> int:
	return 1 if (visible and not _active.is_empty()) else 0


func _upload_multimesh() -> void:
	if multimesh == null:
		return
	var n := mini(_active.size(), MAX_BOMBS)
	multimesh.visible_instance_count = n
	visible = n > 0
	for i in range(n):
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
