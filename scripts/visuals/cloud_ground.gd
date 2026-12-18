extends Node2D
class_name CloudGround

## 2.5D 云海：底图 + 底层云（单位之下）+ 前景遮挡云（单位之上、子弹/HUD 之下）。
## 前云按 mound.base_y 与单位 Y 比较，盖住身后单位的腿/下半身；踩压透出野外四方连续底图。

const MAX_DENTS := 64
const MAX_UNITS := 32
const TRAIL_LIFE := 1.05
const PLAYER_DEPTH := 2.8
const ENEMY_DEPTH := 1.55
const TURRET_DEPTH := 2.4
const CAMP_DEPTH := 2.0
const TRAIL_STEP_FRAC := 0.28
const FLOOR_TEX_PATH := "res://assets/ground/tile_wild_floor.png"
const TILE_WORLD_SIZE := 460.0
## Above turrets (5), below liquid bullets (8).
const FRONT_Z := 6
const BACK_Z := -10
## 云下面的连续地面：只在云效果关闭、CloudBack 隐藏时看得到。
const FLOOR_Z := -10

var player: Player
var enemies_provider: Callable = Callable()
var turrets_provider: Callable = Callable()
var camp_layout: CampLayout
var day_night: DayNightCycle
var camera: Camera2D
var sandbox_mode: bool = false

var _floor_rect: ColorRect
var _floor_mat: ShaderMaterial
var _back_rect: ColorRect
var _front_rect: ColorRect
var _back_mat: ShaderMaterial
var _front_mat: ShaderMaterial
var _time: float = 0.0
var _trails: Array = []
var _last_player_pos: Vector2 = Vector2.INF
var _last_enemy_pos: Dictionary = {}
var _phase_blend: float = 0.0
var floor_texture: Texture2D
var has_floor_texture: bool = false
var last_dent_count: int = 0
var last_dents: PackedVector4Array = PackedVector4Array()
var last_unit_count: int = 0
## 云效果开关（设置面板）。关闭时隐藏 CloudBack / CloudFront，跳过云层每帧更新。
var cloud_effect_enabled: bool = true


func _ready() -> void:
	# Container stays neutral; child rects use absolute z_index.
	z_index = 0
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "CloudGround"
	var sh: Shader = load("res://shaders/cloud_ground.gdshader") as Shader
	_back_mat = ShaderMaterial.new()
	_back_mat.shader = sh
	_front_mat = ShaderMaterial.new()
	_front_mat.shader = sh

	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = load("res://shaders/floor_base.gdshader") as Shader
	_floor_rect = _make_rect("FloorBase", _floor_mat, FLOOR_Z)
	_floor_mat.set_shader_parameter("world_origin", Vector2(-4000, -4000))
	_floor_mat.set_shader_parameter("rect_size", Vector2(8000, 8000))
	_floor_mat.set_shader_parameter("tile_world_size", TILE_WORLD_SIZE)
	add_child(_floor_rect)

	_back_rect = _make_rect("CloudBack", _back_mat, BACK_Z)
	_front_rect = _make_rect("CloudFront", _front_mat, FRONT_Z)
	add_child(_back_rect)
	add_child(_front_rect)

	for mat in [_back_mat, _front_mat]:
		mat.set_shader_parameter("world_origin", Vector2(-4000, -4000))
		mat.set_shader_parameter("rect_size", Vector2(8000, 8000))
		mat.set_shader_parameter("sun_dir", Vector3(0.45, -0.55, 0.70))
		mat.set_shader_parameter("tile_world_size", TILE_WORLD_SIZE)
		mat.set_shader_parameter("dent_count", 0)
		mat.set_shader_parameter("unit_count", 0)
	_back_mat.set_shader_parameter("layer_mode", 0.0)
	_front_mat.set_shader_parameter("layer_mode", 1.0)
	_bind_floor_texture()
	last_dents.resize(MAX_DENTS)
	_push_empty_dents()


func _make_rect(p_name: String, mat: ShaderMaterial, abs_z: int) -> ColorRect:
	var r := ColorRect.new()
	r.name = p_name
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.material = mat
	r.color = Color(1, 1, 1, 1)
	r.size = Vector2(8000, 8000)
	r.position = Vector2(-4000, -4000)
	r.z_as_relative = false
	r.z_index = abs_z
	return r


func _bind_floor_texture() -> void:
	floor_texture = null
	has_floor_texture = false
	if ResourceLoader.exists(FLOOR_TEX_PATH):
		var tex := load(FLOOR_TEX_PATH)
		if tex is Texture2D:
			floor_texture = tex as Texture2D
			has_floor_texture = true
	for mat in [_back_mat, _front_mat, _floor_mat]:
		if mat == null:
			continue
		if has_floor_texture and floor_texture != null:
			mat.set_shader_parameter("floor_tex", floor_texture)
			mat.set_shader_parameter("has_floor_tex", 1.0)
		else:
			mat.set_shader_parameter("has_floor_tex", 0.0)
	if not has_floor_texture:
		push_warning("CloudGround: floor tile missing, using procedural fallback")


