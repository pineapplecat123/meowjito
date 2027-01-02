class_name GroundFxMesh3D
extends MeshInstance3D
## Single-draw-call 3D ground-plane ArrayMesh for all semantic ground VFX,
## bomb scorch soot marks, and enemy ground hazards.
## Lives inside PerspectiveStage3D at y = 0.020 with render_priority = -2
## (strictly above ground plane and camp lines, strictly below shadows (-1)
## and cat/enemy Sprite3D (0)) so characters ALWAYS stand cleanly on top.

const WORLD_SCALE := 0.01
const GROUND_Y := 0.020
const GROUND_RENDER_PRIORITY := -2
const CULL_DIST_SQ := 1500.0 * 1500.0

const C_INK := Color(0.0, 0.0, 0.0, 1.0)
const C_WHITE := Color(1.0, 1.0, 1.0, 1.0)
const C_CRIMSON := Color(1.0, 0.102, 0.220, 1.0)
const C_MINT := Color(0.565, 0.976, 0.894, 1.0)
const C_TOXIC := Color(0.647, 1.0, 0.459, 1.0)
## Bomb landing scorch: soft-feathered charred soot smudge (NOT the crack decal).
const SCORCH_DECAL_TEX: Texture2D = preload("res://assets/vfx/bomb_scorch_decal.png")

var _array_mesh: ArrayMesh = null
var _mat: StandardMaterial3D = null
var _verts: PackedVector3Array = PackedVector3Array()
var _cols: PackedColorArray = PackedColorArray()
var _idx: PackedInt32Array = PackedInt32Array()


# Dedicated 1-draw-call batched 3D ground scorch decal mesh (bomb _scorch_marks, charred soot)
var _scorch_mesh_node: MeshInstance3D = null
var _scorch_array_mesh: ArrayMesh = null
var _scorch_mat: StandardMaterial3D = null
var _scorch_verts: PackedVector3Array = PackedVector3Array()
var _scorch_uvs: PackedVector2Array = PackedVector2Array()
var _scorch_cols: PackedColorArray = PackedColorArray()
var _scorch_idx: PackedInt32Array = PackedInt32Array()

var last_draw_call_estimate: int = 0
var last_scorch_draw_call_estimate: int = 0
var last_scorch_decal_count: int = 0
var last_tri_count: int = 0
var last_fx_count: int = 0
var last_scorch_count: int = 0
var last_hazard_count: int = 0


static func is_ground_fx_kind(kind: String, fx: Dictionary = {}) -> bool:
	match kind:
		"lob_target", "slam_wave", "force_attract", "force_repel", "force_vortex", "grind_field", "element_pool":
			return true
		"ring":
			return not bool(fx.get("print_hit", false))
		_:
			return false


