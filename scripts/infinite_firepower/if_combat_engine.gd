extends Node2D
class_name InfiniteFirepowerCombatEngine

## 无限火力 95 卡 ECS 战斗执行引擎：
## - 对接 InfiniteFirepowerShakerRuntime（10 槽随机抽杯 + v3.5 Deck/Hand/Discard/TriggerShotState）
## - 全部 8 载体 / 8 宿主 / 14 钩子 / 14 力场运动寿命 / 8 几何 / 15 伤害与终结 / 10 元素与反应 / 18 黑科技指针
## - 真实生成 Bullet 节点并挂 liquid_fx 元数据，与 Cylinder 的 BulletLiquidField 水滴渲染无缝融合
## - 严格执行 9 项安全阀（max_active_entities=180 等）

signal cup_cast_completed(cast_result: Dictionary)
signal ingredient_tossed(slot_idx: int, item_id: String)
signal cup_shaken(compiled_product: Dictionary, cocktail_name: String, cup_index: int)
signal shot_fired(slot_indices: Array)
signal hook_triggered(hook_kind: String, payload_slots: Array)
signal bullet_effect_hit(world_pos: Vector2, fx_flags: int, enemy: Node)

var catalog: InfiniteFirepowerCatalog
var runtime: InfiniteFirepowerShakerRuntime
var player: Player
var bullet_container: Node
var enemies_provider: Callable = Callable()
var enabled: bool = false

## 安全阀（从 config.guardrails 载入）
var max_active_entities: int = 180
var max_damage_mult: float = 999.0
var max_broadcast_stat_targets: int = 180
var max_broadcast_spawn_targets: int = 32
var max_recursion_depth: int = 3
var max_events_per_sec: int = 80
var max_attached_components_per_host: int = 8
var max_hooks_per_host: int = 6
var max_spawns_per_cast: int = 48

var _rng := RandomNumberGenerator.new()
var _cast_timer: float = 0.0
var _sim_time: float = 0.0
var _events_this_sec: int = 0
var _event_sec_bucket: int = 0
var _spawns_this_cast: int = 0
var _last_cast_result: Dictionary = {}
var _active_cup_liquid_fx: Dictionary = {}

## 活跃投射物/实体状态：Array[Dictionary]
## {kind, node(Bullet or null), pos, vel, radius, base_radius, damage, damage_mult, lifetime, age,
##  carrier_id, elements, components, hooks, pierce_left, bounces_left, traveled, next_dist_mark,
##  midpoint_fired, frozen_timer, orbit_angle, orbit_radius, liquid_fx, alive, hit_ids, depth,
##  source_slots, color, scale, is_larpa_copy, boomerang_reversed, wave_phase, blink_timer,
##  pulse_timer, timer_fired, spiral_timer, spawner_timer, grind_timer, trail_timer, bomb_timer,
##  bomb_exploded, proximity_fired, clone_fire_timer}
var _entities: Array[Dictionary] = []

## 定时调度队列（hook_echo / meta_loop_2x / fin_meteor_storm 等）
var _scheduled: Array[Dictionary] = []

## 敌方元素与附着状态：enemy_instance_id -> {elements: Dictionary, components: Array, hooks: Array, stun_timer: float, armor_shred: float, fragile_mult: float, heavy_timer: float}
var _enemy_states: Dictionary = {}
var _enemy_popup_frame: Dictionary = {}
var liquid_field: BulletLiquidField = null
var _enemy_grid: Dictionary = {}
var _enemy_grid_used_keys: Array[int] = []
var _lod_quality_rev: int = -1
var _lod1_bullets: int = VFX_LOD_MED_BULLETS
var _lod2_bullets: int = VFX_LOD_HIGH_BULLETS ## Vector2i -> Array[Enemy] (128px spatial hash for #15)
const GRID_CELL_SIZE := 128.0
var _last_cast_hit_or_killed: bool = false
var _this_cast_hit_or_killed: bool = false
var _reflect_shield_timer: float = 0.0
var _reflect_shield_pulse: float = 0.0
var _splash_budget_frame: int = 0
var _events_this_frame: int = 0
var _aoe_calls_this_frame: int = 0
var _chain_calls_this_frame: int = 0
var _spawns_this_frame: int = 0
var _force_scans_this_frame: int = 0
var _enemy_comp_ticks_this_frame: int = 0
var _relay_depth: int = 0
var _hook_ui_emits_this_frame: int = 0
const MAX_HOOK_UI_EMITS_PER_FRAME := 2
var _query_pool: Array = [[], [], [], [], [], []]
var _query_pool_idx: int = 0
const MAX_EVENTS_PER_FRAME := 10
const MAX_AOE_CALLS_PER_FRAME := 4
const MAX_CHAIN_CALLS_PER_FRAME := 2
const MAX_SPAWNS_PER_FRAME := 12
const MAX_FORCE_SCANS_PER_FRAME := 6
const MAX_ENEMY_COMP_TICKS_PER_FRAME := 8
const PLAYER_TARGET_RANGE: float = 380.0
const SOFT_BULLET_CAP_BY_QUALITY := {
	"high": 72,
	"standard": 56,
	"smooth": 40,
}
const FX_CAP_BY_QUALITY := {
	"high": 16,
	"standard": 10,
	"smooth": 6,
}
const MERGE_SIZE_BOOST_STEP := 0.03
const MERGE_SIZE_BOOST_MAX := 0.15
const MAX_TETHERS_PER_BULLET := 2
const MAX_TETHERS_PER_FRAME := 32
const MAX_CONTAGION_DEPTH := 2
const MAX_CONTAGION_PER_BULLET_PER_FRAME := 1
const HOOK_PULSE_MIN_INTERVAL := 0.12
const BULLET_NODE_POOL_MAX := 96
const SCREEN_CULL_MARGIN_PX := 80.0

var _bullet_node_pool: Array[Bullet] = []
var _multi_vfx_cache: Dictionary = {}
var _frame_counter: int = 0
var _finisher_fx_frame: Dictionary = {}
var culled_fx_count: int = 0

var _tethers_this_frame: int = 0
var tethers_last_frame: int = 0
var merged_overflow_count: int = 0
var merged_overflow_damage: float = 0.0

## 轻量 2D 视觉特效（射线、冲击波、链雷、地面法阵等）：{kind, pos, pos2, radius, color, life, age, width}
const VFX_DEDUP_WINDOW: float = 0.06
const VFX_DEDUP_MIN_DIST: float = 44.0
const VFX_LOD_MED_BULLETS: int = 40
const VFX_LOD_HIGH_BULLETS: int = 80

var _fx_list: Array[Dictionary] = []
var _vfx_lod_level: int = 0
var _vfx_high_lod_sample_counter: int = 0
var _last_bomb_shake_time: float = -999.0
var bomb_shake_count: int = 0
const BOMB_SHAKE_COOLDOWN := 0.12
var vfx_dedup_merged_count: int = 0


func setup(
	p_catalog: InfiniteFirepowerCatalog,
	p_runtime: InfiniteFirepowerShakerRuntime,
	p_player: Player,
	p_bullet_container: Node,
	p_enemies_provider: Callable,
	seed_value: int = -1
) -> void:
	catalog = p_catalog
	runtime = p_runtime
	if runtime != null:
		if not runtime.ingredient_tossed.is_connected(_relay_ingredient_tossed):
			runtime.ingredient_tossed.connect(_relay_ingredient_tossed)
		if not runtime.cup_shaken.is_connected(_relay_cup_shaken):
			runtime.cup_shaken.connect(_relay_cup_shaken)
	player = p_player
	bullet_container = p_bullet_container
	enemies_provider = p_enemies_provider
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	var g := catalog.guardrails_cfg
	max_active_entities = int(g.get("max_active_entities", 180))
	max_damage_mult = float(g.get("max_damage_mult", 999.0))
	max_broadcast_stat_targets = int(g.get("max_broadcast_stat_targets", 180))
	max_broadcast_spawn_targets = int(g.get("max_broadcast_spawn_targets", 32))
	max_recursion_depth = mini(2, int(g.get("max_recursion_depth", 2)))
	max_events_per_sec = int(g.get("max_events_per_sec", 80))
	max_attached_components_per_host = int(g.get("max_attached_components_per_host", 8))
	max_hooks_per_host = int(g.get("max_hooks_per_host", 6))
	max_spawns_per_cast = int(g.get("max_spawns_per_cast", 48))
	_cast_timer = 0.05
	_sim_time = 0.0
	_entities.clear()
	_scheduled.clear()
	_enemy_states.clear()
	_enemy_popup_frame.clear()
	_fx_list.clear()
	z_index = 9


func _relay_ingredient_tossed(slot_idx: int, item_id: String) -> void:
	ingredient_tossed.emit(slot_idx, item_id)


func _relay_cup_shaken(compiled_product: Dictionary, cocktail_name: String, cup_index: int) -> void:
	cup_shaken.emit(compiled_product, cocktail_name, cup_index)


func cast_now(allow_empty_fire: bool = true) -> void:
	if runtime != null and runtime.is_presenting_cup():
		runtime.finish_cup_presentation()
	_perform_shaker_cast(_get_alive_enemies(), allow_empty_fire)


func last_cast_result() -> Dictionary:
	return _last_cast_result


func get_cup_liquid_fx() -> Dictionary:
	if not _active_cup_liquid_fx.is_empty():
		return _active_cup_liquid_fx
	if runtime != null and not runtime.current_product.is_empty():
		return runtime.current_product.get("cup_liquid_fx", {})
	return {}


func _sync_liquid_field_cup_fx(cup_fx: Dictionary) -> void:
	_active_cup_liquid_fx = cup_fx
	if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("set_cup_liquid_fx"):
		liquid_field.set_cup_liquid_fx(cup_fx)


func active_entity_count() -> int:
	return _entities.size()


## 沙盘编辑杯后同步杯液体特效。
func sandbox_refresh_cup_fx() -> void:
	if runtime != null:
		_sync_liquid_field_cup_fx(runtime.current_product.get("cup_liquid_fx", {}))


func clear_all() -> void:
	for ent in _entities:
		_free_entity_node(ent)
	_entities.clear()
	_scheduled.clear()
	_enemy_states.clear()
	_fx_list.clear()
	_finisher_fx_frame.clear()
	_tethers_this_frame = 0
	tethers_last_frame = 0
	merged_overflow_count = 0
	merged_overflow_damage = 0.0
	culled_fx_count = 0
	if liquid_field != null and is_instance_valid(liquid_field):
		var pst: Variant = liquid_field.get("_pstage")
		if pst != null and is_instance_valid(pst) and pst.has_method("clear_shockwaves_3d"):
			pst.call("clear_shockwaves_3d")
	queue_redraw()


func get_active_fx() -> Array[Dictionary]:
	return _fx_list


func _rebuild_enemy_grid(enemies: Array) -> void:
	for k in _enemy_grid_used_keys:
		(_enemy_grid[k] as Array).clear()
	_enemy_grid_used_keys.clear()
	var inv_cell := 1.0 / GRID_CELL_SIZE
	for e in enemies:
		if not is_instance_valid(e) or not (e as Enemy).is_alive():
			continue
		var ep: Vector2 = (e as Enemy).global_position
		var cx := int(floor(ep.x * inv_cell))
		var cy := int(floor(ep.y * inv_cell))
		var key: int = (cx << 20) | (cy & 0xFFFFF)
		var bucket: Array
		if _enemy_grid.has(key):
			bucket = _enemy_grid[key] as Array
			if bucket.is_empty():
				_enemy_grid_used_keys.append(key)
		else:
			bucket = []
			_enemy_grid[key] = bucket
			_enemy_grid_used_keys.append(key)
		bucket.append(e)


func _query_enemies_in_radius(center: Vector2, radius: float, fallback_enemies: Array) -> Array:
	if _enemy_grid_used_keys.is_empty():
		return fallback_enemies
	var inv_cell := 1.0 / GRID_CELL_SIZE
	var r_pad := radius + 48.0
	var min_x := int(floor((center.x - r_pad) * inv_cell))
	var max_x := int(floor((center.x + r_pad) * inv_cell))
	var min_y := int(floor((center.y - r_pad) * inv_cell))
	var max_y := int(floor((center.y + r_pad) * inv_cell))
	var out: Array = _query_pool[_query_pool_idx]
	_query_pool_idx = (_query_pool_idx + 1) % _query_pool.size()
	out.clear()
	for cx in range(min_x, max_x + 1):
		var x_shift: int = cx << 20
		for cy in range(min_y, max_y + 1):
			var key: int = x_shift | (cy & 0xFFFFF)
			var bucket: Variant = _enemy_grid.get(key, null)
			if bucket != null and not (bucket as Array).is_empty():
				out.append_array(bucket as Array)
	return out


func _physics_process(delta: float) -> void:
	if not enabled or catalog == null or runtime == null:
		return
	if player == null or not is_instance_valid(player) or not player.is_alive():
		return

	_sim_time += delta
	_frame_counter += 1
	_finisher_fx_frame.clear()
	_splash_budget_frame = 0
	_events_this_frame = 0
	_aoe_calls_this_frame = 0
	_chain_calls_this_frame = 0
	_spawns_this_frame = 0
	tethers_last_frame = _tethers_this_frame
	_tethers_this_frame = 0
	_force_scans_this_frame = 0
	_enemy_comp_ticks_this_frame = 0
	_query_pool_idx = 0
	_hook_ui_emits_this_frame = 0
	var bucket := int(floor(_sim_time))
	if bucket != _event_sec_bucket:
		_event_sec_bucket = bucket
		_events_this_sec = 0

	var enemies := _get_alive_enemies()
	_rebuild_enemy_grid(enemies)
	if _reflect_shield_timer > 0.0:
		_reflect_shield_timer = maxf(0.0, _reflect_shield_timer - delta)
		_reflect_shield_pulse -= delta
		if _reflect_shield_pulse <= 0.0:
			_reflect_shield_pulse = 0.42
			var near_shield := _query_enemies_in_radius(player.global_position, 130.0, enemies)
			if not near_shield.is_empty():
				_trigger_aoe_damage(player.global_position, 130.0, 26.0, 260.0, Color.html("#73D7FF"), {}, enemies)

	# 1. 推进整杯计时（6.0s 到期自动重摇新一杯）+ 自动射击计时器
	if runtime.tick_cup(delta):
		_sync_liquid_field_cup_fx(runtime.current_product.get("cup_liquid_fx", {}))
		cup_cast_completed.emit({
			"fired": false,
			"cup_swapped": true,
			"product": runtime.current_product,
			"shots_remaining": runtime.cup_shots_remaining(),
			"shots_max": runtime.cup_shots_max,
			"cup_time_remaining": runtime.cup_time_remaining(),
		})
	if not runtime.is_presenting_cup():
		_cast_timer -= delta
		if _cast_timer <= 0.0:
			_perform_shaker_cast(enemies)

	# 2. 执行延迟调度任务
	_step_scheduled(enemies)

	# 3. 更新所有活跃实体（运动、力场、命中、钩子）
	_step_entities(delta, enemies)

	# 4. 更新敌人状态与附着组件
	_step_enemy_states(delta, enemies)

	# 5. 更新轻量特效
	_step_fx(delta)


func _perform_shaker_cast(enemies: Array, allow_empty_fire: bool = false) -> void:
	_last_cast_hit_or_killed = _this_cast_hit_or_killed
	_this_cast_hit_or_killed = false
	var nearest := _find_nearest_enemy(player.global_position, enemies, PLAYER_TARGET_RANGE)
	if nearest == null and not allow_empty_fire:
		_cast_timer = 0.08
		return
	var aim_dir := Vector2.RIGHT
	if nearest != null:
		var d := nearest.global_position - player.global_position
		if d.length_squared() > 1.0:
			aim_dir = d.normalized()
	elif player.move_intent.length_squared() > 0.01:
		aim_dir = player.move_intent.normalized()

	var res := runtime.consume_cup_shot()
	_last_cast_result = res
	_cast_timer = float(res.get("wait_time", 0.45))
	_spawns_this_cast = 0

	if bool(res.get("fired", false)):
		var product: Dictionary = res.get("product", runtime.current_product)
		var fired_slots: Array = runtime.primary_slot_indices(product)
		runtime.shot_fired.emit(fired_slots)
		shot_fired.emit(fired_slots)
		_sync_liquid_field_cup_fx(product.get("cup_liquid_fx", {}))
		fire_product(product, player.global_position, aim_dir.angle(), enemies)

	if bool(res.get("cup_finished", false)) and runtime.cup_locked:
		runtime.cup_shots_fired = 0
		runtime.cup_elapsed = 0.0
	elif bool(res.get("cup_finished", false)) and runtime.reshuffle_after_cast:
		runtime.draw_new_cup()
		_sync_liquid_field_cup_fx(runtime.current_product.get("cup_liquid_fx", {}))
		res["cup_swapped"] = true
		res["next_product"] = runtime.current_product

	if bool(res.get("fired", false)):
		cup_cast_completed.emit(res)


## 发射一份编译好的 CocktailProduct：每一枪同时打出全部 segments（各自携带本段修饰与钩子）。
func fire_product(product: Dictionary, origin: Vector2, aim_angle: float, enemies: Array) -> Array[Dictionary]:
	if product.is_empty():
		return []
	_sync_liquid_field_cup_fx(product.get("cup_liquid_fx", {}))
	var segments: Array = product.get("segments", [])
	var raw_slots: Array = product.get("raw_slots", [])
	var spawned_all: Array[Dictionary] = []
	var seg_n := segments.size()
	var pmult := clampf(float(product.get("prefix_power_mult", 1.0)), 1.0, max_damage_mult)
	var mirror_180 := bool(product.get("mirror_180", false))
	var fire_angles: Array[float] = [aim_angle]
	if mirror_180:
		fire_angles.append(aim_angle + PI)
	for base_ang in fire_angles:
		for si in range(seg_n):
			var seg: Dictionary = segments[si]
			var seg_cards: Array = seg.get("cards", [])
			if seg_cards.is_empty():
				continue
			var angle_off := 0.0
			if seg_n > 1:
				angle_off = (float(si) - float(seg_n - 1) * 0.5) * 0.06
			var seg_ents := fire_combo(seg_cards, origin, base_ang + angle_off, 0, raw_slots, enemies)
			if pmult > 1.001:
				for e in seg_ents:
					e["damage_mult"] = minf(max_damage_mult, float(e.get("damage_mult", 1.0)) * pmult)
			spawned_all.append_array(seg_ents)
	return spawned_all


