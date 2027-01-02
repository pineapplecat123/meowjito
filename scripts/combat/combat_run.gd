extends Node2D
class_name CombatRun

## 一场可玩的幸存者循环：小猫调酒器、背包素材、刷怪、HUD、居中摇杆。

var balance: CombatBalance
var inventory: Inventory
var design: DesignCatalog
var deck: AmmoDeck

var _world: Node2D
var _entities: Node2D
var _bullets: Node2D
var _player: Player
var _spawner: EnemySpawner
var _hud_root: Control
var _hud_label: Label
signal return_to_main_menu_requested

var _overlay: Label
var _overlay_menu_btn: Button
var _joystick_anchor: Vector2 = Vector2(0.5, 0.88)
var _joystick: HudJoystick
## 右下角「背包」按钮 + 只读背包面板
var _bag_button: Button
var _bag_panel: PanelContainer
var _bg: ColorRect
var _kills: int = 0
var _running: bool = true
var _drop_rng := RandomNumberGenerator.new()
## 开局三选一（rules.start_shaker_pick）
var _pick_layer: Control
var awaiting_start_pick: bool = false
var awaiting_mode_select: bool = false
## 局内掉到的杯子（解锁记录；v0 不中途换杯）
var unlocked_shakers: Array[String] = []
## Ground drops (walk over to pick up) and the pickup close-up.
var _ground_layer: Node2D
var _showcase: PickupShowcase
## Prop taken off the ground while its close-up is showing; enters the backpack on close.
var _pending_pickup_id: String = ""
var _pending_pickup_pos: Vector2 = Vector2.ZERO
## Sandbox: all props on the ground + one immobile dummy. No wave spawner.
var sandbox_mode: bool = false
var _sandbox_button: Button
var _sandbox_dummy: Enemy
var if_sandbox: IFSandboxController = null
## Sandbox: props taken from the ground, waiting for the player to leave their
## pickup range before a fresh copy respawns in place. Each entry: {"id", "pos"}.
var _bag_delete_button: Button
var _selected_backpack_id: String = ""

## ---- 昼夜循环 + 营地仓储（主玩法；沙盘模式跳过）----
var day_night: DayNightCycle
var camp: CampStorage
var _loot_layer: Node2D
var _bar_zone_center: Vector2 = Vector2(0, 280)
var _bar_zone_radius: float = 160.0
var _bar_marker: Node2D
var _day_hud_extra: Label
var _start_business_button: Button
var _bar_panel_button: Button
var _bar_panel: PanelContainer
var _bar_panel_open: bool = false
var _game_over_kind: String = "" # "" | "victory" | "defeat" | "dead_waiting_restart"
var _dn_hud_accum: float = 0.0
## Cylinder：营地场景 / 炮塔 / 昼夜刷怪
var camp_layout: CampLayout
var turret_system: TurretSystem
var phase_spawner: PhaseSpawner
var cloud_ground: CloudGround
var perspective_stage: PerspectiveStage3D
var _world_2d_occluded_by_3d: bool = false
## 设置按钮 + 设置面板（云效果开关，user://settings.cfg 持久化）
var settings_ui: SettingsUI
var _hud_backdrop: ColorRect
var _bottle_layer: Node2D
var _turret_confirm_button: Button
var _turret_cancel_button: Button
var wine_bottles_spawned: int = 0
const BAR_REVIVE_POS := Vector2(0, 280)

const PICKUP_REACH := 26.0
const SANDBOX_DUMMY_HP := 9999.0
## Where the last enemy died, so harvest bonus drops land there too.
var _last_kill_pos: Vector2 = Vector2.ZERO

## ---- 无限火力模式（v3.5 95 卡 + 10 槽随机抽取 + 19 怪精英 + 吸血鬼幸存者升级）----
var infinite_firepower_mode: bool = false
signal ingredient_tossed(slot_idx: int, item_id: String)
signal cup_shaken(compiled_product: Dictionary, cocktail_name: String, cup_index: int)
signal shot_fired(slot_indices: Array)
signal hook_triggered(hook_kind: String, payload_slots: Array)
signal cup_load_started(cup_index: int)
signal cup_shake_started(cup_index: int)

var if_catalog: InfiniteFirepowerCatalog
var if_runtime: InfiniteFirepowerShakerRuntime
var if_engine: InfiniteFirepowerCombatEngine
var if_spawner: InfiniteFirepowerSpawner
var if_ui: InfiniteFirepowerUI
var if_level: int = 1
var if_xp: int = 0
var if_levels_without_rare_plus: int = 0
var if_pending_level_ups: int = 0
var _if_enemy_catalog: EnemyCatalog
var _if_rng := RandomNumberGenerator.new()
var _if_hud_accum: float = 0.0


## 两段式异步启动用：由 main.gd 在 add_child 前置为 true，按帧切片构建避免主线程单帧长卡顿。
var defer_boot_slices: bool = false
var boot_slices_completed: bool = false
var _boot_reveal_pending: bool = false
var _pre_reveal_spawner_enabled: bool = false
var _pre_reveal_if_spawner_enabled: bool = false
var _pre_reveal_if_engine_enabled: bool = false


func _ready() -> void:
	if defer_boot_slices:
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	_boot_slice_data()
	_boot_slice_world()
	_boot_slice_ui()
	_boot_slice_day_night()
	_boot_slice_start_mode()
	boot_slices_completed = true


func _boot_slice_data() -> void:
	balance = CombatBalance.load_defaults()
	inventory = Inventory.new(ItemCatalog, balance.player_base_stats())
	design = DesignCatalog.new()
	design.reload()
	var load_max := int(balance.get_float("shaker", "load_max", 3.0))
	var bag_max := design.backpack_max() if design else 12
	deck = AmmoDeck.new(load_max, -1, bag_max)
	_drop_rng.randomize()
	_give_starting_ammo()


func _boot_slice_world() -> void:
	_build_world()
	_build_player()
	_build_spawner()


func _boot_slice_ui() -> void:
	_build_ui()
	_build_settings_ui()


func _boot_slice_day_night() -> void:
	_init_day_night_systems()


func _boot_slice_start_mode() -> void:
	_begin_start_pick_if_needed()
	_refresh_hud()


## 分帧构建战斗场景与 3D 场景：每切片间交还主线程一帧，确保加载动效持续 60–120fps。
## 切片完成后暂不激活刷怪/扣血，待加载页开始淡出时由 finish_boot_reveal() 正式恢复。
func run_deferred_boot_slices() -> void:
	if boot_slices_completed or not is_inside_tree():
		return
	_boot_slice_data()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_build_world()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_build_player()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_build_spawner()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_build_ui()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_build_settings_ui()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_boot_slice_day_night()
	await get_tree().process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_boot_slice_start_mode()
	# 加载页还未淡出期间先挂起刷怪与引擎推进，保留 3D 场景首帧预热渲染
	_pre_reveal_spawner_enabled = _spawner.enabled if _spawner != null else false
	_pre_reveal_if_spawner_enabled = if_spawner.enabled if if_spawner != null else false
	_pre_reveal_if_engine_enabled = if_engine.enabled if if_engine != null else false
	if _spawner != null:
		_spawner.enabled = false
	if if_spawner != null:
		if_spawner.enabled = false
	if if_engine != null:
		if_engine.enabled = false
	if settings_ui != null:
		settings_ui.set_floating_button_visible(false)
		settings_ui.set_return_to_main_menu_visible(false)
	_boot_reveal_pending = true
	boot_slices_completed = true
	await get_tree().process_frame


func finish_boot_reveal() -> void:
	if not _boot_reveal_pending:
		return
	_boot_reveal_pending = false
	if awaiting_start_pick:
		awaiting_start_pick = false
		_close_start_pick_layer()
		if not infinite_firepower_mode and not sandbox_mode:
			enter_infinite_firepower()
	visible = true
	if _spawner != null:
		_spawner.enabled = _pre_reveal_spawner_enabled
	if if_spawner != null:
		if_spawner.enabled = _pre_reveal_if_spawner_enabled
	if if_engine != null:
		if_engine.enabled = _pre_reveal_if_engine_enabled
	if settings_ui != null:
		settings_ui.layer = 30
		settings_ui.set_floating_button_visible(not infinite_firepower_mode and not sandbox_mode)
		settings_ui.set_return_to_main_menu_visible(true)
	set_physics_process(true)
	set_process_unhandled_input(true)


func prepare_for_main_menu_teardown() -> void:
	Enemy.sandbox_damage_hook = Callable()
	if if_sandbox != null and is_instance_valid(if_sandbox):
		if_sandbox.cleanup_for_main_menu()
	if settings_ui != null and is_instance_valid(settings_ui):
		settings_ui.close_panel()


func _give_starting_ammo() -> void:
	var arr: Variant = balance.raw.get("starting_ammo", [])
	if typeof(arr) != TYPE_ARRAY or arr.is_empty():
		# 默认给一批 Q1 素材，保证能进摇杯循环
		for id in ["lemon", "blueberry", "ice", "soda", "lemon", "ice"]:
			if design == null or design.has_ingredient(id):
				deck.add_to_backpack(id, 1)
		return
	for entry in arr:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var id := str(entry.get("id", ""))
		var count := int(entry.get("count", 1))
		if id.is_empty() or count <= 0:
			continue
		deck.add_to_backpack(id, count)


func _build_world() -> void:
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	_bg = ColorRect.new()
	_bg.color = Color(0.07, 0.08, 0.12, 1)
	_bg.size = Vector2(8000, 8000)
	_bg.position = Vector2(-4000, -4000)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 纯色底垫在云层下面；营地仍高于云层。
	_bg.z_index = -11
	_world.add_child(_bg)
	cloud_ground = CloudGround.new()
	cloud_ground.name = "CloudGround"
	_world.add_child(cloud_ground)
	# Ground drops sit above the floor but under cats and enemies.
	_ground_layer = Node2D.new()
	_ground_layer.name = "GroundDrops"
	_world.add_child(_ground_layer)
	_loot_layer = Node2D.new()
	_loot_layer.name = "LootDrops"
	_world.add_child(_loot_layer)
	_bottle_layer = Node2D.new()
	_bottle_layer.name = "WineBottles"
	_world.add_child(_bottle_layer)
	_build_bar_zone_marker()
	_entities = Node2D.new()
	_entities.name = "Entities"
	_world.add_child(_entities)
	_bullets = Node2D.new()
	_bullets.name = "Bullets"
	_world.add_child(_bullets)
	var liquid_field := BulletLiquidField.new()
	liquid_field.name = "LiquidField"
	_bullets.add_child(liquid_field)
	# Gameplay always uses the low-overhead liquid bullets (analytic teardrop + sprite batch).
	liquid_field.low_cost_mode = true


func _build_player() -> void:
	_player = Player.new()
	var start_cup := "tin"
	if design:
		start_cup = design.default_shaker_id()
	_player.setup(
		inventory,
		balance,
		_bullets,
		func() -> Array: return _spawner.get_alive_enemies() if _spawner else [],
		deck,
		design,
		start_cup
	)
	_player.global_position = Vector2.ZERO
	_entities.add_child(_player)
	_player.stats_changed.connect(_refresh_hud)
	_player.load_changed.connect(func(_ids: Array) -> void: _refresh_hud())
	_player.died.connect(_on_player_died)
	_player.ingredient_gained.connect(_on_ingredient_gained)
	deck.changed.connect(_refresh_hud)


func _build_spawner() -> void:
	_spawner = EnemySpawner.new()
	var cam: Camera2D = null
	for c in _player.get_children():
		if c is Camera2D:
			cam = c
			break
	_spawner.setup(balance, _player, _entities, cam)
	add_child(_spawner)
	_spawner.enemy_spawned.connect(func(e: Enemy) -> void:
		e.died.connect(func(ee: Enemy) -> void:
			_kills += 1
			_last_kill_pos = ee.global_position
			_try_drop(ee)
			_refresh_hud()
		)
	)


