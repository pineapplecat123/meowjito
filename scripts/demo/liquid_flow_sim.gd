extends Node2D
class_name LiquidFlowSim
## Standalone 2D SPH-like particle fluid for flow demos (not game bullets).
## Pressure + viscosity + cohesion; optional gravity; segment walls.

const MAX_PARTICLES := 160

@export var gravity_enabled := true
@export var gravity := Vector2(0, 1650)
@export var particle_radius := 9.0
@export var interact_h := 28.0
@export var mass := 1.0
@export var gas_k := 260.0
@export var rest_dens_mul := 0.82
@export var viscosity := 34.0
@export var cohesion := 95.0
@export var world_damp := 0.55
@export var wall_friction := 0.35
@export var wall_bounce := 0.18
@export var substeps := 3
@export var liquid_color := Color(0.55, 0.82, 1.0, 1.0)

var px := PackedFloat32Array()
var py := PackedFloat32Array()
var vx := PackedFloat32Array()
var vy := PackedFloat32Array()
## Wall segments as [ax, ay, bx, by] in local space.
## Oriented: inward normal = left of a->b (Godot y+ down).
var walls: Array[PackedFloat32Array] = []
## Infinite planes as [nx, ny, d] with inward unit normal; point p is inside if p·n >= d + rad.
var planes: Array[PackedFloat32Array] = []

var _rect: ColorRect
var _mat: ShaderMaterial
var _img: Image
var _tex: ImageTexture
var _pad := 80.0


func _ready() -> void:
	z_index = 8
	_mat = ShaderMaterial.new()
	var sh: Shader = load("res://shaders/liquid_flow_metaball.gdshader") as Shader
	_mat.shader = sh
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	_rect.color = Color(1, 1, 1, 1)
	add_child(_rect)
	_img = Image.create(MAX_PARTICLES, 1, false, Image.FORMAT_RGBAF)
	_tex = ImageTexture.create_from_image(_img)
	_mat.set_shader_parameter("particle_data", _tex)
	_mat.set_shader_parameter("influence_mul", 2.85)
	_mat.set_shader_parameter("threshold", 0.32)
	_mat.set_shader_parameter("rim_soft", 0.55)
	_mat.set_shader_parameter("rim_boost", 0.38)
	_mat.set_shader_parameter("highlight", 0.22)
	_mat.set_shader_parameter("liquid_color", liquid_color)


func clear_particles() -> void:
	px = PackedFloat32Array()
	py = PackedFloat32Array()
	vx = PackedFloat32Array()
	vy = PackedFloat32Array()


func particle_count() -> int:
	return px.size()


func add_wall(a: Vector2, b: Vector2) -> void:
	var s := PackedFloat32Array([a.x, a.y, b.x, b.y])
	walls.append(s)


func add_plane(inward_normal: Vector2, point_on_plane: Vector2) -> void:
	var n := inward_normal.normalized()
	var d := n.dot(point_on_plane)
	planes.append(PackedFloat32Array([n.x, n.y, d]))


func clear_walls() -> void:
	walls.clear()
	planes.clear()


func spawn_disk(center: Vector2, radius: float, count: int, jitter := 0.35, initial_vel := Vector2.ZERO) -> void:
	count = clampi(count, 1, MAX_PARTICLES - px.size())
	if count <= 0:
		return
	# Sunflower / Vogel disk packing so the rest state is round.
	var golden := PI * (3.0 - sqrt(5.0))
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var r := radius * sqrt(t)
		var ang := i * golden
		var jx := (randf() - 0.5) * jitter * particle_radius
		var jy := (randf() - 0.5) * jitter * particle_radius
		px.append(center.x + cos(ang) * r + jx)
		py.append(center.y + sin(ang) * r + jy)
		vx.append(initial_vel.x + (randf() - 0.5) * 8.0)
		vy.append(initial_vel.y + (randf() - 0.5) * 8.0)


func apply_impulse_disk(center: Vector2, radius: float, impulse: Vector2) -> void:
	var r2 := radius * radius
	for i in px.size():
		var dx := px[i] - center.x
		var dy := py[i] - center.y
		if dx * dx + dy * dy <= r2:
			vx[i] += impulse.x
			vy[i] += impulse.y


