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
var _bg: ColorRect
var _kills: int = 0
var _running: bool = true
var _drop_rng := RandomNumberGenerator.new()
## 开局三选一（rules.start_shaker_pick）
var _pick_layer: Control
var awaiting_start_pick: bool = false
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
## Sandbox: props taken from the ground, waiting for the player to leave their
## pickup range before a fresh copy respawns in place. Each entry: {"id", "pos"}.
var _sandbox_pending_respawns: Array = []
var _bag_delete_button: Button
var _selected_backpack_id: String = ""

const PICKUP_REACH := 26.0
const SANDBOX_DUMMY_HP := 9999.0
## Where the last enemy died, so harvest bonus drops land there too.
var _last_kill_pos: Vector2 = Vector2.ZERO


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
	# Ground drops sit above the floor but under cats and enemies.
	_ground_layer = Node2D.new()
	_ground_layer.name = "GroundDrops"
	_world.add_child(_ground_layer)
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
			_last_kill_pos = ee.global_position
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
	var spread := 0
	for id in ids:
		if design.has_shaker(id) and not design.has_ingredient(id):
			_unlock_shaker(id)
			continue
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


func _physics_process(_delta: float) -> void:
	_try_sandbox_respawns()
	_try_pickup_nearby()


## Sandbox: respawn a queued prop in place only after the player center is
## farther than the pickup reach (player radius + PICKUP_REACH) from that spot.
func _try_sandbox_respawns() -> void:
	if not sandbox_mode or _sandbox_pending_respawns.is_empty():
		return
	if _player == null:
		return
	var reach := _player._radius + PICKUP_REACH
	var still_waiting: Array = []
	for entry in _sandbox_pending_respawns:
		var pos: Vector2 = entry["pos"]
		if _player.global_position.distance_to(pos) > reach:
			spawn_ground_pickup(str(entry["id"]), pos)
		else:
			still_waiting.append(entry)
	_sandbox_pending_respawns = still_waiting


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
	if sandbox_mode and id != "" and not put_back:
		_sandbox_pending_respawns.append({"id": id, "pos": pos})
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
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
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


## Backpack panel: slides in from the right, shows only the draw pile.

const BAG_PANEL_WIDTH := 400.0
const BAG_SLIDE_SECONDS := 0.28

var _bag_open: bool = false
var _bag_tween: Tween
var _bag_box: BagPhysicsBox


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
	get_tree().paused = backpack_panel_visible() or pickup_showcase_visible()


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


## Enter sandbox from the opening screen: all props on the ground + one dummy.
func enter_sandbox() -> void:
	if sandbox_mode:
		return
	if not awaiting_start_pick and _sandbox_dummy != null:
		return
	sandbox_mode = true
	awaiting_start_pick = false
	var cup := design.default_shaker_id() if design else "tin"
	if _player:
		_player.equip_shaker(cup)
		_player.combat_locked = false
	if _spawner:
		_spawner.enabled = false
		_spawner.stop()
		for enemy in _spawner.get_alive_enemies():
			if enemy != null and is_instance_valid(enemy):
				enemy.queue_free()
	if _ground_layer:
		for child in _ground_layer.get_children():
			child.queue_free()
	if _sandbox_button:
		_sandbox_button.visible = false
	_close_start_pick_layer()
	_spawn_sandbox_layout()
	_refresh_hud()


func _close_start_pick_layer() -> void:
	if _pick_layer:
		var layer := _pick_layer.get_parent()
		if layer:
			layer.queue_free()
		_pick_layer = null


func sandbox_dummy() -> Enemy:
	return _sandbox_dummy


func sandbox_ground_item_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for p in ground_pickups():
		out.append((p as GroundPickup).item_id)
	out.sort()
	return out


func _spawn_sandbox_layout() -> void:
	_spawn_sandbox_dummy()
	_spawn_sandbox_props()


func _spawn_sandbox_dummy() -> void:
	if _entities == null or _player == null or balance == null:
		return
	var e := Enemy.new()
	e.name = "SandboxDummy"
	e.setup_training_dummy(balance, _player, Vector2(0, -220), SANDBOX_DUMMY_HP)
	_entities.add_child(e)
	if _spawner:
		_spawner.track_enemy(e)
	# Sandbox dummy should not feed the normal drop table.
	e.died.connect(func(_ee: Enemy) -> void:
		_sandbox_dummy = null
		_refresh_hud()
	, CONNECT_ONE_SHOT)
	_sandbox_dummy = e


func _spawn_sandbox_props() -> void:
	if design == null:
		return
	var ids := design.all_ingredient_ids()
	# Wider than two pickup reaches (player radius 30 + reach 26, doubled = 112),
	# so walking up to one prop does not also enter a neighbor's pickup range.
	var cols := 4
	var spacing := 216.0
	var start_x := -float(cols - 1) * spacing * 0.5
	var start_y := 160.0
	for i in ids.size():
		var col := i % cols
		var row := int(i / cols)
		var pos := Vector2(start_x + float(col) * spacing, start_y + float(row) * spacing)
		spawn_ground_pickup(str(ids[i]), pos)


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
	_hud_label.text = "\n".join(PackedStringArray([
		"meowjito v%s  %s  %s" % [GameVersion.STRING, state, _player.get_phase_name()],
		"生命 %s   击杀 %d   场上敌人 %d" % [hp_txt, _kills, alive],
		"背包 %d/%d   弃牌 %d   本轮 %s" % [deck.backpack_count(), deck.backpack_max, deck.discard_count(), load_txt],
		"杯子 %s  %d发/%s   shotState %s" % [cup_name, shots, pattern, flags_txt],
		"射程 %.0f  移速 %.0f" % [
			float(stats.get(StatIds.RANGE, 0.0)),
			float(stats.get(StatIds.MOVE_SPEED, 0.0)),
		],
		"下方居中摇杆移动；三槽装填→摇杯 merge→按杯型连射液体弹" if not sandbox_mode else "沙盘：地上道具可捡，原地再生；点背包道具可删除",
	]))
