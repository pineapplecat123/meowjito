extends Node2D
class_name SlimeBlobField
## Manages several soft-body slime blobs that soft-collide and fuse into one
## closed contour when they overlap enough. Walls/planes are shared.

@export var gravity_enabled := true
@export var gravity := Vector2(0, 1600)
@export var edge_compliance := 0.91
@export var bend_compliance := 0.975
@export var pressure_k := 0.016
@export var rest_plasticity := 0.055
@export var global_damp := 0.966
@export var substeps := 10
@export var constraint_iters := 2
@export var collide_radius := 6.5
@export var wall_bounce := 0.10
@export var wall_friction := 0.55
@export var liquid_color := Color(0.36, 0.76, 1.0, 0.93)
@export var rim_color := Color(0.82, 0.95, 1.0, 0.70)
## Merge when COM distance < (r1+r2) * merge_mul (higher = easier fuse).
@export var merge_mul := 0.92
## Soft contact band when closer than (r1+r2) * contact_mul (before merge).
@export var contact_mul := 1.08
@export var soft_push := 0.10
## Gentle pull that helps overlapping slimes finish absorbing.
@export var fuse_pull := 0.32
@export var max_points_per_blob := 56

var blobs: Array[SlimeBlobSim] = []
var planes: Array[PackedFloat32Array] = []
var walls: Array[PackedFloat32Array] = []
var _merge_cooldown := 0.0
## Frames each unordered pair has spent inside the contact band.
var _contact_frames: Dictionary = {}
@export var merge_after_frames := 10


func clear() -> void:
	for b in blobs:
		if is_instance_valid(b):
			b.queue_free()
	blobs.clear()
	_contact_frames.clear()


func blob_count() -> int:
	_prune()
	return blobs.size()


func add_plane(inward_normal: Vector2, point_on_plane: Vector2) -> void:
	var n := inward_normal.normalized()
	planes.append(PackedFloat32Array([n.x, n.y, n.dot(point_on_plane)]))
	_sync_walls_to_blobs()


func add_wall(a: Vector2, b: Vector2) -> void:
	walls.append(PackedFloat32Array([a.x, a.y, b.x, b.y]))
	_sync_walls_to_blobs()


func clear_walls() -> void:
	planes.clear()
	walls.clear()
	_sync_walls_to_blobs()


func draw_walls_on(ci: CanvasItem, color := Color(0.75, 0.78, 0.85, 0.95), width := 6.0) -> void:
	for w in walls:
		ci.draw_line(Vector2(w[0], w[1]), Vector2(w[2], w[3]), color, width, true)


func spawn_blob(center: Vector2, radius: float, count := 28, initial_vel := Vector2.ZERO) -> SlimeBlobSim:
	var b := _make_blob()
	add_child(b)
	b.spawn_circle(center, radius, count, initial_vel)
	_apply_walls(b)
	blobs.append(b)
	return b


func spawn_soft_blob(center: Vector2, radius: float, count := 28, initial_vel := Vector2.ZERO, squash := Vector2(1.18, 0.80), wobble := 0.14) -> SlimeBlobSim:
	var b := _make_blob()
	add_child(b)
	b.spawn_soft_oval(center, radius, count, initial_vel, squash, wobble)
	_apply_walls(b)
	blobs.append(b)
	return b


func apply_impulse_all(impulse: Vector2) -> void:
	for b in blobs:
		if is_instance_valid(b):
			b.apply_impulse(impulse)


func total_rest_area() -> float:
	var a := 0.0
	for b in blobs:
		if is_instance_valid(b):
			a += b.rest_area
	return a


func all_single_connected() -> bool:
	for b in blobs:
		if not is_instance_valid(b):
			continue
		if not b.is_single_blob():
			return false
	return blobs.size() > 0


func _make_blob() -> SlimeBlobSim:
	var b := SlimeBlobSim.new()
	b.auto_step = false
	b.gravity_enabled = gravity_enabled
	b.gravity = gravity
	b.edge_compliance = edge_compliance
	b.bend_compliance = bend_compliance
	b.pressure_k = pressure_k
	b.rest_plasticity = rest_plasticity
	b.global_damp = global_damp
	b.substeps = substeps
	b.constraint_iters = constraint_iters
	b.collide_radius = collide_radius
	b.wall_bounce = wall_bounce
	b.wall_friction = wall_friction
	b.liquid_color = liquid_color
	b.rim_color = rim_color
	b.z_index = 8
	return b