func fire_combo(
	card_ids: Array,
	origin: Vector2,
	aim_angle: float,
	depth: int,
	source_slots: Array,
	enemies: Array
) -> Array[Dictionary]:
	if depth > max_recursion_depth or card_ids.is_empty():
		return []

	var slot_pool: Array = source_slots if not source_slots.is_empty() else card_ids
	var mod_cats := ["force_kinematics", "geometry_expansion", "damage_field", "element_status"]

	# 预处理元控制卡（指针、条件、随机骰子、复制、倒序、循环）
	var expanded: Array[String] = []
	var reverse_mirror := false
	var loop_2x := false
	var divide_pending := 1
	var i := 0
	while i < card_ids.size():
		var cid := str(card_ids[i])
		if not catalog.has_item(cid):
			i += 1
			continue
		if cid == "res_fast_shake" or cid == "ptr_refresh":
			i += 1
			continue
		if cid == "cond_near_enemy":
			var rng_px := float(catalog.get_item(cid).get("params", {}).get("range", 160.0))
			var has_near := _find_nearest_enemy(origin, enemies, rng_px) != null
			i += 2 if not has_near else 1
			continue
		if cid == "cond_low_hp_boost":
			var ratio := float(catalog.get_item(cid).get("params", {}).get("hp_ratio", 0.5))
			var low := player != null and player.hp < player.max_hp * ratio
			if low:
				expanded.append("geo_overload")
			i += 1
			continue
		if cid == "ptr_divide_3":
			divide_pending = mini(9, divide_pending * 3)
			i += 1
			continue
		if cid == "ptr_alpha":
			if not slot_pool.is_empty() and str(slot_pool[0]) != "ptr_alpha":
				for _k in range(divide_pending):
					expanded.append(str(slot_pool[0]))
			divide_pending = 1
			i += 1
			continue
		if cid == "ptr_gamma":
			if not slot_pool.is_empty() and str(slot_pool[slot_pool.size() - 1]) != "ptr_gamma":
				for _k in range(divide_pending):
					expanded.append(str(slot_pool[slot_pool.size() - 1]))
			divide_pending = 1
			i += 1
			continue
		if cid == "ptr_mu":
			var mods: Array[String] = []
			for s in slot_pool:
				var sc := str(s)
				if catalog.has_item(sc) and mod_cats.has(catalog.item_category(sc)):
					mods.append(sc)
					if mods.size() >= 12:
						break
			for _k in range(divide_pending):
				expanded.append_array(mods)
			divide_pending = 1
			i += 1
			continue
		if cid == "ptr_phi":
			var cars: Array[String] = []
			for s in slot_pool:
				var sc := str(s)
				if catalog.has_item(sc) and catalog.item_category(sc) == "carrier":
					cars.append(sc)
					if cars.size() >= 8:
						break
			for _k in range(divide_pending):
				expanded.append_array(cars)
			divide_pending = 1
			i += 1
			continue
		if cid == "ptr_omega":
			if depth < max_recursion_depth:
				var cnt := 0
				for s in slot_pool:
					var sc := str(s)
					if catalog.has_item(sc) and sc != "ptr_omega" and sc != "ptr_refresh":
						expanded.append(sc)
						cnt += 1
						if cnt >= 16:
							break
			divide_pending = 1
			i += 1
			continue
		if cid == "meta_chaos_dice":
			var inject_n := _rng.randi_range(1, 2)
			for _k in range(inject_n):
				var pick := catalog.item_order[_rng.randi_range(0, catalog.item_order.size() - 1)]
				if pick != "meta_chaos_dice" and pick != "ptr_omega" and pick != "ptr_refresh":
					expanded.append(pick)
			divide_pending = 1
			i += 1
			continue
		if cid == "meta_copy_prev":
			if not expanded.is_empty():
				var prev := expanded[expanded.size() - 1]
				for _k in range(divide_pending):
					expanded.append(prev)
			divide_pending = 1
			i += 1
			continue
		if cid == "meta_reverse":
			reverse_mirror = true
			divide_pending = 1
			i += 1
			continue
		if cid == "meta_loop_2x":
			loop_2x = true
			divide_pending = 1
			i += 1
			continue
		for _k in range(divide_pending):
			expanded.append(cid)
		divide_pending = 1
		i += 1

	if reverse_mirror:
		expanded.reverse()

	if loop_2x and depth < max_recursion_depth and _scheduled.size() < 64:
		_scheduled.append({
			"time": _sim_time + 0.14,
			"kind": "fire_combo",
			"cards": expanded.duplicate(),
			"origin": origin,
			"angle": aim_angle,
			"depth": depth + 1,
			"source_slots": slot_pool.duplicate(),
		})

	# 解析载体、阵列几何、直接修饰、直接宿主、钩子绑定
	var carriers: Array[String] = []
	var array_patterns: Array[String] = []
	var immediate_cards: Array[String] = []
	var immediate_host: String = ""
	var immediate_random_host := false
	var hook_bindings: Array[Dictionary] = []

	var idx := 0
	while idx < expanded.size():
		var cid := expanded[idx]
		var cat := catalog.item_category(cid)
		if cat == "carrier":
			carriers.append(cid)
			idx += 1
		elif cid == "geo_fan" or cid == "geo_ring" or cid == "geo_cross8":
			array_patterns.append(cid)
			idx += 1
		elif cat == "hook":
			# R3-2: 依次解析链路上所有钩子卡（含 hook_relay）并一并绑定到同一宿主，不把后续钩子丢进 payload 跳过
			var pending_hooks: Array[Dictionary] = []
			var scan := idx
			while scan < expanded.size():
				var hcid := expanded[scan]
				if catalog.item_category(hcid) != "hook":
					scan += 1
					continue
				var hcard := catalog.get_item(hcid)
				var event := str(hcard.get("params", {}).get("event", "on_hit"))
				var sub_host := ""
				var seg_payload: Array[String] = []
				var nxt := scan + 1
				if nxt < expanded.size() and catalog.item_category(expanded[nxt]) == "host":
					sub_host = expanded[nxt]
					nxt += 1
				while nxt < expanded.size() and catalog.item_category(expanded[nxt]) != "hook":
					seg_payload.append(expanded[nxt])
					nxt += 1
				pending_hooks.append({
					"hook_id": hcid,
					"event": event,
					"host_selector": sub_host,
					"payload": seg_payload,
					"depth": depth,
				})
				scan = nxt
			# 相邻钩子（如 hook_spawn + hook_relay + dmg_shockwave）共享后继有效负载
			var shared_tail: Array[String] = []
			for ph_i in range(pending_hooks.size() - 1, -1, -1):
				var p_arr: Array = pending_hooks[ph_i]["payload"]
				if not p_arr.is_empty():
					shared_tail = p_arr.duplicate()
				elif not shared_tail.is_empty():
					pending_hooks[ph_i]["payload"] = shared_tail.duplicate()
			for ph in pending_hooks:
				hook_bindings.append(ph)
			break
		elif cat == "host":
			immediate_host = cid
			idx += 1
		elif cid == "meta_random_host":
			immediate_random_host = true
			idx += 1
		else:
			immediate_cards.append(cid)
			idx += 1

	if carriers.is_empty():
		carriers.append("car_linear")

	# 计算阵列发射角度
	var angles: Array[float] = [aim_angle]
	for pat in array_patterns:
		var p: Dictionary = catalog.get_item(pat).get("params", {})
		var cnt := maxi(1, int(p.get("count", 3)))
		var spread := deg_to_rad(float(p.get("spread_deg", 60.0)))
		var next_angles: Array[float] = []
		for base_a in angles:
			if spread >= TAU - 0.05:
				for k in range(cnt):
					next_angles.append(base_a + TAU * float(k) / float(cnt))
			else:
				var half := spread * 0.5
				for k in range(cnt):
					var t := 0.5 if cnt == 1 else float(k) / float(cnt - 1)
					next_angles.append(base_a - half + spread * t)
		angles = next_angles
		if angles.size() > max_spawns_per_cast:
			angles.resize(max_spawns_per_cast)

	var spawned: Array[Dictionary] = []
	var soft_cap := mini(max_active_entities, get_soft_bullet_cap())
	for car_idx in range(carriers.size()):
		var car_id := carriers[car_idx]
		var car_dmg := float(catalog.get_item(car_id).get("params", {}).get("base_damage", 18.0))
		for a_idx in range(angles.size()):
			var a := angles[a_idx]
			if _spawns_this_cast >= max_spawns_per_cast or _spawns_this_frame >= MAX_SPAWNS_PER_FRAME or _entities.size() >= max_active_entities or active_projectile_count() >= soft_cap:
				var rem_for_car := angles.size() - a_idx
				_merge_overflow_bullet(car_id, car_dmg * float(rem_for_car), rem_for_car)
				break
			var ent := _spawn_carrier(car_id, origin, a, depth, slot_pool, immediate_cards, enemies)
			if ent.is_empty():
				continue
			spawned.append(ent)
			# 绑定钩子（并补齐 hook_bounce 保底弹跳、hook_reaction 催化、hook_relay 独立中继）
			var has_non_relay_hook := false
			var has_relay_hook := false
			for hb in hook_bindings:
				var hooks: Array = ent["hooks"]
				if hooks.size() >= max_hooks_per_host:
					hooks.pop_front()
				hooks.append(hb.duplicate(true))
				var hcid := str(hb.get("hook_id", ""))
				if hcid == "hook_bounce":
					ent["bounces_left"] = maxi(int(ent["bounces_left"]), 2)
				elif hcid == "hook_reaction":
					ent["reaction_catalyst"] = true
				if hcid == "hook_relay":
					has_relay_hook = true
				else:
					has_non_relay_hook = true
			if has_relay_hook and not has_non_relay_hook:
				ent["standalone_relay"] = true
			# 宿主重做：host_self_proj（蓄能弹芯）与 host_bounce_target（精准折射）
			if immediate_host == "host_self_proj":
				ent["charge_core"] = true
				ent["charge_ratio"] = 0.0
				ent["charge_base_dmg_mult"] = float(ent["damage_mult"])
			elif immediate_host == "host_bounce_target":
				ent["precision_refract"] = true
				ent["bounces_left"] = maxi(int(ent["bounces_left"]), 2)
			# R2-6: meta_mutate 改为 0.35s 后延迟变异；meta_if_hit_or_kill 挂载命中/击杀时重跑该段负载
			var applied_cards: Array[String] = immediate_cards.duplicate()
			if applied_cards.has("meta_mutate") and _scheduled.size() < 64:
				_scheduled.append({"time": _sim_time + 0.35, "kind": "mutate_ent", "source": ent, "depth": depth})
			if applied_cards.has("meta_if_hit_or_kill"):
				var rerun_cards: Array[String] = []
				for rc in applied_cards:
					if rc != "meta_if_hit_or_kill" and rc != "meta_mutate":
						rerun_cards.append(rc)
				ent["if_hit_or_kill_payload"] = rerun_cards
				ent["if_hit_or_kill_done"] = false
			var targets := _resolve_hosts(immediate_host, ent, null, null, false, enemies)
			if a_idx == 0:
				_apply_cards_to_hosts(applied_cards, targets, ent, enemies, depth, 1.0, immediate_host)
			else:
				var non_burst_cards: Array[String] = []
				for ac in applied_cards:
					if not (ac in ["dmg_shockwave", "dmg_stun_quake", "dmg_pull_slam", "elem_catalyze", "fin_super_nuke", "fin_omega_beam", "fin_meteor_storm"]):
						non_burst_cards.append(ac)
				if not non_burst_cards.is_empty():
					_apply_cards_to_hosts(non_burst_cards, targets, ent, enemies, depth, 1.0, immediate_host)
			if immediate_random_host and a_idx == 0 and car_idx == 0:
				_trigger_random_airdrop(ent, applied_cards, enemies, depth)
			# 触发 on_spawn 钩子
			_fire_entity_hooks(ent, "on_spawn", null, null, enemies)
			# #6: 瞬发射线在所有钩子与元素/修饰卡挂载完毕后再统一结算伤害与命中钩子
			if bool(ent.get("pending_ray", false)):
				_resolve_ray_entity(ent, enemies)
			# R2-2: hook_echo 按卡面设定 0.65s 延迟回响，记录触发点坐标以便原弹已销毁时仍可回放
			for hb in ent.get("hooks", []):
				if str((hb as Dictionary).get("event", "")) == "on_echo" and _scheduled.size() < 64:
					_scheduled.append({"time": _sim_time + 0.65, "kind": "echo_hook", "hb": hb, "source": ent, "trigger_pos": ent["pos"]})
	return spawned


func get_soft_bullet_cap() -> int:
	var q := GameSettings.get_quality()
	return int(SOFT_BULLET_CAP_BY_QUALITY.get(q, 80))


func active_projectile_count() -> int:
	var count := 0
	for ent in _entities:
		if bool(ent.get("alive", false)) and (ent.get("node", null) != null or str(ent.get("kind", "")) == "projectile"):
			count += 1
	return count


func _merge_overflow_bullet(car_id: String, overflow_damage: float, merge_count: int = 1) -> Dictionary:
	if overflow_damage <= 0.0:
		return {}
	var target: Dictionary = {}
	# Prefer newest alive friendly projectile with same carrier_id; fallback to newest alive projectile/entity.
	for i in range(_entities.size() - 1, -1, -1):
		var ent := _entities[i]
		if not bool(ent.get("alive", false)):
			continue
		if str(ent.get("carrier_id", "")) == car_id and str(ent.get("kind", "")) == "projectile":
			target = ent
			break
		if target.is_empty() and str(ent.get("kind", "")) == "projectile":
			target = ent
	if target.is_empty():
		for i in range(_entities.size() - 1, -1, -1):
			var ent := _entities[i]
			if bool(ent.get("alive", false)):
				target = ent
				break
	if target.is_empty():
		return {}
	var dm := maxf(0.001, float(target.get("damage_mult", 1.0)))
	target["damage"] = float(target.get("damage", 0.0)) + overflow_damage / dm
	var prev_boost := float(target.get("merge_size_boost", 0.0))
	var next_boost := minf(MERGE_SIZE_BOOST_MAX, prev_boost + MERGE_SIZE_BOOST_STEP * float(maxi(1, merge_count)))
	target["merge_size_boost"] = next_boost
	var new_r := float(target.get("base_radius", target.get("radius", 14.0))) * float(target.get("scale", 1.0)) * (1.0 + next_boost)
	target["radius"] = new_r
	var bn: Variant = target.get("node", null)
	if bn != null and is_instance_valid(bn):
		var b := bn as Bullet
		if b != null:
			b.radius = new_r
			var fx_scale_val := clampf(new_r / 10.0, 0.65, 2.6)
			b.set_meta("fx_scale", fx_scale_val)
	merged_overflow_count += maxi(1, merge_count)
	merged_overflow_damage += overflow_damage
	return target


func _spawn_carrier(
	car_id: String,
	origin: Vector2,
	angle: float,
	depth: int,
	source_slots: Array,
	immediate_cards: Array[String],
	enemies: Array,
	damage_scale: float = 1.0
) -> Dictionary:
	var item := catalog.get_item(car_id)
	var p: Dictionary = item.get("params", {})
	var base_dmg := float(p.get("base_damage", 18.0)) * maxf(0.01, damage_scale)
	var soft_cap := mini(max_active_entities, get_soft_bullet_cap())
	if _entities.size() >= max_active_entities or active_projectile_count() >= soft_cap or _spawns_this_cast >= max_spawns_per_cast or _spawns_this_frame >= MAX_SPAWNS_PER_FRAME:
		_merge_overflow_bullet(car_id, base_dmg, 1)
		return {}
	_spawns_this_cast += 1
	_spawns_this_frame += 1

	var speed := float(p.get("speed", 560.0))
	var radius := float(p.get("radius", 14.0))
	var lifetime := float(p.get("lifetime", 2.0))
	var dir := Vector2.from_angle(angle)

	# 决定融合后的液滴外观（元素 > 伤害/终结 > 载体）
	var fx := _compute_merged_liquid_fx(car_id, immediate_cards)
	var tint := Color.html(str(fx.get("tint_hex", "#7FD8FF")))
	var mb_scale := float(fx.get("metaball_scale", 1.0))

	var pos := origin + dir * 24.0
	var vel := dir * speed
	var kind := "projectile"

	if car_id == "car_ray":
		# 瞬发射线：先建实体并记录端点，待 fire_combo 挂载完所有修饰/元素/钩子后再由 _resolve_ray_entity 结算
		var ray_len := float(p.get("range", 520.0))
		var end_pos := origin + dir * ray_len
		_add_fx("beam", origin, end_pos, radius * 0.7, tint, 0.22, 7.0)
		var ent := _make_entity_dict("ray", null, end_pos, Vector2.ZERO, radius, base_dmg, 0.12, car_id, fx, tint, depth, source_slots)
		ent["pending_ray"] = true
		ent["ray_origin"] = origin
		ent["ray_end"] = end_pos
		_entities.append(ent)
		return ent

	var lob_target := origin + dir * 270.0
	var lob_duration := 0.72
	var lob_peak_h := float(p.get("arc_height", 160.0))
	if car_id == "car_sky_drop":
		var target := _find_nearest_enemy(origin, enemies, 560.0)
		pos = target.global_position if target != null else origin + dir * 220.0
		vel = Vector2.ZERO
		lifetime = clampf(float(p.get("drop_delay", p.get("delay", 0.38))), 0.26, 0.55)
		_add_fx("lob_target", pos, pos, maxf(radius * 2.8, 68.0), tint, lifetime, 3.5)
	elif car_id == "car_lob":
		var best_e: Enemy = null
		var best_mid_d2 := INF
		var fallback_e: Enemy = null
		var fallback_d2 := INF
		for e in enemies:
			if not is_instance_valid(e) or not (e as Enemy).is_alive():
				continue
			var d2 := (e as Enemy).global_position.distance_squared_to(origin)
			if d2 <= 540.0 * 540.0:
				if d2 >= 180.0 * 180.0 and d2 < best_mid_d2:
					best_mid_d2 = d2
					best_e = e
				if d2 < fallback_d2:
					fallback_d2 = d2
					fallback_e = e
		var chosen := best_e if best_e != null else fallback_e
		lob_target = chosen.global_position if chosen != null else origin + dir * 270.0
		var dist_to_target := maxf(120.0, origin.distance_to(lob_target))
		lob_duration = clampf(dist_to_target / maxf(240.0, speed), 0.52, 0.92)
		lifetime = lob_duration
		vel = (lob_target - origin) / lob_duration
		_add_fx("lob_target", lob_target, lob_target, maxf(radius * 2.5, 60.0), tint, lob_duration, 3.0)
	elif car_id == "car_ground":
		kind = "ground"
		var target := _find_nearest_enemy(origin, enemies, 420.0)
		pos = target.global_position if target != null else origin + dir * 180.0
		vel = Vector2.ZERO
		radius = maxf(radius, float(p.get("radius", 64.0)))
		lifetime = float(p.get("lifetime", 3.2))
	elif car_id == "car_static":
		pos = origin + dir * 120.0
		vel = Vector2.ZERO
		lifetime = float(p.get("lifetime", 2.8))
	elif car_id == "car_satellite":
		var orb_r := float(p.get("orbit_radius", 88.0))
		pos = player.global_position + dir * orb_r
		vel = Vector2.ZERO
		lifetime = float(p.get("lifetime", 3.6))
	elif car_id == "car_clone":
		pos = origin + dir * 70.0
		vel = Vector2.ZERO
		lifetime = float(p.get("lifetime", 3.4))

	# 复用池化 Bullet 节点，避免每帧 add_child/queue_free 开销，同时保持 BulletLiquidField 渲染兼容
	var b_node: Bullet = null
	if bullet_container != null:
		b_node = _acquire_bullet_node()
		b_node.muzzle_speed_mul = 1.0
		b_node.end_speed_mul = 1.0
		b_node.landing_seconds = 0.25
		b_node.setup(pos, dir, maxf(1.0, vel.length()), 0.0, lifetime + 1.0, radius, tint, "liquid", car_id)
		# 关闭 Bullet 自身的碰撞伤害（由本 ECS 引擎统一结算伤害、元素与钩子）
		b_node.set_physics_process(false)
		b_node.monitoring = false
		b_node.monitorable = false
		var fx_cards: Array[String] = [car_id]
		for ic in immediate_cards:
			if not fx_cards.has(ic):
				fx_cards.append(ic)
		var vfx_key := "|".join(fx_cards)
		var multi_vfx: Dictionary
		if _multi_vfx_cache.has(vfx_key):
			multi_vfx = _multi_vfx_cache[vfx_key]
		else:
			multi_vfx = LiquidFxProfile.resolve_multi_vfx(fx_cards)
			if _multi_vfx_cache.size() > 256:
				_multi_vfx_cache.clear()
			_multi_vfx_cache[vfx_key] = multi_vfx
		for mk in ["fx_flags", "fx_body_mask", "fx_deco_mask", "fx_field_mask", "fx_shape_mask", "fx_colors", "fx_color_primary", "fx_color_secondary", "bomb_urgency"]:
			fx[mk] = multi_vfx[mk]
			b_node.set_meta(mk, multi_vfx[mk])
		var fx_scale_val: float = clampf((radius * mb_scale) / 10.0, 0.65, 2.6)
		fx["fx_scale"] = fx_scale_val
		b_node.set_meta("fx_scale", fx_scale_val)
		b_node.set_meta("liquid_fx", fx)
		b_node.set_meta("cup_liquid_fx", _active_cup_liquid_fx)
		b_node.set_meta("liquid_fx_cards", fx_cards)
		b_node.set_meta("card_id", car_id)
		if b_node.get_parent() == null:
			bullet_container.add_child(b_node)

	var ent := _make_entity_dict(kind, b_node, pos, vel, radius * mb_scale, base_dmg, lifetime, car_id, fx, tint, depth, source_slots)
	if car_id == "car_satellite":
		ent["orbit_angle"] = angle
		ent["orbit_radius"] = float(p.get("orbit_radius", 88.0))
	elif car_id == "car_lob":
		ent["is_lob"] = true
		ent["lob_origin"] = origin
		ent["lob_target"] = lob_target
		ent["lob_duration"] = lob_duration
		ent["lob_elapsed"] = 0.0
		ent["lob_peak_height"] = lob_peak_h
		ent["lob_height"] = 0.0
		ent["lob_progress"] = 0.0
		if b_node != null:
			b_node.set_meta("visual_y_offset", 0.0)
			b_node.set_meta("lob_height", 0.0)
			b_node.set_meta("lob_progress", 0.0)
			b_node.set_meta("lob_target", lob_target)
	elif car_id == "car_sky_drop":
		ent["sky_drop_start_h"] = 260.0
		ent["sky_drop_height"] = 260.0
		ent["sky_drop_progress"] = 0.0
		if b_node != null:
			b_node.set_meta("visual_y_offset", 260.0)
			b_node.set_meta("sky_drop_height", 260.0)
			b_node.set_meta("sky_drop_progress", 0.0)
	elif car_id == "car_clone":
		ent["clone_fire_timer"] = 0.35
	_entities.append(ent)
	return ent


