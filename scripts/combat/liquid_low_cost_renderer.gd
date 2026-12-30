class_name LiquidLowCostRenderer
extends RefCounted

## Low-overhead liquid bullet renderer.
## Draws every bullet / burst bead / splash droplet as one instance of a
## pre-baked cartoon water-balloon sprite inside a single MultiMeshInstance2D per layer
## (one draw call), instead of a fullscreen metaball shader that loops over up to
## 32 bullets x 16 polar skin samples (+ refraction taps) for every covered pixel.
## The atlas is baked once on the CPU: a 4x4 grid of rounded water-balloon
## variants. Variant 0 is a circle; the others are smooth jelly wobble phases.
## Area-preserving instance scaling supplies the launch and flight elasticity.

const ATLAS_COLS := 4
const VARIANTS := 16
const CELL := 64
## Droplet "unit radius" (half body width) in atlas cell pixels.
const UNIT_PX := 15.0
## Cell centre (droplet body centre) offsets in cell pixels.
const CENTER := Vector2(36.0, 32.0)
const MAX_INSTANCES := 256
const STAR_VARIANT := 16
const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

var field: Node = null
var atlas: ImageTexture = null
var material: ShaderMaterial = null
var mm_2d: MultiMeshInstance2D = null
var mm_ov: MultiMeshInstance2D = null
var drawn_2d: int = 0
var drawn_ov: int = 0
var bake_ms: float = 0.0
## CPU mirror of the last uploaded instances (headless dummy renderer does not
## keep MultiMesh instance data readable).
var last_items_2d: Array = []
var last_items_ov: Array = []


func setup(p_field: Node) -> void:
	field = p_field


static func balloon_radius(phi: float, variant: int) -> float:
	if variant == 0:
		return 1.0
	var phase := TAU * float(variant) / float(VARIANTS)
	var envelope := sin(phase * 0.5)
	var wave := 0.075 * cos(2.0 * phi) * cos(phase)
	wave += 0.055 * cos(3.0 * phi - phase)
	wave += 0.025 * sin(2.0 * phi + phase)
	return 1.0 + envelope * wave


static func variant_for_wobble(age: float, phase: float, speed: float = 0.0) -> int:
	var rate := 1.35 + 0.45 * clampf(speed / 560.0, 0.0, 1.5)
	var cycle := fposmod(age * rate + phase / TAU, 1.0)
	return int(floor(cycle * float(VARIANTS))) % VARIANTS


static func _inside_distance(x: float, y: float, variant: int) -> float:
	var rr := sqrt(x * x + y * y)
	if rr < 0.00001:
		return 1.0
	return balloon_radius(atan2(y, x), variant) - rr


## Map every runtime cocktail colour to a distinct retro printing ink.
## Done once per instance on upload, keeping palette selection out of the fragment shader.
static func retro_ink(tint: Color) -> Color:
	var c := Color(clampf(tint.r, 0.0, 1.0), clampf(tint.g, 0.0, 1.0), clampf(tint.b, 0.0, 1.0))
	var chroma := maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
	if chroma < 0.10:
		return Color("F2EDE2") if c.v >= 0.45 else Color("756C41")
	var h := c.h * 360.0
	if h < 32.0 or h >= 350.0:
		return Color("E64A26")
	if h < 76.0:
		return Color("CCB356")
	if h < 160.0:
		return Color("5E8547")
	if h < 235.0:
		if h >= 185.0 and c.s < 0.32:
			return Color("76A6B8")
		return Color("3E8E9E")
	if h < 290.0:
		return Color("6E4C8A")
	return Color("C77C91")