func _init() -> void:
	name = "GroundFxMesh3D"
	position = Vector3(0.0, GROUND_Y, 0.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_array_mesh = ArrayMesh.new()
	mesh = _array_mesh
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mat.no_depth_test = false
	_mat.render_priority = GROUND_RENDER_PRIORITY
	material_override = _mat
	visible = false


	# Child 1-DC textured soot scorch decal mesh (bomb landings), same y = GROUND_Y, render_priority = -2
	_scorch_mesh_node = MeshInstance3D.new()
	_scorch_mesh_node.name = "GroundScorchDecalMesh3D"
	_scorch_mesh_node.position = Vector3.ZERO
	_scorch_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scorch_array_mesh = ArrayMesh.new()
	_scorch_mesh_node.mesh = _scorch_array_mesh
	_scorch_mat = StandardMaterial3D.new()
	_scorch_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_scorch_mat.vertex_color_use_as_albedo = true
	_scorch_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_scorch_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_scorch_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_scorch_mat.no_depth_test = false
	_scorch_mat.render_priority = GROUND_RENDER_PRIORITY
	_scorch_mat.albedo_texture = SCORCH_DECAL_TEX
	_scorch_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_scorch_mesh_node.material_override = _scorch_mat
	_scorch_mesh_node.visible = false
	add_child(_scorch_mesh_node)


func ground_material() -> StandardMaterial3D:
	return _mat


func scorch_decal_mesh() -> MeshInstance3D:
	return _scorch_mesh_node


func scorch_decal_material() -> StandardMaterial3D:
	return _scorch_mat


func clear_ground_fx() -> void:
	_verts.clear()
	_cols.clear()
	_idx.clear()
	_scorch_verts.clear()
	_scorch_uvs.clear()
	_scorch_cols.clear()
	_scorch_idx.clear()
	if _scorch_array_mesh != null:
		_scorch_array_mesh.clear_surfaces()
	if _scorch_mesh_node != null:
		_scorch_mesh_node.visible = false
	if _array_mesh != null:
		_array_mesh.clear_surfaces()
	visible = false
	last_draw_call_estimate = 0
	last_tri_count = 0
	last_scorch_draw_call_estimate = 0
	last_scorch_decal_count = 0
	last_fx_count = 0
	last_scorch_count = 0
	last_hazard_count = 0


func rebuild(
	fx_list: Array,
	fx_alpha: float,
	fx_cap: int,
	fx_time: float,
	scorch_marks: Array,
	enemy_hazards: Array,
	cam_world: Vector2,
	lod_level: int = 0
) -> void:
	_verts.clear()
	_cols.clear()
	_idx.clear()
	_scorch_verts.clear()
	_scorch_uvs.clear()
	_scorch_cols.clear()
	_scorch_idx.clear()
	last_scorch_decal_count = 0
	last_fx_count = 0
	last_scorch_count = 0
	last_hazard_count = 0

	# 1. Persistent charred bomb ground scorch craters (bottom-most on ground)
	for sc_var in scorch_marks:
		if typeof(sc_var) != TYPE_DICTIONARY:
			continue
		var sm: Dictionary = sc_var
		var pos: Vector2 = sm.get("pos", Vector2.ZERO)
		if pos.distance_squared_to(cam_world) > CULL_DIST_SQ:
			continue
		_emit_scorch_mark(sm, lod_level)
		last_scorch_count += 1

	# 2. Enemy ground hazard zones
	for hz_var in enemy_hazards:
		if not (hz_var is HazardZone and is_instance_valid(hz_var)):
			continue
		var hz: HazardZone = hz_var
		if not hz.visible:
			continue
		var c: Vector2 = hz.global_position
		if c.distance_squared_to(cam_world) > CULL_DIST_SQ:
			continue
		_emit_enemy_hazard(hz, fx_time)
		last_hazard_count += 1

	# 3. Semantic IF engine ground VFX (prioritize delayed_detonate under cap pressure)
	var ordered_fx: Array = fx_list
	if fx_list.size() > fx_cap:
		ordered_fx = []
		for item in fx_list:
			if item is Dictionary and str(item.get("kind", "")) == "delayed_detonate":
				ordered_fx.append(item)
		for item in fx_list:
			if not (item is Dictionary and str(item.get("kind", "")) == "delayed_detonate"):
				ordered_fx.append(item)

	var drawn := 0
	for raw in ordered_fx:
		if drawn >= fx_cap:
			break
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var fx: Dictionary = raw
		var kind := str(fx.get("kind", ""))
		if not is_ground_fx_kind(kind, fx):
			continue
		var p1: Vector2 = fx.get("pos", Vector2.ZERO)
		if p1.distance_squared_to(cam_world) > CULL_DIST_SQ:
			continue
		var life := maxf(0.01, float(fx.get("life", 0.25)))
		var age := float(fx.get("age", 0.0))
		var t := clampf(age / life, 0.0, 1.0)
		var base_col: Color = fx.get("color", C_MINT)
		var alpha := (1.0 - t) * 0.92 * fx_alpha
		if alpha <= 0.02 and kind != "delayed_detonate" and kind != "lob_target":
			continue
		var rad := maxf(16.0, float(fx.get("radius", 56.0)))
		match kind:
			"lob_target":
				_emit_lob_target(p1, rad, t, fx_alpha)
			"slam_wave":
				_emit_slam_wave(p1, rad, t, alpha)
			"force_attract":
				_emit_force_attract(p1, rad, t, alpha)
			"force_repel":
				_emit_force_repel(p1, rad, t, alpha)
			"force_vortex":
				_emit_force_vortex(p1, rad, t, alpha, fx_time)
			"grind_field":
				_emit_grind_field(p1, rad, t, alpha, fx_time)
			"element_pool":
				var elem_k := str(fx.get("element", "paint"))
				_emit_element_pool(p1, rad, t, elem_k, base_col, alpha, fx_time)
			"delayed_detonate":
				# Removed by owner feedback: do NOT draw any countdown circle/sector on ground
				continue
			"ring":
				_emit_tactical_burst(p1, rad, t, base_col, alpha)
		drawn += 1
		last_fx_count += 1

	_array_mesh.clear_surfaces()
	if not _idx.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _verts
		arrays[Mesh.ARRAY_COLOR] = _cols
		arrays[Mesh.ARRAY_INDEX] = _idx
		_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		last_draw_call_estimate = 1
		last_tri_count = _idx.size() / 3
	else:
		last_draw_call_estimate = 0
		last_tri_count = 0

	if _scorch_array_mesh != null:
		_scorch_array_mesh.clear_surfaces()
		if not _scorch_idx.is_empty():
			var s_arrays := []
			s_arrays.resize(Mesh.ARRAY_MAX)
			s_arrays[Mesh.ARRAY_VERTEX] = _scorch_verts
			s_arrays[Mesh.ARRAY_TEX_UV] = _scorch_uvs
			s_arrays[Mesh.ARRAY_COLOR] = _scorch_cols
			s_arrays[Mesh.ARRAY_INDEX] = _scorch_idx
			_scorch_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s_arrays)
			_scorch_mesh_node.visible = true
			last_scorch_draw_call_estimate = 1
		else:
			_scorch_mesh_node.visible = false
			last_scorch_draw_call_estimate = 0

	visible = (not _idx.is_empty()) or (not _scorch_idx.is_empty())



