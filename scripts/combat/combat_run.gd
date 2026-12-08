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
var _hud_label: Label
var _overlay: Label
var _joystick: HudJoystick
var _bg: ColorRect
var _kills: int = 0
var _running: bool = true
var _drop_rng := RandomNumberGenerator.new()


func _ready() -> void:
	balance = CombatBalance.load_defaults()
	inventory = Inventory.new(ItemCatalog, balance.player_base_stats())
	design = DesignCatalog.new()
	design.reload()
	var load_max := int(balance.get_float("shaker", "load_max", 3.0))
	var bag_max := design.backpack_max() if design else 12
	deck = AmmoDeck.new(load_max, -1, bag_max)
	_drop_rng.randomize()
	_give_starting_ammo()
	_build_world()
	_build_player()
	_build_spawner()
	_build_ui()
	_refresh_hud()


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
	_world.add_child(_bg)
	_entities = Node2D.new()
	_entities.name = "Entities"
	_world.add_child(_entities)
	_bullets = Node2D.new()
	_bullets.name = "Bullets"
	_world.add_child(_bullets)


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
			_try_drop(ee)
			_refresh_hud()
		)
	)


func _try_drop(enemy: Enemy) -> void:
	if design == null or deck == null or enemy == null:
		return
	var kind := enemy.tier if enemy.tier != "" else "normal"
	var ids := DropTable.roll_drops(design, kind, _drop_rng)
	# harvest：额外一次普通掉落掷骰
	if _player and _player.current_shot_state() != null:
		var chance := _player.current_shot_state().harvest_bonus_chance()
		if chance > 0.0 and _drop_rng.randf() < chance:
			var bonus := DropTable.roll_drops(design, "normal", _drop_rng)
			for b in bonus:
				ids.append(b)
	for id in ids:
		if deck.free_slots() <= 0:
			break
		if deck.add_to_backpack(id, 1) > 0 and _player:
			_player.ingredient_gained.emit(id)


func _on_ingredient_gained(ingredient_id: String) -> void:
	if ingredient_id == "__harvest__":
		# 击杀钩子：再掷一次普通掉落
		if design and deck and deck.free_slots() > 0:
			var ids := DropTable.roll_drops(design, "normal", _drop_rng)
			for id in ids:
				if deck.add_to_backpack(id, 1) > 0:
					pass
		_refresh_hud()
		return
	_refresh_hud()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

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

	_joystick = HudJoystick.new()
	var jx := balance.get_float("joystick", "anchor_x", 0.5)
	var jy := balance.get_float("joystick", "anchor_y", 0.88)
	_joystick.configure(
		balance.get_float("joystick", "base_radius", 96.0),
		balance.get_float("joystick", "knob_radius", 42.0),
		balance.get_float("joystick", "deadzone", 0.12)
	)
	root.add_child(_joystick)
	_joystick.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_joystick.position = Vector2(
		720.0 * jx - _joystick.size.x * 0.5,
		1280.0 * jy - _joystick.size.y * 0.5
	)
	_joystick.direction_changed.connect(_on_joystick_dir)


func _on_joystick_dir(dir: Vector2) -> void:
	if _player and _player.is_alive():
		_player.set_move_intent(dir)


func _on_player_died() -> void:
	_running = false
	if _spawner:
		_spawner.stop()
	if _player:
		_player.set_move_intent(Vector2.ZERO)
	_overlay.visible = true
	_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if not _overlay.visible:
		return
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_R:
		_restart()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		_restart()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch and event.pressed:
		_restart()
		get_viewport().set_input_as_handled()


func _restart() -> void:
	get_tree().reload_current_scene()


func _refresh_hud() -> void:
	if _hud_label == null or _player == null:
		return
	var stats := inventory.get_stats() if inventory else {}
	var alive := _spawner.alive_count() if _spawner else 0
	var hp_txt := "%.0f/%.0f" % [_player.hp, _player.max_hp]
	var state := "战斗中" if _player.is_alive() else "已阵亡"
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
	_hud_label.text = "\n".join(PackedStringArray([
		"meowjito v%s  %s  %s" % [GameVersion.STRING, state, _player.get_phase_name()],
		"生命 %s   击杀 %d   场上敌人 %d" % [hp_txt, _kills, alive],
		"背包 %d/%d   弃牌 %d   本轮 %s" % [deck.backpack_count(), deck.backpack_max, deck.discard_count(), load_txt],
		"杯子 %s  %d发/%s   shotState %s" % [cup_name, shots, pattern, flags_txt],
		"射程 %.0f  移速 %.0f" % [
			float(stats.get(StatIds.RANGE, 0.0)),
			float(stats.get(StatIds.MOVE_SPEED, 0.0)),
		],
		"下方居中摇杆移动；三槽装填→摇杯 merge→按杯型连射液体弹",
	]))
