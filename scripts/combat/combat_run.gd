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
## 右下角「背包」按钮 + 只读背包面板
var _bag_button: Button
var _bag_panel: PanelContainer
var _bag_list: VBoxContainer
var _bg: ColorRect
var _kills: int = 0
var _running: bool = true
var _drop_rng := RandomNumberGenerator.new()
## 开局三选一（rules.start_shaker_pick）
var _pick_layer: Control
var awaiting_start_pick: bool = false
## 局内掉到的杯子（解锁记录；v0 不中途换杯）
var unlocked_shakers: Array[String] = []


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
	_begin_start_pick_if_needed()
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
	var liquid_field := BulletLiquidField.new()
	liquid_field.name = "LiquidField"
	_bullets.add_child(liquid_field)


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
	for id in ids:
		if design.has_shaker(id) and not design.has_ingredient(id):
			_unlock_shaker(id)
			continue
		if deck.free_slots() <= 0:
			break
		if deck.add_to_backpack(id, 1) > 0 and _player:
			_player.ingredient_gained.emit(id)


func _unlock_shaker(id: String) -> void:
	if not unlocked_shakers.has(id):
		unlocked_shakers.append(id)
	_refresh_hud()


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
	_build_backpack_ui(root)


## ---- 背包面板（只读：名 / 数量 / flag 色点 / 效果 special·note）----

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

	_bag_panel = PanelContainer.new()
	_bag_panel.name = "BackpackPanel"
	_bag_panel.visible = false
	_bag_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# 右列；整体抬到摇杆上方（摇杆顶约 y=1030），所以可以往左放宽，文字不被裁
	_bag_panel.offset_left = -400
	_bag_panel.offset_top = -880
	_bag_panel.offset_right = -16
	_bag_panel.offset_bottom = -262
	_bag_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.08, 0.07, 0.11, 0.94)
	psb.border_color = Color(1, 1, 1, 0.8)
	psb.set_border_width_all(3)
	psb.set_corner_radius_all(20)
	psb.content_margin_left = 20
	psb.content_margin_right = 20
	psb.content_margin_top = 16
	psb.content_margin_bottom = 16
	_bag_panel.add_theme_stylebox_override("panel", psb)
	root.add_child(_bag_panel)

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
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_bag_list = VBoxContainer.new()
	_bag_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_list.add_theme_constant_override("separation", 8)
	_bag_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(_bag_list)


func toggle_backpack_panel() -> void:
	if _bag_panel == null:
		return
	_bag_panel.visible = not _bag_panel.visible
	if _bag_panel.visible:
		refresh_backpack_panel()


func backpack_panel_visible() -> bool:
	return _bag_panel != null and _bag_panel.visible


## 背包条目：背包抽牌堆 + 弃牌堆 + 本轮已抽出的装填，按 id 合并计数。
func backpack_entries() -> Array:
	if deck == null:
		return []
	var extra: Array = _player.current_load_ids() if _player else []
	var out: Array = []
	for row in deck.owned_counts(extra):
		var id := str(row.get("id", ""))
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
			"count": int(row.get("count", 0)),
			"flag": flag,
			"flag_color": design.flag_color(flag) if design and not flag.is_empty() else Color.WHITE,
			"effect": effect,
		})
	return out


func refresh_backpack_panel() -> void:
	if _bag_list == null:
		return
	for c in _bag_list.get_children():
		_bag_list.remove_child(c)
		c.queue_free()
	var entries := backpack_entries()
	var total := 0
	for e in entries:
		total += int(e.get("count", 0))
	var title := _bag_panel.find_child("Title", true, false) as Label
	if title:
		title.text = "背包 %d/%d（只读）" % [total, deck.backpack_max if deck else 12]
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "背包是空的"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UiFont.apply_to_control(empty, 26)
		_bag_list.add_child(empty)
		return
	for e in entries:
		_bag_list.add_child(_make_backpack_row(e))


func _make_backpack_row(e: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := _FlagDot.new()
	dot.dot_color = e.get("flag_color", Color.WHITE)
	dot.custom_minimum_size = Vector2(26, 40)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(dot)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var name_l := Label.new()
	name_l.text = "%s ×%d" % [str(e.get("name", "")), int(e.get("count", 0))]
	UiFont.apply_to_control(name_l, 28)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_l)
	var eff := str(e.get("effect", ""))
	if not eff.is_empty():
		var eff_l := Label.new()
		eff_l.text = eff
		eff_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eff_l.modulate = Color(1.0, 0.9, 0.7, 1.0)
		UiFont.apply_to_control(eff_l, 22)
		eff_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(eff_l)
	return row


class _FlagDot extends Control:
	var dot_color: Color = Color.WHITE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 10.0, dot_color)
		draw_arc(c, 10.0, 0.0, TAU, 20, Color(0.05, 0.04, 0.04, 0.9), 2.0, true)


func _on_joystick_dir(dir: Vector2) -> void:
	if awaiting_start_pick:
		return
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


## ---- 开局调酒器三选一 ----

func _begin_start_pick_if_needed() -> void:
	if design == null or not design.start_pick_enabled():
		return
	var choices := design.start_pick_choices()
	if choices.is_empty():
		return
	awaiting_start_pick = true
	if _player:
		_player.combat_locked = true
	if _spawner:
		_spawner.enabled = false
	_build_start_pick_ui(choices)


func _build_start_pick_ui(choices: PackedStringArray) -> void:
	var layer := CanvasLayer.new()
	layer.name = "StartPickLayer"
	layer.layer = 20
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
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -300
	box.offset_right = 300
	box.offset_top = -420
	box.offset_bottom = 420
	box.add_theme_constant_override("separation", 26)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(box)

	var title := Label.new()
	title.text = "开局调酒器三选一"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(title, 44)
	box.add_child(title)

	for id in choices:
		box.add_child(_make_pick_card(str(id)))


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
	if not awaiting_start_pick:
		return
	if design and not design.has_shaker(id):
		return
	awaiting_start_pick = false
	if _player:
		_player.equip_shaker(id)
		_player.combat_locked = false
	if _spawner and _running:
		_spawner.enabled = true
	if _pick_layer:
		var layer := _pick_layer.get_parent()
		if layer:
			layer.queue_free()
		_pick_layer = null
	_refresh_hud()


func _restart() -> void:
	get_tree().reload_current_scene()


func _refresh_hud() -> void:
	if _bag_panel != null and _bag_panel.visible:
		refresh_backpack_panel()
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
