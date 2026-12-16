extends Node2D
## Soft-body multi-slime merge · zero-g (Movie Maker 720×1280).

const END_AT := 12.0
const ZOOM := 1.05
const BOX := 280.0

var font: Font
var field: Node
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _boosted := false
var _wobble_done := false
var _force_merged := false
var _caption := ""


func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(720, 1280))
	font = load("res://assets/fonts/NotoSansSC-UI.ttf")
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.13)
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
	field.set("gravity_enabled", false)
	field.set("gravity", Vector2.ZERO)
	# Soft but not filament — compact_filament + low plasticity stop wall smears.
	field.set("edge_compliance", 0.92)
	field.set("bend_compliance", 0.970)
	field.set("pressure_k", 0.024)
	field.set("rest_plasticity", 0.022)
	field.set("global_damp", 0.998)
	field.set("substeps", 9)
	field.set("constraint_iters", 2)
	field.set("wall_bounce", 0.35)
	field.set("wall_friction", 0.02)
	field.set("collide_radius", 7.0)
	field.set("merge_mul", 0.60)
	field.set("contact_mul", 1.18)
	field.set("soft_push", 0.04)
	field.set("fuse_pull", 0.20)
	field.set("merge_after_frames", 42)
	field.set("liquid_color", Color(0.36, 0.76, 1.0, 0.93))
	add_child(field)

	field.call("add_plane", Vector2(0, 1), Vector2(0, -BOX))
	field.call("add_plane", Vector2(0, -1), Vector2(0, BOX))
	field.call("add_plane", Vector2(1, 0), Vector2(-BOX, 0))
	field.call("add_plane", Vector2(-1, 0), Vector2(BOX, 0))
	field.call("add_wall", Vector2(-BOX, -BOX), Vector2(BOX, -BOX))
	field.call("add_wall", Vector2(BOX, -BOX), Vector2(BOX, BOX))
	field.call("add_wall", Vector2(BOX, BOX), Vector2(-BOX, BOX))
	field.call("add_wall", Vector2(-BOX, BOX), Vector2(-BOX, -BOX))

	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/slime_blob_walls_draw.gd"))
	add_child(walls_draw)
	walls_draw.set("sim_path", walls_draw.get_path_to(field))
	walls_draw.set("line_color", Color(0.45, 0.5, 0.58, 0.55))
	walls_draw.set("line_width", 3.0)

	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position = Vector2.ZERO
	add_child(cam)
	cam.make_current()

	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(28, 28), 38, Color(1, 1, 1, 0.96))
	label_title.text = "多团史莱姆 · 无重力"
	label_info = _mk_label(Vector2(28, 88), 28, Color(1.0, 0.88, 0.55, 0.96))
	_set_caption("三团漂近 · 外壁软软晃")

	# Triangle well inside the box — slow head-on meet at center, fuse before walls.
	# Distances ~130px, speed ~55 → meet ~2.3s with clear separate approach.
	# Farther triangle, slower close — ~3s of separate approach before contact.
	# Left/right meet first; top arrives later so 3→2→1 is readable.
	field.call("spawn_soft_blob", Vector2(-170, 8), 45.0, 28, Vector2(68, 0), Vector2(1.20, 0.78), 0.14)
	field.call("spawn_soft_blob", Vector2(170, -8), 47.0, 28, Vector2(-68, 0), Vector2(1.16, 0.80), 0.13)
	field.call("spawn_soft_blob", Vector2(0, -220), 43.0, 26, Vector2(0, 32), Vector2(1.10, 0.84), 0.12)
	_shear_all(0.22)


func _shear_all(mul := 1.0) -> void:
	var blobs: Array = field.get("blobs")
	for b in blobs:
		if b == null:
			continue
		b.call("apply_impulse_half", true, Vector2(48, 26) * mul)
		b.call("apply_impulse_half", false, Vector2(-40, -18) * mul)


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

	if not _wobble_done and _t >= 0.55:
		_wobble_done = true
		_shear_all(0.35)

	# Honest captions from live count only.
	if n >= 3:
		_set_caption("三团漂近 · 外壁软软晃" if _t < 1.2 else "互相靠近 · 软软挤压")
	elif n == 2:
		_set_caption("两团贴上 · 正在融成一块")
	elif n <= 1:
		if _boosted and _t >= 9.0:
			_set_caption("仍是一整块软史莱姆")
		elif _boosted:
			_set_caption("撞壁压扁 · 软软回弹")
		else:
			_set_caption("三团并成一团 · 还在晃")

	# Gentle center attract only while still separate AND still far from walls.
	# Gentle attract every ~6 frames so damping cannot stall, but approach stays readable.
	if n >= 3 and _t >= 0.6 and _t < 5.5 and int(_t * 60.0) % 6 == 0:
		_nudge_inward_gentle()
	elif n == 2 and _t < 6.5 and int(_t * 60.0) % 4 == 0:
		_nudge_pair_together()

	# Safety fuse after they should have met — keeps captions honest.
	if not _force_merged and n >= 2 and _t >= 6.0:
		_force_merged = true
		field.call("force_merge_until_one", 3)

	# Wall squash only after we are one blob.
	if not _boosted and _t >= 6.8 and n <= 1:
		_boosted = true
		field.call("apply_impulse_all", Vector2(260, -20))
		_shear_all(0.40)
	if _t >= END_AT:
		get_tree().quit()


func _nudge_pair_together() -> void:
	var blobs: Array = field.get("blobs")
	if blobs.size() < 2:
		return
	var a = blobs[0]
	var b = blobs[1]
	if a == null or b == null:
		return
	var ca: Vector2 = a.call("com")
	var cb: Vector2 = b.call("com")
	var delta := cb - ca
	if delta.length() < 8.0:
		return
	var step := delta.normalized() * 10.0
	a.call("apply_impulse", step)
	b.call("apply_impulse", -step)


func _nudge_inward_gentle() -> void:
	var blobs: Array = field.get("blobs")
	for b in blobs:
		if b == null:
			continue
		var c: Vector2 = b.call("com")
		# Don't shove a blob that's already near a wall — that caused smears.
		if absf(c.x) > BOX * 0.78 or absf(c.y) > BOX * 0.78:
			continue
		var toward := -c.normalized() * 12.0
		if c.length() < 55.0:
			toward *= 0.35
		b.call("apply_impulse", toward)
