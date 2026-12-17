extends Node2D
## v14 slime liquid droplet bullet: flight at 4 speed tiers (出膛 → 飞行 3s → 撞墙结束).
## 4 stacked close-up bands (one SubViewport per tier), all launching together.
##   xvfb-run -a /home/box/.local/bin/godot --path . --resolution 720x1280 --fixed-fps 60 \
##     --write-movie OUT.avi res://tools/bullet_droplet_speed_flight_demo.tscn
##   slow-mo 0.25x: add  -- --slowmo   (Engine.time_scale = 0.25, 60 fps capture)

const SPEEDS := [280.0, 560.0, 900.0, 1300.0]
const BAND := Vector2i(720, 320)
const ZOOM := 3.2
const CAM_LEAD := 36.0
const IDLE := 0.30 ## spawn beat before launch
const LAUNCH_ACCEL := 0.10 ## seconds to accelerate from rest to tier speed
const FLIGHT := 3.0 ## sustained cruise at tier speed
const SETTLE := 0.85 ## after wall impact
const RADIUS := 15.0
const LIQUID_BLUE := Color(0.38, 0.76, 1.0)
const START_X := 0.0

var font: Font
var lanes: Array = []
var _t := 0.0
var _slow := false
var _launch_dist := 0.0

var T_LAUNCH := IDLE
var T_CRUISE := IDLE + LAUNCH_ACCEL
var T_HIT := IDLE + LAUNCH_ACCEL + FLIGHT
var T_END := IDLE + LAUNCH_ACCEL + FLIGHT + SETTLE


func _ready() -> void:
	_slow = OS.get_cmdline_user_args().has("--slowmo")
	if _slow:
		Engine.time_scale = 0.25
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	# Distance covered during the launch acceleration ramp (smoothstep 0→1).
	_launch_dist = 0.0
	var steps := 2000
	for i in steps:
		var u := (float(i) + 0.5) / float(steps)
		_launch_dist += smoothstep(0.0, 1.0, u) * LAUNCH_ACCEL / float(steps)
	RenderingServer.set_default_clear_color(Color(0.03, 0.035, 0.05))
	for i in SPEEDS.size():
		_build_lane(i)


func _build_lane(i: int) -> void:
	var speed: float = SPEEDS[i]
	var svc := SubViewportContainer.new()
	svc.stretch = false
	svc.position = Vector2(0, i * BAND.y)
	svc.size = Vector2(BAND)
	add_child(svc)
	var sv := SubViewport.new()
	sv.size = BAND
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.handle_input_locally = false
	svc.add_child(sv)

	var world := Node2D.new()
	world.name = "World"
	sv.add_child(world)

	var wall_x := START_X + _launch_dist * speed + speed * FLIGHT + RADIUS * 1.25
	var bg := _LaneBG.new()
	bg.wall_x = wall_x
	bg.start_x = START_X - RADIUS * 1.4
	bg.z_index = -10
	world.add_child(bg)

	var bullets := Node2D.new()
	bullets.name = "Bullets"
	world.add_child(bullets)
	var field := BulletLiquidField.new()
	field.name = "LiquidField"
	bullets.add_child(field)
	field.add_plane(Vector2(-1, 0), Vector2(wall_x, 0))

	var b := Bullet.new()
	bullets.add_child(b)
	b.setup(Vector2(START_X, 0), Vector2.RIGHT, speed, 1.0, 1000.0, RADIUS, LIQUID_BLUE)
	b.muzzle_speed_mul = 1.0
	b.end_speed_mul = 1.0
	b.velocity = Vector2.ZERO
	b.set_physics_process(false)

	var cam := Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position = Vector2(START_X + CAM_LEAD, 0)
	cam.position_smoothing_enabled = false
	world.add_child(cam)
	cam.make_current()

	var hud := CanvasLayer.new()
	sv.add_child(hud)
	var panel := ColorRect.new()
	panel.color = Color(0.02, 0.03, 0.05, 0.62)
	panel.position = Vector2(12, 10)
	panel.size = Vector2(330, 104)
	hud.add_child(panel)
	var lab := _mk_label(hud, Vector2(24, 12), 30, Color(1.0, 0.93, 0.62))
	var lab2 := _mk_label(hud, Vector2(24, 52), 26, Color(0.92, 0.96, 1.0))
	var tag := _mk_label(hud, Vector2(440, 12), 26, Color(0.75, 0.85, 1.0, 0.9))
	tag.text = "慢动作 0.25x" if _slow else "原速 1x"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag.size = Vector2(256, 36)
	if i > 0:
		var sep := ColorRect.new()
		sep.color = Color(0.55, 0.62, 0.75, 0.9)
		sep.position = Vector2(0, i * BAND.y - 2)
		sep.size = Vector2(720, 4)
		sep.z_index = 50
		add_child(sep)

	lanes.append({
		"speed": speed, "b": b, "cam": cam, "lab": lab, "lab2": lab2,
		"wall_x": wall_x, "pin_x": wall_x - RADIUS * 1.25, "hit": false, "hit_t": -1.0,
	})