func _apply_walls(b: SlimeBlobSim) -> void:
	b.planes = planes.duplicate()
	b.walls = walls.duplicate()


func _sync_walls_to_blobs() -> void:
	for b in blobs:
		if is_instance_valid(b):
			_apply_walls(b)


func _prune() -> void:
	var kept: Array[SlimeBlobSim] = []
	for b in blobs:
		if is_instance_valid(b):
			kept.append(b)
	blobs = kept


func _physics_process(delta: float) -> void:
	_prune()
	if blobs.is_empty():
		return
	var dt := clampf(delta, 0.0, 0.05)
	_merge_cooldown = maxf(_merge_cooldown - dt, 0.0)
	for b in blobs:
		b.gravity_enabled = gravity_enabled
		b.gravity = gravity
		b.edge_compliance = edge_compliance
		b.bend_compliance = bend_compliance
		b.pressure_k = pressure_k
		b.global_damp = global_damp
		b.step_full(dt)
	_cull_or_rescue_degenerates()
	_soft_contacts()
	if _merge_cooldown <= 0.0:
		_try_merges()


## Keep merging closest pairs until one blob remains (demo choreography helper).
func force_merge_until_one(max_steps := 4) -> void:
	_prune()
	var steps := 0
	while blobs.size() > 1 and steps < max_steps:
		steps += 1
		var best_i := -1
		var best_j := -1
		var best_d := INF
		for i in blobs.size():
			var a := blobs[i]
			if not is_instance_valid(a):
				continue
			for j in range(i + 1, blobs.size()):
				var b := blobs[j]
				if not is_instance_valid(b):
					continue
				var d := a.com().distance_to(b.com())
				if d < best_d:
					best_d = d
					best_i = i
					best_j = j
		if best_i < 0:
			break
		_merge_pair(best_i, best_j)
		_prune()
	_contact_frames.clear()
	_merge_cooldown = 0.05


func _cull_or_rescue_degenerates() -> void:
	_prune()
	var degenerates: Array[int] = []
	for i in blobs.size():
		var b := blobs[i]
		if not is_instance_valid(b) or b.point_n() < 3:
			degenerates.append(i)
			continue
		var bb := b.bounds()
		var live := b.current_area()
		var thin := mini(bb.size.x, bb.size.y) < 22.0
		var tiny := live < maxf(b.area_floor, b.rest_area) * 0.25 or live < 400.0
		if thin or tiny:
			degenerates.append(i)
	if degenerates.is_empty():
		return
	# Merge each degenerate into the nearest healthy blob (or drop if alone).
	degenerates.sort()
	degenerates.reverse()
	for di in degenerates:
		_prune()
		if di < 0 or di >= blobs.size():
			continue
		var victim := blobs[di]
		if not is_instance_valid(victim):
			continue
		var best_j := -1
		var best_d := INF
		var vc := victim.com()
		for j in blobs.size():
			if j == di:
				continue
			var other := blobs[j]
			if not is_instance_valid(other):
				continue
			var ob := other.bounds()
			if mini(ob.size.x, ob.size.y) < 22.0:
				continue
			var d := vc.distance_to(other.com())
			if d < best_d:
				best_d = d
				best_j = j
		if best_j >= 0 and best_d < 220.0:
			_merge_pair(mini(di, best_j), maxi(di, best_j))
		else:
			# Far scrap / wall smear: donate mass to nearest healthy blob if any, then free.
			if best_j >= 0 and best_j < blobs.size():
				var host: SlimeBlobSim = blobs[best_j]
				if is_instance_valid(host):
					host.rest_area += maxf(victim.rest_area, victim.current_area())
					host.area_floor = maxf(host.area_floor, host.rest_area * 0.88)
			blobs.remove_at(di)
			victim.queue_free()