# --------------------------------------------------------- 3D triangle primitives (2D world-px -> 3D XZ plane)

static func _hash01(s: float) -> float:
	var h := sin(s * 12.9898 + 78.233) * 43758.5453
	return h - floorf(h)


static func _v(p: Vector2, h_px: float = 0.0) -> Vector3:
	return Vector3(p.x * WORLD_SCALE, h_px * WORLD_SCALE, p.y * WORLD_SCALE)


func _tri3(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	if col.a <= 0.004:
		return
	var base := _verts.size()
	_verts.append(a)
	_verts.append(b)
	_verts.append(c)
	_cols.append(col)
	_cols.append(col)
	_cols.append(col)
	_idx.append(base)
	_idx.append(base + 1)
	_idx.append(base + 2)


func _quad_g(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color, h_px: float = 0.0) -> void:
	if col.a <= 0.004:
		return
	var base := _verts.size()
	_verts.append(_v(a, h_px))
	_verts.append(_v(b, h_px))
	_verts.append(_v(c, h_px))
	_verts.append(_v(d, h_px))
	_cols.append(col)
	_cols.append(col)
	_cols.append(col)
	_cols.append(col)
	_idx.append(base)
	_idx.append(base + 1)
	_idx.append(base + 2)
	_idx.append(base)
	_idx.append(base + 2)
	_idx.append(base + 3)


func _tri_g(a: Vector2, b: Vector2, c: Vector2, col: Color, h_px: float = 0.0) -> void:
	_tri3(_v(a, h_px), _v(b, h_px), _v(c, h_px), col)


func _line_g(a: Vector2, b: Vector2, col: Color, width: float, h_px: float = 0.0) -> void:
	if col.a <= 0.004:
		return
	var d := b - a
	var lsq := d.length_squared()
	if lsq < 0.0001:
		return
	var inv_l := maxf(width, 0.8) * 0.5 / sqrt(lsq)
	var n := Vector2(-d.y * inv_l, d.x * inv_l)
	_quad_g(a + n, b + n, b - n, a - n, col, h_px)


func _polyline_g(pts: PackedVector2Array, col: Color, width: float, h_px: float = 0.0) -> void:
	var n := pts.size()
	if n < 2 or col.a <= 0.004:
		return
	var hw := maxf(width, 0.8) * 0.5
	for i in range(n - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var d := b - a
		var lsq := d.length_squared()
		if lsq < 0.0001:
			continue
		var inv_l := hw / sqrt(lsq)
		var perp := Vector2(-d.y * inv_l, d.x * inv_l)
		_quad_g(a + perp, b + perp, b - perp, a - perp, col, h_px)


func _arc_g(center: Vector2, r: float, a0: float, a1: float, steps: int, col: Color, width: float) -> void:
	if r <= 0.5 or col.a <= 0.004:
		return
	var pts := PackedVector2Array()
	var n := maxi(2, steps)
	for i in range(n + 1):
		var a := lerpf(a0, a1, float(i) / float(n))
		pts.append(center + Vector2(cos(a) * r, sin(a) * r))
	_polyline_g(pts, col, width)


func _fan_g(center: Vector2, rim: PackedVector2Array, col: Color, h_px: float = 0.0) -> void:
	var n := rim.size()
	if n < 2 or col.a <= 0.004:
		return
	var base := _verts.size()
	_verts.append(_v(center, h_px))
	_cols.append(col)
	for i in range(n):
		_verts.append(_v(rim[i], h_px))
		_cols.append(col)
	for i in range(n - 1):
		_idx.append(base)
		_idx.append(base + 1 + i)
		_idx.append(base + 2 + i)


func _polygon_g(pts: PackedVector2Array, col: Color, h_px: float = 0.0) -> void:
	var n := pts.size()
	if n < 3 or col.a <= 0.004:
		return
	var base := _verts.size()
	for i in range(n):
		_verts.append(_v(pts[i], h_px))
		_cols.append(col)
	for i in range(1, n - 1):
		_idx.append(base)
		_idx.append(base + i)
		_idx.append(base + i + 1)


func _circle_g(center: Vector2, r: float, col: Color, segs: int = 12, h_px: float = 0.0) -> void:
	if r <= 0.3 or col.a <= 0.004:
		return
	var n := maxi(6, segs)
	var base := _verts.size()
	_verts.append(_v(center, h_px))
	_cols.append(col)
	var step := TAU / float(n)
	for i in range(n):
		var a := float(i) * step
		_verts.append(_v(center + Vector2(cos(a) * r, sin(a) * r), h_px))
		_cols.append(col)
	for i in range(n):
		_idx.append(base)
		_idx.append(base + 1 + i)
		_idx.append(base + 1 + ((i + 1) % n))


func _star_g(center: Vector2, r_out: float, r_in: float, points: int, rot: float, col: Color, h_px: float = 0.0) -> void:
	if r_out <= 0.3 or col.a <= 0.004:
		return
	var rim := PackedVector2Array()
	var total := points * 2
	for i in range(total + 1):
		var a := rot + float(i % total) * (TAU / float(total))
		var rr := r_out if (i % 2 == 0) else r_in
		rim.append(center + Vector2(cos(a) * rr, sin(a) * rr))
	_fan_g(center, rim, col, h_px)


# --------------------------------------------------------- Bomb scorch craters

static func _build_jagged_poly(center: Vector2, base_r: float, verts: int, seed_phase: float, jag_amp: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(verts)
	for i in range(verts):
		var a := seed_phase + float(i) * (TAU / float(verts))
		var h1 := sin(seed_phase * 3.7 + float(i) * 2.91)
		var h2 := cos(seed_phase * 5.3 + float(i) * 4.37)
		var spike := 1.0 + jag_amp * (0.62 * h1 + 0.38 * h2)
		if i % 2 == 0:
			spike += jag_amp * 0.25
		var rr := maxf(4.0, base_r * spike)
		pts[i] = center + Vector2(cos(a) * rr, sin(a) * rr)
	return pts


func _emit_scorch_decal_quad(center: Vector2, half_extent: float, rot: float, alpha: float) -> void:
	if alpha <= 0.01 or half_extent <= 2.0:
		return
	var c := cos(rot)
	var s := sin(rot)
	var rx := Vector2(c, s) * half_extent
	var ry := Vector2(-s, c) * half_extent
	var base := _scorch_verts.size()
	_scorch_verts.append(_v(center - rx - ry))
	_scorch_verts.append(_v(center + rx - ry))
	_scorch_verts.append(_v(center + rx + ry))
	_scorch_verts.append(_v(center - rx + ry))
	_scorch_uvs.append(Vector2(0.0, 0.0))
	_scorch_uvs.append(Vector2(1.0, 0.0))
	_scorch_uvs.append(Vector2(1.0, 1.0))
	_scorch_uvs.append(Vector2(0.0, 1.0))
	var col := Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0))
	for i in 4:
		_scorch_cols.append(col)
	_scorch_idx.append(base)
	_scorch_idx.append(base + 1)
	_scorch_idx.append(base + 2)
	_scorch_idx.append(base)
	_scorch_idx.append(base + 2)
	_scorch_idx.append(base + 3)
	last_scorch_decal_count += 1


func _emit_scorch_mark(sm: Dictionary, _lod_level: int) -> void:
	var pos: Vector2 = sm.get("pos", Vector2.ZERO)
	var r: float = float(sm.get("radius", 60.0))
	var age: float = float(sm.get("age", 0.0))
	var life: float = maxf(float(sm.get("life", 4.0)), 0.01)
	var fade_in := lerpf(0.65, 1.0, smoothstep(0.0, 0.05, age))
	var fade_out := 1.0 - smoothstep(maxf(0.0, life - 1.35), life, age)
	var a := fade_in * fade_out
	if a <= 0.02:
		return
	var rot := float(int(sm.get("seed", 0)) % 360) * (TAU / 360.0)
	# charred soot scorch: soft feathered charred soot smudge, slightly wider than the blast radius
	_emit_scorch_decal_quad(pos, r * 2.05, rot, 0.96 * a)


# --------------------------------------------------------- Enemy ground hazards

func _emit_enemy_hazard(hz: HazardZone, fx_time: float) -> void:
	var c := hz.global_position
	var r := hz.radius
	var col := hz.tint
	if hz.kind == "fire_ring":
		var half_gap := deg_to_rad(hz.gap_deg * 0.5)
		var a0 := hz.gap_angle_rad + half_gap
		var a1 := hz.gap_angle_rad + TAU - half_gap
		_arc_g(c, r, a0, a1, 28, Color(0.0, 0.0, 0.0, 0.85), 6.5)
		_arc_g(c, r, a0, a1, 28, Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, 0.92), 4.2)
		if hz.inner_radius > 4.0:
			_arc_g(c, hz.inner_radius, a0, a1, 20, Color(C_WHITE.r, C_WHITE.g, C_WHITE.b, 0.75), 2.2)
	else:
		_emit_element_pool(c, r, 0.35, "poison" if col.g > col.r else "fire", col, 0.88, fx_time)


