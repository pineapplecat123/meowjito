extends Node2D
class_name BulletLiquidField

## In-flight bullets drawn as a metaball density field.
## Physics: small 2D particle fluid per bullet (SPH-like pressure, viscosity,
## cohesion). Rest packing is a disk. Flight inertia deforms the blob; a rear
## bead only appears when a particle cluster physically disconnects — those
## particles leave the body (no separately spawned growing drop).
## Outline refraction lives in the metaball shader. Particle count is small
## so web / many bullets stay cheap; rendering stays 1 slot per body/cluster.

const MAX_BULLETS := 32
const REF_SPEED := 560.0
const PAD := 140.0
const SKIN := 16

## Particles per in-flight liquid bullet (controllable cost).
const PCOUNT := 16
## Interaction radius in "unit blob" space (rest disk radius ≈ 1).
const H := 0.70
const MASS := 1.0
const GAS_K := 52.0
const REST_DENS := 2.8
const VISC := 0.55
const COHESION := 30.0
const DAMP := 2.4
const SUBSTEPS := 3
## Clusters closer than this (× unit scale) stay one body.
const LINK := 1.05
const MIN_SHED := 2
const MAX_SHEDS_PER_BULLET := 2


var _rect: ColorRect
var _mat: ShaderMaterial
var _vis: Dictionary = {}
## Free particle clusters + burst beads drawn as metaball slots.
## Shed: {kind:"shed", px,py,vx,vy, color, opacity, age, life, dir}
## Burst: {kind:"burst", pos, vel, radius, r0, life, age, color, dir, skin, opacity}
var _drops: Array = []
var _tracked: Dictionary = {}
var burst_events: int = 0


func _ready() -> void:
	z_index = 8
	var bbc := BackBufferCopy.new()
	bbc.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(bbc)
	_mat = ShaderMaterial.new()
	var sh: Shader = load("res://shaders/bullet_liquid_metaball.gdshader") as Shader
	_mat.shader = sh
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	_rect.color = Color(1, 1, 1, 1)
	add_child(_rect)
	_mat.set_shader_parameter("influence_mul", 2.35)
	_mat.set_shader_parameter("threshold", 0.42)
	_mat.set_shader_parameter("refract_px", 14.0)
	_mat.set_shader_parameter("rim_soft", 0.72)
	_mat.set_shader_parameter("rim_mix", 0.95)
	_mat.set_shader_parameter("rim_boost", 0.40)


func _process(delta: float) -> void:
	_sync_field(delta)


func drop_count() -> int:
	return _drops.size()


func burst_drop_count() -> int:
	var n := 0
	for d in _drops:
		if str(d.get("kind", "")) == "burst":
			n += 1
	return n