func _try_drop(enemy: Enemy) -> void:
	if design == null or deck == null or enemy == null:
		return
	# 数据驱动怪物（来自 enemy_catalog.json）按表精确掉落材料 / 道具 / 金币 / 酒瓶。
	if not enemy.enemy_id.is_empty() and not enemy.drops_def.is_empty():
		_try_catalog_drop(enemy)
		return
	# 旧版默认怪与独立 WineDemon 掉落逻辑（保留兼容）
	var is_demon := enemy is WineDemon or enemy.has_meta("wine_demon")
	if is_demon:
		var carrying := false
		var drop_pos := enemy.global_position
		if enemy is WineDemon:
			var demon := enemy as WineDemon
			carrying = demon.carrying_bottle
			if carrying:
				demon.carrying_bottle = false
		elif enemy.get("carrying_bottle") == true:
			carrying = true
			enemy.set("carrying_bottle", false)
		if carrying:
			_spawn_wine_bottle_at(drop_pos)
	elif not sandbox_mode and day_night != null and camp != null:
		if day_night.phase == DayNightCycle.Phase.NIGHT:
			grant_gold_drop(1)
		elif day_night.phase == DayNightCycle.Phase.DAY:
			grant_cup_material_drop(1)
	var kind := enemy.tier if enemy.tier != "" else "normal"
	var ids := DropTable.roll_drops(design, kind, _drop_rng)
	var equipped := _player.equipped_shaker_id if _player else ""
	var cup_drop := DropTable.roll_shaker_drop(design, kind, equipped, _drop_rng)
	if cup_drop != "":
		ids.append(cup_drop)
	# harvest：额外一次普通掉落掷骰
	if _player and _player.current_shot_state() != null:
		var chance := _player.current_shot_state().harvest_bonus_chance()
		if chance > 0.0 and _drop_rng.randf() < chance:
			var bonus := DropTable.roll_drops(design, "normal", _drop_rng)
			for b in bonus:
				ids.append(b)
	var spread := 0
	for id in ids:
		if design.has_shaker(id) and not design.has_ingredient(id):
			_unlock_shaker(id)
			continue
		if deck.free_slots() <= 0:
			break
		spawn_ground_pickup(id, _drop_position(enemy, spread))
		spread += 1


func _try_catalog_drop(enemy: Enemy) -> void:
	# 1. 抱酒单位（偷酒飞小鬼 / 跳角恶魔 / 大恶魔 P3）死亡掉酒瓶
	if enemy.carrying_bottle or enemy.carried_bottles > 0:
		var bcount := maxi(1, enemy.carried_bottles)
		enemy.carrying_bottle = false
		enemy.carried_bottles = 0
		for i in bcount:
			_spawn_wine_bottle_at(_drop_position(enemy, i))

	var drp: Dictionary = enemy.drops_def
	# 2. 金币（夜晚恶魔军团）
	var gold_raw: Variant = drp.get("gold", {})
	if typeof(gold_raw) == TYPE_DICTIONARY and camp != null and not sandbox_mode:
		var gmin := int((gold_raw as Dictionary).get("min", 0))
		var gmax := int((gold_raw as Dictionary).get("max", 0))
		if gmax > 0:
			var g := _drop_rng.randi_range(mini(gmin, gmax), maxi(gmin, gmax))
			if g > 0:
				grant_gold_drop(g)

	# 3. 杯子材料（白天野外与七宗罪）
	var mat_raw: Variant = drp.get("cup_material", {})
	if typeof(mat_raw) == TYPE_DICTIONARY and camp != null and not sandbox_mode:
		var m_chance := float((mat_raw as Dictionary).get("chance", 0.0))
		var mmin := int((mat_raw as Dictionary).get("min", 0))
		var mmax := int((mat_raw as Dictionary).get("max", 0))
		if mmax > 0 and _drop_rng.randf() <= m_chance:
			var m := _drop_rng.randi_range(mini(mmin, mmax), maxi(mmin, mmax))
			if m > 0:
				grant_cup_material_drop(m)

	# 4. 道具（按 rarity=common/rare 加权抽素材）+ 暴食化身吐出吃掉的掉落与小怪奖励
	var ids: Array[String] = []
	var prop_raw: Variant = drp.get("prop", {})
	if typeof(prop_raw) == TYPE_DICTIONARY:
		var p_cnt := int((prop_raw as Dictionary).get("count", 0))
		var p_chance := float((prop_raw as Dictionary).get("chance", 0.0))
		var rarity := str((prop_raw as Dictionary).get("rarity", "common"))
		if p_cnt > 0 and rarity != "none" and _drop_rng.randf() <= p_chance:
			var weights := {3: 0.65, 4: 0.35} if rarity == "rare" else {1: 0.55, 2: 0.45}
			for _i in p_cnt:
				var picked := design.pick_ingredient_by_quality(weights, _drop_rng)
				if not picked.is_empty():
					ids.append(picked)
	if not enemy.devoured_props.is_empty():
		for pid in enemy.devoured_props:
			ids.append(pid)
	if enemy.devoured_mob_count > 0:
		for _i in enemy.devoured_mob_count:
			var bonus := design.pick_ingredient_by_quality({2: 0.5, 3: 0.5}, _drop_rng)
			if not bonus.is_empty():
				ids.append(bonus)

	var spread := 0
	for id in ids:
		if deck.free_slots() <= 0:
			break
		spawn_ground_pickup(id, _drop_position(enemy, spread))
		spread += 1


## ---- Ground drops and pickup close-up ----

## Offset drops a little so several from one kill do not stack exactly.
func _drop_position(enemy: Node2D, index: int) -> Vector2:
	var origin := enemy.global_position if enemy != null and is_instance_valid(enemy) else Vector2.ZERO
	return _drop_position_at(origin, 64.0, index)


func _drop_position_at(origin: Vector2, dist: float, index: int) -> Vector2:
	if index <= 0:
		return origin
	var ang := float(index) * 2.4
	return origin + Vector2(cos(ang), sin(ang)) * dist


func spawn_ground_pickup(id: String, pos: Vector2) -> GroundPickup:
	if _ground_layer == null:
		return null
	var p := GroundPickup.new()
	p.name = "GroundPickup"
	p.setup(id)
	_ground_layer.add_child(p)
	p.global_position = pos
	return p


func ground_pickups() -> Array:
	var out: Array = []
	if _ground_layer == null:
		return out
	for c in _ground_layer.get_children():
		if c is GroundPickup and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _physics_process(delta: float) -> void:
	_sync_2d_world_occlusion()
	if infinite_firepower_mode:
		_tick_infinite_firepower(delta)
		return
	_try_pickup_nearby()
	_try_loot_pickup()
	if not sandbox_mode:
		_update_bar_presence()
		_tick_day_night(delta)
		_apply_prep_fence_clamp()
		_try_wine_bottle_pickup()
		_update_turret_preview_follow()


## Walk-over pickup: nearest ground prop within reach opens the close-up.
func _try_pickup_nearby() -> void:
	if pickup_showcase_visible() or awaiting_start_pick:
		return
	if _player == null or not _player.is_alive() or deck == null:
		return
	var reach := _player._radius + PICKUP_REACH
	var best: GroundPickup = null
	var best_d := reach
	for p in ground_pickups():
		var d: float = _player.global_position.distance_to((p as GroundPickup).global_position)
		if d <= best_d:
			best_d = d
			best = p
	if best == null:
		return
	# Backpack full: leave the prop on the ground.
	if deck.free_slots() <= 0:
		return
	_begin_pickup_showcase(best)


func _begin_pickup_showcase(p: GroundPickup) -> void:
	_pending_pickup_id = p.item_id
	_pending_pickup_pos = p.global_position
	p.queue_free()
	_showcase = PickupShowcase.new()
	_showcase.name = "PickupShowcase"
	add_child(_showcase)
	var item_name := design.ingredient_name(_pending_pickup_id) if design else _pending_pickup_id
	_showcase.setup(_pending_pickup_id, item_name, ingredient_effect_text(_pending_pickup_id))
	_showcase.kept.connect(close_pickup_showcase)
	_showcase.discarded.connect(discard_pickup_showcase)
	_sync_pause()


## "Keep": the close-up is over and the prop goes to the backpack draw pile.
func close_pickup_showcase() -> void:
	_finish_pickup_showcase(true)


## "Discard": the prop vanishes. It does not enter the backpack and is not put back.
func discard_pickup_showcase() -> void:
	_finish_pickup_showcase(false)


func _finish_pickup_showcase(keep: bool) -> void:
	if _showcase == null:
		return
	var sc := _showcase
	_showcase = null
	sc.queue_free()
	var id := _pending_pickup_id
	var pos := _pending_pickup_pos
	_pending_pickup_id = ""
	var put_back := false
	if keep and id != "" and deck != null:
		if deck.add_to_backpack(id, 1) > 0:
			if _player:
				_player.ingredient_gained.emit(id)
		else:
			# Filled up meanwhile: put it back on the ground.
			spawn_ground_pickup(id, pos)
			put_back = true
	# Sandbox: after the ground copy is truly gone, queue a fresh one in place.
	# It only respawns once the player has walked out of that spot's pickup range,
	# so standing still never re-triggers the close-up.
	# Stays paused if the backpack panel is still open.
	_sync_pause()
	_refresh_hud()


func pickup_showcase_visible() -> bool:
	return _showcase != null and is_instance_valid(_showcase)


func pickup_showcase() -> PickupShowcase:
	return _showcase


## Same text source as the backpack entries: catalog special, else note.
func ingredient_effect_text(id: String) -> String:
	if design == null:
		return ""
	var d := design.get_ingredient(id)
	var effect := str(d.get("special", ""))
	if effect.is_empty():
		effect = str(d.get("note", ""))
	return effect


func _unlock_shaker(id: String) -> void:
	if not unlocked_shakers.has(id):
		unlocked_shakers.append(id)
	_refresh_hud()


func _on_ingredient_gained(ingredient_id: String) -> void:
	if ingredient_id == "__harvest__":
		# 击杀钩子：再掷一次普通掉落
		if design and deck and deck.free_slots() > 0:
			var ids := DropTable.roll_drops(design, "normal", _drop_rng)
			var spread := 0
			for id in ids:
				if deck.free_slots() <= 0:
					break
				spawn_ground_pickup(id, _drop_position_at(_last_kill_pos, 64.0, spread + 1))
				spread += 1
		_refresh_hud()
		return
	_refresh_hud()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	layer.layer = 5
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_hud_backdrop = ColorRect.new()
	_hud_backdrop.name = "HudBackdrop"
	_hud_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_backdrop.color = Color(0.04, 0.05, 0.09, 0.72)
	_hud_backdrop.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud_backdrop.offset_left = 8
	_hud_backdrop.offset_top = 6
	_hud_backdrop.offset_right = -8
	_hud_backdrop.offset_bottom = 248
	root.add_child(_hud_backdrop)
	_hud_label = Label.new()
	_hud_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud_label.offset_left = 20
	_hud_label.offset_top = 16
	_hud_label.offset_right = -20
	_hud_label.offset_bottom = 280
	_hud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_hud_label, 22)
	root.add_child(_hud_label)

	_overlay = Label.new()
	_overlay.visible = false
	_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_overlay.offset_left = -300
	_overlay.offset_top = -90
	_overlay.offset_right = 300
	_overlay.offset_bottom = 90
	_overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay.text = "你挂了\n点摇杆外任意处或按 R 重开"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_overlay, 36)
	root.add_child(_overlay)

	_overlay_menu_btn = Button.new()
	_overlay_menu_btn.name = "DeathReturnMainMenuButton"
	_overlay_menu_btn.text = "返回主菜单"
	_overlay_menu_btn.visible = false
	_overlay_menu_btn.focus_mode = Control.FOCUS_NONE
	_overlay_menu_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var ob_normal := StyleBoxFlat.new()
	ob_normal.bg_color = ThemePalette.get_color("surface")
	ob_normal.border_color = ThemePalette.get_color("ink")
	ob_normal.set_border_width_all(3)
	ob_normal.set_content_margin_all(10)
	var ob_hover := ob_normal.duplicate() as StyleBoxFlat
	ob_hover.bg_color = ThemePalette.get_color("paper")
	_overlay_menu_btn.add_theme_stylebox_override("normal", ob_normal)
	_overlay_menu_btn.add_theme_stylebox_override("hover", ob_hover)
	_overlay_menu_btn.add_theme_stylebox_override("pressed", ob_hover)
	_overlay_menu_btn.add_theme_stylebox_override("focus", ob_normal)
	for ck in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_overlay_menu_btn.add_theme_color_override(ck, ThemePalette.get_color("ink"))
	UiFont.apply_to_control(_overlay_menu_btn, 26)
	_overlay_menu_btn.pressed.connect(func() -> void:
		return_to_main_menu_requested.emit()
	)
	root.add_child(_overlay_menu_btn)

	_hud_root = root
	_joystick = HudJoystick.new()
	var jx := balance.get_float("joystick", "anchor_x", 0.5)
	var jy := balance.get_float("joystick", "anchor_y", 0.88)
	_joystick_anchor = Vector2(jx, jy)
	_joystick.configure(
		balance.get_float("joystick", "base_radius", 96.0),
		balance.get_float("joystick", "knob_radius", 42.0),
		balance.get_float("joystick", "deadzone", 0.12)
	)
	root.add_child(_joystick)
	_joystick.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_joystick.direction_changed.connect(_on_joystick_dir)
	_build_backpack_ui(root)
	_build_day_night_ui(root)
	root.resized.connect(_layout_hud_controls)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_layout_hud_controls):
		vp.size_changed.connect(_layout_hud_controls)
	_layout_hud_controls()