# --------------------------------------------------------- 5 Ground Semantic VFX Categories

# 1. lob_target: seamless dual-layer radial soft contact shadow (height-coupled tightening & darkening)
func _emit_lob_target(wp: Vector2, r_tgt: float, t: float, fx_alpha: float) -> void:
	if t >= 0.99:
		return
	var ease_t := pow(clampf(t, 0.0, 1.0), 0.85)
	var sc := lerpf(0.34, 1.0, ease_t)
	var rx := maxf(12.0, r_tgt * 0.68 * sc)
	var ry := rx * 0.68
	var base_a := lerpf(0.16, 0.54, ease_t) * clampf(fx_alpha, 0.0, 1.0)
	if base_a <= 0.01:
		return
	# Seamless 3-ring vertex-alpha radial gradient (Contact Core -> Soft Penumbra -> 0 alpha edge)
	_emit_soft_radial_oval_g(wp, rx, ry, Color(0.14, 0.15, 0.19, base_a), ease_t, 20)


func _emit_soft_radial_oval_g(center: Vector2, rx: float, ry: float, col: Color, tightness: float, segs: int = 20) -> void:
	if rx <= 0.5 or ry <= 0.5 or col.a <= 0.005:
		return
	var r_core := lerpf(0.38, 0.52, tightness)
	var r_mid := lerpf(0.76, 0.82, tightness)
	var r_out := 1.24
	var a_core := col.a * lerpf(0.55, 1.0, tightness)
	var a_mid := col.a * lerpf(0.28, 0.42, tightness)
	var c_center := Color(col.r, col.g, col.b, a_core)
	var c_core := Color(col.r, col.g, col.b, a_core * 0.84)
	var c_mid := Color(col.r, col.g, col.b, a_mid)
	var c_out := Color(col.r, col.g, col.b, 0.0)
	var base := _verts.size()
	_verts.append(_v(center))
	_cols.append(c_center)
	var step := TAU / float(segs)
	for i in segs:
		var a := float(i) * step
		_verts.append(_v(center + Vector2(cos(a) * rx * r_core, sin(a) * ry * r_core)))
		_cols.append(c_core)
	for i in segs:
		var a := float(i) * step
		_verts.append(_v(center + Vector2(cos(a) * rx * r_mid, sin(a) * ry * r_mid)))
		_cols.append(c_mid)
	for i in segs:
		var a := float(i) * step
		_verts.append(_v(center + Vector2(cos(a) * rx * r_out, sin(a) * ry * r_out)))
		_cols.append(c_out)
	var r1 := base + 1
	var r2 := r1 + segs
	var r3 := r2 + segs
	for i in segs:
		var ni := (i + 1) % segs
		_idx.append(base); _idx.append(r1 + i); _idx.append(r1 + ni)
		_idx.append(r1 + i); _idx.append(r2 + i); _idx.append(r2 + ni)
		_idx.append(r1 + i); _idx.append(r2 + ni); _idx.append(r1 + ni)
		_idx.append(r2 + i); _idx.append(r3 + i); _idx.append(r3 + ni)
		_idx.append(r2 + i); _idx.append(r3 + ni); _idx.append(r2 + ni)


