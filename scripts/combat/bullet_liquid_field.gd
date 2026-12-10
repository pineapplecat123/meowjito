extends Node2D
class_name BulletLiquidField

## In-flight bullets drawn as a metaball density field.
## Physics: closed ring of 12 spring nodes. Forward nodes lead; neighbor
## springs carry the pull; the rear lags; underdamped stretch/retract.
## Render: Catmull-Rom skin through those nodes (light smooth only).
## Visual only — does not touch collision, damage, or motion.

const MAX_BULLETS := 32
const REF_SPEED := 560.0
const PAD := 140.0
const RING := 12
const SKIN := 16


var _rect: ColorRect
var _mat: ShaderMaterial
var _vis: Dictionary = {}


func _ready() -> void:
	z_index = 8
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


func _process(delta: float) -> void:
	_sync_field(delta)


func _sync_field(delta: float) -> void:
	var bullets: Array[Bullet] = []
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight():
				var bb := c as Bullet
				# Demo may pin a bullet on-screen while keeping spring drive speed in meta.
				if bb.has_meta("liquid_pin"):
					bb.global_position = bb.get_meta("liquid_pin")
				bullets.append(bb)
	if bullets.is_empty():
		_rect.visible = false
		_mat.set_shader_parameter("bullet_count", 0)
		_prune_vis([])
		return

	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for b in bullets:
		var r := maxf(b.radius * 7.0, 48.0)
		var gp := b.global_position
		min_p.x = minf(min_p.x, gp.x - r)
		min_p.y = minf(min_p.y, gp.y - r)
		max_p.x = maxf(max_p.x, gp.x + r)
		max_p.y = maxf(max_p.y, gp.y + r)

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

	var live_ids: Dictionary = {}
	var n := mini(bullets.size(), MAX_BULLETS)
	for i in n:
		var b := bullets[i]
		live_ids[b.get_instance_id()] = true
		var local := to_local(b.global_position) - local_min
		var speed := b.velocity.length()
		if b.has_meta("liquid_speed_override"):
			speed = float(b.get_meta("liquid_speed_override"))
		var dir := b.velocity
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		else:
			dir = dir.normalized()
		var vis := _visual_state(b, dir, speed, delta)
		dir = vis["dir"]
		var skin: PackedFloat32Array = vis["skin"]
		# .w = opacity (1 in flight; fades during the range-limit landing splat).
		pos_r[i] = Vector4(local.x, local.y, b.liquid_visual_radius(), b.liquid_opacity())
		dir_sq[i] = Vector4(dir.x, dir.y, 0.0, 0.0)
		cols[i] = b.color
		# 16 polar radii from the Catmull-Rom spring skin.
		skin_a[i] = Vector4(skin[0], skin[1], skin[2], skin[3])
		skin_b[i] = Vector4(skin[4], skin[5], skin[6], skin[7])
		skin_c[i] = Vector4(skin[8], skin[9], skin[10], skin[11])
		skin_d[i] = Vector4(skin[12], skin[13], skin[14], skin[15])

	for i in range(n, MAX_BULLETS):
		pos_r[i] = Vector4.ZERO
		dir_sq[i] = Vector4(1, 0, 0, 0)
		cols[i] = Color(0, 0, 0, 0)
		skin_a[i] = Vector4(1, 1, 1, 1)
		skin_b[i] = Vector4(1, 1, 1, 1)
		skin_c[i] = Vector4(1, 1, 1, 1)
		skin_d[i] = Vector4(1, 1, 1, 1)

	_mat.set_shader_parameter("rect_size", size)
	_mat.set_shader_parameter("bullet_count", n)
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


func _rest_angle(i: int) -> float:
	# Node 0 = tail (-PI), node 6 = nose (0).
	return -PI + float(i) * TAU / float(RING)


