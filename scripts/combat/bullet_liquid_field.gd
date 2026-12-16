extends Node2D
class_name BulletLiquidField

## In-flight bullets drawn as a metaball density field.
## Physics: closed ring of 12 spring nodes. Rest shape is a soft circle.
## Movement direction and speed tug the surface: forward nodes lead, the
## rear lags, underdamped stretch/retract with irregular asymmetric kicks
## and a slow left/right sway. Faster flight deforms more; slowing lets
## the ball settle back toward round. No baked teardrop rest shape.
## Rear of the soft ball also sheds small code-driven liquid blobs into
## the same density field; they lag behind, shrink, and vanish. Visual only.
## When a bullet stops being drawn (hit and removed, landing splat over,
## drill over), the body bursts into several small burst beads in the same
## density field; they scatter outward, slow down, shrink and fade.
## Outline refraction (screen bend + bright rim) lives in the metaball shader.

const MAX_BULLETS := 32
const REF_SPEED := 560.0
const PAD := 140.0
const RING := 12
const SKIN := 16

## Flight lead/lag scale (also used as documentation of the soft-drag feel).
## Actual per-step drive lives inside _step_springs.


var _rect: ColorRect
var _mat: ShaderMaterial
var _vis: Dictionary = {}
## Shed droplets: {pos, vel, radius, life, age, color, dir, skin, opacity}
var _drops: Array = []
## Bullet ids that were drawn last field update and may burst when gone.
var _tracked: Dictionary = {}
## Debug / test counter: bursts spawned since the field was created.
var burst_events: int = 0


func _ready() -> void:
	z_index = 8
	# Compatibility: copy the backbuffer before the liquid ColorRect samples it
	# for outline refraction (hint_screen_texture).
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

	# Step springs / emit for every live bullet first (even if we later clip slots).
	var live_ids: Dictionary = {}
	var bullet_vis: Array = []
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
		var vis := _visual_state(b, dir, speed, delta)
		dir = vis["dir"]
		bullet_vis.append({"b": b, "dir": dir, "speed": speed, "skin": vis["skin"], "st": vis})
		if not b.is_landing():
			_maybe_squeeze(b, dir, speed, vis, delta)

	_step_drops(delta)
	_detect_bursts(bullets, live_ids)

	if bullets.is_empty() and _drops.is_empty():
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
		var gp2: Vector2 = d["pos"]
		var r2: float = maxf(float(d["radius"]) * 7.0, 24.0)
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

	# Real bullets take slots first; shed drops fill whatever remains.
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

	# Prefer larger (more visible) drops when slots are tight; skip tiniest first.
	var drop_order: Array = []
	for i in _drops.size():
		drop_order.append(i)
	drop_order.sort_custom(func(a: int, b: int) -> bool:
		return float(_drops[a]["radius"]) > float(_drops[b]["radius"])
	)
	for di in drop_order:
		if slot >= MAX_BULLETS:
			break
		var d: Dictionary = _drops[di]
		var local_d := to_local(d["pos"] as Vector2) - local_min
		var dskin: PackedFloat32Array = d["skin"]
		pos_r[slot] = Vector4(local_d.x, local_d.y, float(d["radius"]), float(d["opacity"]))
		var dd: Vector2 = d["dir"]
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


func _rest_angle(i: int) -> float:
	# Node 0 = tail (-PI), node 6 = nose (0).
	return -PI + float(i) * TAU / float(RING)


func _rest_point(i: int, _speed_frac: float) -> Vector2:
	## Soft-ball rest target: always the unit circle. Speed must not bake a
	## teardrop into the rest shape — flight deformation comes only from
	## spring drive (front pulled by motion, rear lags).
	var ang := _rest_angle(i)
	return Vector2(cos(ang), sin(ang))


func _settle_springs(st: Dictionary, speed_frac: float) -> void:
	## Start a new bullet on the circular rest. Flight drive then tugs it into
	## a soft dragged ball — no baked teardrop at the muzzle.
	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var vx: PackedFloat32Array = st["vx"]
	var vy: PackedFloat32Array = st["vy"]
	for i in RING:
		var r := _rest_point(i, speed_frac)
		px[i] = r.x
		py[i] = r.y
		vx[i] = 0.0
		vy[i] = 0.0
	_recenter(px, py, vx, vy)
	st["px"] = px
	st["py"] = py
	st["vx"] = vx
	st["vy"] = vy
	st["skin"] = _spline_skin(px, py)