## Backpack panel: slides in from the right, shows only the draw pile.

const BAG_PANEL_WIDTH := 400.0
const BAG_SLIDE_SECONDS := 0.28

var _bag_open: bool = false
var _bag_tween: Tween
var _bag_box: BagPhysicsBox


func _layout_hud_controls() -> void:
	var vp_sz := ViewportLayout.get_viewport_size(self)
	var safe := ViewportLayout.get_safe_rect(self)
	var safe_left := safe.position.x
	var safe_top := safe.position.y
	var safe_right := maxf(0.0, vp_sz.x - safe.end.x)
	var safe_bottom := maxf(0.0, vp_sz.y - safe.end.y)

	if _hud_backdrop != null:
		_hud_backdrop.offset_left = safe_left + 8.0
		_hud_backdrop.offset_top = safe_top + 6.0
		_hud_backdrop.offset_right = -(safe_right + 8.0)
		_hud_backdrop.offset_bottom = safe_top + 248.0
	if _hud_label != null:
		_hud_label.offset_left = safe_left + 20.0
		_hud_label.offset_top = safe_top + 16.0
		_hud_label.offset_right = -(safe_right + 20.0)
		_hud_label.offset_bottom = safe_top + 280.0
	if _overlay != null:
		var ov_rect := ViewportLayout.clamped_modal_rect(safe, Vector2(600.0, 180.0), Vector2(20.0, 20.0))
		ViewportLayout.apply_rect_offsets(_overlay, ov_rect)
		if _overlay_menu_btn != null:
			var btn_w := 240.0
			var btn_h := 58.0
			var btn_rect := Rect2(
				Vector2(ov_rect.position.x + (ov_rect.size.x - btn_w) * 0.5, ov_rect.end.y + 18.0),
				Vector2(btn_w, btn_h)
			)
			ViewportLayout.apply_rect_offsets(_overlay_menu_btn, btn_rect)
	if _joystick != null:
		var jsz := _joystick.size
		var max_x := maxf(safe.position.x + 8.0, safe.end.x - jsz.x - 8.0)
		var max_y := maxf(safe.position.y + 8.0, safe.end.y - jsz.y - 16.0)
		var jx_px := clampf(safe.position.x + safe.size.x * _joystick_anchor.x - jsz.x * 0.5, safe.position.x + 8.0, max_x)
		var jy_px := clampf(safe.position.y + safe.size.y * _joystick_anchor.y - jsz.y * 0.5, safe.position.y + 8.0, max_y)
		_joystick.position = Vector2(jx_px, jy_px)
	if _bag_button != null:
		_bag_button.offset_left = -(safe_right + 156.0)
		_bag_button.offset_right = -(safe_right + 16.0)
		_bag_button.offset_top = -(safe_bottom + 110.0)
		_bag_button.offset_bottom = -(safe_bottom + 24.0)
	if _sandbox_button != null:
		_sandbox_button.offset_left = safe_left + 16.0
		_sandbox_button.offset_right = safe_left + 156.0
		_sandbox_button.offset_top = -(safe_bottom + 110.0)
		_sandbox_button.offset_bottom = -(safe_bottom + 24.0)
	if _bar_panel_button != null:
		_bar_panel_button.offset_left = safe_left + 170.0
		_bar_panel_button.offset_right = safe_left + 310.0
		_bar_panel_button.offset_top = -(safe_bottom + 110.0)
		_bar_panel_button.offset_bottom = -(safe_bottom + 24.0)
	if _bag_panel != null:
		_bag_panel.offset_top = minf(safe_top + 280.0, safe.position.y + safe.size.y * 0.35)
		_bag_panel.offset_bottom = -(safe_bottom + 124.0)
	if _start_business_button != null:
		var sb_top := minf(safe_top + 280.0, safe.position.y + safe.size.y * 0.35)
		_start_business_button.offset_top = sb_top
		_start_business_button.offset_bottom = sb_top + 70.0
	if _bar_panel != null:
		var bp_h := minf(500.0, maxf(260.0, safe.size.y - 40.0))
		var bp_w := minf(360.0, maxf(240.0, safe.size.x - 24.0))
		_bar_panel.offset_right = -(safe_right + 12.0)
		_bar_panel.offset_left = _bar_panel.offset_right - bp_w
		_bar_panel.offset_top = -bp_h * 0.5
		_bar_panel.offset_bottom = bp_h * 0.5


func _build_backpack_ui(root: Control) -> void:
	_bag_button = Button.new()
	_bag_button.name = "BackpackButton"
	_bag_button.text = "背包"
	_bag_button.focus_mode = Control.FOCUS_NONE
	_bag_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_bag_button.offset_left = -156
	_bag_button.offset_top = -110
	_bag_button.offset_right = -16
	_bag_button.offset_bottom = -24
	_bag_button.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.2, 0.92)
	sb.border_color = Color(1, 1, 1, 0.85)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(18)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = Color(0.26, 0.24, 0.32, 0.96)
	_bag_button.add_theme_stylebox_override("normal", sb)
	_bag_button.add_theme_stylebox_override("hover", sb_hover)
	_bag_button.add_theme_stylebox_override("pressed", sb_hover)
	_bag_button.add_theme_stylebox_override("focus", sb)
	UiFont.apply_to_control(_bag_button, 30)
	root.add_child(_bag_button)
	_bag_button.pressed.connect(toggle_backpack_panel)

	# 开局已固定标准锡杯，不再弹出三选一，沙盘入口改放在左下角。
	_sandbox_button = Button.new()
	_sandbox_button.name = "SandboxButton"
	_sandbox_button.text = "沙盘"
	_sandbox_button.focus_mode = Control.FOCUS_NONE
	_sandbox_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_sandbox_button.offset_left = 16
	_sandbox_button.offset_top = -110
	_sandbox_button.offset_right = 156
	_sandbox_button.offset_bottom = -24
	_sandbox_button.mouse_filter = Control.MOUSE_FILTER_STOP
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.12, 0.28, 0.26, 0.96)
	ssb.border_color = Color(0.55, 0.9, 0.75, 0.9)
	ssb.set_border_width_all(3)
	ssb.set_corner_radius_all(18)
	var ssb_hover := ssb.duplicate() as StyleBoxFlat
	ssb_hover.bg_color = Color(0.16, 0.36, 0.32, 0.98)
	_sandbox_button.add_theme_stylebox_override("normal", ssb)
	_sandbox_button.add_theme_stylebox_override("hover", ssb_hover)
	_sandbox_button.add_theme_stylebox_override("pressed", ssb_hover)
	_sandbox_button.add_theme_stylebox_override("focus", ssb)
	UiFont.apply_to_control(_sandbox_button, 30)
	root.add_child(_sandbox_button)
	_sandbox_button.pressed.connect(enter_sandbox)

	_bag_panel = PanelContainer.new()
	_bag_panel.name = "BackpackPanel"
	_bag_panel.visible = true
	# Drawer on the right edge.
	# 文字不被裁
	_bag_panel.anchor_left = 1.0
	_bag_panel.anchor_right = 1.0
	_bag_panel.anchor_top = 0.0
	_bag_panel.anchor_bottom = 1.0
	_bag_panel.offset_top = 300
	_bag_panel.offset_bottom = -124
	_bag_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_bag_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.24, 0.15, 0.09, 0.97)
	psb.border_color = Color(0.86, 0.66, 0.36, 0.9)
	psb.border_width_left = 4
	psb.border_width_top = 4
	psb.border_width_bottom = 4
	psb.corner_radius_top_left = 28
	psb.corner_radius_bottom_left = 28
	psb.content_margin_left = 18
	psb.content_margin_right = 14
	psb.content_margin_top = 14
	psb.content_margin_bottom = 16
	_bag_panel.add_theme_stylebox_override("panel", psb)
	root.add_child(_bag_panel)
	_set_bag_slide(0.0)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bag_panel.add_child(vbox)
	var title := Label.new()
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(title, 32)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title)
	_bag_box = BagPhysicsBox.new()
	_bag_box.name = "BagPhysicsBox"
	_bag_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bag_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_box.color_lookup = func(id: String) -> Color:
		return design.ingredient_color(id) if design else Color(0.85, 0.85, 0.88)
	_bag_box.name_lookup = func(id: String) -> String:
		return design.ingredient_name(id) if design else id
	_bag_box.ball_clicked.connect(_on_backpack_ball_clicked)
	vbox.add_child(_bag_box)
	var hint := Label.new()
	hint.name = "DeleteHint"
	hint.text = "点一下选中，再按删除"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(hint, 22)
	vbox.add_child(hint)
	_bag_delete_button = Button.new()
	_bag_delete_button.name = "DeleteButton"
	_bag_delete_button.text = "删除"
	_bag_delete_button.focus_mode = Control.FOCUS_NONE
	_bag_delete_button.custom_minimum_size = Vector2(0, 72)
	_bag_delete_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_bag_delete_button.process_mode = Node.PROCESS_MODE_ALWAYS
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.42, 0.16, 0.14, 0.96)
	dsb.border_color = Color(1.0, 0.7, 0.55, 0.9)
	dsb.set_border_width_all(3)
	dsb.set_corner_radius_all(16)
	var dsb_hover := dsb.duplicate() as StyleBoxFlat
	dsb_hover.bg_color = Color(0.55, 0.22, 0.18, 0.98)
	_bag_delete_button.add_theme_stylebox_override("normal", dsb)
	_bag_delete_button.add_theme_stylebox_override("hover", dsb_hover)
	_bag_delete_button.add_theme_stylebox_override("pressed", dsb_hover)
	_bag_delete_button.add_theme_stylebox_override("focus", dsb)
	UiFont.apply_to_control(_bag_delete_button, 30)
	_bag_delete_button.pressed.connect(delete_selected_backpack_item)
	vbox.add_child(_bag_delete_button)
	_sync_bag_box()


## t=0 hidden off the right, t=1 fully open.
func _set_bag_slide(t: float) -> void:
	if _bag_panel == null:
		return
	var shift := (1.0 - clampf(t, 0.0, 1.0)) * BAG_PANEL_WIDTH
	_bag_panel.offset_left = -BAG_PANEL_WIDTH + shift
	_bag_panel.offset_right = shift


func bag_slide_amount() -> float:
	## 0 = 收在右边外，1 = 完全打开（测试 / 预览用）
	if _bag_panel == null:
		return 0.0
	return 1.0 - clampf(_bag_panel.offset_right / BAG_PANEL_WIDTH, 0.0, 1.0)


