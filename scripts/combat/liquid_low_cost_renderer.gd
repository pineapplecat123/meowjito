class_name LiquidLowCostRenderer
extends RefCounted

## Low-overhead liquid bullet renderer.
## Draws every bullet / burst bead / splash droplet as one instance of a
## pre-baked glossy teardrop sprite inside a single MultiMeshInstance2D per layer
## (one draw call), instead of a fullscreen metaball shader that loops over up to
## 32 bullets x 16 polar skin samples (+ refraction taps) for every covered pixel.
## The atlas is baked once on the CPU: a 4x4 grid of teardrop variants whose
## tail length grows with the variant index, so speed elongation / launch stretch
## / stop squash are expressed by picking a variant + anisotropic instance scale.

const ATLAS_COLS := 4
const VARIANTS := 16
const CELL := 64
## Droplet "unit radius" (half body width) in atlas cell pixels.
const UNIT_PX := 15.0
## Cell centre (droplet body centre) offsets in cell pixels.
const CENTER := Vector2(36.0, 32.0)
const MAX_INSTANCES := 256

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


static func tail_len_for_variant(v: int) -> float:
	return 0.95 + 1.25 * float(v) / float(VARIANTS - 1)


static func variant_for_tail(tail_len: float) -> int:
	var t := clampf((tail_len - 0.95) / 1.25, 0.0, 1.0)
	return clampi(int(round(t * float(VARIANTS - 1))), 0, VARIANTS - 1)


## Polar radius (in unit radii) of the baked teardrop. phi = 0 is the nose (+X).
static func teardrop_radius(phi: float, tail_len: float) -> float:
	var c := cos(phi)
	var rear := clampf(-c, 0.0, 1.0)
	var nose := clampf(c, 0.0, 1.0)
	var r := 1.0
	# Rounded, full leading head.
	r += 0.05 * nose * nose
	# Streamlined tail: pulled backwards, pinched toward the centreline.
	r += (tail_len - 1.0) * pow(rear, 1.1) * 1.15
	# Gentle flank pinch only: keep the tail a readable, juicy liquid tongue.
	var pinch := 0.16 * rear * rear * clampf((tail_len - 0.9) / 1.3, 0.0, 1.0)
	r *= 1.0 - pinch * (1.0 - rear)
	return maxf(r, 0.35)


func ensure_atlas() -> void:
	if atlas != null:
		return
	var t0 := Time.get_ticks_usec()
	var size := ATLAS_COLS * CELL
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var light := Vector2(-0.40, -0.80).normalized()
	var l3 := Vector3(light.x, light.y, 0.65).normalized()
	var h3 := (l3 + Vector3(0, 0, 1)).normalized()
	for v in VARIANTS:
		var ox := (v % ATLAS_COLS) * CELL
		var oy := (v / ATLAS_COLS) * CELL
		var tail := tail_len_for_variant(v)
		# Precompute boundary radius per angle (fine table).
		var table := PackedFloat32Array()
		var tn := 256
		table.resize(tn)
		for k in tn:
			var a := -PI + TAU * float(k) / float(tn)
			table[k] = teardrop_radius(a, tail)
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
				var aa := 1.2 / UNIT_PX / rb
				var cover := 1.0 - smoothstep(1.0 - aa, 1.0 + aa, nd)
				if cover <= 0.002:
					continue
				# Hemisphere normal for glossy 3D droplet shading.
				var q := Vector2(lx, ly) / rb
				var z := sqrt(maxf(0.0, 1.0 - minf(q.length_squared(), 1.0)))
				var n3 := Vector3(q.x, q.y, z + 0.001).normalized()
				var core := 1.0 - smoothstep(0.0, 0.75, nd)
				var body := lerpf(0.80, 1.12, core) + 0.20 * core
				var lit := clampf(n3.dot(l3), 0.0, 1.0)
				body *= lerpf(0.86, 1.04, lit)
				# Meniscus rim band.
				var men := smoothstep(1.0 - 0.075, 1.0 - 0.012, nd) * (1.0 - smoothstep(0.985, 1.0 + aa, nd))
				# Shadow-side inner bounce.
				var n2 := Vector2(lx, ly).normalized() if rr > 0.0001 else Vector2(0, -1)
				var away := clampf(n2.dot(-light), 0.0, 1.0)
				var bounce := smoothstep(0.62, 0.86, nd) * (1.0 - smoothstep(0.88, 0.98, nd)) * pow(away, 1.6)
				var ndh := clampf(n3.dot(h3), 0.0, 1.0)
				var spec := pow(ndh, 90.0) * 1.0 + pow(ndh, 300.0) * 0.8
				spec *= smoothstep(1.0, 0.88, nd)
				# Small secondary glint on the tail shoulder.
				var g := Vector2(lx + 0.35, ly - 0.38).length()
				var glint := (1.0 - smoothstep(0.05, 0.13, g)) * 0.55
				var white := clampf(spec + glint + bounce * 0.45, 0.0, 1.0)
				img.set_pixel(ox + px, oy + py, Color(clampf(body / 1.35, 0.0, 1.0), white, clampf(men, 0.0, 1.0), cover))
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
	mm.mesh = quad
	mm.instance_count = 0
	mmi.multimesh = mm
	mmi.texture = atlas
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
		var xf := Transform2D(float(it["angle"]), Vector2.ZERO).scaled_local(Vector2(float(it["sx"]), float(it["sy"])))
		var p: Vector2 = it["pos"]
		var tint: Color = it["tint"]
		var rim: Color = it["rim"]
		mm.set_instance_transform_2d(i, Transform2D(xf.x, xf.y, p))
		mm.set_instance_color(i, Color(tint.r, tint.g, tint.b, float(it["alpha"])))
		mm.set_instance_custom_data(i, Color(rim.r, rim.g, rim.b, float(v)))
	mmi.visible = true
	return n


func hide_all() -> void:
	if mm_2d != null and is_instance_valid(mm_2d):
		mm_2d.visible = false
	if mm_ov != null and is_instance_valid(mm_ov):
		mm_ov.visible = false
