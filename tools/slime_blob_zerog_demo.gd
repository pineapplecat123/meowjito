extends Node2D
## Soft-body slime blob · zero-g (Movie Maker 720×1280).

const END_AT := 11.0
const ZOOM := 1.1

var font: Font
var sim: SlimeBlobSim
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _poked := false
var _wallhit := false


func _ready() -> void:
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

	sim = SlimeBlobSim.new()
	sim.name = "SlimeBlob"
	sim.z_index = 8
	sim.gravity_enabled = false
	sim.gravity = Vector2.ZERO
	sim.point_count = 36
	sim.edge_compliance = 0.25
	sim.bend_compliance = 0.45
	sim.pressure_k = 0.50
	sim.global_damp = 0.994
	sim.substeps = 10
	sim.constraint_iters = 5
	sim.wall_bounce = 0.40
	sim.wall_friction = 0.06
	sim.collide_radius = 7.0
	sim.liquid_color = Color(0.36, 0.76, 1.0, 0.93)
	add_child(sim)

	var box := 270.0
	sim.add_plane(Vector2(0, 1), Vector2(0, -box))
	sim.add_plane(Vector2(0, -1), Vector2(0, box))
	sim.add_plane(Vector2(1, 0), Vector2(-box, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(box, 0))
	sim.add_wall(Vector2(-box, -box), Vector2(box, -box))
	sim.add_wall(Vector2(box, -box), Vector2(box, box))
	sim.add_wall(Vector2(box, box), Vector2(-box, box))
	sim.add_wall(Vector2(-box, box), Vector2(-box, -box))

	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/slime_blob_walls_draw.gd"))
	add_child(walls_draw)
	walls_draw.set("sim_path", walls_draw.get_path_to(sim))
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
	label_title = _mk_label(Vector2(28, 28), 40, Color(1, 1, 1, 0.96))
	label_title.text = "史莱姆水团 · 无重力"
	label_info = _mk_label(Vector2(28, 90), 30, Color(1.0, 0.88, 0.55, 0.96))
	label_info.text = "漂浮一整块 · 缓慢晃动"

	sim.spawn_circle(Vector2(-40, -30), 105.0, 36, Vector2(22, -6))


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
	if not _poked and _t >= 2.8:
		_poked = true
		sim.apply_impulse(Vector2(380, -50))
		label_info.text = "侧向推动 · 变形仍连着"
	if not _wallhit and _t >= 5.5:
		_wallhit = true
		label_info.text = "撞壁回弹 · 保持一团"
	if _t >= 1.0 and _t < 2.8:
		label_info.text = "无重力漂浮 · 表面起伏"
	if _t >= 8.0:
		label_info.text = "仍是一整块史莱姆"
	if _t >= END_AT:
		get_tree().quit()