func _sync_field(delta: float) -> void:
	var bullets: Array[Bullet] = []
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight():
				var bb := c as Bullet
				if bb.has_meta("liquid_pin"):
					bb.global_position = bb.get_meta("liquid_pin")
				bullets.append(bb)

	var live_ids: Dictionary = {}
	var bullet_vis: Array = []
	var dt := clampf(delta, 0.0, 0.05)

	for b in bullets:
		live_ids[b.get_instance_id()] = true
		var speed := b.velocity.length()
		if b.has_meta("liquid_speed_override"):
			speed = float(b.get_meta("liquid_speed_override"))
		var dir := b.velocity
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		else:
			dir = dir.normalized()
		var st := _fluid_state(b, dir, speed, dt)
		dir = st["dir"]
		bullet_vis.append({
			"b": b,
			"dir": dir,
			"speed": speed,
			"skin": st["skin"],
			"st": st,
		})

	_step_sheds(dt)
	_detect_bursts(bullets, live_ids)

	if bullets.is_empty() and _drops.is_empty():
		if _rect != null:
			_rect.visible = false
		_mat.set_shader_parameter("bullet_count", 0)
		_prune_vis([])
		return

	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for b in bullets:
		var r := maxf(b.liquid_visual_radius() * 7.0, 48.0)
		var gp := b.global_position
		min_p.x = minf(min_p.x, gp.x - r)
		min_p.y = minf(min_p.y, gp.y - r)
		max_p.x = maxf(max_p.x, gp.x + r)
		max_p.y = maxf(max_p.y, gp.y + r)
	for d in _drops:
		var gp2: Vector2 = _drop_center(d)
		var r2: float = maxf(_drop_radius(d) * 7.0, 24.0)
		min_p.x = minf(min_p.x, gp2.x - r2)
		min_p.y = minf(min_p.y, gp2.y - r2)
		max_p.x = maxf(max_p.x, gp2.x + r2)
		max_p.y = maxf(max_p.y, gp2.y + r2)

	min_p -= Vector2(PAD, PAD)
	max_p += Vector2(PAD, PAD)
	var size := max_p - min_p
	size.x = maxf(size.x, 4.0)
	size.y = maxf(size.y, 4.0)

	var local_min := to_local(min_p)
	_rect.position = local_min
	_rect.size = size
	_rect.visible = true

	var pos_r := PackedVector4Array()
	var dir_sq := PackedVector4Array()
	var cols := PackedColorArray()
	var skin_a := PackedVector4Array()
	var skin_b := PackedVector4Array()
	var skin_c := PackedVector4Array()
	var skin_d := PackedVector4Array()
	pos_r.resize(MAX_BULLETS)
	dir_sq.resize(MAX_BULLETS)
	cols.resize(MAX_BULLETS)
	skin_a.resize(MAX_BULLETS)
	skin_b.resize(MAX_BULLETS)
	skin_c.resize(MAX_BULLETS)
	skin_d.resize(MAX_BULLETS)

	var slot := 0
	var n_bullets := mini(bullet_vis.size(), MAX_BULLETS)
	for i in n_bullets:
		var entry: Dictionary = bullet_vis[i]
		var b2: Bullet = entry["b"]
		var dir2: Vector2 = entry["dir"]
		var skin: PackedFloat32Array = entry["skin"]
		var local := to_local(b2.global_position) - local_min
		pos_r[slot] = Vector4(local.x, local.y, b2.liquid_visual_radius(), b2.liquid_opacity())
		dir_sq[slot] = Vector4(dir2.x, dir2.y, 0.0, 0.0)
		cols[slot] = b2.color
		skin_a[slot] = Vector4(skin[0], skin[1], skin[2], skin[3])
		skin_b[slot] = Vector4(skin[4], skin[5], skin[6], skin[7])
		skin_c[slot] = Vector4(skin[8], skin[9], skin[10], skin[11])
		skin_d[slot] = Vector4(skin[12], skin[13], skin[14], skin[15])
		slot += 1

	var drop_order: Array = []
	for i in _drops.size():
		drop_order.append(i)
	drop_order.sort_custom(func(a: int, b: int) -> bool:
		return _drop_radius(_drops[a]) > _drop_radius(_drops[b])
	)
	for di in drop_order:
		if slot >= MAX_BULLETS:
			break
		var d: Dictionary = _drops[di]
		var center := _drop_center(d)
		var local_d := to_local(center) - local_min
		var dskin: PackedFloat32Array = _drop_skin(d)
		pos_r[slot] = Vector4(local_d.x, local_d.y, _drop_radius(d), float(d.get("opacity", 1.0)))
		var dd: Vector2 = d.get("dir", Vector2.RIGHT)
		if dd.length_squared() < 0.0001:
			dd = Vector2.RIGHT
		else:
			dd = dd.normalized()
		dir_sq[slot] = Vector4(dd.x, dd.y, 0.0, 0.0)
		cols[slot] = d["color"]
		skin_a[slot] = Vector4(dskin[0], dskin[1], dskin[2], dskin[3])
		skin_b[slot] = Vector4(dskin[4], dskin[5], dskin[6], dskin[7])
		skin_c[slot] = Vector4(dskin[8], dskin[9], dskin[10], dskin[11])
		skin_d[slot] = Vector4(dskin[12], dskin[13], dskin[14], dskin[15])
		slot += 1

	for i in range(slot, MAX_BULLETS):
		pos_r[i] = Vector4.ZERO
		dir_sq[i] = Vector4(1, 0, 0, 0)
		cols[i] = Color(0, 0, 0, 0)
		skin_a[i] = Vector4(1, 1, 1, 1)
		skin_b[i] = Vector4(1, 1, 1, 1)
		skin_c[i] = Vector4(1, 1, 1, 1)
		skin_d[i] = Vector4(1, 1, 1, 1)

	_mat.set_shader_parameter("rect_size", size)
	_mat.set_shader_parameter("bullet_count", slot)
	_mat.set_shader_parameter("bullet_pos_r", pos_r)
	_mat.set_shader_parameter("bullet_dir_sq", dir_sq)
	_mat.set_shader_parameter("bullet_color", cols)
	_mat.set_shader_parameter("bullet_skin_a", skin_a)
	_mat.set_shader_parameter("bullet_skin_b", skin_b)
	_mat.set_shader_parameter("bullet_skin_c", skin_c)
	_mat.set_shader_parameter("bullet_skin_d", skin_d)
	_prune_vis(live_ids.keys())


