extends Node2D
## Real-game shooting showcase for the v6 slime soft-body liquid bullets.
## Drives the actual CombatRun (player reload/shake/fire loop, real bullets,
## real BulletLiquidField, real enemies) with scripted target placement.
##   xvfb-run -a godot --path . --resolution 720x1280 --fixed-fps 60 \
##     --write-movie /workspace/liquid-natural/softball/slime-bullet-shooting-v1.avi \
##     res://tools/bullet_slime_shooting_demo.tscn

const ZOOM := 2.0
const LIQUID_BLUE := Color(0.38, 0.76, 1.0)

var run: CombatRun
var player: Player
var field: BulletLiquidField
var bullets_node: Node2D
var entities: Node2D
var cam: Camera2D
var font: Font
var label: Label
var _t := 0.0
var _targets: Array = []
var _phase := -1
var _walls: Array = [] ## [a, b]
var _parked: Dictionary = {}
var _merges_seen := 0
var _last_blob_count := 0


func _ready() -> void:
	_slow = OS.get_cmdline_user_args().has("--slowmo")
	if _slow:
		Engine.time_scale = 0.25
		END_AT = 8.0
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	run = main.get_node("CombatRun") as CombatRun
	run._bg.z_index = -20
	if run.awaiting_start_pick:
		run.choose_start_shaker("tin")
	player = run._player
	bullets_node = run._bullets
	entities = run._entities
	field = bullets_node.get_node("LiquidField") as BulletLiquidField
	run._spawner.enabled = false
	# Demo pacing only: shorter reload show so more volleys fit in the clip.
	var sh: Dictionary = run.balance.raw.get("shaker", {})
	sh["show_seconds"] = 0.22
	sh["shake_seconds"] = 0.3
	run.balance.raw["shaker"] = sh
	run.deck.add_to_backpack("base_spirit", 9)
	for c in player.get_children():
		if c is Camera2D:
			cam = c
	if cam:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(1.6, 1.6)
		cam.position = Vector2(0, -110)
	# Real game floor grid for refraction to read on.
	var stripes := Node2D.new()
	stripes.set_script(load("res://tools/bullet_natural_bg.gd"))
	stripes.z_index = -5
	run._world.add_child(stripes)
	run._world.move_child(stripes, 1)
	var grid := Node2D.new()
	grid.z_index = -4
	run._world.add_child(grid)
	run._world.move_child(grid, 1)

	var walls_draw := _WallsDraw.new()
	walls_draw.demo = self
	walls_draw.z_index = -3
	run._world.add_child(walls_draw)

	var overlay := CanvasLayer.new()
	overlay.layer = 30
	add_child(overlay)
	label = Label.new()
	label.position = Vector2(24, 860)
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6, 0.97))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 7)
	overlay.add_child(label)


func _spawn_target(pos: Vector2, hp := 60.0) -> Enemy:
	var e := Enemy.new()
	e.setup(run.balance, player, pos)
	entities.add_child(e)
	e.max_hp = hp
	e.hp = hp
	e.move_speed = 0.0
	e.set_physics_process(false)
	run._spawner._alive.append(e)
	_targets.append(e)
	return e


func _clear_targets() -> void:
	for e in _targets:
		if is_instance_valid(e):
			e.queue_free()
	_targets.clear()


func _set_walls(list: Array) -> void:
	field.clear_walls()
	_walls = list
	for w in list:
		field.add_wall(w[0], w[1])


var _slow := false
var END_AT := 9.0


