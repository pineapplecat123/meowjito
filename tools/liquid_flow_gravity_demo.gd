extends Node2D
## Gravity liquid-flow demo (Movie Maker 720×1280).

const END_AT := 12.0
const ZOOM := 1.0

var font: Font
var sim: LiquidFlowSim
var cam: Camera2D
var overlay: CanvasLayer
var label_title: Label
var label_info: Label
var _t := 0.0
var _poured2 := false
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

	sim = LiquidFlowSim.new()
	sim.name = "LiquidFlow"
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1400)
	sim.particle_radius = 9.5
	sim.interact_h = 30.0
	sim.gas_k = 220.0
	sim.rest_dens_mul = 0.88
	sim.viscosity = 40.0
	sim.cohesion = 110.0
	sim.world_damp = 0.45
	sim.substeps = 5
	sim.wall_bounce = 0.02
	sim.wall_friction = 0.55
	sim.liquid_color = Color(0.55, 0.82, 1.0, 1.0)
	add_child(sim)

	var floor_y := 400.0
	var left_x := -230.0
	var right_x := 230.0
	var lip := 180.0
	sim.add_plane(Vector2(0, -1), Vector2(0, floor_y))
	sim.add_plane(Vector2(1, 0), Vector2(left_x, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(right_x, 0))
	# Ceiling so splash doesn't leave the shot forever.
	sim.add_plane(Vector2(0, 1), Vector2(0, -420))
	sim.add_wall(Vector2(right_x, floor_y), Vector2(left_x, floor_y))
	sim.add_wall(Vector2(left_x, floor_y), Vector2(left_x, floor_y - lip))
	sim.add_wall(Vector2(right_x, floor_y - lip), Vector2(right_x, floor_y))
	var dy := 55.0
	var x0 := -28.0
	var x1 := 28.0
	var y0 := floor_y - dy
	sim.set_meta("dam", Rect2(x0, y0, x1 - x0, dy))
	sim.add_wall(Vector2(x0, y0), Vector2(x0, floor_y))
	sim.add_wall(Vector2(x1, y0), Vector2(x0, y0))
	sim.add_wall(Vector2(x1, floor_y), Vector2(x1, y0))

	var walls_draw := Node2D.new()
	walls_draw.z_index = 2
	walls_draw.set_script(load("res://tools/liquid_flow_walls_draw.gd"))
	add_child(walls_draw)
	walls_draw.set("sim_path", walls_draw.get_path_to(sim))

	cam = Camera2D.new()
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position = Vector2(0, 40)
	add_child(cam)
	cam.make_current()

	overlay = CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)
	label_title = _mk_label(Vector2(28, 28), 40, Color(1, 1, 1, 0.96))
	label_title.text = "拟真液体 · 有重力"
	label_info = _mk_label(Vector2(28, 90), 30, Color(1.0, 0.88, 0.55, 0.96))
	label_info.text = "下落 · 堆积 · 漫过矮坝"

	# Dense pack, gentle drop into left bay.
	sim.spawn_disk(Vector2(-120, 40), 58.0, 90, 0.08, Vector2(10, 30))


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
	_resolve_dam()
	if not _poured2 and _t >= 4.5:
		_poured2 = true
		sim.spawn_disk(Vector2(130, 20), 50.0, 70, 0.08, Vector2(-20, 40))
		label_info.text = "第二团倒入 · 合流漫坝"
	if not _sloshed and _t >= 8.2:
		_sloshed = true
		sim.apply_impulse_disk(sim.com(), 140.0, Vector2(-220, -10))
		label_info.text = "侧向冲击 · 晃动回流"
	if _t >= 2.8 and _t < 4.5:
		label_info.text = "左池堆积 · 准备越过矮坝"
	if _t >= END_AT:
		get_tree().quit()


func _resolve_dam() -> void:
	if sim == null or not sim.has_meta("dam"):
		return
	var dam: Rect2 = sim.get_meta("dam")
	var rad: float = sim.particle_radius * 0.95
	for i in sim.px.size():
		var p := Vector2(sim.px[i], sim.py[i])
		if not dam.grow(rad).has_point(p):
			continue
		var cx := dam.position.x + dam.size.x * 0.5
		var top := dam.position.y
		# Prefer ejecting over the top when near crest; else push to nearest side.
		if p.y <= top + rad * 1.8:
			sim.py[i] = top - rad
			if sim.vy[i] > 0.0:
				sim.vy[i] *= -0.05
		elif p.x < cx:
			sim.px[i] = dam.position.x - rad
			if sim.vx[i] > 0.0:
				sim.vx[i] *= -0.05
		else:
			sim.px[i] = dam.position.x + dam.size.x + rad
			if sim.vx[i] < 0.0:
				sim.vx[i] *= -0.05