func _prune_vis(live: Array) -> void:
	if live.is_empty():
		_vis.clear()
		return
	var keep: Dictionary = {}
	for id in live:
		keep[int(id)] = true
	var drop: Array = []
	for id in _vis.keys():
		if not keep.has(int(id)):
			drop.append(id)
	for id in drop:
		_vis.erase(id)


func _unit_scale(b: Bullet) -> float:
	return maxf(b.liquid_visual_radius(), 1.0)


func _fluid_state(b: Bullet, target_dir: Vector2, speed: float, delta: float) -> Dictionary:
	var id := b.get_instance_id()
	if not _vis.has(id):
		_vis[id] = _seed_fluid(b, target_dir)
	var st: Dictionary = _vis[id]

	var follow := 1.0 - exp(-10.0 * maxf(delta, 0.0))
	var lagged_dir: Vector2 = st["dir"]
	lagged_dir = lagged_dir.lerp(target_dir, follow)
	if lagged_dir.length_squared() < 0.0001:
		lagged_dir = target_dir
	else:
		lagged_dir = lagged_dir.normalized()
	st["dir"] = lagged_dir

	var drive_speed := 0.0 if b.is_landing() else speed
	var world_vel := lagged_dir * drive_speed
	if b.has_meta("liquid_speed_override") and not b.is_landing():
		world_vel = lagged_dir * float(b.get_meta("liquid_speed_override"))
	elif not b.is_landing() and b.velocity.length_squared() > 0.0001:
		world_vel = b.velocity

	_step_bullet_fluid(b, st, world_vel, delta)
	_vis[id] = st
	return st


func _seed_fluid(b: Bullet, dir: Vector2) -> Dictionary:
	var rng := _rng_for(b.get_instance_id())
	var scale := _unit_scale(b)
	var px := PackedFloat32Array()
	var py := PackedFloat32Array()
	var vx := PackedFloat32Array()
	var vy := PackedFloat32Array()
	px.resize(PCOUNT)
	py.resize(PCOUNT)
	vx.resize(PCOUNT)
	vy.resize(PCOUNT)
	# Disk packing in world space around the bullet.
	var golden := PI * (3.0 - sqrt(5.0))
	for i in PCOUNT:
		var t := (float(i) + 0.5) / float(PCOUNT)
		var r := sqrt(t) * 0.82 * scale
		var ang := float(i) * golden + rng.randf_range(-0.08, 0.08)
		px[i] = b.global_position.x + cos(ang) * r
		py[i] = b.global_position.y + sin(ang) * r
		vx[i] = b.velocity.x
		vy[i] = b.velocity.y
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	for i in SKIN:
		skin[i] = 1.0
	return {
		"dir": dir,
		"px": px,
		"py": py,
		"vx": vx,
		"vy": vy,
		"skin": skin,
		"prev_vel": b.velocity,
		"rng": rng,
		"shed_count": 0,
	}


