extends Node2D
class_name CombatRun

## 一场可玩的幸存者基础循环：世界、玩家、刷怪、子弹、HUD、摇杆。

var balance: CombatBalance
var inventory: Inventory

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


func _ready() -> void:
	balance = CombatBalance.load_defaults()
	inventory = Inventory.new(ItemCatalog, balance.player_base_stats())
	_build_world()
	_build_player()
	_build_spawner()
	_build_ui()
	_refresh_hud()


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
	# 简单网格感：几条淡线参考（占位）
	_entities = Node2D.new()
	_entities.name = "Entities"
	_world.add_child(_entities)
	_bullets = Node2D.new()
	_bullets.name = "Bullets"
	_world.add_child(_bullets)


func _build_player() -> void:
	_player = Player.new()
	_player.setup(inventory, balance, _bullets, func() -> Array: return _spawner.get_alive_enemies() if _spawner else [])
	_player.global_position = Vector2.ZERO
	_entities.add_child(_player)
	_player.stats_changed.connect(_refresh_hud)
	_player.died.connect(_on_player_died)
	_player.fired.connect(func(_b: Bullet) -> void: pass)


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
		e.died.connect(func(_ee: Enemy) -> void:
			_kills += 1
			_refresh_hud()
		)
	)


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
	_hud_label.offset_bottom = 220
	_hud_label.add_theme_font_size_override("font_size", 22)
	_hud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hud_label)

	_overlay = Label.new()
	_overlay.visible = false
	_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_overlay.offset_left = -280
	_overlay.offset_top = -80
	_overlay.offset_right = 280
	_overlay.offset_bottom = 80
	_overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay.add_theme_font_size_override("font_size", 36)
	_overlay.text = "你挂了\n点摇杆外任意处或按 R 重开"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_overlay)

	_joystick = HudJoystick.new()
	var jx := balance.get_float("joystick", "anchor_x", 0.28)
	var jy := balance.get_float("joystick", "anchor_y", 0.88)
	_joystick.configure(
		balance.get_float("joystick", "base_radius", 96.0),
		balance.get_float("joystick", "knob_radius", 42.0),
		balance.get_float("joystick", "deadzone", 0.12)
	)
	root.add_child(_joystick)
	# 固定在下方偏左，避开顶部 HUD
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
	# 简单重载主场景
	get_tree().reload_current_scene()


func _refresh_hud() -> void:
	if _hud_label == null or _player == null:
		return
	var stats := inventory.get_stats() if inventory else {}
	var alive := _spawner.alive_count() if _spawner else 0
	var hp_txt := "%.0f/%.0f" % [_player.hp, _player.max_hp]
	var state := "战斗中" if _player.is_alive() else "已阵亡"
	_hud_label.text = "\n".join(PackedStringArray([
		"meowjito v%s  %s" % [GameVersion.STRING, state],
		"生命 %s   击杀 %d   场上敌人 %d" % [hp_txt, _kills, alive],
		"伤害 %.0f  射速 %.1f/s  射程 %.0f  移速 %.0f" % [
			float(stats.get(StatIds.DAMAGE, 0.0)),
			float(stats.get(StatIds.FIRE_RATE, 0.0)),
			float(stats.get(StatIds.RANGE, 0.0)),
			float(stats.get(StatIds.MOVE_SPEED, 0.0)),
		],
		"下方摇杆移动，自动射击最近敌人",
	]))