func _make_entity_dict(
	kind: String,
	node: Bullet,
	pos: Vector2,
	vel: Vector2,
	radius: float,
	base_dmg: float,
	lifetime: float,
	car_id: String,
	fx: Dictionary,
	tint: Color,
	depth: int,
	source_slots: Array
) -> Dictionary:
	return {
		"kind": kind,
		"node": node,
		"pos": pos,
		"origin": pos,
		"vel": vel,
		"radius": radius,
		"base_radius": radius,
		"scale": 1.0,
		"merge_size_boost": 0.0,
		"damage": base_dmg,
		"damage_mult": 1.0,
		"lifetime": lifetime,
		"age": 0.0,
		"carrier_id": car_id,
		"liquid_fx": fx,
		"color": tint,
		"depth": depth,
		"source_slots": source_slots.duplicate(),
		"components": [],
		"_comp_set": {},
		"hooks": [],
		"elements": [],
		"pierce_left": 0,
		"bounces_left": 0,
		"traveled": 0.0,
		"next_dist_mark": 100.0,
		"midpoint_fired": false,
		"frozen_timer": 0.0,
		"orbit_angle": 0.0,
		"orbit_radius": 0.0,
		"is_lob": false,
		"lob_origin": pos,
		"lob_target": pos,
		"lob_duration": lifetime,
		"lob_elapsed": 0.0,
		"lob_peak_height": 160.0,
		"lob_height": 0.0,
		"lob_progress": 0.0,
		"sky_drop_start_h": 260.0,
		"sky_drop_height": 0.0,
		"sky_drop_progress": 0.0,
		"spiral_waves_left": 6,
		"spiral_angle": vel.angle(),
		"spiral_curve_omega": 0.0,
		"charge_core": false,
		"charge_ratio": 0.0,
		"charge_base_dmg_mult": 1.0,
		"precision_refract": false,
		"reaction_catalyst": false,
		"reaction_catalyst_toggle": 0,
		"standalone_relay": false,
		"boomerang_reversed": false,
		"wave_phase": 0.0,
		"blink_timer": 0.30,
		"pulse_timer": 0.28,
		"last_pulse_time": -999.0,
		"pulse_accum_mult": 1.0,
		"pulse_suppressed_count": 0,
		"timer_fired": false,
		"spiral_timer": 0.16,
		"spawner_timer": 0.45,
		"grind_timer": 0.12,
		"trail_timer": 0.06,
		"bomb_timer": 0.8,
		"bomb_fuse_total": 0.8,
		"bomb_exploded": false,
		"proximity_fired": false,
		"clone_fire_timer": 0.0,
		"hit_ids": {},
		"alive": true,
	}


func _compute_merged_liquid_fx(car_id: String, immediate_cards: Array[String]) -> Dictionary:
	var fx := catalog.item_liquid_fx(car_id).duplicate(true)
	if fx.is_empty():
		fx = {"tint_hex": "#7FD8FF", "surface_style": "glossy", "metaball_scale": 1.0, "splash_style": "droplet_splash"}
	var scale_mul := float(fx.get("metaball_scale", 1.0))
	var has_elem := false
	for cid in immediate_cards:
		var cfx := catalog.item_liquid_fx(cid)
		if cfx.is_empty():
			continue
		var cat := catalog.item_category(cid)
		scale_mul *= clampf(float(cfx.get("metaball_scale", 1.0)), 0.65, 2.2)
		if cat == "element_status":
			fx["tint_hex"] = str(cfx.get("tint_hex", fx["tint_hex"]))
			fx["surface_style"] = str(cfx.get("surface_style", fx["surface_style"]))
			fx["splash_style"] = str(cfx.get("splash_style", fx["splash_style"]))
			has_elem = true
		elif cid in ["fin_meteor_storm", "fin_omega_beam", "fin_super_nuke", "force_attract", "force_vortex", "kin_devour"] and not has_elem:
			fx["tint_hex"] = str(cfx.get("tint_hex", fx["tint_hex"]))
			fx["surface_style"] = str(cfx.get("surface_style", fx["surface_style"]))
			fx["splash_style"] = str(cfx.get("splash_style", fx["splash_style"]))
	fx["metaball_scale"] = clampf(scale_mul, 0.6, 2.4)
	var default_tint := not has_elem and str(fx.get("tint_hex", "")).to_lower().trim_prefix("#") == "7fd8ff"
	if not _active_cup_liquid_fx.is_empty():
		var cup_col: Color = _active_cup_liquid_fx.get("color", Color.html(str(fx.get("tint_hex", "#7FD8FF"))))
		var base_col := Color.html(str(fx.get("tint_hex", "#7FD8FF")))
		var unified := base_col.lerp(cup_col, 0.72)
		fx["tint_hex"] = "#" + unified.to_html(false)
		fx["cup_id"] = int(_active_cup_liquid_fx.get("cup_id", 0))
		fx["cup_color_hex"] = str(_active_cup_liquid_fx.get("color_hex", fx["tint_hex"]))
		fx["cup_splash_style"] = str(_active_cup_liquid_fx.get("splash_style", "cocktail"))
		default_tint = false
	if default_tint:
		var primary := IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON)
		fx["tint_hex"] = "#" + primary.to_html(false)
		fx["is_default_tint"] = true
	var all_cards: Array[String] = [car_id]
	for ic in immediate_cards:
		if not all_cards.has(ic):
			all_cards.append(ic)
	var mv := LiquidFxProfile.resolve_multi_vfx(all_cards)
	for mk in ["fx_flags", "fx_body_mask", "fx_deco_mask", "fx_field_mask", "fx_shape_mask", "fx_colors", "fx_color_primary", "fx_color_secondary", "bomb_urgency"]:
		fx[mk] = mv[mk]
	fx["fx_scale"] = float(fx.get("fx_scale", 1.0))
	return fx


func _resolve_hosts(
	selector: String,
	source: Dictionary,
	hit_enemy: Enemy,
	killed_enemy: Enemy,
	is_random: bool,
	enemies: Array
) -> Array:
	if is_random:
		var pool: Array = []
		if bool(source.get("alive", false)):
			pool.append({"type": "entity", "ref": source})
		for e in enemies:
			pool.append({"type": "enemy", "ref": e})
		if pool.is_empty():
			return []
		return [pool[_rng.randi_range(0, pool.size() - 1)]]

	var sel := selector if not selector.is_empty() else "host_self_proj"
	if sel == "host_self_proj":
		return [{"type": "entity", "ref": source}] if bool(source.get("alive", false)) else []
	if sel == "host_hit_enemy":
		if hit_enemy != null and is_instance_valid(hit_enemy) and hit_enemy.is_alive():
			return [{"type": "enemy", "ref": hit_enemy}]
		var near := _find_nearest_enemy(source["pos"], enemies, 260.0)
		return [{"type": "enemy", "ref": near}] if near != null else []
	if sel == "host_ground":
		var anchor := _make_entity_dict("ground", null, source["pos"], Vector2.ZERO, 40.0, 0.0, 3.0, "car_ground", source["liquid_fx"], source["color"], int(source["depth"]), source["source_slots"])
		if _entities.size() < max_active_entities:
			_entities.append(anchor)
			return [{"type": "entity", "ref": anchor}]
		return []
	if sel == "host_cat":
		return [{"type": "cat", "ref": player}]
	if sel == "host_all_projs":
		var out: Array = []
		for ent in _entities:
			if bool(ent["alive"]) and str(ent["kind"]) == "projectile":
				out.append({"type": "entity", "ref": ent})
				if out.size() >= max_broadcast_stat_targets:
					break
		return out
	if sel == "host_nearby_enemies":
		var near_list: Array = []
		var spos: Vector2 = source["pos"]
		for e in _query_enemies_in_radius(spos, 260.0, enemies):
			if is_instance_valid(e) and (e as Enemy).is_alive() and (e as Enemy).global_position.distance_squared_to(spos) <= 260.0 * 260.0:
				near_list.append(e)
		near_list.sort_custom(func(a: Enemy, b: Enemy) -> bool: return a.global_position.distance_squared_to(spos) < b.global_position.distance_squared_to(spos))
		var out: Array = []
		for k in range(mini(3, near_list.size())):
			out.append({"type": "enemy", "ref": near_list[k]})
		return out
	if sel == "host_corpse":
		var cpos: Vector2 = killed_enemy.global_position if (killed_enemy != null and is_instance_valid(killed_enemy)) else source["pos"]
		var anchor := _make_entity_dict("corpse", null, cpos, Vector2.ZERO, 36.0, 0.0, 3.0, "car_ground", source["liquid_fx"], source["color"], int(source["depth"]), source["source_slots"])
		if _entities.size() < max_active_entities:
			_entities.append(anchor)
			return [{"type": "entity", "ref": anchor}]
		return []
	if sel == "host_bounce_target":
		if hit_enemy != null and is_instance_valid(hit_enemy) and hit_enemy.is_alive():
			return [{"type": "enemy", "ref": hit_enemy}]
		return [{"type": "entity", "ref": source}] if bool(source.get("alive", false)) else []
	return [{"type": "entity", "ref": source}] if bool(source.get("alive", false)) else []


func _apply_cards_to_hosts(cards: Array, targets: Array, source: Dictionary, enemies: Array, depth: int, base_power_mult: float = 1.0, host_selector: String = "") -> void:
	if cards.is_empty() or targets.is_empty():
		return
	var power_mult := maxf(0.01, base_power_mult)
	for raw_cid in cards:
		var cid := str(raw_cid)
		if not catalog.has_item(cid):
			continue
		if cid == "geo_overload":
			power_mult = minf(8.0, power_mult * 2.0)
			continue
		var cat := catalog.item_category(cid)
		if cat == "carrier":
			# 钩子负载里直接带载体：在宿主位置发射子载体；host_all_projs 超 32 弹时折算增伤保 DPS
			var spawn_cap := mini(targets.size(), max_broadcast_spawn_targets if host_selector == "host_all_projs" else mini(12, max_broadcast_spawn_targets))
			var excess_mult := float(targets.size()) / float(spawn_cap) if targets.size() > spawn_cap and spawn_cap > 0 else 1.0
			var dmg_scale := minf(max_damage_mult, power_mult * excess_mult)
			for t_i in range(spawn_cap):
				var tpos := _target_pos(targets[t_i])
				var near := _find_nearest_enemy(tpos, enemies, 600.0)
				var ang := (near.global_position - tpos).angle() if near != null else _rng.randf() * TAU
				_spawn_carrier(cid, tpos, ang, depth + 1, source["source_slots"], [], enemies, dmg_scale)
			power_mult = maxf(0.01, base_power_mult)
			continue
		if cat == "hook" or cat == "host":
			continue

		var is_heavy_aoe := cid in ["dmg_shockwave", "dmg_chain_jump", "dmg_stun_quake", "dmg_pull_slam", "elem_catalyze", "fin_meteor_storm", "fin_omega_beam", "fin_super_nuke", "geo_split"]
		var is_spawn_or_contagion := cid in ["dmg_spawner", "life_larpa", "meta_contagion", "geo_split"]
		var max_t := 8 if is_heavy_aoe else (mini(max_broadcast_spawn_targets, 32) if (host_selector == "host_all_projs" and is_spawn_or_contagion) else (mini(12, max_broadcast_spawn_targets) if is_spawn_or_contagion else max_broadcast_stat_targets))
		if host_selector == "host_all_projs" and is_spawn_or_contagion:
			max_t = mini(max_broadcast_spawn_targets, 32)
		var cap := mini(targets.size(), max_t)
		var eff_power := power_mult
		if host_selector == "host_all_projs" and is_spawn_or_contagion and targets.size() > cap and cap > 0:
			var excess_ratio := float(targets.size()) / float(cap)
			eff_power = minf(max_damage_mult, power_mult * excess_ratio)
			for t_i in range(cap):
				if str((targets[t_i] as Dictionary).get("type", "")) == "entity":
					var tent: Dictionary = targets[t_i]["ref"]
					tent["damage_mult"] = minf(max_damage_mult, float(tent.get("damage_mult", 1.0)) * excess_ratio)
		for t_i in range(cap):
			_attach_card_to_target(targets[t_i], cid, eff_power, source, enemies, depth)
		power_mult = maxf(0.01, base_power_mult)