func _soft_contacts() -> void:
	var n := blobs.size()
	for i in n:
		var a := blobs[i]
		if not is_instance_valid(a) or a.point_n() < 3:
			continue
		for j in range(i + 1, n):
			var b := blobs[j]
			if not is_instance_valid(b) or b.point_n() < 3:
				continue
			var ca := a.com()
			var cb := b.com()
			var ra := a.approx_radius()
			var rb := b.approx_radius()
			var delta := cb - ca
			var dist := delta.length()
			var contact := (ra + rb) * contact_mul
			var merge_at := (ra + rb) * merge_mul
			if dist < 0.001 or dist >= contact:
				continue
			var nrm := delta / dist
			if dist < merge_at:
				# Already in merge band — nudge COMs together so fuse wins this frame.
				var pull := nrm * ((merge_at - dist) * fuse_pull * 0.5)
				_nudge_blob(a, pull, ca, nrm)
				_nudge_blob(b, -pull, cb, -nrm)
				continue
			var overlap := contact - dist
			# Outer band: mild squash push; inner half: start pulling to fuse.
			var band_t := clampf((contact - dist) / maxf(contact - merge_at, 0.001), 0.0, 1.0)
			var push_amt := overlap * soft_push * (1.0 - band_t) * 0.5
			var pull_amt := overlap * fuse_pull * band_t * 0.5
			var push := nrm * (push_amt - pull_amt)
			_nudge_blob(a, -push, ca, nrm)
			_nudge_blob(b, push, cb, -nrm)


func _nudge_blob(blob: SlimeBlobSim, push: Vector2, center: Vector2, outward: Vector2) -> void:
	var dt0 := 1.0 / 60.0
	for i in blob.point_n():
		var p := Vector2(blob.px[i], blob.py[i])
		var along := (p - center).normalized()
		var w := clampf(along.dot(outward) * 0.5 + 0.5, 0.15, 1.0)
		blob.px[i] += push.x * w
		blob.py[i] += push.y * w
		# Keep a bit of the push as velocity so contact feels springy.
		blob.ox[i] -= push.x * w * 0.35
		blob.oy[i] -= push.y * w * 0.35


func _try_merges() -> void:
	_update_contact_frames()
	var guard := 0
	while guard < 8:
		guard += 1
		_prune()
		var pair := _find_merge_pair()
		if pair.x < 0:
			return
		_merge_pair(int(pair.x), int(pair.y))
		_merge_cooldown = 0.05
		_contact_frames.clear()


func _pair_key(a: SlimeBlobSim, b: SlimeBlobSim) -> String:
	return "%s|%s" % [str(a.get_instance_id()), str(b.get_instance_id())]


func _update_contact_frames() -> void:
	var seen: Dictionary = {}
	var n := blobs.size()
	for i in n:
		var a := blobs[i]
		if not is_instance_valid(a):
			continue
		for j in range(i + 1, n):
			var b := blobs[j]
			if not is_instance_valid(b):
				continue
			var ca := a.com()
			var cb := b.com()
			var ra := a.approx_radius()
			var rb := b.approx_radius()
			var dist := ca.distance_to(cb)
			var key := _pair_key(a, b)
			# Count frames while overlapping the soft contact shell.
			if dist < (ra + rb) * maxf(contact_mul, merge_mul):
				_contact_frames[key] = int(_contact_frames.get(key, 0)) + 1
				seen[key] = true
			elif dist < (ra + rb) * 1.25 and _surface_near(a, b, 10.0):
				_contact_frames[key] = int(_contact_frames.get(key, 0)) + 1
				seen[key] = true
	# Drop stale pairs.
	for k in _contact_frames.keys():
		if not seen.has(k):
			_contact_frames.erase(k)


func _find_merge_pair() -> Vector2i:
	var n := blobs.size()
	for i in n:
		var a := blobs[i]
		if not is_instance_valid(a):
			continue
		for j in range(i + 1, n):
			var b := blobs[j]
			if not is_instance_valid(b):
				continue
			if _should_merge(a, b):
				return Vector2i(i, j)
	return Vector2i(-1, -1)