func _emit_oval_g(center: Vector2, rx: float, ry: float, col: Color, segs: int = 16) -> void:
	if rx <= 0.5 or ry <= 0.5 or col.a <= 0.005:
		return
	var base := _verts.size()
	_verts.append(_v(center))
	_cols.append(col)
	var step := TAU / float(segs)
	for i in segs:
		var a := float(i) * step
		_verts.append(_v(center + Vector2(cos(a) * rx, sin(a) * ry)))
		_cols.append(col)
	for i in segs:
		_idx.append(base)
		_idx.append(base + 1 + i)
		_idx.append(base + 1 + ((i + 1) % segs))


# 2. slam_wave (dmg_stun_quake / quake-style shockwaves): 2-3 airy ink-wash expanding ripples,
#    soft light-gray arcs fading out, matching the airy cloud ground. No crack decal.
func _emit_slam_wave(wp: Vector2, rad: float, t: float, alpha: float) -> void:
	var base_a := clampf(alpha, 0.0, 1.0)
	if base_a <= 0.02 or t >= 1.0:
		return
	var wash := Color(0.612, 0.596, 0.573)   # #9C9892
	var mist := Color(0.769, 0.753, 0.729)   # #C4C0BA
	var seed_rot := _hash01(wp.x * 0.031 + wp.y * 0.057) * TAU
	for k in 3:
		var delay := float(k) * 0.16
		var tk := (t - delay) / maxf(0.05, 1.0 - delay)
		if tk <= 0.0 or tk >= 1.0:
			continue
		var ease_k := 1.0 - pow(1.0 - tk, 2.4)
		var rr := rad * lerpf(0.18, 1.05 - 0.12 * float(k), ease_k)
		var fade := (1.0 - smoothstep(0.35, 1.0, tk)) * smoothstep(0.0, 0.08, tk)
		var a := base_a * fade * (0.62 - 0.12 * float(k))
		if a <= 0.01:
			continue
		var col := wash if k != 1 else mist
		col.a = a
		var w := maxf(2.0, rad * (0.055 - 0.012 * float(k)) * (1.0 - 0.4 * tk))
		var segs := 3
		for j in segs:
			var a0 := seed_rot + float(k) * 0.7 + float(j) * (TAU / float(segs)) + tk * 0.35
			var span := (TAU / float(segs)) * 0.78
			_arc_g(wp, rr, a0, a0 + span, 12, col, w)


