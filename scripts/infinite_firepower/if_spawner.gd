extends Node
class_name InfiniteFirepowerSpawner

## 无限火力 19 怪按等级刷怪器：
## - 读取 enemy_catalog.json 全部 19 只怪 + infinite_firepower_config.json 强度/等级/精英/Boss 规则
## - HP = base_hp * 3.0 * (1 + hp_scale_per_level * (level - 1))
## - 接触伤害每级 +4%
## - 精英怪：HP ×3.2、体型 ×1.38、经验 ×4、速度 ×1.12、接触伤害 ×1.5，金色光环 #FFD24A
## - Boss 事件：Lv18 首次出现大恶魔，之后每 8 级一次，同时最多 1 只

signal enemy_spawned(enemy: Enemy)
signal boss_spawned(enemy: Enemy)

var catalog: InfiniteFirepowerCatalog
var enemy_catalog: EnemyCatalog
var player: Node2D
var enemy_container: Node
var effect_container: Node
var camera: Camera2D
var enabled: bool = false

var current_level: int = 1
var _timer: float = 0.0
var _rng := RandomNumberGenerator.new()
var _alive: Array[Enemy] = []
var _triggered_boss_levels: Dictionary = {}


func setup(
	p_catalog: InfiniteFirepowerCatalog,
	p_enemy_catalog: EnemyCatalog,
	p_player: Node2D,
	p_enemy_container: Node,
	p_effect_container: Node = null,
	p_camera: Camera2D = null,
	seed_value: int = -1
) -> void:
	catalog = p_catalog
	enemy_catalog = p_enemy_catalog
	player = p_player
	enemy_container = p_enemy_container
	effect_container = p_effect_container
	camera = p_camera
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	current_level = 1
	_timer = 0.0
	_alive.clear()
	_triggered_boss_levels.clear()


func set_level(level: int) -> void:
	current_level = maxi(1, level)
	_check_boss_events()


func get_alive_enemies() -> Array:
	_prune()
	var out: Array = []
	for e in _alive:
		out.append(e)
	return out


func alive_count() -> int:
	_prune()
	return _alive.size()


func stop() -> void:
	enabled = false


func _physics_process(delta: float) -> void:
	if not enabled or catalog == null or enemy_catalog == null:
		return
	if player == null or not is_instance_valid(player):
		return
	if player.has_method("is_alive") and not player.is_alive():
		return

	var dens := catalog.density_for_level(current_level)
	var interval := maxf(0.12, float(dens.get("spawn_interval_s", 1.1)))
	var max_alive := maxi(1, int(dens.get("max_alive", 10)))
	var burst := maxi(1, int(dens.get("burst_size", 1)))

	_relocate_far_enemies()

	if alive_count() >= max_alive:
		_timer = minf(_timer + delta, interval)
	else:
		_timer += delta
		while _timer >= interval and alive_count() < max_alive:
			_timer -= interval
			var to_spawn := mini(burst, max_alive - alive_count())
			for _i in range(to_spawn):
				spawn_one_for_level(current_level)


func spawn_initial_wave(count: int = 5) -> void:
	if catalog == null or enemy_catalog == null or player == null:
		return
	for i in range(count):
		var e := spawn_one_for_level(current_level, "", 0)
		if e != null:
			var ang := (float(i) / float(maxi(1, count))) * TAU + _rng.randf_range(-0.35, 0.35)
			e.global_position = player.global_position + Vector2.from_angle(ang) * _rng.randf_range(340.0, 480.0)


func _relocate_far_enemies() -> void:
	if player == null or not is_instance_valid(player):
		return
	const MAX_DIST_SQ := 1500.0 * 1500.0
	var ppos: Vector2 = player.global_position
	var move_dir := Vector2.ZERO
	if player is CharacterBody2D:
		var v := (player as CharacterBody2D).velocity
		if v.length_squared() > 25.0:
			move_dir = v.normalized()
	_prune()
	const BOSS_LEASH_SQ := 1400.0 * 1400.0
	for e in _alive:
		if bool(e.get_meta("is_boss_event", false)) or e.enemy_id == "boss_day7_archdemon":
			# R3-1: Boss 防走丢保护（距玩家 >1400px 拉回 650px 圈内）
			if e.global_position.distance_squared_to(ppos) > BOSS_LEASH_SQ:
				var b_ang := move_dir.angle() if move_dir.length_squared() > 0.1 else _rng.randf() * TAU
				e.global_position = ppos + Vector2.from_angle(b_ang) * _rng.randf_range(540.0, 650.0)
			continue
		if e.global_position.distance_squared_to(ppos) > MAX_DIST_SQ:
			var base_ang := move_dir.angle() if move_dir.length_squared() > 0.1 else _rng.randf() * TAU
			var ang := base_ang + _rng.randf_range(-0.95, 0.95)
			e.global_position = ppos + Vector2.from_angle(ang) * _rng.randf_range(480.0, 620.0)


