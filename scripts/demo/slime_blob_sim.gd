extends Node2D
class_name SlimeBlobSim
## Soft-body slime blob (PBD / Verlet): one closed ring of points with
## distance constraints + area pressure. Topology cannot split into drops.
## Drawn as a filled triangle-fan contour (not particle dots).
## Multiple instances can be fused via rebuild_from_ring / SlimeBlobField.

@export var gravity_enabled := true
@export var gravity := Vector2(0, 1600)
@export var point_count := 28
@export var rest_radius := 90.0
## Higher = softer edge (0..1). Very soft slime uses ~0.8+.
@export var edge_compliance := 0.90
## Higher = softer bend / less kink resistance.
@export var bend_compliance := 0.97
## Lower = less circular pressure (more squash / jiggle).
@export var pressure_k := 0.018
## How fast rest edge/bend lengths follow the live shape (0=elastic circle, ~0.05=soft memory).
@export var rest_plasticity := 0.045
@export var global_damp := 0.968
@export var substeps := 10
@export var constraint_iters := 2
@export var collide_radius := 6.0
@export var wall_bounce := 0.12
@export var wall_friction := 0.50
@export var liquid_color := Color(0.38, 0.76, 1.0, 0.92)
@export var rim_color := Color(0.82, 0.95, 1.0, 0.70)
@export var highlight_color := Color(1.0, 1.0, 1.0, 0.30)
## When false, a manager (SlimeBlobField) steps this blob.
@export var auto_step := true
## Allow disabling the anti-filament compaction (bullet droplets manage their own elongation).
var compact_enabled := true

var px := PackedFloat32Array()
var py := PackedFloat32Array()
var ox := PackedFloat32Array() ## previous positions (Verlet)
var oy := PackedFloat32Array()
var rest_edge := 0.0
var rest_bend := 0.0
var rest_area := 0.0
## Conserved mass floor — rest_area will not shrink below this.
var area_floor := 0.0
var planes: Array[PackedFloat32Array] = []
var walls: Array[PackedFloat32Array] = []


func clear() -> void:
	px = PackedFloat32Array()
	py = PackedFloat32Array()
	ox = PackedFloat32Array()
	oy = PackedFloat32Array()
	rest_edge = 0.0
	rest_bend = 0.0
	rest_area = 0.0
	area_floor = 0.0


func point_n() -> int:
	return px.size()


func add_plane(inward_normal: Vector2, point_on_plane: Vector2) -> void:
	var n := inward_normal.normalized()
	planes.append(PackedFloat32Array([n.x, n.y, n.dot(point_on_plane)]))


func add_wall(a: Vector2, b: Vector2) -> void:
	walls.append(PackedFloat32Array([a.x, a.y, b.x, b.y]))


func clear_walls() -> void:
	planes.clear()
	walls.clear()


func copy_walls_from(other: SlimeBlobSim) -> void:
	planes = other.planes.duplicate()
	walls = other.walls.duplicate()


func spawn_circle(center: Vector2, radius: float, count := -1, initial_vel := Vector2.ZERO) -> void:
	clear()
	if count > 0:
		point_count = count
	rest_radius = radius
	var n := maxi(point_count, 8)
	point_count = n
	px.resize(n)
	py.resize(n)
	ox.resize(n)
	oy.resize(n)
	var dt0 := 1.0 / 60.0
	for i in n:
		var ang := float(i) * TAU / float(n) - PI * 0.5
		var x := center.x + cos(ang) * radius
		var y := center.y + sin(ang) * radius
		px[i] = x
		py[i] = y
		# Verlet: previous = current - vel*dt
		ox[i] = x - initial_vel.x * dt0
		oy[i] = y - initial_vel.y * dt0
	rest_edge = 2.0 * radius * sin(PI / float(n))
	rest_bend = 2.0 * radius * sin(2.0 * PI / float(n))
	rest_area = maxf(absf(_polygon_area()), 1.0)
	area_floor = rest_area * 0.88
	queue_redraw()


