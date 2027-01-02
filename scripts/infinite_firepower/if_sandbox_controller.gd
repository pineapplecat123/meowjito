extends Node
class_name IFSandboxController

## 新 95 卡无限火力沙盘核心控制层。
## 负责：10 槽自由编排（增/删/换序/清空/随机）、锁杯（锁住后不自动重摇，编辑即时重编译开火）、
## 4 套一键预设、靶场刷怪（木桩 / 10 / 30 / 80）、定身、清怪、清 DPS、猫猫无敌、
## 实时遥测（FPS / 5s 滑动 DPS / 弹数 / 怪数）以及一键回正式局。
## UI 由 Cylinder 的 IFSandboxUI 负责，本控制器只通过其公开信号与 setter 对接。

signal sandbox_entered()
signal sandbox_exited
signal return_to_main_menu_requested()
signal slots_changed(slots: Array)
signal cup_lock_changed(locked: bool)
signal spawn_mode_changed(mode_id: String)

const SandboxUIScript = preload("res://scripts/infinite_firepower/if_sandbox_ui.gd")

const SLOT_COUNT := 10
const DUMMY_HP := 999999.0
const DUMMY_VISUAL_ID := "day_tin_beetle"
const DPS_WINDOW_SEC := 5.0
const TARGET_ZONE_RADIUS := 380.0
const SPAWN_MIN_RADIUS := 150.0
const SPAWN_MAX_RADIUS := 345.0
const SANDBOX_UI_LAYER := 30
const TELEMETRY_INTERVAL := 0.1

const PRESET_SINGLE_CARD := "single_card"
const PRESET_REWORK_23 := "rework_23"
const PRESET_STRESS_00 := "stress_00"
const PRESET_RANDOM_10 := "random_10"

## 极限压力#00：Round-3 极限档最毒的一杯（分裂 + 环形 + 螺旋 + 弹射 + 连锁引爆 + 超新星 + 双倍循环）
const STRESS_00_CUP: Array[String] = [
	"car_linear", "geo_ring", "geo_spiral", "geo_split", "kin_pinball",
	"hook_bounce", "hook_hit", "dmg_delayed_detonate", "fin_super_nuke", "meta_loop_2x",
]

const SPAWN_COUNTS := {"wave_10": 10, "wave_30": 30, "wave_80": 80}

var run: Node = null
var ui: Control = null
var ui_layer: CanvasLayer = null

var active: bool = false
var slots: Array[String] = []
## 沙盘默认锁杯：编辑好的杯不会被自动重摇覆盖，方便反复测单卡 / 指定 combo。
var cup_locked: bool = true
var enemies_frozen: bool = false
var spawn_mode: String = "dummy"
var single_card_cursor: int = 0

var _rng := RandomNumberGenerator.new()
var _damage_events: Array[Vector2] = [] ## (time_sec, damage)
var _clock: float = 0.0
var _telemetry_accum: float = 0.0
var _saved_spawner_enabled: bool = true
var _saved_runtime_locked: bool = false
var _frozen_prev_immobile: Dictionary = {} ## instance_id -> bool
var _sandbox_spawned: Array = []


func _init() -> void:
	name = "IFSandboxController"
	slots.resize(SLOT_COUNT)
	for i in range(SLOT_COUNT):
		slots[i] = ""
	_rng.randomize()
	set_process(false)


func setup(p_run: Node) -> void:
	run = p_run


# ---------------------------------------------------------------- enter / exit