func _recenter(px: PackedFloat32Array, py: PackedFloat32Array, vx: PackedFloat32Array, vy: PackedFloat32Array) -> void:
	var cx := 0.0
	var cy := 0.0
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


func _step_springs(st: Dictionary, speed: float, delta: float) -> void:
	## Closed chain of spring segments.
	## Rest state is always the unit circle:
	## - neighbor springs use circular rest chords,
	## - bending keeps circular curvature,
	## - shape memory pulls nodes back toward the circle.
	## Motion direction/speed add lead/lag drive so the soft surface is
	## tugged into an elongated blob; slowing relaxes it back to round.
	## Underdamped damping + irregular kicks + sway keep it soft and wobbly.
	var dt_frame := clampf(delta, 0.0, 0.05)
	var steps := 4
	var dt := dt_frame / float(steps)

	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var vx: PackedFloat32Array = st["vx"]
	var vy: PackedFloat32Array = st["vy"]
	var rng: RandomNumberGenerator = st["rng"]

	var speed_frac := clampf(speed / REF_SPEED, 0.0, 1.8)

	const K_EDGE := 52.0
	const K_BEND := 30.0
	# Shape memory toward the circle. Soft ball stays a mild oval under drag
	# (about 1.2–1.4× longer than wide at cruise), not a long sausage.
	const K_SHAPE := 30.0
	const DAMP := 5.6
	# Soft-ball drag: front pulled by motion, rear lags.
	const DRIVE := 4.0
	const DRIVE_TAIL := 3.0
	# Mild lateral squash at speed.
	const SQUASH := 2.0
	# Slow side-to-side sway of the mid-body (left/right out of phase).
	const SWAY_AMP := 5.5
	const SWAY_HZ := 1.55

	for _s in steps:
		var fx := PackedFloat32Array()
		var fy := PackedFloat32Array()
		fx.resize(RING)
		fy.resize(RING)

		for i in RING:
			var ang := _rest_angle(i)
			var rest := _rest_point(i, speed_frac)
			var p := Vector2(px[i], py[i])
			var f := Vector2.ZERO
			var fw := maxf(cos(ang), 0.0)
			var rw := maxf(-cos(ang), 0.0)

			# Neighbor springs: rest length = chord of the unit circle.
			for step_i in range(2):
				var step: int = -1 if step_i == 0 else 1
				var j: int = (i + step + RING) % RING
				var q := Vector2(px[j], py[j])
				var rest_len := rest.distance_to(_rest_point(j, speed_frac))
				var d := p - q
				var dist := d.length()
				if dist > 0.0001:
					f += -K_EDGE * (dist - rest_len) * (d / dist)

			# Bending: keep circular rest curvature.
			var ip: int = (i + RING - 1) % RING
			var inn: int = (i + 1) % RING
			var mid := 0.5 * (Vector2(px[ip], py[ip]) + Vector2(px[inn], py[inn]))
			var rest_mid := 0.5 * (_rest_point(ip, speed_frac) + _rest_point(inn, speed_frac))
			var kb := K_BEND
			f += kb * ((mid - p) - (rest_mid - rest))

			# Shape memory toward the circle (stronger when slow → settle round).
			var k_shape := K_SHAPE * lerpf(1.10, 0.78, clampf(speed_frac / 1.25, 0.0, 1.0))
			f += k_shape * (rest - p)

			# Soft-ball flight drag: leading face pulled by motion, rear lags.
			f.x += DRIVE * speed_frac * fw
			f.x -= DRIVE_TAIL * speed_frac * rw
			# Slight sideways squash at speed (soft ball, not a hard ellipse bake).
			f.y -= SQUASH * speed_frac * sin(ang) * absf(sin(ang))

			# Asymmetric sway over the whole soft ball (rear included).
			var sway_t := float(st.get("sway_t", 0.0))
			var side := sin(ang) # +1 left / -1 right in local frame
			var mid_w := (0.45 + 0.55 * absf(side)) * (0.55 + 0.45 * (1.0 - rw))
			var sway := sin(sway_t * TAU * SWAY_HZ + 0.55 * signf(side)) * SWAY_AMP
			# Lateral in local coords (y); a touch of radial so it isn't a rigid lean.
			f.y += sway * mid_w * speed_frac
			var rad_u := Vector2(cos(ang), sin(ang))
			f += rad_u * sway * 0.18 * mid_w * absf(side)

			f += -DAMP * Vector2(vx[i], vy[i])
			fx[i] = f.x
			fy[i] = f.y

		for i in RING:
			vx[i] += fx[i] * dt
			vy[i] += fy[i] * dt
			px[i] += vx[i] * dt
			py[i] += vy[i] * dt

		# Recenter so the liquid stays on the bullet. Relative lead/lag remains.
		_recenter(px, py, vx, vy)

	# Living wobble kicks: irregular surface-tension motion all around the
	# soft ball, with left/right out-of-phase pairs so it is not mirror-stamped.
	st["sway_t"] = float(st.get("sway_t", 0.0)) + dt_frame
	var wait := float(st["kick_wait"]) - dt_frame
	if wait <= 0.0:
		# Keep some flight attenuation, but leave enough energy to read on camera.
		var lively := lerpf(1.0, 0.72, clampf(speed_frac / 1.2, 0.0, 1.0))
		var amp := rng.randf_range(0.70, 1.35) * lively
		var idx := rng.randi_range(0, RING - 1)
		var radial := Vector2(px[idx], py[idx])
		if radial.length_squared() < 0.0001:
			radial = Vector2(cos(_rest_angle(idx)), sin(_rest_angle(idx)))
		else:
			radial = radial.normalized()
		var tang2 := Vector2(-radial.y, radial.x)
		var kick_dir := radial * rng.randf_range(-0.55, 1.0) + tang2 * rng.randf_range(-1.2, 1.2)
		if kick_dir.length_squared() < 0.0001:
			kick_dir = radial
		else:
			kick_dir = kick_dir.normalized()
		vx[idx] += kick_dir.x * amp
		vy[idx] += kick_dir.y * amp
		var n0: int = (idx + RING - 1) % RING
		var n1: int = (idx + 1) % RING
		vx[n0] += kick_dir.x * amp * 0.38
		vy[n0] += kick_dir.y * amp * 0.38
		vx[n1] += kick_dir.x * amp * 0.38
		vy[n1] += kick_dir.y * amp * 0.38
		# Opposite-side counter-kick (out of phase) breaks left/right mirror.
		if rng.randf() < 0.7:
			var opp: int = (idx + RING / 2) % RING
			var opp_amp := amp * rng.randf_range(0.45, 0.85)
			var opp_dir := Vector2(-kick_dir.x, -kick_dir.y) * 0.55 + tang2 * rng.randf_range(-0.8, 0.8)
			if opp_dir.length_squared() > 0.0001:
				opp_dir = opp_dir.normalized()
			vx[opp] += opp_dir.x * opp_amp
			vy[opp] += opp_dir.y * opp_amp
		wait = rng.randf_range(0.07, 0.20)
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
	# Soft ball: do not re-pinch a pointed tip after smoothing.
	return _smooth_skin(_blunt_nose_skin(skin))