func _step_springs(st: Dictionary, speed: float, delta: float) -> void:
	## Closed chain of spring segments.
	## Only the flight-direction nodes get a forward drive (shoulders + tip).
	## Neighbor springs carry that pull backward, so the rear lags.
	## Front bending/shape stay strong so the nose stays blunt and round.
	## Low damping lets the ring stretch, retract, and stretch again.
	var dt_frame := clampf(delta, 0.0, 0.05)
	var steps := 2
	var dt := dt_frame / float(steps)

	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var vx: PackedFloat32Array = st["vx"]
	var vy: PackedFloat32Array = st["vy"]
	var rng: RandomNumberGenerator = st["rng"]

	var speed_frac := clampf(speed / REF_SPEED, 0.0, 1.8)
	var rest_chord := 2.0 * sin(PI / float(RING))

	const K_EDGE := 52.0
	const K_SHAPE := 7.0
	const K_LAT := 55.0
	const K_ANG := 12.0
	const DAMP := 0.26
	const DRIVE := 20.0
	const K_BEND := 38.0

	for _s in steps:
		var cx := 0.0
		var cy := 0.0
		for i in RING:
			cx += px[i]
			cy += py[i]
		cx /= float(RING)
		cy /= float(RING)

		var fx := PackedFloat32Array()
		var fy := PackedFloat32Array()
		fx.resize(RING)
		fy.resize(RING)

		for i in RING:
			var ang := _rest_angle(i)
			var rest := Vector2(cos(ang), sin(ang))
			var p := Vector2(px[i], py[i])
			var f := Vector2.ZERO
			var fw := maxf(cos(ang), 0.0)
			var rw := maxf(-cos(ang), 0.0)

			# Neighbor springs: the closed chain.
			for step_i in range(2):
				var step: int = -1 if step_i == 0 else 1
				var j: int = (i + step + RING) % RING
				var q := Vector2(px[j], py[j])
				var d := p - q
				var dist := d.length()
				if dist > 0.0001:
					f += -K_EDGE * (dist - rest_chord) * (d / dist)

			# Bending: stronger on the front so the nose stays round / blunt.
			var ip: int = (i + RING - 1) % RING
			var inn: int = (i + 1) % RING
			var mid := 0.5 * (Vector2(px[ip], py[ip]) + Vector2(px[inn], py[inn]))
			var rest_mid := 0.5 * (Vector2(cos(_rest_angle(ip)), sin(_rest_angle(ip))) + Vector2(cos(_rest_angle(inn)), sin(_rest_angle(inn))))
			var kb := K_BEND * (1.0 + 0.5 * fw)
			f += kb * ((mid - p) - (rest_mid - rest))

			# Soft shape memory: firmer on the nose; rear still softer so it can lag.
			var ks := K_SHAPE * (1.0 + 1.4 * fw) * (1.0 - 0.45 * rw)
			f.x += ks * (rest.x - p.x)
			f.y += (ks + K_LAT) * (rest.y - p.y)

			# Keep nodes ordered around the ring (no bunching / crossing).
			var cur_ang := atan2(p.y - cy, p.x - cx)
			var ang_err := wrapf(cur_ang - ang, -PI, PI)
			var tang := Vector2(-sin(cur_ang), cos(cur_ang))
			f += -K_ANG * ang_err * tang

			# Flight drive on the forward arc (broad so shoulders lead with the tip).
			var fw_drive := pow(fw, 0.85)
			f.x += DRIVE * speed_frac * fw_drive

			f += -DAMP * Vector2(vx[i], vy[i])
			fx[i] = f.x
			fy[i] = f.y

		for i in RING:
			vx[i] += fx[i] * dt
			vy[i] += fy[i] * dt
			px[i] += vx[i] * dt
			py[i] += vy[i] * dt

		# Recenter so the liquid stays on the bullet. Relative lead/lag remains.
		cx = 0.0
		cy = 0.0
		var cvx := 0.0
		var cvy := 0.0
		for i in RING:
			cx += px[i]
			cy += py[i]
			cvx += vx[i]
			cvy += vy[i]
		cx /= float(RING)
		cy /= float(RING)
		cvx /= float(RING)
		cvy /= float(RING)
		for i in RING:
			px[i] -= cx
			py[i] -= cy
			vx[i] -= cvx
			vy[i] -= cvy

		# Keep ends curved: do NOT pin tip/shoulders to the same x (that makes a
		# flat vertical face). A circle needs tip ahead of ±30° shoulders by ~0.13.
		# Only shave extreme needle tips; leave normal round noses alone.
		var tip := 6
		var s1 := 5
		var s2 := 7
		var shoulder := 0.5 * (px[s1] + px[s2])
		var tip_lead := px[tip] - shoulder
		# Natural circle lead ≈ 0.134; allow up to ~0.32 before easing back.
		if tip_lead > 0.32:
			px[tip] = lerpf(px[tip], shoulder + 0.28, 0.35)

	# Living wobble kicks — stronger when slow, travels along the chain.
	var wait := float(st["kick_wait"]) - dt_frame
	if wait <= 0.0:
		var lively := lerpf(1.0, 0.22, clampf(speed_frac / 1.2, 0.0, 1.0))
		var amp := rng.randf_range(0.85, 1.70) * lively
		var idx := rng.randi_range(0, RING - 1)
		var ang := _rest_angle(idx)
		var radial := Vector2(px[idx], py[idx])
		if radial.length_squared() < 0.0001:
			radial = Vector2(cos(ang), sin(ang))
		else:
			radial = radial.normalized()
		var tang2 := Vector2(-radial.y, radial.x)
		var kick_dir := (radial * rng.randf_range(-0.35, 1.0) + tang2 * rng.randf_range(-1.0, 1.0))
		if kick_dir.length_squared() < 0.0001:
			kick_dir = radial
		else:
			kick_dir = kick_dir.normalized()
		vx[idx] += kick_dir.x * amp
		vy[idx] += kick_dir.y * amp
		var n0: int = (idx + RING - 1) % RING
		var n1: int = (idx + 1) % RING
		vx[n0] += kick_dir.x * amp * 0.30
		vy[n0] += kick_dir.y * amp * 0.30
		vx[n1] += kick_dir.x * amp * 0.30
		vy[n1] += kick_dir.y * amp * 0.30
		wait = rng.randf_range(0.22, 0.48)
	st["kick_wait"] = wait

	st["px"] = px
	st["py"] = py
	st["vx"] = vx
	st["vy"] = vy
	st["skin"] = _spline_skin(px, py)