func enter_sandbox() -> void:
	if active or run == null:
		return
	if not bool(run.get("infinite_firepower_mode")):
		run.call("enter_infinite_firepower")
	if run.get("if_runtime") == null or run.get("if_engine") == null or run.get("if_spawner") == null:
		return
	active = true
	Enemy.sandbox_damage_hook = _on_enemy_damaged
	run.set("sandbox_mode", true)
	_set_stage_sandbox_flag(true)

	var rt: Object = run.get("if_runtime")
	_saved_runtime_locked = bool(rt.get("cup_locked"))
	var spawner: Object = run.get("if_spawner")
	_saved_spawner_enabled = bool(spawner.get("enabled"))
	spawner.set("enabled", false)
	_clear_all_enemies()

	var player: Object = run.get("_player")
	if player != null and is_instance_valid(player):
		player.set("sandbox_invincible", true)
		player.set("hp", player.get("max_hp"))

	# 初始杯：沿用当前正式局的杯，方便直接接着测
	var cur: Array = rt.get("current_cup")
	for i in range(SLOT_COUNT):
		slots[i] = str(cur[i].get("card_id", "")) if i < cur.size() else ""
	cup_locked = true
	enemies_frozen = false
	spawn_mode = "dummy"
	reset_dps()
	_apply_cup_to_runtime(false)

	_build_ui()
	var if_ui: Object = run.get("if_ui")
	if if_ui != null and is_instance_valid(if_ui):
		(if_ui as CanvasLayer).visible = false
	_sync_ui_full()
	spawn_dummy()
	# 若进沙盘前正式局升级三选一已打开，先收起并解除暂停（pending 保留，回正式局再弹）
	if if_ui != null and is_instance_valid(if_ui) and bool(if_ui.get("level_up_open")) and if_ui.has_method("close_level_up_choices"):
		if_ui.call("close_level_up_choices")
	if run.has_method("_sync_pause"):
		run.call("_sync_pause")
	set_process(true)
	sandbox_entered.emit()


func cleanup_for_main_menu() -> void:
	active = false
	Enemy.sandbox_damage_hook = Callable()
	set_process(false)
	_damage_events.clear()
	if ui_layer != null and is_instance_valid(ui_layer):
		ui_layer.queue_free()
	ui_layer = null
	ui = null


func exit_sandbox() -> void:
	if not active:
		return
	active = false
	Enemy.sandbox_damage_hook = Callable()
	set_process(false)
	_clear_all_enemies()
	_unfreeze_all()
	enemies_frozen = false

	var rt: Object = run.get("if_runtime")
	if rt != null:
		rt.set("cup_locked", _saved_runtime_locked)
		rt.call("draw_new_cup")
	var spawner: Object = run.get("if_spawner")
	if spawner != null and is_instance_valid(spawner):
		spawner.set("enabled", _saved_spawner_enabled)
		if _saved_spawner_enabled and int(spawner.call("alive_count")) == 0:
			spawner.call("spawn_initial_wave", 5)
	var engine: Object = run.get("if_engine")
	if engine != null and is_instance_valid(engine):
		engine.call("clear_all")
	var player: Object = run.get("_player")
	if player != null and is_instance_valid(player):
		player.set("sandbox_invincible", false)
		player.set("hp", player.get("max_hp"))

	if ui_layer != null and is_instance_valid(ui_layer):
		ui_layer.queue_free()
	ui_layer = null
	ui = null
	var if_ui: Object = run.get("if_ui")
	if if_ui != null and is_instance_valid(if_ui):
		(if_ui as CanvasLayer).visible = true
	run.set("sandbox_mode", false)
	_set_stage_sandbox_flag(false)
	if run.get("if_pending_level_ups") != null and int(run.get("if_pending_level_ups")) > 0 and run.has_method("_open_next_if_level_up"):
		run.call("_open_next_if_level_up")
	_damage_events.clear()
	sandbox_exited.emit()


func _set_stage_sandbox_flag(v: bool) -> void:
	var cg: Object = run.get("cloud_ground")
	if cg != null and is_instance_valid(cg):
		cg.set("sandbox_mode", v)
	var ps: Object = run.get("perspective_stage")
	if ps != null and is_instance_valid(ps):
		ps.set("sandbox_mode", v)


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "IFSandboxLayer"
	ui_layer.layer = SANDBOX_UI_LAYER
	run.add_child(ui_layer)
	ui = SandboxUIScript.new()
	ui_layer.add_child(ui)
	ui.call("set_catalog", run.get("if_catalog"))
	var ring: Object = ui.get("range_ring")
	if ring != null:
		ring.call("bind_world", run.get("_player"), run.get("perspective_stage"))
		ring.set("range_radius_px", TARGET_ZONE_RADIUS)

	ui.connect("exit_to_normal_requested", exit_sandbox)
	ui.connect("return_to_main_menu_requested", func() -> void: return_to_main_menu_requested.emit())
	ui.connect("slot_add_requested", func(card_id: String, preferred: int) -> void: add_card(card_id, preferred))
	ui.connect("slot_remove_requested", remove_slot)
	ui.connect("slot_swap_requested", swap_slots)
	ui.connect("clear_slots_requested", clear_slots)
	ui.connect("lock_cup_toggled", set_cup_locked)
	ui.connect("random_10_requested", randomize_cup)
	ui.connect("preset_requested", apply_preset)
	ui.connect("spawn_mode_requested", set_spawn_mode)
	ui.connect("freeze_enemies_toggled", set_enemies_frozen)
	ui.connect("clear_enemies_requested", clear_enemies)
	ui.connect("reset_dps_requested", reset_dps)