## Soft irregular oval — readable as jelly from frame 0 (not a stiff circle).
func spawn_soft_oval(center: Vector2, radius: float, count := -1, initial_vel := Vector2.ZERO, squash := Vector2(1.15, 0.82), wobble := 0.12) -> void:
	spawn_circle(center, radius, count, initial_vel)
	var n := px.size()
	if n < 8:
		return
	for i in n:
		var ang := float(i) * TAU / float(n) - PI * 0.5
		var noise := 1.0 + wobble * sin(ang * 3.0 + radius * 0.07) + wobble * 0.45 * cos(ang * 5.0)
		var rr := radius * noise
		var x := center.x + cos(ang) * rr * squash.x
		var y := center.y + sin(ang) * rr * squash.y
		var dt0 := 1.0 / 60.0
		px[i] = x
		py[i] = y
		ox[i] = x - initial_vel.x * dt0
		oy[i] = y - initial_vel.y * dt0
	_recompute_rest_lengths()
	rest_area = maxf(absf(_polygon_area()), 1.0)
	area_floor = rest_area * 0.88
	queue_redraw()


## Rebuild ring from an ordered closed contour (e.g. fused hull).
## `vels` are world-space velocities matching `pts` (may be empty → zero).
func rebuild_from_ring(pts: PackedVector2Array, vels: PackedVector2Array, target_area: float) -> void:
	var n := pts.size()
	if n < 8:
		return
	clear()
	point_count = n
	px.resize(n)
	py.resize(n)
	ox.resize(n)
	oy.resize(n)
	var dt0 := 1.0 / 60.0
	var has_vel := vels.size() == n
	for i in n:
		var p := pts[i]
		px[i] = p.x
		py[i] = p.y
		var v := vels[i] if has_vel else Vector2.ZERO
		ox[i] = p.x - v.x * dt0
		oy[i] = p.y - v.y * dt0
	_recompute_rest_lengths()
	# Fused / rebuilt blobs keep the requested mass; do not inherit a smaller hull area.
	rest_area = maxf(target_area, 1.0)
	area_floor = rest_area * 0.90
	rest_radius = sqrt(rest_area / PI)
	queue_redraw()


func _recompute_rest_lengths() -> void:
	var n := px.size()
	if n < 3:
		rest_edge = 0.0
		rest_bend = 0.0
		return
	var e_sum := 0.0
	var b_sum := 0.0
	for i in n:
		var j := (i + 1) % n
		var k := (i + 2) % n
		e_sum += Vector2(px[j] - px[i], py[j] - py[i]).length()
		b_sum += Vector2(px[k] - px[i], py[k] - py[i]).length()
	rest_edge = e_sum / float(n)
	rest_bend = b_sum / float(n)


func apply_impulse(impulse: Vector2) -> void:
	# Shift previous positions opposite to impulse so Verlet picks up velocity.
	var dt0 := 1.0 / 60.0
	for i in px.size():
		ox[i] -= impulse.x * dt0
		oy[i] -= impulse.y * dt0


func apply_impulse_half(left: bool, impulse: Vector2) -> void:
	var c := com()
	var dt0 := 1.0 / 60.0
	for i in px.size():
		var on_left := px[i] < c.x
		if on_left == left:
			ox[i] -= impulse.x * dt0
			oy[i] -= impulse.y * dt0


func com() -> Vector2:
	var n := px.size()
	if n < 1:
		return Vector2.ZERO
	var c := Vector2.ZERO
	for i in n:
		c.x += px[i]
		c.y += py[i]
	return c / float(n)


func approx_radius() -> float:
	if rest_area > 1.0:
		return sqrt(rest_area / PI)
	var b := bounds()
	return maxf(b.size.x, b.size.y) * 0.5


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


func velocity_at(i: int) -> Vector2:
	return Vector2(px[i] - ox[i], py[i] - oy[i]) * 60.0


func mean_velocity() -> Vector2:
	var n := px.size()
	if n < 1:
		return Vector2.ZERO
	var v := Vector2.ZERO
	for i in n:
		v += velocity_at(i)
	return v / float(n)


func ring_points() -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(px.size())
	for i in px.size():
		out[i] = Vector2(px[i], py[i])
	return out


func ring_velocities() -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(px.size())
	for i in px.size():
		out[i] = velocity_at(i)
	return out


func is_single_blob(max_gap_mul := 4.0) -> bool:
	var n := px.size()
	if n < 3:
		return false
	var limit := rest_edge * max_gap_mul
	if limit < 1.0:
		limit = approx_radius() * 0.85
	for i in n:
		var j := (i + 1) % n
		var dx := px[j] - px[i]
		var dy := py[j] - py[i]
		if sqrt(dx * dx + dy * dy) > limit:
			return false
	return true


