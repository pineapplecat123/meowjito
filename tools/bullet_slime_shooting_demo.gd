extends Node2D
## Real-game shooting showcase for the v6 slime soft-body liquid bullets.
## Drives the actual CombatRun (player reload/shake/fire loop, real bullets,
## real BulletLiquidField, real enemies) with scripted target placement.
##   xvfb-run -a godot --path . --resolution 720x1280 --fixed-fps 60 \
##     --write-movie /workspace/liquid-natural/softball/slime-bullet-shooting-v1.avi \
##     res://tools/bullet_slime_shooting_demo.tscn

const END_AT := 13.0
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


func _physics_process(delta: float) -> void:
	_t += delta
	# Show the approved v6 blue liquid tint on the real game's base-spirit shots
	# (base_spirit colour is pale cream, which reads grey on the dark arena).
	for c in bullets_node.get_children():
		if c is Bullet:
			(c as Bullet).color = LIQUID_BLUE
	for dd in field._drops:
		dd["color"] = LIQUID_BLUE
	if Engine.get_physics_frames() % 15 == 0:
		var nb := 0
		for c in bullets_node.get_children():
			if c is Bullet and (c as Bullet).is_in_flight():
				nb += 1
		print("t=%.2f bullets=%d blobs=%d parked=%d" % [_t, nb, field.soft_blob_count(), _parked.size()])
	# Keep targets from moving (they are range dummies).
	for e in _targets:
		if is_instance_valid(e):
			e.velocity = Vector2.ZERO

	if _t < 4.6:
		if _phase != 0:
			_phase = 0
			_clear_targets()
			_set_walls([])
			_spawn_target(Vector2(20, -300), 400.0)
			_spawn_target(Vector2(-120, -250), 400.0)
		label.text = "射击 · 发射惯性拉伸 → 回弹晃动\n飞行中空气阻力拉成流线水滴形：圆头、尾部收窄"
	elif _t < 8.8:
		if _phase != 1:
			_phase = 1
			_clear_targets()
			# One target straight ahead, behind the wall, so shots fly straight up into it.
			_spawn_target(Vector2(0, -350), 400.0)
			_set_walls([[Vector2(-150, -250), Vector2(150, -250)]])
			if cam:
				cam.zoom = Vector2(ZOOM, ZOOM)
				cam.position = Vector2(0, -110)
		label.text = "连射撞墙 · 急停惯性前冲压扁、向两侧摊开\n后发追上前发 → 融合成大液团"
		_park_on_walls()
	else:
		if _phase != 2:
			_phase = 2
			_clear_targets()
			_set_walls([])
			_release_parked()
			_spawn_target(Vector2(-90, -290), 400.0)
			_spawn_target(Vector2(90, -290), 400.0)
			if cam:
				cam.zoom = Vector2(2.4, 2.4)
				cam.position = Vector2(0, -120)
			Engine.time_scale = 0.5
		label.text = "慢动作近景 · 发射拉伸 / 空气阻力形变\n高光 · 薄水边 · 折射质感"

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