# 3a. force_attract: inward-sucking converging chevron arrow wind streaks
func _emit_force_attract(wp: Vector2, rad: float, t: float, alpha: float) -> void:
	var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.05))
	var mint := Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha)
	var white := Color(1.0, 1.0, 1.0, alpha * 0.92)
	var lw := 3.6
	var count := 6
	var phase := fposmod(t * 1.35, 1.0)
	for k in count:
		var a := float(k) * (TAU / float(count)) + 0.25
		var dir := Vector2.from_angle(a)
		var perp := Vector2(-dir.y, dir.x)
		var head_r := rad * lerpf(1.05, 0.20, phase)
		var tail_r := minf(rad * 1.25, head_r + rad * 0.42)
		var head_w := wp + dir * head_r
		var tail_w := wp + dir * tail_r
		_line_g(tail_w, head_w, ink, lw + 2.8)
		_line_g(tail_w, head_w, mint, lw)
		var wing_len := rad * 0.19
		var wing_l := head_w + dir * wing_len + perp * (wing_len * 0.72)
		var wing_r := head_w + dir * wing_len - perp * (wing_len * 0.72)
		var chev := PackedVector2Array([wing_l, head_w, wing_r])
		_polyline_g(chev, ink, lw + 2.8)
		_polyline_g(chev, white, lw * 0.85)
	_star_g(wp, 10.0, 3.8, 4, t * 3.0, ink)
	_star_g(wp, 7.2, 2.5, 4, t * 3.0, mint)


# 3b. force_repel: outward blast shield wedges + inner push chevrons
func _emit_force_repel(wp: Vector2, rad: float, t: float, alpha: float) -> void:
	var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.05))
	var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha)
	var white := Color(1.0, 1.0, 1.0, alpha * 0.95)
	var ease_t := 1.0 - pow(1.0 - t, 1.8)
	var cur_r := rad * lerpf(0.28, 1.15, ease_t)
	var lw := 4.2
	var count := 6
	for k in count:
		var a := float(k) * (TAU / float(count))
		var dir := Vector2.from_angle(a)
		var perp := Vector2(-dir.y, dir.x)
		var tip := wp + dir * (cur_r + rad * 0.14)
		var side_l := wp + dir * (cur_r - rad * 0.06) + perp * (rad * 0.28)
		var side_r := wp + dir * (cur_r - rad * 0.06) - perp * (rad * 0.28)
		var wpts := PackedVector2Array([side_l, tip, side_r])
		_polyline_g(wpts, ink, lw + 3.4)
		_polyline_g(wpts, red, lw)
		var tip2 := wp + dir * (cur_r * 0.72)
		var s2l := wp + dir * (cur_r * 0.56) + perp * (rad * 0.18)
		var s2r := wp + dir * (cur_r * 0.56) - perp * (rad * 0.18)
		var wpts2 := PackedVector2Array([s2l, tip2, s2r])
		_polyline_g(wpts2, ink, lw + 1.8)
		_polyline_g(wpts2, white, lw * 0.65)


# 3c. force_vortex: 3 fast-spinning thick ink + mint spiral arms + spinning eye
func _emit_force_vortex(wp: Vector2, rad: float, t: float, alpha: float, fx_time: float) -> void:
	var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.1))
	var mint := Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha * 0.96)
	var white := Color(1.0, 1.0, 1.0, alpha * 0.92)
	var base_rot := fx_time * 8.5 + t * 4.2
	var arm_w := 5.2
	for arm in 3:
		var a_off := base_rot + float(arm) * (TAU / 3.0)
		var pts := PackedVector2Array()
		var steps := 11
		for s in range(steps):
			var u := float(s) / float(steps - 1)
			var ang := a_off - u * 3.85
			var rr := rad * lerpf(1.08, 0.14, pow(u, 0.85))
			pts.append(wp + Vector2.from_angle(ang) * rr)
		_polyline_g(pts, ink, arm_w + 3.4)
		_polyline_g(pts, mint, arm_w)
		var inner_pts := PackedVector2Array()
		for s in range(steps / 2, steps):
			inner_pts.append(pts[s])
		_polyline_g(inner_pts, white, maxf(1.4, arm_w * 0.42))
	var er := 11.5
	_circle_g(wp, er, ink, 10)
	_star_g(wp, er * 0.72, er * 0.25, 3, base_rot * 1.4, white)