func _sync_ui_full() -> void:
	if ui == null:
		return
	ui.call("set_cup_locked", cup_locked, false)
	ui.call("set_enemies_frozen", enemies_frozen)
	ui.call("set_active_spawn_mode", spawn_mode)
	_sync_ui_slots(false)


func _sync_ui_slots(shuffle_fx: bool) -> void:
	if ui == null:
		return
	var rt: Object = run.get("if_runtime")
	var summary := str(rt.call("get_cocktail_logic_summary")) if rt != null else ""
	ui.call("set_slots", slots, summary, shuffle_fx)


# ---------------------------------------------------------------- cup editing

func _first_empty_slot() -> int:
	for i in range(SLOT_COUNT):
		if slots[i].is_empty():
			return i
	return -1


func add_card(card_id: String, preferred_slot: int = -1) -> int:
	if not active or not _is_valid_card(card_id):
		return -1
	var target := -1
	if preferred_slot >= 0 and preferred_slot < SLOT_COUNT and slots[preferred_slot].is_empty():
		target = preferred_slot
	else:
		target = _first_empty_slot()
	if target < 0:
		return -1
	slots[target] = card_id
	_apply_cup_to_runtime(false)
	_sync_ui_slots(false)
	slots_changed.emit(slots.duplicate())
	return target


func remove_slot(slot_index: int) -> void:
	if not active or slot_index < 0 or slot_index >= SLOT_COUNT:
		return
	slots[slot_index] = ""
	_apply_cup_to_runtime(false)
	_sync_ui_slots(false)
	slots_changed.emit(slots.duplicate())


func swap_slots(from_slot: int, to_slot: int) -> void:
	if not active:
		return
	if from_slot < 0 or to_slot < 0 or from_slot >= SLOT_COUNT or to_slot >= SLOT_COUNT or from_slot == to_slot:
		return
	var tmp := slots[from_slot]
	slots[from_slot] = slots[to_slot]
	slots[to_slot] = tmp
	_apply_cup_to_runtime(false)
	_sync_ui_slots(false)
	slots_changed.emit(slots.duplicate())


func clear_slots() -> void:
	if not active:
		return
	for i in range(SLOT_COUNT):
		slots[i] = ""
	_apply_cup_to_runtime(false)
	_sync_ui_slots(false)
	slots_changed.emit(slots.duplicate())


func set_slots(card_ids: Array, shuffle_fx: bool = true) -> void:
	for i in range(SLOT_COUNT):
		var cid := str(card_ids[i]) if i < card_ids.size() else ""
		slots[i] = cid if _is_valid_card(cid) else ""
	_apply_cup_to_runtime(false)
	_sync_ui_slots(shuffle_fx)
	slots_changed.emit(slots.duplicate())


func randomize_cup() -> void:
	if not active:
		return
	var ids := _all_card_ids()
	if ids.is_empty():
		return
	var pick: Array = []
	for _i in range(SLOT_COUNT):
		pick.append(ids[_rng.randi_range(0, ids.size() - 1)])
	set_slots(pick, true)


func set_cup_locked(locked: bool) -> void:
	cup_locked = locked
	var rt: Object = run.get("if_runtime") if run != null else null
	if rt != null:
		rt.set("cup_locked", locked)
	if ui != null:
		ui.call("set_cup_locked", locked, false)
	cup_lock_changed.emit(locked)


func apply_preset(preset_id: String) -> void:
	if not active:
		return
	match preset_id:
		PRESET_SINGLE_CARD:
			isolate_single_card()
		PRESET_REWORK_23:
			# 23 张重做专页：打开抽屉方便挑卡，并切换筛选（再点一次回到 95 卡总览）
			if ui != null:
				if not bool(ui.get("drawer_open")):
					ui.call("set_drawer_open", true, false)
				ui.call("set_rework_only", not bool(ui.get("rework_only")))
		PRESET_STRESS_00:
			set_slots(STRESS_00_CUP, true)
			if spawn_mode != "wave_80":
				set_spawn_mode("wave_80")
		PRESET_RANDOM_10:
			randomize_cup()