func eligible_roster_for_level(level: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if catalog == null:
		return out
	for row in catalog.enemy_roster:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if bool(row.get("is_boss_event", false)):
			continue
		if int(row.get("min_level", 1)) <= level:
			out.append(row)
	return out


func spawn_one_for_level(level: int, forced_id: String = "", force_elite: int = -1) -> Enemy:
	if catalog == null or enemy_catalog == null or enemy_container == null or player == null:
		return null
	var roster_row: Dictionary = {}
	if not forced_id.is_empty():
		roster_row = catalog.enemy_roster_by_id.get(forced_id, {})
	else:
		var eligible := eligible_roster_for_level(level)
		if eligible.is_empty():
			return null
		roster_row = _pick_weighted_roster(eligible)
	if roster_row.is_empty():
		return null

	var eid := str(roster_row.get("id", ""))
	var base_def := enemy_catalog.get_enemy(eid)
	if base_def.is_empty():
		return null

	var def := base_def.duplicate(true)
	var hp_mult := catalog.enemy_hp_mult()
	var hp_scale := float(roster_row.get("hp_scale_per_level", 0.1))
	var scaled_hp := float(roster_row.get("base_hp", def.get("max_hp", 10.0))) * hp_mult * (1.0 + hp_scale * float(maxi(0, level - 1)))
	var dmg_scale := 1.0 + catalog.contact_damage_scale_per_level() * float(maxi(0, level - 1))
	var scaled_dmg := float(roster_row.get("contact_damage", def.get("contact_damage", 6.0))) * dmg_scale
	var xp_val := maxi(1, int(roster_row.get("xp_value", 1)))

	var never_elite: Array = catalog.elite_cfg.get("never_elite", ["boss_day7_archdemon"])
	var can_be_elite := not never_elite.has(eid) and not bool(roster_row.get("is_boss_event", false))
	var is_elite := false
	if can_be_elite:
		if force_elite == 1:
			is_elite = true
		elif force_elite == 0:
			is_elite = false
		else:
			is_elite = _rng.randf() < catalog.elite_chance_for_level(level)

	if is_elite:
		scaled_hp *= float(catalog.elite_cfg.get("elite_hp_mult", 3.2))
		scaled_dmg *= float(catalog.elite_cfg.get("elite_contact_damage_mult", 1.5))
		def["radius"] = float(def.get("radius", 18.0)) * float(catalog.elite_cfg.get("elite_scale", 1.38))
		def["move_speed"] = float(def.get("move_speed", 80.0)) * float(catalog.elite_cfg.get("elite_speed_mult", 1.12))
		def["tier"] = "elite"
		xp_val = int(round(float(xp_val) * float(catalog.elite_cfg.get("elite_xp_mult", 4.0))))

	def["max_hp"] = maxf(1.0, round(scaled_hp))
	def["contact_damage"] = maxf(1.0, scaled_dmg)

	# 无限火力无营地/吧台：修正果鼠逃离原点与偷酒怪直奔原点占位的问题，统一主动追击玩家
	var beh_raw: Variant = def.get("behavior", {})
	if typeof(beh_raw) == TYPE_DICTIONARY:
		var beh: Dictionary = (beh_raw as Dictionary).duplicate(true)
		var btype := str(beh.get("type", ""))
		if btype == "flee_away_from_bar" or btype == "steal_wine" or btype == "zigzag_hop_steal":
			beh["type"] = "wander_chase"
			beh["aggro_radius"] = 9999.0
		if btype == "boss_archdemon" or eid == "boss_day7_archdemon":
			beh["infinite_firepower_chase_player"] = true
		if str(beh.get("target_priority", "")) == "bar_wine":
			beh["target_priority"] = "player"
		def["behavior"] = beh

	var angle := _rng.randf() * TAU
	var pos := player.global_position + Vector2.from_angle(angle) * _rng.randf_range(480.0, 620.0)
	var enemy := Enemy.new()
	enemy.setup_from_catalog(def, player, pos, null, Vector2.ZERO, effect_container)
	enemy.set_meta("xp_value", xp_val)
	enemy.set_meta("is_elite", is_elite)
	enemy.set_meta("is_boss_event", bool(roster_row.get("is_boss_event", false)))
	enemy.set_meta("strength_tier", int(roster_row.get("strength_tier", 1)))
	if is_elite:
		var aura_hex := str(catalog.elite_cfg.get("elite_aura_hex", "#FFD24A"))
		enemy.set_meta("elite_aura_hex", aura_hex)
		enemy.show_nameplate = true
		var halo := _EliteHalo.new()
		halo.setup(enemy.radius, Color.html(aura_hex))
		enemy.add_child(halo)
	elif bool(roster_row.get("is_boss_event", false)):
		enemy.show_nameplate = true

	enemy.died.connect(_on_enemy_died)
	if enemy.has_signal("escaped"):
		enemy.escaped.connect(_on_enemy_died)
	if enemy.has_signal("summon_requested"):
		enemy.summon_requested.connect(_on_boss_summon_requested)
	_alive.append(enemy)
	enemy_container.add_child(enemy)
	enemy_spawned.emit(enemy)
	return enemy


func _check_boss_events() -> void:
	if catalog == null or not enabled:
		return
	for ev in catalog.boss_events:
		if typeof(ev) != TYPE_DICTIONARY:
			continue
		var first_lv := int(ev.get("level", 18))
		var repeat := maxi(1, int(ev.get("repeat_every_levels", 8)))
		var eid := str(ev.get("enemy_id", "boss_day7_archdemon"))
		var max_conc := maxi(1, int(ev.get("max_concurrent", 1)))
		if current_level < first_lv:
			continue
		if (current_level - first_lv) % repeat != 0:
			continue
		var key := "%s:%d" % [eid, current_level]
		if _triggered_boss_levels.has(key):
			continue
		if _count_alive_by_id(eid) >= max_conc:
			continue
		_triggered_boss_levels[key] = true
		var boss := spawn_one_for_level(current_level, eid, 0)
		if boss != null:
			boss_spawned.emit(boss)


func _count_alive_by_id(eid: String) -> int:
	_prune()
	var n := 0
	for e in _alive:
		if e.enemy_id == eid:
			n += 1
	return n


func _pick_weighted_roster(eligible: Array[Dictionary]) -> Dictionary:
	var total := 0.0
	for row in eligible:
		total += maxf(1.0, float(row.get("base_weight", 10.0)))
	var roll := _rng.randf() * total
	var acc := 0.0
	for row in eligible:
		acc += maxf(1.0, float(row.get("base_weight", 10.0)))
		if roll <= acc:
			return row
	return eligible[eligible.size() - 1]


func _view_rect() -> Rect2:
	var vp := get_viewport()
	var size := vp.get_visible_rect().size if vp != null else Vector2(1080, 1920)
	var center := player.global_position
	if camera != null and is_instance_valid(camera):
		center = camera.get_screen_center_position()
	return Rect2(center - size * 0.5, size)


func _on_boss_summon_requested(boss: Enemy, summon_id: String, count: int) -> void:
	if boss == null or not is_instance_valid(boss) or catalog == null:
		return
	_prune()
	var dens := catalog.density_for_level(current_level)
	var cap := maxi(1, int(dens.get("max_alive", 10))) + 4
	var sid := summon_id if catalog.enemy_roster_by_id.has(summon_id) else ""
	for i in range(maxi(1, count)):
		if _alive.size() >= cap:
			break
		var m := spawn_one_for_level(current_level, sid, 0)
		if m != null:
			var ang := TAU * float(i) / float(maxi(1, count)) + _rng.randf_range(-0.3, 0.3)
			m.global_position = boss.global_position + Vector2.from_angle(ang) * _rng.randf_range(70.0, 125.0)


func _on_enemy_died(enemy: Enemy) -> void:
	_alive.erase(enemy)


func _prune() -> void:
	var kept: Array[Enemy] = []
	for e in _alive:
		if e != null and is_instance_valid(e) and e.is_alive():
			kept.append(e)
	_alive = kept


class _EliteHalo extends Node2D:
	var halo_radius: float = 24.0
	var halo_color: Color = Color.html("#FFD24A")
	var _t: float = 0.0

	func setup(r: float, c: Color) -> void:
		halo_radius = r * 1.28
		halo_color = c
		z_index = -1

	func _process(delta: float) -> void:
		_t += delta * 4.0
		queue_redraw()

	func _draw() -> void:
		var pulse := 1.0 + 0.08 * sin(_t)
		var fill := halo_color
		fill.a = 0.22
		draw_circle(Vector2.ZERO, halo_radius * pulse, fill)
		draw_arc(Vector2.ZERO, halo_radius * pulse, 0.0, TAU, 28, halo_color, 3.0, false)