func setup(
	p_player: Player,
	p_enemies: Callable,
	p_turrets: Callable,
	p_camp: CampLayout,
	p_day_night: DayNightCycle,
	p_camera: Camera2D,
	p_sandbox: bool = false
) -> void:
	player = p_player
	enemies_provider = p_enemies
	turrets_provider = p_turrets
	camp_layout = p_camp
	day_night = p_day_night
	camera = p_camera
	sandbox_mode = p_sandbox


func _process(delta: float) -> void:
	if not cloud_effect_enabled:
		# 云层隐藏：只更新地面的昼夜色调，跳过踩压 / 单位等云层 uniform 更新。
		_update_phase_palette(delta)
		return
	_time += delta
	_update_trails(delta)
	_fit_to_view()
	_collect_and_push_dents(delta)
	_collect_and_push_units()
	_update_phase_palette(delta)
	_set_both("cloud_time", _time)


func set_cloud_effect_enabled(enabled: bool) -> void:
	cloud_effect_enabled = enabled
	if _back_rect:
		_back_rect.visible = enabled
	if _front_rect:
		_front_rect.visible = enabled


func is_cloud_effect_enabled() -> bool:
	return cloud_effect_enabled


func floor_layer_or_null() -> ColorRect:
	return _floor_rect


func phase_blend() -> float:
	return _phase_blend


func trail_count() -> int:
	return _trails.size()


func material_or_null() -> ShaderMaterial:
	return _back_mat


func front_material_or_null() -> ShaderMaterial:
	return _front_mat


func back_layer_z() -> int:
	return BACK_Z if _back_rect == null else _back_rect.z_index


func front_layer_z() -> int:
	return FRONT_Z if _front_rect == null else _front_rect.z_index


func has_foreground_layer() -> bool:
	return _front_rect != null and is_instance_valid(_front_rect)


func _set_both(key: String, value: Variant) -> void:
	if _back_mat:
		_back_mat.set_shader_parameter(key, value)
	if _front_mat:
		_front_mat.set_shader_parameter(key, value)


func _push_empty_dents() -> void:
	var arr := PackedVector4Array()
	arr.resize(MAX_DENTS)
	for i in MAX_DENTS:
		arr[i] = Vector4.ZERO
	_set_both("dents", arr)
	_set_both("dent_count", 0)
	last_dent_count = 0
	last_dents = arr


func _fit_to_view() -> void:
	for r in [_back_rect, _front_rect]:
		if r == null:
			continue
		_set_both("world_origin", r.global_position)
		_set_both("rect_size", r.size)
		break


func _update_trails(delta: float) -> void:
	if _trails.is_empty():
		return
	var kept: Array = []
	for t in _trails:
		t["age"] = float(t["age"]) + delta
		if float(t["age"]) < float(t["life"]):
			kept.append(t)
	_trails = kept