func _physics_process(delta: float) -> void:
	if not auto_step:
		return
	if px.size() < 3:
		return
	var dt := clampf(delta, 0.0, 0.05)
	step_full(dt)


## One full frame: substeps of integrate + constraints + wall collide.
func step_full(dt: float) -> void:
	if px.size() < 3:
		return
	var nsub := maxi(substeps, 1)
	var sub := dt / float(nsub)
	# (px-ox) stores a full-frame delta. Split into one substep so each of the
	# nsub integrates doesn't replay the whole frame (that was ~nsub× too fast).
	_scale_verlet_delta(1.0 / float(nsub))
	for s_i in nsub:
		_verlet_integrate(sub, s_i == 0)
		for _k in constraint_iters:
			_solve_distances()
			_solve_area()
			_collide()
	# Restore a full-frame delta so velocity_at / next frame see the real speed.
	_scale_verlet_delta(float(nsub))
	# Soft memory: rest lengths follow the live outline so the blob can stay
	# squashed / wavy instead of springing back into a stiff circle.
	_relax_rest_geometry()
	# Conserve mass. Never let rest_area collapse with a crushed silhouette —
	# that was shrinking fused puddles into tiny blobs.
	var aabs := maxf(absf(_polygon_area()), 1.0)
	if area_floor <= 0.0:
		area_floor = rest_area * 0.88
	if aabs > rest_area * 1.15:
		# Rare expansion (e.g. after a hard merge) — ease up slightly.
		rest_area = lerpf(rest_area, aabs, 0.01)
	# Pull rest_area back up if numerical crush dropped live area.
	if aabs < area_floor:
		rest_area = maxf(rest_area, area_floor)
	else:
		rest_area = maxf(rest_area, area_floor)
	_compact_filament()
	queue_redraw()


## Stop wall-smear / worm filaments: pull extreme outline back toward a soft disk.
func _compact_filament() -> void:
	if not compact_enabled:
		return
	var n := px.size()
	if n < 8:
		return
	var bb := bounds()
	var mn := mini(bb.size.x, bb.size.y)
	var mx := maxf(bb.size.x, bb.size.y)
	if mx < 1.0:
		return
	var aspect := mn / mx
	# Only act when stretched thin or a side collapsed.
	if aspect >= 0.30 and mn >= 30.0:
		return
	var c := com()
	var target_r := sqrt(maxf(maxf(rest_area, area_floor), 1.0) / PI)
	var pull := 0.42 if aspect < 0.22 else 0.28
	for i in n:
		var p := Vector2(px[i], py[i])
		var d := p - c
		var len := d.length()
		if len < 0.001:
			continue
		var cap := target_r * 1.08
		if len > cap:
			var np := c + d * (lerpf(1.0, cap / len, pull))
			# Keep a bit of Verlet velocity so it still jiggles.
			var vx := px[i] - ox[i]
			var vy := py[i] - oy[i]
			px[i] = np.x
			py[i] = np.y
			ox[i] = np.x - vx * 0.55
			oy[i] = np.y - vy * 0.55


func _relax_rest_geometry() -> void:
	var n := px.size()
	if n < 3 or rest_plasticity <= 0.0:
		return
	var e_sum := 0.0
	var b_sum := 0.0
	for i in n:
		var j := (i + 1) % n
		var k := (i + 2) % n
		e_sum += Vector2(px[j] - px[i], py[j] - py[i]).length()
		b_sum += Vector2(px[k] - px[i], py[k] - py[i]).length()
	var e_avg := e_sum / float(n)
	var b_avg := b_sum / float(n)
	# Soft squash allowed; stretch into a filament is not.
	var e_min := rest_edge * 0.62
	var e_max := rest_edge * 1.22
	var b_min := rest_bend * 0.62
	var b_max := rest_bend * 1.22
	# Also anchor to the spawn scale so long-run drift cannot worm-out.
	var anchor_e := 2.0 * rest_radius * sin(PI / float(n))
	var anchor_b := 2.0 * rest_radius * sin(2.0 * PI / float(n))
	if anchor_e > 0.1:
		e_min = maxf(e_min, anchor_e * 0.58)
		e_max = minf(e_max, anchor_e * 1.18)
		b_min = maxf(b_min, anchor_b * 0.58)
		b_max = minf(b_max, anchor_b * 1.18)
	e_avg = clampf(e_avg, e_min, e_max)
	b_avg = clampf(b_avg, b_min, b_max)
	if rest_edge <= 0.0:
		rest_edge = e_avg
		rest_bend = b_avg
	else:
		rest_edge = lerpf(rest_edge, e_avg, rest_plasticity)
		rest_bend = lerpf(rest_bend, b_avg, rest_plasticity)