func _physics_process(delta: float) -> void:
	_t += delta
	for c in bullets_node.get_children():
		if c is Bullet:
			(c as Bullet).color = LIQUID_BLUE
	for dd in field._drops:
		dd["color"] = LIQUID_BLUE
	for dd in field._splashes:
		dd["color"] = LIQUID_BLUE
	for dd in field._splash_cores:
		dd["color"] = LIQUID_BLUE
	for dd in field._splash_rings:
		dd["color"] = LIQUID_BLUE
	if Engine.get_physics_frames() % 10 == 0:
		print("t=%.2f wall_splash=%d enemy_splash=%d drops=%d parked=%d" % [_t, field.splash_wall_events, field.splash_enemy_events, field.splash_drop_count(), _parked.size()])
	for e in _targets:
		if is_instance_valid(e):
			e.velocity = Vector2.ZERO
	if _t < (3.6 if _slow else 4.4):
		if _phase != 0:
			_phase = 0
			_clear_targets()
			_set_walls([])
			_spawn_target(Vector2(-70, -300), 400.0)
			_spawn_target(Vector2(80, -330), 400.0)
			_spawn_target(Vector2(0, -430), 400.0)
			if cam:
				cam.zoom = Vector2(2.2, 2.2) if _slow else Vector2(1.5, 1.5)
				cam.position = Vector2(0, -170) if _slow else Vector2(0, -110)
		label.text = "实机射击 · 水滴子弹撞到怪身上\n命中点炸开水花：顺势前溅 + 四周飞溅 + 水冠圆环"
	else:
		if _phase != 1:
			_phase = 1
			_clear_targets()
			_set_walls([[Vector2(-170, -260), Vector2(170, -260)]])
			# Clear leftover enemy-hit spray from the previous phase (targets stood behind the wall line).
			field._splashes.clear()
			field._splash_cores.clear()
			field._splash_rings.clear()
			field._drops.clear()
			if cam:
				cam.zoom = Vector2(2.6, 2.6) if _slow else Vector2(1.8, 1.8)
				cam.position = Vector2(0, -190) if _slow else Vector2(0, -120)
		label.text = "实机射击 · 水滴子弹撞墙\n贴墙拍扁，水花沿墙面向两侧扇形溅开、向外弹起（不穿墙）"
		_park_on_walls()

	if _t >= END_AT:
		get_tree().quit()


func _park_on_walls() -> void:
	## Bullets that reach the obstacle stop against it (like hitting a wall),
	## so the soft ring squashes on it and later shots catch up and fuse.
	for c in bullets_node.get_children():
		if not (c is Bullet):
			continue
		var b := c as Bullet
		if not b.is_in_flight() or b.is_landing() or b.has_meta("liquid_absorbed"):
			continue
		if _parked.has(b.get_instance_id()):
			var pp: Vector2 = _parked[b.get_instance_id()]
			b.global_position = pp
			b.set_meta("liquid_pin", pp)
			continue
		for w in _walls:
			var a: Vector2 = w[0]
			var e: Vector2 = w[1]
			if b.velocity.y < 0.0 and b.global_position.y <= a.y + b.radius * 1.3 \
					and b.global_position.x >= minf(a.x, e.x) and b.global_position.x <= maxf(a.x, e.x):
				var pp2 := Vector2(b.global_position.x, a.y + b.radius * 1.3)
				_parked[b.get_instance_id()] = pp2
				b.set_physics_process(false)
				b.global_position = pp2
				b.set_meta("liquid_pin", pp2)
				b.set_meta("liquid_speed_override", 0.0)
				b.velocity = Vector2.ZERO
				break


func _release_parked() -> void:
	for c in bullets_node.get_children():
		if c is Bullet and _parked.has(c.get_instance_id()):
			(c as Bullet).set_meta("liquid_absorbed", true)
			(c as Bullet)._spent = true
			(c as Bullet).queue_free()
	_parked.clear()


class _WallsDraw extends Node2D:
	var demo: Node

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if demo == null:
			return
		for w in demo._walls:
			draw_line(w[0], w[1], Color(0.80, 0.84, 0.92, 0.95), 10.0, true)
			draw_line(w[0] + Vector2(0, 5), w[1] + Vector2(0, 5), Color(0.45, 0.50, 0.60, 0.8), 3.0, true)