func _step_bullet_fluid(b: Bullet, st: Dictionary, world_vel: Vector2, delta: float) -> void:
	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var vx: PackedFloat32Array = st["vx"]
	var vy: PackedFloat32Array = st["vy"]
	var n := px.size()
	if n < 1:
		st["skin"] = _circle_skin()
		return

	var scale := _unit_scale(b)
	var prev: Vector2 = st.get("prev_vel", world_vel)
	# Inertia in the bullet frame: acceleration does not land evenly.
	# Rear particles keep more of the old momentum → they lag and the cloud
	# stretches; this is particle dynamics, not a filament timeline.
	var dv := world_vel - prev
	var com0 := _com(px, py)
	var flight: Vector2 = st["dir"]
	if world_vel.length_squared() > 0.0001:
		flight = world_vel.normalized()
	var accel_along := dv.dot(flight)
	for i in n:
		var along := (Vector2(px[i], py[i]) - com0).dot(flight) / scale
		# behind center → rear_w > 0; ahead → 0
		var rear_w := clampf(-along, 0.0, 1.4)
		var nose_w := clampf(along, 0.0, 1.4)
		# Speeding up: rear keeps less of the new velocity (lags).
		# Slowing down: rear overruns (bulges aft).
		var keep := 1.0 - 0.85 * rear_w + 0.25 * nose_w
		vx[i] += dv.x * keep
		vy[i] += dv.y * keep
		# Extra aft slip while accelerating hard — feeds physical necking.
		if accel_along > 8.0:
			vx[i] -= flight.x * accel_along * 0.045 * rear_w
			vy[i] -= flight.y * accel_along * 0.045 * rear_w
	st["prev_vel"] = world_vel

	var dt := clampf(delta, 0.0, 0.05) / float(SUBSTEPS)
	for _s in SUBSTEPS:
		_sph_integrate(px, py, vx, vy, scale, dt, not b.is_landing())

	# Soft stick: pull particle COM onto the gameplay bullet so shots stay readable.
	var com := _com(px, py)
	var shift := b.global_position - com
	for i in n:
		px[i] += shift.x
		py[i] += shift.y
		# Light blend — keep relative particle velocities (the deformation).
		vx[i] = lerpf(vx[i], world_vel.x, 0.045)
		vy[i] = lerpf(vy[i], world_vel.y, 0.045)

	# Physical split: connected components of the particle graph.
	if not b.is_landing() and int(st.get("shed_count", 0)) < MAX_SHEDS_PER_BULLET:
		_maybe_split_clusters(b, st, px, py, vx, vy, scale)

	# Arrays may have shrunk after a split.
	px = st["px"]
	py = st["py"]
	vx = st["vx"]
	vy = st["vy"]
	st["skin"] = _skin_from_particles(px, py, b.global_position, st["dir"], scale)


func _sph_integrate(px: PackedFloat32Array, py: PackedFloat32Array, vx: PackedFloat32Array, vy: PackedFloat32Array, scale: float, dt: float, flying: bool) -> void:
	var n := px.size()
	if n < 1:
		return
	var h := H * scale
	var h2 := h * h
	var dens := PackedFloat32Array()
	dens.resize(n)
	for i in n:
		var di := MASS * (4.0 / (PI * h2)) # self
		for j in n:
			if i == j:
				continue
			var dx := px[i] - px[j]
			var dy := py[i] - py[j]
			var r2 := dx * dx + dy * dy
			if r2 < h2:
				var q := 1.0 - r2 / h2
				di += MASS * (4.0 / (PI * h2)) * q * q
		dens[i] = maxf(di, 0.05)

	var fx := PackedFloat32Array()
	var fy := PackedFloat32Array()
	fx.resize(n)
	fy.resize(n)
	var rest_d := REST_DENS * (MASS * (4.0 / (PI * h2)))
	for i in n:
		var f := Vector2.ZERO
		var pi_p := GAS_K * (dens[i] - rest_d)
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
			var pj_p := GAS_K * (dens[j] - rest_d)
			# Pressure (repulsion when dense).
			var pforce := -MASS * (pi_p + pj_p) / (2.0 * dens[j]) * (30.0 / (PI * h * h * h)) * q * q
			f += dir * pforce
			# Viscosity.
			var dv := Vector2(vx[j] - vx[i], vy[j] - vy[i])
			f += dv * (VISC * MASS / dens[j]) * q
			# Cohesion / surface tension — pulls a soft blob together.
			f += -dir * (COHESION * MASS * q)
		# Light world drag so free oscillations die.
		f += -DAMP * Vector2(vx[i], vy[i]) * (0.15 if flying else 0.55)
		fx[i] = f.x
		fy[i] = f.y

	for i in n:
		vx[i] += fx[i] * dt
		vy[i] += fy[i] * dt
		px[i] += vx[i] * dt
		py[i] += vy[i] * dt


func _com(px: PackedFloat32Array, py: PackedFloat32Array) -> Vector2:
	var n := px.size()
	if n < 1:
		return Vector2.ZERO
	var c := Vector2.ZERO
	for i in n:
		c.x += px[i]
		c.y += py[i]
	return c / float(n)