func _slide_bag_to(open: bool) -> void:
	if _bag_tween != null and _bag_tween.is_valid():
		_bag_tween.kill()
	# Stay laid out off-screen so the physics box has a size while closed.
	_bag_panel.visible = true
	var from := bag_slide_amount()
	var to := 1.0 if open else 0.0
	_bag_tween = create_tween()
	# Slide animation still runs while paused.
	_bag_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_bag_tween.tween_method(_set_bag_slide, from, to, BAG_SLIDE_SECONDS * absf(to - from) + 0.01) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func toggle_backpack_panel() -> void:
	if _bag_panel == null:
		return
	_bag_open = not _bag_open
	if _bag_open:
		refresh_backpack_panel()
	_slide_bag_to(_bag_open)
	_sync_backpack_pause()


func _sync_backpack_pause() -> void:
	## 背包打开时暂停战斗；面板和按钮在 HUD 层，保持可点以便关闭。
	var hud := get_node_or_null("HUD")
	if hud:
		hud.process_mode = Node.PROCESS_MODE_ALWAYS
	_sync_pause()


## Pause while the backpack or the pickup close-up is open.
func _sync_pause() -> void:
	var hud := get_node_or_null("HUD")
	if hud:
		hud.process_mode = Node.PROCESS_MODE_ALWAYS
	# 夜晚边守边建：吧台面板打开也不暂停。
	var bar_pauses := _bar_panel_open and day_night != null and day_night.phase == DayNightCycle.Phase.PREP
	# 沙盘里正式局 HUD（含升级三选一）是隐藏的，不能因为它暂停整棵树，否则沙盘会「卡死」
	var if_pauses := if_ui != null and (if_ui.level_up_open or if_ui.backpack_open) and not sandbox_mode
	get_tree().paused = backpack_panel_visible() or pickup_showcase_visible() or bar_pauses or settings_panel_visible() or if_pauses


func settings_panel_visible() -> bool:
	return settings_ui != null and settings_ui.is_open()


func _on_if_settings_requested() -> void:
	## 无限火力顶栏「设置」：打开设置弹窗；opened 信号经 _sync_pause 暂停战斗。
	if settings_ui != null:
		settings_ui.open_panel()


func _build_settings_ui() -> void:
	settings_ui = SettingsUI.new()
	add_child(settings_ui)
	# v5 纸面地面固定开启，3D 模拟云海固定关闭（旧存档里的 cloud_effect 不再读取）。
	_apply_cloud_effect(false)
	settings_ui.opened.connect(_sync_pause)
	settings_ui.closed.connect(_sync_pause)
	settings_ui.return_to_main_menu_requested.connect(func() -> void: return_to_main_menu_requested.emit())
	settings_ui.set_return_to_main_menu_visible(not defer_boot_slices)


func liquid_field_or_null() -> BulletLiquidField:
	if _bullets == null:
		return null
	return _bullets.get_node_or_null("LiquidField") as BulletLiquidField


func _apply_cloud_effect(enabled: bool) -> void:
	if cloud_ground:
		cloud_ground.set_cloud_effect_enabled(enabled)
	if perspective_stage:
		perspective_stage.set_cloud_effect_enabled(enabled)


func backpack_panel_visible() -> bool:
	return _bag_panel != null and _bag_open


## Entries: only bullets still in the draw pile.
## 返回 [{id, count, name, flag, flag_color, effect}]，按 id 排序。
func backpack_entries() -> Array:
	if deck == null:
		return []
	var counts: Dictionary = {}
	var order: Array[String] = []
	for raw in deck.backpack_ids():
		var id := str(raw)
		if not counts.has(id):
			counts[id] = 0
			order.append(id)
		counts[id] = int(counts[id]) + 1
	order.sort()
	var out: Array = []
	for id in order:
		var flag := design.ingredient_flag(id) if design else ""
		var effect := ""
		if design:
			var d := design.get_ingredient(id)
			effect = str(d.get("special", ""))
			if effect.is_empty():
				effect = str(d.get("note", ""))
		out.append({
			"id": id,
			"name": design.ingredient_name(id) if design else id,
			"count": int(counts[id]),
			"flag": flag,
			"flag_color": design.flag_color(flag) if design and not flag.is_empty() else Color.WHITE,
			"effect": effect,
		})
	return out


func bag_physics_box() -> BagPhysicsBox:
	return _bag_box


## Props currently in the cup (loaded, not yet fired).
func _cup_load_ids() -> Array[String]:
	if _player == null:
		return []
	return _player.current_load_ids()


## Every owned prop: draw pile + cup + discard.
func bag_owned_count() -> int:
	if deck == null:
		return 0
	return deck.total_count() + _cup_load_ids().size()


## Keep physics box aligned with all owned props, including while closed.
## Draw-pile props are normal; cup and discard props stay in the bag, dimmed.
func _sync_bag_box() -> void:
	# Deferred: deck.draw_load() emits changed before the player stores the drawn
	# ids in the cup, so syncing right away would briefly see them nowhere and
	# drop their balls (which would then fall in again from the top).
	if _bag_sync_queued:
		return
	_bag_sync_queued = true
	_sync_bag_box_now.call_deferred()


var _bag_sync_queued: bool = false


func _sync_bag_box_now() -> void:
	_bag_sync_queued = false
	if _bag_box == null or deck == null or not is_instance_valid(_bag_box):
		return
	var used: Array = []
	used.append_array(_cup_load_ids())
	used.append_array(deck.discard_ids())
	_bag_box.sync_owned(deck.backpack_ids(), used)


func refresh_backpack_panel() -> void:
	_sync_bag_box()
	if _bag_panel == null:
		return
	var title := _bag_panel.find_child("Title", true, false) as Label
	if title:
		# Count every owned prop, matching the balls shown (incl. dimmed cup/discard ones).
		var n := bag_owned_count()
		title.text = "背包 %d/%d" % [n, deck.backpack_max if deck else 12]
	if _bag_delete_button:
		_bag_delete_button.disabled = _selected_backpack_id == ""


func _on_backpack_ball_clicked(ammo_id: String) -> void:
	_selected_backpack_id = ammo_id
	if _bag_delete_button:
		_bag_delete_button.disabled = ammo_id == ""


## Remove the selected prop from the backpack (normal run and sandbox).
## A normal ball deletes a draw-pile copy; a dimmed ball deletes a used copy
## (discard pile first, then the cup). Falls back to the other piles if needed.
func delete_selected_backpack_item() -> bool:
	if deck == null or _selected_backpack_id == "":
		return false
	var id := _selected_backpack_id
	var want_dim := _bag_box != null and _bag_box.selected_ball_dimmed()
	var removed := false
	if want_dim:
		removed = _remove_used_copy(id) or deck.remove_one_from_backpack(id)
	else:
		removed = deck.remove_one_from_backpack(id) or _remove_used_copy(id)
	if not removed:
		return false
	if _bag_box:
		_bag_box.remove_selected_ball()
	_selected_backpack_id = ""
	if _bag_box:
		_bag_box.clear_selection()
	_sync_bag_box()
	_refresh_hud()
	return true


func _remove_used_copy(id: String) -> bool:
	if deck.remove_one_from_discard(id):
		return true
	if _player != null and _player.has_method("remove_one_from_current_load"):
		return _player.remove_one_from_current_load(id)
	return false


func _on_joystick_dir(dir: Vector2) -> void:
	if awaiting_start_pick:
		return
	if _player and _player.is_alive():
		_player.set_move_intent(dir)


func _on_player_died() -> void:
	if _player:
		_player.set_move_intent(Vector2.ZERO)
	# 主玩法：掉落随身资源，有酒则吧台复活；沙盘仍直接结束。
	if infinite_firepower_mode:
		_running = false
		if if_spawner:
			if_spawner.stop()
		if if_engine:
			if_engine.enabled = false
		if if_ui != null:
			if_ui.hide_all()
		_game_over_kind = "dead_waiting_restart"
		_overlay.visible = true
		_overlay.text = "无限火力结束 · Lv.%d · 击杀 %d\n点摇杆外任意处或按 R 重开" % [if_level, _kills]
		if _overlay_menu_btn != null:
			_overlay_menu_btn.visible = true
		return
	if not sandbox_mode and day_night != null:
		_spawn_death_loot_bag()
		var revived := day_night.on_player_died()
		if revived:
			_revive_player_at_bar()
			_refresh_hud()
			return
		_game_over_kind = "defeat"
		_running = false
		if _spawner:
			_spawner.stop()
		_show_end_overlay(false)
		_refresh_hud()
		return
	_running = false
	if _spawner:
		_spawner.stop()
	_game_over_kind = "dead_waiting_restart"
	_overlay.visible = true
	_overlay.text = "你挂了\n点摇杆外任意处或按 R 重开"
	if _overlay_menu_btn != null:
		_overlay_menu_btn.visible = true
	_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not _overlay.visible:
		return
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_R:
		_restart()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if _overlay_menu_btn != null and _overlay_menu_btn.visible and _overlay_menu_btn.get_global_rect().has_point((event as InputEventMouseButton).position):
			return
		_restart()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed:
		if _overlay_menu_btn != null and _overlay_menu_btn.visible and _overlay_menu_btn.get_global_rect().has_point((event as InputEventScreenTouch).position):
			return
		_restart()
		get_viewport().set_input_as_handled()


## ---- 开局调酒器三选一 ----

func _begin_start_pick_if_needed() -> void:
	var choices := PackedStringArray()
	if design != null and design.start_pick_enabled():
		choices = design.start_pick_choices()
	if choices.is_empty():
		# 打开网页默认直接进入无限火力模式（顶部保留「沙盘」入口）
		awaiting_start_pick = false
		awaiting_mode_select = false
		enter_infinite_firepower()
		return
	awaiting_start_pick = true
	awaiting_mode_select = false
	if _player:
		_player.combat_locked = true
	if _spawner:
		_spawner.enabled = false
	if phase_spawner:
		phase_spawner.enabled = false
	_build_start_pick_ui(choices)


func _build_start_pick_ui(choices: PackedStringArray) -> void:
	var layer := CanvasLayer.new()
	layer.name = "StartPickLayer"
	layer.layer = 20
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(root)
	_pick_layer = root

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.06, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)

	var box := VBoxContainer.new()
	var sp_rect := ViewportLayout.clamped_modal_rect(ViewportLayout.get_safe_rect(self), Vector2(600.0, 840.0), Vector2(20.0, 20.0))
	ViewportLayout.apply_rect_offsets(box, sp_rect)
	box.add_theme_constant_override("separation", 26)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(box)

	var title := Label.new()
	title.text = "开局调酒器三选一" if not choices.is_empty() else "喵吉托 · 选择模式"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(title, 44)
	box.add_child(title)

	var if_btn := Button.new()
	if_btn.name = "InfiniteFirepowerButton"
	if_btn.text = "开始无限火力（95 卡 · 10 槽随机 · 19 怪）"
	if_btn.focus_mode = Control.FOCUS_NONE
	if_btn.custom_minimum_size = Vector2(560, 108)
	var ifsb := StyleBoxFlat.new()
	ifsb.bg_color = Color(0.24, 0.14, 0.36, 0.98)
	ifsb.border_color = Color(1.0, 0.78, 0.28, 0.98)
	ifsb.set_border_width_all(4)
	ifsb.set_corner_radius_all(22)
	var ifsb_h := ifsb.duplicate() as StyleBoxFlat
	ifsb_h.bg_color = Color(0.32, 0.19, 0.48, 1.0)
	if_btn.add_theme_stylebox_override("normal", ifsb)
	if_btn.add_theme_stylebox_override("hover", ifsb_h)
	if_btn.add_theme_stylebox_override("pressed", ifsb_h)
	if_btn.add_theme_stylebox_override("focus", ifsb)
	UiFont.apply_to_control(if_btn, 32)
	if_btn.pressed.connect(func() -> void: enter_infinite_firepower())
	box.add_child(if_btn)

	if not choices.is_empty():
		for id in choices:
			box.add_child(_make_pick_card(str(id)))
	else:
		var classic_btn := Button.new()
		classic_btn.name = "ClassicModeButton"
		classic_btn.text = "经典常规模式"
		classic_btn.focus_mode = Control.FOCUS_NONE
		classic_btn.custom_minimum_size = Vector2(560, 96)
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.16, 0.17, 0.24, 0.96)
		csb.border_color = Color(0.75, 0.82, 0.96, 0.88)
		csb.set_border_width_all(3)
		csb.set_corner_radius_all(22)
		var csb_h := csb.duplicate() as StyleBoxFlat
		csb_h.bg_color = Color(0.22, 0.24, 0.34, 0.98)
		classic_btn.add_theme_stylebox_override("normal", csb)
		classic_btn.add_theme_stylebox_override("hover", csb_h)
		classic_btn.add_theme_stylebox_override("pressed", csb_h)
		classic_btn.add_theme_stylebox_override("focus", csb)
		UiFont.apply_to_control(classic_btn, 36)
		classic_btn.pressed.connect(enter_classic_mode)
		box.add_child(classic_btn)

	var sandbox_btn := Button.new()
	sandbox_btn.name = "SandboxButton"
	sandbox_btn.text = "沙盘"
	sandbox_btn.focus_mode = Control.FOCUS_NONE
	sandbox_btn.custom_minimum_size = Vector2(560, 96)
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.12, 0.28, 0.26, 0.96)
	ssb.border_color = Color(0.55, 0.9, 0.75, 0.9)
	ssb.set_border_width_all(3)
	ssb.set_corner_radius_all(22)
	var ssb_hover := ssb.duplicate() as StyleBoxFlat
	ssb_hover.bg_color = Color(0.16, 0.36, 0.32, 0.98)
	sandbox_btn.add_theme_stylebox_override("normal", ssb)
	sandbox_btn.add_theme_stylebox_override("hover", ssb_hover)
	sandbox_btn.add_theme_stylebox_override("pressed", ssb_hover)
	sandbox_btn.add_theme_stylebox_override("focus", ssb)
	UiFont.apply_to_control(sandbox_btn, 40)
	sandbox_btn.pressed.connect(enter_sandbox)
	box.add_child(sandbox_btn)