func _sharpen_tail_skin(skin: PackedFloat32Array) -> PackedFloat32Array:
	## Unused for soft-ball silhouette (kept so older call sites / tools do
	## not break). Soft ball must not force a pointed tip after smoothing.
	return skin.duplicate()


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
		var created := {
			"dir": target_dir,
			"px": px,
			"py": py,
			"vx": vx,
			"vy": vy,
			"skin": skin,
			"kick_wait": 0.08,
			"drip_wait": 0.04,
			"sway_t": 0.0,
			"rng": _rng_for(id),
		}
		if not b.is_landing():
			_settle_springs(created, clampf(speed / REF_SPEED, 0.0, 1.8))
		_vis[id] = created
	var st: Dictionary = _vis[id]
	var follow := 1.0 - exp(-10.0 * maxf(delta, 0.0))
	var lagged_dir: Vector2 = st["dir"]
	lagged_dir = lagged_dir.lerp(target_dir, follow)
	if lagged_dir.length_squared() < 0.0001:
		lagged_dir = target_dir
	else:
		lagged_dir = lagged_dir.normalized()
	st["dir"] = lagged_dir
	# Landing splat: let springs relax toward the circle (no flight drive).
	var drive_speed := 0.0 if b.is_landing() else speed
	_step_springs(st, drive_speed, delta)
	_vis[id] = st
	return st


## Visible outline of one metaball = VISIBLE_K * radius * skin (kernel
## (1-q2)^3 at threshold 0.42, influence_mul 2.35).
const VISIBLE_K := 1.1776
const MAX_DROPS_PER_BULLET := 2


func _tail_tip_world(b: Bullet, dir: Vector2, skin: PackedFloat32Array) -> Vector2:
	## Rear surface of the soft ball along -flight direction (skin sample 0).
	var tail_skin := float(skin[0]) if skin.size() > 0 else 1.0
	return b.global_position - dir * (VISIBLE_K * b.liquid_visual_radius() * tail_skin)


