extends Node2D
## Soft-body slime liquid bullet showcase (Movie Maker 720×1280).
## Flight wobble + wall squash + multi-bullet fusion + watery material.
##   xvfb-run -a godot --path . --resolution 720x1280 --fixed-fps 60 \
##     --write-movie /workspace/liquid-natural/softball/slime-bullet-v1.avi \
##     res://tools/bullet_slime_liquid_demo.tscn

const ZOOM := 2.85
const SPEED := 980.0
const LIFE := 6.5
const END_AT := 20.0
const CAM_BIAS := Vector2(0, -20)

var balance: CombatBalance
var font: Font
var field: BulletLiquidField
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _phase := 0
var _bullets: Array = []
var _cam_pos := Vector2.ZERO
var _fuse_spawned := false
var _closeup_spawned := false


func _ready() -> void:
	balance = CombatBalance.load_defaults()
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.11, 0.15)
	bg.size = Vector2(10000, 10000)
	bg.position = Vector2(-5000, -5000)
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
	field.merge_mul = 0.88
	field.contact_mul = 1.12
	field.fuse_pull = 0.38
	field.merge_after_frames = 6
	field.edge_compliance = 0.93
	field.bend_compliance = 0.98
	field.pressure_k = 0.015
	field.rest_plasticity = 0.06
	field.global_damp = 0.962
	add_child(field)

	# Soft walls / obstacles for squash.
	field.add_plane(Vector2(0, -1), Vector2(0, 420)) # floor
	field.add_plane(Vector2(1, 0), Vector2(-260, 0))
	field.add_plane(Vector2(-1, 0), Vector2(260, 0))
	field.add_wall(Vector2(-140, 180), Vector2(140, 180)) # mid shelf
	field.add_wall(Vector2(140, 180), Vector2(140, 260))
	field.add_wall(Vector2(-140, 180), Vector2(-140, 260))

	var walls_draw := _WallsDraw.new()
	walls_draw.z_index = -5
	walls_draw.field = field
	add_child(walls_draw)

	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	_cam_pos = Vector2(0, 40) + CAM_BIAS
	cam.position = _cam_pos
	add_child(cam)
	cam.make_current()

	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(28, 28), 40, Color(1, 1, 1, 0.96))
	label_title.text = "史莱姆软体液体弹\n软变形 · 碰撞融合 · 液体质感"
	label_info = _mk_label(Vector2(28, 140), 30, Color(1.0, 0.88, 0.55, 0.96))
	label_info.text = "准备…"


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
	return b != null and is_instance_valid(b) and not b.is_queued_for_deletion() and not b._spent and not b.has_meta("liquid_absorbed")


func _prune_bullets() -> void:
	var kept: Array = []
	for b in _bullets:
		if _alive(b):
			kept.append(b)
	_bullets = kept