func _make_pick_card(id: String) -> Button:
	var card := design.start_card(id)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(560, 200)
	btn.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.2, 0.96)
	sb.border_color = Color(1, 1, 1, 0.85)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(22)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = Color(0.26, 0.24, 0.32, 0.98)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	btn.add_theme_stylebox_override("focus", sb)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 28
	row.offset_right = -28
	row.add_theme_constant_override("separation", 24)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var icon := TextureRect.new()
	icon.texture = load("res://assets/characters/parts/shaker.png") as Texture2D
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(120, 170)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var name_l := Label.new()
	name_l.text = str(card.get("name", id))
	UiFont.apply_to_control(name_l, 38)
	col.add_child(name_l)
	var shots_l := Label.new()
	shots_l.text = "%d 发 · %s" % [int(card.get("shots", 0)), str(card.get("pattern_text", ""))]
	shots_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply_to_control(shots_l, 26)
	col.add_child(shots_l)
	var feel := str(card.get("feel", ""))
	if feel != "":
		var feel_l := Label.new()
		feel_l.text = feel
		feel_l.modulate = Color(1.0, 0.86, 0.5, 1.0)
		UiFont.apply_to_control(feel_l, 26)
		col.add_child(feel_l)
	for l in col.get_children():
		(l as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE

	btn.pressed.connect(func() -> void: choose_start_shaker(id))
	return btn


## 点选即定：设为本局杯子，开始刷怪与装填。本局不可在开局屏改杯。
func choose_start_shaker(id: String) -> void:
	if not awaiting_start_pick or sandbox_mode:
		return
	if design and not design.has_shaker(id):
		return
	awaiting_start_pick = false
	if _player:
		_player.equip_shaker(id)
		_player.combat_locked = false
	if _spawner and _running:
		_spawner.enabled = true
	_close_start_pick_layer()
	_refresh_hud()


## 沙盘入口（开局按钮 / 旧底部按钮）：直接进入新 95 卡无限火力沙盘。
func enter_sandbox() -> void:
	enter_if_sandbox()


## 进入新 95 卡沙盘：保留无限火力战斗（真猫真怪真子弹），叠加沙盘控制层与新沙盘 UI。
func enter_if_sandbox() -> void:
	if if_sandbox != null and is_instance_valid(if_sandbox) and if_sandbox.active:
		return
	if not infinite_firepower_mode:
		enter_infinite_firepower()
	awaiting_start_pick = false
	_close_start_pick_layer()
	if _sandbox_button:
		_sandbox_button.visible = false
	if if_sandbox == null or not is_instance_valid(if_sandbox):
		if_sandbox = IFSandboxController.new()
		if_sandbox.setup(self)
		if_sandbox.return_to_main_menu_requested.connect(func() -> void: return_to_main_menu_requested.emit())
		add_child(if_sandbox)
	if_sandbox.enter_sandbox()
	if _hud_label:
		_hud_label.text = "沙盘"


## 「回正式局」：退出沙盘，恢复正式无限火力局（正常刷怪、猫猫可受伤）。
func exit_if_sandbox() -> void:
	if if_sandbox != null and is_instance_valid(if_sandbox):
		if_sandbox.exit_sandbox()


func _teardown_infinite_firepower() -> void:
	if not infinite_firepower_mode:
		return
	infinite_firepower_mode = false
	if if_engine != null and is_instance_valid(if_engine):
		if_engine.enabled = false
		if_engine.clear_all()
		if_engine.queue_free()
	if_engine = null
	if if_spawner != null and is_instance_valid(if_spawner):
		if_spawner.enabled = false
		for e in if_spawner.get_alive_enemies():
			if is_instance_valid(e):
				(e as Node).queue_free()
		if_spawner.queue_free()
	if_spawner = null
	if if_ui != null and is_instance_valid(if_ui):
		var motion := if_ui.get_hud_motion() as IFHudMotion
		if motion != null:
			motion.clear()
			motion.connect_runtime(null, null)
		if_ui.queue_free()
	if_ui = null
	if _player != null and is_instance_valid(_player) and _player._visual != null:
		if _player._visual.has_method("_cancel_brew_motion"):
			_player._visual.call("_cancel_brew_motion")
	for g in xp_gems():
		if is_instance_valid(g):
			(g as Node).queue_free()
	_set_day_night_ui_visible(true)
	if _hud_label:
		_hud_label.visible = true
	if _hud_backdrop:
		_hud_backdrop.visible = true
	if _bag_button:
		_bag_button.visible = true
	if _bag_panel:
		_bag_panel.visible = true
	if turret_system:
		turret_system.visible = true
	if camp_layout:
		camp_layout.visible = true
	if _bar_marker:
		_bar_marker.visible = true
	if settings_ui:
		settings_ui.set_floating_button_visible(true)
	if cloud_ground:
		cloud_ground.sandbox_mode = false
	if perspective_stage:
		perspective_stage.sandbox_mode = false


func exit_infinite_firepower_to_sandbox() -> void:
	enter_if_sandbox()


func enter_classic_mode() -> void:
	if infinite_firepower_mode:
		_teardown_infinite_firepower()
	awaiting_start_pick = false
	awaiting_mode_select = false
	_close_start_pick_layer()
	if _player:
		_player.combat_locked = false
	if phase_spawner:
		phase_spawner.enabled = true
	elif _spawner:
		_spawner.enabled = true
	_refresh_hud()
	refresh_backpack_panel()


func _close_start_pick_layer() -> void:
	if _pick_layer:
		var layer := _pick_layer.get_parent()
		if layer:
			layer.queue_free()
		_pick_layer = null


func sandbox_dummy() -> Enemy:
	if if_sandbox != null and is_instance_valid(if_sandbox):
		return if_sandbox.sandbox_dummy()
	return null


## 旧地上捡道具沙盘已删除：新沙盘不再往地上摆道具。
func sandbox_ground_item_ids() -> PackedStringArray:
	return PackedStringArray()


func _restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _refresh_hud() -> void:
	# Sync even when closed: reshuffle, load, and discard change the draw pile.
	refresh_backpack_panel()
	if _hud_label == null or _player == null:
		return
	var stats := inventory.get_stats() if inventory else {}
	var alive := _spawner.alive_count() if _spawner else 0
	var hp_txt := "%.0f/%.0f" % [_player.hp, _player.max_hp]
	var state := "沙盘" if sandbox_mode else ("战斗中" if _player.is_alive() else "已阵亡")
	var load_ids := _player.current_load_ids()
	var load_txt := "空"
	if not load_ids.is_empty():
		var names: Array[String] = []
		for id in load_ids:
			names.append(design.ingredient_name(id) if design else str(id))
		load_txt = "+".join(names)
	var cup_id := _player.equipped_shaker_id
	var cup_name := cup_id
	var shots := 0
	var pattern := "?"
	if design:
		var cup := design.get_shaker(cup_id)
		cup_name = str(cup.get("name", cup_id))
		shots = int(cup.get("shots", 0))
		pattern = str(cup.get("pattern", "?"))
	var flags_txt := "-"
	var st := _player.current_shot_state()
	if st != null and not st.tiers.is_empty():
		var parts: Array[String] = []
		for fid in st.flag_ids():
			parts.append("%s×%d" % [fid, st.tier(fid)])
		flags_txt = ", ".join(parts)
	var lines: Array[String] = [
		"meowjito v%s  %s  %s" % [GameVersion.STRING, state, _player.get_phase_name()],
	]
	if not sandbox_mode and day_night != null:
		var ot := "  超时" if day_night.is_overtime else ""
		lines.append("第 %d/%d 天  %s  %s%s" % [
			day_night.day, DayNightCycle.MAX_DAYS, day_night.clock_text(), day_night.phase_name(), ot
		])
		lines.append("酒 %d/%d   金币 %d   杯材 %d（仓 %d）" % [
			day_night.bar_bottles, day_night.max_bottles,
			camp.gold if camp else 0,
			camp.carried_cup_materials if camp else 0,
			camp.warehouse_cup_materials if camp else 0,
		])
	lines.append("生命 %s   击杀 %d   场上敌人 %d" % [hp_txt, _kills, alive])
	lines.append("背包 %d/%d   弃牌 %d   本轮 %s" % [deck.backpack_count(), deck.backpack_max, deck.discard_count(), load_txt])
	lines.append("杯子 %s  %d发/%s   shotState %s" % [cup_name, shots, pattern, flags_txt])
	lines.append("射程 %.0f  移速 %.0f" % [
		float(stats.get(StatIds.RANGE, 0.0)),
		float(stats.get(StatIds.MOVE_SPEED, 0.0)),
	])
	if sandbox_mode:
		lines.append("沙盘：地上道具可捡，原地再生；点背包道具可删除")
	elif day_night != null and day_night.phase == DayNightCycle.Phase.PREP:
		lines.append("准备阶段：整理背包/仓库、合成空杯、放置炮塔，点「开始营业」进入夜晚")
	elif day_night != null and day_night.phase == DayNightCycle.Phase.NIGHT:
		lines.append("夜晚守卫：边守边建；打怪掉金币")
	else:
		lines.append("白天搜打撤：收集杯材和道具，天黑前回家；超时未归会掉血")
	_hud_label.text = "\n".join(PackedStringArray(lines))
	_refresh_day_night_controls()


## ---- 昼夜循环 / 营地仓储 / 吧台 UI / 死亡掉落 ----

func _init_day_night_systems() -> void:
	day_night = DayNightCycle.new()
	camp = CampStorage.new()
	camp.bind_deck(deck)
	day_night.phase_changed.connect(func(_p: int, _n: int) -> void:
		_on_day_night_phase_changed()
		_refresh_hud()
	)
	day_night.day_changed.connect(func(_d: int) -> void: _refresh_hud())
	day_night.overtime_changed.connect(func(_a: bool) -> void: _refresh_hud())
	day_night.bottles_changed.connect(func(cur: int, mx: int) -> void:
		if camp_layout:
			camp_layout.sync_bottles(cur, mx)
		_refresh_hud()
	)
	day_night.game_ended.connect(_on_day_night_game_ended)
	camp.changed.connect(_refresh_hud)
	_build_camp_systems()
	_setup_cloud_ground()
	_set_day_night_ui_visible(not sandbox_mode)


func _build_bar_zone_marker() -> void:
	var marker := BarZoneMarker.new()
	marker.name = "BarZone"
	marker.z_index = -1
	marker.configure(_bar_zone_radius)
	_world.add_child(marker)
	marker.position = _bar_zone_center
	_bar_marker = marker


func _build_day_night_ui(root: Control) -> void:
	_start_business_button = Button.new()
	_start_business_button.name = "StartBusinessButton"
	_start_business_button.text = "开始营业"
	_start_business_button.focus_mode = Control.FOCUS_NONE
	_start_business_button.visible = false
	_start_business_button.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_start_business_button.offset_left = -120
	_start_business_button.offset_top = 300
	_start_business_button.offset_right = 120
	_start_business_button.offset_bottom = 370
	UiFont.apply_to_control(_start_business_button, 28)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.55, 0.28, 0.12, 0.95)
	sb.border_color = Color(1.0, 0.85, 0.45, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(16)
	_start_business_button.add_theme_stylebox_override("normal", sb)
	_start_business_button.add_theme_stylebox_override("hover", sb)
	_start_business_button.add_theme_stylebox_override("pressed", sb)
	root.add_child(_start_business_button)
	_start_business_button.pressed.connect(_on_start_business_pressed)

	_bar_panel_button = Button.new()
	_bar_panel_button.name = "BarPanelButton"
	_bar_panel_button.text = "吧台"
	_bar_panel_button.focus_mode = Control.FOCUS_NONE
	_bar_panel_button.visible = false
	_bar_panel_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bar_panel_button.offset_left = 170
	_bar_panel_button.offset_top = -110
	_bar_panel_button.offset_right = 310
	_bar_panel_button.offset_bottom = -24
	UiFont.apply_to_control(_bar_panel_button, 28)
	var bb := StyleBoxFlat.new()
	bb.bg_color = Color(0.28, 0.18, 0.12, 0.95)
	bb.border_color = Color(0.95, 0.75, 0.4, 0.9)
	bb.set_border_width_all(3)
	bb.set_corner_radius_all(18)
	_bar_panel_button.add_theme_stylebox_override("normal", bb)
	_bar_panel_button.add_theme_stylebox_override("hover", bb)
	_bar_panel_button.add_theme_stylebox_override("pressed", bb)
	root.add_child(_bar_panel_button)
	_bar_panel_button.pressed.connect(toggle_bar_panel)

	_bar_panel = PanelContainer.new()
	_bar_panel.name = "BarPanel"
	_bar_panel.visible = false
	# 贴右侧停靠：左侧留给营地画面，打开吧台时也能看到放置好的炮塔。
	_bar_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_bar_panel.offset_left = -372
	_bar_panel.offset_top = -262
	_bar_panel.offset_right = -12
	_bar_panel.offset_bottom = 238
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.1, 0.09, 0.12, 0.96)
	panel_sb.border_color = Color(0.95, 0.8, 0.45, 0.9)
	panel_sb.set_border_width_all(3)
	panel_sb.set_corner_radius_all(18)
	_bar_panel.add_theme_stylebox_override("panel", panel_sb)
	root.add_child(_bar_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "BarVBox"
	vbox.add_theme_constant_override("separation", 6)
	_bar_panel.add_child(vbox)

	var title := Label.new()
	title.name = "BarTitle"
	title.text = "吧台"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(title, 30)
	vbox.add_child(title)

	var info := Label.new()
	info.name = "BarInfo"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply_to_control(info, 20)
	vbox.add_child(info)

	var actions := GridContainer.new()
	actions.name = "BarActions"
	actions.columns = 2
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 6)
	vbox.add_child(actions)
	_add_bar_action(actions, "CraftCupButton", "合成空杯（1杯材）", craft_empty_cup_from_bar)
	_add_bar_action(actions, "DepositMatsButton", "杯材全部存仓", deposit_all_materials_from_bar)
	_add_bar_action(actions, "BuyShakerButton", "扩展摇酒器槽位", buy_shaker_upgrade_from_bar)
	_add_bar_action(actions, "BuyBagButton", "扩展背包容量", buy_backpack_upgrade_from_bar)
	_add_bar_action(actions, "BuyEnemyButton", "花钱加怪", buy_extra_enemies_from_bar)
	_add_bar_action(actions, "DepositPropButton", "背包首件存仓", deposit_first_prop_from_bar)
	_add_bar_action(actions, "WithdrawPropButton", "仓库首件取回", withdraw_first_prop_from_bar)
	_add_bar_action(actions, "PlaceTurretButton", "放置空杯炮塔", begin_turret_placement_from_bar)
	_add_bar_action(actions, "MoveTurretButton", "挪动最近炮塔", begin_turret_move_from_bar)
	_add_bar_action(actions, "LoadTurretButton", "装填最近炮塔", load_nearest_turret_from_bar)
	_add_bar_action(actions, "ReclaimTurretButton", "收回最近炮塔", reclaim_nearest_turret_from_bar)

	_add_bar_action(vbox, "CloseBarButton", "关闭", close_bar_panel)

	# 放置/挪动炮塔时的确认与取消（预览跟随玩家前方，走到合适位置再确认）。
	_turret_confirm_button = _make_turret_mode_button("TurretConfirmButton", "确认放置", -130, -10)
	_turret_confirm_button.pressed.connect(confirm_turret_placement)
	root.add_child(_turret_confirm_button)
	_turret_cancel_button = _make_turret_mode_button("TurretCancelButton", "取消放置", 10, 130)
	_turret_cancel_button.pressed.connect(cancel_turret_placement)
	root.add_child(_turret_cancel_button)


