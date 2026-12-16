extends Node2D
## Soft-body slime blob · gravity (Movie Maker 720×1280).

const END_AT := 11.0
const ZOOM := 1.0

var font: Font
var sim: SlimeBlobSim
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _impacted := false
var _sloshed := false


func _ready() -> void:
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

	sim = SlimeBlobSim.new()
	sim.name = "SlimeBlob"
	sim.z_index = 8
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1700)
	sim.point_count = 40
	sim.edge_compliance = 0.45
	sim.bend_compliance = 0.78
	sim.pressure_k = 0.10
	sim.global_damp = 0.972
	sim.substeps = 10
	sim.constraint_iters = 5
	sim.wall_bounce = 0.05
	sim.wall_friction = 0.65
	sim.collide_radius = 7.0
	sim.liquid_color = Color(0.36, 0.76, 1.0, 0.93)
	add_child(sim)

	var floor_y := 390.0
	var left_x := -250.0
	var right_x := 250.0
	var lip := 170.0
	sim.add_plane(Vector2(0, -1), Vector2(0, floor_y))
	sim.add_plane(Vector2(1, 0), Vector2(left_x, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(right_x, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -480))
	sim.add_wall(Vector2(right_x, floor_y), Vector2(left_x, floor_y))
	sim.add_wall(Vector2(left_x, floor_y), Vector2(left_x, floor_y - lip))
	sim.add_wall(Vector2(right_x, floor_y - lip), Vector2(right_x, floor_y))


	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/slime_blob_walls_draw.gd"))
	add_child(walls_draw)
	walls_draw.set("sim_path", walls_draw.get_path_to(sim))

	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position = Vector2(0, 50)
	add_child(cam)
	cam.make_current()

	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(28, 28), 40, Color(1, 1, 1, 0.96))
	label_title.text = "史莱姆水团 · 有重力"
	label_info = _mk_label(Vector2(28, 90), 30, Color(1.0, 0.88, 0.55, 0.96))
	label_info.text = "一整块软体 · 下落压扁"

	sim.spawn_circle(Vector2(-50, -160), 110.0, 40, Vector2(20, 50))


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
	if not _impacted and _t >= 1.8:
		_impacted = true
		label_info.text = "撞地压扁 · 仍是一整块"
	if not _sloshed and _t >= 5.8:
		_sloshed = true
		sim.apply_impulse(Vector2(420, -80))
		label_info.text = "侧推晃动 · 回弹仍连着"
	if _t >= 3.4 and _t < 5.8:
		label_info.text = "摊开晃动 · 保持连体"
	if _t >= 8.2:
		label_info.text = "一摊连着的史莱姆"
	if _t >= END_AT:
		get_tree().quit()
