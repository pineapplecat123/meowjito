extends Node2D
## Zero-g liquid-flow demo (Movie Maker 720×1280).

const END_AT := 12.0
const ZOOM := 1.2

var font: Font
var sim: LiquidFlowSim
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _merged := false
var _poked := false
var _stretched := false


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

	sim = LiquidFlowSim.new()
	sim.name = "LiquidFlow"
	sim.gravity_enabled = false
	sim.gravity = Vector2.ZERO
	sim.particle_radius = 9.5
	sim.interact_h = 30.0
	sim.gas_k = 240.0
	sim.rest_dens_mul = 0.9
	sim.viscosity = 28.0
	sim.cohesion = 140.0
	sim.world_damp = 1.1
	sim.substeps = 5
	sim.liquid_color = Color(0.55, 0.82, 1.0, 1.0)
	add_child(sim)

	var box := 280.0
	sim.add_plane(Vector2(0, 1), Vector2(0, -box))
	sim.add_plane(Vector2(0, -1), Vector2(0, box))
	sim.add_plane(Vector2(1, 0), Vector2(-box, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(box, 0))
	sim.add_wall(Vector2(-box, -box), Vector2(box, -box))
	sim.add_wall(Vector2(box, -box), Vector2(box, box))
	sim.add_wall(Vector2(box, box), Vector2(-box, box))
	sim.add_wall(Vector2(-box, box), Vector2(-box, -box))
	sim.wall_bounce = 0.35
	sim.wall_friction = 0.05

	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/liquid_flow_walls_draw.gd"))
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
	label_title.text = "拟真液体 · 无重力"
	label_info = _mk_label(Vector2(28, 90), 30, Color(1.0, 0.88, 0.55, 0.96))
	label_info.text = "表面张力聚团 · 漂浮"

	# Two coherent blobs drifting toward each other.
	sim.spawn_disk(Vector2(-75, -10), 55.0, 80, 0.05, Vector2(22, 2))
	sim.spawn_disk(Vector2(85, 15), 42.0, 55, 0.05, Vector2(-24, -2))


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
	if not _merged and _t >= 3.0:
		_merged = true
		label_info.text = "两团靠近 · 融合"
	if not _poked and _t >= 5.4:
		_poked = true
		sim.apply_impulse_disk(sim.com(), 100.0, Vector2(200, -110))
		label_info.text = "扰动 · 晃动变形"
	if not _stretched and _t >= 8.2:
		_stretched = true
		var c := sim.com()
		sim.apply_impulse_disk(c + Vector2(-45, 0), 60.0, Vector2(-180, 20))
		sim.apply_impulse_disk(c + Vector2(45, 0), 60.0, Vector2(180, -20))
		label_info.text = "对拉 · 流动 / 拉丝"
	if _t >= 1.0 and _t < 3.0:
		label_info.text = "无重力聚成软团"
	if _t >= END_AT:
		get_tree().quit()