func _make_turret_mode_button(node_name: String, label: String, left: float, right: float) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	btn.visible = false
	btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	btn.offset_left = left
	btn.offset_top = 380
	btn.offset_right = right
	btn.offset_bottom = 444
	UiFont.apply_to_control(btn, 24)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.32, 0.22, 0.95)
	sb.border_color = Color(0.6, 0.95, 0.65, 0.95)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	return btn


func _add_bar_action(parent: Node, node_name: String, label: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.name = node_name
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 44)
	UiFont.apply_to_control(btn, 22)
	parent.add_child(btn)
	btn.pressed.connect(cb)


func _set_day_night_ui_visible(visible_on: bool) -> void:
	if _start_business_button:
		_start_business_button.visible = visible_on and day_night != null and day_night.phase == DayNightCycle.Phase.PREP
	if _bar_panel_button:
		var show_bar := visible_on and day_night != null and (
			day_night.phase == DayNightCycle.Phase.PREP or day_night.phase == DayNightCycle.Phase.NIGHT
		)
		_bar_panel_button.visible = show_bar
	if _bar_marker:
		_bar_marker.visible = visible_on
	if not visible_on and _bar_panel:
		_bar_panel_open = false
		_bar_panel.visible = false
	_refresh_turret_mode_buttons()


func _refresh_day_night_controls() -> void:
	if sandbox_mode:
		_set_day_night_ui_visible(false)
		return
	_set_day_night_ui_visible(true)
	if _bar_panel and _bar_panel_open:
		_refresh_bar_panel_info()


func _refresh_bar_panel_info() -> void:
	if _bar_panel == null or camp == null or day_night == null:
		return
	var info := _bar_panel.find_child("BarInfo", true, false) as Label
	if info == null:
		return
	info.text = "\n".join(PackedStringArray([
		"空杯 %d   仓内道具 %d" % [camp.empty_cups, camp.warehouse_props.size()],
		"随身杯材 %d / 仓库杯材 %d" % [camp.carried_cup_materials, camp.warehouse_cup_materials],
		"金币 %d   加怪档 %d" % [camp.gold, camp.extra_enemy_tier],
		"摇酒器升级价 %d   背包升级价 %d" % [camp.shaker_upgrade_cost(), camp.backpack_upgrade_cost()],
	]))


func toggle_bar_panel() -> void:
	if _bar_panel == null or sandbox_mode:
		return
	if day_night == null:
		return
	if day_night.phase != DayNightCycle.Phase.PREP and day_night.phase != DayNightCycle.Phase.NIGHT:
		return
	_bar_panel_open = not _bar_panel_open
	_bar_panel.visible = _bar_panel_open
	if _bar_panel_open:
		_refresh_bar_panel_info()
	_sync_pause()
	_refresh_turret_mode_buttons()


func _on_start_business_pressed() -> void:
	if day_night == null or sandbox_mode:
		return
	if day_night.start_business():
		_bar_panel_open = false
		if _bar_panel:
			_bar_panel.visible = false
		_sync_pause()
		_refresh_hud()


func craft_empty_cup_from_bar() -> bool:
	if camp == null:
		return false
	var ok := camp.craft_empty_cup()
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func deposit_all_materials_from_bar() -> int:
	if camp == null:
		return 0
	var n := camp.deposit_all_materials()
	_refresh_bar_panel_info()
	_refresh_hud()
	return n


func buy_shaker_upgrade_from_bar() -> bool:
	if camp == null:
		return false
	var ok := camp.buy_shaker_slot_upgrade()
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func buy_backpack_upgrade_from_bar() -> bool:
	if camp == null:
		return false
	var ok := camp.buy_backpack_upgrade()
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func buy_extra_enemies_from_bar() -> bool:
	if camp == null:
		return false
	var ok := camp.buy_extra_enemies()
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func _update_bar_presence() -> void:
	if day_night == null or _player == null:
		return
	var inside := _player.global_position.distance_to(_bar_zone_center) <= _bar_zone_radius
	day_night.set_player_in_bar(inside)


func _tick_day_night(delta: float) -> void:
	if day_night == null or day_night.is_terminal():
		return
	var prev_phase := day_night.phase
	var prev_day := day_night.day
	var prev_ot := day_night.is_overtime
	var drain := day_night.tick(delta)
	if drain > 0.0 and _player != null and _player.is_alive():
		_player.receive_hit(drain)
	_dn_hud_accum += delta
	var phase_changed_now := day_night.phase != prev_phase or day_night.day != prev_day or day_night.is_overtime != prev_ot
	if phase_changed_now or _dn_hud_accum >= 0.25:
		_dn_hud_accum = 0.0
		_refresh_hud()


func _on_day_night_phase_changed() -> void:
	_refresh_day_night_controls()
	# 夜晚不因吧台面板暂停；准备阶段打开面板时仍暂停。
	_sync_pause()
	_sync_fence_for_phase()
	if turret_system and turret_system.placement_mode and not turret_system.can_build_now():
		turret_system.cancel_placement()
	_refresh_turret_mode_buttons()


func _on_day_night_game_ended(victory: bool) -> void:
	_running = false
	if _spawner:
		_spawner.stop()
	_game_over_kind = "victory" if victory else "defeat"
	_show_end_overlay(victory)
	_refresh_hud()


func _show_end_overlay(victory: bool) -> void:
	if _overlay == null:
		return
	_overlay.visible = true
	if _overlay_menu_btn != null:
		_overlay_menu_btn.visible = true
	if victory:
		_overlay.text = "撑过 7 天！胜利\n点任意处或按 R 重开"
	else:
		_overlay.text = "吧台没酒了……失败\n点任意处或按 R 重开"


func is_player_in_bar() -> bool:
	return day_night != null and day_night.player_in_bar


func bar_zone_center() -> Vector2:
	return _bar_zone_center


func bar_zone_radius() -> float:
	return _bar_zone_radius


func loot_drops() -> Array:
	var out: Array = []
	if _loot_layer == null:
		return out
	for c in _loot_layer.get_children():
		if c is LootDrop and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _spawn_death_loot_bag() -> void:
	if _loot_layer == null or _player == null or camp == null or deck == null:
		return
	var props: Array[String] = []
	for id in deck.backpack_ids():
		props.append(str(id))
	for id in deck.discard_ids():
		props.append(str(id))
	for id in _cup_load_ids():
		props.append(str(id))
	var mats := camp.take_death_loot_materials()
	# 清空猫身上未存仓的道具。
	deck.clear()
	if _player.has_method("clear_current_load"):
		_player.clear_current_load()
	elif _player.has_method("remove_one_from_current_load"):
		# 逐个清掉当前装填。
		var left := _cup_load_ids()
		for id in left:
			_player.remove_one_from_current_load(str(id))
	if mats <= 0 and props.is_empty():
		return
	var bag := LootDrop.new()
	bag.name = "LootDrop"
	bag.setup(mats, props)
	_loot_layer.add_child(bag)
	bag.global_position = _player.global_position