func _should_merge(a: SlimeBlobSim, b: SlimeBlobSim) -> bool:
	var ca := a.com()
	var cb := b.com()
	var ra := a.approx_radius()
	var rb := b.approx_radius()
	var dist := ca.distance_to(cb)
	# Primary: COM firmly overlapping the sum of radii.
	if dist <= (ra + rb) * merge_mul:
		return true
	# Deep ring intrusion only (soft ovals are wide — do NOT use loose surface-near
	# as an instant fuse; that melted zero-g before the approach was visible).
	if dist <= (ra + rb) * 0.85 and _rings_overlap(a, b, 0.45):
		return true
	# Sustained contact inside the soft band → force fuse.
	var frames := int(_contact_frames.get(_pair_key(a, b), 0))
	if frames >= merge_after_frames and dist <= (ra + rb) * maxf(contact_mul, 1.05):
		return true
	return false


func _rings_overlap(a: SlimeBlobSim, b: SlimeBlobSim, frac: float) -> bool:
	var cb := b.com()
	var rb := b.approx_radius() * frac
	for i in a.point_n():
		if Vector2(a.px[i], a.py[i]).distance_to(cb) < rb:
			return true
	var ca := a.com()
	var ra := a.approx_radius() * frac
	for i in b.point_n():
		if Vector2(b.px[i], b.py[i]).distance_to(ca) < ra:
			return true
	return false


func _surface_near(a: SlimeBlobSim, b: SlimeBlobSim, gap: float) -> bool:
	var gap2 := gap * gap
	for i in a.point_n():
		var pa := Vector2(a.px[i], a.py[i])
		for j in b.point_n():
			if pa.distance_squared_to(Vector2(b.px[j], b.py[j])) <= gap2:
				return true
	return false


func _merge_pair(i: int, j: int) -> void:
	if i < 0 or j < 0 or i >= blobs.size() or j >= blobs.size() or i == j:
		return
	var a := blobs[i]
	var b := blobs[j]
	if not is_instance_valid(a) or not is_instance_valid(b):
		return
	var fused := _build_fused(a, b)
	# Remove higher index first.
	var hi := maxi(i, j)
	var lo := mini(i, j)
	var old_hi := blobs[hi]
	var old_lo := blobs[lo]
	blobs.remove_at(hi)
	blobs.remove_at(lo)
	if is_instance_valid(old_hi):
		old_hi.queue_free()
	if is_instance_valid(old_lo):
		old_lo.queue_free()
	add_child(fused)
	blobs.append(fused)


func _build_fused(a: SlimeBlobSim, b: SlimeBlobSim) -> SlimeBlobSim:
	var pts_a := a.ring_points()
	var pts_b := b.ring_points()
	var all := PackedVector2Array()
	all.append_array(pts_a)
	all.append_array(pts_b)
	var hull := convex_hull(all)
	if hull.size() < 8:
		# Fallback: circle at mass-weighted COM.
		var area_a := maxf(a.rest_area, a.current_area())
		var area_b := maxf(b.rest_area, b.current_area())
		var area := area_a + area_b
		var c := (a.com() * area_a + b.com() * area_b) / maxf(area_a + area_b, 1.0)
		var r := sqrt(area / PI)
		var n := clampi(int((a.point_n() + b.point_n()) * 0.55), 24, max_points_per_blob)
		var fused := _make_blob()
		var v := (a.mean_velocity() * area_a + b.mean_velocity() * area_b) / maxf(area_a + area_b, 1.0)
		fused.spawn_circle(c, r, n, v)
		fused.rest_area = area
		fused.area_floor = area * 0.90
		_apply_walls(fused)
		return fused

	var target_n := clampi(int((a.point_n() + b.point_n()) * 0.55), 24, max_points_per_blob)
	var ring := resample_closed(hull, target_n)
	var area_a2 := maxf(a.rest_area, a.current_area())
	var area_b2 := maxf(b.rest_area, b.current_area())
	var target_area := area_a2 + area_b2
	# Velocity at each new point: blend of nearest samples from a and b.
	var vels := PackedVector2Array()
	vels.resize(ring.size())
	var va := a.ring_velocities()
	var vb := b.ring_velocities()
	var mean_v := (a.mean_velocity() * area_a2 + b.mean_velocity() * area_b2) / maxf(area_a2 + area_b2, 1.0)
	for i in ring.size():
		var p := ring[i]
		var na := _nearest_idx(pts_a, p)
		var nb := _nearest_idx(pts_b, p)
		var da := p.distance_to(pts_a[na])
		var db := p.distance_to(pts_b[nb])
		var w := db / maxf(da + db, 0.0001) # closer to a → weight a
		vels[i] = va[na] * w + vb[nb] * (1.0 - w)
		# Pull toward mean so the fused body doesn't tear apart.
		vels[i] = vels[i].lerp(mean_v, 0.35)

	# Mild area match only — keep the peanut / joined silhouette.
	ring = _scale_ring_to_area(ring, target_area * 0.92)

	var fused2 := _make_blob()
	fused2.rebuild_from_ring(ring, vels, target_area)
	# Freshly fused body keeps soft walls but conserves combined mass.
	fused2.rest_plasticity = rest_plasticity
	fused2.pressure_k = pressure_k
	fused2.rest_area = target_area
	fused2.area_floor = target_area * 0.90
	fused2.rest_radius = sqrt(target_area / PI)
	_apply_walls(fused2)
	return fused2