func _maybe_split_clusters(b: Bullet, st: Dictionary, px: PackedFloat32Array, py: PackedFloat32Array, vx: PackedFloat32Array, vy: PackedFloat32Array, scale: float) -> void:
	var n := px.size()
	if n < MIN_SHED + 4:
		return
	var link := LINK * H * scale
	var link2 := link * link
	var parentu := PackedInt32Array()
	parentu.resize(n)
	for i in n:
		parentu[i] = i
	for i in n:
		for j in range(i + 1, n):
			var dx := px[i] - px[j]
			var dy := py[i] - py[j]
			if dx * dx + dy * dy > link2:
				continue
			var a := i
			while parentu[a] != a:
				parentu[a] = parentu[parentu[a]]
				a = parentu[a]
			var bb := j
			while parentu[bb] != bb:
				parentu[bb] = parentu[parentu[bb]]
				bb = parentu[bb]
			if a != bb:
				parentu[a] = bb
	var roots: Dictionary = {}
	for i in n:
		var r := i
		while parentu[r] != r:
			parentu[r] = parentu[parentu[r]]
			r = parentu[r]
		if not roots.has(r):
			roots[r] = []
		(roots[r] as Array).append(i)

	if roots.size() < 2:
		return

	# Main cluster = largest; prefer one that still covers the bullet center.
	var best_root := -1
	var best_n := -1
	var center := b.global_position
	for r in roots.keys():
		var members: Array = roots[r]
		var score := members.size() * 10
		var c := Vector2.ZERO
		for idx in members:
			c.x += px[int(idx)]
			c.y += py[int(idx)]
		c /= float(members.size())
		if c.distance_squared_to(center) < (scale * 1.2) * (scale * 1.2):
			score += 100
		if score > best_n:
			best_n = score
			best_root = int(r)
	if best_root < 0:
		return

	var shed_idxs: Array = []
	for r in roots.keys():
		if int(r) == best_root:
			continue
		var members: Array = roots[r]
		if members.size() < MIN_SHED:
			continue
		# Only shed clusters that sit mostly behind the flight direction.
		var c := Vector2.ZERO
		for idx in members:
			c.x += px[int(idx)]
			c.y += py[int(idx)]
		c /= float(members.size())
		var along := (c - center).dot(st["dir"])
		if along > scale * 0.15:
			continue
		for idx in members:
			shed_idxs.append(int(idx))
		break # one cluster per frame

	if shed_idxs.is_empty():
		return

	shed_idxs.sort()
	var spx := PackedFloat32Array()
	var spy := PackedFloat32Array()
	var svx := PackedFloat32Array()
	var svy := PackedFloat32Array()
	spx.resize(shed_idxs.size())
	spy.resize(shed_idxs.size())
	svx.resize(shed_idxs.size())
	svy.resize(shed_idxs.size())
	for k in shed_idxs.size():
		var i: int = shed_idxs[k]
		spx[k] = px[i]
		spy[k] = py[i]
		svx[k] = vx[i]
		svy[k] = vy[i]

	_drops.append({
		"kind": "shed",
		"from": b.get_instance_id(),
		"px": spx,
		"py": spy,
		"vx": svx,
		"vy": svy,
		"color": b.color,
		"dir": st["dir"],
		"opacity": 1.0,
		"age": 0.0,
		"life": 0.70,
		"scale": scale,
	})
	st["shed_count"] = int(st.get("shed_count", 0)) + 1

	# Remove shed particles from the body (mass actually leaves).
	var keep_mask := PackedByteArray()
	keep_mask.resize(n)
	for i in n:
		keep_mask[i] = 1
	for i in shed_idxs:
		keep_mask[i] = 0
	var npx := PackedFloat32Array()
	var npy := PackedFloat32Array()
	var nvx := PackedFloat32Array()
	var nvy := PackedFloat32Array()
	for i in n:
		if keep_mask[i] == 0:
			continue
		npx.append(px[i])
		npy.append(py[i])
		nvx.append(vx[i])
		nvy.append(vy[i])
	st["px"] = npx
	st["py"] = npy
	st["vx"] = nvx
	st["vy"] = nvy