func _scale_verlet_delta(mul: float) -> void:
	if is_equal_approx(mul, 1.0):
		return
	for i in px.size():
		var dx := px[i] - ox[i]
		var dy := py[i] - oy[i]
		ox[i] = px[i] - dx * mul
		oy[i] = py[i] - dy * mul


func _verlet_integrate(dt: float, apply_damp := true) -> void:
	var n := px.size()
	var g := gravity if gravity_enabled else Vector2.ZERO
	var acc := g * (dt * dt)
	var c := com()
	var damp := global_damp if apply_damp else 1.0
	for i in n:
		var x := px[i]
		var y := py[i]
		if not (is_finite(x) and is_finite(y) and is_finite(ox[i]) and is_finite(oy[i])):
			# Reset corrupt point near COM on the rest circle.
			var ang := float(i) * TAU / float(n) - PI * 0.5
			x = c.x + cos(ang) * rest_radius * 0.5
			y = c.y + sin(ang) * rest_radius * 0.5
			ox[i] = x
			oy[i] = y
			px[i] = x
			py[i] = y
			continue
		var vx := (x - ox[i]) * damp
		var vy := (y - oy[i]) * damp
		# Per-substep displacement clamp.
		vx = clampf(vx, -8.0, 8.0)
		vy = clampf(vy, -8.0, 8.0)
		ox[i] = x
		oy[i] = y
		px[i] = x + vx + acc.x
		py[i] = y + vy + acc.y


func _solve_distances() -> void:
	var n := px.size()
	# Edge constraints.
	for i in n:
		_constrain_pair(i, (i + 1) % n, rest_edge, edge_compliance)
	# Bend (skip-one) constraints — resist sharp kinks / spikes (softly).
	for i in n:
		_constrain_pair(i, (i + 2) % n, rest_bend, bend_compliance)


func _constrain_pair(i: int, j: int, rest: float, compliance: float) -> void:
	var dx := px[j] - px[i]
	var dy := py[j] - py[i]
	var dist := sqrt(dx * dx + dy * dy)
	if dist < 0.0001:
		# Separate coincident points so normals stay finite.
		dx = 0.01 * float((i % 3) - 1)
		dy = 0.01 * float((j % 3) - 1)
		if absf(dx) + absf(dy) < 0.0001:
			dx = 0.01
		dist = sqrt(dx * dx + dy * dy)
	var nx := dx / dist
	var ny := dy / dist
	var err := dist - rest
	# Clamp so a crushed edge cannot explode into Inf in one iteration.
	err = clampf(err, -rest * 0.85, rest * 1.5)
	var corr := err * (1.0 - compliance) * 0.5
	px[i] += nx * corr
	py[i] += ny * corr
	px[j] -= nx * corr
	py[j] -= ny * corr


func _solve_area() -> void:
	var n := px.size()
	var area := _polygon_area()
	var aabs := maxf(absf(area), 1.0)
	# Target: inflate / deflate toward rest_area.
	var error := (rest_area - aabs) / aabs
	error = clampf(error, -0.75, 0.75)
	var strength := pressure_k * error
	var center := com()
	if not is_finite(center.x) or not is_finite(center.y):
		return
	for i in n:
		var j := (i + 1) % n
		var ax := px[i]
		var ay := py[i]
		var bx := px[j]
		var by := py[j]
		if not (is_finite(ax) and is_finite(ay) and is_finite(bx) and is_finite(by)):
			continue
		var ex := bx - ax
		var ey := by - ay
		var elen := sqrt(ex * ex + ey * ey)
		if elen < 0.0001:
			continue
		var mid := Vector2((ax + bx) * 0.5, (ay + by) * 0.5)
		var nrm := Vector2(-ey / elen, ex / elen)
		if nrm.dot(mid - center) < 0.0:
			nrm = -nrm
		var mag := clampf(strength * elen * 0.25, -6.0, 6.0)
		var push := nrm * mag
		px[i] += push.x
		py[i] += push.y
		px[j] += push.x
		py[j] += push.y


func _polygon_area() -> float:
	var n := px.size()
	var a := 0.0
	for i in n:
		var j := (i + 1) % n
		a += px[i] * py[j] - px[j] * py[i]
	return a * 0.5