# 4a. grind_field: fast-spinning jagged sawtooth blades + sharp crimson slash arcs + axle star
func _emit_grind_field(wp: Vector2, rad: float, t: float, alpha: float, fx_time: float) -> void:
	var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.15))
	var white := Color(1.0, 1.0, 1.0, alpha * 0.96)
	var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha * 0.95)
	var rot := fx_time * 14.0 + t * 5.0
	var teeth := 8
	var r_out := rad * 0.94
	var r_in := rad * 0.62
	for k in teeth:
		var a0 := rot + float(k) * (TAU / float(teeth))
		var a_tip := a0 + (TAU / float(teeth)) * 0.68
		var a_back := a0 + (TAU / float(teeth)) * 0.95
		var s0 := wp + Vector2.from_angle(a0) * r_in
		var s1 := wp + Vector2.from_angle(a_tip) * r_out
		var s2 := wp + Vector2.from_angle(a_back) * r_in
		_tri_g(s0, s1, s2, ink)
		var mid := (s0 + s1 + s2) / 3.0
		_tri_g(s0.lerp(mid, 0.22), s1.lerp(mid, 0.16), s2.lerp(mid, 0.22), white)
	var sw := 4.6
	for k in 3:
		var sa := -rot * 1.35 + float(k) * (TAU / 3.0)
		_arc_g(wp, rad * 0.80, sa, sa + 1.05, 7, ink, sw + 2.6)
		_arc_g(wp, rad * 0.80, sa, sa + 1.05, 7, red, sw * 0.78)
	_star_g(wp, 13.5, 5.2, 4, rot * 0.8, ink)
	_star_g(wp, 8.8, 3.3, 4, rot * 0.8, red)


# 4b. element_pool: organic irregular ink-splatter puddles (fire / ice / poison / paint)
func _emit_element_pool(wp: Vector2, rad: float, t: float, elem: String, base_col: Color, alpha: float, fx_time: float) -> void:
	var fade := clampf(1.0 - smoothstep(0.68, 1.0, t), 0.0, 1.0) * alpha
	if fade <= 0.02:
		return
	var ink := Color(0.0, 0.0, 0.0, minf(1.0, fade * 1.1))
	var white := Color(1.0, 1.0, 1.0, fade * 0.92)
	var seed_f := wp.x * 0.071 + wp.y * 0.113

	if elem == "ice":
		var hex_out := PackedVector2Array()
		var hex_in := PackedVector2Array()
		var hex_rot := _hash01(seed_f) * 1.05
		for i in 7:
			var a := hex_rot + float(i % 6) * (TAU / 6.0)
			var jitter := 0.86 + 0.24 * _hash01(seed_f + float(i % 6) * 2.3)
			hex_out.append(wp + Vector2.from_angle(a) * (rad * jitter * 1.08))
			hex_in.append(wp + Vector2.from_angle(a) * (rad * jitter * 0.94))
		_fan_g(wp, hex_out, ink)
		_fan_g(wp, hex_in, Color(C_MINT.r, C_MINT.g, C_MINT.b, fade * 0.86))
		for i in 6:
			var a := hex_rot + float(i) * (TAU / 6.0)
			var tip := wp + Vector2.from_angle(a) * (rad * 0.92)
			_line_g(wp, tip, white, 2.4)
			if i % 2 == 0:
				var bp := wp + Vector2.from_angle(a) * (rad * 0.58)
				var h := 16.0
				var hw := 6.0
				_tri3(_v(bp + Vector2(-hw - 1.5, 0.0), 0.0), _v(bp, h + 2.0), _v(bp + Vector2(hw + 1.5, 0.0), 0.0), ink)
				_tri3(_v(bp + Vector2(-hw, 0.0), 0.0), _v(bp, h), _v(bp + Vector2(hw, 0.0), 0.0), white)
		return

	var fill_col := C_CRIMSON if elem == "fire" else (C_TOXIC if elem == "poison" else base_col)
	var lobes := 14
	var rim_out := PackedVector2Array()
	var rim_in := PackedVector2Array()
	for i in range(lobes + 1):
		var a := float(i % lobes) * (TAU / float(lobes))
		var organic := 0.82 + 0.24 * sin(a * 3.0 + seed_f) + 0.14 * cos(a * 5.0 - seed_f * 1.7)
		rim_out.append(wp + Vector2.from_angle(a) * (rad * organic * 1.07))
		rim_in.append(wp + Vector2.from_angle(a) * (rad * organic * 0.95))
	_fan_g(wp, rim_out, ink)
	_fan_g(wp, rim_in, Color(fill_col.r, fill_col.g, fill_col.b, fade * 0.85))

	if elem == "fire":
		var core_rim := PackedVector2Array()
		for i in range(lobes + 1):
			var a := float(i % lobes) * (TAU / float(lobes))
			var organic := 0.42 + 0.14 * sin(a * 4.0 + seed_f + fx_time * 6.0)
			core_rim.append(wp + Vector2.from_angle(a) * (rad * organic))
		_fan_g(wp, core_rim, white)
		for k in 5:
			var fa := float(k) * (TAU / 5.0) + seed_f
			var bp := wp + Vector2.from_angle(fa) * (rad * 0.55)
			var flick := sin(fx_time * 16.0 + float(k) * 2.1 + seed_f)
			var fh := 18.0 + 6.5 * flick
			var fw := 7.2
			var tip_xy := bp + Vector2(flick * 3.8, 0.0)
			_tri3(_v(bp + Vector2(-fw - 1.6, 0.0), 0.0), _v(tip_xy, fh + 2.2), _v(bp + Vector2(fw + 1.6, 0.0), 0.0), ink)
			_tri3(_v(bp + Vector2(-fw, 0.0), 0.0), _v(tip_xy, fh), _v(bp + Vector2(fw, 0.0), 0.0), Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, fade))
			_tri3(_v(bp + Vector2(-fw * 0.45, 0.0), 0.0), _v(bp.lerp(tip_xy, 0.62), fh * 0.62), _v(bp + Vector2(fw * 0.45, 0.0), 0.0), white)
	elif elem == "poison":
		for k in 4:
			var ba := float(k) * (TAU / 4.0) + seed_f * 1.3
			var bp := wp + Vector2.from_angle(ba) * (rad * (0.28 + 0.34 * _hash01(seed_f + float(k))))
			var cyc := fposmod(fx_time * 2.6 + float(k) * 0.27, 1.0)
			var br := 5.5 + 5.5 * sin(cyc * PI)
			var lift_h := cyc * 7.5
			_circle_g(bp, br + 2.0, ink, 10, lift_h)
			_circle_g(bp, br, Color(C_TOXIC.r, C_TOXIC.g, C_TOXIC.b, fade), 10, lift_h)
			_circle_g(bp + Vector2(-br * 0.30, -br * 0.30), maxf(1.4, br * 0.30), white, 6, lift_h)
	else:
		for k in 5:
			var da := float(k) * (TAU / 5.0) + seed_f
			var dp := wp + Vector2.from_angle(da) * (rad * 1.18)
			var dr := 5.2
			_circle_g(dp, dr + 1.5, ink, 8)
			_circle_g(dp, dr, Color(fill_col.r, fill_col.g, fill_col.b, fade), 8)