func _nearest_idx(pts: PackedVector2Array, p: Vector2) -> int:
	var best := 0
	var best_d := INF
	for i in pts.size():
		var d := p.distance_squared_to(pts[i])
		if d < best_d:
			best_d = d
			best = i
	return best


func _scale_ring_to_area(ring: PackedVector2Array, target_area: float) -> PackedVector2Array:
	var n := ring.size()
	if n < 3:
		return ring
	var c := Vector2.ZERO
	for p in ring:
		c += p
	c /= float(n)
	var area := 0.0
	for i in n:
		var j := (i + 1) % n
		area += ring[i].x * ring[j].y - ring[j].x * ring[i].y
	area = absf(area) * 0.5
	if area < 1.0:
		return ring
	var s := sqrt(maxf(target_area, 1.0) / area)
	# Keep fusion mild — don't explode scale in one frame.
	s = clampf(s, 0.90, 1.12)
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = c + (ring[i] - c) * s
	return out


## Andrew's monotone chain. Returns CCW hull without repeating first point.
static func convex_hull(points: PackedVector2Array) -> PackedVector2Array:
	var pts: Array[Vector2] = []
	for p in points:
		pts.append(p)
	if pts.size() <= 1:
		return PackedVector2Array(pts)
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.x < b.x or (is_equal_approx(a.x, b.x) and a.y < b.y)
	)
	# Unique-ish
	var uniq: Array[Vector2] = []
	for p in pts:
		if uniq.is_empty() or uniq[uniq.size() - 1].distance_squared_to(p) > 0.01:
			uniq.append(p)
	pts = uniq
	if pts.size() <= 2:
		return PackedVector2Array(pts)

	var lower: Array[Vector2] = []
	for p in pts:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], p) <= 0.0:
			lower.pop_back()
		lower.append(p)

	var upper: Array[Vector2] = []
	for ii in range(pts.size() - 1, -1, -1):
		var p: Vector2 = pts[ii]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], p) <= 0.0:
			upper.pop_back()
		upper.append(p)

	lower.pop_back()
	upper.pop_back()
	var hull: Array[Vector2] = []
	hull.append_array(lower)
	hull.append_array(upper)
	return PackedVector2Array(hull)


static func _cross(o: Vector2, a: Vector2, b: Vector2) -> float:
	return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)


## Even arc-length resample of a closed polyline.
static func resample_closed(ring: PackedVector2Array, count: int) -> PackedVector2Array:
	var n := ring.size()
	count = maxi(count, 8)
	if n < 2:
		return ring
	var seg := PackedFloat32Array()
	seg.resize(n)
	var total := 0.0
	for i in n:
		var j := (i + 1) % n
		var len := ring[i].distance_to(ring[j])
		seg[i] = len
		total += len
	if total < 0.001:
		return ring
	var out := PackedVector2Array()
	out.resize(count)
	for k in count:
		var target := (float(k) / float(count)) * total
		var acc := 0.0
		var placed := false
		for i in n:
			var len2: float = seg[i]
			if acc + len2 >= target or i == n - 1:
				var t := 0.0 if len2 < 0.0001 else (target - acc) / len2
				t = clampf(t, 0.0, 1.0)
				var j := (i + 1) % n
				out[k] = ring[i].lerp(ring[j], t)
				placed = true
				break
			acc += len2
		if not placed:
			out[k] = ring[0]
	return out