func _try_loot_pickup() -> void:
	if sandbox_mode or _player == null or not _player.is_alive() or camp == null or deck == null:
		return
	if pickup_showcase_visible() or awaiting_start_pick:
		return
	var reach := _player._radius + PICKUP_REACH
	for raw in loot_drops():
		var bag := raw as LootDrop
		if bag == null or bag.is_empty():
			continue
		if _player.global_position.distance_to(bag.global_position) > reach:
			continue
		var loot: Dictionary = bag.take_all()
		camp.add_carried_materials(int(loot.get("cup_materials", 0)))
		var leftover: Array[String] = []
		for pid in loot.get("props", []):
			var id := str(pid)
			if deck.free_slots() > 0:
				deck.add_to_backpack(id, 1)
			else:
				leftover.append(id)
		if leftover.is_empty() and bag.is_empty():
			bag.queue_free()
		else:
			bag.props = leftover
			bag.cup_materials = 0
		_refresh_hud()
		break


func _revive_player_at_bar() -> void:
	if _player == null:
		return
	_player.revive(BAR_REVIVE_POS, true)
	_running = true
	if day_night:
		day_night.set_player_in_bar(true)
	_game_over_kind = ""
	if _overlay:
		_overlay.visible = false
	if _overlay_menu_btn != null:
		_overlay_menu_btn.visible = false


## 给 Cylinder / 测试用的公开钩子：白天怪掉杯材，夜晚怪掉金币。
func grant_cup_material_drop(amount: int = 1) -> void:
	if camp:
		camp.add_carried_materials(amount)
		_refresh_hud()


func grant_gold_drop(amount: int = 1) -> void:
	if camp:
		camp.add_gold(amount)
		_refresh_hud()


func close_bar_panel() -> void:
	_bar_panel_open = false
	if _bar_panel:
		_bar_panel.visible = false
	_sync_pause()
	_refresh_turret_mode_buttons()


func deposit_first_prop_from_bar() -> bool:
	if camp == null or deck == null:
		return false
	var ids := deck.backpack_ids()
	if ids.is_empty():
		return false
	var ok := camp.deposit_prop(str(ids[0]))
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func withdraw_first_prop_from_bar() -> bool:
	if camp == null:
		return false
	if camp.warehouse_props.is_empty():
		return false
	var ok := camp.withdraw_prop(str(camp.warehouse_props[0]))
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func start_business() -> bool:
	if day_night == null or sandbox_mode:
		return false
	var ok := day_night.start_business()
	_refresh_hud()
	return ok


## ---- Cylinder：营地 / 炮塔 / 栅栏 / 恶魔抱酒 ----


func _setup_cloud_ground() -> void:
	if cloud_ground == null:
		return
	var cam: Camera2D = null
	if _player:
		for c in _player.get_children():
			if c is Camera2D:
				cam = c
				break
	cloud_ground.setup(
		_player,
		func() -> Array: return _spawner.get_alive_enemies() if _spawner else [],
		func() -> Array: return turret_system.turret_nodes() if turret_system else [],
		camp_layout,
		day_night,
		cam,
		sandbox_mode
	)
	if perspective_stage == null:
		perspective_stage = PerspectiveStage3D.new()
		add_child(perspective_stage)
	perspective_stage.setup(
		_player,
		cloud_ground,
		camp_layout,
		turret_system,
		day_night,
		_entities,
		_bullets,
		_ground_layer,
		_loot_layer,
		_bottle_layer,
		cam,
		sandbox_mode
	)
	var liquid_field := _bullets.get_node_or_null("LiquidField") if _bullets != null else null
	if liquid_field != null and liquid_field.has_method("set_perspective_stage"):
		liquid_field.call("set_perspective_stage", perspective_stage)
	_sync_2d_world_occlusion()
	# perspective_stage.setup 会从 cloud_ground 同步开关，这里再固定为纸面地面一次。
	_apply_cloud_effect(false)


func _build_camp_systems() -> void:
	if _world == null:
		return
	camp_layout = CampLayout.new()
	camp_layout.configure(_bar_zone_center, _bar_zone_radius, day_night.bar_bottles, day_night.max_bottles)
	_world.add_child(camp_layout)
	turret_system = TurretSystem.new()
	_world.add_child(turret_system)
	turret_system.setup(
		camp,
		camp_layout,
		design,
		balance,
		_bullets,
		func() -> Array: return _spawner.get_alive_enemies() if _spawner else [],
		day_night
	)
	phase_spawner = PhaseSpawner.new()
	add_child(phase_spawner)
	phase_spawner.setup(
		day_night,
		camp,
		balance,
		_player,
		_entities,
		_spawner,
		camp_layout,
		_bottle_layer
	)
	phase_spawner.wine_bottle_dropped.connect(_spawn_wine_bottle_at)
	# 主玩法刷怪交给 PhaseSpawner
	if _spawner:
		_spawner.enabled = false
	_sync_fence_for_phase()


func _sync_fence_for_phase() -> void:
	if camp_layout == null or day_night == null:
		return
	camp_layout.set_fence_restrict(day_night.phase == DayNightCycle.Phase.PREP)


func _apply_prep_fence_clamp() -> void:
	if sandbox_mode or camp_layout == null or day_night == null or _player == null:
		return
	if day_night.phase != DayNightCycle.Phase.PREP:
		return
	if not _player.is_alive():
		return
	var clamped := camp_layout.clamp_inside_fence(_player.global_position)
	if clamped.distance_squared_to(_player.global_position) > 0.01:
		_player.global_position = clamped


func _update_turret_preview_follow() -> void:
	if turret_system == null or not turret_system.placement_mode or _player == null:
		return
	# 预览放在玩家前方，便于点确认。
	var aim := Vector2.RIGHT
	if _player.has_method("_aim_direction"):
		aim = _player._aim_direction()
	elif _player.move_intent.length_squared() > 0.01:
		aim = _player.move_intent.normalized()
	var pos := _player.global_position + aim * 64.0
	turret_system.set_preview_pos(pos)


func _spawn_wine_bottle_at(pos: Vector2) -> void:
	var parent := _bottle_layer
	if parent == null:
		parent = _loot_layer
	if parent == null:
		parent = _world
	if parent == null:
		return
	var drop := WineBottleDrop.new()
	drop.name = "WineBottleDrop"
	parent.add_child(drop)
	drop.setup(pos)
	wine_bottles_spawned += 1


func _try_wine_bottle_pickup() -> void:
	if sandbox_mode or _player == null or not _player.is_alive() or day_night == null:
		return
	if _bottle_layer == null:
		return
	var reach := _player._radius + PICKUP_REACH
	for child in _bottle_layer.get_children():
		if not (child is WineBottleDrop):
			continue
		var drop := child as WineBottleDrop
		if drop.taken:
			continue
		if _player.global_position.distance_to(drop.global_position) > reach:
			continue
		if drop.take():
			day_night.return_bottle()
			_refresh_hud()
		break


func wine_bottle_drops() -> Array:
	var out: Array = []
	var layers: Array = []
	if _bottle_layer:
		layers.append(_bottle_layer)
	if _loot_layer:
		layers.append(_loot_layer)
	for layer in layers:
		for c in layer.get_children():
			if c.is_queued_for_deletion():
				continue
			if c is WineBottleDrop or str(c.name).begins_with("WineBottle"):
				out.append(c)
	return out


## 进入放置模式：预览跟随玩家前方，玩家走到合适位置后点「确认放置」。
## 之前这里会立刻在预览点确认，站在吧台旁时预览压在吧台上导致放置失败，且没有后续确认入口。
func begin_turret_placement_from_bar() -> bool:
	if turret_system == null:
		return false
	var ok := turret_system.begin_placement()
	if ok:
		close_bar_panel()
		_update_turret_preview_follow()
	_refresh_turret_mode_buttons()
	_refresh_hud()
	return ok


## 进入挪动模式：选中离玩家最近的炮塔，走到新位置后点「确认放置」。
func begin_turret_move_from_bar() -> bool:
	if turret_system == null or _player == null:
		return false
	if not turret_system.can_build_now():
		return false
	var tid := turret_system.nearest_turret_id(_player.global_position, 9999.0)
	if tid == "":
		return false
	var ok := turret_system.begin_move(tid)
	if ok:
		close_bar_panel()
	_refresh_turret_mode_buttons()
	return ok


## 在当前预览点确认放置/挪动。位置不合法时保持放置模式，方便换位置再确认。
func confirm_turret_placement() -> String:
	if turret_system == null or not turret_system.placement_mode:
		return ""
	_update_turret_preview_follow()
	var tid := turret_system.try_confirm_placement(turret_system.preview_pos)
	_refresh_turret_mode_buttons()
	_refresh_bar_panel_info()
	_refresh_hud()
	return tid


func cancel_turret_placement() -> void:
	if turret_system:
		turret_system.cancel_placement()
	_refresh_turret_mode_buttons()


func turret_placement_active() -> bool:
	return turret_system != null and turret_system.placement_mode


func _refresh_turret_mode_buttons() -> void:
	var moving := turret_system != null and turret_system.moving_turret_id != ""
	var on := (
		not sandbox_mode
		and turret_system != null
		and turret_system.placement_mode
		and turret_system.can_build_now()
		and not _bar_panel_open
	)
	if _turret_confirm_button:
		_turret_confirm_button.visible = on
		_turret_confirm_button.text = "确认挪动" if moving else "确认放置"
	if _turret_cancel_button:
		_turret_cancel_button.visible = on
		_turret_cancel_button.text = "取消挪动" if moving else "取消放置"


func load_nearest_turret_from_bar() -> bool:
	if turret_system == null or _player == null or deck == null:
		return false
	var tid := turret_system.nearest_turret_id(_player.global_position, 9999.0)
	if tid == "":
		return false
	var ids := deck.backpack_ids()
	if ids.is_empty():
		# 尝试仓库
		if camp and not camp.warehouse_props.is_empty():
			var ok_w := turret_system.load_prop(tid, str(camp.warehouse_props[0]), true)
			_refresh_bar_panel_info()
			_refresh_hud()
			return ok_w
		return false
	var ok := turret_system.load_prop(tid, str(ids[0]), false)
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


func reclaim_nearest_turret_from_bar() -> bool:
	if turret_system == null or _player == null:
		return false
	var tid := turret_system.nearest_turret_id(_player.global_position, 9999.0)
	if tid == "":
		return false
	var ok := turret_system.reclaim(tid)
	_refresh_bar_panel_info()
	_refresh_hud()
	return ok


## 测试 / 关卡钩子
func place_turret_at(pos: Vector2) -> String:
	if turret_system == null:
		return ""
	if not turret_system.begin_placement():
		# 可能没有空杯
		return ""
	return turret_system.try_confirm_placement(pos)


func move_turret_to(turret_id: String, pos: Vector2) -> bool:
	if turret_system == null:
		return false
	if not turret_system.begin_move(turret_id):
		return false
	return turret_system.try_confirm_placement(pos) == turret_id


func reclaim_turret_id(turret_id: String) -> bool:
	return turret_system.reclaim(turret_id) if turret_system else false


func load_prop_into_turret_id(turret_id: String, prop_id: String, from_warehouse: bool = false) -> bool:
	return turret_system.load_prop(turret_id, prop_id, from_warehouse) if turret_system else false


func unload_prop_from_turret_id(turret_id: String, prop_id: String) -> bool:
	return turret_system.unload_prop(turret_id, prop_id) if turret_system else false


## ---- 无限火力模式主循环 ----