## 单卡隔离：只保留第 1 张非空卡（全空则取目录第 1 张），其余槽清空。
func isolate_single_card(card_id: String = "") -> void:
	var keep := card_id
	if keep.is_empty():
		for s in slots:
			if not s.is_empty():
				keep = s
				break
	if keep.is_empty():
		var ids := _all_card_ids()
		keep = ids[0] if not ids.is_empty() else ""
	var next: Array = [keep]
	set_slots(next, true)


func filled_slot_ids() -> Array[String]:
	var out: Array[String] = []
	for s in slots:
		if not s.is_empty():
			out.append(s)
	return out


func _apply_cup_to_runtime(_unused: bool) -> void:
	var rt: Object = run.get("if_runtime")
	if rt == null:
		return
	rt.set("cup_locked", cup_locked)
	var ids := filled_slot_ids()
	rt.call("set_cup_cards", ids)
	var engine: Object = run.get("if_engine")
	if engine != null and is_instance_valid(engine) and engine.has_method("sandbox_refresh_cup_fx"):
		engine.call("sandbox_refresh_cup_fx")


func _is_valid_card(card_id: String) -> bool:
	if card_id.is_empty():
		return false
	var cat: Object = run.get("if_catalog") if run != null else null
	return cat != null and bool(cat.call("has_item", card_id))


func _all_card_ids() -> Array[String]:
	var out: Array[String] = []
	var cat: Object = run.get("if_catalog")
	if cat == null:
		return out
	for cid in cat.get("item_order"):
		out.append(str(cid))
	return out


# ---------------------------------------------------------------- range spawner

func set_spawn_mode(mode_id: String) -> void:
	if not active:
		return
	spawn_mode = mode_id
	if ui != null:
		ui.call("set_active_spawn_mode", mode_id)
	if mode_id == "dummy":
		spawn_dummy()
	elif SPAWN_COUNTS.has(mode_id):
		spawn_wave(int(SPAWN_COUNTS[mode_id]))
	spawn_mode_changed.emit(mode_id)


func _clear_all_enemies() -> void:
	var spawner: Object = run.get("if_spawner")
	if spawner == null or not is_instance_valid(spawner):
		return
	for e in spawner.call("get_alive_enemies"):
		if e != null and is_instance_valid(e):
			(e as Node).queue_free()
	var alive: Variant = spawner.get("_alive")
	if alive is Array:
		(alive as Array).clear()
	_sandbox_spawned.clear()
	_frozen_prev_immobile.clear()


func clear_enemies() -> void:
	if not active:
		return
	_clear_all_enemies()
	var engine: Object = run.get("if_engine")
	if engine != null and is_instance_valid(engine):
		engine.call("clear_all")


func spawn_dummy() -> Enemy:
	if not active:
		return null
	_clear_all_enemies()
	var player: Node2D = run.get("_player")
	var container: Node = run.get("_entities")
	var spawner: Object = run.get("if_spawner")
	if player == null or container == null or spawner == null:
		return null
	var e := Enemy.new()
	e.name = "SandboxDummy"
	e.setup_training_dummy(run.get("balance"), player, player.global_position + Vector2(0, -220), DUMMY_HP)
	# 借用目录怪贴图，保证 3D 透视舞台上木桩清晰可见（数值仍是木桩：不动、不攻击、999,999 HP）
	e.enemy_id = DUMMY_VISUAL_ID
	e.enemy_name = "木桩"
	e.tier = "normal"
	e.set_meta("sandbox_dummy", true)
	e.set_meta("xp_value", 0)
	container.add_child(e)
	(spawner.get("_alive") as Array).append(e)
	_sandbox_spawned.append(e)
	return e


func spawn_wave(count: int) -> int:
	if not active:
		return 0
	_clear_all_enemies()
	var spawner: Object = run.get("if_spawner")
	var player: Node2D = run.get("_player")
	if spawner == null or player == null:
		return 0
	var roster := _sandbox_roster()
	var spawned := 0
	for i in range(count):
		var forced := ""
		if not roster.is_empty():
			forced = str(roster[i % roster.size()].get("id", ""))
		var e: Enemy = spawner.call("spawn_one_for_level", 1, forced, 0)
		if e == null:
			continue
		# 均匀铺在 380px 索敌圈内（黄金角螺旋），保证全部可被索敌
		var t := (float(i) + 0.5) / float(maxi(1, count))
		var rad := lerpf(SPAWN_MIN_RADIUS, SPAWN_MAX_RADIUS, sqrt(t))
		var ang := float(i) * 2.399963 + _rng.randf_range(-0.15, 0.15)
		e.global_position = player.global_position + Vector2.from_angle(ang) * rad
		e.set_meta("sandbox_enemy", true)
		if enemies_frozen:
			_freeze_enemy(e)
		_sandbox_spawned.append(e)
		spawned += 1
	return spawned