func _step_sheds(delta: float) -> void:
	if _drops.is_empty():
		return
	var dt := clampf(delta, 0.0, 0.05)
	var keep: Array = []
	for d in _drops:
		d["age"] = float(d["age"]) + dt
		var age := float(d["age"])
		var life: float = maxf(float(d.get("life", 0.6)), 0.001)
		if str(d.get("kind", "")) == "burst":
			_step_burst_drop(d, dt, age, life, keep)
			continue
		# Shed = the same particles, still fluid, slowly dying.
		var px: PackedFloat32Array = d["px"]
		var py: PackedFloat32Array = d["py"]
		var vx: PackedFloat32Array = d["vx"]
		var vy: PackedFloat32Array = d["vy"]
		var scale := float(d.get("scale", 15.0))
		var sub := dt / float(SUBSTEPS)
		for _s in SUBSTEPS:
			_sph_integrate(px, py, vx, vy, scale, sub, false)
		# Extra drag so the bead settles instead of flying forever.
		for i in px.size():
			vx[i] *= exp(-1.8 * dt)
			vy[i] *= exp(-1.8 * dt)
		d["px"] = px
		d["py"] = py
		d["vx"] = vx
		d["vy"] = vy
		var t := clampf(age / life, 0.0, 1.0)
		var shrink := clampf((t - 0.25) / 0.75, 0.0, 1.0)
		shrink = shrink * shrink
		d["opacity"] = clampf(1.0 - shrink * 1.05, 0.0, 1.0)
		if float(d["opacity"]) > 0.05 and t < 1.0 and px.size() >= 2:
			keep.append(d)
	_drops = keep


func _drop_center(d: Dictionary) -> Vector2:
	if str(d.get("kind", "")) == "shed":
		return _com(d["px"], d["py"])
	return d["pos"] as Vector2


func _drop_radius(d: Dictionary) -> float:
	if str(d.get("kind", "")) != "shed":
		return float(d["radius"])
	var px: PackedFloat32Array = d["px"]
	var py: PackedFloat32Array = d["py"]
	var c := _com(px, py)
	var max_r := 0.0
	for i in px.size():
		max_r = maxf(max_r, Vector2(px[i], py[i]).distance_to(c))
	var scale := float(d.get("scale", 15.0))
	var base := maxf(max_r * 1.05, scale * 0.22)
	var t := clampf(float(d["age"]) / maxf(float(d["life"]), 0.001), 0.0, 1.0)
	var shrink := clampf((t - 0.25) / 0.75, 0.0, 1.0)
	return base * (1.0 - shrink * shrink)


func _drop_skin(d: Dictionary) -> PackedFloat32Array:
	if str(d.get("kind", "")) == "shed":
		var c := _drop_center(d)
		var dir: Vector2 = d.get("dir", Vector2.RIGHT)
		var scale := float(d.get("scale", 15.0))
		return _skin_from_particles(d["px"], d["py"], c, dir, scale)
	return d["skin"] as PackedFloat32Array


func _circle_skin() -> PackedFloat32Array:
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	for i in SKIN:
		skin[i] = 1.0
	return skin


func _skin_from_particles(px: PackedFloat32Array, py: PackedFloat32Array, center: Vector2, dir: Vector2, scale: float) -> PackedFloat32Array:
	## Polar radii of the particle cloud in flight-aligned local space.
	## One metaball slot draws the whole cluster — not one slot per particle.
	var skin := _circle_skin()
	var n := px.size()
	if n < 1 or scale < 0.001:
		return skin
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()
	var perp := Vector2(-dir.y, dir.x)
	var samples: Array = []
	for i in n:
		var w := Vector2(px[i], py[i]) - center
		var along := w.dot(dir) / scale
		var across := w.dot(perp) / scale
		samples.append(Vector2(along, across))
	# For each skin angle, take the farthest particle projection (with soft padding).
	for s in SKIN:
		var ang := -PI + float(s) * TAU / float(SKIN)
		var ray := Vector2(cos(ang), sin(ang))
		var best := 0.55
		for p in samples:
			var radial := (p as Vector2).dot(ray)
			if radial > 0.0:
				best = maxf(best, radial + 0.28)
		skin[s] = clampf(best, 0.45, 2.8)
	return _smooth_skin(skin)