func _attach_card_to_target(target: Dictionary, cid: String, power_mult: float, source: Dictionary, enemies: Array, depth: int) -> void:
	var ttype := str(target["type"])
	var tpos := _target_pos(target)
	var item := catalog.get_item(cid)
	var p: Dictionary = item.get("params", {})
	var cat := catalog.item_category(cid)

	if ttype == "entity":
		var ent: Dictionary = target["ref"]
		var comps: Array = ent["components"]
		var cset: Dictionary = ent.get("_comp_set", {})
		if comps.size() >= max_attached_components_per_host:
			comps.pop_front()
			cset.clear()
			for existing_c in comps:
				cset[str(existing_c["id"])] = true
		comps.append({"id": cid, "params": p, "power_mult": power_mult})
		cset[cid] = true
		ent["_comp_set"] = cset
		if cid == "kin_pinball":
			ent["bounces_left"] = maxi(int(ent["bounces_left"]), int(round(float(p.get("bounces", 6)) * power_mult)))
		elif cid == "kin_pierce":
			var p_cnt := maxi(int(ent["pierce_left"]), int(p.get("pierce_count", 99)))
			ent["pierce_left"] = p_cnt
			var p_bn: Variant = ent.get("node", null)
			if p_bn != null and is_instance_valid(p_bn):
				(p_bn as Bullet).pierce_left = p_cnt
				(p_bn as Node).set_meta("pierce_left", p_cnt)
		elif cid == "kin_time_freeze":
			ent["frozen_timer"] = float(p.get("freeze_duration", 0.45))
		elif cid == "geo_compress":
			var c_scale := clampf(float(p.get("target_scale", 0.42)), 0.35, 0.55)
			ent["scale"] = c_scale
			ent["radius"] = maxf(5.0, float(ent["base_radius"]) * c_scale)
			ent["damage_mult"] = minf(max_damage_mult, float(ent["damage_mult"]) * float(p.get("damage_mult", 2.4)) * (1.0 + 0.5 * (power_mult - 1.0)))
			var c_fx: Dictionary = ent.get("liquid_fx", {})
			c_fx["fx_scale"] = c_scale
			c_fx["metaball_scale"] = c_scale
			c_fx["is_compress"] = true
			var c_bn: Variant = ent.get("node", null)
			if c_bn != null and is_instance_valid(c_bn):
				(c_bn as Bullet).radius = float(ent["radius"])
				(c_bn as Node).set_meta("fx_scale", c_scale)
				(c_bn as Node).set_meta("is_compress", true)
				(c_bn as Node).set_meta("liquid_fx", c_fx)
		elif cid == "dmg_delayed_detonate":
			var fuse := maxf(0.15, float(p.get("fuse_time", 0.8)))
			ent["bomb_timer"] = fuse
			ent["bomb_fuse_total"] = fuse
			(ent["liquid_fx"] as Dictionary)["fuse_ratio"] = 1.0
			var b_bn: Variant = ent.get("node", null)
			if b_bn != null and is_instance_valid(b_bn):
				(b_bn as Node).set_meta("fuse_ratio", 1.0)
		elif cid == "life_nolla":
			ent["lifetime"] = minf(float(ent["lifetime"]), float(ent["age"]) + float(p.get("target_lifetime", 0.05)))
			if _entity_has_comp(ent, "dmg_delayed_detonate") and not bool(ent["bomb_exploded"]):
				ent["bomb_exploded"] = true
				_trigger_aoe_damage(ent["pos"], 140.0, 56.0 * power_mult, 260.0, Color.html("#FFB199"), ent, enemies)
		elif cat == "element_status":
			var elem := str(p.get("element", ""))
			if not elem.is_empty() and not (ent["elements"] as Array).has(elem):
				(ent["elements"] as Array).append(elem)

	elif ttype == "enemy":
		var e: Enemy = target["ref"]
		if e == null or not is_instance_valid(e) or not e.is_alive():
			return
		var st := _get_enemy_state(e)
		if cid in ["force_attract", "force_repel", "force_vortex", "dmg_grind_field", "dmg_delayed_detonate", "dmg_trail_paint", "dmg_corpse_spread", "meta_contagion"]:
			var comps: Array = st["components"]
			var merged := false
			for existing_c in comps:
				if str((existing_c as Dictionary).get("id", "")) == cid:
					(existing_c as Dictionary)["life"] = maxf(float((existing_c as Dictionary).get("life", 0.0)), 3.0)
					(existing_c as Dictionary)["power_mult"] = minf(4.0, maxf(float((existing_c as Dictionary).get("power_mult", 1.0)), power_mult))
					merged = true
					break
			if not merged:
				if comps.size() >= mini(4, max_attached_components_per_host):
					comps.pop_front()
				comps.append({"id": cid, "params": p, "power_mult": power_mult, "timer": 0.25, "life": 3.0})
		if cat == "element_status":
			_apply_element_to_enemy(e, str(p.get("element", "")), source, enemies)

	# 立即触发的一次性效果（无论宿主是子弹、敌人、地面、尸体还是猫猫）
	match cid:
		"dmg_shockwave":
			var sw_r := float(p.get("radius", 150.0))
			var sw_routed_3d := false
			if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
				sw_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", tpos, sw_r, 0))
			if not sw_routed_3d:
				_add_fx("slam_wave", tpos, tpos, sw_r, Color.html("#90F9E4"), 0.36, 4.5)
			_trigger_aoe_damage(tpos, sw_r, float(p.get("damage", 42.0)) * power_mult, float(p.get("knockback", 360.0)), Color.html("#FFB199"), source, enemies, false)
		"dmg_chain_jump":
			_trigger_chain_jump(tpos, int(round(float(p.get("jumps", 5)) * power_mult)), float(p.get("range", 240.0)), float(p.get("damage", 26.0)) * power_mult, source, enemies)
		"dmg_stun_quake":
			if _aoe_calls_this_frame < MAX_AOE_CALLS_PER_FRAME:
				_aoe_calls_this_frame += 1
				var r := float(p.get("radius", 160.0))
				var dur := float(p.get("stun_duration", 1.1)) * power_mult
				var qk_routed_3d := false
				if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
					qk_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", tpos, r, 1))
				if not qk_routed_3d:
					_add_fx("slam_wave", tpos, tpos, r, Color.html("#FF1A38"), 0.38, 4.8)
				for e in _query_enemies_in_radius(tpos, r, enemies):
					var sr: float = r + (e as Enemy).radius
					if (e as Enemy).global_position.distance_squared_to(tpos) <= sr * sr:
						var st := _get_enemy_state(e)
						st["stun_timer"] = maxf(float(st["stun_timer"]), dur)
						_deal_damage_to_enemy(e, float(p.get("damage", 20.0)) * power_mult, source, enemies)
		"dmg_pull_slam":
			if _aoe_calls_this_frame < MAX_AOE_CALLS_PER_FRAME:
				_aoe_calls_this_frame += 1
				var r := float(p.get("radius", 175.0))
				var slam_dmg := float(p.get("slam_damage", p.get("damage", 38.0))) * power_mult
				_add_fx("lob_target", tpos, tpos, r * 0.75, Color.html("#B15CFF"), 0.42, 3.5)
				for e in _query_enemies_in_radius(tpos, r, enemies):
					var sr: float = r + (e as Enemy).radius
					if (e as Enemy).global_position.distance_squared_to(tpos) <= sr * sr:
						(e as Enemy).global_position = (e as Enemy).global_position.lerp(tpos, 0.45)
						(e as Enemy).apply_pull_slam(95.0, 0.42)
						_deal_damage_to_enemy(e, slam_dmg * 0.35, source, enemies)
				if _scheduled.size() < 64:
					_scheduled.append({
						"time": _sim_time + 0.42,
						"kind": "pull_slam_land",
						"pos": tpos,
						"radius": r,
						"damage": slam_dmg,
						"bonus_if_heavy": float(p.get("bonus_if_heavy", 1.8)),
						"source": source,
					})
		"geo_split":
			if depth < max_recursion_depth:
				var cnt := mini(12, int(round(float(p.get("count", 7)) * power_mult)))
				for k in range(cnt):
					var a := TAU * float(k) / float(cnt)
					_spawn_carrier("car_linear", tpos, a, depth + 1, source["source_slots"], [], enemies)
		"elem_catalyze":
			if _aoe_calls_this_frame < MAX_AOE_CALLS_PER_FRAME:
				_aoe_calls_this_frame += 1
				var r := float(p.get("radius", 150.0))
				var cat_routed_3d := false
				if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
					cat_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", tpos, r, 1, -1, 0.55))
				if not cat_routed_3d:
					_add_fx("slam_wave", tpos, tpos, r, Color.html("#FF1A38"), 0.36, 5.0)
				for e in _query_enemies_in_radius(tpos, r, enemies):
					var sr: float = r + (e as Enemy).radius
					if (e as Enemy).global_position.distance_squared_to(tpos) <= sr * sr:
						var st := _get_enemy_state(e)
						var elems: Dictionary = st["elements"]
						if not elems.is_empty():
							var bonus := float(elems.size()) * float(p.get("damage_per_status", 34.0)) * power_mult
							elems.clear()
							_deal_damage_to_enemy(e, bonus, source, enemies)
		"dmg_reflect_shield":
			_reflect_shield_timer = maxf(_reflect_shield_timer, 3.0 * power_mult)
			var sh_pos: Vector2 = player.global_position if player != null else tpos
			var sh_routed_3d := false
			if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
				sh_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", sh_pos, 110.0, 0, -1, 0.25))
			if not sh_routed_3d:
				_add_fx("ring", sh_pos, sh_pos, 110.0, Color.html("#73D7FF"), 0.35, 4.0)
		"meta_contagion":
			if ttype == "enemy" and target.get("ref") != null:
				_spread_contagion(target["ref"] as Enemy, source, enemies)
		"fin_meteor_storm":
			var base_m_dmg := float(p.get("damage", 75.0)) * power_mult
			if _finisher_fx_frame.has("fin_meteor_storm"):
				# 同帧重复触发流星雨：伤害 100% 折算进已排期流星，不再重复倍增视觉实体
				var merged_m := false
				for act in _scheduled:
					if str(act.get("kind", "")) == "meteor":
						act["damage"] = float(act.get("damage", 0.0)) + base_m_dmg
						merged_m = true
				if not merged_m:
					_trigger_aoe_damage(tpos, float(p.get("radius", 120.0)), base_m_dmg * 3.0, 260.0, Color.html("#FF6A3D"), source, enemies, false)
			else:
				_finisher_fx_frame["fin_meteor_storm"] = true
				var cnt := mini(6, int(round(float(p.get("count", 6)) * power_mult)))
				var dmg_scale := maxf(1.0, float(p.get("count", 6)) * power_mult / float(maxi(1, cnt)))
				for k in range(cnt):
					if _scheduled.size() >= 36:
						break
					var off := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(40.0, 260.0)
					_scheduled.append({
						"time": _sim_time + 0.08 * float(k),
						"kind": "meteor",
						"pos": tpos + off,
						"radius": float(p.get("radius", 120.0)),
						"damage": base_m_dmg * dmg_scale,
						"source": source,
					})
		"fin_omega_beam":
			if _aoe_calls_this_frame < MAX_AOE_CALLS_PER_FRAME:
				_aoe_calls_this_frame += 1
				var near := _find_nearest_enemy(tpos, enemies, 800.0)
				var dir := (near.global_position - tpos).normalized() if near != null else Vector2.RIGHT
				var end_p := tpos + dir * float(p.get("range", 680.0))
				var width := float(p.get("width", 44.0))
				if _finisher_fx_frame.has("fin_omega_beam"):
					var prev_beam: Variant = _finisher_fx_frame["fin_omega_beam"]
					if prev_beam is Dictionary:
						prev_beam["width"] = minf(28.0, float(prev_beam.get("width", 18.0)) + 2.5)
						prev_beam["merge_count"] = int(prev_beam.get("merge_count", 1)) + 1
				else:
					_finisher_fx_frame["fin_omega_beam"] = _add_fx("beam", tpos, end_p, width * 0.5, Color.html("#9B5CFF"), 0.42, 18.0)
				for e in enemies:
					if _point_to_segment_dist(e.global_position, tpos, end_p) <= e.radius + width * 0.6:
						_deal_damage_to_enemy(e, float(p.get("damage", 115.0)) * power_mult, source, enemies)
		"fin_super_nuke":
			var spawn_nuke_fx := not _finisher_fx_frame.has("fin_super_nuke")
			if not spawn_nuke_fx:
				var prev_nuke: Variant = _finisher_fx_frame["fin_super_nuke"]
				if prev_nuke is Dictionary:
					prev_nuke["width"] = minf(10.0, float(prev_nuke.get("width", 4.0)) + 1.0)
					prev_nuke["merge_count"] = int(prev_nuke.get("merge_count", 1)) + 1
			var nuke_fx := _trigger_aoe_damage(tpos, float(p.get("radius", 320.0)), float(p.get("damage", 180.0)) * power_mult, 520.0, Color.html("#FFB02E"), source, enemies, spawn_nuke_fx)
			if spawn_nuke_fx and not nuke_fx.is_empty():
				_finisher_fx_frame["fin_super_nuke"] = nuke_fx


var _mutate_pool_cache: Array[String] = []


func _get_mutate_pool() -> Array[String]:
	if not _mutate_pool_cache.is_empty() or catalog == null:
		return _mutate_pool_cache
	var valid_cats := ["force_kinematics", "geometry_expansion", "damage_field", "element_status"]
	for cid in catalog.item_order:
		if cid.begins_with("res_") or cid.begins_with("ptr_") or cid.begins_with("meta_"):
			continue
		if valid_cats.has(catalog.item_category(cid)):
			_mutate_pool_cache.append(cid)
	return _mutate_pool_cache


func _step_scheduled(enemies: Array) -> void:
	if _scheduled.is_empty():
		return
	var kept: Array[Dictionary] = []
	var executed := 0
	for act in _scheduled:
		if float(act["time"]) > _sim_time or executed >= 2:
			kept.append(act)
			continue
		executed += 1
		var kind := str(act["kind"])
		if kind == "fire_combo":
			fire_combo(act["cards"], act["origin"], float(act["angle"]), int(act["depth"]), act["source_slots"], enemies)
		elif kind == "meteor":
			_trigger_aoe_damage(act["pos"], float(act["radius"]), float(act["damage"]), 320.0, Color.html("#FF6A3D"), act["source"], enemies)
			# Meteor impact: scaled-down (~0.58x) 4-variant watercolor explosion + small soft charred scorch
			if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_enemy_hit_fx"):
				liquid_field.call("spawn_enemy_hit_fx", act["pos"], LiquidFxProfile.FX_BOMB, Vector2.RIGHT, 0.58)
		elif kind == "pull_slam_land":
			var spos: Vector2 = act["pos"]
			var srad: float = float(act["radius"])
			var sdmg: float = float(act["damage"])
			var heavy_mul: float = float(act.get("bonus_if_heavy", 1.8))
			for e in _query_enemies_in_radius(spos, srad, enemies):
				if not is_instance_valid(e) or not (e as Enemy).is_alive():
					continue
				var sr: float = srad + (e as Enemy).radius
				if (e as Enemy).global_position.distance_squared_to(spos) <= sr * sr:
					var st := _get_enemy_state(e)
					var mul := heavy_mul if float(st.get("heavy_timer", 0.0)) > 0.0 else 1.0
					_deal_damage_to_enemy(e, sdmg * mul, act["source"], enemies)
		elif kind == "echo_hook":
			var src: Dictionary = act["source"]
			if src.is_empty() or not bool(src.get("alive", false)):
				var rpos: Vector2 = act.get("trigger_pos", src.get("pos", Vector2.ZERO))
				src = _make_entity_dict("ground", null, rpos, Vector2.ZERO, 24.0, float(src.get("damage", 18.0)), 0.1, "car_ground", src.get("liquid_fx", {}), src.get("color", Color.html("#CDB6FF")), int(src.get("depth", 0)), src.get("source_slots", []))
			_execute_hook_binding(act["hb"], src, null, null, enemies)
		elif kind == "mutate_ent":
			var src: Dictionary = act["source"]
			if not src.is_empty() and bool(src.get("alive", false)):
				var pool := _get_mutate_pool()
				if not pool.is_empty():
					var attached: Array = src.get("components", [])
					var replace_idx := -1
					for ai in range(attached.size()):
						var entry: Variant = attached[ai]
						var acid := str(entry.get("id", "")) if typeof(entry) == TYPE_DICTIONARY else str(entry)
						if acid != "meta_mutate" and not acid.begins_with("meta_") and not acid.begins_with("ptr_") and not acid.begins_with("res_"):
							replace_idx = ai
							break
					if replace_idx == -1 and not attached.is_empty():
						replace_idx = 0
					var old_entry: Variant = attached[replace_idx] if replace_idx >= 0 else ""
					var old_cid := str(old_entry.get("id", "")) if typeof(old_entry) == TYPE_DICTIONARY else str(old_entry)
					var rand_cid := pool[_rng.randi() % pool.size()]
					if rand_cid == old_cid and pool.size() > 1:
						rand_cid = pool[(_rng.randi() + 1) % pool.size()]
					if replace_idx >= 0:
						attached.remove_at(replace_idx)
					_attach_card_to_target({"type": "entity", "ref": src}, rand_cid, 1.0, src, enemies, int(act.get("depth", 0)))
					src["mutated"] = true
					src["mutated_to"] = rand_cid
	_scheduled = kept


func _step_entities(delta: float, enemies: Array) -> void:
	var kept: Array[Dictionary] = []
	for ent in _entities:
		if not bool(ent["alive"]):
			_free_entity_node(ent)
			continue
		ent["age"] = float(ent["age"]) + delta
		var age: float = float(ent["age"])
		var lt: float = float(ent["lifetime"])

		# 寿命到期
		if age >= lt:
			if str(ent["carrier_id"]) == "car_sky_drop":
				var sky_r := maxf(96.0, float(ent["radius"]) * 3.6)
				_trigger_aoe_damage(ent["pos"], sky_r, float(ent["damage"]) * float(ent["damage_mult"]) * 1.25, 260.0, ent["color"], ent, enemies)
			elif bool(ent["is_lob"]):
				var lob_r := maxf(88.0, float(ent["radius"]) * 3.4)
				_trigger_aoe_damage(ent["pos"], lob_r, float(ent["damage"]) * float(ent["damage_mult"]) * 1.15, 230.0, ent["color"], ent, enemies)
			_fire_entity_hooks(ent, "on_land", null, null, enemies)
			_fire_entity_hooks(ent, "on_expire", null, null, enemies)
			ent["alive"] = false
			_free_entity_node(ent)
			continue

		# 中点钩子
		if not bool(ent["midpoint_fired"]) and age >= lt * 0.5:
			ent["midpoint_fired"] = true
			_fire_entity_hooks(ent, "on_midpoint", null, null, enemies)

		# 定时/脉冲/距离/近敌钩子
		if not bool(ent["timer_fired"]) and age >= 0.4:
			ent["timer_fired"] = true
			_fire_entity_hooks(ent, "on_timer", null, null, enemies)

		ent["pulse_timer"] = float(ent["pulse_timer"]) - delta
		if float(ent["pulse_timer"]) <= 0.0:
			ent["pulse_timer"] = 0.28
			_fire_entity_hooks(ent, "on_pulse", null, null, enemies)

		# 悬停蓄力暴射
		if float(ent["frozen_timer"]) > 0.0:
			ent["frozen_timer"] = float(ent["frozen_timer"]) - delta
			if float(ent["frozen_timer"]) <= 0.0:
				ent["vel"] = (ent["vel"] as Vector2) * 1.9
				ent["damage_mult"] = minf(max_damage_mult, float(ent["damage_mult"]) * 1.8)
		else:
			_step_entity_motion(ent, delta, enemies)

		# 持续组件效果（力场、膨胀、螺旋、绞杀、吐弹巢、定时炸弹、Larpa）
		_step_entity_components(ent, delta, enemies)

		# 复制分身定期射击
		if str(ent["carrier_id"]) == "car_clone":
			ent["clone_fire_timer"] = float(ent["clone_fire_timer"]) - delta
			if float(ent["clone_fire_timer"]) <= 0.0:
				ent["clone_fire_timer"] = 0.45
				var near := _find_nearest_enemy(ent["pos"], enemies, 500.0)
				if near != null:
					var ang := (near.global_position - (ent["pos"] as Vector2)).angle()
					_spawn_carrier("car_linear", ent["pos"], ang, int(ent["depth"]) + 1, ent["source_slots"], [], enemies)

		# 地面法阵周期伤害
		if str(ent["carrier_id"]) == "car_ground":
			ent["grind_timer"] = float(ent["grind_timer"]) - delta
			if float(ent["grind_timer"]) <= 0.0:
				ent["grind_timer"] = 0.25
				var gr := float(ent["radius"])
				var cg_fx := _add_fx("element_pool", ent["pos"], ent["pos"], gr, ent["color"], 0.45, 3.0)
				if not cg_fx.is_empty():
					cg_fx["element"] = _pick_entity_element(ent)
				for e in _query_enemies_in_radius(ent["pos"], gr, enemies):
					var sr := gr + (e as Enemy).radius
					if (e as Enemy).global_position.distance_squared_to(ent["pos"]) <= sr * sr:
						_deal_damage_to_enemy(e, float(ent["damage"]) * 0.45 * float(ent["damage_mult"]), ent, enemies)

		# 碰撞命中检测（投射物/卫星/悬停球）
		if str(ent["kind"]) == "projectile" and str(ent["carrier_id"]) != "car_sky_drop":
			_check_entity_hits(ent, enemies)

		# host_self_proj（蓄能弹芯）：飞行越久体积越大、伤害最高翻倍，同步 fx_scale 1.0 -> 1.75
		if bool(ent.get("charge_core", false)):
			var ratio := clampf(age / maxf(0.25, minf(lt, 1.1)), 0.0, 1.0)
			ent["charge_ratio"] = ratio
			ent["damage_mult"] = minf(max_damage_mult, float(ent.get("charge_base_dmg_mult", 1.0)) * (1.0 + ratio))
			ent["scale"] = 1.0 + 0.75 * ratio
			ent["radius"] = float(ent["base_radius"]) * float(ent["scale"])
			var fx_s := lerpf(1.0, 1.75, ratio)
			(ent["liquid_fx"] as Dictionary)["fx_scale"] = fx_s
			var cb_node: Variant = ent.get("node", null)
			if cb_node != null and is_instance_valid(cb_node):
				(cb_node as Bullet).set_meta("fx_scale", fx_s)
				(cb_node as Bullet).set_meta("charge_ratio", ratio)

		# 同步 Bullet 节点位置与半径供 BulletLiquidField 渲染
		var b_node: Variant = ent.get("node", null)
		if b_node != null and is_instance_valid(b_node):
			var b := b_node as Bullet
			b.global_position = ent["pos"]
			b.velocity = ent["vel"]
			b.radius = float(ent["radius"])
			if (ent["vel"] as Vector2).length_squared() > 1.0:
				b.rotation = (ent["vel"] as Vector2).angle()

		if bool(ent["alive"]):
			kept.append(ent)
		else:
			_clear_entity_fuse_fx(ent)
			_free_entity_node(ent)
	_entities = kept