func com() -> Vector2:
	var n := px.size()
	if n < 1:
		return Vector2.ZERO
	var c := Vector2.ZERO
	for i in n:
		c.x += px[i]
		c.y += py[i]
	return c / float(n)


func bounds() -> Rect2:
	var n := px.size()
	if n < 1:
		return Rect2()
	var min_p := Vector2(px[0], py[0])
	var max_p := Vector2(px[0], py[0])
	for i in n:
		min_p.x = minf(min_p.x, px[i])
		min_p.y = minf(min_p.y, py[i])
		max_p.x = maxf(max_p.x, px[i])
		max_p.y = maxf(max_p.y, py[i])
	return Rect2(min_p, max_p - min_p)


func _physics_process(delta: float) -> void:
	if px.is_empty():
		if _rect != null:
			_rect.visible = false
		return
	var dt := clampf(delta, 0.0, 0.05)
	var sub := dt / float(maxi(substeps, 1))
	for _s in substeps:
		_sph_step(sub)
		_collide_walls()
	_upload_render()


func _sph_step(dt: float) -> void:
	var n := px.size()
	var h := interact_h
	var h2 := h * h
	var dens := PackedFloat32Array()
	dens.resize(n)
	var poly6 := 4.0 / (PI * h2)
	for i in n:
		var di := 0.0
		for j in n:
			var dx := px[i] - px[j]
			var dy := py[i] - py[j]
			var r2 := dx * dx + dy * dy
			if r2 >= h2:
				continue
			var q := 1.0 - r2 / h2
			di += mass * poly6 * q * q
		dens[i] = maxf(di, 0.05)

	# Target rest ≈ sunflower packing neighbors; mul softens compressibility.
	var rest_d := rest_dens_mul * _estimate_rest(poly6)

	var fx := PackedFloat32Array()
	var fy := PackedFloat32Array()
	fx.resize(n)
	fy.resize(n)
	for i in n:
		var f := Vector2.ZERO
		var pi_p := gas_k * (dens[i] - rest_d)
		for j in n:
			if i == j:
				continue
			var dx := px[i] - px[j]
			var dy := py[i] - py[j]
			var r2 := dx * dx + dy * dy
			if r2 >= h2 or r2 < 0.0000001:
				continue
			var r := sqrt(r2)
			var q := 1.0 - r / h
			var dir := Vector2(dx, dy) / r
			var pj_p := gas_k * (dens[j] - rest_d)
			var pforce := -mass * (pi_p + pj_p) / (2.0 * dens[j]) * (30.0 / (PI * h * h * h)) * q * q
			f += dir * pforce
			var dv := Vector2(vx[j] - vx[i], vy[j] - vy[i])
			f += dv * (viscosity * mass / dens[j]) * q
			f += -dir * (cohesion * mass * q)
		if gravity_enabled:
			f += gravity * mass
		f += -world_damp * Vector2(vx[i], vy[i])
		fx[i] = f.x
		fy[i] = f.y

	for i in n:
		vx[i] += fx[i] / mass * dt
		vy[i] += fy[i] / mass * dt
		# Soft speed clamp to keep demos stable.
		var sp2 := vx[i] * vx[i] + vy[i] * vy[i]
		var max_sp := 1400.0
		if sp2 > max_sp * max_sp:
			var s := max_sp / sqrt(sp2)
			vx[i] *= s
			vy[i] *= s
		px[i] += vx[i] * dt
		py[i] += vy[i] * dt


func _estimate_rest(poly6: float) -> float:
	# Approximate rest density for sunflower packing at particle_radius spacing.
	var spacing := particle_radius * 1.15
	var h := interact_h
	var h2 := h * h
	var acc := 0.0
	# Self + ~6 neighbors ring.
	acc += mass * poly6
	for k in 6:
		var ang := float(k) * TAU / 6.0
		var r2 := spacing * spacing
		if r2 < h2:
			var q := 1.0 - r2 / h2
			acc += mass * poly6 * q * q
	return maxf(acc, 0.2)


