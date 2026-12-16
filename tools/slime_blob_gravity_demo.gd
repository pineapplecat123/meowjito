extends Node2D
## Soft-body multi-slime merge · gravity (Movie Maker 720×1280).

const END_AT := 12.0
const ZOOM := 1.0
const FLOOR_Y := 390.0

var font: Font
var field: Node
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _sloshed := false
var _wobble_done := false
var _caption := ""
var _force_merged := false


func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(720, 1280))
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	var bg := ColorRect.new()
	bg.color = Color(0.10, 0.12, 0.16)
	bg.size = Vector2(4000, 4000)
	bg.position = Vector2(-2000, -2000)
	bg.z_index = -20
	add_child(bg)
	var grid := Node2D.new()
	grid.set_script(load("res://tools/meow_demo_grid.gd"))
	grid.z_index = -10
	add_child(grid)

	field = Node2D.new()
	field.set_script(load("res://scripts/demo/slime_blob_field.gd"))
	field.name = "SlimeField"
	field.z_index = 8
	field.set("gravity_enabled", true)
	field.set("gravity", Vector2(0, 1950))
	# Very soft outer wall — squash / wobble obvious while falling.
	field.set("edge_compliance", 0.935)
	field.set("bend_compliance", 0.978)
	field.set("pressure_k", 0.016)
	field.set("rest_plasticity", 0.040)
	field.set("global_damp", 0.984)
	field.set("substeps", 9)
	field.set("constraint_iters", 2)
	field.set("wall_bounce", 0.02)
	field.set("wall_friction", 0.48)
	field.set("collide_radius", 7.0)
	field.set("merge_mul", 0.70)
	field.set("contact_mul", 1.14)
	field.set("soft_push", 0.06)
	field.set("fuse_pull", 0.22)
	field.set("merge_after_frames", 20)
	field.set("liquid_color", Color(0.36, 0.76, 1.0, 0.93))
	add_child(field)

	var left_x := -250.0
	var right_x := 250.0
	var lip := 170.0
	field.call("add_plane", Vector2(0, -1), Vector2(0, FLOOR_Y))
	field.call("add_plane", Vector2(1, 0), Vector2(left_x, 0))
	field.call("add_plane", Vector2(-1, 0), Vector2(right_x, 0))
	field.call("add_plane", Vector2(0, 1), Vector2(0, -480))
	field.call("add_wall", Vector2(right_x, FLOOR_Y), Vector2(left_x, FLOOR_Y))
	field.call("add_wall", Vector2(left_x, FLOOR_Y), Vector2(left_x, FLOOR_Y - lip))
	field.call("add_wall", Vector2(right_x, FLOOR_Y - lip), Vector2(right_x, FLOOR_Y))

	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/slime_blob_walls_draw.gd"))
	add_child(walls_draw)
	walls_draw.set("sim_path", walls_draw.get_path_to(field))

	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position = Vector2(0, 50)
	add_child(cam)
	cam.make_current()

	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(28, 28), 38, Color(1, 1, 1, 0.96))
	label_title.text = "多团史莱姆 · 有重力"
	label_info = _mk_label(Vector2(28, 88), 28, Color(1.0, 0.88, 0.55, 0.96))
	_set_caption("三团下落 · 外壁很软很软")

	# Three clearly separate soft ovals; land then slide together and fuse.
	field.call("spawn_soft_blob", Vector2(-130, -210), 48.0, 28, Vector2(35, 85), Vector2(1.25, 0.72), 0.17)
	field.call("spawn_soft_blob", Vector2(130, -165), 50.0, 28, Vector2(-35, 65), Vector2(1.20, 0.76), 0.16)
	field.call("spawn_soft_blob", Vector2(0, -340), 44.0, 26, Vector2(0, 40), Vector2(1.12, 0.84), 0.15)
	_shear_all(0.55)


func _slide_together_on_floor() -> void:
	var blobs: Array = field.get("blobs")
	if blobs.size() < 2:
		return
	# Pull each blob's COM toward the group's average X (keep Y).
	var avg_x := 0.0
	var count := 0
	for b in blobs:
		if b == null:
			continue
		avg_x += float(b.call("com").x)
		count += 1
	if count < 2:
		return
	avg_x /= float(count)
	for b in blobs:
		if b == null:
			continue
		var c: Vector2 = b.call("com")
		var dx := avg_x - c.x
		if absf(dx) < 6.0:
			continue
		b.call("apply_impulse", Vector2(clampf(dx * 0.55, -40.0, 40.0), 8.0))


func _shear_all(mul := 1.0) -> void:
	var blobs: Array = field.get("blobs")
	for b in blobs:
		if b == null:
			continue
		b.call("apply_impulse_half", true, Vector2(70, 40) * mul)
		b.call("apply_impulse_half", false, Vector2(-60, -28) * mul)


func _set_caption(t: String) -> void:
	if t == _caption:
		return
	_caption = t
	label_info.text = t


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


func _physics_process(delta: float) -> void:
	_t += delta
	var n: int = int(field.call("blob_count"))

	if not _wobble_done and _t >= 0.45:
		_wobble_done = true
		_shear_all(0.50)

	# Captions follow live blob_count / land state only.
	if n >= 3:
		var lowest_y := -INF
		var blobs: Array = field.get("blobs")
		for b in blobs:
			if b == null:
				continue
			lowest_y = maxf(lowest_y, float(b.call("com").y))
		if lowest_y > FLOOR_Y - 120.0:
			_set_caption("落地压扁 · 很软很软")
		elif _t > 0.6:
			_set_caption("下落晃动 · 轮廓发软")
		else:
			_set_caption("三团下落 · 外壁很软很软")
	elif n == 2:
		_set_caption("两团贴上 · 正在融成一块")
	elif n <= 1:
		if _sloshed:
			_set_caption("一摊很软的史莱姆")
		elif _t >= 7.5:
			_set_caption("侧推拉扯 · 软软晃回去")
		else:
			_set_caption("融成一整块 · 还在摊软")

	# After landing, gently slide remaining blobs toward each other so they can fuse.
	if n >= 2 and _t >= 2.2 and _t < 6.5 and int(_t * 60.0) % 5 == 0:
		_slide_together_on_floor()
	if not _force_merged and n >= 2 and _t >= 5.0:
		_force_merged = true
		field.call("force_merge_until_one", 3)
	if not _sloshed and _t >= 7.2 and n <= 1:
		_sloshed = true
		field.call("apply_impulse_all", Vector2(220, -40))
		_shear_all(0.55)
	if _t >= END_AT:
		get_tree().quit()