func _clear_entity_fuse_fx(ent: Dictionary) -> void:
	var fuse_fx: Variant = ent.get("delayed_detonate_fx", null)
	if typeof(fuse_fx) == TYPE_DICTIONARY and not (fuse_fx as Dictionary).is_empty():
		_fx_list.erase(fuse_fx)
		ent.erase("delayed_detonate_fx")


func _step_entity_motion(ent: Dictionary, delta: float, enemies: Array) -> void:
	var pos: Vector2 = ent["pos"]
	var vel: Vector2 = ent["vel"]
	var cid := str(ent["carrier_id"])

	if cid == "car_satellite":
		ent["orbit_angle"] = float(ent["orbit_angle"]) + 4.4 * delta
		var orb_r := float(ent["orbit_radius"])
		var next_pos := player.global_position + Vector2.from_angle(float(ent["orbit_angle"])) * orb_r
		ent["vel"] = (next_pos - pos) / maxf(0.001, delta)
		ent["pos"] = next_pos
		return

	if _entity_has_comp(ent, "kin_homing"):
		var near := _find_nearest_enemy(pos, enemies, 480.0)
		if near != null and vel.length_squared() > 1.0:
			var desired := (near.global_position - pos).normalized() * vel.length()
			vel = vel.lerp(desired, clampf(8.5 * delta, 0.0, 1.0))

	if _entity_has_comp(ent, "kin_boomerang") and not bool(ent["boomerang_reversed"]) and float(ent["age"]) >= float(ent["lifetime"]) * 0.45:
		ent["boomerang_reversed"] = true
		vel = -vel
		_fire_entity_hooks(ent, "on_midpoint", null, null, enemies)

	if bool(ent.get("is_lob", false)):
		var lob_elapsed := float(ent.get("lob_elapsed", 0.0)) + delta
		var lob_dur := maxf(0.05, float(ent.get("lob_duration", float(ent["lifetime"]))))
		var t := clampf(lob_elapsed / lob_dur, 0.0, 1.0)
		var lob_orig: Vector2 = ent.get("lob_origin", ent["origin"])
		var lob_tgt: Vector2 = ent.get("lob_target", pos)
		var next_p := lob_orig.lerp(lob_tgt, t)
		var lob_h := sin(t * PI) * float(ent.get("lob_peak_height", 160.0))
		ent["lob_elapsed"] = lob_elapsed
		ent["lob_progress"] = t
		ent["lob_height"] = lob_h
		ent["traveled"] = float(ent["traveled"]) + next_p.distance_to(pos)
		ent["pos"] = next_p
		ent["vel"] = (lob_tgt - lob_orig) / lob_dur
		var lb_node: Variant = ent.get("node", null)
		if lb_node != null and is_instance_valid(lb_node):
			(lb_node as Bullet).set_meta("visual_y_offset", lob_h)
			(lb_node as Bullet).set_meta("lob_height", lob_h)
			(lb_node as Bullet).set_meta("lob_progress", t)
		if float(ent["traveled"]) >= float(ent["next_dist_mark"]):
			ent["next_dist_mark"] = float(ent["next_dist_mark"]) + 100.0
			_fire_entity_hooks(ent, "on_distance", null, null, enemies)
		return

	if cid == "car_sky_drop":
		var t := clampf(float(ent["age"]) / maxf(0.05, float(ent["lifetime"])), 0.0, 1.0)
		var sky_h := float(ent.get("sky_drop_start_h", 260.0)) * (1.0 - t * t)
		ent["sky_drop_progress"] = t
		ent["sky_drop_height"] = sky_h
		var sb_node: Variant = ent.get("node", null)
		if sb_node != null and is_instance_valid(sb_node):
			(sb_node as Bullet).set_meta("visual_y_offset", sky_h)
			(sb_node as Bullet).set_meta("sky_drop_height", sky_h)
			(sb_node as Bullet).set_meta("sky_drop_progress", t)
		return

	var spiral_omega := float(ent.get("spiral_curve_omega", 0.0))
	if absf(spiral_omega) > 0.01 and vel.length_squared() > 1.0:
		vel = vel.rotated(spiral_omega * delta)

	if _entity_has_comp(ent, "kin_wave") and vel.length_squared() > 1.0:
		var wave_freq := 11.0
		var wave_amp := 68.0
		ent["wave_phase"] = float(ent["wave_phase"]) + wave_freq * delta
		var perp := Vector2(-vel.y, vel.x).normalized()
		pos += perp * cos(float(ent["wave_phase"])) * wave_amp * wave_freq * delta

	if _entity_has_comp(ent, "kin_orbit"):
		var near := _find_nearest_enemy(pos, enemies, 320.0)
		if near != null:
			var to_e := near.global_position - pos
			if to_e.length() > 10.0:
				var tang := Vector2(-to_e.y, to_e.x).normalized()
				vel = (tang * 0.8 + to_e.normalized() * 0.25).normalized() * maxf(240.0, vel.length())

	if _entity_has_comp(ent, "kin_blink"):
		ent["blink_timer"] = float(ent["blink_timer"]) - delta
		if float(ent["blink_timer"]) <= 0.0:
			ent["blink_timer"] = 0.30
			var old_pos := pos
			var near := _find_nearest_enemy(pos, enemies, 520.0)
			if near != null:
				var to_e := near.global_position - pos
				var d := to_e.normalized() if to_e.length_squared() > 1.0 else (vel.normalized() if vel.length_squared() > 1.0 else Vector2.UP)
				pos = near.global_position - d * (near.radius + float(ent["radius"]) * 0.55)
				vel = d * maxf(320.0, vel.length())
			elif vel.length_squared() > 1.0:
				pos += vel.normalized() * 110.0
			_add_fx("blink_trail", old_pos, pos, 8.0, Color.html("#8FC8FF"), 0.28, 4.5)

	var step_vec := vel * delta
	pos += step_vec
	ent["vel"] = vel
	ent["pos"] = pos
	ent["traveled"] = float(ent["traveled"]) + step_vec.length()
	if float(ent["traveled"]) >= float(ent["next_dist_mark"]):
		ent["next_dist_mark"] = float(ent["next_dist_mark"]) + 100.0
		_fire_entity_hooks(ent, "on_distance", null, null, enemies)


func _step_entity_components(ent: Dictionary, delta: float, enemies: Array) -> void:
	var pos: Vector2 = ent["pos"]
	for comp in ent["components"]:
		var cid := str(comp["id"])
		var p: Dictionary = comp["params"]
		var pm := float(comp["power_mult"])
		match cid:
			"force_attract":
				if _force_scans_this_frame >= MAX_FORCE_SCANS_PER_FRAME:
					continue
				_force_scans_this_frame += 1
				var r := float(p.get("radius", 200.0))
				var r2 := r * r
				var pull := float(p.get("strength", 240.0)) * pm * delta
				ent["force_fx_timer"] = float(ent.get("force_fx_timer", 0.0)) - delta
				if float(ent["force_fx_timer"]) <= 0.0:
					ent["force_fx_timer"] = 0.20
					_add_fx("force_attract", pos, pos, r * 0.62, Color.html("#90F9E4"), 0.34, 3.2)
				for e in _query_enemies_in_radius(pos, r, enemies):
					var d: Vector2 = pos - (e as Enemy).global_position
					var d2: float = d.length_squared()
					if d2 > 64.0 and d2 <= r2:
						var dist: float = sqrt(d2)
						e.global_position += (d / dist) * minf(dist - 8.0, pull)
			"force_repel":
				if _force_scans_this_frame >= MAX_FORCE_SCANS_PER_FRAME:
					continue
				_force_scans_this_frame += 1
				var r := float(p.get("radius", 170.0))
				var r2 := r * r
				var push := float(p.get("strength", 260.0)) * pm * delta
				ent["force_fx_timer"] = float(ent.get("force_fx_timer", 0.0)) - delta
				if float(ent["force_fx_timer"]) <= 0.0:
					ent["force_fx_timer"] = 0.20
					_add_fx("force_repel", pos, pos, r * 0.62, Color.html("#FF1A38"), 0.34, 3.2)
				for e in _query_enemies_in_radius(pos, r, enemies):
					var d: Vector2 = (e as Enemy).global_position - pos
					var d2: float = d.length_squared()
					if d2 > 1.0 and d2 <= r2:
						e.global_position += (d / sqrt(d2)) * push
			"force_vortex":
				if _force_scans_this_frame >= MAX_FORCE_SCANS_PER_FRAME:
					continue
				_force_scans_this_frame += 1
				var r := float(p.get("radius", 210.0))
				var r2 := r * r
				var pull := 160.0 * pm * delta
				ent["force_fx_timer"] = float(ent.get("force_fx_timer", 0.0)) - delta
				if float(ent["force_fx_timer"]) <= 0.0:
					ent["force_fx_timer"] = 0.20
					_add_fx("force_vortex", pos, pos, r * 0.65, Color.html("#90F9E4"), 0.38, 3.4)
				for e in _query_enemies_in_radius(pos, r, enemies):
					var d: Vector2 = pos - (e as Enemy).global_position
					var d2: float = d.length_squared()
					if d2 > 64.0 and d2 <= r2:
						var n: Vector2 = d / sqrt(d2)
						var tang := Vector2(-n.y, n.x)
						e.global_position += (n * 0.55 + tang * 0.85) * pull
			"kin_devour":
				# 吞噬周围友方弹药，每吞一颗增伤 +35%、体积 +12%
				for other in _entities:
					if other == ent or not bool(other["alive"]):
						continue
					if (other["pos"] as Vector2).distance_squared_to(pos) <= 90.0 * 90.0:
						other["alive"] = false
						ent["damage_mult"] = minf(max_damage_mult, float(ent["damage_mult"]) * 1.35)
						ent["scale"] = minf(2.6, float(ent["scale"]) + 0.12)
						ent["radius"] = float(ent["base_radius"]) * float(ent["scale"])
						break
			"dmg_trail_paint":
				ent["trail_timer"] = float(ent["trail_timer"]) - delta
				if float(ent["trail_timer"]) <= 0.0:
					ent["trail_timer"] = 0.18
					var tp_r := float(p.get("radius", 68.0))
					var tp_elem := _pick_entity_element(ent)
					var tp_fx := _add_fx("element_pool", pos, pos, tp_r, _element_pool_color(tp_elem, ent["color"]), 0.72, 3.0)
					if not tp_fx.is_empty():
						tp_fx["element"] = tp_elem
					_trigger_aoe_damage(pos, tp_r, float(p.get("damage", 16.0)) * pm, 0.0, ent["color"], ent, enemies, false)
			"dmg_tether_cut":
				ent["grind_timer"] = float(ent["grind_timer"]) - delta
				if float(ent["grind_timer"]) <= 0.0:
					ent["grind_timer"] = 0.16
					if _tethers_this_frame < MAX_TETHERS_PER_FRAME:
						var max_r2 := 340.0 * 340.0
						var best1: Dictionary = {}
						var best1_d2 := max_r2
						var best2: Dictionary = {}
						var best2_d2 := max_r2
						for other in _entities:
							if other == ent or not bool(other["alive"]):
								continue
							var od2: float = (other["pos"] as Vector2).distance_squared_to(pos)
							if od2 < best1_d2:
								best2 = best1
								best2_d2 = best1_d2
								best1 = other
								best1_d2 = od2
							elif od2 < best2_d2:
								best2 = other
								best2_d2 = od2
						var partners: Array = []
						if not best1.is_empty():
							partners.append({"ent": best1, "d2": best1_d2})
						if not best2.is_empty() and partners.size() < MAX_TETHERS_PER_BULLET:
							partners.append({"ent": best2, "d2": best2_d2})
						for pinfo in partners:
							if _tethers_this_frame >= MAX_TETHERS_PER_FRAME:
								break
							_tethers_this_frame += 1
							var p2: Vector2 = (pinfo["ent"] as Dictionary)["pos"]
							var pd2: float = float(pinfo["d2"])
							_add_fx("beam", pos, p2, 6.0, Color.html("#FF73C6"), 0.16, 4.0)
							for e in _query_enemies_in_radius((pos + p2) * 0.5, sqrt(pd2) * 0.5 + 32.0, enemies):
								if _point_to_segment_dist((e as Enemy).global_position, pos, p2) <= (e as Enemy).radius + 14.0:
									_deal_damage_to_enemy(e, float(p.get("damage", 20.0)) * pm, ent, enemies)
			"geo_grow":
				ent["scale"] = minf(2.8, float(ent["scale"]) + 0.9 * pm * delta)
				ent["radius"] = float(ent["base_radius"]) * float(ent["scale"]) * (1.0 + float(ent.get("merge_size_boost", 0.0)))
			"dmg_grind_field":
				ent["grind_timer"] = float(ent["grind_timer"]) - delta
				if float(ent["grind_timer"]) <= 0.0 and _enemy_comp_ticks_this_frame < MAX_ENEMY_COMP_TICKS_PER_FRAME:
					_enemy_comp_ticks_this_frame += 1
					ent["grind_timer"] = 0.14
					var r := float(p.get("radius", 110.0))
					_add_fx("grind_field", pos, pos, r, Color.html("#FF1A38"), 0.24, 3.2)
					for e in _query_enemies_in_radius(pos, r, enemies):
						var sum_r: float = r + (e as Enemy).radius
						if (e as Enemy).global_position.distance_squared_to(pos) <= sum_r * sum_r:
							_deal_damage_to_enemy(e, float(p.get("damage_per_tick", 14.0)) * pm, ent, enemies)
			"dmg_delayed_detonate":
				if not bool(ent["bomb_exploded"]):
					ent["bomb_timer"] = float(ent["bomb_timer"]) - delta
					var fuse_total := maxf(0.15, float(ent.get("bomb_fuse_total", 0.8)))
					var fuse_ratio := clampf(float(ent["bomb_timer"]) / fuse_total, 0.0, 1.0)
					var urgency := 1.0 - fuse_ratio
					(ent["liquid_fx"] as Dictionary)["bomb_urgency"] = urgency
					(ent["liquid_fx"] as Dictionary)["fuse_ratio"] = fuse_ratio
					var bn: Variant = ent.get("node", null)
					if bn != null and is_instance_valid(bn):
						(bn as Node).set_meta("bomb_urgency", urgency)
						(bn as Node).set_meta("fuse_ratio", fuse_ratio)
					var dd_r := float(p.get("radius", 150.0))
					# Ground countdown circle/sector removed by owner feedback; bomb fuse urgency stays on projectile node
					if float(ent["bomb_timer"]) <= 0.0:
						ent["bomb_exploded"] = true
						_emit_effect_hit(pos, LiquidFxProfile.FX_BOMB, null)
						_trigger_aoe_damage(pos, dd_r, float(p.get("damage", 58.0)) * pm, 340.0, Color.html("#FF7A1A"), ent, enemies, false)
						ent["alive"] = false
			"geo_spiral":
				var waves_left := int(ent.get("spiral_waves_left", 6))
				if waves_left > 0:
					ent["spiral_timer"] = float(ent["spiral_timer"]) - delta
					if float(ent["spiral_timer"]) <= 0.0 and int(ent["depth"]) < max_recursion_depth and _spawns_this_frame < MAX_SPAWNS_PER_FRAME and active_projectile_count() < mini(max_active_entities, get_soft_bullet_cap()):
						ent["spiral_timer"] = 0.085
						ent["spiral_waves_left"] = waves_left - 1
						var sp_a := float(ent.get("spiral_angle", 0.0))
						ent["spiral_angle"] = sp_a + deg_to_rad(60.0)
						var child := _spawn_carrier("car_linear", pos, sp_a, int(ent["depth"]) + 1, ent["source_slots"], [], enemies)
						if not child.is_empty():
							child["spiral_curve_omega"] = 4.2
							child["lifetime"] = minf(float(child["lifetime"]), 1.05)
			"dmg_spawner":
				ent["spawner_timer"] = float(ent["spawner_timer"]) - delta
				if float(ent["spawner_timer"]) <= 0.0 and int(ent["depth"]) < max_recursion_depth:
					ent["spawner_timer"] = 0.45
					var near := _find_nearest_enemy(pos, enemies, 480.0)
					var a := (near.global_position - pos).angle() if near != null else _rng.randf() * TAU
					_spawn_carrier("car_linear", pos, a, int(ent["depth"]) + 1, ent["source_slots"], [], enemies)
			"life_larpa":
				ent["trail_timer"] = float(ent["trail_timer"]) - delta
				if float(ent["trail_timer"]) <= 0.0 and int(ent["depth"]) < max_recursion_depth:
					ent["trail_timer"] = 0.24
					var a := (ent["vel"] as Vector2).angle() + PI * 0.5 * (1.0 if _rng.randf() > 0.5 else -1.0)
					_spawn_carrier("car_linear", pos, a, int(ent["depth"]) + 1, ent["source_slots"], [], enemies)