func _mk_label(parent: Node, pos: Vector2, size: int, col: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _physics_process(delta: float) -> void:
	_t += delta
	for ln in lanes:
		var b: Bullet = ln["b"]
		var speed: float = ln["speed"]
		var phase := ""
		var ft := 0.0
		if _t < T_LAUNCH:
			b.velocity = Vector2.ZERO
			phase = "待发射"
		elif _t < T_CRUISE:
			var u := (_t - T_LAUNCH) / LAUNCH_ACCEL
			b.velocity = Vector2.RIGHT * speed * smoothstep(0.0, 1.0, u)
			phase = "出膛"
		elif not ln["hit"]:
			b.velocity = Vector2.RIGHT * speed
			phase = "飞行"
			ft = _t - T_CRUISE
		if not ln["hit"] and _t >= T_CRUISE:
			var nx := b.global_position.x + b.velocity.x * delta
			if nx >= ln["pin_x"]:
				ln["hit"] = true
				ln["hit_t"] = _t
				b.global_position.x = ln["pin_x"]
				b.set_meta("liquid_pin", b.global_position)
				b.velocity = Vector2.ZERO
				b.set_meta("liquid_speed_override", 0.0)
		if not ln["hit"]:
			b.global_position += b.velocity * delta
		else:
			b.global_position = b.get_meta("liquid_pin")
			phase = "撞墙"
			ft = FLIGHT
		if ln["hit"] and _t - float(ln["hit_t"]) > 0.35:
			phase = "撞墙 · 结束"
		(ln["lab"] as Label).text = "速度 %d px/s" % int(speed)
		(ln["lab2"] as Label).text = "t = %.2fs   %s" % [maxf(ft, 0.0), phase]
		var cam: Camera2D = ln["cam"]
		cam.position = Vector2(b.global_position.x + CAM_LEAD, 0)
	if Engine.get_physics_frames() % 30 == 0:
		var s := "t=%.3f" % _t
		for ln in lanes:
			s += "  x=%.0f v=%.0f" % [(ln["b"] as Bullet).global_position.x, (ln["b"] as Bullet).velocity.x]
		print(s)
	if _t >= T_END:
		get_tree().quit()


class _LaneBG extends Node2D:
	var wall_x := 1000.0
	var start_x := -20.0

	func _draw() -> void:
		var ext := 8000.0
		draw_rect(Rect2(Vector2(-ext, -ext), Vector2(ext * 2.0, ext * 2.0)), Color(0.07, 0.085, 0.12), true)
		# Horizontal lane stripes for refraction readability.
		var y := -400.0
		var flip := false
		while y < 400.0:
			if flip:
				draw_rect(Rect2(Vector2(-ext, y), Vector2(ext * 2.0, 40.0)), Color(0.10, 0.125, 0.17), true)
			y += 40.0
			flip = not flip
		# Vertical distance grid every 100 px, major every 500 px.
		var x := -2000.0
		while x <= ext:
			var major := int(round(x / 100.0)) % 5 == 0
			var col := Color(0.55, 0.72, 0.95, 0.55) if major else Color(0.40, 0.52, 0.70, 0.32)
			draw_line(Vector2(x, -400), Vector2(x, 400), col, 3.0 if major else 2.0, false)
			x += 100.0
		# Muzzle / start mark.
		draw_line(Vector2(start_x, -400), Vector2(start_x, 400), Color(0.45, 0.95, 0.70, 0.9), 4.0)
		draw_rect(Rect2(Vector2(start_x - 26, -34), Vector2(22, 68)), Color(0.35, 0.40, 0.48), true)
		draw_rect(Rect2(Vector2(start_x - 26, -34), Vector2(22, 68)), Color(0.75, 0.80, 0.88), false, 2.0)
		# Stop wall.
		draw_rect(Rect2(Vector2(wall_x, -400), Vector2(40, 800)), Color(0.62, 0.66, 0.76), true)
		draw_line(Vector2(wall_x, -400), Vector2(wall_x, 400), Color(0.92, 0.94, 1.0), 4.0)