func _smooth_skin(skin: PackedFloat32Array) -> PackedFloat32Array:
	var n := skin.size()
	var out := PackedFloat32Array()
	out.resize(n)
	const SIGMA := 0.85
	var rad := 2
	var kernel := PackedFloat32Array()
	kernel.resize(rad * 2 + 1)
	var ksum := 0.0
	for j in range(-rad, rad + 1):
		var kv := exp(-0.5 * float(j * j) / (SIGMA * SIGMA))
		kernel[j + rad] = kv
		ksum += kv
	for j in kernel.size():
		kernel[j] /= ksum
	for i in n:
		var acc := 0.0
		for j in range(-rad, rad + 1):
			acc += kernel[j + rad] * skin[(i + j + n) % n]
		out[i] = acc
	return out


## Burst beads when a bullet stops being drawn.
const BODY_VISIBLE_OPACITY := 0.42
const BURST_MIN := 5
const BURST_MAX := 8


func _detect_bursts(bullets: Array[Bullet], live_ids: Dictionary) -> void:
	var ended: Array = []
	for id in _tracked.keys():
		if not live_ids.has(id):
			ended.append(id)
	for id in ended:
		var info: Dictionary = _tracked[id]
		_tracked.erase(id)
		if bool(info.get("burst", false)):
			continue
		var obj: Object = instance_from_id(int(id))
		if obj != null and is_instance_valid(obj) and obj is Bullet:
			var ob := obj as Bullet
			if not ob._spent and not ob.is_queued_for_deletion():
				continue
			info["pos"] = ob.global_position
		_spawn_burst(info, int(id))
	for b in bullets:
		var bid := b.get_instance_id()
		var dir := b.velocity
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		if b.is_landing() and b.liquid_opacity() < BODY_VISIBLE_OPACITY \
				and not bool(_tracked.get(bid, {}).get("burst", false)):
			_spawn_burst({"pos": b.global_position, "radius": b.radius, "color": b.color}, bid)
			_tracked[bid] = {"burst": true}
		if bool(_tracked.get(bid, {}).get("burst", false)):
			continue
		_tracked[bid] = {
			"pos": b.global_position,
			"radius": b.radius,
			"color": b.color,
			"dir": dir.normalized(),
		}


func _spawn_burst(info: Dictionary, seed_id: int) -> void:
	var rng := _rng_for(seed_id + 7919)
	var n := rng.randi_range(BURST_MIN, BURST_MAX)
	var center: Vector2 = info["pos"]
	var base_r: float = maxf(float(info["radius"]), 1.0)
	var col: Color = info["color"]
	var base_ang := rng.randf() * TAU
	var step := TAU / float(n)
	for i in n:
		var ang := base_ang + step * float(i) + rng.randf_range(-0.30, 0.30) * step
		var out := Vector2.from_angle(ang)
		var spd := rng.randf_range(170.0, 290.0)
		var drop_r := base_r * rng.randf_range(0.26, 0.46)
		var life := rng.randf_range(0.50, 0.72)
		var dskin := PackedFloat32Array()
		dskin.resize(SKIN)
		var wobble := rng.randf_range(0.95, 1.05)
		for k in SKIN:
			dskin[k] = wobble * rng.randf_range(0.97, 1.03)
		_drops.append({
			"kind": "burst",
			"owner": 0,
			"pos": center + out * base_r * rng.randf_range(0.15, 0.40),
			"vel": out * spd,
			"radius": drop_r,
			"r0": drop_r,
			"life": life,
			"age": 0.0,
			"color": col,
			"dir": out,
			"skin": dskin,
			"opacity": 1.0,
		})
	burst_events += 1


func _step_burst_drop(d: Dictionary, dt: float, age: float, life: float, keep: Array) -> void:
	d["vel"] = (d["vel"] as Vector2) * exp(-4.5 * dt)
	d["pos"] = (d["pos"] as Vector2) + (d["vel"] as Vector2) * dt
	var t := clampf(age / life, 0.0, 1.0)
	var shrink := clampf((t - 0.20) / 0.80, 0.0, 1.0)
	shrink = shrink * shrink * (3.0 - 2.0 * shrink)
	d["radius"] = float(d["r0"]) * (1.0 - shrink)
	d["opacity"] = clampf(1.0 - shrink * 1.10, 0.0, 1.0)
	if float(d["radius"]) > 0.35 and float(d["opacity"]) > 0.04 and t < 1.0:
		keep.append(d)


func _rng_for(id: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(id) * 1103515245 + 12345
	return rng