func _physics_process(delta: float) -> void:
	_t += delta
	_prune_bullets()

	# Phase 0 (0–6.0s): single bullet with speed pulses → soft wobble, then wall squash.
	if _t < 6.0:
		_phase = 0
		if _bullets.is_empty():
			var b := _spawn(Vector2(0, -220), Vector2.DOWN, SPEED * 0.55, false)
			_bullets.append(b)
		var b0: Bullet = _bullets[0]
		var pulse := 0.50 + 0.50 * sin(_t * 3.2)
		var boost := 1.0
		var ft := fmod(_t, 1.20)
		if ft < 0.16:
			boost = 1.90
		elif ft < 0.34:
			boost = 0.35
		var spd := SPEED * 0.58 * pulse * boost
		b0.set_physics_process(false)
		if _t > 4.2:
			# Ease onto the mid shelf for a readable soft squash (keep pin, slide COM).
			spd = SPEED * 0.55
			var pin := Vector2(0, lerpf(-40.0, 150.0, clampf((_t - 4.2) / 1.5, 0.0, 1.0)))
			b0.set_meta("liquid_pin", pin)
			b0.set_meta("liquid_speed_override", spd)
			b0.velocity = Vector2.DOWN * spd
			b0.global_position = pin
		else:
			b0.set_meta("liquid_pin", Vector2(0, -40))
			b0.set_meta("liquid_speed_override", spd)
			b0.velocity = Vector2.DOWN * spd
			b0.global_position = Vector2(0, -40)
		label_info.text = "单发软体 · 速度 %.0f\n惯性晃动 → 撞墙挤压" % spd
		_cam_pos = b0.global_position + CAM_BIAS
		cam.position = _cam_pos
		if _t >= END_AT:
			get_tree().quit()
		return

	# Phase 1 (6.0–13.5s): rapid-fire cluster that fuses.
	if _t < 13.5:
		_phase = 1
		if not _fuse_spawned:
			_fuse_spawned = true
			for b in _bullets:
				if _alive(b):
					b.set_meta("liquid_absorbed", true)
					b._spent = true
					b.queue_free()
			_bullets.clear()
			# Start clearly separated; slow drift toward a meeting point.
			field.merge_mul = 0.82
			field.contact_mul = 1.18
			field.merge_after_frames = 14
			field.fuse_pull = 0.22
			var origins := [
				Vector2(-160, 20),
				Vector2(160, 20),
				Vector2(0, -160),
			]
			for i in origins.size():
				var o: Vector2 = origins[i]
				var target := Vector2(0, 20)
				var dir := (target - o).normalized()
				var b2 := _spawn(o, dir, 160.0, false)
				b2.lifetime = 10.0
				b2.max_travel = 160.0 * 10.0
				b2.set_meta("liquid_pin", o)
				b2.set_meta("liquid_speed_override", 160.0)
				b2.velocity = dir * 160.0
				_bullets.append(b2)
		# Keep drifting pinned bullets toward the meeting point until fused.
		var meet := Vector2(0, 20)
		var phase_u := clampf((_t - 6.0) / 5.5, 0.0, 1.0)
		for b3 in _bullets:
			if not _alive(b3):
				continue
			if b3.has_meta("liquid_pin"):
				var cur: Vector2 = b3.get_meta("liquid_pin")
				var nxt := cur.lerp(meet, 0.018 + 0.03 * phase_u)
				b3.set_meta("liquid_pin", nxt)
				b3.global_position = nxt
				var dir2 := (meet - nxt)
				if dir2.length_squared() > 1.0:
					b3.velocity = dir2.normalized() * 140.0
					b3.set_meta("liquid_speed_override", 140.0)
		if field.soft_blob_count() <= 1 and _bullets.size() <= 1:
			field.merge_mul = 0.88
			field.fuse_pull = 0.38
		label_info.text = "多发碰撞融合\n软体黏成更大液团  blobs=%d" % field.soft_blob_count()
		var focus := Vector2.ZERO
		var n := 0
		for b4 in _bullets:
			if _alive(b4):
				focus += b4.global_position
				n += 1
		if n > 0:
			focus /= float(n)
			_cam_pos = focus + CAM_BIAS
			cam.position = _cam_pos
		if _t >= END_AT:
			get_tree().quit()
		return

	# Phase 2 (13.5–END): close-up of liquid material on a slow wobbling blob.
	_phase = 2
	if not _closeup_spawned:
		_closeup_spawned = true
		for b in _bullets:
			if _alive(b):
				b.set_meta("liquid_absorbed", true)
				b._spent = true
				b.queue_free()
		_bullets.clear()
		var b4 := _spawn(Vector2(0, 40), Vector2.RIGHT, 220.0, false)
		b4.set_physics_process(false)
		b4.set_meta("liquid_pin", Vector2(0, 40))
		_bullets.append(b4)
		cam.zoom = Vector2(3.6, 3.6)
	if not _bullets.is_empty() and _alive(_bullets[0]):
		var b5: Bullet = _bullets[0]
		var spd2 := 200.0 + 220.0 * sin(_t * 3.1)
		var boost2 := 1.0
		if fmod(_t, 0.9) < 0.14:
			boost2 = 2.2
		elif fmod(_t, 0.9) < 0.28:
			boost2 = 0.25
		spd2 *= boost2
		b5.set_meta("liquid_speed_override", spd2)
		b5.velocity = Vector2.RIGHT.rotated(sin(_t * 2.1) * 0.85) * spd2
		label_info.text = "近景液体质感\n折射 · 高光 · 透亮边缘"
		_cam_pos = b5.global_position + CAM_BIAS
		cam.position = _cam_pos

	if _t >= END_AT:
		get_tree().quit()


func _spawn(pos: Vector2, dir: Vector2, speed: float, flying: bool) -> Bullet:
	var b := Bullet.new()
	b.muzzle_speed_mul = balance.get_float("bullet", "muzzle_speed_mul", b.muzzle_speed_mul)
	b.end_speed_mul = balance.get_float("bullet", "end_speed_mul", b.end_speed_mul)
	b.landing_seconds = balance.get_float("bullet", "landing_seconds", b.landing_seconds)
	var d := dir.normalized()
	b.setup(
		pos, d, speed, 1.0, LIFE,
		balance.get_float("bullet", "radius", 15.0) * 1.15,
		Color(0.38, 0.76, 1.0), "liquid", "tin"
	)
	add_child(b)
	b.velocity = d * speed
	b.global_position = pos
	if not flying:
		b.set_physics_process(false)
		b.set_meta("liquid_pin", pos)
		b.set_meta("liquid_speed_override", speed)
	return b


class _WallsDraw extends Node2D:
	var field: BulletLiquidField

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if field == null:
			return
		for w in field.walls:
			draw_line(Vector2(w[0], w[1]), Vector2(w[2], w[3]), Color(0.78, 0.82, 0.90, 0.92), 7.0, true)
		# Floor hint.
		for pl in field.planes:
			# Only draw horizontal-ish planes as guides.
			if absf(pl[1]) > 0.7:
				var y := pl[2] / pl[1]
				draw_line(Vector2(-400, y), Vector2(400, y), Color(0.70, 0.74, 0.82, 0.55), 4.0, true)