func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, tt: float) -> Vector2:
	var t2 := tt * tt
	var t3 := t2 * tt
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * tt + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _spline_skin(px: PackedFloat32Array, py: PackedFloat32Array) -> PackedFloat32Array:
	## Smooth closed skin: Catmull-Rom through the spring chain, then polar
	## radii at uniform angles. Springs stay the physics; light smooth only.
	var cx := 0.0
	var cy := 0.0
	for i in RING:
		cx += px[i]
		cy += py[i]
	cx /= float(RING)
	cy /= float(RING)

	var nodes: Array[Vector2] = []
	for i in RING:
		nodes.append(Vector2(px[i] - cx, py[i] - cy))

	var samples: Array[Vector2] = []
	const PER := 8
	for i in RING:
		var p0: Vector2 = nodes[(i + RING - 1) % RING]
		var p1: Vector2 = nodes[i]
		var p2: Vector2 = nodes[(i + 1) % RING]
		var p3: Vector2 = nodes[(i + 2) % RING]
		for k in PER:
			samples.append(_catmull(p0, p1, p2, p3, float(k) / float(PER)))

	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	var ns := samples.size()
	for s in SKIN:
		var ang := -PI + float(s) * TAU / float(SKIN)
		var ray := Vector2(cos(ang), sin(ang))
		var best := 0.35
		for i in ns:
			var a: Vector2 = samples[i]
			var b: Vector2 = samples[(i + 1) % ns]
			var ab := b - a
			var det := ab.x * (-ray.y) - (-ray.x) * ab.y
			if absf(det) < 0.00001:
				continue
			var uu := ((-a.x) * (-ray.y) - (-ray.x) * (-a.y)) / det
			var tt := (ab.x * (-a.y) - (-a.x) * ab.y) / det
			if uu >= -0.001 and uu <= 1.001 and tt > 0.0:
				best = maxf(best, tt)
		skin[s] = clampf(best, 0.40, 3.0)
	return _smooth_skin(_blunt_nose_skin(skin))



func _blunt_nose_skin(skin: PackedFloat32Array) -> PackedFloat32Array:
	## Only trim a needle tip. A round nose has tip ≈ shoulder polar radius;
	## clamping too early flattens the front into a chord.
	var n := skin.size()
	var nose := n / 2
	var out := skin.duplicate()
	var tip := out[nose]
	var sh := 0.5 * (out[(nose - 2 + n) % n] + out[(nose + 2) % n])
	if tip > sh * 1.28:
		out[nose] = lerpf(tip, sh * 1.18, 0.4)
	return out


func _smooth_skin(skin: PackedFloat32Array) -> PackedFloat32Array:
	## Light circular gaussian: kill bead scallops without erasing spring motion.
	var n := skin.size()
	var out := PackedFloat32Array()
	out.resize(n)
	const SIGMA := 0.55
	var rad := 3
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


func _visual_state(b: Bullet, target_dir: Vector2, speed: float, delta: float) -> Dictionary:
	var id := b.get_instance_id()
	if not _vis.has(id):
		var px := PackedFloat32Array()
		var py := PackedFloat32Array()
		var vx := PackedFloat32Array()
		var vy := PackedFloat32Array()
		px.resize(RING)
		py.resize(RING)
		vx.resize(RING)
		vy.resize(RING)
		for i in RING:
			var ang := _rest_angle(i)
			px[i] = cos(ang)
			py[i] = sin(ang)
		var skin := PackedFloat32Array()
		skin.resize(SKIN)
		for i in SKIN:
			skin[i] = 1.0
		_vis[id] = {
			"dir": target_dir,
			"px": px,
			"py": py,
			"vx": vx,
			"vy": vy,
			"skin": skin,
			"kick_wait": 0.12,
			"rng": _rng_for(id),
		}
	var st: Dictionary = _vis[id]
	var follow := 1.0 - exp(-10.0 * maxf(delta, 0.0))
	var lagged_dir: Vector2 = st["dir"]
	lagged_dir = lagged_dir.lerp(target_dir, follow)
	if lagged_dir.length_squared() < 0.0001:
		lagged_dir = target_dir
	else:
		lagged_dir = lagged_dir.normalized()
	st["dir"] = lagged_dir
	_step_springs(st, speed, delta)
	_vis[id] = st
	return st


func _rng_for(id: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(id) * 1103515245 + 12345
	return rng