func ensure_atlas() -> void:
	if atlas != null:
		return
	var t0 := Time.get_ticks_usec()
	var size := ATLAS_COLS * CELL
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for v in VARIANTS:
		var ox := (v % ATLAS_COLS) * CELL
		var oy := (v / ATLAS_COLS) * CELL
		# Precompute boundary radius per angle (fine table).
		var table := PackedFloat32Array()
		var tn := 256
		table.resize(tn)
		for k in tn:
			var a := -PI + TAU * float(k) / float(tn)
			table[k] = balloon_radius(a, v)
		for py in CELL:
			for px in CELL:
				var lx := (float(px) + 0.5 - CENTER.x) / UNIT_PX
				var ly := (float(py) + 0.5 - CENTER.y) / UNIT_PX
				var rr := sqrt(lx * lx + ly * ly)
				var ang := atan2(ly, lx)
				var fk := (ang + PI) / TAU * float(tn)
				var k0 := int(floor(fk)) % tn
				var k1 := (k0 + 1) % tn
				var fr := fk - floorf(fk)
				var rb: float = lerpf(table[k0], table[k1], fr)
				var nd := rr / rb
				if nd > 1.0:
					continue
				# Hard-edged retro print: binary coverage, ink, cel shadow and highlight.
				var inside := (rb - rr) * UNIT_PX
				var ink := 1.0 if inside <= 2.8 else 0.0
				var shifted := _inside_distance(lx - 0.10, ly + 0.38, v)
				var shadow := 1.0 if shifted < 0.0 else 0.0
				# A narrow ordered-dither band just above the flat shadow crescent.
				# 2x2 atlas-pixel blocks keep the print dots readable on portrait screens.
				if shifted >= 0.0 and shifted < 0.20:
					var bx := (px / 2) % 4
					var by := (py / 2) % 4
					var threshold := (float(BAYER4[by * 4 + bx]) + 0.5) / 16.0
					var density := 0.75 * (1.0 - shifted / 0.20)
					if density > threshold:
						shadow = 1.0
				var body := 0.78 if shadow > 0.5 else 1.0

				var p := Vector2(lx, ly)
				var theta := atan2(ly, lx)
				var arc_theta := clampf(theta, -1.36, -0.84)
				var arc_point := Vector2(cos(arc_theta), sin(arc_theta)) * 0.57
				var arc_t := (arc_theta + 1.36) / 0.52
				var brush := 0.105 + 0.055 * sin(arc_t * PI)
				var bean := p.distance_to(arc_point) <= brush
				var dot := p.distance_to(Vector2(0.57, -0.16)) <= 0.125
				var highlight := 1.0 if (bean or dot) and ink < 0.5 else 0.0
				img.set_pixel(ox + px, oy + py, Color(body, highlight, ink, 1.0))
	atlas = ImageTexture.create_from_image(img)
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/bullet_liquid_sprite.gdshader") as Shader
	bake_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func _make_mm(parent: Node, node_name: String) -> MultiMeshInstance2D:
	ensure_atlas()
	var mmi := MultiMeshInstance2D.new()
	mmi.name = node_name
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(float(CELL) / UNIT_PX, float(CELL) / UNIT_PX)
	quad.center_offset = Vector3((float(CELL) * 0.5 - CENTER.x) / UNIT_PX, (float(CELL) * 0.5 - CENTER.y) / UNIT_PX, 0.0)
	# Godot's QuadMesh maps V downward in 3D; flip V for the 2D canvas so the
	# painted highlight stays above the lower cel shadow. Done once per batch.
	var arrays := quad.get_mesh_arrays()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in uvs.size():
		uvs[i] = Vector2(uvs[i].x, 1.0 - uvs[i].y)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var canvas_quad := ArrayMesh.new()
	canvas_quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mm.mesh = canvas_quad
	mm.instance_count = 0
	mmi.multimesh = mm
	mmi.texture = atlas
	mmi.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mmi.material = material
	mmi.visible = false
	parent.add_child(mmi)
	return mmi


func ensure_2d() -> void:
	if mm_2d == null or not is_instance_valid(mm_2d):
		mm_2d = _make_mm(field, "LowCostLiquid2D")


func ensure_overlay(root: Node) -> void:
	if mm_ov == null or not is_instance_valid(mm_ov):
		mm_ov = _make_mm(root, "LowCostLiquidOverlay")


## items: Array of {pos, angle, sx, sy, variant, tint, rim, alpha}
func upload(mmi: MultiMeshInstance2D, items: Array) -> int:
	if mmi == null or not is_instance_valid(mmi):
		return 0
	if mmi == mm_2d:
		last_items_2d = items.duplicate()
	elif mmi == mm_ov:
		last_items_ov = items.duplicate()
	var mm := mmi.multimesh
	var n := mini(items.size(), MAX_INSTANCES)
	if n == 0:
		mmi.visible = false
		mm.visible_instance_count = 0
		return 0
	if mm.instance_count < n:
		mm.instance_count = n
	mm.visible_instance_count = n
	for i in n:
		var it: Dictionary = items[i]
		var v: int = int(it["variant"])
		var rot := Transform2D(float(it["angle"]), Vector2.ZERO)
		var scl := Vector2(float(it["sx"]), float(it["sy"]))
		# screen_axes: squash along screen X/Y after orienting the painted highlight
		# toward the flight direction (a rotated circle stays a circle, so the
		# resulting ellipse stays aligned with the screen axes).
		var xf := rot.scaled(scl) if bool(it.get("screen_axes", false)) else rot.scaled_local(scl)
		var p: Vector2 = it["pos"]
		var tint: Color = it["tint"] as Color
		if not bool(it.get("raw_tint", false)):
			tint = retro_ink(tint)
		var sec: Color = tint
		if bool(it.get("has_multi_fx", false)) and it.has("secondary_tint"):
			sec = it["secondary_tint"] as Color
		mm.set_instance_transform_2d(i, Transform2D(xf.x, xf.y, p))
		mm.set_instance_color(i, Color(tint.r, tint.g, tint.b, float(it["alpha"])))
		mm.set_instance_custom_data(i, Color(sec.r, sec.g, sec.b, float(v)))
	mmi.visible = true
	return n


func hide_all() -> void:
	for mmi in [mm_2d, mm_ov]:
		if mmi != null and is_instance_valid(mmi):
			(mmi as MultiMeshInstance2D).visible = false
			var mm := (mmi as MultiMeshInstance2D).multimesh
			if mm != null:
				mm.visible_instance_count = 0
	last_items_2d = []
	last_items_ov = []