func _resolve_ray_entity(ent: Dictionary, enemies: Array) -> void:
	ent["pending_ray"] = false
	var origin: Vector2 = ent.get("ray_origin", ent["pos"])
	var end_pos: Vector2 = ent.get("ray_end", ent["pos"])
	var r: float = float(ent["radius"])
	var dmg := float(ent["damage"]) * float(ent["damage_mult"])
	var hit_any := false
	for e in enemies:
		if not is_instance_valid(e) or not (e as Enemy).is_alive():
			continue
		if _point_to_segment_dist((e as Enemy).global_position, origin, end_pos) <= (e as Enemy).radius + r:
			hit_any = true
			_deal_damage_to_enemy(e, dmg, ent, enemies)
			for elem in ent["elements"]:
				_apply_element_to_enemy(e, str(elem), ent, enemies)
			_fire_entity_hooks(ent, "on_hit", e, null, enemies)
			_emit_liquid_splash((e as Enemy).global_position, (end_pos - origin).normalized(), 650.0, r, ent, e)
			var ray_fx_flags := int((ent.get("liquid_fx", {}) as Dictionary).get("fx_flags", 0))
			if ray_fx_flags != 0:
				_emit_effect_hit((e as Enemy).global_position, ray_fx_flags, e, (end_pos - origin))
	if hit_any:
		_fire_entity_hooks(ent, "on_land", null, null, enemies)


func _emit_liquid_splash(hit_pos: Vector2, dir: Vector2, speed: float, radius: float, source: Dictionary, enemy: Enemy = null) -> void:
	if liquid_field == null or not is_instance_valid(liquid_field):
		return
	if _splash_budget_frame >= 3:
		return
	_splash_budget_frame += 1
	var fx_src: Dictionary = source.get("liquid_fx", {}) if not source.is_empty() else {}
	var col: Color = source.get("color", Color(0.5, 0.85, 1.0, 1.0)) if not source.is_empty() else Color(0.5, 0.85, 1.0, 1.0)
	var fx_call := {
		"tint": col,
		"fx_flags": int(fx_src.get("fx_flags", 0)),
		"splash_style": str(fx_src.get("splash_style", "droplet_splash")),
		"splash_droplet_mul": float(fx_src.get("metaball_scale", 1.0)),
		"crown_scale": float(fx_src.get("metaball_scale", 1.0)),
		"crown_color": col,
	}
	var epos := enemy.global_position if enemy != null and is_instance_valid(enemy) else Vector2.ZERO
	var er := enemy.radius if enemy != null and is_instance_valid(enemy) else 0.0
	liquid_field.spawn_fx_splash(hit_pos, dir if dir.length_squared() > 0.01 else Vector2.RIGHT, speed, radius, fx_call, epos, er)


func _emit_effect_hit(hit_pos: Vector2, fx_flags: int, enemy: Node, bullet_dir: Vector2 = Vector2.RIGHT) -> void:
	if fx_flags == 0:
		return
	var dir := bullet_dir.normalized() if bullet_dir.length_squared() > 0.001 else Vector2.RIGHT
	bullet_effect_hit.emit(hit_pos, fx_flags, enemy)
	if liquid_field != null and is_instance_valid(liquid_field):
		if liquid_field.has_method("spawn_enemy_hit_fx"):
			liquid_field.call("spawn_enemy_hit_fx", hit_pos, fx_flags, dir)
		elif liquid_field.has_method("notify_effect_hit"):
			liquid_field.call("notify_effect_hit", hit_pos, fx_flags, enemy)


func _check_entity_hits(ent: Dictionary, enemies: Array) -> void:
	# car_lob 高抛阶段飞越前排敌人，接近落点(progress >= 0.85)才开始碰撞判定
	if bool(ent.get("is_lob", false)) and float(ent.get("lob_progress", 0.0)) < 0.85:
		return
	var pos: Vector2 = ent["pos"]
	var r: float = float(ent["radius"])
	var hit_ids: Dictionary = ent["hit_ids"]
	var need_prox := false
	if not bool(ent["proximity_fired"]):
		var hlist: Array = ent.get("hooks", [])
		for hb in hlist:
			var hb_d: Dictionary = hb
			var tr := str(hb_d.get("event", hb_d.get("trigger", "")))
			if tr == "on_near_enemy" or tr == "on_proximity":
				need_prox = true
				break
	var query_r := (r + 75.0) if need_prox else (r + 22.0)
	var near_candidates := _query_enemies_in_radius(pos, query_r, enemies)

	# #4: 近敌感应钩子（同时派发 JSON 里的 on_near_enemy 与兼容别名 on_proximity）
	if need_prox:
		for e in near_candidates:
			if not is_instance_valid(e) or not (e as Enemy).is_alive():
				continue
			var pr: float = r + (e as Enemy).radius + 70.0
			if (e as Enemy).global_position.distance_squared_to(pos) <= pr * pr:
				ent["proximity_fired"] = true
				_fire_entity_hooks(ent, "on_near_enemy", e, null, enemies)
				_fire_entity_hooks(ent, "on_proximity", e, null, enemies)
				break

	var is_satellite := str(ent["carrier_id"]) == "car_satellite"
	for e in near_candidates:
		if not is_instance_valid(e) or not (e as Enemy).is_alive():
			continue
		var eid: int = (e as Enemy).get_instance_id()
		if hit_ids.has(eid):
			if is_satellite and (_sim_time - float(hit_ids[eid])) >= 0.4:
				pass
			else:
				continue
		var hr: float = r + (e as Enemy).radius
		if (e as Enemy).global_position.distance_squared_to(pos) > hr * hr:
			continue

		hit_ids[eid] = _sim_time
		var dmg := float(ent["damage"]) * float(ent["damage_mult"])
		if _entity_has_comp(ent, "dmg_drill"):
			dmg *= 1.75
		_deal_damage_to_enemy(e, dmg, ent, enemies)
		for elem in ent["elements"]:
			_apply_element_to_enemy(e, str(elem), ent, enemies)
		if _entity_has_comp(ent, "meta_contagion"):
			_spread_contagion(e, ent, enemies)
		_emit_liquid_splash(pos, (ent["vel"] as Vector2).normalized(), (ent["vel"] as Vector2).length(), r, ent, e)
		var hit_fx_flags := int((ent.get("liquid_fx", {}) as Dictionary).get("fx_flags", 0))
		if hit_fx_flags != 0:
			_emit_effect_hit(e.global_position, hit_fx_flags, e, (ent["vel"] as Vector2))

		if bool(ent.get("reaction_catalyst", false)) and (ent["elements"] as Array).is_empty() and (_sim_time - float(ent.get("last_catalyst_t", -9.0))) >= 0.35:
			ent["last_catalyst_t"] = _sim_time
			_apply_element_to_enemy(e, "fire", ent, enemies)
			_apply_element_to_enemy(e, "oil", ent, enemies)

		_fire_entity_hooks(ent, "on_hit", e, null, enemies)
		if bool(ent.get("standalone_relay", false)):
			_fire_entity_hooks(ent, "on_chain_relay", e, null, enemies)

		if int(ent["bounces_left"]) > 0:
			ent["bounces_left"] = int(ent["bounces_left"]) - 1
			var is_refract := bool(ent.get("precision_refract", false))
			var next_e := _find_nearest_enemy(pos, enemies, 460.0 if is_refract else 320.0, eid)
			if next_e != null:
				ent["vel"] = (next_e.global_position - pos).normalized() * maxf(340.0, (ent["vel"] as Vector2).length() * 1.12)
				if is_refract:
					_add_fx("blink_trail", pos, next_e.global_position, 6.0, Color.html("#7CE8FF"), 0.24, 3.8)
			else:
				ent["vel"] = -(ent["vel"] as Vector2) * 1.08
			_fire_entity_hooks(ent, "on_bounce", e, null, enemies)
		elif int(ent["pierce_left"]) > 0:
			ent["pierce_left"] = int(ent["pierce_left"]) - 1
		elif str(ent["carrier_id"]) != "car_satellite":
			_fire_entity_hooks(ent, "on_land", e, null, enemies)
			_fire_entity_hooks(ent, "on_expire", e, null, enemies)
			ent["alive"] = false
			break


func _deal_damage_to_enemy(e: Enemy, amount: float, source: Dictionary, enemies: Array) -> void:
	if e == null or not is_instance_valid(e) or not e.is_alive():
		return
	var st := _get_enemy_state(e)
	var mult := float(st.get("fragile_mult", 1.0)) * (1.0 + float(st.get("armor_shred", 0.0)))
	var final_dmg := maxf(1.0, amount * mult)
	_this_cast_hit_or_killed = true
	var was_alive := e.is_alive()
	var hit_dir := Vector2.ZERO
	if not source.is_empty():
		var vel_v: Variant = source.get("vel", Vector2.ZERO)
		if vel_v is Vector2 and (vel_v as Vector2).length_squared() > 0.01:
			hit_dir = (vel_v as Vector2).normalized()
		else:
			var pos_v: Variant = source.get("pos", null)
			if pos_v is Vector2:
				var d := e.global_position - (pos_v as Vector2)
				if d.length_squared() > 0.01:
					hit_dir = d.normalized()
	if hit_dir.length_squared() < 0.01 and player != null and is_instance_valid(player):
		var dp := e.global_position - player.global_position
		if dp.length_squared() > 0.01:
			hit_dir = dp.normalized()
	var eid_hit := e.get_instance_id()
	var want_popup := int(_enemy_popup_frame.get(eid_hit, -1)) != _frame_counter
	if want_popup:
		_enemy_popup_frame[eid_hit] = _frame_counter
	e.receive_hit(final_dmg, want_popup, hit_dir, 0.0)
	if was_alive and not e.is_alive():
		_fire_entity_hooks(source, "on_kill", e, e, enemies)
		if _enemy_has_comp(st, "dmg_corpse_spread") or (not source.is_empty() and _entity_has_comp(source, "dmg_corpse_spread")):
			_trigger_aoe_damage(e.global_position, 135.0, 32.0, 180.0, Color.html("#7CFF6B"), source, enemies)
		if _enemy_has_comp(st, "meta_contagion") or (not source.is_empty() and _entity_has_comp(source, "meta_contagion")):
			_spread_contagion(e, source, enemies)


func _apply_element_to_enemy(e: Enemy, elem: String, source: Dictionary, enemies: Array) -> void:
	if elem.is_empty() or e == null or not is_instance_valid(e) or not e.is_alive():
		return
	var st := _get_enemy_state(e)
	var elems: Dictionary = st["elements"]
	var had_other := false
	var other_key := ""
	for k in elems.keys():
		if str(k) != elem:
			had_other = true
			other_key = str(k)
			break
	elems[elem] = 3.5

	match elem:
		"fire":
			e.apply_burn(12.0, 3.0)
		"ice":
			e.apply_slow(0.55, 2.5)
			e.apply_freeze(0.65)
		"poison":
			e.apply_poison(10.0, 3.5)
		"volt":
			_trigger_chain_jump(e.global_position, 2, 160.0, 14.0, source, enemies, e)
		"oil":
			e.apply_slow(0.7, 3.5)
		"acid":
			st["armor_shred"] = minf(1.5, float(st["armor_shred"]) + 0.3)
		"heavy":
			e.apply_slow(0.45, 2.8)
			st["heavy_timer"] = 2.8
		"charm":
			e.apply_charm(3.0)
		"fragile":
			st["fragile_mult"] = minf(2.5, float(st["fragile_mult"]) + 0.35)

	# 元素反应触发
	if had_other:
		elems.erase(other_key)
		var r_dmg := 38.0
		if (elem == "fire" and other_key == "oil") or (elem == "oil" and other_key == "fire"):
			r_dmg = 64.0
		_trigger_aoe_damage(e.global_position, 115.0, r_dmg, 200.0, Color.html("#FFD24A"), source, enemies)
		_fire_entity_hooks(source, "on_reaction", e, null, enemies)


func _fire_entity_hooks(ent: Dictionary, event: String, hit_enemy: Enemy, killed_enemy: Enemy, enemies: Array) -> void:
	if ent.is_empty():
		return
	# R2-6: meta_if_hit_or_kill 在首次命中或击杀时重跑该段非元编程负载一次
	if (event == "on_hit" or event == "on_kill") and not bool(ent.get("if_hit_or_kill_done", true)):
		ent["if_hit_or_kill_done"] = true
		var rerun_payload: Array = ent.get("if_hit_or_kill_payload", [])
		if not rerun_payload.is_empty() and int(ent.get("depth", 0)) < max_recursion_depth:
			var rtarget: Array = [{"type": "enemy", "ref": hit_enemy}] if (hit_enemy != null and is_instance_valid(hit_enemy) and hit_enemy.is_alive()) else ([{"type": "entity", "ref": ent}] if bool(ent.get("alive", false)) else [])
			if not rtarget.is_empty():
				_apply_cards_to_hosts(rerun_payload, rtarget, ent, enemies, int(ent.get("depth", 0)) + 1)
	var hooks: Array = ent.get("hooks", [])
	if hooks.is_empty():
		return
	var pulse_power_mult := 1.0
	if event == "on_pulse":
		var elapsed := _sim_time - float(ent.get("last_pulse_time", -999.0))
		if elapsed < HOOK_PULSE_MIN_INTERVAL:
			ent["pulse_suppressed_count"] = int(ent.get("pulse_suppressed_count", 0)) + 1
			ent["pulse_accum_mult"] = minf(8.0, float(ent.get("pulse_accum_mult", 1.0)) + 1.0)
			return
		ent["last_pulse_time"] = _sim_time
		pulse_power_mult = float(ent.get("pulse_accum_mult", 1.0))
		ent["pulse_accum_mult"] = 1.0
		ent["pulse_suppressed_count"] = 0
	var fired_any_non_relay := false
	for hb in hooks:
		if str(hb.get("event", "")) != event:
			continue
		if _events_this_sec >= max_events_per_sec or _events_this_frame >= MAX_EVENTS_PER_FRAME:
			return
		_events_this_sec += 1
		_events_this_frame += 1
		if event != "on_chain_relay":
			fired_any_non_relay = true
		if str(hb.get("hook_id", "")) == "hook_echo" and _scheduled.size() < 64:
			_scheduled.append({"time": _sim_time + 0.65, "kind": "echo_hook", "hb": hb, "source": ent, "trigger_pos": ent["pos"]})
		_execute_hook_binding(hb, ent, hit_enemy, killed_enemy, enemies, pulse_power_mult)
	# R2-4: 任意前序钩子触发时，向同宿主上的 hook_relay (on_chain_relay) 广播一次（带防递归保护）
	if fired_any_non_relay and event != "on_chain_relay" and _relay_depth < 1:
		_relay_depth += 1
		_fire_entity_hooks(ent, "on_chain_relay", hit_enemy, killed_enemy, enemies)
		_relay_depth -= 1


func _execute_hook_binding(hb: Dictionary, source: Dictionary, hit_enemy: Enemy, killed_enemy: Enemy, enemies: Array, extra_power_mult: float = 1.0) -> void:
	var depth := int(hb.get("depth", 0))
	if depth >= max_recursion_depth:
		return
	var sel := str(hb.get("host_selector", ""))
	if sel.is_empty():
		sel = InfiniteFirepowerShakerRuntime.smart_default_host(str(hb.get("event", "")), hit_enemy != null and is_instance_valid(hit_enemy) and hit_enemy.is_alive())
	var targets := _resolve_hosts(sel, source, hit_enemy, killed_enemy, false, enemies)
	var payload: Array = hb.get("payload", [])
	var event := str(hb.get("event", "on_hit"))
	var hook_kind := event.trim_prefix("on_")
	var payload_slots: Array = []
	if runtime != null:
		var cards: Array = payload.duplicate()
		var host := str(hb.get("host_selector", ""))
		if not host.is_empty():
			cards.push_front(host)
		var raw: Array = runtime.current_product.get("raw_slots", [])
		var source_slots: Array = source.get("source_slots", [])
		payload_slots = runtime.slots_for_cards(cards, source_slots if not source_slots.is_empty() else raw)
		# 旧杯残留弹体只高亮当前杯中仍对应的同名槽位
		if not source_slots.is_empty() and source_slots != raw:
			payload_slots = runtime.slots_for_cards(cards, raw) if not raw.is_empty() else []
		if _hook_ui_emits_this_frame < MAX_HOOK_UI_EMITS_PER_FRAME:
			_hook_ui_emits_this_frame += 1
			runtime.hook_triggered.emit(hook_kind, payload_slots)
			hook_triggered.emit(hook_kind, payload_slots)
	_trigger_hook_standalone_effect(str(hb.get("hook_id", "")), source, hit_enemy, killed_enemy, enemies, extra_power_mult, payload.is_empty())
	if not payload.is_empty():
		_apply_cards_to_hosts(payload, targets, source, enemies, depth + 1, extra_power_mult, sel)


func _trigger_random_airdrop(source: Dictionary, applied_cards: Array[String], enemies: Array, depth: int) -> void:
	var alive_list: Array[Enemy] = []
	for e in enemies:
		if is_instance_valid(e) and (e as Enemy).is_alive():
			alive_list.append(e)
	if alive_list.is_empty():
		return
	var picks: Array[Enemy] = []
	var pool := alive_list.duplicate()
	for _k in range(mini(2, pool.size())):
		var idx := _rng.randi_range(0, pool.size() - 1)
		picks.append(pool[idx])
		pool.remove_at(idx)
	var drop_targets: Array = []
	for target_e in picks:
		var epos := target_e.global_position
		_add_fx("lob_target", epos, epos, 58.0, Color.html("#FFB84D"), 0.35, 3.5)
		var drop_routed_3d := false
		if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
			drop_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", epos, 72.0, 1, -1, 0.25))
		if not drop_routed_3d:
			_add_fx("slam_wave", epos, epos, 72.0, Color.html("#FF7A45"), 0.30, 4.0)
		_deal_damage_to_enemy(target_e, 26.0, source, enemies)
		drop_targets.append({"type": "enemy", "ref": target_e})
	if not applied_cards.is_empty() and not drop_targets.is_empty():
		_apply_cards_to_hosts(applied_cards, drop_targets, source, enemies, depth + 1, 1.0, "meta_random_host")