# 5. delayed_detonate: radial sector fuse progress fill (0->360 deg) + accelerating red/white strobe
func _emit_delayed_detonate(wp: Vector2, rad: float, progress: float, fuse_duration: float, fx_alpha: float) -> void:
	var prog := clampf(progress, 0.0, 1.0)
	var a_vis := clampf(fx_alpha, 0.5, 1.0)
	var ink := Color(0.0, 0.0, 0.0, a_vis)
	var strobe_cycles := fuse_duration * (2.0 * prog + 2.0 * prog * prog * prog)
	var flash_white := fposmod(strobe_cycles, 1.0) >= 0.5
	var fill_c := Color(1.0, 1.0, 1.0, a_vis) if flash_white else Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis)
	var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis)
	var a_start := -PI * 0.5
	var a_end := a_start + prog * TAU
	var lw := 4.0

	var backing := PackedVector2Array()
	for i in range(37):
		backing.append(wp + Vector2.from_angle(a_start + TAU * float(i) / 36.0) * rad)
	_fan_g(wp, backing, Color(0.0, 0.0, 0.0, 0.42 * a_vis))

	for k in range(12):
		var ta := a_start + float(k) * TAU / 12.0
		_arc_g(wp, rad, ta + 0.06, ta + 0.40, 3, ink, lw)
		var d := Vector2.from_angle(ta)
		_line_g(wp + d * (rad * 0.90), wp + d * (rad * 1.10), ink, lw + 1.0)

	if prog > 0.001:
		var segs := maxi(2, int(ceil(prog * 36.0)))
		var rim_pts := PackedVector2Array()
		for i in range(segs + 1):
			var a := lerpf(a_start, a_end, float(i) / float(segs))
			rim_pts.append(wp + Vector2.from_angle(a) * rad)
		_fan_g(wp, rim_pts, fill_c)
		_polyline_g(rim_pts, ink, lw + 2.0)
		_line_g(wp, wp + Vector2.from_angle(a_start) * rad, ink, lw + 1.5)
		var tip := wp + Vector2.from_angle(a_end) * (rad * 1.08)
		_line_g(wp, tip, ink, lw + 3.0)
		_line_g(wp, tip, red if flash_white else Color(1.0, 1.0, 1.0, a_vis), maxf(1.8, lw * 0.55))

	var sr := 10.5 + 8.0 * prog
	_star_g(wp, sr + 2.8, (sr + 2.8) * 0.30, 4, 0.0, ink)
	_star_g(wp, sr, sr * 0.24, 4, 0.0, C_CRIMSON if flash_white else C_WHITE)


# Legacy ring fallback: 4 broken tactical comic brackets
func _emit_tactical_burst(wp: Vector2, rad: float, t: float, base_col: Color, alpha: float) -> void:
	var r := rad * lerpf(0.38, 1.04, t)
	var w := 3.6
	var ink := Color(0.0, 0.0, 0.0, alpha)
	var col := Color(base_col.r, base_col.g, base_col.b, alpha)
	for k in 4:
		var a0 := float(k) * (PI * 0.5) + 0.22 + t * 0.6
		var a1 := a0 + 0.85
		_arc_g(wp, r, a0, a1, 6, ink, w + 2.2)
		_arc_g(wp, r, a0, a1, 6, col, w * 0.72)