func _collide_walls() -> void:
	if walls.is_empty() and planes.is_empty():
		return
	var rad := particle_radius * 0.95
	for i in px.size():
		var p := Vector2(px[i], py[i])
		var v := Vector2(vx[i], vy[i])
		for pl in planes:
			var nrm := Vector2(pl[0], pl[1])
			var d: float = pl[2]
			var signed := p.dot(nrm) - d
			if signed >= rad:
				continue
			var pen := rad - signed
			p += nrm * pen
			var vn := v.dot(nrm)
			if vn < 0.0:
				v -= (1.0 + wall_bounce) * vn * nrm
				var vt := v - nrm * v.dot(nrm)
				v -= vt * wall_friction
		for w in walls:
			var a := Vector2(w[0], w[1])
			var b := Vector2(w[2], w[3])
			var ab := b - a
			var len := ab.length()
			if len < 0.0001:
				continue
			var tangent := ab / len
			# Inward normal = left of directed segment (CCW basin).
			var nrm := Vector2(-tangent.y, tangent.x)
			var t := clampf((p - a).dot(ab) / (len * len), 0.0, 1.0)
			var closest := a + ab * t
			var delta := p - closest
			# Signed distance along inward normal (positive = inside).
			var signed := delta.dot(nrm)
			var end_dist := delta.length()
			var near_segment := t > 0.0 and t < 1.0
			var near_endpoint := end_dist <= rad * 1.25
			if not near_segment and not near_endpoint:
				continue
			# Outside or penetrating the inward shell.
			if signed >= rad:
				continue
			var pen := rad - signed
			p += nrm * pen
			var vn := v.dot(nrm)
			if vn < 0.0:
				v -= (1.0 + wall_bounce) * vn * nrm
				var vt := v - nrm * v.dot(nrm)
				v -= vt * wall_friction
		px[i] = p.x
		py[i] = p.y
		vx[i] = v.x
		vy[i] = v.y


func _upload_render() -> void:
	var n := px.size()
	if n < 1:
		_rect.visible = false
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for i in n:
		min_p.x = minf(min_p.x, px[i])
		min_p.y = minf(min_p.y, py[i])
		max_p.x = maxf(max_p.x, px[i])
		max_p.y = maxf(max_p.y, py[i])
	# Include walls in bounds so the bowl stays on screen with the liquid.
	for w in walls:
		for k in [0, 2]:
			min_p.x = minf(min_p.x, w[k])
			max_p.x = maxf(max_p.x, w[k])
		for k in [1, 3]:
			min_p.y = minf(min_p.y, w[k])
			max_p.y = maxf(max_p.y, w[k])
	min_p -= Vector2(_pad, _pad)
	max_p += Vector2(_pad, _pad)
	var size := max_p - min_p
	size.x = maxf(size.x, 8.0)
	size.y = maxf(size.y, 8.0)
	_rect.position = min_p
	_rect.size = size
	_rect.visible = true

	_img.fill(Color(0, 0, 0, 0))
	for i in n:
		var local := Vector2(px[i], py[i]) - min_p
		_img.set_pixel(i, 0, Color(local.x, local.y, particle_radius, 1.0))
	# Clear unused slots so old particles don't ghost if count shrinks.
	for i in range(n, MAX_PARTICLES):
		_img.set_pixel(i, 0, Color(0, 0, 0, 0))
	_tex.update(_img)
	_mat.set_shader_parameter("particle_data", _tex)
	_mat.set_shader_parameter("particle_count", n)
	_mat.set_shader_parameter("particle_tex_width", MAX_PARTICLES)
	_mat.set_shader_parameter("rect_size", size)
	_mat.set_shader_parameter("liquid_color", liquid_color)


func draw_walls_on(ci: CanvasItem, color := Color(0.75, 0.78, 0.85, 0.95), width := 6.0) -> void:
	for w in walls:
		ci.draw_line(Vector2(w[0], w[1]), Vector2(w[2], w[3]), color, width, true)