func _maybe_squeeze(b: Bullet, dir: Vector2, speed: float, st: Dictionary, delta: float) -> void:
	## Squeeze a small liquid blob out of the rear of the soft ball into the
	## same metaball field (rear = opposite flight direction; not a pointed
	## tip). Born centered on the rear surface at a tiny radius, merged as a
	## small bulge, then swells, slips backward with a thin neck, and shrinks.
	var speed_frac := clampf(speed / REF_SPEED, 0.0, 1.8)
	if speed_frac < 0.18:
		return
	var wait := float(st.get("drip_wait", 0.10)) - delta
	if wait > 0.0:
		st["drip_wait"] = wait
		return
	var bid := b.get_instance_id()
	var mine := 0
	for d in _drops:
		if int(d.get("owner", 0)) == bid:
			mine += 1
	if mine >= MAX_DROPS_PER_BULLET:
		st["drip_wait"] = 0.04
		return
	var rng: RandomNumberGenerator = st["rng"]
	# Irregular spacing / size / sideways offset — more organic than a metronome.
	var gap := rng.randf_range(0.14, 0.42) / (0.7 + 0.3 * speed_frac)
	st["drip_wait"] = gap

	var skin: PackedFloat32Array = st["skin"]
	var tip := _tail_tip_world(b, dir, skin)
	var perp := Vector2(-dir.y, dir.x)
	var side_amt := rng.randf_range(-0.22, 0.22) * b.radius
	var drop_r := b.radius * rng.randf_range(0.24, 0.48)
	# Grow-out: born as a tiny bulge, swells to drop_r over grow_t.
	var grow_t := rng.randf_range(0.30, 0.40)
	var r_start := maxf(b.radius * 0.03, 0.40)
	# Life counts from birth; keep the post-pinch shrink window similar to before.
	var life := grow_t + SQUEEZE_HOLD + rng.randf_range(0.45, 0.85)
	var dskin := PackedFloat32Array()
	dskin.resize(SKIN)
	var wobble := rng.randf_range(0.95, 1.05)
	for i in SKIN:
		dskin[i] = wobble * rng.randf_range(0.97, 1.03)

	_drops.append({
		"owner": bid,
		"lag": 0.0,
		"slip": rng.randf_range(0.85, 1.15),
		"side": side_amt,
		"pos": tip + perp * side_amt,
		"vel": b.velocity,
		"radius": r_start,
		"r0": drop_r,
		"r_start": r_start,
		"grow_t": grow_t,
		"life": life,
		"age": 0.0,
		"color": b.color,
		"dir": dir,
		"skin": dskin,
		"opacity": 1.0,
	})


## Burst beads when a bullet stops being drawn.
## Shader discards a lone blob whose center density (opacity) is under threshold 0.42.
const BODY_VISIBLE_OPACITY := 0.42
const BURST_MIN := 5
const BURST_MAX := 8


func burst_drop_count() -> int:
	var n := 0
	for d in _drops:
		if str(d.get("kind", "")) == "burst":
			n += 1
	return n


func _detect_bursts(bullets: Array[Bullet], live_ids: Dictionary) -> void:
	## A tracked bullet that is no longer drawn has ended: hit and removed,
	## landing splat finished, drill finished, or freed. Burst there.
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
				# Alive but left the field's parent (reparented). Not an end.
				continue
			# Still valid this frame: use its exact end position.
			info["pos"] = ob.global_position
		_spawn_burst(info, int(id))
	for b in bullets:
		var bid := b.get_instance_id()
		var dir := b.velocity
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		# Landing splat fades the puddle under the shader threshold before the
		# bullet node is freed. Burst at that visual end, once.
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
	## Several small beads of the same liquid, spread all around the end
	## point with a little randomness in angle, speed and size.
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
	## Burst bead: flies outward, drag slows it, then it shrinks and fades.
	d["vel"] = (d["vel"] as Vector2) * exp(-4.5 * dt)
	d["pos"] = (d["pos"] as Vector2) + (d["vel"] as Vector2) * dt
	var t := clampf(age / life, 0.0, 1.0)
	# Hold size briefly so the scatter reads, then shrink away slowly.
	var shrink := clampf((t - 0.20) / 0.80, 0.0, 1.0)
	shrink = shrink * shrink * (3.0 - 2.0 * shrink)
	d["radius"] = float(d["r0"]) * (1.0 - shrink)
	d["opacity"] = clampf(1.0 - shrink * 1.10, 0.0, 1.0)
	if float(d["radius"]) > 0.35 and float(d["opacity"]) > 0.04 and t < 1.0:
		keep.append(d)