func _trigger_hook_standalone_effect(hook_id: String, source: Dictionary, hit_enemy: Enemy, killed_enemy: Enemy, enemies: Array, power_mult: float, deal_aoe: bool = true) -> void:
	var pos: Vector2 = source.get("pos", Vector2.ZERO)
	if killed_enemy != null and is_instance_valid(killed_enemy):
		pos = killed_enemy.global_position
	elif hit_enemy != null and is_instance_valid(hit_enemy):
		pos = hit_enemy.global_position
	var pm := clampf(power_mult, 0.5, 4.0)
	var fx_col := Color.html("#FFD24A")
	var fx_rad := 56.0
	var fx_style := "pulse"
	var base_dmg := 12.0 * pm
	match hook_id:
		"hook_spawn":
			fx_col = Color.html("#8CE8FF")
			fx_rad = 58.0
			fx_style = "muzzle_burst"
			base_dmg = 12.0 * pm
		"hook_timer":
			fx_col = Color.html("#FFB84D")
			fx_rad = 78.0
			fx_style = "timed_nova"
			base_dmg = 18.0 * pm
		"hook_pulse":
			fx_col = Color.html("#7CE8FF")
			fx_rad = 64.0
			fx_style = "cadence_ring"
			base_dmg = 10.0 * pm
		"hook_distance":
			fx_col = Color.html("#9BE8AE")
			fx_rad = 52.0
			fx_style = "trail_spark"
			base_dmg = 11.0 * pm
		"hook_hit":
			fx_col = Color.html("#FF6B9D")
			fx_rad = 66.0
			fx_style = "impact_pop"
			base_dmg = 14.0 * pm
		"hook_land":
			fx_col = Color.html("#FFA25B")
			fx_rad = 84.0
			fx_style = "land_splash"
			base_dmg = 18.0 * pm
		"hook_bounce":
			fx_col = Color.html("#66E0FF")
			fx_rad = 68.0
			fx_style = "ricochet_pop"
			base_dmg = 14.0 * pm
		"hook_midpoint":
			fx_col = Color.html("#C59BFF")
			fx_rad = 80.0
			fx_style = "midpoint_wave"
			base_dmg = 16.0 * pm
		"hook_kill":
			fx_col = Color.html("#FF4F6D")
			fx_rad = 105.0
			fx_style = "kill_burst"
			base_dmg = 24.0 * pm
		"hook_expire":
			fx_col = Color.html("#FF8B5E")
			fx_rad = 88.0
			fx_style = "expire_splash"
			base_dmg = 18.0 * pm
		"hook_reaction":
			fx_col = Color.html("#FFE43B")
			fx_rad = 94.0
			fx_style = "reaction_surge"
			base_dmg = 20.0 * pm
		"hook_echo":
			fx_col = Color.html("#CDB6FF")
			fx_rad = 82.0
			fx_style = "echo_afterimage"
			base_dmg = 18.0 * pm
		"hook_proximity":
			fx_col = Color.html("#FF7A45")
			fx_rad = 92.0
			fx_style = "proximity_zap"
			base_dmg = 15.0 * pm
		"hook_relay":
			fx_col = Color.html("#5CFFB3")
			fx_rad = 74.0
			fx_style = "relay_arc"
			base_dmg = 14.0 * pm
		_:
			return
	var fx := _add_fx("hook_pulse", pos, pos, fx_rad, fx_col, 0.28, 3.6)
	if not fx.is_empty():
		fx["style"] = fx_style
	if deal_aoe and _aoe_calls_this_frame < mini(3, MAX_AOE_CALLS_PER_FRAME):
		_aoe_calls_this_frame += 1
		var hit_cap := 0
		for e in _query_enemies_in_radius(pos, fx_rad, enemies):
			if hit_cap >= 6:
				break
			if not is_instance_valid(e) or not (e as Enemy).is_alive():
				continue
			var sr := fx_rad + (e as Enemy).radius
			if (e as Enemy).global_position.distance_squared_to(pos) <= sr * sr:
				hit_cap += 1
				_deal_damage_to_enemy(e, base_dmg, source, enemies)


func _spread_contagion(origin_enemy: Enemy, source: Dictionary, enemies: Array, contagion_depth: int = -1) -> void:
	if origin_enemy == null or not is_instance_valid(origin_enemy):
		return
	if not source.is_empty():
		if int(source.get("_contagion_frame", -1)) == _frame_counter:
			return
		source["_contagion_frame"] = _frame_counter
	var st := _get_enemy_state(origin_enemy)
	var cur_depth := contagion_depth if contagion_depth >= 0 else int(st.get("contagion_depth", 0))
	if cur_depth >= MAX_CONTAGION_DEPTH:
		return
	var elems: Dictionary = st.get("elements", {})
	var comps: Array = st.get("components", [])
	if elems.is_empty() and comps.is_empty():
		return
	var next_depth := cur_depth + 1
	var oid := origin_enemy.get_instance_id()
	var spread_count := 0
	for other in _query_enemies_in_radius(origin_enemy.global_position, 180.0, enemies):
		if spread_count >= 3:
			break
		if not is_instance_valid(other) or not (other as Enemy).is_alive() or (other as Enemy).get_instance_id() == oid:
			continue
		if (other as Enemy).global_position.distance_squared_to(origin_enemy.global_position) > 180.0 * 180.0:
			continue
		var ost := _get_enemy_state(other)
		if int(ost.get("contagion_depth", 0)) >= MAX_CONTAGION_DEPTH:
			continue
		spread_count += 1
		ost["contagion_depth"] = maxi(int(ost.get("contagion_depth", 0)), next_depth)
		for ek in elems.keys():
			_apply_element_to_enemy(other, str(ek), source, enemies)
		var ocomps: Array = ost["components"]
		for c in comps:
			if ocomps.size() < max_attached_components_per_host:
				ocomps.append((c as Dictionary).duplicate(true))


func _trigger_aoe_damage(center: Vector2, radius: float, damage: float, knockback: float, color: Color, source: Dictionary, enemies: Array, spawn_fx: bool = true) -> Dictionary:
	var aoe_cap := 2 if enemies.size() > 40 else MAX_AOE_CALLS_PER_FRAME
	if _aoe_calls_this_frame >= aoe_cap:
		return {}
	_aoe_calls_this_frame += 1
	var hit_fx: Dictionary = {}
	var candidates := _query_enemies_in_radius(center, radius, enemies)
	if spawn_fx:
		var aoe_routed_3d := false
		if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("spawn_shockwave_3d"):
			var sw_style := 1 if (color.r > 0.72 and color.g < 0.50) else 0
			aoe_routed_3d = bool(liquid_field.call("spawn_shockwave_3d", center, radius, sw_style, -1, 0.35))
		if aoe_routed_3d:
			_emit_liquid_splash(center, Vector2.RIGHT, 320.0, clampf(radius * 0.22, 10.0, 28.0), source, null)
		else:
			hit_fx = _add_fx("ring", center, center, radius, color, 0.28, 4.0, true)
			if not hit_fx.is_empty():
				hit_fx["hit_pct"] = 100
				_emit_liquid_splash(center, Vector2.RIGHT, 320.0, clampf(radius * 0.22, 10.0, 28.0), source, null)
	var near_r := 24.0
	var best_d := INF
	for e in candidates:
		if not is_instance_valid(e) or not (e as Enemy).is_alive():
			continue
		var d: Vector2 = (e as Enemy).global_position - center
		var er: float = (e as Enemy).radius
		var sum_r: float = radius + er
		var d2: float = d.length_squared()
		if d2 < best_d:
			best_d = d2
			near_r = maxf(10.0, er)
		if d2 <= sum_r * sum_r:
			if knockback > 0.0 and d2 > 0.25:
				var dist := sqrt(d2)
				var falloff := 1.0 - 0.35 * clampf(dist / maxf(1.0, sum_r), 0.0, 1.0)
				var max_push := 96.0 if knockback >= 280.0 else 64.0
				var push_mul := 0.22 if knockback >= 280.0 else 0.14
				e.global_position += (d / dist) * minf(max_push, knockback * push_mul) * falloff
			_deal_damage_to_enemy(e, damage, source, enemies)
	if not hit_fx.is_empty():
		hit_fx["hit_r"] = near_r * 2.7
	if knockback >= 280.0:
		_trigger_capped_camera_shake(knockback >= 420.0)
	return hit_fx


func _trigger_capped_camera_shake(big: bool) -> void:
	if (_sim_time - _last_bomb_shake_time) < BOMB_SHAKE_COOLDOWN:
		return
	_last_bomb_shake_time = _sim_time
	bomb_shake_count += 1
	var run := get_parent()
	if run != null:
		var p := run.get_parent()
		if p != null and p.get("perspective_stage") != null:
			var stage: Variant = p.get("perspective_stage")
			if is_instance_valid(stage):
				if big and stage.has_method("trigger_bomb_shake"):
					stage.call("trigger_bomb_shake", 1.0)
				elif stage.has_method("_trigger_screen_shake"):
					stage.call("_trigger_screen_shake", big)


func _trigger_chain_jump(origin: Vector2, jumps: int, max_range: float, damage: float, source: Dictionary, enemies: Array, exclude_enemy: Enemy = null) -> void:
	if _chain_calls_this_frame >= MAX_CHAIN_CALLS_PER_FRAME:
		return
	_chain_calls_this_frame += 1
	var visited: Dictionary = {}
	if exclude_enemy != null and is_instance_valid(exclude_enemy):
		visited[exclude_enemy.get_instance_id()] = true
	var cur := origin
	var max_r2 := max_range * max_range
	for _j in range(jumps):
		var best: Enemy = null
		var best_d2 := max_r2
		for e in _query_enemies_in_radius(cur, max_range, enemies):
			if not is_instance_valid(e) or not (e as Enemy).is_alive():
				continue
			var eid: int = (e as Enemy).get_instance_id()
			if visited.has(eid):
				continue
			var d2: float = (e as Enemy).global_position.distance_squared_to(cur)
			if d2 <= best_d2:
				best_d2 = d2
				best = e
		if best == null:
			break
		visited[best.get_instance_id()] = true
		var bolt_fx := _add_fx("lightning", cur, best.global_position, 4.0, Color.html("#FFE43B"), 0.24, 3.2)
		if not bolt_fx.is_empty():
			bolt_fx["seed"] = _rng.randi()
			bolt_fx["core_color"] = Color.html("#FFFDE0")
		_deal_damage_to_enemy(best, damage, source, enemies)
		# #4: 链式跳跃触发 hook_relay (on_chain_relay)
		_fire_entity_hooks(source, "on_chain_relay", best, null, enemies)
		cur = best.global_position


func _step_enemy_states(delta: float, enemies: Array) -> void:
	var alive_ids: Dictionary = {}
	for e in enemies:
		alive_ids[e.get_instance_id()] = e
	var dead_keys: Array = []
	for k in _enemy_states.keys():
		if not alive_ids.has(k):
			dead_keys.append(k)
	for k in dead_keys:
		_enemy_states.erase(k)

	for k in _enemy_states.keys():
		var e: Enemy = alive_ids[k]
		var st: Dictionary = _enemy_states[k]
		if float(st["stun_timer"]) > 0.0:
			st["stun_timer"] = maxf(0.0, float(st["stun_timer"]) - delta)
			e.apply_freeze(0.12)
		var elems: Dictionary = st["elements"]
		var expired_e: Array = []
		for ek in elems.keys():
			elems[ek] = float(elems[ek]) - delta
			if float(elems[ek]) <= 0.0:
				expired_e.append(ek)
		for ek in expired_e:
			elems.erase(ek)

		# #3: 每帧结算附着在敌人身上的组件（活体黑洞、绞肉力场、延时引爆、留痕等）并清理过期组件
		var comps: Array = st["components"]
		if not comps.is_empty():
			var host_pos := e.global_position
			var host_id := e.get_instance_id()
			var kept_comps: Array = []
			for comp in comps:
				var cdict: Dictionary = comp
				var life := float(cdict.get("life", 3.0)) - delta
				cdict["life"] = life
				var cid := str(cdict.get("id", ""))
				var cp: Dictionary = cdict.get("params", {})
				var pm := float(cdict.get("power_mult", 1.0))
				match cid:
					"force_attract":
						if _force_scans_this_frame < MAX_FORCE_SCANS_PER_FRAME:
							_force_scans_this_frame += 1
							var r := float(cp.get("radius", 200.0))
							var r2 := r * r
							var pull := float(cp.get("strength", 240.0)) * pm * delta
							for oe in _query_enemies_in_radius(host_pos, r, enemies):
								if not is_instance_valid(oe) or not (oe as Enemy).is_alive() or (oe as Enemy).get_instance_id() == host_id:
									continue
								var d: Vector2 = host_pos - (oe as Enemy).global_position
								var d2: float = d.length_squared()
								if d2 > 64.0 and d2 <= r2:
									var dist: float = sqrt(d2)
									(oe as Enemy).global_position += (d / dist) * minf(dist - 8.0, pull)
					"force_repel":
						if _force_scans_this_frame < MAX_FORCE_SCANS_PER_FRAME:
							_force_scans_this_frame += 1
							var r := float(cp.get("radius", 170.0))
							var r2 := r * r
							var push := float(cp.get("strength", 260.0)) * pm * delta
							for oe in _query_enemies_in_radius(host_pos, r, enemies):
								if not is_instance_valid(oe) or not (oe as Enemy).is_alive() or (oe as Enemy).get_instance_id() == host_id:
									continue
								var d: Vector2 = (oe as Enemy).global_position - host_pos
								var d2: float = d.length_squared()
								if d2 > 1.0 and d2 <= r2:
									(oe as Enemy).global_position += (d / sqrt(d2)) * push
					"force_vortex":
						if _force_scans_this_frame < MAX_FORCE_SCANS_PER_FRAME:
							_force_scans_this_frame += 1
							var r := float(cp.get("radius", 210.0))
							var r2 := r * r
							var pull := 160.0 * pm * delta
							for oe in _query_enemies_in_radius(host_pos, r, enemies):
								if not is_instance_valid(oe) or not (oe as Enemy).is_alive() or (oe as Enemy).get_instance_id() == host_id:
									continue
								var d: Vector2 = host_pos - (oe as Enemy).global_position
								var d2: float = d.length_squared()
								if d2 > 64.0 and d2 <= r2:
									var n: Vector2 = d / sqrt(d2)
									var tang := Vector2(-n.y, n.x)
									(oe as Enemy).global_position += (n * 0.55 + tang * 0.85) * pull
					"dmg_grind_field":
						cdict["timer"] = float(cdict.get("timer", 0.2)) - delta
						if float(cdict["timer"]) <= 0.0 and _enemy_comp_ticks_this_frame < MAX_ENEMY_COMP_TICKS_PER_FRAME:
							_enemy_comp_ticks_this_frame += 1
							cdict["timer"] = 0.24
							var r := float(cp.get("radius", 110.0))
							_add_fx("grind_field", host_pos, host_pos, r, Color.html("#FF1A38"), 0.24, 3.2)
							for oe in _query_enemies_in_radius(host_pos, r, enemies):
								var sum_r: float = r + (oe as Enemy).radius
								if (oe as Enemy).global_position.distance_squared_to(host_pos) <= sum_r * sum_r:
									_deal_damage_to_enemy(oe, float(cp.get("damage_per_tick", 14.0)) * pm, {}, enemies)
					"dmg_delayed_detonate":
						var dd_r_e := float(cp.get("radius", 150.0))
						if life <= 0.0:
							_emit_effect_hit(host_pos, LiquidFxProfile.FX_BOMB, null)
							_trigger_aoe_damage(host_pos, dd_r_e, float(cp.get("damage", 58.0)) * pm, 280.0, Color.html("#FF7A1A"), {}, enemies, false)
					"dmg_trail_paint":
						cdict["timer"] = float(cdict.get("timer", 0.25)) - delta
						if float(cdict["timer"]) <= 0.0 and _enemy_comp_ticks_this_frame < MAX_ENEMY_COMP_TICKS_PER_FRAME:
							_enemy_comp_ticks_this_frame += 1
							cdict["timer"] = 0.25
							var tp_er := float(cp.get("radius", 64.0))
							var tp_ee := _pick_enemy_element(elems)
							var tp_efx := _add_fx("element_pool", host_pos, host_pos, tp_er, _element_pool_color(tp_ee, Color.html("#90F9E4")), 0.72, 3.0)
							if not tp_efx.is_empty():
								tp_efx["element"] = tp_ee
							_trigger_aoe_damage(host_pos, tp_er, float(cp.get("damage", 14.0)) * pm, 0.0, Color.html("#FFB199"), {}, enemies, false)
				if life > 0.0:
					kept_comps.append(cdict)
			st["components"] = kept_comps


func _get_enemy_state(e: Enemy) -> Dictionary:
	var eid: int = (e as Enemy).get_instance_id()
	if not _enemy_states.has(eid):
		_enemy_states[eid] = {
			"elements": {},
			"components": [],
			"stun_timer": 0.0,
			"armor_shred": 0.0,
			"fragile_mult": 1.0,
			"heavy_timer": 0.0,
			"contagion_depth": 0,
		}
	return _enemy_states[eid]


func _entity_has_comp(ent: Dictionary, cid: String) -> bool:
	var cset: Variant = ent.get("_comp_set", null)
	if cset != null:
		return (cset as Dictionary).has(cid)
	for c in ent.get("components", []):
		if str(c["id"]) == cid:
			return true
	return false


func _enemy_has_comp(st: Dictionary, cid: String) -> bool:
	for c in st.get("components", []):
		if str(c["id"]) == cid:
			return true
	return false


func _target_pos(target: Dictionary) -> Vector2:
	var ttype := str(target["type"])
	if ttype == "entity":
		return (target["ref"] as Dictionary)["pos"]
	if ttype == "enemy" or ttype == "cat":
		var n: Node2D = target["ref"]
		if n != null and is_instance_valid(n):
			return n.global_position
	return player.global_position if player != null else Vector2.ZERO


func _get_alive_enemies() -> Array:
	if enemies_provider.is_valid():
		var arr: Variant = enemies_provider.call()
		if typeof(arr) == TYPE_ARRAY:
			var out: Array = []
			for e in arr:
				if e != null and is_instance_valid(e) and e.is_alive():
					out.append(e)
			return out
	return []


func _find_nearest_enemy(origin: Vector2, enemies: Array, max_dist: float = 99999.0, skip_id: int = -1) -> Enemy:
	var best: Enemy = null
	var best_d2 := max_dist * max_dist
	if max_dist <= 520.0 and not _enemy_grid_used_keys.is_empty():
		var inv_cell := 1.0 / GRID_CELL_SIZE
		var min_x := int(floor((origin.x - max_dist) * inv_cell))
		var max_x := int(floor((origin.x + max_dist) * inv_cell))
		var min_y := int(floor((origin.y - max_dist) * inv_cell))
		var max_y := int(floor((origin.y + max_dist) * inv_cell))
		for cx in range(min_x, max_x + 1):
			var x_shift: int = cx << 20
			for cy in range(min_y, max_y + 1):
				var bucket: Variant = _enemy_grid.get(x_shift | (cy & 0xFFFFF), null)
				if bucket == null:
					continue
				for e in (bucket as Array):
					if not is_instance_valid(e) or not (e as Enemy).is_alive():
						continue
					if skip_id != -1 and (e as Enemy).get_instance_id() == skip_id:
						continue
					var d2: float = (e as Enemy).global_position.distance_squared_to(origin)
					if d2 < best_d2:
						best_d2 = d2
						best = e
		return best
	for e in enemies:
		if not is_instance_valid(e) or not e.is_alive():
			continue
		if skip_id != -1 and e.get_instance_id() == skip_id:
			continue
		var d2: float = (e as Enemy).global_position.distance_squared_to(origin)
		if d2 < best_d2:
			best_d2 = d2
			best = e
	return best