func _trail_strength(t: Dictionary) -> float:
	var life := maxf(float(t["life"]), 0.001)
	var u := clampf(1.0 - float(t["age"]) / life, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _emit_trail(pos: Vector2, radius: float, depth: float, life: float = TRAIL_LIFE) -> void:
	if _trails.size() >= MAX_DENTS:
		_trails.pop_front()
	_trails.append({
		"pos": pos,
		"radius": radius,
		"depth": depth,
		"age": 0.0,
		"life": life,
	})


func _collect_and_push_dents(delta: float) -> void:
	var arr := PackedVector4Array()
	arr.resize(MAX_DENTS)
	for i in MAX_DENTS:
		arr[i] = Vector4.ZERO
	var count := 0

	if player != null and is_instance_valid(player) and player.is_alive():
		var pr := player.get_body_radius() if player.has_method("get_body_radius") else 30.0
		var ppos := player.global_position
		if count < MAX_DENTS:
			arr[count] = Vector4(ppos.x, ppos.y, pr * 1.85, PLAYER_DEPTH)
			count += 1
		if _last_player_pos != Vector2.INF:
			var step := pr * TRAIL_STEP_FRAC
			var dist := ppos.distance_to(_last_player_pos)
			if dist >= step:
				var n := mini(6, int(dist / maxf(step, 1.0)))
				for i in n:
					var t := float(i + 1) / float(n + 1)
					var sample: Vector2 = _last_player_pos.lerp(ppos, t)
					_emit_trail(sample, pr * 1.05, PLAYER_DEPTH * 0.85, TRAIL_LIFE)
				_last_player_pos = ppos
		else:
			_last_player_pos = ppos
	else:
		_last_player_pos = Vector2.INF

	var live_enemy_ids: Dictionary = {}
	if enemies_provider.is_valid():
		var enemies: Array = enemies_provider.call()
		for e in enemies:
			if e == null or not is_instance_valid(e) or not (e is Enemy):
				continue
			var en := e as Enemy
			if not en.is_alive():
				continue
			var eid := en.get_instance_id()
			live_enemy_ids[eid] = true
			var er := maxf(en.radius, 12.0)
			var epos := en.global_position
			var depth := ENEMY_DEPTH * clampf(er / 18.0, 0.75, 1.45)
			if count < MAX_DENTS:
				arr[count] = Vector4(epos.x, epos.y, er * 1.25, depth)
				count += 1
			if _last_enemy_pos.has(eid):
				var prev: Vector2 = _last_enemy_pos[eid]
				if epos.distance_to(prev) >= er * TRAIL_STEP_FRAC:
					_emit_trail(prev, er * 0.85, depth * 0.55, TRAIL_LIFE * 0.7)
					_last_enemy_pos[eid] = epos
			else:
				_last_enemy_pos[eid] = epos
	var drop_ids: Array = []
	for eid in _last_enemy_pos.keys():
		if not live_enemy_ids.has(eid):
			drop_ids.append(eid)
	for eid in drop_ids:
		_last_enemy_pos.erase(eid)

	if turrets_provider.is_valid():
		for t in turrets_provider.call():
			if t == null or not is_instance_valid(t) or not (t is Node2D):
				continue
			var tp := (t as Node2D).global_position
			if count < MAX_DENTS:
				arr[count] = Vector4(tp.x, tp.y, CampLayout.TURRET_RADIUS * 1.25, TURRET_DEPTH)
				count += 1

	if (not sandbox_mode) and camp_layout != null and is_instance_valid(camp_layout):
		var bar := camp_layout.bar_center
		var bar_r := maxf(camp_layout.bar_radius * 0.42, 48.0)
		if count < MAX_DENTS:
			arr[count] = Vector4(bar.x, bar.y, bar_r, CAMP_DEPTH)
			count += 1
		var chest := camp_layout.chest_position()
		if count < MAX_DENTS:
			arr[count] = Vector4(chest.x, chest.y, CampLayout.CHEST_RADIUS * 1.2, CAMP_DEPTH * 0.85)
			count += 1

	for t in _trails:
		if count >= MAX_DENTS:
			break
		var s := _trail_strength(t)
		if s <= 0.01:
			continue
		var tp2: Vector2 = t["pos"]
		arr[count] = Vector4(tp2.x, tp2.y, float(t["radius"]), float(t["depth"]) * s)
		count += 1

	_set_both("dents", arr)
	_set_both("dent_count", count)
	last_dent_count = count
	last_dents = arr
	if delta < 0.0:
		pass


func _collect_and_push_units() -> void:
	var arr := PackedVector4Array()
	arr.resize(MAX_UNITS)
	for i in MAX_UNITS:
		arr[i] = Vector4.ZERO
	var count := 0

	if player != null and is_instance_valid(player) and player.is_alive():
		var pr := player.get_body_radius() if player.has_method("get_body_radius") else 30.0
		# CatVisual FOOT_Y ~ 38; body extends upward ~70–90px after scale.
		arr[count] = Vector4(player.global_position.x, player.global_position.y, pr, 78.0)
		count += 1

	if enemies_provider.is_valid():
		for e in enemies_provider.call():
			if count >= MAX_UNITS:
				break
			if e == null or not is_instance_valid(e) or not (e is Enemy):
				continue
			var en := e as Enemy
			if not en.is_alive():
				continue
			var er := maxf(en.radius, 12.0)
			arr[count] = Vector4(en.global_position.x, en.global_position.y, er, er * 2.4)
			count += 1

	if turrets_provider.is_valid():
		for t in turrets_provider.call():
			if count >= MAX_UNITS:
				break
			if t == null or not is_instance_valid(t) or not (t is Node2D):
				continue
			var tp := (t as Node2D).global_position
			arr[count] = Vector4(tp.x, tp.y, CampLayout.TURRET_RADIUS, 46.0)
			count += 1

	if (not sandbox_mode) and camp_layout != null and is_instance_valid(camp_layout):
		if count < MAX_UNITS:
			var bar := camp_layout.bar_center
			arr[count] = Vector4(bar.x, bar.y, 70.0, 42.0)
			count += 1
		if count < MAX_UNITS:
			var chest := camp_layout.chest_position()
			arr[count] = Vector4(chest.x, chest.y, CampLayout.CHEST_RADIUS, 40.0)
			count += 1

	_set_both("units", arr)
	_set_both("unit_count", count)
	last_unit_count = count


func _update_phase_palette(delta: float) -> void:
	var target := 0.0
	if sandbox_mode or day_night == null:
		target = 0.0
	else:
		match day_night.phase:
			DayNightCycle.Phase.DAY:
				target = 0.0
			DayNightCycle.Phase.PREP:
				target = 1.0
			DayNightCycle.Phase.NIGHT, DayNightCycle.Phase.DEFEAT:
				target = 2.0
			DayNightCycle.Phase.VICTORY:
				target = 0.35
			_:
				target = 0.0
	_phase_blend = move_toward(_phase_blend, target, 2.8 * maxf(delta, 0.0))
	_set_both("phase_blend", _phase_blend)
	if _floor_mat:
		_floor_mat.set_shader_parameter("phase_blend", _phase_blend)
	var sun := Vector3(0.45, -0.55, 0.70)
	if _phase_blend > 0.5 and _phase_blend < 1.5:
		sun = Vector3(0.75, -0.25, 0.55)
	elif _phase_blend >= 1.5:
		sun = Vector3(-0.25, -0.35, 0.80)
	_set_both("sun_dir", sun)