func _sandbox_roster() -> Array:
	var out: Array = []
	var cat: Object = run.get("if_catalog")
	if cat == null:
		return out
	for row in cat.get("enemy_roster"):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if bool(row.get("is_boss_event", false)):
			continue
		if str(row.get("catalog_tier", "normal")) != "normal":
			continue
		out.append(row)
	return out


func set_enemies_frozen(frozen: bool) -> void:
	enemies_frozen = frozen
	if ui != null:
		ui.call("set_enemies_frozen", frozen)
	if frozen:
		for e in _alive_enemies():
			_freeze_enemy(e)
	else:
		_unfreeze_all()


func _freeze_enemy(e: Object) -> void:
	if e == null or not is_instance_valid(e):
		return
	var id := (e as Object).get_instance_id()
	if not _frozen_prev_immobile.has(id):
		_frozen_prev_immobile[id] = bool(e.get("immobile"))
	e.set("immobile", true)
	e.set("velocity", Vector2.ZERO)


func _unfreeze_all() -> void:
	for e in _alive_enemies():
		var id := (e as Object).get_instance_id()
		if _frozen_prev_immobile.has(id):
			e.set("immobile", bool(_frozen_prev_immobile[id]))
	_frozen_prev_immobile.clear()


func _alive_enemies() -> Array:
	var spawner: Object = run.get("if_spawner") if run != null else null
	if spawner == null or not is_instance_valid(spawner):
		return []
	return spawner.call("get_alive_enemies")


func sandbox_dummy() -> Enemy:
	for e in _alive_enemies():
		if e != null and is_instance_valid(e) and bool((e as Object).get_meta("sandbox_dummy", false)):
			return e
	return null


# ---------------------------------------------------------------- telemetry

func reset_dps() -> void:
	_damage_events.clear()
	_clock_since_reset = 0.0


func _on_enemy_damaged(amount: float) -> void:
	if active:
		record_damage(amount)


func record_damage(amount: float) -> void:
	if amount > 0.0:
		_damage_events.append(Vector2(_clock, amount))


func get_sliding_dps() -> float:
	var cutoff := _clock - DPS_WINDOW_SEC
	var total := 0.0
	var keep_from := 0
	for i in range(_damage_events.size()):
		if _damage_events[i].x < cutoff:
			keep_from = i + 1
		else:
			total += _damage_events[i].y
	if keep_from > 0:
		_damage_events = _damage_events.slice(keep_from)
	var window := minf(DPS_WINDOW_SEC, maxf(_clock_since_reset, 0.25))
	return total / window


var _clock_since_reset: float = 0.0


func set_telemetry_now() -> void:
	if ui != null:
		ui.call("set_telemetry", Engine.get_frames_per_second(), get_sliding_dps(), get_bullet_count(), get_enemy_count())


func get_bullet_count() -> int:
	var engine: Object = run.get("if_engine") if run != null else null
	if engine == null or not is_instance_valid(engine):
		return 0
	return int(engine.call("get_active_bullet_count"))


func get_enemy_count() -> int:
	var n := 0
	for e in _alive_enemies():
		if e != null and is_instance_valid(e) and not (e as Node).is_queued_for_deletion():
			n += 1
	return n


func _process(delta: float) -> void:
	if not active:
		return
	_clock += delta
	_clock_since_reset += delta
	var player: Object = run.get("_player")
	if player != null and is_instance_valid(player):
		if float(player.get("hp")) < float(player.get("max_hp")):
			player.set("hp", player.get("max_hp"))
	if enemies_frozen:
		for e in _alive_enemies():
			if e != null and is_instance_valid(e) and not bool(e.get("immobile")):
				_freeze_enemy(e)
	_telemetry_accum += delta
	if _telemetry_accum >= TELEMETRY_INTERVAL and ui != null:
		_telemetry_accum = 0.0
		ui.call("set_telemetry", Engine.get_frames_per_second(), get_sliding_dps(), get_bullet_count(), get_enemy_count())