func _point_to_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _acquire_bullet_node() -> Bullet:
	while not _bullet_node_pool.is_empty():
		var pooled: Bullet = _bullet_node_pool.pop_back()
		if pooled != null and is_instance_valid(pooled) and pooled.get_parent() == bullet_container:
			pooled._spent = false
			pooled._landing = false
			pooled._age = 0.0
			pooled.visible = true
			pooled.set_meta("visual_y_offset", 0.0)
			pooled.set_meta("fx_scale", 1.0)
			pooled.set_meta("charge_ratio", 0.0)
			pooled.set_meta("lob_height", 0.0)
			pooled.set_meta("lob_progress", 0.0)
			pooled.set_meta("sky_drop_height", 0.0)
			pooled.set_meta("sky_drop_progress", 0.0)
			return pooled
	return Bullet.new()


func _free_entity_node(ent: Dictionary) -> void:
	var b_node: Variant = ent.get("node", null)
	if b_node != null and is_instance_valid(b_node):
		if b_node is Bullet and bullet_container != null and is_instance_valid(bullet_container) and (b_node as Node).get_parent() == bullet_container and _bullet_node_pool.size() < BULLET_NODE_POOL_MAX:
			var b := b_node as Bullet
			b._spent = true
			b._landing = false
			b.visible = false
			b.global_position = Vector2(-99999.0, -99999.0)
			b.set_physics_process(false)
			b.monitoring = false
			b.monitorable = false
			b.set_meta("visual_y_offset", 0.0)
			b.set_meta("fx_scale", 1.0)
			b.set_meta("charge_ratio", 0.0)
			b.set_meta("lob_height", 0.0)
			b.set_meta("lob_progress", 0.0)
			b.set_meta("sky_drop_height", 0.0)
			b.set_meta("sky_drop_progress", 0.0)
			_bullet_node_pool.append(b)
		else:
			(b_node as Node).queue_free()
	ent["node"] = null


func get_fx_cap() -> int:
	return int(FX_CAP_BY_QUALITY.get(GameSettings.get_quality(), 10))


func is_world_pos_visible(world_pos: Vector2, margin_px: float = SCREEN_CULL_MARGIN_PX) -> bool:
	if not is_inside_tree():
		return true
	var vp := get_viewport()
	if vp == null:
		return true
	var rect := vp.get_visible_rect()
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return true
	var sp := vp.get_canvas_transform() * world_pos
	return sp.x >= -margin_px and sp.x <= rect.size.x + margin_px and sp.y >= -margin_px and sp.y <= rect.size.y + margin_px


func get_active_bullet_count() -> int:
	var count := 0
	for ent in _entities:
		if bool(ent.get("alive", false)) and ent.get("node", null) != null:
			count += 1
	return count


func get_vfx_lod_level() -> int:
	return _vfx_lod_level


func _sync_vfx_lod() -> void:
	var qrev := GameSettings.get_quality_revision()
	if qrev != _lod_quality_rev:
		_lod_quality_rev = qrev
		var prof := GameSettings.get_quality_profile()
		_lod1_bullets = int(prof.get("lod1_bullets", VFX_LOD_MED_BULLETS))
		_lod2_bullets = int(prof.get("lod2_bullets", VFX_LOD_HIGH_BULLETS))
	var n := get_active_bullet_count()
	var lod := 0
	if n > _lod2_bullets:
		lod = 2
	elif n > _lod1_bullets:
		lod = 1
	if lod != _vfx_lod_level:
		_vfx_lod_level = lod
		if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.has_method("set_vfx_lod_level"):
			liquid_field.call("set_vfx_lod_level", lod)


static func _is_radial_fx_kind(kind: String) -> bool:
	return kind == "ring" or kind == "lob_target" or kind == "slam_wave" or kind == "hook_pulse" or kind == "force_attract" or kind == "force_repel" or kind == "force_vortex" or kind == "grind_field" or kind == "element_pool" or kind == "delayed_detonate"


static func _pick_entity_element(ent: Dictionary) -> String:
	var elems: Array = ent.get("elements", [])
	for el in elems:
		var s := str(el)
		if s == "fire" or s == "burn" or s == "elem_fire":
			return "fire"
		elif s == "ice" or s == "freeze" or s == "elem_ice":
			return "ice"
		elif s == "poison" or s == "toxic" or s == "elem_poison":
			return "poison"
	for comp in ent.get("components", []):
		var cid := str((comp as Dictionary).get("id", ""))
		if cid == "elem_fire":
			return "fire"
		elif cid == "elem_ice":
			return "ice"
		elif cid == "elem_poison":
			return "poison"
	var lfx: Dictionary = ent.get("liquid_fx", {})
	var fl := int(lfx.get("fx_flags", 0))
	if (fl & LiquidFxProfile.FX_FIRE) != 0:
		return "fire"
	if (fl & LiquidFxProfile.FX_ICE) != 0:
		return "ice"
	if (fl & LiquidFxProfile.FX_POISON) != 0:
		return "poison"
	return "paint"


static func _pick_enemy_element(elems: Dictionary) -> String:
	if elems.has("fire") or elems.has("burn"):
		return "fire"
	if elems.has("ice") or elems.has("freeze"):
		return "ice"
	if elems.has("poison") or elems.has("toxic"):
		return "poison"
	return "paint"


static func _element_pool_color(elem: String, fallback: Color) -> Color:
	match elem:
		"fire":
			return Color.html("#FF1A38")
		"ice":
			return Color.html("#90F9E4")
		"poison":
			return Color.html("#A5FF75")
	return fallback


func _add_fx(kind: String, pos: Vector2, pos2: Vector2, radius: float, color: Color, life: float, width: float, is_print_hit: bool = false) -> Dictionary:
	# 屏幕外纯视觉特效裁剪（不改变任何伤害/碰撞逻辑）
	if _is_radial_fx_kind(kind):
		if not is_world_pos_visible(pos, SCREEN_CULL_MARGIN_PX + radius):
			culled_fx_count += 1
			return {}
	elif not is_world_pos_visible(pos, SCREEN_CULL_MARGIN_PX) and not is_world_pos_visible(pos2, SCREEN_CULL_MARGIN_PX):
		culled_fx_count += 1
		return {}
	# 重叠特效去重合并：同一时间窗 + 半径阈值内的同语义特效合并，avoid overdraw bursts.
	if kind == "ring" or kind == "slam_wave" or kind == "force_attract" or kind == "force_repel" or kind == "force_vortex" or kind == "grind_field" or kind == "element_pool":
		for existing in _fx_list:
			if str(existing.get("kind", "")) != kind:
				continue
			if bool(existing.get("print_hit", false)) != is_print_hit:
				continue
			if float(existing.get("age", 1.0)) > VFX_DEDUP_WINDOW:
				continue
			var merge_dist := maxf(VFX_DEDUP_MIN_DIST, minf(float(existing.get("radius", 0.0)), radius) * 0.45)
			if (existing["pos"] as Vector2).distance_squared_to(pos) <= merge_dist * merge_dist:
				existing["radius"] = maxf(float(existing["radius"]), radius)
				existing["width"] = minf(8.0, maxf(float(existing["width"]), width) + 0.35)
				existing["life"] = maxf(float(existing["life"]), life)
				existing["merge_count"] = int(existing.get("merge_count", 1)) + 1
				vfx_dedup_merged_count += 1
				return existing
		# 高密度同屏对非首帧命中圈做固定抽样节流。
		if _vfx_lod_level >= 2:
			_vfx_high_lod_sample_counter += 1
			if (_vfx_high_lod_sample_counter & 1) == 1 and not _fx_list.is_empty():
				return _fx_list[_fx_list.size() - 1]
	var prof: Dictionary = GameSettings.get_quality_profile()
	var tier_fx := mini(get_fx_cap(), maxi(1, int(prof.get("max_engine_fx", 10))))
	var max_fx := tier_fx if _vfx_lod_level == 0 else (maxi(6, int(round(float(tier_fx) * 0.75))) if _vfx_lod_level == 1 else maxi(5, tier_fx / 2))
	max_fx = mini(max_fx, tier_fx)
	while _fx_list.size() >= max_fx:
		var evict := 0
		for ei in range(_fx_list.size()):
			if str(_fx_list[ei].get("kind", "")) != "delayed_detonate":
				evict = ei
				break
		_fx_list.remove_at(evict)
	var entry := {
		"kind": kind,
		"pos": pos,
		"pos2": pos2,
		"radius": radius,
		"color": color,
		"life": life,
		"age": 0.0,
		"width": width,
		"print_hit": is_print_hit,
		"merge_count": 1,
	}
	_fx_list.append(entry)
	return entry


func _step_fx(delta: float) -> void:
	_sync_vfx_lod()
	if _fx_list.is_empty():
		return
	var kept: Array[Dictionary] = []
	for fx in _fx_list:
		fx["age"] = float(fx["age"]) + delta
		if float(fx["age"]) < float(fx["life"]):
			kept.append(fx)
	_fx_list = kept
	if liquid_field == null or not is_instance_valid(liquid_field) or not liquid_field.perspective_overlay_active():
		queue_redraw()


func _draw() -> void:
	# 3D 透视叠加层激活时由 BulletLiquidField 统一绘制，避免双份重复绘制与多余 Draw Calls
	if liquid_field != null and is_instance_valid(liquid_field) and liquid_field.perspective_overlay_active():
		return
	for fx in _fx_list:
		var kind := str(fx["kind"])
		var p1: Vector2 = fx["pos"]
		if _is_radial_fx_kind(kind):
			if not is_world_pos_visible(p1, SCREEN_CULL_MARGIN_PX + float(fx["radius"])):
				continue
		else:
			var p2: Vector2 = fx["pos2"]
			if not is_world_pos_visible(p1, SCREEN_CULL_MARGIN_PX) and not is_world_pos_visible(p2, SCREEN_CULL_MARGIN_PX):
				continue
		var t := clampf(float(fx["age"]) / maxf(0.01, float(fx["life"])), 0.0, 1.0)
		var c: Color = fx["color"]
		c.a = (1.0 - t) * 0.85
		if kind == "ring" and bool(fx.get("print_hit", false)):
			_draw_print_hit(to_local(p1), float(fx.get("hit_r", 64.0)), t, int(fx.get("hit_pct", 100)), 1.0)
		elif kind == "ring":
			var r := float(fx["radius"]) * lerpf(0.35, 1.05, t)
			draw_arc(to_local(p1), r, 0.0, TAU, 24, c, float(fx["width"]), false)
		elif kind == "lob_target":
			var r := float(fx["radius"]) * lerpf(1.05, 0.85, t)
			draw_arc(to_local(p1), r, 0.0, TAU, 24, c, float(fx["width"]), false)
			draw_arc(to_local(p1), r * 0.45, 0.0, TAU, 16, Color(c.r, c.g, c.b, c.a * 0.65), maxf(1.5, float(fx["width"]) * 0.6), false)
		elif kind == "slam_wave":
			var r := float(fx["radius"]) * lerpf(0.25, 1.08, t)
			draw_arc(to_local(p1), r, 0.0, TAU, 28, c, float(fx["width"]), false)
			draw_arc(to_local(p1), r * 0.68, 0.0, TAU, 20, Color(1.0, 0.96, 0.88, c.a * 0.75), maxf(1.5, float(fx["width"]) * 0.55), false)
		elif kind == "hook_pulse":
			var r := float(fx["radius"]) * lerpf(0.32, 1.02, t)
			draw_arc(to_local(p1), r, 0.0, TAU, 20, c, float(fx["width"]), false)
		elif kind == "blink_trail":
			draw_line(to_local(p1), to_local(fx["pos2"]), c, float(fx["width"]) * (1.0 - 0.45 * t), false)
			draw_circle(to_local(fx["pos2"]), 5.0 * (1.0 - t), c)
		elif kind == "beam":
			draw_line(to_local(p1), to_local(fx["pos2"]), c, float(fx["width"]) * (1.0 - 0.5 * t), false)
		elif kind == "lightning":
			_draw_lightning_arc(to_local(p1), to_local(fx["pos2"]), c, float(fx["width"]), t, int(fx.get("seed", 1)))


func _draw_lightning_arc(a: Vector2, b: Vector2, col: Color, width: float, t: float, seed_val: int) -> void:
	var ab := b - a
	var dist := ab.length()
	if dist < 2.0:
		return
	var perp := Vector2(-ab.y, ab.x) / dist
	var alpha := clampf((1.0 - t) * 1.15, 0.0, 1.0)
	var segs := clampi(int(round(dist / 26.0)), 4, 7)
	var flicker := int(floor(t * 6.0))
	var pts := PackedVector2Array()
	pts.append(a)
	var amp := clampf(dist * 0.14, 7.0, 22.0)
	for i in range(1, segs):
		var u := float(i) / float(segs)
		var h := sin(float(seed_val * 17 + i * 31 + flicker * 13) * 1.37)
		var side := 1.0 if ((i + flicker) % 2 == 0) else -1.0
		var jitter := (side * 0.55 + h * 0.45) * amp * sin(u * PI)
		pts.append(a.lerp(b, u) + perp * jitter)
	pts.append(b)
	var w := maxf(1.2, width * (1.0 - 0.4 * t))
	var glow := Color(1.0, 0.72, 0.05, alpha * 0.42)
	var main_c := Color(col.r, col.g, col.b, alpha * 0.96)
	var core_c := Color(1.0, 0.99, 0.88, alpha)
	draw_polyline(pts, glow, w * 2.4, false)
	draw_polyline(pts, main_c, w, false)
	draw_polyline(pts, core_c, maxf(1.0, w * 0.45), false)
	# 1-2 forked thin branches crawling off middle vertices
	var branch_count := 2 if segs >= 5 else 1
	for bi in range(branch_count):
		var vi := clampi(1 + bi * 2, 1, pts.size() - 2)
		var start_p := pts[vi]
		var b_dir := (ab / dist).rotated((0.55 if bi % 2 == 0 else -0.62) + sin(float(seed_val + bi * 19 + flicker)) * 0.22)
		var b_len := dist * (0.24 + 0.08 * float(bi % 2))
		var mid_p := start_p + b_dir * (b_len * 0.52) + perp * (6.0 if bi % 2 == 0 else -6.0)
		var end_p := start_p + b_dir * b_len
		var bpts := PackedVector2Array([start_p, mid_p, end_p])
		draw_polyline(bpts, Color(col.r, col.g, col.b, alpha * 0.82), maxf(1.0, w * 0.58), false)
		draw_polyline(bpts, Color(1.0, 0.99, 0.88, alpha * 0.78), maxf(0.8, w * 0.28), false)


const PRINT_BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]


## v5 compact HIT ring: charcoal ink ring, outer radial Bayer 4x4 dither band
## (4px grains), one crimson Y2K star on the rim, inverted mono "HIT · xxx%".
func _draw_print_hit(c: Vector2, hit_r: float, t: float, pct: int, alpha: float) -> void:
	var hit_cols := _print_hit_colors()
	var ink_rgb: Color = hit_cols["ring"]
	var ink := Color(ink_rgb.r, ink_rgb.g, ink_rgb.b, alpha * (1.0 - smoothstep(0.55, 1.0, t)))
	var star_rgb: Color = hit_cols["star"]
	var label_rgb: Color = hit_cols["label"]
	var label_box: Color = hit_cols["label_box"]
	var grow := lerpf(0.72, 1.0, 1.0 - pow(1.0 - clampf(t * 3.0, 0.0, 1.0), 2.0))
	var r := hit_r * grow
	var band := 30.0
	var grain := 4.0
	var outer := r + band
	var x := c.x - outer
	var fade_step := 1.0 - smoothstep(0.5, 1.0, t)
	while x < c.x + outer:
		var y := c.y - outer
		while y < c.y + outer:
			var pc := Vector2(x + grain * 0.5, y + grain * 0.5)
			var d := pc.distance_to(c)
			if d > r + 1.0 and d < outer:
				var dens := 1.0 - (d - r) / band
				var gx := int(floor(pc.x / grain))
				var gy := int(floor(pc.y / grain))
				var th := (float(PRINT_BAYER[(gx % 4 + 4) % 4 + ((gy % 4 + 4) % 4) * 4]) + 0.5) / 16.0
				if th < dens * fade_step:
					draw_rect(Rect2(Vector2(x, y), Vector2(grain, grain)), ink)
			y += grain
		x += grain
	draw_arc(c, r, 0.0, TAU, 48, ink, 3.5, false)
	# Crimson four-point star on the right rim.
	var sc := c + Vector2(r + band * 0.35, band * 0.15)
	var sr := 11.0 * (1.0 - 0.4 * t)
	var star := PackedVector2Array()
	for i in 8:
		var a := -PI * 0.5 + float(i) * PI * 0.25
		var rr := sr if i % 2 == 0 else sr * 0.26
		star.append(sc + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(star, Color(star_rgb.r, star_rgb.g, star_rgb.b, ink.a))
	# Inverted monospace-style label hugging the upper-right rim.
	var font := ThemeDB.fallback_font
	var text := "HIT · %d%%" % pct
	var fs := 15
	var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var lp := c + Vector2(r * 0.55, -r - band * 0.55 - ts.y)
	var box := Rect2(lp - Vector2(5, 2), ts + Vector2(10, 6))
	draw_rect(box, Color(label_box.r, label_box.g, label_box.b, ink.a))
	draw_string(font, Vector2(lp.x, lp.y + ts.y - 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(label_rgb.r, label_rgb.g, label_rgb.b, ink.a))


## Runtime hit-ring palette. Default hit_ring (#D33A3D) keeps the original look:
## charcoal ink ring + Bayer band, crimson star, inverted ink label with surface text.
## A custom hit_ring recolours the main ring, Bayer band, star and label.
static func _print_hit_colors() -> Dictionary:
	var ink := IFUITheme.palette_color("ink", IFUITheme.INK)
	var surf := IFUITheme.palette_color("surface", IFUITheme.SURFACE)
	var hit := IFUITheme.palette_color("hit_ring", IFUITheme.CRIMSON)
	var warm: Dictionary = ThemePalette.PRESETS["warm_paper"]
	var ink_legacy := ink.to_html(false) == str(warm["ink"]).trim_prefix("#").to_lower()
	var surf_default := surf.to_html(false) == IFUITheme.SURFACE.to_html(false)
	var ring_ink := Color(0.180, 0.180, 0.180) if ink_legacy else ink
	var label_text := Color(0.988, 1.0, 1.0) if surf_default else surf
	if hit.to_html(false) == str(warm["hit_ring"]).trim_prefix("#").to_lower():
		return {"ring": ring_ink, "star": Color(0.827, 0.227, 0.239), "label_box": ring_ink, "label": label_text}
	if hit.to_html(false) == IFUITheme.CRIMSON.to_html(false):
		return {"ring": ring_ink, "star": hit, "label_box": ring_ink, "label": label_text}
	return {"ring": hit, "star": hit, "label_box": hit, "label": label_text}