const SQUEEZE_HOLD := 0.06
const SQUEEZE_PULL := 0.26


func _smooth01(x: float) -> float:
	var u := clampf(x, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _squeeze_grow(d: Dictionary, age: float) -> float:
	## Radius while swelling out of the tail: tiny -> full over grow_t.
	var grow_t := float(d.get("grow_t", 0.0))
	if grow_t <= 0.0 or age >= grow_t:
		return float(d["r0"])
	var r_start := float(d.get("r_start", d["r0"]))
	return lerpf(r_start, float(d["r0"]), _smooth01(age / grow_t))


func _drop_slip_speed(age: float, grow_t: float = 0.0) -> float:
	## Backward slip relative to the tail tip (px/s). While the blob swells out
	## of the tip it only creeps backward a little (stays merged), holds briefly
	## at full size, then accelerates so the neck stretches and snaps.
	if grow_t <= 0.0:
		var u0 := clampf((age - 0.06) / 0.30, 0.0, 1.0)
		u0 = u0 * u0 * (3.0 - 2.0 * u0)
		return 6.0 + 300.0 * u0
	if age < grow_t:
		return 1.5 / grow_t
	var u := _smooth01((age - grow_t - SQUEEZE_HOLD) / SQUEEZE_PULL)
	return 15.0 * u + 330.0 * u


func _step_drops(delta: float) -> void:
	if _drops.is_empty():
		return
	var dt := clampf(delta, 0.0, 0.05)
	var keep: Array = []
	for d in _drops:
		d["age"] = float(d["age"]) + dt
		var age := float(d["age"])
		var life: float = maxf(float(d["life"]), 0.001)
		if str(d.get("kind", "")) == "burst":
			_step_burst_drop(d, dt, age, life, keep)
			continue
		var owner: Object = instance_from_id(int(d.get("owner", 0)))
		var attached := owner != null and is_instance_valid(owner) and owner is Bullet \
			and (owner as Bullet).is_in_flight() and not (owner as Bullet).is_landing()
		if attached:
			var ob := owner as Bullet
			var odir: Vector2 = d["dir"]
			if ob.velocity.length_squared() > 0.0001:
				odir = ob.velocity.normalized()
			d["dir"] = odir
			var tip := ob.global_position - odir * (VISIBLE_K * ob.liquid_visual_radius())
			var oid := ob.get_instance_id()
			if _vis.has(oid):
				tip = _tail_tip_world(ob, odir, _vis[oid]["skin"])
			# Slip backward relative to the tip: slow at first (still merged),
			# then faster, so a neck stretches and snaps.
			var slip_speed := _drop_slip_speed(age, float(d.get("grow_t", 0.0))) * float(d["slip"])
			d["lag"] = float(d["lag"]) + slip_speed * dt
			var perp := Vector2(-odir.y, odir.x)
			d["pos"] = tip - odir * float(d["lag"]) + perp * float(d["side"])
			d["vel"] = ob.velocity
		else:
			if int(d.get("owner", 0)) != 0:
				# Released from its bullet (landed / gone): the blob is left
				# behind in place instead of flying on with the old velocity.
				d["vel"] = Vector2.ZERO
			d["owner"] = 0
			d["vel"] = (d["vel"] as Vector2) * exp(-2.5 * dt)
			d["pos"] = (d["pos"] as Vector2) + (d["vel"] as Vector2) * dt
		# Shrink only after it has been pulled free (late part of life).
		# For grown-out tail drops the clock for shrinking starts after the
		# swell + hold, so growth itself is never cut short.
		var grow_t := float(d.get("grow_t", 0.0))
		var t_off := (grow_t + SQUEEZE_HOLD) if grow_t > 0.0 else 0.0
		var t := clampf((age - t_off) / maxf(life - t_off, 0.001), 0.0, 1.0)
		var shrink := clampf((t - 0.40) / 0.60, 0.0, 1.0)
		shrink = shrink * shrink
		var grown := _squeeze_grow(d, age) if grow_t > 0.0 else float(d["r0"])
		d["radius"] = grown * (1.0 - shrink)
		d["opacity"] = clampf(1.0 - shrink * 1.05, 0.0, 1.0)
		if float(d["radius"]) > 0.35 and float(d["opacity"]) > 0.04 and t < 1.0:
			keep.append(d)
	_drops = keep


func _rng_for(id: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(id) * 1103515245 + 12345
	return rng