func enter_infinite_firepower(seed_value: int = -1) -> void:
	if infinite_firepower_mode:
		return
	infinite_firepower_mode = true
	awaiting_start_pick = false
	awaiting_mode_select = false
	_close_start_pick_layer()
	if seed_value >= 0:
		_if_rng.seed = seed_value
	else:
		_if_rng.randomize()

	# 关闭旧昼夜/营地/旧刷怪/旧 HUD，保留摇杆与设置按钮
	_set_day_night_ui_visible(false)
	_bar_panel_open = false
	if _bar_panel:
		_bar_panel.visible = false
	if _hud_label:
		_hud_label.visible = false
	if _hud_backdrop:
		_hud_backdrop.visible = false
	if _bag_button:
		_bag_button.visible = false
	if _bag_panel:
		_bag_panel.visible = false
	if _spawner:
		_spawner.enabled = false
	if phase_spawner:
		phase_spawner.enabled = false
	if turret_system:
		turret_system.cancel_placement()
		turret_system.visible = false
	if camp_layout:
		camp_layout.visible = false
	if _bar_marker:
		_bar_marker.visible = false
	if cloud_ground:
		cloud_ground.sandbox_mode = true
	if perspective_stage:
		perspective_stage.sandbox_mode = true
	# v5: the IF top bar already has sandbox and settings entries; hide legacy floating buttons.
	if _sandbox_button:
		_sandbox_button.visible = false
	if settings_ui:
		settings_ui.set_floating_button_visible(false)

	# 停掉旧 Player 装填/射击，保留移动、受击、血量与猫猫外观
	if _player:
		_player.combat_locked = true
		_player.hp = _player.max_hp

	# 载入 95 卡配置与模式参数
	if_catalog = InfiniteFirepowerCatalog.new()
	if_catalog.reload()
	if_runtime = InfiniteFirepowerShakerRuntime.new()
	if_runtime.setup(if_catalog, seed_value)
	_if_enemy_catalog = EnemyCatalog.new()
	_if_enemy_catalog.reload()

	if_level = 1
	if_xp = 0
	if_levels_without_rare_plus = 0
	if_pending_level_ups = 0
	_kills = 0
	_running = true

	var cam := _player.get_node_or_null("Camera2D") as Camera2D if _player else null
	if_spawner = InfiniteFirepowerSpawner.new()
	if_spawner.name = "InfiniteFirepowerSpawner"
	if_spawner.setup(if_catalog, _if_enemy_catalog, _player, _entities, _world, cam, seed_value)
	if_spawner.enemy_spawned.connect(_on_if_enemy_spawned)
	if_spawner.boss_spawned.connect(_on_if_boss_spawned)
	add_child(if_spawner)
	if_spawner.enabled = true
	if_spawner.spawn_initial_wave(5)

	if_engine = InfiniteFirepowerCombatEngine.new()
	if_engine.name = "InfiniteFirepowerCombatEngine"
	if_engine.setup(if_catalog, if_runtime, _player, _bullets, func() -> Array: return if_spawner.get_alive_enemies(), seed_value)
	if_engine.liquid_field = _bullets.get_node_or_null("LiquidField") as BulletLiquidField
	if_engine.cup_cast_completed.connect(_on_if_cup_cast)
	_world.add_child(if_engine)
	if_engine.enabled = true

	if_ui = InfiniteFirepowerUI.new()
	if_ui.name = "InfiniteFirepowerUI"
	if_ui.setup(if_catalog, if_runtime)
	if_ui.level_up_picked.connect(_on_if_level_up_picked)
	if_ui.backpack_toggled.connect(func(_open: bool) -> void: _sync_pause())
	if_ui.sandbox_requested.connect(exit_infinite_firepower_to_sandbox)
	if_ui.settings_requested.connect(_on_if_settings_requested)
	add_child(if_ui)
	var motion_cat: Node = _player._visual if _player != null and is_instance_valid(_player) else null
	if_ui.bind_combat_visuals(if_engine, motion_cat)
	_bridge_if_events()
	_refresh_if_hud()


func _bridge_if_events() -> void:
	var rt := if_runtime
	var cat: Node = _player._visual if _player != null and is_instance_valid(_player) else null
	var cat_ref: WeakRef = weakref(cat) if cat != null else null
	var call_cat := func(method: String, args: Array) -> void:
		if cat_ref == null:
			return
		var target: Variant = cat_ref.get_ref()
		if target != null and (target as Object).has_method(method):
			(target as Object).callv(method, args)

	rt.cup_load_started.connect(func(cup_index: int) -> void:
		cup_load_started.emit(cup_index)
		call_cat.call("on_cup_load_started", [cup_index]))
	rt.ingredient_tossed.connect(func(slot_idx: int, item_id: String) -> void:
		ingredient_tossed.emit(slot_idx, item_id)
		call_cat.call("on_ingredient_tossed", [slot_idx, item_id]))
	rt.cup_shake_started.connect(func(cup_index: int) -> void:
		cup_shake_started.emit(cup_index)
		call_cat.call("on_cup_shake_started", [cup_index]))
	rt.cup_shaken.connect(func(product: Dictionary, cocktail_name: String, cup_index: int) -> void:
		cup_shaken.emit(product, cocktail_name, cup_index)
		call_cat.call("on_cup_shaken", [product, cocktail_name, cup_index]))
	rt.shot_fired.connect(func(slots: Array) -> void:
		shot_fired.emit(slots)
		call_cat.call("on_shot_fired", [slots]))
	rt.hook_triggered.connect(func(kind: String, slots: Array) -> void:
		hook_triggered.emit(kind, slots)
		call_cat.call("on_hook_triggered", [kind, slots]))

	# 无头测试保持即时、确定性；实际渲染时播放两段式换杯。
	if DisplayServer.get_name() != "headless":
		rt.animated_transitions = true
		rt.replay_cup_presentation()


func _on_if_enemy_spawned(enemy: Enemy) -> void:
	if enemy != null and is_instance_valid(enemy) and not enemy.died.is_connected(_on_if_enemy_died):
		enemy.died.connect(_on_if_enemy_died)


func _on_if_boss_spawned(_boss: Enemy) -> void:
	if if_ui:
		if_ui.show_toast("大恶魔降临！小心全屏弹幕！", 3.2)


func _on_if_enemy_died(enemy: Enemy) -> void:
	if not infinite_firepower_mode or enemy == null:
		return
	_kills += 1
	var xp_val := int(enemy.get_meta("xp_value", 1))
	var is_elite := bool(enemy.get_meta("is_elite", false))
	spawn_xp_gem(enemy.global_position, xp_val, is_elite)
	if is_elite and if_catalog != null:
		var bonus_cfg: Dictionary = if_catalog.elite_cfg.get("guaranteed_bonus_drop", {})
		var bonus_xp := int(bonus_cfg.get("bonus_xp", 12))
		var card_chance := float(bonus_cfg.get("card_chance", 0.25))
		if _if_rng.randf() < card_chance and if_runtime != null:
			var rare_id := if_catalog.roll_rare_plus_card(_if_rng)
			if not rare_id.is_empty():
				if_runtime.add_card_to_backpack(rare_id)
				if if_ui:
					if_ui.show_toast("精英掉落稀有+道具：%s！" % if_catalog.item_name(rare_id), 2.8)
		else:
			spawn_xp_gem(enemy.global_position + Vector2(18, -12), bonus_xp, true)


func spawn_xp_gem(pos: Vector2, xp_val: int, is_elite: bool = false) -> XpGem:
	if _ground_layer == null or if_catalog == null:
		return null
	var existing := xp_gems()
	if existing.size() >= 120:
		var oldest: XpGem = existing[0] as XpGem
		oldest.xp_value += maxi(1, xp_val)
		if is_elite:
			oldest.is_elite_gem = true
			oldest.gem_color = Color.html("#FFD24A")
		oldest.queue_redraw()
		return oldest
	var gem := XpGem.new()
	gem.setup(
		pos,
		xp_val,
		is_elite,
		if_catalog.xp_magnet_radius(),
		if_catalog.xp_magnet_speed(),
		if_catalog.xp_pickup_radius()
	)
	_ground_layer.add_child(gem)
	return gem


func xp_gems() -> Array:
	var out: Array = []
	if _ground_layer == null:
		return out
	for c in _ground_layer.get_children():
		if c is XpGem and is_instance_valid(c) and not (c as XpGem).collected:
			out.append(c)
	return out


func grant_if_xp(amount: int) -> void:
	if not infinite_firepower_mode or if_catalog == null or amount <= 0:
		return
	if if_level >= if_catalog.max_level():
		return
	if_xp += amount
	var needed := if_catalog.xp_to_next(if_level)
	var leveled := false
	while if_xp >= needed and if_level < if_catalog.max_level():
		if_xp -= needed
		if_level += 1
		if_pending_level_ups += 1
		leveled = true
		if _player != null and is_instance_valid(_player) and _player.is_alive():
			_player.max_hp += 10.0
			if if_catalog.full_heal_on_level_up():
				_player.hp = _player.max_hp
			_player.stats_changed.emit()
		if if_spawner != null:
			if_spawner.set_level(if_level)
		needed = if_catalog.xp_to_next(if_level)
	if leveled and if_ui != null and not if_ui.level_up_open:
		_open_next_if_level_up()


func _open_next_if_level_up() -> void:
	if if_pending_level_ups <= 0 or if_catalog == null or if_runtime == null or if_ui == null:
		return
	if sandbox_mode:
		# 沙盘不弹升级三选一（界面被隐藏，弹出后无法选择）；保留 pending，回正式局再弹
		return
	var roll := if_catalog.roll_level_up_choices(if_level, if_runtime.backpack_ids(), if_levels_without_rare_plus, _if_rng)
	if bool(roll.get("had_rare_plus", false)):
		if_levels_without_rare_plus = 0
	else:
		if_levels_without_rare_plus += 1
	var choices: Array[String] = []
	for c in roll.get("choices", []):
		choices.append(str(c))
	if_ui.open_level_up_choices(if_level, choices)
	_sync_pause()


func _on_if_level_up_picked(card_id: String) -> void:
	if if_runtime != null:
		if_runtime.add_card_to_backpack(card_id)
	if_pending_level_ups = maxi(0, if_pending_level_ups - 1)
	if if_pending_level_ups > 0:
		_open_next_if_level_up()
	else:
		_sync_pause()
		_refresh_if_hud()


var _if_hud_deferred_pending: bool = false
var _if_hud_deferred_slots: Array = []


func _on_if_cup_cast(res: Dictionary) -> void:
	_if_hud_deferred_slots = res.get("executed_slots", [])
	if not _if_hud_deferred_pending:
		_if_hud_deferred_pending = true
		call_deferred("_flush_if_hud_deferred")


func _flush_if_hud_deferred() -> void:
	_if_hud_deferred_pending = false
	var slots := _if_hud_deferred_slots
	_if_hud_deferred_slots = []
	_refresh_if_hud(slots)


func _tick_infinite_firepower(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or not _player.is_alive():
		return
	# 吸附与拾取经验宝石
	var gained := 0
	for g in xp_gems():
		var gem := g as XpGem
		if gem.step_toward_player(_player.global_position, delta):
			gained += gem.xp_value
			gem.queue_free()
	if gained > 0:
		grant_if_xp(gained)
	_if_hud_accum += delta
	if _if_hud_accum >= 0.12:
		_if_hud_accum = 0.0
		_refresh_if_hud()


func _refresh_if_hud(executed_slots: Array = []) -> void:
	if if_ui == null or if_catalog == null or _player == null:
		return
	var alive_n := if_spawner.alive_count() if if_spawner != null else 0
	if_ui.refresh_hud(
		if_level,
		if_xp,
		if_catalog.xp_to_next(if_level),
		_player.hp,
		_player.max_hp,
		_kills,
		alive_n,
		executed_slots
	)


func _sync_2d_world_occlusion() -> void:
	## PerspectiveStage3D (CanvasLayer 1) 覆盖全屏不透明 3D 画面，
	## 处于开启状态时隐藏其背后不可见的整个 2D _world（不改各子节点的局部 visible，物理与逻辑照常运行），
	## eliminates 1,000~2,500+ invisible 2D draw calls per frame.
	var occluded := perspective_stage != null and is_instance_valid(perspective_stage) and perspective_stage.visible
	if occluded == _world_2d_occluded_by_3d and (_world == null or _world.visible == (not occluded)):
		return
	_world_2d_occluded_by_3d = occluded
	if _world != null and is_instance_valid(_world):
		_world.visible = not occluded