func current_area() -> float:
	return absf(_polygon_area())


func _collide() -> void:
	if planes.is_empty() and walls.is_empty():
		return
	var rad := collide_radius
	for i in px.size():
		var p := Vector2(px[i], py[i])
		var v := Vector2(px[i] - ox[i], py[i] - oy[i])
		for pl in planes:
			var nrm := Vector2(pl[0], pl[1])
			var d: float = pl[2]
			var signed := p.dot(nrm) - d
			if signed >= rad:
				continue
			p += nrm * (rad - signed)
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
			var nrm := Vector2(-tangent.y, tangent.x)
			var t := clampf((p - a).dot(ab) / (len * len), 0.0, 1.0)
			var closest := a + ab * t
			var delta := p - closest
			var signed := delta.dot(nrm)
			var end_dist := delta.length()
			var near_segment := t > 0.0 and t < 1.0
			var near_endpoint := end_dist <= rad * 1.5
			if not near_segment and not near_endpoint:
				continue
			if signed >= rad:
				continue
			p += nrm * (rad - signed)
			var vn := v.dot(nrm)
			if vn < 0.0:
				v -= (1.0 + wall_bounce) * vn * nrm
				var vt := v - nrm * v.dot(nrm)
				v -= vt * wall_friction
		px[i] = p.x
		py[i] = p.y
		ox[i] = p.x - v.x
		oy[i] = p.y - v.y


func draw_walls_on(ci: CanvasItem, color := Color(0.75, 0.78, 0.85, 0.95), width := 6.0) -> void:
	for w in walls:
		ci.draw_line(Vector2(w[0], w[1]), Vector2(w[2], w[3]), color, width, true)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if px.size() < 3:
		return
	var smooth := _smoothed_ring(5)
	if smooth.size() < 3:
		return
	var c := com()
	# Halo fan.
	_draw_fan(c, _scaled_about(smooth, c, 1.08), Color(liquid_color.r, liquid_color.g, liquid_color.b, liquid_color.a * 0.20))
	# Body fan — always valid triangulation.
	_draw_fan(c, smooth, liquid_color)
	# Rim.
	var closed := PackedVector2Array(smooth)
	closed.append(smooth[0])
	draw_polyline(closed, rim_color, 6.5, false)
	# Highlight blob near upper-left of body.
	var hi_c := c + Vector2(-rest_radius * 0.18, -rest_radius * 0.28)
	var hi := _scaled_about(smooth, c, 0.38)
	for i in hi.size():
		hi[i] = hi_c + (hi[i] - c) * 0.5
	_draw_fan(hi_c, hi, highlight_color)


func _draw_fan(center: Vector2, ring: PackedVector2Array, color: Color) -> void:
	var n := ring.size()
	if n < 2:
		return
	for i in n:
		var j := (i + 1) % n
		var a := ring[i]
		var b := ring[j]
		# Skip degenerate / tiny / collinear fans that break triangulation.
		if a.distance_squared_to(b) < 0.25:
			continue
		if a.distance_squared_to(center) < 0.25:
			continue
		if b.distance_squared_to(center) < 0.25:
			continue
		var area2 := absf((a.x - center.x) * (b.y - center.y) - (a.y - center.y) * (b.x - center.x))
		if area2 < 0.5:
			continue
		var tri := PackedVector2Array([center, a, b])
		draw_colored_polygon(tri, color)


func _smoothed_ring(subdiv: int) -> PackedVector2Array:
	var n := px.size()
	var out := PackedVector2Array()
	subdiv = maxi(subdiv, 1)
	for i in n:
		var p0 := Vector2(px[(i - 1 + n) % n], py[(i - 1 + n) % n])
		var p1 := Vector2(px[i], py[i])
		var p2 := Vector2(px[(i + 1) % n], py[(i + 1) % n])
		var p3 := Vector2(px[(i + 2) % n], py[(i + 2) % n])
		for s in subdiv:
			var t := float(s) / float(subdiv)
			out.append(_catmull(p0, p1, p2, p3, t))
	return out


func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _scaled_about(pts: PackedVector2Array, center: Vector2, scale: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = center + (pts[i] - center) * scale
	return out


## Compatibility shim for older tests that called force-based step names.
func _soft_step(dt: float) -> void:
	_verlet_integrate(dt)
	for _k in constraint_iters:
		_solve_distances()
		_solve_area()
