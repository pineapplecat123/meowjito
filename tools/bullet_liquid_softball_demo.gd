extends Node2D
## Soft-ball liquid demo (Movie Maker 720×1280).
## Rest = circle; motion direction/speed tug the spring surface.
##   xvfb-run -a godot --path . --resolution 720x1280 --fixed-fps 60 \
##     --write-movie /workspace/liquid-natural/softball/softball-v1.avi \
##     res://tools/bullet_liquid_softball_demo.tscn

const ZOOM := 3.4
const SPEED := 1120.0
const LIFE := 3.2
const FIRST_FIRE := 0.08
const GAP := 0.35
const END_AT := 16.0
const CAM_BIAS := Vector2(0, -24)

var balance: CombatBalance
var font: Font
var field: BulletLiquidField
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var bullet: Bullet = null
var _t := 0.0
var _shot := 0
var _shot_t0 := 0.0
var _next_fire := FIRST_FIRE
var _end_pos := Vector2.ZERO
var _cam_pos := Vector2.ZERO
var _pinned: Bullet = null


func _ready() -> void:
	balance = CombatBalance.load_defaults()
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	var bg := ColorRect.new()
	bg.color = Color(0.10, 0.12, 0.16)
	bg.size = Vector2(8000, 8000)
	bg.position = Vector2(-4000, -4000)
	bg.z_index = -20
	add_child(bg)
	var stripes := Node2D.new()
	stripes.z_index = -15
	stripes.set_script(load("res://tools/bullet_natural_bg.gd"))
	add_child(stripes)
	var grid := Node2D.new()
	grid.set_script(load("res://tools/meow_demo_grid.gd"))
	grid.z_index = -10
	add_child(grid)
	field = BulletLiquidField.new()
	field.name = "LiquidField"
	add_child(field)
	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	_cam_pos = Vector2.ZERO + CAM_BIAS
	cam.position = _cam_pos
	add_child(cam)
	cam.make_current()
	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(36, 36), 44, Color(1, 1, 1, 0.96))
	label_title.text = "粒子流体液体\n惯性变形 · 物理断开"
	label_info = _mk_label(Vector2(36, 150), 32, Color(1.0, 0.88, 0.55, 0.96))


func _mk_label(pos: Vector2, size: int, col: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 7)
	overlay.add_child(l)
	return l


func _alive(b) -> bool:
	return b != null and is_instance_valid(b) and not b.is_queued_for_deletion() and not b._spent


func _physics_process(delta: float) -> void:
	_t += delta
	# Phase A: pinned body with changing speed so particle inertia deforms/splits.
	if _t < 5.5:
		if _pinned == null:
			_pinned = _spawn_pinned(Vector2(0, 0), SPEED)
			label_info.text = "钉住观察 · 粒子团\n加减速拉长后断开"
		# Speed pulses → rear particles lag / overrun (physical deformation).
		var pulse := 0.55 + 0.45 * sin(_t * 3.4)
		var boost := 1.0
		if fmod(_t, 1.15) < 0.18:
			boost = 1.85
		elif fmod(_t, 1.15) < 0.36:
			boost = 0.40
		var spd := SPEED * pulse * boost
		if _alive(_pinned):
			_pinned.set_meta("liquid_speed_override", spd)
			_pinned.velocity = Vector2.DOWN * spd
		label_info.text = "钉住观察 · 速度 %.0f\n粒子惯性拉长 / 断开" % spd
		_cam_pos = Vector2(0, 0) + CAM_BIAS
		cam.position = _cam_pos
		if _t >= 5.45 and _alive(_pinned):
			_pinned.queue_free()
			_pinned = null
		if _t >= END_AT:
			get_tree().quit()
		return

	# Phase B: real long flights (muzzle-fast → slow → settle).
	var alive := _alive(bullet)
	if not alive and _t >= _next_fire and _t < END_AT - 1.2 and _shot < 3:
		_fire()
		alive = true
	if alive:
		_end_pos = bullet.global_position
	var target: Vector2 = (bullet.global_position if alive else _end_pos) + CAM_BIAS
	_cam_pos = target
	cam.position = _cam_pos

	var phase := "等待下一发"
	if alive:
		if bullet.is_landing():
			phase = "落地淡出 · 弹体回圆"
		else:
			var sp := bullet.velocity.length()
			phase = "飞行中 · 速度 %.0f\n粒子流体" % sp
	label_info.text = "第 %d 发长飞行\n%s" % [max(_shot, 1), phase]

	if not alive and _shot > 0 and _t > _shot_t0 + 0.4:
		_next_fire = minf(_next_fire, _t + GAP)

	if _t >= END_AT:
		get_tree().quit()


func _spawn_pinned(pos: Vector2, speed: float) -> Bullet:
	var b := Bullet.new()
	b.muzzle_speed_mul = balance.get_float("bullet", "muzzle_speed_mul", b.muzzle_speed_mul)
	b.end_speed_mul = balance.get_float("bullet", "end_speed_mul", b.end_speed_mul)
	b.landing_seconds = balance.get_float("bullet", "landing_seconds", b.landing_seconds)
	b.setup(pos, Vector2.DOWN, speed, 1.0, 8.0,
		balance.get_float("bullet", "radius", 15.0),
		Color(0.55, 0.82, 1.0), "liquid", "tin")
	add_child(b)
	b.set_physics_process(false)
	b.velocity = Vector2.DOWN * speed
	b.set_meta("liquid_pin", pos)
	b.set_meta("liquid_speed_override", speed)
	b.global_position = pos
	return b


func _fire() -> void:
	_shot += 1
	_shot_t0 = _t
	var b := Bullet.new()
	b.muzzle_speed_mul = balance.get_float("bullet", "muzzle_speed_mul", b.muzzle_speed_mul)
	b.end_speed_mul = balance.get_float("bullet", "end_speed_mul", b.end_speed_mul)
	b.landing_seconds = balance.get_float("bullet", "landing_seconds", b.landing_seconds)
	var muzzle := Vector2(0, -SPEED * LIFE * 0.45)
	b.setup(
		muzzle, Vector2.DOWN, SPEED, 1.0, LIFE,
		balance.get_float("bullet", "radius", 15.0),
		Color(0.55, 0.82, 1.0), "liquid", "tin"
	)
	add_child(b)
	bullet = b
	_end_pos = muzzle
	_next_fire = END_AT
