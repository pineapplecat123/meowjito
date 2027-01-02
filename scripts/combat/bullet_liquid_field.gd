extends Node2D
class_name BulletLiquidField

## In-flight bullets drawn as a soft-body slime liquid field.
## Physics: closed PBD/Verlet ring per bullet (SlimeBlobSim) — soft wobble,
## wall squash, and multi-bullet collision fusion into a larger mass.
## Rendering: polar skin sampled from the Catmull-Rom ring → watery metaball
## shader (translucency, refraction, fresnel rim, specular).

const MAX_BULLETS := 32
const REF_SPEED := 560.0
const PAD := 160.0
const SKIN := 16
## Kept for older tests / tooling that still mention particle counts.
const PCOUNT := 24
const MIN_SHED := 2
const MAX_SHEDS_PER_BULLET := 0
const BODY_VISIBLE_OPACITY := 0.42
const BURST_MIN := 5
const BURST_MAX := 8

## Soft-body tuning (mirrors approved v7 slime feel, flight-scaled).
@export var edge_compliance := 0.94
@export var bend_compliance := 0.985
@export var pressure_k := 0.020
@export var rest_plasticity := 0.0
@export var global_damp := 0.970
@export var substeps := 8
@export var constraint_iters := 2
@export var collide_radius := 0.8
@export var wall_bounce := 0.14
@export var wall_friction := 0.45
@export var merge_mul := 0.90
@export var contact_mul := 1.10
@export var soft_push := 0.12
@export var fuse_pull := 0.34
@export var merge_after_frames := 8
@export var max_points_per_blob := 40
@export var ring_points := 24

## Inertia (d'Alembert) — liquid lags behind the bullet's acceleration.
@export var inertia_scale := 0.22 ## fraction of frame Δv fed to ring as relative kick
@export var inertia_stop_boost := 3.5 ## extra inertia on sudden deceleration / impact
@export var launch_k := 0.07 ## muzzle launch rearward kick (fraction of launch speed)
@export var launch_window := 0.10 ## seconds after spawn during which launch kick is spread
@export var inertia_max_kick := 9.0
@export var stop_tension := 0.8 ## surface-tension multiplier while stopped against a wall
@export var stop_damp := 0.90 ## Verlet damping while stopped (impact splat settles) ## px per frame cap on any inertial kick
## Aerodynamic drag deformation (sustained, proportional to speed^2).
@export var drag_nose := 900.0 ## light rounding cushion on windward nose (never crush it flat)
@export var drag_flank := 2200.0 ## px/s^2 rearward sweep on flanks at REF_SPEED
@export var drag_taper := 2400.0 ## px/s^2 inward pinch on rear-half flanks (streamline taper)
@export var drag_tail := 2500.0 ## px/s^2 rearward pull on leeward tail at REF_SPEED
@export var drag_tip := 0 ## px/s^2 inward pull on rear-tail vertices toward the centreline, proportional to lateral offset
@export var drag_apex := 12000
@export var tail_tip_pull := 0.0 ## TEST px backward shift of tail apex per unit s1
@export var drag_flutter := 0.0 ## px/s^2 traveling-wave flutter amplitude at REF_SPEED
@export var drag_max_accel := 200000.0
## Surface tension (curvature / Laplacian smoothing of the ring), fades as aero forces grow.
@export var tension_k := 0.16 ## per-frame Laplacian blend at rest
@export var tail_smooth := 0.55 ## Laplacian blend on the rear tail (monotone taper)
@export var tension_radial := 1.3 ## per-frame radial relaxation toward rest circle at rest
@export var tension_speed_drop := 2.5 ## how fast tension yields to airflow with (v/REF)^2

var _rect: ColorRect
var _mat: ShaderMaterial
## id -> soft state {blob, dir, prev_vel, skin, area_mul}
var _vis: Dictionary = {}
## Free burst beads drawn as metaball slots.
## Burst: {kind:"burst", pos, vel, radius, r0, life, age, color, dir, skin, opacity}
var _drops: Array = []
var _tracked: Dictionary = {}
var burst_events: int = 0

## Infinite Firepower anti-clutter & framerate safety valves.
@export var max_active_splashes := 48
@export var max_active_splash_cores := 16
@export var max_active_splash_rings := 14
@export var max_active_tethers := 18
@export var max_active_fx_auras := 24
@export var tether_max_dist := 230.0

var _fx_time: float = 0.0
var _last_active_bullets: int = 0
var _last_rendered_metaballs: int = 0
var _last_density_lod: Dictionary = {"radius_mul": 1.0, "opacity_mul": 1.0, "splash_mul": 1.0, "fx_alpha": 1.0}
var _overlay_fx_auras: Array = []
var _overlay_fx_tethers: Array = []

## Shared walls/planes for soft collision (demo + level hooks).
var planes: Array[PackedFloat32Array] = []
var walls: Array[PackedFloat32Array] = []
var _merge_cooldown := 0.0
var _contact_frames: Dictionary = {}
var _blob_host: Node2D


func _ready() -> void:
	z_index = 8
	# Run after PerspectiveStage3D so the static bullet billboards can be hidden
	# once the stage has synced them (also done again right before draw).
	process_priority = 100
	_blob_host = Node2D.new()
	_blob_host.name = "SoftBlobs"
	_blob_host.visible = false
	add_child(_blob_host)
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
	_mat.set_shader_parameter("influence_mul", 1.05)
	_mat.set_shader_parameter("refract_px", 9.0)
	_mat.set_shader_parameter("edge_aa", 0.012)
	_mat.set_shader_parameter("meniscus_w", 0.028)
	_mat.set_shader_parameter("specular_pow", 140.0)
	_mat.set_shader_parameter("specular_str", 1.6)
	_mat.set_shader_parameter("body_alpha", 0.94)
	_mat.set_shader_parameter("depth_darken", 0.22)
	_mat.set_shader_parameter("brightness", 1.35)
	_mat.set_shader_parameter("saturation_boost", 1.45)
	_mat.set_shader_parameter("glow_str", 0.22)
	_mat.set_shader_parameter("rim_str", 0.85)
	_mat.set_shader_parameter("bounce_str", 0.45)
	_setup_splash_layer()


func _process(delta: float) -> void:
	_sync_field(delta)
	if _pstage != null and is_instance_valid(_pstage) and _pstage.has_method("current_shake_px") and float(_pstage.call("current_shake_px")) > 0.01:
		if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
			_fx_batch_ov.queue_redraw()
		if _ov_fx != null and is_instance_valid(_ov_fx):
			_ov_fx.queue_redraw()
	_update_perspective_overlay()


func drop_count() -> int:
	return _drops.size()


func burst_drop_count() -> int:
	var n := 0
	for d in _drops:
		if str(d.get("kind", "")) == "burst":
			n += 1
	return n


func soft_blob_count() -> int:
	var n := 0
	for id in _vis.keys():
		var st: Dictionary = _vis[id]
		var blob: SlimeBlobSim = st.get("blob")
		if blob != null and is_instance_valid(blob) and blob.point_n() >= 8:
			n += 1
	return n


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


func _sync_walls_to_blobs() -> void:
	for id in _vis.keys():
		var st: Dictionary = _vis[id]
		var blob: SlimeBlobSim = st.get("blob")
		if blob != null and is_instance_valid(blob):
			blob.planes = planes.duplicate()
			blob.walls = walls.duplicate()


func _sync_field(delta: float) -> void:
	_fx_time += maxf(delta, 0.0)
	if _cup_flash_timer > 0.0:
		_cup_flash_timer = maxf(_cup_flash_timer - maxf(delta, 0.0), 0.0)
	if low_cost_mode:
		_sync_field_low_cost(delta)
		return
	var bullets: Array[Bullet] = []
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight():
				var bb := c as Bullet
				if bb.has_meta("liquid_absorbed"):
					continue
				if bb.has_meta("liquid_pin"):
					bb.global_position = bb.get_meta("liquid_pin")
				bullets.append(bb)

	var live_ids: Dictionary = {}
	var bullet_vis: Array = []
	var dt := clampf(delta, 0.0, 0.05)
	_merge_cooldown = maxf(_merge_cooldown - dt, 0.0)

	var high_density: bool = bullets.size() > 28
	var soft_budget := MAX_BULLETS if high_density else bullets.size()
	var soft_used := 0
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
		if soft_used < soft_budget:
			soft_used += 1
			var st := _soft_state(b, dir, speed, dt)
			dir = st["dir"]
			bullet_vis.append({
				"b": b,
				"dir": dir,
				"speed": speed,
				"skin": st["skin"],
				"st": st,
			})
		else:
			bullet_vis.append({
				"b": b,
				"dir": dir,
				"speed": speed,
				"skin": _circle_skin(),
				"st": {},
			})

	if not high_density:
		_soft_contacts(bullet_vis)
		if _merge_cooldown <= 0.0:
			_try_bullet_merges(bullet_vis)

	# Rebuild live list after possible absorbs.
	bullets.clear()
	bullet_vis.clear()
	live_ids.clear()
	if parent != null:
		for c in parent.get_children():
			if c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight():
				var bb2 := c as Bullet
				if bb2.has_meta("liquid_absorbed"):
					continue
				live_ids[bb2.get_instance_id()] = true
				bullets.append(bb2)
				if _vis.has(bb2.get_instance_id()):
					var st2: Dictionary = _vis[bb2.get_instance_id()]
					bullet_vis.append({
						"b": bb2,
						"dir": st2.get("dir", Vector2.RIGHT),
						"speed": bb2.velocity.length(),
						"skin": st2.get("skin", _circle_skin()),
						"st": st2,
					})

	_step_burst_drops(dt)
	_detect_bursts(bullets, live_ids)
	_detect_wall_impacts(bullets)
	_step_splashes(dt)

	if bullets.is_empty() and _drops.is_empty():
		if _rect != null:
			_rect.visible = false
		_mat.set_shader_parameter("bullet_count", 0)
		_prune_vis([])
		return

	if perspective_overlay_active():
		if _rect != null:
			_rect.visible = false
		var keep_ids_ov: Array = []
		for b_ov in bullets:
			keep_ids_ov.append(b_ov.get_instance_id())
		_prune_vis(keep_ids_ov)
		return

	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for b in bullets:
		var r := maxf(b.liquid_visual_radius() * 8.0, 56.0)
		var gp := b.global_position
		min_p.x = minf(min_p.x, gp.x - r)
		min_p.y = minf(min_p.y, gp.y - r)
		max_p.x = maxf(max_p.x, gp.x + r)
		max_p.y = maxf(max_p.y, gp.y + r)
		if _vis.has(b.get_instance_id()):
			var blob: SlimeBlobSim = _vis[b.get_instance_id()].get("blob")
			if blob != null and is_instance_valid(blob) and blob.point_n() >= 3:
				var bb := blob.bounds()
				min_p.x = minf(min_p.x, bb.position.x - 24.0)
				min_p.y = minf(min_p.y, bb.position.y - 24.0)
				max_p.x = maxf(max_p.x, bb.end.x + 24.0)
				max_p.y = maxf(max_p.y, bb.end.y + 24.0)
	for d in _drops:
		var gp2: Vector2 = _drop_center(d)
		var rr := maxf(_drop_radius(d) * 4.0, 24.0)
		min_p.x = minf(min_p.x, gp2.x - rr)
		min_p.y = minf(min_p.y, gp2.y - rr)
		max_p.x = maxf(max_p.x, gp2.x + rr)
		max_p.y = maxf(max_p.y, gp2.y + rr)

	min_p -= Vector2(PAD, PAD)
	max_p += Vector2(PAD, PAD)
	var size := max_p - min_p
	size.x = maxf(size.x, 64.0)
	size.y = maxf(size.y, 64.0)
	var local_min := to_local(min_p)
	_rect.position = local_min
	_rect.size = size
	_rect.visible = true
	_mat.set_shader_parameter("rect_size", size)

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

	_last_active_bullets = bullet_vis.size()
	_last_density_lod = density_lod(_last_active_bullets)
	var lod_r: float = float(_last_density_lod["radius_mul"])
	var lod_a: float = float(_last_density_lod["opacity_mul"])
	var slot := 0
	var active_cup_2d := _resolve_active_cup_fx()
	var n_bullets := mini(bullet_vis.size(), MAX_BULLETS)
	for i in n_bullets:
		var entry: Dictionary = bullet_vis[i]
		var b2: Bullet = entry["b"]
		var dir2: Vector2 = entry["dir"]
		var fx2 := LiquidFxProfile.resolve_bullet(b2, active_cup_2d)
		var skin: PackedFloat32Array = _apply_fx_skin(entry["skin"], fx2, b2.get_instance_id())
		var vis_r := b2.liquid_visual_radius()
		# Prefer soft-blob approx radius so fused mass reads larger.
		if _vis.has(b2.get_instance_id()):
			var blob2: SlimeBlobSim = _vis[b2.get_instance_id()].get("blob")
			if blob2 != null and is_instance_valid(blob2):
				vis_r = maxf(vis_r, blob2.approx_radius() * 0.92)
		vis_r = clampf(vis_r * float(fx2["metaball_scale"]) * lod_r, 3.0, MAX_VISUAL_RADIUS)
		var op2 := clampf(b2.liquid_opacity() * float(fx2["opacity_mul"]) * lod_a, 0.08, 1.0)
		var local := to_local(b2.global_position) - local_min
		pos_r[slot] = Vector4(local.x, local.y, vis_r, op2)
		dir_sq[slot] = Vector4(dir2.x, dir2.y, 0.0, 0.0)
		cols[slot] = _palette_bullet_tint(fx2["tint"], _bullet_fx_meta(b2, fx2))
		skin_a[slot] = Vector4(skin[0], skin[1], skin[2], skin[3])
		skin_b[slot] = Vector4(skin[4], skin[5], skin[6], skin[7])
		skin_c[slot] = Vector4(skin[8], skin[9], skin[10], skin[11])
		skin_d[slot] = Vector4(skin[12], skin[13], skin[14], skin[15])
		slot += 1
	_last_rendered_metaballs = slot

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

	_mat.set_shader_parameter("bullet_count", slot)
	_mat.set_shader_parameter("bullet_pos_r", pos_r)
	_mat.set_shader_parameter("bullet_dir_sq", dir_sq)
	_mat.set_shader_parameter("bullet_color", cols)
	_mat.set_shader_parameter("bullet_skin_a", skin_a)
	_mat.set_shader_parameter("bullet_skin_b", skin_b)
	_mat.set_shader_parameter("bullet_skin_c", skin_c)
	_mat.set_shader_parameter("bullet_skin_d", skin_d)

	var keep_ids: Array = []
	for b3 in bullets:
		keep_ids.append(b3.get_instance_id())
	_prune_vis(keep_ids)


func _soft_state(b: Bullet, target_dir: Vector2, speed: float, delta: float) -> Dictionary:
	var id := b.get_instance_id()
	if not _vis.has(id):
		_vis[id] = _seed_soft(b, target_dir)
	var st: Dictionary = _vis[id]
	var blob: SlimeBlobSim = st["blob"]
	if blob == null or not is_instance_valid(blob):
		_vis[id] = _seed_soft(b, target_dir)
		st = _vis[id]
		blob = st["blob"]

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

	_step_soft_blob(b, st, world_vel, delta)
	_vis[id] = st
	return st


func _seed_soft(b: Bullet, dir: Vector2) -> Dictionary:
	var blob := SlimeBlobSim.new()
	blob.auto_step = false
	blob.gravity_enabled = false
	blob.edge_compliance = edge_compliance
	blob.bend_compliance = bend_compliance
	blob.pressure_k = pressure_k
	blob.rest_plasticity = rest_plasticity
	blob.global_damp = global_damp
	blob.substeps = substeps
	blob.constraint_iters = constraint_iters
	blob.collide_radius = collide_radius
	blob.wall_bounce = wall_bounce
	blob.wall_friction = wall_friction
	blob.liquid_color = b.color
	blob.compact_enabled = false
	blob.visible = false
	blob.planes = planes.duplicate()
	blob.walls = walls.duplicate()
	if _blob_host != null:
		_blob_host.add_child(blob)
	else:
		add_child(blob)
	var r0 := maxf(b.liquid_visual_radius(), 8.0)
	var squash := Vector2(1.12, 0.88)
	if dir.length_squared() > 0.0001:
		# Slightly elongate along flight so the first frame already reads soft.
		squash = Vector2(1.20, 0.82)
	blob.spawn_soft_oval(b.global_position, r0, ring_points, b.velocity, squash, 0.10)
	var skin := _skin_from_blob(blob, b.global_position, dir, r0)
	return {
		"dir": dir,
		"blob": blob,
		"prev_vel": b.velocity,
		"skin": skin,
		"area_mul": 1.0,
	}


func _step_soft_blob(b: Bullet, st: Dictionary, world_vel: Vector2, delta: float) -> void:
	var blob: SlimeBlobSim = st["blob"]
	if blob == null or not is_instance_valid(blob) or blob.point_n() < 8:
		st["skin"] = _circle_skin()
		return

	var scale := maxf(maxf(b.liquid_visual_radius(), blob.approx_radius()), 1.0)
	var prev: Vector2 = st.get("prev_vel", world_vel)
	var dv := world_vel - prev
	var flight: Vector2 = st["dir"]
	if world_vel.length_squared() > 0.0001:
		flight = world_vel.normalized()
	var dt := clampf(delta, 1.0 / 240.0, 1.0 / 30.0)
	var dt0 := dt
	var com0 := blob.com()
	var n := blob.point_n()
	var launched: bool = st.get("launched", false)
	var age: float = float(st.get("age", 0.0)) + dt
	st["age"] = age

	# ---- Inertia: frame acceleration of the bullet ----
	var accel := Vector2.ZERO
	if launched:
		accel = dv / dt
	else:
		st["launched"] = true
		st["launch_vel"] = world_vel
	# Muzzle launch: the liquid lags behind the shot, stretching lengthwise, then
	# springs back. Spread over launch_window so it reads as a stretch, not a spike.
	if age <= launch_window + dt:
		var lv: Vector2 = st.get("launch_vel", world_vel)
		if lv.length() > 1.0:
			var kick := -lv * launch_k * (dt / maxf(launch_window, dt)) * 1.6
			for i in n:
				var p0 := Vector2(blob.px[i], blob.py[i])
				var along0 := (p0 - com0).dot(lv.normalized()) / scale
				var rear0 := clampf(0.5 - along0 * 0.7, -0.6, 1.2)
				var k := kick * rear0
				k = k.limit_length(1.6)
				blob.ox[i] -= k.x
				blob.oy[i] -= k.y
	var amax := 60000.0
	if accel.length() > amax:
		accel = accel.limit_length(amax)

	if accel.length_squared() > 1.0:
		var along_acc := accel.dot(flight)
		var gain := inertia_scale
		# Gradual cruise slowdown should not pancake the drop; sudden stops / impacts
		# get a boosted forward surge so the rear mass slams and spreads wide.
		if along_acc < 0.0:
			var sudden := clampf((-along_acc - 6000.0) / 24000.0, 0.0, 1.0)
			gain *= lerpf(0.0, inertia_stop_boost, sudden)
		var kick_v := -accel * gain * dt # px/frame relative kick
		# Weight: rear / outer vertices lag more than the nose.
		var ref_dir := flight
		if prev.length_squared() > 1.0:
			ref_dir = prev.normalized()
		var wsum := 0.0
		var ws := PackedFloat32Array()
		ws.resize(n)
		for i in n:
			var p := Vector2(blob.px[i], blob.py[i])
			var rel := (p - com0) / scale
			var along := rel.dot(ref_dir)
			var side := absf(rel.dot(Vector2(-ref_dir.y, ref_dir.x)))
			var w := 1.0 + 0.9 * clampf(-along, 0.0, 1.6) - 0.45 * clampf(along, 0.0, 1.6) + 0.25 * side
			w = maxf(w, 0.05)
			ws[i] = w
			wsum += w
		var wmean := wsum / float(n)
		for i in n:
			var k2 := kick_v * (ws[i] - wmean)
			k2 = k2.limit_length(inertia_max_kick)
			if k2.is_finite():
				blob.ox[i] -= k2.x
				blob.oy[i] -= k2.y
	st["prev_vel"] = world_vel

	# ---- Aerodynamic air-drag deformation (sustained while flying) ----
	var spd := world_vel.length()
	if not b.is_landing() and spd > 40.0:
		var vdir := world_vel / spd
		var flow := -vdir
		var s2 := clampf((spd / REF_SPEED) * (spd / REF_SPEED), 0.0, 6.0)
		var s1 := clampf(spd / REF_SPEED, 0.0, 2.6)
		var flut_t := age
		var forces: Array[Vector2] = []
		forces.resize(n)
		var fsum := Vector2.ZERO
		for i in n:
			var p := Vector2(blob.px[i], blob.py[i])
			var ip := (i - 1 + n) % n
			var inx := (i + 1) % n
			var tang := Vector2(blob.px[inx] - blob.px[ip], blob.py[inx] - blob.py[ip])
			var nrm := Vector2(tang.y, -tang.x)
			if nrm.length_squared() < 0.000001:
				nrm = p - com0
			nrm = nrm.normalized()
			if nrm.dot(p - com0) < 0.0:
				nrm = -nrm
			var windward := nrm.dot(vdir) # >0 nose facing into the wind
			var leeward := nrm.dot(flow)
			var flank := absf(nrm.x * flow.y - nrm.y * flow.x)
			var along := (p - com0).dot(vdir) / scale
			var side_dir := Vector2(-vdir.y, vdir.x)
			var f := Vector2.ZERO
			# Windward: only a light cushion — keep the leading head rounded and full.
			if windward > 0.0 and along > 0.2:
				f -= nrm * drag_nose * s2 * windward * windward
			# Rear-half flanks: inward pinch (streamline taper) + rearward shear.
			var rear_half := clampf(-along / 0.8, 0.0, 1.0)
			if rear_half > 0.0:
				var lateral := nrm.dot(side_dir)
				f -= side_dir * signf(lateral) * drag_taper * s1 * rear_half * flank * absf(lateral)
				f += flow * drag_flank * s2 * rear_half * (0.4 + 0.6 * flank)
			else:
				f += flow * drag_flank * 0.35 * s2 * flank * flank
			# Wake: tail trails backward into a tapering tip, plus traveling flutter.
			var tip_w := clampf((-along - 0.35) / 0.9, 0.0, 1.0)
			if tip_w > 0.0:
				f -= side_dir * ((p - com0).dot(side_dir) / scale) * drag_tip * s1 * tip_w
			if leeward > 0.0:
				f += flow * drag_tail * s2 * leeward * leeward
			var rear_zone := clampf(0.6 - along, 0.0, 1.2)
			var phase := float(i) / float(n) * TAU * 3.0 - flut_t * (14.0 + 10.0 * s2)
			f += nrm * sin(phase) * drag_flutter * 0.6 * s2 * (0.15 + rear_zone) * (flank * 0.6 + maxf(leeward, 0.0))
			if not f.is_finite():
				f = Vector2.ZERO
			f = f.limit_length(drag_max_accel)
			forces[i] = f
			fsum += f
		# Rearmost vertex trails backward: draws the tail out to a fine rounded tip.
		var apex := -1
		var apex_along := INF
		for i in n:
			var pa := (Vector2(blob.px[i], blob.py[i]) - com0).dot(vdir)
			if pa < apex_along:
				apex_along = pa
				apex = i
		if apex >= 0:
			forces[apex] += flow * drag_apex * s1
			fsum += flow * drag_apex * s1
		var fmean := fsum / float(n)
		for i in n:
			var rel_f: Vector2 = forces[i] - fmean
			var dvel := rel_f * dt * dt # displacement this frame
			dvel = dvel.limit_length(40.0)
			blob.ox[i] -= dvel.x
			blob.oy[i] -= dvel.y

	# Landing: soak outward with visual radius, soften pressure.
	if b.is_landing():
		blob.pressure_k = pressure_k * 0.45
		blob.edge_compliance = minf(edge_compliance + 0.04, 0.96)
		var target_r := maxf(b.liquid_visual_radius(), 1.0)
		var cur_r := maxf(blob.approx_radius(), 1.0)
		if absf(target_r - cur_r) > 0.5:
			var s := clampf(target_r / cur_r, 0.85, 1.25)
			var c := blob.com()
			for i in blob.point_n():
				var p2 := Vector2(blob.px[i], blob.py[i])
				var q := c + (p2 - c) * s
				blob.px[i] = q.x
				blob.py[i] = q.y
			blob.rest_area = maxf(PI * target_r * target_r, blob.rest_area)
	else:
		blob.pressure_k = pressure_k
		blob.edge_compliance = edge_compliance
	# Stopped against a wall: extra viscous damping so the impact splat settles instead of ringing.
	if world_vel.length() <= 40.0 and not b.is_landing():
		blob.global_damp = stop_damp
	else:
		blob.global_damp = global_damp

	blob.step_full(delta)

	# ---- Surface tension: curvature smoothing (strong at low speed, yields to air forces) ----
	if not b.is_landing():
		var tspd := world_vel.length()
		var tq := (tspd / REF_SPEED) * (tspd / REF_SPEED)
		var tk := tension_k / (1.0 + tension_speed_drop * tq)
		var stopped := tspd <= 40.0
		if stopped:
			tk *= stop_tension
		tk = clampf(tk * dt * 60.0, 0.0, 0.5)
		var tn := blob.point_n()
		var lx := PackedFloat32Array()
		var ly := PackedFloat32Array()
		lx.resize(tn)
		ly.resize(tn)
		for i in tn:
			var im := (i - 1 + tn) % tn
			var ip2 := (i + 1) % tn
			lx[i] = blob.px[i] + tk * (0.5 * (blob.px[im] + blob.px[ip2]) - blob.px[i])
			ly[i] = blob.py[i] + tk * (0.5 * (blob.py[im] + blob.py[ip2]) - blob.py[i])
		# Radial part of surface tension: pull the outline toward its rest-area circle;
		# low speed → round plump drop, high speed → airflow dominates and stretches it.
		var tc := blob.com()
		var tr := sqrt(maxf(blob.rest_area, 1.0) / PI)
		var rk := tension_radial / (1.0 + tension_speed_drop * tq)
		if stopped:
			rk *= stop_tension
		rk = clampf(rk * dt * 60.0, 0.0, 0.6)
		for i in tn:
			var q := Vector2(lx[i], ly[i]) - tc
			var ql := q.length()
			if ql > 0.001:
				var nq := tc + q * (1.0 + rk * (tr / ql - 1.0))
				lx[i] = nq.x
				ly[i] = nq.y
		# Rear-tail relaxation: surface tension smooths the wake tail so it tapers
		# monotonically instead of pinching into a neck behind a bulb.
		if tspd > 40.0:
			var tdir := world_vel / tspd
			var xmn := INF
			var xmx := -INF
			for i in tn:
				var xa := Vector2(lx[i], ly[i]).dot(tdir)
				xmn = minf(xmn, xa)
				xmx = maxf(xmx, xa)
			var span := maxf(xmx - xmn, 0.001)
			var sx := lx.duplicate()
			var sy := ly.duplicate()
			for i in tn:
				var u := (Vector2(lx[i], ly[i]).dot(tdir) - xmn) / span # 0 tail .. 1 nose
				var w := tail_smooth * (1.0 - smoothstep(0.15, 0.55, u))
				if w <= 0.0:
					continue
				var im := (i - 1 + tn) % tn
				var ip2 := (i + 1) % tn
				sx[i] = lx[i] + w * (0.5 * (lx[im] + lx[ip2]) - lx[i])
				sy[i] = ly[i] + w * (0.5 * (ly[im] + ly[ip2]) - ly[i])
			lx = sx
			ly = sy
		for i in tn:
			var dxs := lx[i] - blob.px[i]
			var dys := ly[i] - blob.py[i]
			blob.px[i] = lx[i]
			blob.py[i] = ly[i]
			blob.ox[i] += dxs
			blob.oy[i] += dys


	# TEST tip sharpening: shift rear apex backward along flight, neighbours follow partially.
	if tail_tip_pull > 0.0 and world_vel.length() > 40.0 and not b.is_landing():
		var fd := world_vel.normalized()
		var cc := blob.com()
		var nn := blob.point_n()
		var ap := -1
		var best := INF
		for i in nn:
			var pa := (Vector2(blob.px[i], blob.py[i]) - cc).dot(fd)
			if pa < best:
				best = pa
				ap = i
		var amt := tail_tip_pull * clampf(world_vel.length() / REF_SPEED, 0.0, 2.6)
		var wts := [1.0, 0.55, 0.22]
		for off in range(3):
			for j in ([ap] if off == 0 else [(ap + off) % nn, (ap - off + nn) % nn]):
				var mv: Vector2 = -fd * amt * wts[off]
				blob.px[j] += mv.x
				blob.py[j] += mv.y
				blob.ox[j] += mv.x
				blob.oy[j] += mv.y

	# Soft stick: keep gameplay bullet readable at the soft COM.
	var com := blob.com()
	var shift := b.global_position - com
	if shift.length_squared() > 0.0001:
		for i in blob.point_n():
			blob.px[i] += shift.x
			blob.py[i] += shift.y
			blob.ox[i] += shift.x
			blob.oy[i] += shift.y
	# Stick must not drag the ring through shared walls/planes.
	if not planes.is_empty() or not walls.is_empty():
		blob._collide()
		# If walls blocked the stick, ease the gameplay bullet back onto the soft COM.
		if not b.has_meta("liquid_pin"):
			var com2 := blob.com()
			if com2.distance_squared_to(b.global_position) > 4.0:
				b.global_position = b.global_position.lerp(com2, 0.55)

	# Light velocity blend so the blob rides with the bullet without going stiff.
	var mean := blob.mean_velocity()
	var blend := 0.06 if not b.is_landing() else 0.18
	var corr := (world_vel - mean) * blend
	if corr.length_squared() > 0.0001:
		for i in blob.point_n():
			blob.ox[i] -= corr.x * dt0
			blob.oy[i] -= corr.y * dt0

	# Bounce gameplay bullet lightly off soft walls so pin/flight respects them.
	_bounce_bullet_on_planes(b)

	_flush_stopped_to_wall(b, blob, world_vel, st, delta)

	st["skin"] = _skin_from_blob(blob, b.global_position, flight, maxf(b.liquid_visual_radius(), 1.0))


func _bounce_bullet_on_planes(b: Bullet) -> void:
	if b.has_meta("liquid_pin"):
		return
	var p := b.global_position
	var v := b.velocity
	var rad := maxf(b.radius * 0.65, collide_radius)
	var hit := false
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
		hit = true
	for w in walls:
		var a := Vector2(w[0], w[1])
		var bw := Vector2(w[2], w[3])
		var ab := bw - a
		var len := ab.length()
		if len < 0.0001:
			continue
		var tangent := ab / len
		var nrm2 := Vector2(-tangent.y, tangent.x)
		var t := clampf((p - a).dot(ab) / (len * len), 0.0, 1.0)
		var closest := a + ab * t
		var delta := p - closest
		var signed2 := delta.dot(nrm2)
		if signed2 >= rad:
			continue
		if t <= 0.0 or t >= 1.0:
			if delta.length() > rad * 1.5:
				continue
		p += nrm2 * (rad - signed2)
		var vn2 := v.dot(nrm2)
		if vn2 < 0.0:
			v -= (1.0 + wall_bounce) * vn2 * nrm2
			var vt2 := v - nrm2 * v.dot(nrm2)
			v -= vt2 * wall_friction
		hit = true
	if hit:
		b.global_position = p
		b.velocity = v


func _skin_from_blob(blob: SlimeBlobSim, center: Vector2, _dir: Vector2, base_r: float) -> PackedFloat32Array:
	## World-space polar skin (matches shader atan(y,x)) — no flight-aligned seam.
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	var pts := blob._smoothed_ring(4)
	if pts.size() < 3:
		pts = blob.ring_points()
	var br := maxf(maxf(base_r, blob.approx_radius()), 1.0)
	for i in SKIN:
		# Same mapping as shader: u in [0,1) → ang in [-PI, PI) via atan domain.
		# Shader _skin_radius maps angle a -> u = a / TAU (wrapped to [0,1)), and reads
		# skin[i] at u = i / SKIN. Sample at exactly those angles, otherwise the drawn
		# outline is rotated by half a turn (PI) and the teardrop appears inverted.
		var ang := float(i) / float(SKIN) * TAU
		var ray := Vector2(cos(ang), sin(ang))
		var ext := _radial_extent(pts, center, ray)
		skin[i] = clampf(ext / br, 0.55, 2.2)
	# Periodic smooth (wrap ends) so Hermite has no spoke discontinuity.
	var smoothed := PackedFloat32Array()
	smoothed.resize(SKIN)
	for i in SKIN:
		var im := (i - 1 + SKIN) % SKIN
		var ip := (i + 1) % SKIN
		smoothed[i] = skin[i]
	# Force exact periodicity of first derivative-ish by blending wrap pair.
	var wrap := (smoothed[0] + smoothed[SKIN - 1]) * 0.5
	smoothed[0] = lerpf(smoothed[0], wrap, 0.0)
	smoothed[SKIN - 1] = lerpf(smoothed[SKIN - 1], wrap, 0.0)
	return smoothed


func _radial_extent(pts: PackedVector2Array, center: Vector2, ray: Vector2) -> float:
	var best := 0.0
	var n := pts.size()
	if n < 2:
		return best
	var rdir := ray.normalized()
	for i in n:
		var a := pts[i] - center
		var b := pts[(i + 1) % n] - center
		# Project edge onto ray; keep positive hits.
		var da := a.dot(rdir)
		var db := b.dot(rdir)
		var ca := a - rdir * da
		var cb := b - rdir * db
		# If edge crosses the ray half-line, interpolate.
		var cross_a := ca.x * rdir.y - ca.y * rdir.x
		var cross_b := cb.x * rdir.y - cb.y * rdir.x
		if cross_a * cross_b <= 0.0 and maxf(da, db) > 0.0:
			var denom := (cross_a - cross_b)
			var t := 0.5
			if absf(denom) > 0.0001:
				t = cross_a / denom
			t = clampf(t, 0.0, 1.0)
			var hit := da + (db - da) * t
			best = maxf(best, hit)
	return best


func _soft_contacts(bullet_vis: Array) -> void:
	var n := bullet_vis.size()
	for i in n:
		var a_e: Dictionary = bullet_vis[i]
		var a_b: Bullet = a_e["b"]
		if not _vis.has(a_b.get_instance_id()):
			continue
		var a_blob: SlimeBlobSim = _vis[a_b.get_instance_id()].get("blob")
		if a_blob == null or not is_instance_valid(a_blob):
			continue
		for j in range(i + 1, n):
			var b_e: Dictionary = bullet_vis[j]
			var b_b: Bullet = b_e["b"]
			if not _vis.has(b_b.get_instance_id()):
				continue
			var b_blob: SlimeBlobSim = _vis[b_b.get_instance_id()].get("blob")
			if b_blob == null or not is_instance_valid(b_blob):
				continue
			var ca := a_blob.com()
			var cb := b_blob.com()
			var ra := a_blob.approx_radius()
			var rb := b_blob.approx_radius()
			var dist := ca.distance_to(cb)
			var contact := (ra + rb) * contact_mul
			var merge_at := (ra + rb) * merge_mul
			if dist >= contact or dist < 0.0001:
				continue
			var nrm := (cb - ca) / dist
			if dist < merge_at:
				var pull := nrm * ((merge_at - dist) * fuse_pull * 0.5)
				_nudge_blob(a_blob, pull, ca, nrm)
				_nudge_blob(b_blob, -pull, cb, -nrm)
				continue
			var overlap := contact - dist
			var band_t := clampf((contact - dist) / maxf(contact - merge_at, 0.001), 0.0, 1.0)
			var push_amt := overlap * soft_push * (1.0 - band_t) * 0.5
			var pull_amt := overlap * fuse_pull * band_t * 0.5
			var push := nrm * (push_amt - pull_amt)
			_nudge_blob(a_blob, -push, ca, nrm)
			_nudge_blob(b_blob, push, cb, -nrm)


func _nudge_blob(blob: SlimeBlobSim, push: Vector2, center: Vector2, outward: Vector2) -> void:
	for i in blob.point_n():
		var p := Vector2(blob.px[i], blob.py[i])
		var along := (p - center).normalized()
		var w := clampf(along.dot(outward) * 0.5 + 0.5, 0.15, 1.0)
		blob.px[i] += push.x * w
		blob.py[i] += push.y * w
		blob.ox[i] -= push.x * w * 0.35
		blob.oy[i] -= push.y * w * 0.35


func _try_bullet_merges(bullet_vis: Array) -> void:
	_update_contact_frames(bullet_vis)
	var guard := 0
	while guard < 6:
		guard += 1
		var pair := _find_merge_pair(bullet_vis)
		if pair.x < 0:
			return
		_merge_bullet_pair(bullet_vis, int(pair.x), int(pair.y))
		_merge_cooldown = 0.05
		_contact_frames.clear()
		# Refresh list after absorb.
		var kept: Array = []
		for e in bullet_vis:
			var b: Bullet = e["b"]
			if is_instance_valid(b) and not b.has_meta("liquid_absorbed") and b.is_in_flight():
				kept.append(e)
		bullet_vis.clear()
		for e2 in kept:
			bullet_vis.append(e2)


func _pair_key_ids(a: int, b: int) -> String:
	return "%s|%s" % [str(mini(a, b)), str(maxi(a, b))]


func _update_contact_frames(bullet_vis: Array) -> void:
	var seen: Dictionary = {}
	var n := bullet_vis.size()
	for i in n:
		var a_b: Bullet = bullet_vis[i]["b"]
		if not _vis.has(a_b.get_instance_id()):
			continue
		var a_blob: SlimeBlobSim = _vis[a_b.get_instance_id()].get("blob")
		if a_blob == null or not is_instance_valid(a_blob):
			continue
		for j in range(i + 1, n):
			var b_b: Bullet = bullet_vis[j]["b"]
			if not _vis.has(b_b.get_instance_id()):
				continue
			var b_blob: SlimeBlobSim = _vis[b_b.get_instance_id()].get("blob")
			if b_blob == null or not is_instance_valid(b_blob):
				continue
			var ca := a_blob.com()
			var cb := b_blob.com()
			var ra := a_blob.approx_radius()
			var rb := b_blob.approx_radius()
			var dist := ca.distance_to(cb)
			var key := _pair_key_ids(a_b.get_instance_id(), b_b.get_instance_id())
			if dist < (ra + rb) * maxf(contact_mul, merge_mul):
				_contact_frames[key] = int(_contact_frames.get(key, 0)) + 1
				seen[key] = true
	for k in _contact_frames.keys():
		if not seen.has(k):
			_contact_frames.erase(k)


func _find_merge_pair(bullet_vis: Array) -> Vector2i:
	var n := bullet_vis.size()
	for i in n:
		var a_b: Bullet = bullet_vis[i]["b"]
		if not _vis.has(a_b.get_instance_id()):
			continue
		var a_blob: SlimeBlobSim = _vis[a_b.get_instance_id()].get("blob")
		if a_blob == null or not is_instance_valid(a_blob):
			continue
		for j in range(i + 1, n):
			var b_b: Bullet = bullet_vis[j]["b"]
			if not _vis.has(b_b.get_instance_id()):
				continue
			var b_blob: SlimeBlobSim = _vis[b_b.get_instance_id()].get("blob")
			if b_blob == null or not is_instance_valid(b_blob):
				continue
			if _should_merge(a_b, a_blob, b_b, b_blob):
				return Vector2i(i, j)
	return Vector2i(-1, -1)


func _should_merge(a_b: Bullet, a: SlimeBlobSim, b_b: Bullet, b: SlimeBlobSim) -> bool:
	if a_b.is_landing() or b_b.is_landing():
		return false
	var ca := a.com()
	var cb := b.com()
	var ra := a.approx_radius()
	var rb := b.approx_radius()
	var dist := ca.distance_to(cb)
	if dist <= (ra + rb) * merge_mul:
		return true
	if dist <= (ra + rb) * 0.85 and _rings_overlap(a, b, 0.45):
		return true
	var frames := int(_contact_frames.get(_pair_key_ids(a_b.get_instance_id(), b_b.get_instance_id()), 0))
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


func _merge_bullet_pair(bullet_vis: Array, i: int, j: int) -> void:
	if i < 0 or j < 0 or i >= bullet_vis.size() or j >= bullet_vis.size() or i == j:
		return
	var a_b: Bullet = bullet_vis[i]["b"]
	var b_b: Bullet = bullet_vis[j]["b"]
	if not is_instance_valid(a_b) or not is_instance_valid(b_b):
		return
	if not _vis.has(a_b.get_instance_id()) or not _vis.has(b_b.get_instance_id()):
		return
	var a_st: Dictionary = _vis[a_b.get_instance_id()]
	var b_st: Dictionary = _vis[b_b.get_instance_id()]
	var a_blob: SlimeBlobSim = a_st["blob"]
	var b_blob: SlimeBlobSim = b_st["blob"]
	if a_blob == null or b_blob == null or not is_instance_valid(a_blob) or not is_instance_valid(b_blob):
		return

	# Keep the larger / older as host.
	var host_b := a_b
	var guest_b := b_b
	var host_st := a_st
	var guest_st := b_st
	var host_blob := a_blob
	var guest_blob := b_blob
	if b_blob.rest_area > a_blob.rest_area * 1.05:
		host_b = b_b
		guest_b = a_b
		host_st = b_st
		guest_st = a_st
		host_blob = b_blob
		guest_blob = a_blob

	var fused := _build_fused_blob(host_blob, guest_blob)
	# Swap host blob for fused.
	if is_instance_valid(host_blob):
		host_blob.queue_free()
	host_st["blob"] = fused
	host_st["area_mul"] = float(host_st.get("area_mul", 1.0)) + float(guest_st.get("area_mul", 1.0))
	host_st["prev_vel"] = fused.mean_velocity()
	host_st["dir"] = host_b.velocity.normalized() if host_b.velocity.length_squared() > 0.0001 else host_st.get("dir", Vector2.RIGHT)
	host_st["skin"] = _skin_from_blob(fused, host_b.global_position, host_st["dir"], maxf(host_b.liquid_visual_radius(), fused.approx_radius()))
	_vis[host_b.get_instance_id()] = host_st

	# Move host bullet to fused COM; blend velocity by area.
	var area_h := maxf(host_blob.rest_area, 1.0)
	var area_g := maxf(guest_blob.rest_area, 1.0)
	var mean_v := (host_b.velocity * area_h + guest_b.velocity * area_g) / (area_h + area_g)
	host_b.global_position = fused.com()
	host_b.velocity = mean_v
	host_b.radius = maxf(host_b.radius, sqrt((area_h + area_g) / PI) * 0.55)
	if host_b.has_meta("liquid_pin"):
		host_b.set_meta("liquid_pin", host_b.global_position)
	if host_b.has_meta("liquid_speed_override"):
		host_b.set_meta("liquid_speed_override", mean_v.length())

	# Absorb guest — no burst splash.
	guest_b.set_meta("liquid_absorbed", true)
	_tracked[guest_b.get_instance_id()] = {"burst": true, "absorbed": true}
	if _vis.has(guest_b.get_instance_id()):
		var gst: Dictionary = _vis[guest_b.get_instance_id()]
		var gblob: SlimeBlobSim = gst.get("blob")
		if gblob != null and is_instance_valid(gblob) and gblob != fused:
			gblob.queue_free()
		_vis.erase(guest_b.get_instance_id())
	guest_b._spent = true
	guest_b.queue_free()


func _build_fused_blob(a: SlimeBlobSim, b: SlimeBlobSim) -> SlimeBlobSim:
	var pts_a := a.ring_points()
	var pts_b := b.ring_points()
	var all := PackedVector2Array()
	all.append_array(pts_a)
	all.append_array(pts_b)
	var hull := SlimeBlobField.convex_hull(all)
	var area_a := maxf(a.rest_area, a.current_area())
	var area_b := maxf(b.rest_area, b.current_area())
	var target_area := area_a + area_b
	var fused := SlimeBlobSim.new()
	fused.auto_step = false
	fused.gravity_enabled = false
	fused.edge_compliance = edge_compliance
	fused.bend_compliance = bend_compliance
	fused.pressure_k = pressure_k
	fused.rest_plasticity = rest_plasticity
	fused.global_damp = global_damp
	fused.substeps = substeps
	fused.constraint_iters = constraint_iters
	fused.collide_radius = collide_radius
	fused.wall_bounce = wall_bounce
	fused.wall_friction = wall_friction
	fused.visible = false
	fused.planes = planes.duplicate()
	fused.walls = walls.duplicate()
	if _blob_host != null:
		_blob_host.add_child(fused)
	else:
		add_child(fused)

	if hull.size() < 8:
		var c := (a.com() * area_a + b.com() * area_b) / maxf(area_a + area_b, 1.0)
		var r := sqrt(target_area / PI)
		var n := clampi(int((a.point_n() + b.point_n()) * 0.55), 20, max_points_per_blob)
		var v := (a.mean_velocity() * area_a + b.mean_velocity() * area_b) / maxf(area_a + area_b, 1.0)
		fused.spawn_circle(c, r, n, v)
		fused.rest_area = target_area
		fused.area_floor = target_area * 0.90
		return fused

	var target_n := clampi(int((a.point_n() + b.point_n()) * 0.55), 20, max_points_per_blob)
	var ring := SlimeBlobField.resample_closed(hull, target_n)
	var vels := PackedVector2Array()
	vels.resize(ring.size())
	var va := a.ring_velocities()
	var vb := b.ring_velocities()
	var mean_v := (a.mean_velocity() * area_a + b.mean_velocity() * area_b) / maxf(area_a + area_b, 1.0)
	for i in ring.size():
		var p := ring[i]
		var na := _nearest_idx(pts_a, p)
		var nb := _nearest_idx(pts_b, p)
		var da := p.distance_to(pts_a[na])
		var db := p.distance_to(pts_b[nb])
		var w := db / maxf(da + db, 0.0001)
		vels[i] = va[na] * w + vb[nb] * (1.0 - w)
		vels[i] = vels[i].lerp(mean_v, 0.35)
	ring = _scale_ring_to_area(ring, target_area * 0.92)
	fused.rebuild_from_ring(ring, vels, target_area)
	fused.rest_area = target_area
	fused.area_floor = target_area * 0.90
	fused.rest_radius = sqrt(target_area / PI)
	return fused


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
	s = clampf(s, 0.90, 1.12)
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		out[i] = c + (ring[i] - c) * s
	return out


func _circle_skin() -> PackedFloat32Array:
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	for i in SKIN:
		skin[i] = 1.0
	return skin


func _prune_vis(keep_ids: Array) -> void:
	var keep: Dictionary = {}
	for id in keep_ids:
		keep[int(id)] = true
	var drop: Array = []
	for id in _vis.keys():
		if not keep.has(int(id)):
			drop.append(id)
	for id2 in drop:
		var st: Dictionary = _vis[id2]
		var blob: SlimeBlobSim = st.get("blob")
		if blob != null and is_instance_valid(blob):
			blob.queue_free()
		_vis.erase(id2)


func _drop_center(d: Dictionary) -> Vector2:
	return d.get("pos", Vector2.ZERO)


func _drop_radius(d: Dictionary) -> float:
	return maxf(float(d.get("radius", 2.0)), 0.5)


func _drop_skin(d: Dictionary) -> PackedFloat32Array:
	var skin: PackedFloat32Array = d.get("skin", PackedFloat32Array())
	if skin.size() == SKIN:
		return skin
	return _circle_skin()


func _constrain_burst_drop_to_walls(d: Dictionary) -> void:
	## End-of-life burst beads must not fly through walls/obstacles either.
	if planes.is_empty() and walls.is_empty():
		return
	var rr: float = _drop_radius(d)
	if not d.has("wall_sides"):
		var sides := {}
		for wi in walls.size():
			var w := walls[wi]
			var a := Vector2(w[0], w[1])
			var nrm := Vector2(-(w[3] - w[1]), w[2] - w[0]).normalized()
			sides[wi] = 1.0 if ((d["pos"] as Vector2) - a).dot(nrm) >= 0.0 else -1.0
		d["wall_sides"] = sides
	var proxy := {"pos": d["pos"], "vel": d["vel"]}
	for pl in planes:
		_push_off_plane(proxy, Vector2(pl[0], pl[1]), float(pl[2]), rr)
	var sides2: Dictionary = d["wall_sides"]
	for wi in walls.size():
		var w := walls[wi]
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var ab := b - a
		var ln2 := ab.length_squared()
		if ln2 < 0.0001:
			continue
		var p: Vector2 = proxy["pos"]
		var t := (p - a).dot(ab) / ln2
		if t < -0.05 or t > 1.05:
			continue
		var nrm := Vector2(-ab.y, ab.x) / sqrt(ln2) * float(sides2.get(wi, 1.0))
		_push_off_plane(proxy, nrm, nrm.dot(a), rr)
	d["pos"] = proxy["pos"]
	d["vel"] = proxy["vel"]


func _step_burst_drops(dt: float) -> void:
	if _drops.is_empty():
		return
	var keep: Array = []
	for d in _drops:
		d["age"] = float(d["age"]) + dt
		var age := float(d["age"])
		var life := maxf(float(d.get("life", 0.6)), 0.01)
		if str(d.get("kind", "")) == "burst":
			_step_burst_drop(d, dt, age, life, keep)
			_constrain_burst_drop_to_walls(d)
		else:
			# Legacy shed drops — just age out.
			if age < life:
				d["opacity"] = clampf(1.0 - age / life, 0.0, 1.0)
				keep.append(d)
	_drops = keep


func _detect_bursts(bullets: Array[Bullet], live_ids: Dictionary) -> void:
	## Landing fade / spent bullets spawn burst beads once.
	for b in bullets:
		var bid := b.get_instance_id()
		if b.has_meta("liquid_absorbed"):
			_tracked[bid] = {"burst": true, "absorbed": true}
			continue
		var dir := b.velocity
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		if b.is_landing() and b.liquid_opacity() < BODY_VISIBLE_OPACITY \
				and not bool(_tracked.get(bid, {}).get("burst", false)):
			_spawn_burst({
				"pos": b.global_position,
				"radius": b.radius,
				"color": b.color,
				"dir": dir,
			}, bid)
			_tracked[bid] = {"burst": true}
		if bool(_tracked.get(bid, {}).get("burst", false)):
			continue
		var prev_det := bool(_tracked.get(bid, {}).get("bomb_detonated", false))
		var bid_b := b.get_instance_id()
		var b_fx: Dictionary = _frame_fx_by_id[bid_b] if _frame_fx_by_id.has(bid_b) else _fx_cached(b)
		_tracked[bid] = {
			"pos": b.global_position,
			"radius": b.radius,
			"color": b.color,
			"dir": dir.normalized(),
			"fx_flags": int(b_fx.get("fx_flags", 0)),
			"bomb_detonated": prev_det,
		}

	# Bullets that vanished without absorb → burst at last known spot.
	var gone: Array = []
	for bid2 in _tracked.keys():
		if live_ids.has(bid2):
			continue
		var info: Dictionary = _tracked[bid2]
		if bool(info.get("absorbed", false)):
			gone.append(bid2)
			continue
		if not bool(info.get("burst", false)):
			_spawn_burst(info, int(bid2))
			var gone_flags := int(info.get("fx_flags", 0))
			if (gone_flags & FxBatchLayer.FX_BOMB) != 0 and not bool(info.get("bomb_detonated", false)):
				spawn_enemy_hit_fx(info["pos"], FxBatchLayer.FX_BOMB, info.get("dir", Vector2.RIGHT))
				info["bomb_detonated"] = true
			info["burst"] = true
			_tracked[bid2] = info
		gone.append(bid2)
	for g in gone:
		# Keep absorbed markers briefly? erase gone.
		_tracked.erase(g)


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


## Stopped droplet against a wall: slide the soft body forward so its leading
## outline sits flush on the wall face (small margin for the shader's 1.05 rim),
## and never let any ring / smoothed-outline point cross the face.
@export var wall_flush_margin := 4.0
@export var splat_peak_base := 0.35
@export var splat_peak_speed := 1.25
@export var splat_settle := 0.12
@export var splat_peak_time := 0.13
@export var splat_peak_width := 0.11
@export var splat_rise_time := 0.06
@export var splat_blend := 0.35
@export var splat_shape := 0.6 ## blend toward rounded half-ellipse splat at peak ## px kept between rendered rim and wall face
@export var wall_flush_capture := 14.0 ## only flush when the leading edge is this close to a wall

func _flush_stopped_to_wall(b: Bullet, blob: SlimeBlobSim, world_vel: Vector2, st: Dictionary, delta: float) -> void:
	if planes.is_empty() and walls.is_empty():
		return
	var spd := world_vel.length()
	if spd > 40.0:
		st["cruise_spd"] = maxf(float(st.get("cruise_spd", 0.0)) * 0.98, spd)
	if spd > 40.0 and not b.has_meta("liquid_pin"):
		st["splat_t"] = 0.0
		st["wall_splash"] = false
		st["wall_dir"] = world_vel.normalized()
		return
	var n := blob.point_n()
	if n < 3:
		return
	# Nearest wall plane the droplet is resting against.
	var best_lead := INF
	var wn := Vector2.ZERO
	var wd := 0.0
	var sm: PackedVector2Array = blob._smoothed_ring(4)
	for pl in planes:
		var nrm := Vector2(pl[0], pl[1])
		var d: float = pl[2]
		var lead := INF
		for p in sm:
			lead = minf(lead, p.dot(nrm) - d)
		if lead < best_lead:
			best_lead = lead
			wn = nrm
			wd = d
	for w in walls:
		var a := Vector2(w[0], w[1])
		var bb := Vector2(w[2], w[3])
		var ab := bb - a
		var ln := ab.length()
		if ln < 0.0001:
			continue
		var nrm := Vector2(-ab.y, ab.x) / ln
		if (blob.com() - a).dot(nrm) < 0.0:
			nrm = -nrm
		var lead := INF
		for p in sm:
			lead = minf(lead, (p - a).dot(nrm))
		if lead < best_lead:
			best_lead = lead
			wn = nrm
			wd = nrm.dot(a)
	if wn == Vector2.ZERO or best_lead > wall_flush_capture:
		return
	if not bool(st.get("wall_splash", false)):
		st["wall_splash"] = true
		var imp_spd: float = float(st.get("cruise_spd", 0.0))
		var wdir: Vector2 = st.get("wall_dir", -wn)
		if wdir.dot(wn) > -0.05:
			imp_spd *= 0.6 ## glancing hit
		var fused_r := maxf(b.radius, sqrt(maxf(blob.rest_area, 1.0) / PI))
		spawn_wall_splash(blob.com(), wn, wd, maxf(imp_spd, 120.0), fused_r, b.color)

	# ---- Impact splat: forward inertia flattens the droplet against the wall ----
	# Target: half-ellipse hugging the wall face; flatter & taller the faster the impact.
	var tt: float = float(st.get("splat_t", 0.0)) + delta
	st["splat_t"] = tt
	var imp: float = float(st.get("cruise_spd", 0.0))
	var q := clampf(imp / 1300.0, 0.0, 1.2)
	var rest_r := sqrt(maxf(blob.rest_area, 1.0) / PI)
	# Peak squash early after impact, then relax toward a settled rounded blob on the wall.
	var peak := exp(-pow((tt - splat_peak_time) / splat_peak_width, 2.0))
	var flat := lerpf(splat_settle, splat_peak_base + splat_peak_speed * q, peak)
	var T := rest_r * 2.0 / (1.0 + flat) * 0.98 # thickness (along wall normal)
	var Hh := rest_r * (1.0 + flat) * 0.98 # half spread along wall
	var tang := Vector2(-wn.y, wn.x)
	var c := blob.com()
	var c_t := c.dot(tang)
	# Face position along inward normal: wall face signed = wd; allowed = wd + margin.
	var face := wd + wall_flush_margin
	var wts := clampf(tt / splat_rise_time, 0.0, 1.0)
	var blend := splat_blend * wts
	# Shape target: half-ellipse hugging the wall (flat on the face, rounded back).
	var depth_k := 1.0 / (1.0 + flat * 0.9)
	var spread_k := 1.0 + flat * 0.55
	var mn := INF
	var mx := -INF
	var tmn := INF
	var tmx := -INF
	for i in n:
		var p := Vector2(blob.px[i], blob.py[i])
		mn = minf(mn, p.dot(wn)); mx = maxf(mx, p.dot(wn))
		tmn = minf(tmn, p.dot(tang)); tmx = maxf(tmx, p.dot(tang))
	# half-ellipse radii, area-matched to the current outline
	var Tc := (mx - mn) * depth_k
	var Hc := (tmx - tmn) * 0.5 * spread_k
	var cc_t := (tmn + tmx) * 0.5
	var ref := wn * face + tang * cc_t
	var wshape := splat_shape * peak
	for i in n:
		var cur := Vector2(blob.px[i], blob.py[i])
		var dn := maxf(cur.dot(wn) - face, 0.0)
		var tn := cur.dot(tang)
		var aff := wn * (face + dn * depth_k) + tang * (cc_t + (tn - cc_t) * spread_k)
		var rel := cur - ref
		var th := atan2(rel.dot(tang), -rel.dot(wn)) # 0 = straight back from wall, +-PI/2 = along wall
		th = clampf(th, -PI * 0.5, PI * 0.5)
		var he := wn * (face + Tc * cos(th)) + tang * (cc_t + Hc * sin(th))
		var tgt := aff.lerp(he, wshape)
		var np_ := cur.lerp(tgt, blend)
		var dvv := np_ - cur
		blob.px[i] = np_.x
		blob.py[i] = np_.y
		blob.ox[i] += dvv.x
		blob.oy[i] += dvv.y

	# ---- Flush leading outline onto the wall face, then hard-clamp ----
	sm = blob._smoothed_ring(4)
	var lead2 := INF
	for i in n:
		lead2 = minf(lead2, Vector2(blob.px[i], blob.py[i]).dot(wn) - wd)
	for p in sm:
		lead2 = minf(lead2, p.dot(wn) - wd)
	var delta_l := lead2 - wall_flush_margin
	if absf(delta_l) > 0.01:
		var mv := -wn * delta_l
		for i in n:
			blob.px[i] += mv.x
			blob.py[i] += mv.y
			blob.ox[i] += mv.x
			blob.oy[i] += mv.y
	for pl in planes:
		var nrm := Vector2(pl[0], pl[1])
		var d: float = pl[2]
		for i in n:
			var sd := Vector2(blob.px[i], blob.py[i]).dot(nrm) - d
			if sd < wall_flush_margin:
				var push := nrm * (wall_flush_margin - sd)
				blob.px[i] += push.x
				blob.py[i] += push.y
				blob.ox[i] += push.x
				blob.oy[i] += push.y


# =====================================================================
# Liquid impact splash (水爆开): wall / obstacle impact and enemy hit.
# Splash droplets + splash cores are drawn in their own metaball layer that
# uses the SAME liquid shader as the bullets (bright aqua, glossy rim/spec),
# so bursting droplets bridge / stretch with the impact core while breaking off.
# Droplet: {pos, vel, r0, radius, stretch, age, life, color, wall(bool),
#           wn, wd (wall plane: legal side p.dot(wn) >= wd), impact}
# =====================================================================
const SPLASH_MAX_DROPS := 72
const SPLASH_SLOTS := 32

var _splashes: Array = []
var _splash_cores: Array = [] ## {pos, r0, age, life, color, wall, wn, tang, impact}
var _splash_rings: Array = [] ## {pos, r0, r1, age, life, color, wall, wn}
var _splash_rect: ColorRect
var _splash_mat: ShaderMaterial
var _splash_fx: Node2D
var _splash_rng := RandomNumberGenerator.new()
var splash_wall_events: int = 0
var splash_enemy_events: int = 0


func _setup_splash_layer() -> void:
	_splash_rng.randomize()
	_splash_mat = ShaderMaterial.new()
	_splash_mat.shader = load("res://shaders/bullet_liquid_metaball.gdshader") as Shader
	_splash_rect = ColorRect.new()
	_splash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash_rect.material = _splash_mat
	_splash_rect.visible = false
	add_child(_splash_rect)
	for k in ["influence_mul", "refract_px", "edge_aa", "meniscus_w", "specular_pow", "specular_str",
			"body_alpha", "depth_darken", "brightness", "saturation_boost", "glow_str", "rim_str", "bounce_str"]:
		var v: Variant = _mat.get_shader_parameter(k)
		if v != null:
			_splash_mat.set_shader_parameter(k, v)
	_splash_mat.set_shader_parameter("bullet_count", 0)
	_splash_fx = _SplashFx.new()
	_splash_fx.field = self
	add_child(_splash_fx)


func splash_drop_count() -> int:
	return _splashes.size()


func splash_drops() -> Array:
	return _splashes


## Nearest wall/plane to point p within max_dist (signed distance of p to the face).
## Returns {"n": inward normal, "d": plane offset (p.dot(n) - d = signed dist)} or {}.
## Wall impact detection that does not depend on the bullet stopping: soft walls
## bounce the gameplay bullet, so watch the soft body's leading edge approach the face.
var _wall_armed: Dictionary = {}
const WALL_IMPACT_GAP := 12.0


func _lead_to_walls(blob: SlimeBlobSim) -> Array:
	## [leading signed distance, inward normal, plane offset]
	var best := INF
	var wn := Vector2.ZERO
	var wd := 0.0
	var sm: PackedVector2Array = blob._smoothed_ring(4)
	for pl in planes:
		var nrm := Vector2(pl[0], pl[1])
		var d: float = pl[2]
		var lead := INF
		for q in sm:
			lead = minf(lead, q.dot(nrm) - d)
		if lead < best:
			best = lead
			wn = nrm
			wd = d
	for w in walls:
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var ab := b - a
		var ln := ab.length()
		if ln < 0.0001:
			continue
		var nrm := Vector2(-ab.y, ab.x) / ln
		if (blob.com() - a).dot(nrm) < 0.0:
			nrm = -nrm
		var lead := INF
		for q in sm:
			lead = minf(lead, (q - a).dot(nrm))
		if lead < best:
			best = lead
			wn = nrm
			wd = nrm.dot(a)
	return [best, wn, wd]


func _detect_wall_impacts(bullets: Array[Bullet]) -> void:
	if planes.is_empty() and walls.is_empty():
		_wall_armed.clear()
		return
	var live := {}
	for b in bullets:
		var id := b.get_instance_id()
		live[id] = true
		if not _vis.has(id) or b.is_landing():
			continue
		var st: Dictionary = _vis[id]
		var blob: SlimeBlobSim = st.get("blob")
		if blob == null or not is_instance_valid(blob) or blob.point_n() < 3:
			continue
		var res := _lead_to_walls(blob)
		var lead: float = res[0]
		var wn: Vector2 = res[1]
		if wn == Vector2.ZERO:
			continue
		var armed := bool(_wall_armed.get(id, true))
		var spd := b.velocity.length()
		if b.has_meta("liquid_speed_override"):
			spd = maxf(spd, float(st.get("cruise_spd", 0.0)))
		var approach := float(st.get("cruise_spd", spd))
		if lead > WALL_IMPACT_GAP + b.radius * 1.5:
			_wall_armed[id] = true
			continue
		if armed and lead <= WALL_IMPACT_GAP and approach > 60.0:
			_wall_armed[id] = false
			if not bool(st.get("wall_splash", false)):
				st["wall_splash"] = true
				var fused_r := maxf(b.radius, sqrt(maxf(blob.rest_area, 1.0) / PI))
				spawn_wall_splash(blob.com(), wn, float(res[2]), approach, fused_r, b.color)
		elif lead <= WALL_IMPACT_GAP:
			_wall_armed[id] = false
	for k in _wall_armed.keys():
		if not live.has(k):
			_wall_armed.erase(k)


func _nearest_wall_plane(p: Vector2, max_dist: float) -> Dictionary:
	var best := INF
	var out := {}
	for pl in planes:
		var nrm := Vector2(pl[0], pl[1])
		var sd: float = p.dot(nrm) - float(pl[2])
		if absf(sd) < best:
			best = absf(sd)
			out = {"n": nrm, "d": float(pl[2])}
	for w in walls:
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var ab := b - a
		var ln2 := ab.length_squared()
		if ln2 < 0.0001:
			continue
		var t := clampf((p - a).dot(ab) / ln2, 0.0, 1.0)
		var cp := a + ab * t
		var dist := p.distance_to(cp)
		if dist < best:
			var nrm := Vector2(-ab.y, ab.x) / sqrt(ln2)
			if (p - a).dot(nrm) < 0.0:
				nrm = -nrm
			best = dist
			out = {"n": nrm, "d": nrm.dot(a)}
	if best > max_dist:
		return {}
	return out


func _splash_scale(speed: float, radius: float) -> float:
	## Impulse scale: faster shots and bigger (fused) blobs burst harder.
	var sq := clampf(speed / REF_SPEED, 0.25, 2.6)
	var rq := clampf(radius / 15.0, 0.6, 2.2)
	return sqrt(sq) * sqrt(rq)


func density_lod(bullet_count: int) -> Dictionary:
	if bullet_count <= 12:
		return {"radius_mul": 1.0, "opacity_mul": 1.0, "splash_mul": 1.0, "fx_alpha": 1.0}
	if bullet_count <= 36:
		var t := clampf(float(bullet_count - 12) / 24.0, 0.0, 1.0)
		return {
			"radius_mul": lerpf(1.0, 0.82, t),
			"opacity_mul": lerpf(1.0, 0.84, t),
			"splash_mul": lerpf(1.0, 0.55, t),
			"fx_alpha": lerpf(1.0, 0.72, t),
		}
	var t2 := clampf(float(bullet_count - 36) / 64.0, 0.0, 1.0)
	return {
		"radius_mul": lerpf(0.82, 0.72, t2),
		"opacity_mul": lerpf(0.84, 0.74, t2),
		"splash_mul": lerpf(0.55, 0.30, t2),
		"fx_alpha": lerpf(0.72, 0.50, t2),
	}


const VFX_LOD1_THRESHOLD := 40
const VFX_LOD2_THRESHOLD := 80
const LOD2_HIT_SAMPLE_STRIDE := 3
const LOD2_MAX_HIT_SPAWNS_PER_FRAME := 4
const LOD2_MAX_SPLASH_DROPS := 36
const LOD2_MAX_SPLASH_CORES := 8
const LOD2_MAX_SPLASH_RINGS := 10

var _external_vfx_lod_level: int = -1
var _lod2_hit_counter: int = 0
var _lod2_frame_id: int = -1
var _lod2_frame_spawns: int = 0
var lod2_sampled_skips: int = 0


static func compute_auto_vfx_lod(bullet_count: int) -> int:
	var prof := GameSettings.get_quality_profile()
	var lod1 := int(prof.get("lod1_bullets", VFX_LOD1_THRESHOLD))
	var lod2 := int(prof.get("lod2_bullets", VFX_LOD2_THRESHOLD))
	if bullet_count > lod2:
		return 2
	if bullet_count > lod1:
		return 1
	return 0


func set_vfx_lod_level(level: int) -> void:
	if level < 0:
		_external_vfx_lod_level = -1
	else:
		_external_vfx_lod_level = clampi(level, 0, 2)


func get_vfx_lod_level() -> int:
	var auto_level := compute_auto_vfx_lod(_last_active_bullets)
	if _external_vfx_lod_level >= 0:
		return maxi(_external_vfx_lod_level, auto_level)
	return auto_level


func _should_sample_hit_splash() -> bool:
	if get_vfx_lod_level() < 2:
		return true
	var frame_id := Engine.get_process_frames()
	if frame_id != _lod2_frame_id:
		_lod2_frame_id = frame_id
		_lod2_frame_spawns = 0
	_lod2_hit_counter += 1
	if ((_lod2_hit_counter - 1) % LOD2_HIT_SAMPLE_STRIDE != 0) or _lod2_frame_spawns >= LOD2_MAX_HIT_SPAWNS_PER_FRAME:
		lod2_sampled_skips += 1
		return false
	_lod2_frame_spawns += 1
	return true


func get_fx_stats() -> Dictionary:
	return {
		"active_bullets": _last_active_bullets,
		"rendered_metaballs": _last_rendered_metaballs,
		"splash_count": _splashes.size(),
		"splash_core_count": _splash_cores.size(),
		"ring_count": _splash_rings.size(),
		"tether_count": _overlay_fx_tethers.size(),
		"aura_count": _overlay_fx_auras.size(),
		"engine_fx_count": overlay_engine_fx_count,
		"density_lod": _last_density_lod.duplicate(),
		"vfx_lod_level": get_vfx_lod_level(),
		"lod2_sampled_skips": lod2_sampled_skips,
		"fx_batch_2d_stats": _fx_batch_2d.last_draw_stats.duplicate() if _fx_batch_2d != null and is_instance_valid(_fx_batch_2d) else {},
		"fx_batch_ov_stats": _fx_batch_ov.last_draw_stats.duplicate() if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov) else {},
	}


func _apply_fx_skin(skin: PackedFloat32Array, fx: Dictionary, seed_id: int) -> PackedFloat32Array:
	if not bool(fx.get("has_fx", false)):
		return skin
	var mode := str(fx.get("deform_mode", "normal"))
	if mode == "normal" or skin.size() != SKIN:
		return skin
	var out := skin.duplicate()
	var phase := _fx_time * 7.5 + float(seed_id % 97) * 0.31
	for i in SKIN:
		var ang := TAU * float(i) / float(SKIN)
		var m := 1.0
		match mode:
			"elongated":
				m = 1.0 + 0.16 * cos(ang * 2.0)
			"vortex":
				m = 1.0 + 0.08 * sin(ang * 3.0 + phase)
			"wobble":
				m = 1.0 + 0.07 * sin(ang * 4.0 + phase * 1.3)
			"crystal":
				m = 1.0 + 0.09 * cos(ang * 6.0)
		out[i] = clampf(out[i] * m, 0.45, 2.2)
	return out


func _append_splash_ring(ring: Dictionary) -> void:
	var cap := maxi(1, max_active_splash_rings)
	if get_vfx_lod_level() >= 2:
		cap = mini(cap, LOD2_MAX_SPLASH_RINGS)
	while _splash_rings.size() >= cap:
		_splash_rings.remove_at(0)
	_splash_rings.append(ring)


## Styled impact splash driven by LiquidFxProfile (works for 95-card elemental/void/ultimate hits).
func spawn_fx_splash(
	hit_pos: Vector2,
	dir: Vector2,
	speed: float,
	radius: float,
	fx: Dictionary,
	enemy_pos: Vector2 = Vector2.ZERO,
	enemy_r: float = 0.0
) -> void:
	if not _should_sample_hit_splash():
		return
	var resolved_fx := fx
	var cup_fx := _resolve_active_cup_fx()
	if resolved_fx.is_empty():
		resolved_fx = cup_fx
	elif not bool(resolved_fx.get("is_cup_profile", false)) and bool(cup_fx.get("has_fx", false)):
		resolved_fx = LiquidFxProfile.merge_with_cup(resolved_fx, cup_fx)
	fx = resolved_fx
	var hit_fx_flags := int(fx.get("fx_flags", 0))
	if hit_fx_flags != 0:
		spawn_enemy_hit_fx(hit_pos, hit_fx_flags, dir)
	var col: Color = fx.get("tint", Color(0.50, 0.85, 1.0, 1.0))
	var style := str(fx.get("splash_style", "droplet_splash"))
	var lod_mul := float(_last_density_lod.get("splash_mul", 1.0))
	var d_mul := float(fx.get("splash_droplet_mul", 1.0)) * lod_mul
	var c_scale := float(fx.get("crown_scale", 1.0))
	var c_col: Color = fx.get("crown_color", col)
	var base := maxf(radius, 4.0)
	var s := _splash_scale(speed, radius)
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var nrm := hit_pos - enemy_pos if enemy_r > 0.0 else -dir
	if nrm.length_squared() < 1.0:
		nrm = -dir
	nrm = nrm.normalized()
	var inward := style == "inward_suction" or style == "spiral_suction"
	var count := clampi(int(round((6.0 + 4.0 * s) * d_mul)), 2, 4 if get_vfx_lod_level() >= 2 else 16)
	if low_cost_mode:
		_spawn_natural_splash(hit_pos, dir, count, base, 320.0 + 330.0 * s, col, false, nrm, 0.0,
			inward, style == "spiral_swirl" or style == "spiral_vortex" or style == "spiral_suction")
	else:
		for i in count:
			var a := (TAU * float(i) / float(count)) + _splash_rng.randf_range(-0.18, 0.18)
			var d := Vector2.from_angle(a)
			var spd := (135.0 + 165.0 * s) * _splash_rng.randf_range(0.65, 1.15)
			var rr := base * _splash_rng.randf_range(0.20, 0.38)
			if inward:
				var start_p := hit_pos + d * (base * 2.1)
				var vel := (-d * 0.85 + Vector2(-d.y, d.x) * (0.45 if style == "spiral_suction" else 0.12)).normalized() * spd * 0.7
				_add_splash_drop(start_p, vel, rr, _splash_rng.randf_range(0.24, 0.42), col, false, nrm, 0.0)
			else:
				_add_splash_drop(hit_pos + d * base * 0.25, d * spd, rr, _splash_rng.randf_range(0.30, 0.54), col, false, nrm, 0.0)
	_add_splash_core(hit_pos, base * (0.85 + 0.22 * s) * clampf(c_scale, 0.85, 1.5), 0.24, col, false, -dir if low_cost_mode else nrm)
	_append_splash_ring({
		"pos": hit_pos,
		"r0": base * 0.45,
		"r1": (base * (2.3 + 1.1 * s) + enemy_r * 0.15) * c_scale,
		"age": 0.0,
		"life": 0.32 if c_scale > 1.4 else 0.26,
		"color": c_col,
		"wall": false,
		"wn": nrm,
		"style": style,
	})
	if style == "meteor_crater" or style == "mushroom_ring":
		_append_splash_ring({
			"pos": hit_pos,
			"r0": base * 0.85,
			"r1": base * (3.6 + 1.4 * s) * c_scale * 0.85,
			"age": 0.0,
			"life": 0.42,
			"color": fx.get("core_color", c_col),
			"wall": false,
			"wn": nrm,
			"style": style,
		})
	splash_enemy_events += 1


## Low-cost water-balloon burst: an irregular directional fan with three size classes.
func _spawn_natural_splash(origin: Vector2, axis: Vector2, count: int, base: float, impulse: float,
		col: Color, wall: bool, wn: Vector2, wd: float, inward: bool = false, swirl: bool = false) -> void:
	axis = axis.normalized() if axis.length_squared() > 0.0001 else Vector2.RIGHT
	var large := 2 + (1 if count >= 9 and _splash_rng.randf() < 0.65 else 0)
	large = mini(large, maxi(1, count - 1))
	var bias := _splash_rng.randf_range(-0.24, 0.24)
	# Shuffle jittered angular sectors so droplets separate without forming a ring.
	var sectors: Array = range(count)
	for k in range(count - 1, 0, -1):
		var j := _splash_rng.randi_range(0, k)
		var tmp: int = sectors[k]
		sectors[k] = sectors[j]
		sectors[j] = tmp
	for i in count:
		var sector := (float(sectors[i]) + _splash_rng.randf_range(0.1, 0.9)) / float(count)
		var tier := 0 if i < large else (1 if i < large + int(ceil(float(count - large) * 0.45)) else 2)
		var size_mul := 0.0
		var speed_mul := 0.0
		var life := 0.0
		var drag := 0.0
		match tier:
			0:
				size_mul = _splash_rng.randf_range(0.42, 0.58)
				speed_mul = _splash_rng.randf_range(0.62, 0.88)
				life = _splash_rng.randf_range(0.52, 0.68)
				drag = _splash_rng.randf_range(5.2, 6.0)
			1:
				size_mul = _splash_rng.randf_range(0.22, 0.34)
				speed_mul = _splash_rng.randf_range(0.85, 1.15)
				life = _splash_rng.randf_range(0.36, 0.51)
				drag = _splash_rng.randf_range(5.8, 6.8)
			2:
				size_mul = _splash_rng.randf_range(0.12, 0.20)
				speed_mul = _splash_rng.randf_range(1.15, 1.45)
				life = _splash_rng.randf_range(0.20, 0.33)
				drag = _splash_rng.randf_range(7.0, 8.5)
		var d := Vector2.ZERO
		var p := origin
		var rr := base * size_mul
		if wall:
			var tang := Vector2(-wn.y, wn.x)
			var spread := clampf(lerpf(-1.40, 1.40, sector) + bias * 0.6, -1.45, 1.45)
			d = wn.rotated(spread)
			p = origin + wn * (rr * 1.1 + 1.0) + tang * _splash_rng.randf_range(-0.35, 0.35) * base
		else:
			# Asymmetric forward fan with occasional wider side splashes.
			var spread := lerpf(-1.30, 1.30, sector) + bias
			if i >= large and _splash_rng.randf() < 0.10:
				spread = signf(spread) * _splash_rng.randf_range(1.55, 2.0)
			d = axis.rotated(spread)
			p = origin + d * base * _splash_rng.randf_range(0.15, 0.40)
		var vel := d * impulse * speed_mul
		if inward:
			var radial := axis.rotated(_splash_rng.randf_range(-PI, PI))
			p = origin + radial * base * _splash_rng.randf_range(1.5, 2.2)
			vel = (-radial + Vector2(-radial.y, radial.x) * (0.45 if swirl else 0.0)).normalized() * impulse * speed_mul * 0.7
		_add_splash_drop(p, vel, rr, life, col, wall, wn, wd)
		var drop: Dictionary = _splashes[-1]
		drop["natural"] = true
		drop["tier"] = tier
		drop["drag"] = drag
		drop["gravity"] = _splash_rng.randf_range(280.0, 400.0)
		drop["last_angle"] = vel.angle()


func _add_splash_drop(pos: Vector2, vel: Vector2, r0: float, life: float, col: Color, wall: bool, wn: Vector2, wd: float) -> void:
	var drop_cap := mini(SPLASH_MAX_DROPS, maxi(4, max_active_splashes))
	if get_vfx_lod_level() >= 2:
		drop_cap = mini(drop_cap, LOD2_MAX_SPLASH_DROPS)
	if _splashes.size() >= drop_cap:
		# Drop the oldest (most faded) droplet to keep the cap.
		var oi := 0
		var ot := -1.0
		for i in _splashes.size():
			var tt: float = float(_splashes[i]["age"]) / maxf(float(_splashes[i]["life"]), 0.01)
			if tt > ot:
				ot = tt
				oi = i
		_splashes.remove_at(oi)
	var st := 1.0 + clampf(vel.length() / 420.0, 0.0, 1.0) * 0.9
	_splashes.append({
		"retro_star": false,
		"retro_phase": fposmod(atan2(vel.y, vel.x), TAU),
		"pos": pos, "vel": vel, "r0": r0, "radius": r0, "stretch": st,
		"age": 0.0, "life": life, "color": col, "wall": wall, "wn": wn, "wd": wd,
	})


func _add_splash_core(pos: Vector2, r0: float, life: float, col: Color, wall: bool, wn: Vector2) -> void:
	var core_cap := maxi(2, max_active_splash_cores)
	if get_vfx_lod_level() >= 2:
		core_cap = mini(core_cap, LOD2_MAX_SPLASH_CORES)
	while _splash_cores.size() >= core_cap:
		_splash_cores.remove_at(0)
	var core := {"pos": pos, "r0": r0, "age": 0.0, "life": life, "color": col,
		"wall": wall, "wn": wn, "tang": Vector2(-wn.y, wn.x)}
	if low_cost_mode:
		core["natural"] = true
		core["life"] = 0.14
		core["flash_life"] = _splash_rng.randf_range(0.09, 0.13)
		core["flash_angle"] = _splash_rng.randf_range(-0.45, 0.45)
	_splash_cores.append(core)


## Wall / obstacle impact: droplets fan out along the wall tangent and rebound a
## little along the inward normal. wn = inward normal (points to the legal side).
func spawn_wall_splash(impact: Vector2, wn: Vector2, wd: float, speed: float, radius: float, col: Color) -> void:
	if wn.length_squared() < 0.0001:
		return
	if not _should_sample_hit_splash():
		return
	wn = wn.normalized()
	var tang := Vector2(-wn.y, wn.x)
	var s := _splash_scale(speed, radius)
	var n := clampi(int(round(7.0 + 5.0 * s)), 3 if get_vfx_lod_level() >= 2 else 8, 4 if get_vfx_lod_level() >= 2 else 20)
	var base := maxf(radius, 4.0)
	var origin := wn * (wd + wall_flush_margin) + tang * impact.dot(tang)
	if low_cost_mode:
		_spawn_natural_splash(origin, wn, n, base, 320.0 + 340.0 * s, col, true, wn, wd)
	else:
		for i in n:
			var side := 1.0 if i % 2 == 0 else -1.0
			var k := float(i / 2) / maxf(float(n / 2 - 1), 1.0) # 0..1 across the fan
			# Elevation above the wall face: shallow runners along the wall → steep rebounds.
			var elev := lerpf(0.12, 1.25, k) + _splash_rng.randf_range(-0.08, 0.08)
			elev = clampf(elev, 0.08, 1.40)
			var dir := (tang * side * cos(elev) + wn * sin(elev)).normalized()
			var spd := (150.0 + 190.0 * s) * _splash_rng.randf_range(0.55, 1.15) * lerpf(1.15, 0.8, k)
			var rr := base * _splash_rng.randf_range(0.20, 0.40) * lerpf(1.0, 1.25, clampf(s - 1.0, 0.0, 1.0))
			var life := _splash_rng.randf_range(0.34, 0.58) * lerpf(1.0, 1.2, clampf(s - 1.0, 0.0, 1.0))
			var p := origin + wn * (rr * 1.1 + 1.0) + tang * side * base * _splash_rng.randf_range(0.2, 0.9)
			_add_splash_drop(p, dir * spd, rr, life, col, true, wn, wd)
	_add_splash_core(origin + wn * base * 0.35, base * (0.9 + 0.25 * s), 0.26, col, true, wn)
	_append_splash_ring({"pos": origin + wn * 2.0, "r0": base * 0.6, "r1": base * (2.2 + 1.1 * s),
		"age": 0.0, "life": 0.30, "color": col, "wall": true, "wn": wn})
	splash_wall_events += 1


## Enemy hit: forward-deflected spray carrying the bullet momentum around the
## target, radial splash droplets and a crisp expanding crown ring.
func spawn_enemy_splash(hit_pos: Vector2, dir: Vector2, speed: float, radius: float, col: Color, enemy_pos: Vector2, enemy_r: float) -> void:
	var cup_fx := _resolve_active_cup_fx()
	if bool(cup_fx.get("has_fx", false)):
		spawn_fx_splash(hit_pos, dir, speed, radius, cup_fx, enemy_pos, enemy_r)
		return
	if not _should_sample_hit_splash():
		return
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var s := _splash_scale(speed, radius)
	var base := maxf(radius, 4.0)
	# Contact normal: from enemy centre toward the incoming bullet.
	var nrm := hit_pos - enemy_pos
	if nrm.length_squared() < 1.0:
		nrm = -dir
	nrm = nrm.normalized()
	var tang := Vector2(-nrm.y, nrm.x)
	var side0 := 1.0 if dir.dot(tang) >= 0.0 else -1.0
	# If the hit is near a wall, keep the spray on the legal side too.
	var wp := _nearest_wall_plane(hit_pos, base * 3.0 + 20.0)
	var has_wall := not wp.is_empty()
	var wn: Vector2 = wp.get("n", Vector2.ZERO)
	var wd: float = float(wp.get("d", 0.0))
	if low_cost_mode:
		var natural_count := clampi(int(round(7.0 + 4.0 * s)), 3 if get_vfx_lod_level() >= 2 else 7, 4 if get_vfx_lod_level() >= 2 else 18)
		_spawn_natural_splash(hit_pos, dir, natural_count, base, 320.0 + 330.0 * s, col, has_wall, wn, wd)
	else:
		# Forward-deflected spray: momentum glances off the target surface to both sides.
		var nf := clampi(int(round(4.0 + 3.0 * s)), 5, 12)
		for i in nf:
			var side := 1.0 if i % 2 == 0 else -1.0
			if side != side0 and _splash_rng.randf() < 0.25:
				side = side0
			var spread := _splash_rng.randf_range(0.35, 1.05)
			var d := (dir.rotated(side * spread) * 0.75 + tang * side * 0.45).normalized()
			var spd := (190.0 + 230.0 * s) * _splash_rng.randf_range(0.6, 1.1)
			var rr := base * _splash_rng.randf_range(0.22, 0.42)
			_add_splash_drop(hit_pos + d * base * 0.3, d * spd, rr, _splash_rng.randf_range(0.36, 0.60), col, has_wall, wn, wd)
		# Radial splash back toward the shooter / sideways.
		var nr := clampi(int(round(4.0 + 2.5 * s)), 4, 10)
		for i in nr:
			var a := _splash_rng.randf_range(-1.35, 1.35)
			var d := nrm.rotated(a)
			var spd := (110.0 + 130.0 * s) * _splash_rng.randf_range(0.6, 1.15)
			var rr := base * _splash_rng.randf_range(0.18, 0.36)
			_add_splash_drop(hit_pos + d * base * 0.25, d * spd, rr, _splash_rng.randf_range(0.32, 0.52), col, has_wall, wn, wd)
	_add_splash_core(hit_pos + nrm * base * 0.2, base * (0.85 + 0.25 * s), 0.22, col, false, -dir if low_cost_mode else nrm)
	_append_splash_ring({"pos": hit_pos, "r0": base * 0.5, "r1": base * (2.4 + 1.2 * s) + enemy_r * 0.15,
		"age": 0.0, "life": 0.28, "color": col, "wall": false, "wn": nrm})
	splash_enemy_events += 1


func _push_off_plane(d: Dictionary, n: Vector2, d0: float, rr: float) -> void:
	var p: Vector2 = d["pos"]
	var v: Vector2 = d["vel"]
	var lim := d0 + wall_flush_margin * 0.5 + rr * 0.55
	var sd := p.dot(n)
	if sd < lim:
		p += n * (lim - sd)
		var vn := v.dot(n)
		if vn < 0.0:
			v -= 1.35 * vn * n ## rebound off the wall normal
			var vt := v - v.dot(n) * n
			v -= vt * 0.10
	d["pos"] = p
	d["vel"] = v


func _constrain_splash_to_walls(d: Dictionary) -> void:
	var rr: float = float(d["radius"]) * float(d.get("stretch", 1.0)) * 1.05
	if bool(d.get("wall", false)):
		_push_off_plane(d, d["wn"], float(d["wd"]), rr)
	for pl in planes:
		_push_off_plane(d, Vector2(pl[0], pl[1]), float(pl[2]), rr)
	for wi in walls.size():
		var w := walls[wi]
		var a := Vector2(w[0], w[1])
		var b := Vector2(w[2], w[3])
		var ab := b - a
		var ln2 := ab.length_squared()
		if ln2 < 0.0001:
			continue
		var p: Vector2 = d["pos"]
		var t := (p - a).dot(ab) / ln2
		var key := "wside_%d" % wi
		var nrm := Vector2(-ab.y, ab.x) / sqrt(ln2)
		var keep_side: float = float(d.get(key, 0.0))
		if keep_side == 0.0:
			var sd0 := (p - a).dot(nrm)
			keep_side = 1.0 if sd0 >= 0.0 else -1.0
			d[key] = keep_side
		if t < -0.05 or t > 1.05:
			continue
		_push_off_plane(d, nrm * keep_side, (nrm * keep_side).dot(a), rr)


func _step_splashes(dt: float) -> void:
	var keep: Array = []
	for d in _splashes:
		d["age"] = float(d["age"]) + dt
		var age := float(d["age"])
		var life := maxf(float(d["life"]), 0.01)
		if age >= life:
			continue
		var v: Vector2 = d["vel"]
		var natural := bool(d.get("natural", false))
		v *= exp(-(float(d["drag"]) if natural else 3.6) * dt) ## air drag
		v += Vector2(0.0, float(d["gravity"]) if natural else 160.0) * dt * clampf(age / life * 1.5, 0.0, 1.0) * 0.6 ## gentle settle
		d["vel"] = v
		d["pos"] = (d["pos"] as Vector2) + v * dt
		if natural and v.length_squared() > 4.0:
			d["last_angle"] = v.angle()
		var t := age / life
		var shrink := clampf((t - (0.45 if natural else 0.25)) / (0.55 if natural else 0.75), 0.0, 1.0)
		shrink = shrink * shrink * (3.0 - 2.0 * shrink)
		d["radius"] = float(d["r0"]) * (1.0 - shrink)
		d["stretch"] = 1.0 + clampf(v.length() / 420.0, 0.0, 1.0) * 0.9
		_constrain_splash_to_walls(d)
		if float(d["radius"]) > 0.4:
			keep.append(d)
	_splashes = keep
	var kc: Array = []
	for c in _splash_cores:
		c["age"] = float(c["age"]) + dt
		if float(c["age"]) < float(c["life"]):
			kc.append(c)
	_splash_cores = kc
	var kr: Array = []
	for r in _splash_rings:
		r["age"] = float(r["age"]) + dt
		if float(r["age"]) < float(r["life"]):
			kr.append(r)
	_splash_rings = kr
	_upload_splash_layer()
	if _splash_fx != null:
		_splash_fx.queue_redraw()


func _splash_skin(dir: Vector2, stretch: float) -> PackedFloat32Array:
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	var a0 := dir.angle()
	var sq := 1.0 / sqrt(stretch) # keep area roughly constant
	for i in SKIN:
		var a := TAU * float(i) / float(SKIN) - a0
		var c := cos(a)
		var sn := sin(a)
		skin[i] = sq / sqrt(c * c / (stretch * stretch) + sn * sn)
	return skin


func _upload_splash_layer() -> void:
	if _splash_rect == null:
		return
	if perspective_overlay_active() or low_cost_mode:
		_splash_rect.visible = false
		return
	if _splashes.is_empty() and _splash_cores.is_empty():
		_splash_rect.visible = false
		_splash_mat.set_shader_parameter("bullet_count", 0)
		return
	var items: Array = []
	for c in _splash_cores:
		var t: float = clampf(float(c["age"]) / float(c["life"]), 0.0, 1.0)
		var rad: float = float(c["r0"]) * lerpf(0.75, 1.25, t) * (1.0 - t * t)
		if rad > 0.5:
			items.append({"pos": c["pos"], "r": rad, "op": 1.0 - t * 0.6, "dir": c.get("tang", Vector2.RIGHT) if bool(c["wall"]) else Vector2.RIGHT,
				"stretch": 1.6 if bool(c["wall"]) else 1.0, "core": true, "color": c["color"]})
	for d in _splashes:
		var v: Vector2 = d["vel"]
		var dd := v.normalized() if v.length_squared() > 1.0 else Vector2.RIGHT
		items.append({"pos": d["pos"], "r": float(d["radius"]), "op": 1.0, "dir": dd, "stretch": float(d["stretch"]), "color": d["color"]})
	if items.is_empty():
		_splash_rect.visible = false
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for it in items:
		var p: Vector2 = it["pos"]
		var rr: float = float(it["r"]) * 4.0 + 24.0
		min_p = min_p.min(p - Vector2(rr, rr))
		max_p = max_p.max(p + Vector2(rr, rr))
	min_p -= Vector2(PAD, PAD) * 0.5
	max_p += Vector2(PAD, PAD) * 0.5
	var size := (max_p - min_p).max(Vector2(64, 64))
	var local_min := to_local(min_p)
	_splash_rect.position = local_min
	_splash_rect.size = size
	_splash_rect.visible = true
	_splash_mat.set_shader_parameter("rect_size", size)
	var pos_r := PackedVector4Array()
	var dir_sq := PackedVector4Array()
	var cols := PackedColorArray()
	var sa := PackedVector4Array()
	var sb := PackedVector4Array()
	var sc := PackedVector4Array()
	var sd := PackedVector4Array()
	for arr in [pos_r, dir_sq, sa, sb, sc, sd]:
		arr.resize(SPLASH_SLOTS)
	cols.resize(SPLASH_SLOTS)
	# Cores first, then largest droplets.
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := bool(a.get("core", false))
		var cb := bool(b.get("core", false))
		if ca != cb:
			return ca
		return float(a["r"]) > float(b["r"]))
	var slot := 0
	var idx := 0
	for it in items:
		if slot >= SPLASH_SLOTS:
			break
		var lp: Vector2 = to_local(it["pos"]) - local_min
		var stretch: float = float(it["stretch"])
		var skin := _splash_skin(it["dir"], stretch)
		# Stored radius is the minor axis scale; shader multiplies skin.
		pos_r[slot] = Vector4(lp.x, lp.y, float(it["r"]), float(it["op"]))
		var dv: Vector2 = it["dir"]
		dir_sq[slot] = Vector4(dv.x, dv.y, 0.0, 0.0)
		cols[slot] = it.get("color", Color(0.38, 0.76, 1.0))
		sa[slot] = Vector4(skin[0], skin[1], skin[2], skin[3])
		sb[slot] = Vector4(skin[4], skin[5], skin[6], skin[7])
		sc[slot] = Vector4(skin[8], skin[9], skin[10], skin[11])
		sd[slot] = Vector4(skin[12], skin[13], skin[14], skin[15])
		slot += 1
		idx += 1
	_splash_mat.set_shader_parameter("bullet_count", slot)
	_splash_mat.set_shader_parameter("bullet_pos_r", pos_r)
	_splash_mat.set_shader_parameter("bullet_dir_sq", dir_sq)
	_splash_mat.set_shader_parameter("bullet_color", cols)
	_splash_mat.set_shader_parameter("bullet_skin_a", sa)
	_splash_mat.set_shader_parameter("bullet_skin_b", sb)
	_splash_mat.set_shader_parameter("bullet_skin_c", sc)
	_splash_mat.set_shader_parameter("bullet_skin_d", sd)


class _SplashFx extends Node2D:
	var field: Node

	func _draw() -> void:
		if field == null:
			return
		for r in field._splash_rings:
			var t: float = clampf(float(r["age"]) / float(r["life"]), 0.0, 1.0)
			var e := 1.0 - pow(1.0 - t, 2.2)
			var rad: float = lerpf(float(r["r0"]), float(r["r1"]), e)
			var a := (1.0 - t) * 0.9
			var col: Color = r["color"]
			var bright := Color(lerpf(col.r, 0.85, 0.6), lerpf(col.g, 0.97, 0.6), lerpf(col.b, 1.0, 0.6), a)
			var p: Vector2 = to_local(field.to_global(r["pos"]))
			var wdt := lerpf(4.0, 1.2, t)
			if bool(r["wall"]):
				var wn: Vector2 = r["wn"]
				var a0 := wn.angle()
				draw_arc(p, rad, a0 - PI * 0.5, a0 + PI * 0.5, 16, bright, wdt, false)
				draw_arc(p, rad * 0.82, a0 - PI * 0.42, a0 + PI * 0.42, 14, Color(col.r, col.g, col.b, a * 0.45), wdt * 0.8, false)
			else:
				draw_arc(p, rad, 0.0, TAU, 22, bright, wdt, false)
				draw_arc(p, rad * 0.84, 0.0, TAU, 18, Color(col.r, col.g, col.b, a * 0.4), wdt * 0.8, false)


# ---------------------------------------------------------------- 3D perspective overlay
## When PerspectiveStage3D covers the 2D world (CanvasLayer layer 1), the 2D liquid
## field below it is hidden. The simulation above keeps running in 2D world space;
## this overlay re-projects its result (bullet skins, burst beads, splash droplets,
## cores and crown rings) through the stage Camera3D onto a CanvasLayer at layer 2,
## above the 3D stage and below the HUD (layer 5).

const OVERLAY_LAYER := 2
const OVERLAY_HEIGHT := 0.28 ## matches the 3D bullet billboard height in PerspectiveStage3D
const OVERLAY_JAC_EPS := 4.0 ## world px step for the local projection Jacobian
const MAX_VISUAL_RADIUS := 44.0 ## hard ceiling so stacked metaball_scale never bloats bullets
const MAX_OVERLAY_ENGINE_FX := 32 ## cap for projected InfiniteFirepowerCombatEngine beams/rings

var _pstage: Node = null
var _if_engine: Node = null
var _active_cup_fx: Dictionary = {}
var _active_cup_sig: String = ""
var _active_cup_id: int = -1
var _cup_swap_count: int = 0
var _cup_flash_timer: float = 0.0
var _ov_layer: CanvasLayer = null
var _ov_root: Node2D = null
var _ov_rect: ColorRect = null
var _ov_mat: ShaderMaterial = null
var _ov_splash_rect: ColorRect = null
var _ov_splash_mat: ShaderMaterial = null
var _ov_fx: Node2D = null
## Debug / test snapshots of the last projected overlay upload (screen space).
var overlay_bullets: Array = [] ## {screen, radius, nose, id}
var overlay_splash_count: int = 0
var overlay_ring_count: int = 0
var overlay_engine_fx_count: int = 0


func set_perspective_stage(stage: Node) -> void:
	if _pstage != null and is_instance_valid(_pstage) and _pstage != stage and _pstage.has_method("clear_ground_fx"):
		_pstage.clear_ground_fx()
	_pstage = stage
	if stage == null:
		if _ov_layer != null:
			_ov_layer.visible = false
		if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
			_fx_batch_ov.scorch_marks_routed_to_3d = false
		return
	_ensure_overlay()


func ground_fx_routed_to_3d() -> bool:
	return _pstage != null and is_instance_valid(_pstage) and _pstage.visible and _pstage.has_method("sync_ground_fx")


func sync_3d_ground_fx() -> void:
	var routed := ground_fx_routed_to_3d()
	if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
		_fx_batch_ov.scorch_marks_routed_to_3d = routed
	if not routed:
		if _pstage != null and is_instance_valid(_pstage) and _pstage.has_method("clear_ground_fx"):
			_pstage.clear_ground_fx()
		return
	var fx_list: Array = _active_if_engine_fx()
	var fx_alpha: float = float(_last_density_lod.get("fx_alpha", 1.0))
	var cap: int = _overlay_engine_fx_cap()
	var scorches: Array = _fx_batch_ov.active_scorch_marks() if (_fx_batch_ov != null and is_instance_valid(_fx_batch_ov)) else []
	var lod_lvl: int = int(_fx_batch_ov.get("_lod_level")) if (_fx_batch_ov != null and is_instance_valid(_fx_batch_ov)) else 0
	var hazards: Array = []
	var tree := get_tree()
	if tree != null:
		hazards = tree.get_nodes_in_group("enemy_hazards")
	_pstage.sync_ground_fx(fx_list, fx_alpha, cap, _fx_time, scorches, hazards, lod_lvl)


func set_if_engine(engine: Node) -> void:
	_if_engine = engine


## Sets the unified liquid FX profile for the currently active cocktail cup.
## Automatically triggers a brief visual refresh shimmer when swapping to a new cup.
func set_cup_liquid_fx(cup_fx: Dictionary, trigger_transition: bool = true) -> void:
	if cup_fx.is_empty():
		clear_cup_liquid_fx()
		return
	var norm := LiquidFxProfile.shared().normalize_cup_fx(cup_fx)
	var new_sig := str(norm.get("cup_signature", ""))
	var new_id := int(norm.get("cup_id", -1))
	var changed := _active_cup_fx.is_empty() or new_sig != _active_cup_sig or (new_id >= 0 and new_id != _active_cup_id)
	_active_cup_fx = norm
	_active_cup_sig = new_sig
	_active_cup_id = new_id
	if changed and trigger_transition:
		_cup_swap_count += 1
		_cup_flash_timer = 0.45


## Compiles a 10-slot cup's ordered card IDs into a unified cup_liquid_fx profile and activates it.
func set_cup_cards(card_ids: Array, cup_id: int = 0, trigger_transition: bool = true) -> Dictionary:
	var compiled := LiquidFxProfile.compile_cup(card_ids, cup_id)
	set_cup_liquid_fx(compiled, trigger_transition)
	return compiled


func get_active_cup_fx() -> Dictionary:
	return _resolve_active_cup_fx()


func clear_cup_liquid_fx() -> void:
	_active_cup_fx = {}
	_active_cup_sig = ""
	_active_cup_id = -1
	_cup_flash_timer = 0.0


func _resolve_active_cup_fx() -> Dictionary:
	var eng := _resolve_if_engine()
	if eng != null:
		var raw_cup: Variant = null
		if eng.has_method("get_cup_liquid_fx"):
			raw_cup = eng.call("get_cup_liquid_fx")
		else:
			raw_cup = eng.get("cup_liquid_fx")
			if not (raw_cup is Dictionary) or (raw_cup as Dictionary).is_empty():
				var prod: Variant = eng.get("current_product")
				if prod is Dictionary and (prod as Dictionary).has("cup_liquid_fx"):
					raw_cup = (prod as Dictionary).get("cup_liquid_fx")
		if raw_cup is Dictionary and not (raw_cup as Dictionary).is_empty():
			var d := raw_cup as Dictionary
			var sig := str(d.get("cup_signature", ""))
			var cid := int(d.get("cup_id", -1))
			if _active_cup_fx.is_empty() or (not sig.is_empty() and sig != _active_cup_sig) or (cid >= 0 and cid != _active_cup_id):
				set_cup_liquid_fx(d, true)
	return _active_cup_fx


func _resolve_if_engine() -> Node:
	if _if_engine != null and is_instance_valid(_if_engine):
		return _if_engine
	_if_engine = null
	var p := get_parent()
	var gp := p.get_parent() if p != null else null
	if gp != null:
		var eng := gp.get_node_or_null("InfiniteFirepowerCombatEngine")
		if eng != null and is_instance_valid(eng):
			_if_engine = eng
			return _if_engine
	if p != null:
		var eng2 := p.get_node_or_null("InfiniteFirepowerCombatEngine")
		if eng2 != null and is_instance_valid(eng2):
			_if_engine = eng2
			return _if_engine
	return null


func _active_if_engine_fx() -> Array:
	var eng := _resolve_if_engine()
	if eng == null:
		return []
	if eng.has_method("get_active_fx"):
		var res: Variant = eng.call("get_active_fx")
		if typeof(res) == TYPE_ARRAY:
			return res as Array
	var raw: Variant = eng.get("_fx_list")
	if typeof(raw) == TYPE_ARRAY:
		return raw as Array
	return []


func _overlay_engine_fx_cap() -> int:
	var tier_cap := maxi(4, int(GameSettings.get_quality_profile().get("max_engine_fx", 10)))
	var cap := mini(MAX_OVERLAY_ENGINE_FX, tier_cap)
	if _last_active_bullets > 60:
		return maxi(4, cap / 2)
	if _last_active_bullets > 36:
		return maxi(5, int(round(float(cap) * 0.75)))
	return cap


func perspective_overlay_active() -> bool:
	if _pstage == null or not is_instance_valid(_pstage):
		return false
	if _pstage is CanvasItem and not (_pstage as CanvasItem).visible:
		return false
	if _pstage is CanvasLayer and not (_pstage as CanvasLayer).visible:
		return false
	return _overlay_camera() != null


func _overlay_camera() -> Camera3D:
	if _pstage == null or not is_instance_valid(_pstage):
		return null
	if _pstage.has_method("camera_3d"):
		return _pstage.call("camera_3d") as Camera3D
	return null


func _overlay_world_scale() -> float:
	if _pstage != null and is_instance_valid(_pstage):
		var v: Variant = _pstage.get("WORLD_SCALE")
		if v != null and (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and float(v) > 0.0:
			return float(v)
	return 0.01


func _make_overlay_material(src: ShaderMaterial) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/bullet_liquid_metaball.gdshader") as Shader
	if src != null:
		for k in ["influence_mul", "refract_px", "edge_aa", "meniscus_w", "specular_pow", "specular_str",
				"body_alpha", "depth_darken", "brightness", "saturation_boost", "glow_str", "rim_str", "bounce_str"]:
			var v: Variant = src.get_shader_parameter(k)
			if v != null:
				m.set_shader_parameter(k, v)
	m.set_shader_parameter("bullet_count", 0)
	return m


func _make_overlay_rect(m: ShaderMaterial) -> ColorRect:
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.material = m
	r.visible = false
	return r


func _ensure_overlay() -> void:
	if _ov_layer != null and is_instance_valid(_ov_layer):
		return
	_ov_layer = CanvasLayer.new()
	_ov_layer.name = "LiquidPerspectiveOverlay"
	_ov_layer.layer = OVERLAY_LAYER
	add_child(_ov_layer)
	_ov_root = Node2D.new()
	_ov_root.name = "OverlayRoot"
	_ov_layer.add_child(_ov_root)
	var bbc := BackBufferCopy.new()
	bbc.name = "OverlayBackBufferCopy"
	bbc.copy_mode = BackBufferCopy.COPY_MODE_DISABLED if low_cost_mode else BackBufferCopy.COPY_MODE_VIEWPORT
	bbc.visible = not low_cost_mode
	_ov_root.add_child(bbc)
	_ov_mat = _make_overlay_material(_mat)
	_ov_rect = _make_overlay_rect(_ov_mat)
	_ov_root.add_child(_ov_rect)
	_ov_splash_mat = _make_overlay_material(_splash_mat if _splash_mat != null else _mat)
	_ov_splash_rect = _make_overlay_rect(_ov_splash_mat)
	_ov_root.add_child(_ov_splash_rect)
	_ov_fx = _OverlaySplashFx.new()
	_ov_fx.field = self
	_ov_root.add_child(_ov_fx)
	if not RenderingServer.frame_pre_draw.is_connected(_hide_stage_bullet_sprites):
		RenderingServer.frame_pre_draw.connect(_hide_stage_bullet_sprites)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_hide_stage_bullet_sprites):
		RenderingServer.frame_pre_draw.disconnect(_hide_stage_bullet_sprites)


## Hide the stage's static bullet billboards while the liquid overlay draws them,
## keeping the 3D ground shadow discs. Done right before draw so it holds no matter
## the process order, and without editing perspective_stage_3d.gd.
func _hide_stage_bullet_sprites() -> void:
	if not perspective_overlay_active():
		return
	var pool: Variant = _pstage.get("_bullet_pool")
	if typeof(pool) != TYPE_ARRAY:
		return
	for bv in pool:
		if bv == null:
			continue
		var spr: Variant = bv.get("sprite")
		if spr is Sprite3D:
			(spr as Sprite3D).visible = false
	_sync_bullet_ground_shadows()


## v3: bullet ground shadows follow the flight squash/stretch and stay light.
## The stage lays out one shadow disc per visible bullet (same child order), so
## mirror that order here and scale the disc on the ground X (screen horizontal)
## and Z (screen vertical) axes by the bullet's own sx / sy. Runs right before
## draw, after the stage has reset each disc to its round base scale.
const LC_BULLET_SHADOW_ALPHA := 0.30 ## was 0.55 on the shared disc material

func _sync_bullet_ground_shadows() -> void:
	if not perspective_overlay_active() or not low_cost_mode:
		return
	var pool: Variant = _pstage.get("_bullet_pool")
	if typeof(pool) != TYPE_ARRAY:
		return
	var host: Node = get_parent()
	if host == null:
		return
	var idx := 0
	for n in host.get_children():
		if not (n is Bullet):
			continue
		var b := n as Bullet
		if not b.visible:
			continue
		if idx >= (pool as Array).size():
			break
		var bv: Variant = (pool as Array)[idx]
		idx += 1
		if bv == null:
			continue
		var sh: Variant = bv.get("shadow")
		if not (sh is MeshInstance3D):
			continue
		var shadow := sh as MeshInstance3D
		var r := maxf(6.0, b.radius)
		var ws: Variant = _pstage.get("WORLD_SCALE")
		var world_scale := float(ws) if typeof(ws) == TYPE_FLOAT else 1.0
		var base := (r * 1.8) * world_scale
		var sx := 1.0
		var sy := 1.0
		var st: Dictionary = _vis.get(b.get_instance_id(), {})
		var shape: Variant = st.get("shape", null)
		if shape is Dictionary:
			sx = float((shape as Dictionary).get("sx", 1.0))
			sy = float((shape as Dictionary).get("sy", 1.0))
		var lift_px := maxf(0.0, float(b.get_meta("visual_y_offset"))) if b.has_meta("visual_y_offset") else 0.0
		var lift_s := lerpf(1.0, 0.42, clampf(lift_px / 220.0, 0.0, 1.0)) if lift_px > 0.5 else 1.0
		shadow.scale = Vector3(base * sx * lift_s, 1.0, base * sy * lift_s)
		var mat := shadow.material_override as StandardMaterial3D
		if mat != null and not is_equal_approx(mat.albedo_color.a, LC_BULLET_SHADOW_ALPHA):
			var c := mat.albedo_color
			c.a = LC_BULLET_SHADOW_ALPHA
			mat.albedo_color = c


## SubViewport pixels -> root viewport (canvas) pixels, in case the stage's
## SubViewport is stretched by its container.
func _overlay_vp_to_screen() -> Transform2D:
	var t := Transform2D.IDENTITY
	if _pstage == null or not is_instance_valid(_pstage):
		return t
	var vp: Variant = _pstage.get("_viewport")
	var ct: Variant = _pstage.get("_container")
	if vp is SubViewport and ct is Control:
		var vs := Vector2((vp as SubViewport).size)
		var cs := (ct as Control).size
		if vs.x > 0.0 and vs.y > 0.0:
			t = Transform2D(0.0, cs / vs, 0.0, (ct as Control).global_position)
	return t


func _world_to_3d(p: Vector2) -> Vector3:
	var s := _overlay_world_scale()
	return Vector3(p.x * s, OVERLAY_HEIGHT, p.y * s)


var _proj_frame_active: bool = false
var _proj_cam: Camera3D = null
var _proj_world_scale: float = 0.01
var _proj_vp_to_scr: Transform2D = Transform2D.IDENTITY
var _proj_cull_active: bool = false
var _proj_cull_rect: Rect2 = Rect2()
const SCREEN_CULL_MARGIN := 80.0
var _frame_cup_active: bool = false
var _frame_cup_fx: Dictionary = {}
var _frame_cup_key: String = ""
var _frame_palette_rgba: int = 0
var _frame_fx_by_id: Dictionary = {}


func _begin_proj_frame() -> void:
	_proj_cam = _overlay_camera()
	_proj_world_scale = _overlay_world_scale()
	_proj_vp_to_scr = _overlay_vp_to_screen()
	var has_live_actor := (_if_engine != null) or (_pstage != null and _pstage.get("player") != null)
	var vr := get_viewport_rect()
	if has_live_actor and vr.size.x > 64.0 and vr.size.y > 64.0:
		_proj_cull_rect = vr.grow(SCREEN_CULL_MARGIN)
		_proj_cull_active = true
	else:
		_proj_cull_active = false
	_proj_frame_active = true


func _end_proj_frame() -> void:
	_proj_frame_active = false
	_proj_cam = null


func _begin_cup_fx_frame() -> void:
	_frame_cup_fx = {}
	_frame_cup_key = ""
	if has_method("_resolve_active_cup_fx"):
		var cv: Variant = call("_resolve_active_cup_fx")
		if cv is Dictionary:
			_frame_cup_fx = cv
			_frame_cup_key = "|u" + str(_frame_cup_fx.get("cup_signature", "")) + ":" + str(_frame_cup_fx.get("cup_id", ""))
	_frame_palette_rgba = IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON).to_rgba32()
	_frame_cup_active = true


func _end_cup_fx_frame() -> void:
	_frame_cup_active = false


## Zero-allocation fast projection using the per-frame cached camera & transform.
## Returns Vector2(NAN, NAN) when camera is missing or point is behind camera.
func _fast_project_screen(p: Vector2, y_px: float = 0.0) -> Vector2:
	var cam := _proj_cam if _proj_frame_active else _overlay_camera()
	if cam == null:
		return Vector2(NAN, NAN)
	var s := _proj_world_scale if _proj_frame_active else _overlay_world_scale()
	var p3 := Vector3(p.x * s, OVERLAY_HEIGHT + y_px * s, p.y * s)
	if cam.is_position_behind(p3):
		return Vector2(NAN, NAN)
	var xform := _proj_vp_to_scr if _proj_frame_active else _overlay_vp_to_screen()
	return xform * cam.unproject_position(p3)


## Single-unproject isotropic screen scale for small splashes & drops (50% fewer projections).
func _fast_iso_scale_from_screen(p: Vector2, s0: Vector2) -> float:
	var cam := _proj_cam if _proj_frame_active else _overlay_camera()
	if cam == null:
		return 1.0
	var s := _proj_world_scale if _proj_frame_active else _overlay_world_scale()
	var xform := _proj_vp_to_scr if _proj_frame_active else _overlay_vp_to_screen()
	var p3x := Vector3((p.x + OVERLAY_JAC_EPS) * s, OVERLAY_HEIGHT, p.y * s)
	if cam.is_position_behind(p3x):
		return 1.0
	var sx: Vector2 = xform * cam.unproject_position(p3x)
	return maxf(0.15, (sx - s0).length() / OVERLAY_JAC_EPS)


## Zero-allocation fast Jacobian reusing the already-projected center screen point s0.
func _fast_jacobian_from_screen(p: Vector2, s0: Vector2, y_px: float = 0.0) -> Transform2D:
	var cam := _proj_cam if _proj_frame_active else _overlay_camera()
	if cam == null:
		return Transform2D.IDENTITY
	var s := _proj_world_scale if _proj_frame_active else _overlay_world_scale()
	var xform := _proj_vp_to_scr if _proj_frame_active else _overlay_vp_to_screen()
	var px := p.x * s
	var py := p.y * s
	var hy := OVERLAY_HEIGHT + y_px * s
	var eps_s := OVERLAY_JAC_EPS * s
	var p3x := Vector3(px + eps_s, hy, py)
	var p3y := Vector3(px, hy, py + eps_s)
	if cam.is_position_behind(p3x) or cam.is_position_behind(p3y):
		return Transform2D.IDENTITY
	var sx: Vector2 = xform * cam.unproject_position(p3x)
	var sy: Vector2 = xform * cam.unproject_position(p3y)
	var inv_eps := 1.0 / OVERLAY_JAC_EPS
	return Transform2D((sx - s0) * inv_eps, (sy - s0) * inv_eps, Vector2.ZERO)


## Project a 2D world point to overlay screen px. Returns {"ok", "behind", "screen"}.
func project_world_to_overlay(p: Vector2) -> Dictionary:
	var cam := _proj_cam if _proj_frame_active else _overlay_camera()
	if cam == null:
		return {"ok": false, "behind": false, "screen": Vector2.ZERO}
	var s := _proj_world_scale if _proj_frame_active else _overlay_world_scale()
	var p3 := Vector3(p.x * s, OVERLAY_HEIGHT, p.y * s)
	if cam.is_position_behind(p3):
		return {"ok": false, "behind": true, "screen": Vector2.ZERO}
	var xform := _proj_vp_to_scr if _proj_frame_active else _overlay_vp_to_screen()
	var scr: Vector2 = xform * cam.unproject_position(p3)
	return {"ok": true, "behind": false, "screen": scr}


## Local affine map from world offsets (px) to overlay screen offsets (px).
func overlay_jacobian(p: Vector2) -> Transform2D:
	var s0 := _fast_project_screen(p)
	if is_nan(s0.x):
		return Transform2D.IDENTITY
	return _fast_jacobian_from_screen(p, s0)


func _skin_lookup(skin: PackedFloat32Array, ang: float) -> float:
	if skin.size() != SKIN:
		return 1.0
	var u := ang / TAU_F_LOCAL
	u = u - floorf(u)
	var ft := u * float(SKIN)
	var i0 := int(floorf(ft)) % SKIN
	var f := ft - floorf(ft)
	var rm := skin[(i0 - 1 + SKIN) % SKIN]
	var r0 := skin[i0]
	var r1 := skin[(i0 + 1) % SKIN]
	var r2 := skin[(i0 + 2) % SKIN]
	var d0 := 0.5 * (r1 - rm)
	var d1 := 0.5 * (r2 - r0)
	var f2 := f * f
	var f3 := f2 * f
	return (2.0 * f3 - 3.0 * f2 + 1.0) * r0 + (f3 - 2.0 * f2 + f) * d0 \
		+ (-2.0 * f3 + 3.0 * f2) * r1 + (f3 - f2) * d1


const TAU_F_LOCAL := 6.28318530718


## Re-sample a world-space polar skin into screen space under the local projection
## Jacobian, so foreshortening and the perspective flight direction are preserved.
## Returns {"radius": stored screen radius, "skin": PackedFloat32Array}.
func _project_skin(p: Vector2, radius: float, skin: PackedFloat32Array, j: Transform2D) -> Dictionary:
	var det := j.x.x * j.y.y - j.y.x * j.x.y
	if absf(det) < 0.000001:
		return {"radius": radius, "skin": skin}
	var inv := j.affine_inverse()
	var base := radius * sqrt(absf(det))
	var out := PackedFloat32Array()
	out.resize(SKIN)
	for i in SKIN:
		var th := float(i) / float(SKIN) * TAU
		var sd := Vector2(cos(th), sin(th))
		var wd: Vector2 = inv.basis_xform(sd)
		var wl := wd.length()
		if wl < 0.000001:
			out[i] = 1.0
			continue
		var sw := _skin_lookup(skin, wd.angle())
		var screen_r := radius * sw / wl
		out[i] = clampf(screen_r / maxf(base, 0.0001), 0.05, 6.0)
	return {"radius": base, "skin": out}


func _pack_skin(arr: PackedVector4Array, slot: int, skin: PackedFloat32Array) -> Array:
	return [
		Vector4(skin[0], skin[1], skin[2], skin[3]),
		Vector4(skin[4], skin[5], skin[6], skin[7]),
		Vector4(skin[8], skin[9], skin[10], skin[11]),
		Vector4(skin[12], skin[13], skin[14], skin[15]),
	]


func _upload_overlay_items(rect: ColorRect, mat: ShaderMaterial, items: Array, max_slots: int) -> void:
	if rect == null or mat == null:
		return
	if items.is_empty():
		rect.visible = false
		mat.set_shader_parameter("bullet_count", 0)
		return
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for it in items:
		var p: Vector2 = it["screen"]
		var rr: float = float(it["radius"]) * 4.0 + 32.0
		min_p = min_p.min(p - Vector2(rr, rr))
		max_p = max_p.max(p + Vector2(rr, rr))
	var size := (max_p - min_p).max(Vector2(64, 64))
	rect.position = min_p
	rect.size = size
	rect.visible = true
	mat.set_shader_parameter("rect_size", size)
	var pos_r := PackedVector4Array()
	var dir_sq := PackedVector4Array()
	var cols := PackedColorArray()
	var sa := PackedVector4Array()
	var sb := PackedVector4Array()
	var sc := PackedVector4Array()
	var sd := PackedVector4Array()
	for arr in [pos_r, dir_sq, sa, sb, sc, sd]:
		arr.resize(max_slots)
	cols.resize(max_slots)
	var slot := 0
	for it in items:
		if slot >= max_slots:
			break
		var lp: Vector2 = (it["screen"] as Vector2) - min_p
		pos_r[slot] = Vector4(lp.x, lp.y, float(it["radius"]), float(it["opacity"]))
		var dv: Vector2 = it["dir"]
		dir_sq[slot] = Vector4(dv.x, dv.y, 0.0, 0.0)
		cols[slot] = it["color"]
		var skin: PackedFloat32Array = it["skin"]
		var pk := _pack_skin(sa, slot, skin)
		sa[slot] = pk[0]
		sb[slot] = pk[1]
		sc[slot] = pk[2]
		sd[slot] = pk[3]
		slot += 1
	mat.set_shader_parameter("bullet_count", slot)
	mat.set_shader_parameter("bullet_pos_r", pos_r)
	mat.set_shader_parameter("bullet_dir_sq", dir_sq)
	mat.set_shader_parameter("bullet_color", cols)
	mat.set_shader_parameter("bullet_skin_a", sa)
	mat.set_shader_parameter("bullet_skin_b", sb)
	mat.set_shader_parameter("bullet_skin_c", sc)
	mat.set_shader_parameter("bullet_skin_d", sd)


func _screen_dir(j: Transform2D, d: Vector2) -> Vector2:
	var v: Vector2 = j.basis_xform(d)
	return v.normalized() if v.length_squared() > 0.000001 else Vector2.RIGHT


func _update_perspective_overlay() -> void:
	if _pstage == null:
		return
	if low_cost_mode:
		_update_overlay_low_cost()
		return
	if not perspective_overlay_active():
		if _ov_layer != null:
			_ov_layer.visible = false
		return
	_ensure_overlay()
	_ov_layer.visible = true
	overlay_bullets = []

	# --- bullets + burst beads (priority-culled + LiquidFxProfile + density LOD) ---
	var items: Array = []
	_overlay_fx_auras = []
	_overlay_fx_tethers = []
	var active_cup_3d := _resolve_active_cup_fx()
	var candidates: Array = []
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if not (c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight()):
				continue
			var b := c as Bullet
			if b.has_meta("liquid_absorbed"):
				continue
			var wp := b.global_position
			var pr := project_world_to_overlay(wp)
			if not bool(pr["ok"]):
				continue
			var fx := LiquidFxProfile.resolve_bullet(b, active_cup_3d)
			var pri := float(fx["metaball_scale"])
			var sfx: Array = fx["special_fx"]
			if sfx.has("ultimate"):
				pri += 4.0
			if sfx.has("vortex"):
				pri += 2.5
			if sfx.has("tether") or sfx.has("nova"):
				pri += 1.2
			candidates.append({"b": b, "wp": wp, "pr": pr, "fx": fx, "pri": pri})
	_last_active_bullets = candidates.size()
	_last_density_lod = density_lod(_last_active_bullets)
	var lod_r: float = float(_last_density_lod["radius_mul"])
	var lod_a: float = float(_last_density_lod["opacity_mul"])
	var aura_cap := maxi(1, max_active_fx_auras)
	var tether_cap := maxi(0, max_active_tethers)
	var splash_cap := SPLASH_SLOTS
	if _last_active_bullets > 60:
		aura_cap = mini(aura_cap, 12)
		tether_cap = mini(tether_cap, 8)
		splash_cap = mini(splash_cap, 24)
	elif _last_active_bullets > 36:
		aura_cap = mini(aura_cap, 18)
		tether_cap = mini(tether_cap, 12)
		splash_cap = mini(splash_cap, 36)
	if candidates.size() > MAX_BULLETS:
		candidates.sort_custom(func(a: Dictionary, d: Dictionary) -> bool:
			return float(a["pri"]) > float(d["pri"]))
	var tether_nodes: Array = []
	for ci in mini(candidates.size(), MAX_BULLETS):
		var cand: Dictionary = candidates[ci]
		var b: Bullet = cand["b"]
		var wp: Vector2 = cand["wp"]
		var pr: Dictionary = cand["pr"]
		var fx: Dictionary = cand["fx"]
		var dir := b.velocity
		var skin := _circle_skin()
		if _vis.has(b.get_instance_id()):
			var st: Dictionary = _vis[b.get_instance_id()]
			dir = st.get("dir", dir)
			skin = st.get("skin", skin)
		skin = _apply_fx_skin(skin, fx, b.get_instance_id())
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		dir = dir.normalized()
		var vis_r := b.liquid_visual_radius()
		if _vis.has(b.get_instance_id()):
			var blob: SlimeBlobSim = _vis[b.get_instance_id()].get("blob")
			if blob != null and is_instance_valid(blob):
				vis_r = maxf(vis_r, blob.approx_radius() * 0.92)
		vis_r = clampf(vis_r * float(fx["metaball_scale"]) * lod_r, 3.0, MAX_VISUAL_RADIUS)
		var j := overlay_jacobian(wp)
		var ps := _project_skin(wp, vis_r, skin, j)
		var sdir := _screen_dir(j, dir)
		var op := clampf(b.liquid_opacity() * float(fx["opacity_mul"]) * lod_a, 0.08, 1.0)
		items.append({"screen": pr["screen"], "radius": ps["radius"], "opacity": op,
			"dir": sdir, "skin": ps["skin"], "color": fx["tint"]})
		overlay_bullets.append({"screen": pr["screen"], "radius": ps["radius"], "nose": sdir,
			"id": b.get_instance_id(), "world": wp, "fx": fx})
		if bool(fx["has_fx"]):
			var sfx2: Array = fx["special_fx"]
			var st_name := str(fx["surface_style"])
			if _overlay_fx_auras.size() < aura_cap:
				if not sfx2.is_empty() or st_name != "glossy":
					_overlay_fx_auras.append({
						"world": wp,
						"screen": pr["screen"],
						"world_r": vis_r,
						"screen_r": ps["radius"],
						"style": st_name,
						"special": sfx2,
						"tint": fx["tint"],
						"core": fx["core_color"],
						"rim": fx["rim_color"],
						"rarity": fx["rarity_max"],
						"seed": b.get_instance_id(),
					})
			if sfx2.has("tether"):
				tether_nodes.append({"world": wp, "screen": pr["screen"], "color": fx["rim_color"], "core": fx["core_color"]})
	_last_rendered_metaballs = items.size()
	# Build capped plasma/electric tether pairs between nearby tether-enabled bullets
	var max_teth := tether_cap
	var max_d2 := tether_max_dist * tether_max_dist
	for i in tether_nodes.size():
		if _overlay_fx_tethers.size() >= max_teth:
			break
		var a_n: Dictionary = tether_nodes[i]
		for k in range(i + 1, tether_nodes.size()):
			if _overlay_fx_tethers.size() >= max_teth:
				break
			var b_n: Dictionary = tether_nodes[k]
			var d2: float = (a_n["world"] as Vector2).distance_squared_to(b_n["world"] as Vector2)
			if d2 <= max_d2 and d2 > 16.0:
				_overlay_fx_tethers.append({
					"a": a_n["screen"],
					"b": b_n["screen"],
					"color": a_n["color"],
					"core": a_n["core"],
					"frac": 1.0 - sqrt(d2) / tether_max_dist,
				})
	var drop_order: Array = []
	for i in _drops.size():
		drop_order.append(i)
	drop_order.sort_custom(func(a: int, c: int) -> bool:
		return _drop_radius(_drops[a]) > _drop_radius(_drops[c]))
	for di in drop_order:
		if items.size() >= MAX_BULLETS:
			break
		var d: Dictionary = _drops[di]
		var dc := to_global(_drop_center(d))
		var pr2 := project_world_to_overlay(dc)
		if not bool(pr2["ok"]):
			continue
		var dd: Vector2 = d.get("dir", Vector2.RIGHT)
		dd = dd.normalized() if dd.length_squared() > 0.0001 else Vector2.RIGHT
		var j2 := overlay_jacobian(dc)
		var ps2 := _project_skin(dc, _drop_radius(d), _drop_skin(d), j2)
		items.append({"screen": pr2["screen"], "radius": ps2["radius"], "opacity": float(d.get("opacity", 1.0)),
			"dir": _screen_dir(j2, dd), "skin": ps2["skin"], "color": d["color"]})
	_upload_overlay_items(_ov_rect, _ov_mat, items, MAX_BULLETS)

	# --- splash cores + droplets ---
	var sitems: Array = []
	for c in _splash_cores:
		var t: float = clampf(float(c["age"]) / float(c["life"]), 0.0, 1.0)
		var rad: float = float(c["r0"]) * lerpf(0.75, 1.25, t) * (1.0 - t * t)
		if rad <= 0.5:
			continue
		var cp: Vector2 = c["pos"]
		var prc := project_world_to_overlay(cp)
		if not bool(prc["ok"]):
			continue
		var cd: Vector2 = c.get("tang", Vector2.RIGHT) if bool(c["wall"]) else Vector2.RIGHT
		var jc := overlay_jacobian(cp)
		var psc := _project_skin(cp, rad, _splash_skin(cd, 1.6 if bool(c["wall"]) else 1.0), jc)
		sitems.append({"screen": prc["screen"], "radius": psc["radius"], "opacity": 1.0 - t * 0.6,
			"dir": _screen_dir(jc, cd), "skin": psc["skin"], "color": c["color"], "core": true})
	var max_splash_candidates := splash_cap * 2
	for d2 in _splashes:
		if sitems.size() >= max_splash_candidates:
			break
		var sp: Vector2 = d2["pos"]
		var prs := project_world_to_overlay(sp)
		if not bool(prs["ok"]):
			continue
		var v: Vector2 = d2["vel"]
		var sd2 := v.normalized() if v.length_squared() > 1.0 else Vector2.RIGHT
		var js := overlay_jacobian(sp)
		var pss := _project_skin(sp, float(d2["radius"]), _splash_skin(sd2, float(d2["stretch"])), js)
		sitems.append({"screen": prs["screen"], "radius": pss["radius"], "opacity": 1.0,
			"dir": _screen_dir(js, sd2), "skin": pss["skin"], "color": d2["color"], "core": false})
	sitems.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := bool(a.get("core", false))
		var cb := bool(b.get("core", false))
		if ca != cb:
			return ca
		return float(a["radius"]) > float(b["radius"]))
	overlay_splash_count = mini(sitems.size(), splash_cap)
	_upload_overlay_items(_ov_splash_rect, _ov_splash_mat, sitems, splash_cap)
	overlay_ring_count = _splash_rings.size()
	overlay_engine_fx_count = mini(_active_if_engine_fx().size(), _overlay_engine_fx_cap())
	sync_3d_ground_fx()
	if _ov_fx != null:
		_ov_fx.queue_redraw()
	_hide_stage_bullet_sprites()


## Single-draw-call triangle-array batched overlay for world-projected semantic VFX,
## enemy hazards, tethers, auras, projectiles, and splash rings.
## Zero antialiased=true, zero generic hollow circles, real-time world reprojection + off-screen culling.
class _OverlaySplashFx extends Node2D:
	const C_INK := Color(0.0, 0.0, 0.0, 1.0)
	const C_WHITE := Color(1.0, 1.0, 1.0, 1.0)
	const C_CRIMSON := Color(1.0, 0.102, 0.220, 1.0)
	const C_MINT := Color(0.565, 0.976, 0.894, 1.0)
	const C_TOXIC := Color(0.647, 1.0, 0.459, 1.0)
	const PRINT_BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

	var field: Node
	var _fuse_draw_duration: float = 0.8
	var _tri_pts := PackedVector2Array()
	var _tri_cols := PackedColorArray()
	var _tri_idx := PackedInt32Array()
	var _deferred_labels: Array = []
	var last_draw_call_estimate: int = 0
	var last_tri_count: int = 0

	func _draw() -> void:
		last_draw_call_estimate = 0
		last_tri_count = 0
		if field == null or not field.perspective_overlay_active():
			return
		_tri_pts.clear()
		_tri_cols.clear()
		_tri_idx.clear()
		_deferred_labels.clear()

		var vr := get_viewport_rect()
		var cull_on := vr.size.x > 64.0 and vr.size.y > 64.0
		var cull_rect := vr.grow(120.0) if cull_on else Rect2()

		_draw_enemy_hazards(cull_on, cull_rect)
		_draw_if_engine_fx(cull_on, cull_rect)
		_draw_fx_tethers()
		_draw_fx_auras()
		_draw_enemy_projectiles(cull_on, cull_rect)
		_draw_splash_rings(cull_on, cull_rect)

		if not _tri_idx.is_empty():
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _tri_idx, _tri_pts, _tri_cols)
			last_draw_call_estimate += 1
			last_tri_count = _tri_idx.size() / 3
		for lbl in _deferred_labels:
			draw_string(lbl["font"], lbl["pos"], lbl["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, int(lbl["fs"]), lbl["col"])
			last_draw_call_estimate += 1

	# --------------------------------------------------------- triangle batchers
	func _b_quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
		if col.a <= 0.004:
			return
		var base := _tri_pts.size()
		_tri_pts.append(a)
		_tri_pts.append(b)
		_tri_pts.append(c)
		_tri_pts.append(d)
		_tri_cols.append(col)
		_tri_cols.append(col)
		_tri_cols.append(col)
		_tri_cols.append(col)
		_tri_idx.append(base)
		_tri_idx.append(base + 1)
		_tri_idx.append(base + 2)
		_tri_idx.append(base)
		_tri_idx.append(base + 2)
		_tri_idx.append(base + 3)

	func _b_rect(r: Rect2, col: Color) -> void:
		if col.a <= 0.004:
			return
		var p := r.position
		var s := r.size
		_b_quad(p, Vector2(p.x + s.x, p.y), p + s, Vector2(p.x, p.y + s.y), col)

	func _b_tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
		if col.a <= 0.004:
			return
		var base := _tri_pts.size()
		_tri_pts.append(a)
		_tri_pts.append(b)
		_tri_pts.append(c)
		_tri_cols.append(col)
		_tri_cols.append(col)
		_tri_cols.append(col)
		_tri_idx.append(base)
		_tri_idx.append(base + 1)
		_tri_idx.append(base + 2)

	func _b_line(a: Vector2, b: Vector2, col: Color, width: float) -> void:
		if col.a <= 0.004:
			return
		var d := b - a
		var lsq := d.length_squared()
		if lsq < 0.0001:
			return
		var inv_l := maxf(width, 0.8) * 0.5 / sqrt(lsq)
		var n := Vector2(-d.y * inv_l, d.x * inv_l)
		_b_quad(a + n, b + n, b - n, a - n, col)

	func _b_polyline(pts: PackedVector2Array, col: Color, width: float) -> void:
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
			_b_quad(a + perp, b + perp, b - perp, a - perp, col)

	func _b_polygon(pts: PackedVector2Array, col: Color) -> void:
		var n := pts.size()
		if n < 3 or col.a <= 0.004:
			return
		var base := _tri_pts.size()
		for i in range(n):
			_tri_pts.append(pts[i])
			_tri_cols.append(col)
		for i in range(1, n - 1):
			_tri_idx.append(base)
			_tri_idx.append(base + i)
			_tri_idx.append(base + i + 1)

	func _b_fan(center: Vector2, rim: PackedVector2Array, col: Color) -> void:
		var n := rim.size()
		if n < 2 or col.a <= 0.004:
			return
		var base := _tri_pts.size()
		_tri_pts.append(center)
		_tri_cols.append(col)
		for i in range(n):
			_tri_pts.append(rim[i])
			_tri_cols.append(col)
		for i in range(n - 1):
			_tri_idx.append(base)
			_tri_idx.append(base + 1 + i)
			_tri_idx.append(base + 2 + i)

	func _b_circle(center: Vector2, radius: float, col: Color, segs: int = 12) -> void:
		if radius <= 0.2 or col.a <= 0.004:
			return
		var s := maxi(6, segs)
		var base := _tri_pts.size()
		_tri_pts.append(center)
		_tri_cols.append(col)
		var step := TAU / float(s)
		for i in range(s):
			var a := float(i) * step
			_tri_pts.append(center + Vector2(cos(a) * radius, sin(a) * radius))
			_tri_cols.append(col)
		for i in range(s):
			_tri_idx.append(base)
			_tri_idx.append(base + 1 + i)
			_tri_idx.append(base + 1 + ((i + 1) % s))

	func _b_arc_screen(center: Vector2, radius: float, a0: float, a1: float, segs: int, col: Color, width: float) -> void:
		if radius <= 0.2 or col.a <= 0.004:
			return
		var s := maxi(4, segs)
		var hw := maxf(width, 0.8) * 0.5
		var r_in := maxf(0.1, radius - hw)
		var r_out := radius + hw
		var base := _tri_pts.size()
		var step := (a1 - a0) / float(s)
		for i in range(s + 1):
			var a := a0 + float(i) * step
			var ca := cos(a)
			var sa := sin(a)
			_tri_pts.append(center + Vector2(ca * r_in, sa * r_in))
			_tri_pts.append(center + Vector2(ca * r_out, sa * r_out))
			_tri_cols.append(col)
			_tri_cols.append(col)
		for i in range(s):
			var v := base + i * 2
			_tri_idx.append(v)
			_tri_idx.append(v + 1)
			_tri_idx.append(v + 3)
			_tri_idx.append(v)
			_tri_idx.append(v + 3)
			_tri_idx.append(v + 2)

	func _b_star_screen(center: Vector2, r_outer: float, r_inner: float, spikes: int, rot: float, col: Color) -> void:
		if r_outer <= 0.4 or col.a <= 0.004:
			return
		var rim := PackedVector2Array()
		var total := spikes * 2
		for i in range(total + 1):
			var a := rot + float(i % total) * (TAU / float(total))
			var rr := r_outer if (i % 2 == 0) else r_inner
			rim.append(center + Vector2(cos(a) * rr, sin(a) * rr))
		_b_fan(center, rim, col)

	func _proj(wp: Vector2) -> Dictionary:
		return field.project_world_to_overlay(wp)

	func _arc(c: Vector2, rad: float, a0: float, a1: float, n: int, col: Color, wdt: float) -> void:
		if col.a <= 0.004:
			return
		var pts := PackedVector2Array()
		for i in n + 1:
			var a := lerpf(a0, a1, float(i) / float(n))
			var pr: Dictionary = _proj(c + Vector2(cos(a), sin(a)) * rad)
			if not bool(pr["ok"]):
				return
			pts.append(pr["screen"])
		if pts.size() >= 2:
			_b_polyline(pts, col, maxf(wdt, 0.8))

	func _world_polyline(wpts: PackedVector2Array, col: Color, wdt: float) -> void:
		if wpts.size() < 2 or col.a <= 0.004:
			return
		var spts := PackedVector2Array()
		for wp in wpts:
			var pr: Dictionary = _proj(wp)
			if not bool(pr["ok"]):
				return
			spts.append(pr["screen"])
		_b_polyline(spts, col, maxf(wdt, 0.8))

	func _world_fan(wcenter: Vector2, wrim: PackedVector2Array, col: Color) -> void:
		if wrim.size() < 2 or col.a <= 0.004:
			return
		var pc: Dictionary = _proj(wcenter)
		if not bool(pc["ok"]):
			return
		var srim := PackedVector2Array()
		for wp in wrim:
			var pr: Dictionary = _proj(wp)
			if not bool(pr["ok"]):
				return
			srim.append(pr["screen"])
		_b_fan(pc["screen"], srim, col)

	func _world_line(wa: Vector2, wb: Vector2, col: Color, wdt: float) -> void:
		var pa: Dictionary = _proj(wa)
		var pb: Dictionary = _proj(wb)
		if bool(pa["ok"]) and bool(pb["ok"]):
			_b_line(pa["screen"], pb["screen"], col, wdt)

	func _hash01(v: float) -> float:
		return fposmod(sin(v * 12.9898 + 78.233) * 43758.5453, 1.0)

	# --------------------------------------------------------- splash rings
	func _draw_splash_rings(cull_on: bool, cull_rect: Rect2) -> void:
		var ring_cap := 4 if GameSettings.get_quality() == "smooth" else (6 if GameSettings.get_quality() == "standard" else 10)
		var ring_drawn := 0
		var high_density: bool = field._splash_rings.size() > 4
		for r in field._splash_rings:
			if ring_drawn >= ring_cap:
				break
			var c: Vector2 = r["pos"]
			if cull_on:
				var cpr: Dictionary = _proj(c)
				if not bool(cpr["ok"]) or not cull_rect.has_point(cpr["screen"]):
					continue
			ring_drawn += 1
			var t: float = clampf(float(r["age"]) / float(r["life"]), 0.0, 1.0)
			var e := 1.0 - pow(1.0 - t, 2.2)
			var rad: float = lerpf(float(r["r0"]), float(r["r1"]), e)
			var a := (1.0 - t) * 0.9
			var col: Color = r["color"]
			var bright := Color(lerpf(col.r, 0.85, 0.6), lerpf(col.g, 0.97, 0.6), lerpf(col.b, 1.0, 0.6), a)
			var faint := Color(col.r, col.g, col.b, a * 0.45)
			var wdt := lerpf(4.0, 1.2, t)
			var j: Transform2D = field.overlay_jacobian(c)
			var wscale := sqrt(absf(j.x.x * j.y.y - j.y.x * j.x.y))
			wdt *= maxf(wscale, 0.05)
			var segs := 16 if high_density else 24
			if bool(r["wall"]):
				var a0: float = (r["wn"] as Vector2).angle()
				_arc(c, rad, a0 - PI * 0.5, a0 + PI * 0.5, segs, bright, wdt)
				if not high_density:
					_arc(c, rad * 0.82, a0 - PI * 0.42, a0 + PI * 0.42, 14, faint, wdt * 0.8)
			else:
				# Broken splash arcs (3 comic ink-water arcs instead of plain solid circle)
				for k in 3:
					var sa := float(k) * (TAU / 3.0) + t * 0.9
					_arc(c, rad, sa, sa + 1.35, 8, bright, wdt)

	# --------------------------------------------------------- tethers & auras
	func _draw_fx_tethers() -> void:
		var fx_alpha: float = float(field._last_density_lod.get("fx_alpha", 1.0))
		var t_now: float = float(field._fx_time)
		for pair in field._overlay_fx_tethers:
			var a: Vector2 = pair["a"]
			var b: Vector2 = pair["b"]
			var frac: float = clampf(float(pair["frac"]), 0.15, 1.0)
			var col: Color = pair["color"]
			var core: Color = pair["core"]
			var ab := b - a
			var perp := Vector2(-ab.y, ab.x).normalized()
			var pts := PackedVector2Array()
			var segs := 6
			for i in segs + 1:
				var u := float(i) / float(segs)
				var p := a.lerp(b, u)
				if i > 0 and i < segs:
					var jag := sin(t_now * 26.0 + float(i) * 2.7 + a.x * 0.05) * 5.5 * frac
					p += perp * jag
				pts.append(p)
			_b_polyline(pts, Color(col.r, col.g, col.b, 0.55 * frac * fx_alpha), 4.2)
			_b_polyline(pts, Color(core.r, core.g, core.b, 0.90 * frac * fx_alpha), 1.6)

	func _draw_fx_auras() -> void:
		var fx_alpha: float = float(field._last_density_lod.get("fx_alpha", 1.0))
		var t_now: float = float(field._fx_time)
		var aura_max := 6 if GameSettings.get_quality() == "smooth" else (10 if GameSettings.get_quality() == "standard" else 16)
		var aura_i := 0
		for entry in field._overlay_fx_auras:
			if aura_i >= aura_max:
				break
			aura_i += 1
			var sp: Vector2 = entry["screen"]
			var sr: float = maxf(float(entry["screen_r"]), 4.0)
			var wp: Vector2 = entry["world"]
			var wr: float = maxf(float(entry["world_r"]), 6.0)
			var style: String = str(entry["style"])
			var sfx: Array = entry["special"]
			var tint: Color = entry["tint"]
			var core: Color = entry["core"]
			var rim: Color = entry["rim"]
			var seed_f: float = float(int(entry["seed"]) % 100) * 0.17

			match style:
				"void":
					_b_circle(sp, sr * 0.54, Color(core.r, core.g, core.b, 0.84 * fx_alpha), 10)
					_b_arc_screen(sp, sr * 0.72, 0.0, TAU, 12, Color(rim.r, rim.g, rim.b, 0.72 * fx_alpha), 1.8)
				"boiling":
					for k in 3:
						var ang := t_now * 4.5 + seed_f + float(k) * (TAU / 3.0)
						var ep := sp + Vector2.from_angle(ang) * (sr * 0.92)
						_b_circle(ep, maxf(1.6, sr * 0.14), Color(core.r, core.g, core.b, 0.82 * fx_alpha), 8)
				"frosted":
					var glint := sr * 0.62
					var gc := Color(core.r, core.g, core.b, 0.78 * fx_alpha)
					_b_line(sp - Vector2(glint, 0.0), sp + Vector2(glint, 0.0), gc, 1.5)
					_b_line(sp - Vector2(0.0, glint), sp + Vector2(0.0, glint), gc, 1.5)
				"toxic", "acid":
					for k in 2:
						var ang := -t_now * 3.2 + seed_f + float(k) * PI
						var bp := sp + Vector2.from_angle(ang) * (sr * 0.78)
						_b_arc_screen(bp, maxf(2.0, sr * 0.18), 0.0, TAU, 8, Color(core.r, core.g, core.b, 0.75 * fx_alpha), 1.3)

			if sfx.has("vortex"):
				var vr := wr * 2.05
				for k in 3:
					var a0 := t_now * 5.2 + seed_f + float(k) * (TAU / 3.0)
					_arc(wp, vr * 0.78, a0, a0 + 1.15, 8, Color(0.0, 0.0, 0.0, 0.70 * fx_alpha), 3.0)
					_arc(wp, vr * 0.78, a0, a0 + 1.15, 8, Color(C_MINT.r, C_MINT.g, C_MINT.b, 0.82 * fx_alpha), 1.6)
			if sfx.has("ultimate"):
				var pulse := 1.0 + 0.12 * sin(t_now * 6.0 + seed_f)
				var star := sr * 1.25 * pulse
				_b_star_screen(sp, star, star * 0.28, 4, t_now * 2.0, Color(C_INK.r, C_INK.g, C_INK.b, 0.78 * fx_alpha))
				_b_star_screen(sp, star * 0.78, star * 0.20, 4, t_now * 2.0, Color(C_WHITE.r, C_WHITE.g, C_WHITE.b, 0.90 * fx_alpha))
			elif sfx.has("nova"):
				for k in 4:
					var a0 := float(k) * (PI * 0.5) + t_now * 1.8
					_arc(wp, wr * 1.50, a0, a0 + 0.75, 6, Color(rim.r, rim.g, rim.b, 0.52 * fx_alpha), 2.0)

	# --------------------------------------------------------- enemy hazards & projectiles
	func _draw_enemy_hazards(cull_on: bool, cull_rect: Rect2) -> void:
		if field != null and field.ground_fx_routed_to_3d():
			return
		var tree := get_tree()
		if tree == null:
			return
		var zones := tree.get_nodes_in_group("enemy_hazards")
		for z in zones:
			if not (z is HazardZone and is_instance_valid(z) and (z as HazardZone).visible):
				continue
			var hz := z as HazardZone
			var c := hz.global_position
			if cull_on:
				var pr: Dictionary = _proj(c)
				if not bool(pr["ok"]) or not cull_rect.has_point(pr["screen"]):
					continue
			var r := hz.radius
			var col := hz.tint
			if hz.kind == "fire_ring":
				var half_gap := deg_to_rad(hz.gap_deg * 0.5)
				var a0 := hz.gap_angle_rad + half_gap
				var a1 := hz.gap_angle_rad + TAU - half_gap
				_arc(c, r, a0, a1, 28, Color(0.0, 0.0, 0.0, 0.85), 6.5)
				_arc(c, r, a0, a1, 28, Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, 0.92), 4.2)
				if hz.inner_radius > 4.0:
					_arc(c, hz.inner_radius, a0, a1, 20, Color(C_WHITE.r, C_WHITE.g, C_WHITE.b, 0.75), 2.2)
			else:
				_draw_semantic_element_pool(c, r, 0.35, "poison" if col.g > col.r else "fire", col, 0.88, 0.9)

	func _draw_enemy_projectiles(cull_on: bool, cull_rect: Rect2) -> void:
		var tree := get_tree()
		if tree == null:
			return
		var projs := tree.get_nodes_in_group("enemy_projectiles")
		for p in projs:
			if not (p is EnemyProjectile and is_instance_valid(p) and (p as EnemyProjectile).visible):
				continue
			var ep := p as EnemyProjectile
			var pr: Dictionary = _proj(ep.global_position)
			if not bool(pr["ok"]):
				continue
			var sp: Vector2 = pr["screen"]
			if cull_on and not cull_rect.has_point(sp):
				continue
			var j: Transform2D = field.overlay_jacobian(ep.global_position)
			var sc := sqrt(absf(j.x.x * j.y.y - j.y.x * j.x.y))
			var sr := maxf(3.5, ep.radius * maxf(sc, 0.25))
			var col := ep.tint
			_b_circle(sp, sr * 1.25, Color(0.0, 0.0, 0.0, 0.82), 10)
			_b_circle(sp, sr, col, 10)
			_b_circle(sp, sr * 0.45, Color(1.0, 0.98, 0.90, 0.92), 8)

	# --------------------------------------------------------- 6 semantic ground/trigger VFX
	func _draw_if_engine_fx(cull_on: bool, cull_rect: Rect2) -> void:
		var fx_list: Array = field._active_if_engine_fx()
		if fx_list.is_empty():
			return
		var fx_alpha: float = float(field._last_density_lod.get("fx_alpha", 1.0))
		var cap: int = field._overlay_engine_fx_cap()
		var drawn := 0
		var ordered_fx: Array = fx_list
		if fx_list.size() > cap:
			ordered_fx = []
			for item in fx_list:
				if item is Dictionary and str(item.get("kind", "")) == "delayed_detonate":
					ordered_fx.append(item)
			for item in fx_list:
				if not (item is Dictionary and str(item.get("kind", "")) == "delayed_detonate"):
					ordered_fx.append(item)
		for raw in ordered_fx:
			if drawn >= cap:
				break
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var fx: Dictionary = raw
			var life := maxf(0.01, float(fx.get("life", 0.25)))
			var age := float(fx.get("age", 0.0))
			var t := clampf(age / life, 0.0, 1.0)
			var base_col: Color = fx.get("color", C_MINT)
			var alpha := (1.0 - t) * 0.92 * fx_alpha
			if alpha <= 0.02 and str(fx.get("kind", "")) != "delayed_detonate" and str(fx.get("kind", "")) != "lob_target":
				continue
			var kind := str(fx.get("kind", ""))
			if field != null and field.ground_fx_routed_to_3d() and GroundFxMesh3D.is_ground_fx_kind(kind, fx):
				continue
			var p1: Vector2 = fx.get("pos", Vector2.ZERO)
			var base_w := maxf(1.2, float(fx.get("width", 3.0)))

			if kind == "ring" and bool(fx.get("print_hit", false)):
				var prh: Dictionary = _proj(p1)
				if not bool(prh["ok"]):
					continue
				if cull_on and not cull_rect.has_point(prh["screen"]):
					continue
				var jh: Transform2D = field.overlay_jacobian(p1)
				var hs := sqrt(absf(jh.x.x * jh.y.y - jh.y.x * jh.x.y))
				_draw_print_hit(prh["screen"], float(fx.get("hit_r", 64.0)) * maxf(hs, 0.25), t, int(fx.get("hit_pct", 100)), fx_alpha)
				drawn += 1
				continue

			# Screen-space culling for radial world FX
			if kind != "beam" and kind != "lightning" and kind != "blink_trail":
				var pr_c: Dictionary = _proj(p1)
				if not bool(pr_c["ok"]):
					continue
				if cull_on and not cull_rect.has_point(pr_c["screen"]):
					continue
				var jc: Transform2D = field.overlay_jacobian(p1)
				var ws := maxf(0.35, sqrt(absf(jc.x.x * jc.y.y - jc.y.x * jc.x.y)))
				var rad := maxf(16.0, float(fx.get("radius", 56.0)))
				match kind:
					"lob_target":
						_draw_semantic_lob_target(p1, pr_c["screen"], rad, t, fx_alpha, ws)
					"slam_wave":
						_draw_semantic_slam_wave(p1, rad, t, alpha, ws)
					"force_attract":
						_draw_semantic_force_attract(p1, rad, t, alpha, ws)
					"force_repel":
						_draw_semantic_force_repel(p1, rad, t, alpha, ws)
					"force_vortex":
						_draw_semantic_force_vortex(p1, rad, t, alpha, ws)
					"grind_field":
						_draw_semantic_grind_field(p1, rad, t, alpha, ws)
					"element_pool":
						var elem_k := str(fx.get("element", "paint"))
						_draw_semantic_element_pool(p1, rad, t, elem_k, base_col, alpha, ws)
					"delayed_detonate":
						var prog := clampf(float(fx.get("progress", t)), 0.0, 1.0)
						_fuse_draw_duration = float(fx.get("fuse_duration", 0.8))
						_draw_semantic_delayed_detonate(p1, pr_c["screen"], rad, prog, fx_alpha, ws)
					"hook_pulse":
						_draw_semantic_hook_pulse(pr_c["screen"], rad, t, base_col, alpha, ws, p1)
					"ring":
						# Legacy fallback: broken tactical ink brackets (never a plain generic circle)
						_draw_semantic_tactical_burst(p1, rad, t, base_col, alpha, ws)
				drawn += 1
				continue

			# Linear FX: lightning, beam, blink_trail
			if kind == "lightning" or (kind == "beam" and (bool(fx.get("lightning", false)) or base_col.to_html(false) == "73d7ff")):
				var p2l: Vector2 = fx.get("pos2", p1)
				var pr1l: Dictionary = _proj(p1)
				var pr2l: Dictionary = _proj(p2l)
				if not bool(pr1l["ok"]) or not bool(pr2l["ok"]):
					continue
				var w_bolt := maxf(1.8, base_w * (1.0 - 0.35 * t))
				var flicker_step := floorf(age * 24.0)
				var seed_v := flicker_step * 7.31 + p1.x * 0.037 + p2l.y * 0.053
				var bolt := BulletFxBatchLayer.build_lightning_bolt(pr1l["screen"], pr2l["screen"], seed_v, 6)
				var main_pts: PackedVector2Array = bolt["main"]
				_b_polyline(main_pts, Color(0.0, 0.0, 0.0, alpha * 0.85), w_bolt + 2.6)
				_b_polyline(main_pts, Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha * 0.96), w_bolt)
				_b_polyline(main_pts, Color(1.0, 1.0, 1.0, minf(1.0, alpha * 1.05)), maxf(1.0, w_bolt * 0.45))
				for f_raw in bolt["forks"]:
					var fp: PackedVector2Array = f_raw
					_b_polyline(fp, Color(0.0, 0.0, 0.0, alpha * 0.65), maxf(1.2, w_bolt * 0.6) + 1.4)
					_b_polyline(fp, Color(1.0, 1.0, 1.0, alpha * 0.92), maxf(1.0, w_bolt * 0.45))
				drawn += 1
			elif kind == "beam":
				var p2: Vector2 = fx.get("pos2", p1)
				var pr1: Dictionary = _proj(p1)
				var pr2: Dictionary = _proj(p2)
				if not bool(pr1["ok"]) or not bool(pr2["ok"]):
					continue
				var w_beam := maxf(1.4, base_w * (1.0 - 0.45 * t))
				_b_line(pr1["screen"], pr2["screen"], Color(0.0, 0.0, 0.0, alpha * 0.75), w_beam * 1.7)
				_b_line(pr1["screen"], pr2["screen"], Color(base_col.r, base_col.g, base_col.b, alpha), w_beam)
				_b_line(pr1["screen"], pr2["screen"], Color(1.0, 1.0, 1.0, minf(1.0, alpha * 1.05)), maxf(1.0, w_beam * 0.42))
				drawn += 1
			elif kind == "blink_trail":
				var p2b: Vector2 = fx.get("pos2", p1)
				var pr1b: Dictionary = _proj(p1)
				var pr2b: Dictionary = _proj(p2b)
				if not bool(pr1b["ok"]) or not bool(pr2b["ok"]):
					continue
				var sp1b: Vector2 = pr1b["screen"]
				var sp2b: Vector2 = pr2b["screen"]
				var wb := maxf(1.8, base_w * (1.0 - 0.5 * t))
				_b_line(sp1b, sp2b, Color(0.0, 0.0, 0.0, alpha * 0.78), wb * 2.0)
				_b_line(sp1b, sp2b, Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha * 0.92), wb)
				_b_line(sp1b, sp2b, Color(1.0, 1.0, 1.0, minf(1.0, alpha * 0.96)), maxf(1.1, wb * 0.5))
				var star_r := maxf(5.0, 15.0 * (1.0 - t * 0.65))
				_b_star_screen(sp2b, star_r + 2.2, (star_r + 2.2) * 0.25, 4, 0.0, Color(0.0, 0.0, 0.0, alpha))
				_b_star_screen(sp2b, star_r, star_r * 0.22, 4, 0.0, Color(1.0, 1.0, 1.0, alpha))
				drawn += 1

	# 1. lob_target: 4-corner tactical brackets + center crosshair/star + shrinking countdown ring
	func _draw_semantic_lob_target(wp: Vector2, sp: Vector2, r_tgt: float, t: float, fx_alpha: float, ws: float) -> void:
		var a_vis := clampf((0.68 + 0.32 * t) * fx_alpha, 0.25, 1.0)
		var ink := Color(0.0, 0.0, 0.0, a_vis)
		var urgent := t > 0.62 and (int(floor(t * 22.0)) % 2 == 0)
		var accent := Color(C_WHITE.r, C_WHITE.g, C_WHITE.b, a_vis) if urgent else Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis)
		var bw := maxf(2.2, 3.6 * ws)

		# 4-corner tactical brackets ┌ ┐ └ ┘ on world ground plane (pulse slightly inward)
		var box_r := r_tgt * lerpf(1.04, 0.90, t)
		var arm := box_r * 0.44
		var corners := [
			[Vector2(-1.0, -1.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0)],
			[Vector2(1.0, -1.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0)],
			[Vector2(1.0, 1.0), Vector2(-1.0, 0.0), Vector2(0.0, -1.0)],
			[Vector2(-1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0)],
		]
		for c_def in corners:
			var corner: Vector2 = wp + (c_def[0] as Vector2) * box_r
			var p_a: Vector2 = corner + (c_def[1] as Vector2) * arm
			var p_b: Vector2 = corner + (c_def[2] as Vector2) * arm
			var wpts := PackedVector2Array([p_a, corner, p_b])
			_world_polyline(wpts, ink, bw + 3.0)
			_world_polyline(wpts, accent, bw)

		# Countdown pressure inner ring shrinking urgently inward (4 broken pressure arcs)
		var shrink_r := r_tgt * lerpf(0.92, 0.14, pow(t, 1.35))
		var rot := t * 2.4
		for k in 4:
			var a0 := rot + float(k) * (PI * 0.5) + 0.18
			var a1 := rot + float(k + 1) * (PI * 0.5) - 0.18
			_arc(wp, shrink_r, a0, a1, 6, ink, bw + 2.4)
			_arc(wp, shrink_r, a0, a1, 6, Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis), bw * 0.85)

		# Center tactical crosshair + 4-point star
		var cross_r := maxf(6.0, r_tgt * 0.24)
		_world_line(wp + Vector2(-cross_r, 0.0), wp + Vector2(cross_r, 0.0), ink, bw + 1.8)
		_world_line(wp + Vector2(0.0, -cross_r), wp + Vector2(0.0, cross_r), ink, bw + 1.8)
		_world_line(wp + Vector2(-cross_r, 0.0), wp + Vector2(cross_r, 0.0), accent, bw * 0.7)
		_world_line(wp + Vector2(0.0, -cross_r), wp + Vector2(0.0, cross_r), accent, bw * 0.7)
		var sr := maxf(5.5, 11.0 * ws * (0.85 + 0.35 * t))
		_b_star_screen(sp, sr + 2.0, (sr + 2.0) * 0.28, 4, 0.0, ink)
		_b_star_screen(sp, sr, sr * 0.22, 4, 0.0, C_WHITE if urgent else C_CRIMSON)

	# 2. slam_wave: 6-8 jagged black comic ground fissures + flying rock wedges + fractured ink arc shards
	func _draw_semantic_slam_wave(wp: Vector2, rad: float, t: float, alpha: float, ws: float) -> void:
		var ease_t := 1.0 - pow(1.0 - t, 2.2)
		var cur_r := rad * lerpf(0.30, 1.12, ease_t)
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.15))
		var white := Color(1.0, 1.0, 1.0, alpha * 0.96)
		var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha * 0.95)
		var seed_base := wp.x * 0.13 + wp.y * 0.29

		# 7 jagged black comic ground fissures tearing outward from center
		var crack_count := 7
		for k in crack_count:
			var base_a := float(k) * (TAU / float(crack_count)) + (_hash01(seed_base + float(k)) - 0.5) * 0.42
			var dir := Vector2.from_angle(base_a)
			var perp := Vector2(-dir.y, dir.x)
			var c_len := cur_r * (0.72 + 0.36 * _hash01(seed_base + float(k) * 3.7))
			var pts := PackedVector2Array()
			pts.append(wp + dir * (rad * 0.08))
			for s in range(1, 5):
				var u := float(s) / 4.0
				var jag := (1.0 if (s % 2 == 0) else -1.0) * rad * 0.11 * (1.0 - u * 0.35)
				pts.append(wp + dir * (c_len * u) + perp * jag)
			var cw := maxf(2.4, 5.2 * ws * (1.0 - 0.45 * t))
			_world_polyline(pts, ink, cw + 1.8)
			_world_polyline(pts, white, maxf(1.1, cw * 0.32))

		# Fractured thick ink shockwave arc shards (5 broken arc segments, never a full circle)
		var shard_w := maxf(2.4, 6.2 * ws * (1.0 - 0.55 * t))
		for k in 5:
			var sa := float(k) * (TAU / 5.0) + _hash01(seed_base + float(k) * 5.1) * 0.35
			var span := 0.55 + 0.30 * _hash01(seed_base + float(k) * 9.3)
			_arc(wp, cur_r, sa, sa + span, 6, ink, shard_w + 3.2)
			_arc(wp, cur_r, sa, sa + span, 6, red if (k % 2 == 0) else white, shard_w * 0.65)

		# 6 flying angular rock wedges launching outward with parabolic screen-Y lift
		var lift := sin(clampf(t * 1.15, 0.0, 1.0) * PI) * 34.0 * ws
		for k in 6:
			var ra := float(k) * (TAU / 6.0) + 0.25 + _hash01(seed_base + float(k) * 11.7) * 0.4
			var r_dist := cur_r * (0.48 + 0.45 * ease_t)
			var pr: Dictionary = _proj(wp + Vector2.from_angle(ra) * r_dist)
			if not bool(pr["ok"]):
				continue
			var rp: Vector2 = (pr["screen"] as Vector2) + Vector2(0.0, -lift * (0.7 + 0.5 * _hash01(float(k) * 2.1)))
			var sz := maxf(4.5, 10.5 * ws * (1.0 - 0.45 * t))
			var rot := ra + t * 5.5
			var v0 := rp + Vector2.from_angle(rot) * sz
			var v1 := rp + Vector2.from_angle(rot + 2.2) * (sz * 0.78)
			var v2 := rp + Vector2.from_angle(rot + 4.3) * (sz * 0.62)
			var pad := 2.0
			_b_tri(rp + Vector2.from_angle(rot) * (sz + pad), rp + Vector2.from_angle(rot + 2.2) * (sz * 0.78 + pad), rp + Vector2.from_angle(rot + 4.3) * (sz * 0.62 + pad), ink)
			_b_tri(v0, v1, v2, white if (k % 2 == 0) else red)

	# 3a. force_attract: inward-sucking converging chevron arrow wind streaks
	func _draw_semantic_force_attract(wp: Vector2, rad: float, t: float, alpha: float, ws: float) -> void:
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.05))
		var mint := Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha)
		var white := Color(1.0, 1.0, 1.0, alpha * 0.92)
		var lw := maxf(2.0, 3.4 * ws)
		var count := 6
		var phase := fposmod(t * 1.35, 1.0)
		for k in count:
			var a := float(k) * (TAU / float(count)) + 0.25
			var dir := Vector2.from_angle(a)
			var perp := Vector2(-dir.y, dir.x)
			# Streak rushes inward from 1.15r -> 0.22r
			var head_r := rad * lerpf(1.05, 0.20, phase)
			var tail_r := minf(rad * 1.25, head_r + rad * 0.42)
			var head_w := wp + dir * head_r
			var tail_w := wp + dir * tail_r
			_world_line(tail_w, head_w, ink, lw + 2.8)
			_world_line(tail_w, head_w, mint, lw)
			# Inward-pointing chevron arrowhead at head_w
			var wing := rad * 0.16
			var c_l := head_w + dir * wing + perp * (wing * 0.78)
			var c_r := head_w + dir * wing - perp * (wing * 0.78)
			var cpts := PackedVector2Array([c_l, head_w, c_r])
			_world_polyline(cpts, ink, lw + 2.8)
			_world_polyline(cpts, white, lw * 0.85)
		# Tight suction core 4-pt star
		var pc: Dictionary = _proj(wp)
		if bool(pc["ok"]):
			var cr := maxf(5.0, 12.0 * ws * (0.7 + 0.4 * sin(t * PI)))
			_b_star_screen(pc["screen"], cr + 2.2, (cr + 2.2) * 0.30, 4, t * 4.0, ink)
			_b_star_screen(pc["screen"], cr, cr * 0.25, 4, t * 4.0, mint)

	# 3b. force_repel: outward-blasting wedge wind walls / pressure shields
	func _draw_semantic_force_repel(wp: Vector2, rad: float, t: float, alpha: float, ws: float) -> void:
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.05))
		var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha)
		var white := Color(1.0, 1.0, 1.0, alpha * 0.95)
		var ease_t := 1.0 - pow(1.0 - t, 1.8)
		var cur_r := rad * lerpf(0.28, 1.15, ease_t)
		var lw := maxf(2.2, 4.0 * ws)
		var count := 6
		for k in count:
			var a := float(k) * (TAU / float(count))
			var dir := Vector2.from_angle(a)
			var perp := Vector2(-dir.y, dir.x)
			# Curved outward-facing blast shield wedge
			var tip := wp + dir * (cur_r + rad * 0.14)
			var side_l := wp + dir * (cur_r - rad * 0.06) + perp * (rad * 0.28)
			var side_r := wp + dir * (cur_r - rad * 0.06) - perp * (rad * 0.28)
			var wpts := PackedVector2Array([side_l, tip, side_r])
			_world_polyline(wpts, ink, lw + 3.4)
			_world_polyline(wpts, red, lw)
			# Secondary inner push chevron
			var tip2 := wp + dir * (cur_r * 0.72)
			var s2l := wp + dir * (cur_r * 0.56) + perp * (rad * 0.18)
			var s2r := wp + dir * (cur_r * 0.56) - perp * (rad * 0.18)
			var wpts2 := PackedVector2Array([s2l, tip2, s2r])
			_world_polyline(wpts2, ink, lw + 1.8)
			_world_polyline(wpts2, white, lw * 0.65)

	# 3c. force_vortex: 3 fast-spinning thick ink + mint spiral arms
	func _draw_semantic_force_vortex(wp: Vector2, rad: float, t: float, alpha: float, ws: float) -> void:
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.1))
		var mint := Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha * 0.96)
		var white := Color(1.0, 1.0, 1.0, alpha * 0.92)
		var base_rot := float(field._fx_time) * 8.5 + t * 4.2
		var arm_w := maxf(2.6, 5.0 * ws)
		for arm in 3:
			var a_off := base_rot + float(arm) * (TAU / 3.0)
			var pts := PackedVector2Array()
			var steps := 11
			for s in range(steps):
				var u := float(s) / float(steps - 1)
				var ang := a_off - u * 3.85
				var rr := rad * lerpf(1.08, 0.14, pow(u, 0.85))
				pts.append(wp + Vector2.from_angle(ang) * rr)
			_world_polyline(pts, ink, arm_w + 3.4)
			_world_polyline(pts, mint, arm_w)
			# Bright leading speed filament on inner half
			var inner_pts := PackedVector2Array()
			for s in range(steps / 2, steps):
				inner_pts.append(pts[s])
			_world_polyline(inner_pts, white, maxf(1.2, arm_w * 0.42))
		# Spinning black/white vortex eye
		var pc: Dictionary = _proj(wp)
		if bool(pc["ok"]):
			var er := maxf(5.5, 11.0 * ws)
			_b_circle(pc["screen"], er, ink, 10)
			_b_star_screen(pc["screen"], er * 0.72, er * 0.25, 3, base_rot * 1.4, white)

	# 4a. grind_field: fast-spinning jagged sawtooth blades + sharp crimson slash arcs
	func _draw_semantic_grind_field(wp: Vector2, rad: float, t: float, alpha: float, ws: float) -> void:
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.15))
		var white := Color(1.0, 1.0, 1.0, alpha * 0.96)
		var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha * 0.95)
		var rot := float(field._fx_time) * 14.0 + t * 5.0
		var teeth := 8
		var r_out := rad * 0.94
		var r_in := rad * 0.62
		var rim_ink := PackedVector2Array()
		var rim_blade := PackedVector2Array()
		# Jagged spinning sawtooth polygon ring (sawtooth wedges around hub)
		for k in teeth:
			var a0 := rot + float(k) * (TAU / float(teeth))
			var a_tip := a0 + (TAU / float(teeth)) * 0.68
			var a_back := a0 + (TAU / float(teeth)) * 0.95
			var p0: Dictionary = _proj(wp + Vector2.from_angle(a0) * r_in)
			var p1: Dictionary = _proj(wp + Vector2.from_angle(a_tip) * r_out)
			var p2: Dictionary = _proj(wp + Vector2.from_angle(a_back) * r_in)
			if bool(p0["ok"]) and bool(p1["ok"]) and bool(p2["ok"]):
				var s0: Vector2 = p0["screen"]
				var s1: Vector2 = p1["screen"]
				var s2: Vector2 = p2["screen"]
				_b_tri(s0, s1, s2, ink)
				var mid := (s0 + s1 + s2) / 3.0
				_b_tri(s0.lerp(mid, 0.22), s1.lerp(mid, 0.16), s2.lerp(mid, 0.22), white)
			rim_ink.append(wp + Vector2.from_angle(a0) * r_in)
			rim_blade.append(wp + Vector2.from_angle(a_tip) * (r_out * 0.98))
		# 3 high-speed crimson slash-cut arcs tearing across the blade zone
		var sw := maxf(2.2, 4.4 * ws)
		for k in 3:
			var sa := -rot * 1.35 + float(k) * (TAU / 3.0)
			_arc(wp, rad * 0.80, sa, sa + 1.05, 7, ink, sw + 2.6)
			_arc(wp, rad * 0.80, sa, sa + 1.05, 7, red, sw * 0.78)
		# Center spinning axle star
		var pc: Dictionary = _proj(wp)
		if bool(pc["ok"]):
			_b_star_screen(pc["screen"], maxf(6.0, 13.0 * ws), maxf(2.5, 5.0 * ws), 4, rot * 0.8, ink)
			_b_star_screen(pc["screen"], maxf(4.0, 8.5 * ws), maxf(1.8, 3.2 * ws), 4, rot * 0.8, red)

	# 4b. element_pool: organic irregular ink-splatter puddles (fire flames / ice hex crystal / poison bubbles)
	func _draw_semantic_element_pool(wp: Vector2, rad: float, t: float, elem: String, base_col: Color, alpha: float, ws: float) -> void:
		var fade := clampf(1.0 - smoothstep(0.68, 1.0, t), 0.0, 1.0) * alpha
		if fade <= 0.02:
			return
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, fade * 1.1))
		var white := Color(1.0, 1.0, 1.0, fade * 0.92)
		var seed_f := wp.x * 0.071 + wp.y * 0.113
		var t_now := float(field._fx_time)

		if elem == "ice":
			# Hexagonal angular frost crystal base + internal fracture lines + sharp ice shards
			var hex_out := PackedVector2Array()
			var hex_in := PackedVector2Array()
			var hex_rot := _hash01(seed_f) * 1.05
			for i in 7:
				var a := hex_rot + float(i % 6) * (TAU / 6.0)
				var jitter := 0.86 + 0.24 * _hash01(seed_f + float(i % 6) * 2.3)
				hex_out.append(wp + Vector2.from_angle(a) * (rad * jitter * 1.08))
				hex_in.append(wp + Vector2.from_angle(a) * (rad * jitter * 0.94))
			_world_fan(wp, hex_out, ink)
			_world_fan(wp, hex_in, Color(C_MINT.r, C_MINT.g, C_MINT.b, fade * 0.86))
			# Internal crisp white fracture cracks + protruding angular ice crystal shards
			for i in 6:
				var a := hex_rot + float(i) * (TAU / 6.0)
				var tip := wp + Vector2.from_angle(a) * (rad * 0.92)
				_world_line(wp, tip, white, maxf(1.4, 2.2 * ws))
				if i % 2 == 0:
					var pr: Dictionary = _proj(wp + Vector2.from_angle(a) * (rad * 0.58))
					if bool(pr["ok"]):
						var sp: Vector2 = pr["screen"]
						var h := maxf(8.0, 18.0 * ws)
						var hw := maxf(3.5, 6.0 * ws)
						_b_tri(sp + Vector2(-hw - 1.5, 0.0), sp + Vector2(0.0, -h - 2.0), sp + Vector2(hw + 1.5, 0.0), ink)
						_b_tri(sp + Vector2(-hw, 0.0), sp + Vector2(0.0, -h), sp + Vector2(hw, 0.0), white)
			return

		# Organic irregular multi-lobe ink-splatter puddle (for fire, poison, paint)
		var fill_col := C_CRIMSON if elem == "fire" else (C_TOXIC if elem == "poison" else base_col)
		var lobes := 14
		var rim_out := PackedVector2Array()
		var rim_in := PackedVector2Array()
		for i in range(lobes + 1):
			var a := float(i % lobes) * (TAU / float(lobes))
			var organic := 0.82 + 0.24 * sin(a * 3.0 + seed_f) + 0.14 * cos(a * 5.0 - seed_f * 1.7)
			rim_out.append(wp + Vector2.from_angle(a) * (rad * organic * 1.07))
			rim_in.append(wp + Vector2.from_angle(a) * (rad * organic * 0.95))
		_world_fan(wp, rim_out, ink)
		_world_fan(wp, rim_in, Color(fill_col.r, fill_col.g, fill_col.b, fade * 0.85))

		if elem == "fire":
			# Hot white core splash + 5 jagged dancing flame tongues rising upward (-Y)
			var core_rim := PackedVector2Array()
			for i in range(lobes + 1):
				var a := float(i % lobes) * (TAU / float(lobes))
				var organic := 0.42 + 0.14 * sin(a * 4.0 + seed_f + t_now * 6.0)
				core_rim.append(wp + Vector2.from_angle(a) * (rad * organic))
			_world_fan(wp, core_rim, white)
			for k in 5:
				var fa := float(k) * (TAU / 5.0) + seed_f
				var pr: Dictionary = _proj(wp + Vector2.from_angle(fa) * (rad * 0.55))
				if not bool(pr["ok"]):
					continue
				var base_p: Vector2 = pr["screen"]
				var flick := sin(t_now * 16.0 + float(k) * 2.1 + seed_f)
				var fh := maxf(10.0, (20.0 + 7.0 * flick) * ws)
				var fw := maxf(4.0, 7.5 * ws)
				var tip := base_p + Vector2(flick * 4.0 * ws, -fh)
				_b_tri(base_p + Vector2(-fw - 1.6, 1.0), tip + Vector2(0.0, -2.2), base_p + Vector2(fw + 1.6, 1.0), ink)
				_b_tri(base_p + Vector2(-fw, 0.0), tip, base_p + Vector2(fw, 0.0), Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, fade))
				_b_tri(base_p + Vector2(-fw * 0.45, 0.0), base_p.lerp(tip, 0.62), base_p + Vector2(fw * 0.45, 0.0), white)
		elif elem == "poison":
			# 4 bubbling black-outlined toxic bubbles pulsing & popping
			for k in 4:
				var ba := float(k) * (TAU / 4.0) + seed_f * 1.3
				var pr: Dictionary = _proj(wp + Vector2.from_angle(ba) * (rad * (0.28 + 0.34 * _hash01(seed_f + float(k)))))
				if not bool(pr["ok"]):
					continue
				var bp: Vector2 = pr["screen"]
				var cyc := fposmod(t_now * 2.6 + float(k) * 0.27, 1.0)
				var br := maxf(3.0, (5.5 + 5.5 * sin(cyc * PI)) * ws)
				var lift_y := -cyc * 8.0 * ws
				var bc := bp + Vector2(0.0, lift_y)
				_b_circle(bc, br + 2.0, ink, 10)
				_b_circle(bc, br, Color(C_TOXIC.r, C_TOXIC.g, C_TOXIC.b, fade), 10)
				_b_circle(bc + Vector2(-br * 0.30, -br * 0.30), maxf(1.2, br * 0.30), white, 6)
		else:
			# Comic ink-splatter droplets around puddle rim
			for k in 5:
				var da := float(k) * (TAU / 5.0) + seed_f
				var pr: Dictionary = _proj(wp + Vector2.from_angle(da) * (rad * 1.18))
				if bool(pr["ok"]):
					var dr := maxf(2.6, 5.2 * ws)
					_b_circle(pr["screen"], dr + 1.5, ink, 8)
					_b_circle(pr["screen"], dr, Color(fill_col.r, fill_col.g, fill_col.b, fade), 8)

	# 5. delayed_detonate: radial sector fuse progress fill (0->360 deg) + accelerating red/white strobe
	func _draw_semantic_delayed_detonate(wp: Vector2, sp: Vector2, rad: float, progress: float, fx_alpha: float, ws: float) -> void:
		var prog := clampf(progress, 0.0, 1.0)
		var a_vis := clampf(maxf(0.94 * fx_alpha, 0.80), 0.0, 1.0)
		var ink := Color(0.0, 0.0, 0.0, a_vis)
		# Integrated accelerating phase: readable ticks that speed up toward detonation.
		# Warning frequency rises from 2 Hz to 8 Hz, readable at 30 fps.
		var strobe_cycles := _fuse_draw_duration * (2.0 * prog + 2.0 * prog * prog * prog)
		var flash_white := fposmod(strobe_cycles, 1.0) >= 0.5
		var fill_c := Color(1.0, 1.0, 1.0, a_vis) if flash_white else Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis)
		var red := Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, a_vis)
		var a_start := -PI * 0.5
		var a_end := a_start + prog * TAU
		var lw := clampf(3.6 * ws, 2.6, 4.6)

		# Dark paper backing keeps both red and white strobe phases readable on pale ground.
		var backing := PackedVector2Array()
		for i in range(37):
			backing.append(wp + Vector2.from_angle(a_start + TAU * float(i) / 36.0) * rad)
		_world_fan(wp, backing, Color(0.0, 0.0, 0.0, 0.42 * a_vis))

		# Remaining countdown boundary is divided into black comic ticks.
		for k in range(12):
			var ta := a_start + float(k) * TAU / 12.0
			_arc(wp, rad, ta + 0.06, ta + 0.40, 3, ink, lw)
			var d := Vector2.from_angle(ta)
			_world_line(wp + d * (rad * 0.90), wp + d * (rad * 1.10), ink, lw + 1.0)

		if prog > 0.001:
			var segs := maxi(2, int(ceil(prog * 36.0)))
			var rim_pts := PackedVector2Array()
			for i in range(segs + 1):
				var a := lerpf(a_start, a_end, float(i) / float(segs))
				rim_pts.append(wp + Vector2.from_angle(a) * rad)
			_world_fan(wp, rim_pts, fill_c)
			_world_polyline(rim_pts, ink, lw + 2.0)
			_world_line(wp, wp + Vector2.from_angle(a_start) * rad, ink, lw + 1.5)
			var tip := wp + Vector2.from_angle(a_end) * (rad * 1.08)
			_world_line(wp, tip, ink, lw + 3.0)
			_world_line(wp, tip, red if flash_white else Color(1.0, 1.0, 1.0, a_vis), maxf(1.5, lw * 0.55))

		var sr := clampf((10.0 + 8.0 * prog) * ws, 6.0, 20.0)
		_b_star_screen(sp, sr + 2.8, (sr + 2.8) * 0.30, 4, 0.0, ink)
		_b_star_screen(sp, sr, sr * 0.24, 4, 0.0, C_CRIMSON if flash_white else C_WHITE)

	# 6. hook_pulse: compact comic 4-point star flash + 2 short sharp trigger spikes (zero ground circle)
	func _draw_semantic_hook_pulse(sp: Vector2, rad: float, t: float, base_col: Color, alpha: float, ws: float, wp: Vector2) -> void:
		# Pop big fast, then snap shut crisply — ZERO ground circle!
		var snap := (1.0 - pow(1.0 - minf(1.0, t * 4.0), 2.0)) * (1.0 - smoothstep(0.32, 1.0, t))
		var star_r := clampf(rad * 0.36 * ws, 10.0, 26.0) * (0.45 + 0.85 * snap)
		var ink := Color(0.0, 0.0, 0.0, minf(1.0, alpha * 1.15))
		var core := Color(1.0, 1.0, 1.0, alpha)
		var accent := Color(C_MINT.r, C_MINT.g, C_MINT.b, alpha) if base_col.b >= base_col.r else Color(C_CRIMSON.r, C_CRIMSON.g, C_CRIMSON.b, alpha)
		var seed_v := wp.x * 0.17 + wp.y * 0.23
		var rot := _hash01(seed_v) * 0.75

		# Compact comic 4-point star flash at trigger point
		_b_star_screen(sp, star_r + 2.6, (star_r + 2.6) * 0.26, 4, rot, ink)
		_b_star_screen(sp, star_r, star_r * 0.22, 4, rot, accent)
		_b_star_screen(sp, star_r * 0.62, star_r * 0.15, 4, rot, core)

		# 2 short sharp comic trigger spikes bursting from trigger point
		for k in 2:
			var sa := rot + PI * 0.25 + float(k) * PI + (_hash01(seed_v + float(k) * 5.3) - 0.5) * 0.45
			var dir := Vector2.from_angle(sa)
			var perp := Vector2(-dir.y, dir.x)
			var sp_len := star_r * (1.15 + 0.45 * t)
			var base_p := sp + dir * (star_r * 0.38)
			var tip_p := sp + dir * (star_r * 0.38 + sp_len)
			var hw := maxf(2.0, star_r * 0.16)
			_b_tri(base_p + perp * (hw + 1.4), tip_p + dir * 2.2, base_p - perp * (hw + 1.4), ink)
			_b_tri(base_p + perp * hw, tip_p, base_p - perp * hw, core)

	# Legacy ring fallback: 4 broken tactical comic brackets (never a plain generic circle)
	func _draw_semantic_tactical_burst(wp: Vector2, rad: float, t: float, base_col: Color, alpha: float, ws: float) -> void:
		var r := rad * lerpf(0.38, 1.04, t)
		var w := maxf(2.0, 3.6 * ws)
		var ink := Color(0.0, 0.0, 0.0, alpha)
		var col := Color(base_col.r, base_col.g, base_col.b, alpha)
		for k in 4:
			var a0 := float(k) * (PI * 0.5) + 0.22 + t * 0.6
			var a1 := a0 + 0.85
			_arc(wp, r, a0, a1, 6, ink, w + 2.2)
			_arc(wp, r, a0, a1, 6, col, w * 0.72)

	## v5 compact HIT ring (screen space, triangle-batched): ink broken arc, radial Bayer 4x4 outer band,
	## one crimson Y2K star on the rim and an inverted "HIT · xxx%" label.
	func _draw_print_hit(c: Vector2, hit_r: float, t: float, pct: int, alpha_mul: float) -> void:
		var fade := alpha_mul * (1.0 - smoothstep(0.55, 1.0, t))
		if fade <= 0.02:
			return
		var hit_cols := BulletLiquidField._print_hit_colors()
		var ink_rgb: Color = hit_cols["ring"]
		var ink := Color(ink_rgb.r, ink_rgb.g, ink_rgb.b, fade)
		var star_rgb: Color = hit_cols["star"]
		var label_rgb: Color = hit_cols["label"]
		var grow := 0.85 + 0.30 * (1.0 - pow(1.0 - minf(1.0, t * 2.2), 2.0))
		var r := hit_r * grow
		var band := maxf(18.0, 30.0 * (hit_r / maxf(hit_r, 1.0)))
		var grain := 4.0
		var outer := r + band
		var fade_step := 1.0 - smoothstep(0.5, 1.0, t)
		var x := floorf((c.x - outer) / grain) * grain
		while x < c.x + outer:
			var y := floorf((c.y - outer) / grain) * grain
			while y < c.y + outer:
				var pc := Vector2(x + grain * 0.5, y + grain * 0.5)
				var d := pc.distance_to(c)
				if d > r + 1.0 and d < outer:
					var dens := 1.0 - (d - r) / band
					var gx := int(floor(pc.x / grain))
					var gy := int(floor(pc.y / grain))
					var th := (float(PRINT_BAYER[(gx % 4 + 4) % 4 + ((gy % 4 + 4) % 4) * 4]) + 0.5) / 16.0
					if th < dens * fade_step:
						_b_rect(Rect2(Vector2(x, y), Vector2(grain, grain)), ink)
				y += grain
			x += grain
		for k in 4:
			var a0 := float(k) * (PI * 0.5) + 0.12
			_b_arc_screen(c, r, a0, a0 + 1.32, 6, ink, 3.5)
		var sc := c + Vector2(r + band * 0.35, band * 0.15)
		var sr := 11.0 * (1.0 - 0.4 * t)
		_b_star_screen(sc, sr, sr * 0.26, 4, -PI * 0.5, Color(star_rgb.r, star_rgb.g, star_rgb.b, fade))
		var font := ThemeDB.fallback_font
		var text := "HIT · %d%%" % pct
		var fs := 15
		var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var lp := c + Vector2(r * 0.55, -r - band * 0.35 - ts.y)
		var box_r := Rect2(lp - Vector2(5, 2), ts + Vector2(10, 6))
		var label_box: Color = hit_cols["label_box"]
		_b_rect(box_r, Color(label_box.r, label_box.g, label_box.b, fade))
		_deferred_labels.append({
			"font": font,
			"pos": Vector2(lp.x, lp.y + ts.y - 3.0),
			"text": text,
			"fs": fs,
			"col": Color(label_rgb.r, label_rgb.g, label_rgb.b, fade),
		})

# ---------------------------------------------------------------- low-cost mode
## Low-overhead liquid bullets (gameplay default, enabled by combat_run.gd).
## - Analytic teardrop skin per bullet (O(1) shape: speed elongation, launch
##   stretch, stop / landing squash) instead of a SlimeBlobSim PBD ring.
## - Zero SlimeBlobSim allocations, no spring constraints, no blob-blob contacts
##   or fusion passes.
## - Per-bullet LiquidFxProfile cache (re-resolved only when card meta / colour /
##   cup signature changes).
## - Pre-baked glossy teardrop sprites in one MultiMesh draw call per layer
##   instead of the fullscreen metaball shader (32 bullets x 16 skin samples +
##   3 screen-texture taps per pixel) and its BackBufferCopy.
## Existing tests / demos construct BulletLiquidField directly and keep the full
## soft-body path (low_cost_mode = false by default on the node).
@export var low_cost_mode := false:
	set(v):
		if low_cost_mode == v:
			return
		low_cost_mode = v
		_on_low_cost_changed()

const LOW_COST_MAX_BULLETS := 128
var _lc_phase_serial := 0
const LCRenderer = preload("res://scripts/combat/liquid_low_cost_renderer.gd")
const FxBatchLayer = preload("res://scripts/combat/bullet_fx_batch_layer.gd")
var _lc = null
var _fx_batch_2d: BulletFxBatchLayer = null
var _fx_batch_ov: BulletFxBatchLayer = null
var _fx_cache: Dictionary = {} ## bullet id -> {"key": String, "fx": Dictionary}
var fx_cache_hits: int = 0
var fx_cache_misses: int = 0
var low_cost_drawn_instances: int = 0


func set_low_cost_mode(v: bool) -> void:
	low_cost_mode = v


func is_low_cost_mode() -> bool:
	return low_cost_mode


func _on_low_cost_changed() -> void:
	# Drop whichever per-bullet state the other mode built.
	for id in _vis.keys():
		var st: Dictionary = _vis[id]
		var blob: SlimeBlobSim = st.get("blob")
		if blob != null and is_instance_valid(blob):
			blob.queue_free()
	_vis.clear()
	_contact_frames.clear()
	_apply_low_cost_visibility()


func _apply_low_cost_visibility() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		if c is BackBufferCopy:
			(c as BackBufferCopy).copy_mode = BackBufferCopy.COPY_MODE_DISABLED if low_cost_mode else BackBufferCopy.COPY_MODE_VIEWPORT
	if _ov_root != null and is_instance_valid(_ov_root):
		for c2 in _ov_root.get_children():
			if c2 is BackBufferCopy:
				(c2 as BackBufferCopy).copy_mode = BackBufferCopy.COPY_MODE_DISABLED if low_cost_mode else BackBufferCopy.COPY_MODE_VIEWPORT
	if low_cost_mode:
		if _rect != null:
			_rect.visible = false
		if _splash_rect != null:
			_splash_rect.visible = false
		if _ov_rect != null:
			_ov_rect.visible = false
		if _ov_splash_rect != null:
			_ov_splash_rect.visible = false
	elif _lc != null:
		_lc.hide_all()
	if not low_cost_mode:
		if _fx_batch_2d != null and is_instance_valid(_fx_batch_2d):
			_fx_batch_2d.clear_entries()
		if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
			_fx_batch_ov.clear_entries()


func _lc_renderer() -> LCRenderer:
	if _lc == null:
		_lc = LCRenderer.new()
		_lc.setup(self)
	return _lc


func _ensure_fx_batch_2d() -> BulletFxBatchLayer:
	if _fx_batch_2d == null or not is_instance_valid(_fx_batch_2d):
		_fx_batch_2d = FxBatchLayer.new()
		_fx_batch_2d.name = "BulletFxBatch2D"
		_fx_batch_2d.z_index = 2
		add_child(_fx_batch_2d)
	return _fx_batch_2d


func _ensure_fx_batch_overlay() -> BulletFxBatchLayer:
	if _fx_batch_ov == null or not is_instance_valid(_fx_batch_ov):
		_fx_batch_ov = FxBatchLayer.new()
		_fx_batch_ov.name = "BulletFxBatchOverlay"
		_fx_batch_ov.z_index = 2
		_fx_batch_ov.set_world_projector(Callable(self, "_project_world_fx_point"))
		_ov_root.add_child(_fx_batch_ov)
	return _fx_batch_ov


func _project_world_fx_point(world_pos: Vector2) -> Dictionary:
	var pr := project_world_to_overlay(world_pos)
	if not bool(pr["ok"]):
		return {"ok": false}
	var scr: Vector2 = pr["screen"]
	var scr2 := _fast_project_screen(world_pos + Vector2(10.0, 0.0))
	var sc := clampf(scr.distance_to(scr2) * 0.1, 0.45, 2.2) if is_finite(scr2.x) else 1.0
	return {"ok": true, "screen": scr, "scale": sc}


func get_fx_batch_layer_2d() -> BulletFxBatchLayer:
	return _fx_batch_2d


func get_fx_batch_layer_overlay() -> BulletFxBatchLayer:
	return _fx_batch_ov


## Spawn pooled enemy-hit elemental FX (fire burn, poison splash+bubbles, ice burst,
## fragile bleed, bomb explosion). Zero child nodes, works in both 2D & perspective modes.
func spawn_enemy_hit_fx(world_pos: Vector2, fx_flags: int, bullet_dir: Vector2 = Vector2.RIGHT) -> void:
	var masked := fx_flags & FxBatchLayer.HIT_FX_SUPPORTED_MASK
	if masked == 0:
		return
	var d := bullet_dir.normalized() if bullet_dir.length_squared() > 0.0001 else Vector2.RIGHT
	if perspective_overlay_active() and _ov_root != null and is_instance_valid(_ov_root):
		# 存世界坐标，每帧在 BulletFxBatchOverlay._draw() 中实时重投影，so FX stay pinned to map when camera moves
		_ensure_fx_batch_overlay().spawn_hit_fx(world_pos, masked, d, 1.0)
		if (masked & FxBatchLayer.FX_BOMB) != 0:
			sync_3d_ground_fx()
		if (masked & FxBatchLayer.FX_BOMB) != 0 and _pstage != null and is_instance_valid(_pstage) and _pstage.has_method("trigger_bomb_shake"):
			_pstage.call("trigger_bomb_shake", 1.0)
			if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
				_fx_batch_ov.queue_redraw()
			if _ov_fx != null and is_instance_valid(_ov_fx):
				_ov_fx.queue_redraw()
		return
	_ensure_fx_batch_2d().spawn_hit_fx(to_local(world_pos), masked, d, 1.0)


## Cached LiquidFxProfile for a bullet. Also folds in the unified cup profile when
## the cup-liquid feature (set_cup_liquid_fx / merge_with_cup) is present.
func _fx_cached(b: Bullet) -> Dictionary:
	var id := b.get_instance_id()
	var col_rgba := b.color.to_rgba32()
	var cup: Dictionary = {}
	var cup_key := ""
	if _frame_cup_active:
		cup = _frame_cup_fx
		cup_key = _frame_cup_key
	elif has_method("_resolve_active_cup_fx"):
		var cv: Variant = call("_resolve_active_cup_fx")
		if cv is Dictionary:
			cup = cv
			cup_key = "|u" + str(cup.get("cup_signature", "")) + ":" + str(cup.get("cup_id", ""))
	var m_cards: Variant = b.get_meta("liquid_fx_cards") if b.has_meta("liquid_fx_cards") else null
	var m_lfx: Variant = b.get_meta("liquid_fx") if b.has_meta("liquid_fx") else null
	var m_clfx: Variant = b.get_meta("cup_liquid_fx") if b.has_meta("cup_liquid_fx") else null
	var m_ff: Variant = b.get_meta("fx_flags") if b.has_meta("fx_flags") else null
	var m_fc: Variant = b.get_meta("fx_colors") if b.has_meta("fx_colors") else null
	var m_fs: Variant = b.get_meta("fx_scale") if b.has_meta("fx_scale") else null
	var m_ic: Variant = b.get_meta("is_compress") if b.has_meta("is_compress") else null
	var lfx_sz := (m_lfx as Dictionary).size() if m_lfx is Dictionary else -1
	var cards_sz := (m_cards as Array).size() if m_cards is Array else -1
	if _fx_cache.has(id):
		var e: Dictionary = _fx_cache[id]
		if int(e["col"]) == col_rgba and str(e["cup"]) == cup_key 			and e["ff"] == m_ff and e["fs"] == m_fs and e["ic"] == m_ic 			and is_same(e["lfx"], m_lfx) and int(e["lfx_sz"]) == lfx_sz 			and is_same(e["cards"], m_cards) and int(e["cards_sz"]) == cards_sz 			and is_same(e["clfx"], m_clfx) and is_same(e["fc"], m_fc):
			fx_cache_hits += 1
			return e["fx"]
	fx_cache_misses += 1
	var fx: Dictionary = LiquidFxProfile.resolve_bullet(b)
	if not cup.is_empty() and bool(cup.get("has_fx", false)) and LiquidFxProfile.shared().has_method("merge_with_cup"):
		var merged: Variant = LiquidFxProfile.shared().call("merge_with_cup", fx, cup)
		if merged is Dictionary:
			fx = merged
	fx = _merge_multi_fx_fields(b, fx, cup)
	_fx_cache[id] = {
		"col": col_rgba, "cup": cup_key, "ff": m_ff, "fs": m_fs, "ic": m_ic,
		"lfx": m_lfx, "lfx_sz": lfx_sz, "cards": m_cards, "cards_sz": cards_sz,
		"clfx": m_clfx, "fc": m_fc, "fx": fx,
	}
	return fx


## Safely extract and merge multi-effect fields from resolved fx, bullet.liquid_fx meta,
## direct bullet metas (fx_flags / fx_colors / bomb_urgency / fx_scale), and active cup.
## Supports both unified 15-bit fx_flags and 4-channel fx_body_mask/fx_deco_mask/fx_field_mask/fx_shape_mask.
static func _merge_multi_fx_fields(b: Bullet, base_fx: Dictionary, cup: Dictionary) -> Dictionary:
	var raw_meta: Dictionary = {}
	if b != null and b.has_meta("liquid_fx"):
		var mv: Variant = b.get_meta("liquid_fx")
		if mv is Dictionary:
			raw_meta = mv as Dictionary
	var is_compress := false
	if b != null and b.has_meta("is_compress") and bool(b.get_meta("is_compress")):
		is_compress = true
	var cards_has_compress := false
	var cards_has_grow := false
	var card_sources: Array = []
	if b != null and b.has_meta("liquid_fx_cards"):
		card_sources.append(b.get_meta("liquid_fx_cards"))
	for src_c in [raw_meta, base_fx, cup]:
		if src_c.is_empty():
			continue
		if bool(src_c.get("is_compress", false)) or bool(src_c.get("compress", false)):
			is_compress = true
		if src_c.has("size_scale") and float(src_c.get("size_scale", 1.0)) < 0.9:
			is_compress = true
		if src_c.has("scale") and float(src_c.get("scale", 1.0)) < 0.9:
			is_compress = true
		if src_c.has("active_cards"):
			card_sources.append(src_c.get("active_cards"))
	for cs in card_sources:
		if cs is Array:
			for cid in (cs as Array):
				var s_cid := str(cid)
				if s_cid == "geo_compress":
					cards_has_compress = true
				elif s_cid == "geo_grow":
					cards_has_grow = true
	if cards_has_compress and not cards_has_grow:
		is_compress = true

	var has_direct_meta := b != null and (
		b.has_meta("fx_flags") or b.has_meta("fx_colors") or b.has_meta("bomb_urgency")
		or b.has_meta("fx_scale") or b.has_meta("fuse_ratio") or b.has_meta("fuse_time_left")
		or b.has_meta("is_compress")
	)
	var has_any_new := has_direct_meta or is_compress
	if not has_any_new:
		for src in [base_fx, raw_meta, cup]:
			if src.is_empty():
				continue
			if src.has("fx_flags") or src.has("fx_body_mask") or src.has("fx_deco_mask") \
				or src.has("fx_field_mask") or src.has("fx_shape_mask") \
				or src.has("fx_colors") or src.has("fx_color_primary") \
				or src.has("fx_color_secondary") or src.has("fx_scale") or src.has("bomb_urgency") \
				or src.has("fuse_ratio") or src.has("fuse_time_left"):
				has_any_new = true
				break
	if not has_any_new:
		return base_fx
	var out := base_fx.duplicate()
	var flags := int(base_fx.get("fx_flags", 0)) | int(raw_meta.get("fx_flags", 0)) | int(cup.get("fx_flags", 0))
	if b != null and b.has_meta("fx_flags"):
		flags |= int(b.get_meta("fx_flags"))
	var bm := int(base_fx.get("fx_body_mask", 0)) | int(raw_meta.get("fx_body_mask", 0)) | int(cup.get("fx_body_mask", 0))
	var dm := int(base_fx.get("fx_deco_mask", 0)) | int(raw_meta.get("fx_deco_mask", 0)) | int(cup.get("fx_deco_mask", 0))
	var fm := int(base_fx.get("fx_field_mask", 0)) | int(raw_meta.get("fx_field_mask", 0)) | int(cup.get("fx_field_mask", 0))
	var sm := int(base_fx.get("fx_shape_mask", 0)) | int(raw_meta.get("fx_shape_mask", 0)) | int(cup.get("fx_shape_mask", 0))
	var unpacked := FxBatchLayer.unpack_fx_masks({
		"fx_flags": flags,
		"fx_body_mask": bm,
		"fx_deco_mask": dm,
		"fx_field_mask": fm,
		"fx_shape_mask": sm,
	})
	out["fx_flags"] = int(unpacked["fx_flags"])
	out["fx_body_mask"] = int(unpacked["body_mask"])
	out["fx_deco_mask"] = int(unpacked["deco_mask"])
	out["fx_field_mask"] = int(unpacked["field_mask"])
	out["fx_shape_mask"] = int(unpacked["shape_mask"])

	# Colors: prefer direct bullet meta -> raw liquid_fx meta -> resolved base_fx -> cup
	var fx_colors: Variant = null
	if b != null and b.has_meta("fx_colors"):
		fx_colors = b.get_meta("fx_colors")
	elif raw_meta.has("fx_colors"):
		fx_colors = raw_meta.get("fx_colors")
	elif base_fx.has("fx_colors"):
		fx_colors = base_fx.get("fx_colors")
	elif cup.has("fx_colors"):
		fx_colors = cup.get("fx_colors")
	if fx_colors != null:
		out["fx_colors"] = fx_colors

	for ck in ["fx_color_primary", "fx_color_secondary"]:
		if raw_meta.has(ck):
			out[ck] = raw_meta[ck]
		elif base_fx.has(ck):
			out[ck] = base_fx[ck]
		elif cup.has(ck):
			out[ck] = cup[ck]

	var fx_scale := 1.0
	if b != null and b.has_meta("fx_scale"):
		fx_scale = float(b.get_meta("fx_scale"))
	elif raw_meta.has("fx_scale"):
		fx_scale = float(raw_meta.get("fx_scale", 1.0))
	elif base_fx.has("fx_scale"):
		fx_scale = float(base_fx.get("fx_scale", 1.0))
	elif cup.has("fx_scale"):
		fx_scale = float(cup.get("fx_scale", 1.0))
	out["fx_scale"] = clampf(fx_scale, 0.45, 2.2)

	var urgency := 0.0
	var has_explicit_urgency := false
	if b != null and b.has_meta("bomb_urgency"):
		urgency = float(b.get_meta("bomb_urgency"))
		has_explicit_urgency = true
	elif raw_meta.has("bomb_urgency"):
		urgency = float(raw_meta.get("bomb_urgency", 0.0))
		has_explicit_urgency = true
	elif base_fx.has("bomb_urgency"):
		urgency = float(base_fx.get("bomb_urgency", 0.0))
		has_explicit_urgency = true
	elif cup.has("bomb_urgency"):
		urgency = float(cup.get("bomb_urgency", 0.0))
		has_explicit_urgency = true
	out["bomb_urgency"] = clampf(urgency, 0.0, 1.0)

	var fuse_ratio := -1.0
	if b != null and b.has_meta("fuse_ratio"):
		fuse_ratio = clampf(float(b.get_meta("fuse_ratio")), 0.0, 1.0)
	elif raw_meta.has("fuse_ratio"):
		fuse_ratio = clampf(float(raw_meta.get("fuse_ratio", 1.0)), 0.0, 1.0)
	elif base_fx.has("fuse_ratio"):
		fuse_ratio = clampf(float(base_fx.get("fuse_ratio", 1.0)), 0.0, 1.0)
	elif b != null and b.has_meta("fuse_time_left") and b.has_meta("fuse_duration") and float(b.get_meta("fuse_duration")) > 0.001:
		fuse_ratio = clampf(float(b.get_meta("fuse_time_left")) / float(b.get_meta("fuse_duration")), 0.0, 1.0)
	elif raw_meta.has("fuse_time_left") and float(raw_meta.get("fuse_duration", 0.0)) > 0.001:
		fuse_ratio = clampf(float(raw_meta.get("fuse_time_left", 0.0)) / float(raw_meta.get("fuse_duration", 1.0)), 0.0, 1.0)
	elif has_explicit_urgency:
		fuse_ratio = clampf(1.0 - urgency, 0.0, 1.0)
	out["fuse_ratio"] = fuse_ratio
	out["is_compress"] = is_compress
	return out


func _prune_fx_cache(live_ids: Dictionary) -> void:
	if _fx_cache.size() <= live_ids.size():
		return
	for id in _fx_cache.keys():
		if not live_ids.has(id):
			_fx_cache.erase(id)


## Round water bullet with a damped elastic squash-and-stretch in flight.
## Screen axes: left/right squeeze (tall ellipse) -> circle -> top/bottom squeeze
## (wide ellipse) -> circle. sx * sy == 1, preserving the projected area.
## Both amplitude and frequency start high at the muzzle and decay exponentially,
## so the bullet jitters fast and wide right after firing, then slows down and
## settles into a gentle, soft wobble. Every bullet starts at age 0 (phase 0),
## so the muzzle moment is always a clean circle that begins the fast jitter.
## v4: more "Q弹" (jelly) feel. A normalized tanh wave replaces the plain sine so
## the bullet snaps through the circle faster and lingers softly at each squash
## extreme; the muzzle jitter is crisper (5.0 Hz) and a little wider (1.27x), and
## the amplitude decays more slowly so the first 2-3 rebounds stay clearly visible.
const LC_BREATH_AMP_MUZZLE := 0.24 ## peak axis stretch exp(0.24) ~ 1.271x, ratio ~1.62
const LC_BREATH_AMP_TAIL := 0.065 ## late axis stretch exp(0.065) ~ 1.067x, ratio ~1.14
const LC_BREATH_AMP_DECAY := 2.35 ## amplitude decay rate (1/s)
const LC_BREATH_FREQ_MUZZLE := 5.0 ## Hz at the muzzle
const LC_BREATH_FREQ_TAIL := 1.5 ## Hz late in flight
const LC_BREATH_FREQ_DECAY := 2.6 ## frequency decay rate (1/s)
const LC_BREATH_JELLY := 1.60 ## tanh steepness of the jelly wave


## Log-amplitude envelope at flight age t.
static func lc_breath_amp(age: float) -> float:
	var t := maxf(age, 0.0)
	return LC_BREATH_AMP_TAIL + (LC_BREATH_AMP_MUZZLE - LC_BREATH_AMP_TAIL) * exp(-LC_BREATH_AMP_DECAY * t)


## Instantaneous angular frequency (rad/s) at flight age t.
static func lc_breath_omega(age: float) -> float:
	var t := maxf(age, 0.0)
	var w_m := TAU * LC_BREATH_FREQ_MUZZLE
	var w_t := TAU * LC_BREATH_FREQ_TAIL
	return w_t + (w_m - w_t) * exp(-LC_BREATH_FREQ_DECAY * t)


## Analytic integral of lc_breath_omega from 0 to t: strictly increasing.
static func lc_breath_phase(age: float) -> float:
	var t := maxf(age, 0.0)
	var w_m := TAU * LC_BREATH_FREQ_MUZZLE
	var w_t := TAU * LC_BREATH_FREQ_TAIL
	return w_t * t + (w_m - w_t) / LC_BREATH_FREQ_DECAY * (1.0 - exp(-LC_BREATH_FREQ_DECAY * t))


## Screen-axis scale factors at a flight age. phase 0 keeps the spawn circular.
static func lc_breath_scale(age: float, phase: float = 0.0) -> Vector2:
	var wave := lc_breath_wave(lc_breath_phase(age) + phase)
	var k := exp(lc_breath_amp(age) * wave)
	return Vector2(1.0 / k, k)


## v4 jelly wave: tanh(a * sin(phase)) / tanh(a). Smooth everywhere, exactly 0 at
## phase 0 (spawn stays a circle) and exactly +-1 at the extremes, so the peak
## stretch is unchanged by the shaping; it only crosses the circle faster.
static func lc_breath_wave(phase: float) -> float:
	return tanh(LC_BREATH_JELLY * sin(phase)) / tanh(LC_BREATH_JELLY)


func _lc_shape(st: Dictionary, _speed: float, landing: bool, land_squash: float) -> Dictionary:
	var age := maxf(float(st.get("age", 0.0)), 0.0)
	var breath := lc_breath_scale(age, 0.0)
	var sx := breath.x
	var sy := breath.y
	if st.has("impact_age"):
		# Brief elastic rebound after a wall hit, kept on the screen axes.
		var impact_t := maxf(age - float(st["impact_age"]), 0.0)
		var ik := exp(-0.16 * exp(-6.0 * impact_t) * cos(TAU * 3.0 * impact_t))
		sx *= ik
		sy /= ik
	if landing:
		# Ground splat: settle the breathing and spread flat along the floor.
		var lt := clampf(land_squash, 0.0, 1.0)
		sx = lerpf(sx, 1.30, lt)
		sy = lerpf(sy, 1.0 / 1.30, lt)
	var area := sqrt(maxf(sx * sy, 0.0001))
	sx /= area
	sy /= area
	return {"variant": 0, "sx": sx, "sy": sy,
		"along": sx, "side": sy, "screen_axes": true}


func _lc_skin(_dir: Vector2, shape: Dictionary, fx: Dictionary, seed_id: int) -> PackedFloat32Array:
	var skin := PackedFloat32Array()
	skin.resize(SKIN)
	var sx: float = float(shape.get("sx", shape["along"]))
	var sy: float = float(shape.get("sy", shape["side"]))
	for i in SKIN:
		var ang := float(i) / float(SKIN) * TAU
		# Screen-axis ellipse: circle base (variant 0) scaled on X and Y.
		var c := cos(ang)
		var s := sin(ang)
		var k := 1.0 / sqrt(c * c / (sx * sx) + s * s / (sy * sy))
		var r := 1.0
		skin[i] = clampf(r * k, 0.45, 2.2)
	if bool(fx.get("has_fx", false)):
		skin = _apply_fx_skin(skin, fx, seed_id)
	return skin


func _lc_state(b: Bullet, target_dir: Vector2, speed: float, dt: float, fx: Dictionary) -> Dictionary:
	var id := b.get_instance_id()
	var st: Dictionary
	if _vis.has(id) and bool((_vis[id] as Dictionary).get("analytic", false)):
		st = _vis[id]
	else:
		if _vis.has(id):
			var old: Dictionary = _vis[id]
			var blob: SlimeBlobSim = old.get("blob")
			if blob != null and is_instance_valid(blob):
				blob.queue_free()
		_lc_phase_serial = (_lc_phase_serial + 1) % 997
		st = {"analytic": true, "dir": target_dir, "age": 0.0, "prev_speed": speed,
			"launch": 1.0, "squash": 0.0, "blob": null,
			"phase": fposmod(float(_lc_phase_serial) * 2.399963, TAU)}
	var follow := 1.0 - exp(-10.0 * maxf(dt, 0.0))
	var lagged: Vector2 = st["dir"]
	lagged = lagged.lerp(target_dir, follow)
	lagged = target_dir if lagged.length_squared() < 0.0001 else lagged.normalized()
	st["dir"] = lagged
	var age: float = float(st["age"]) + dt
	st["age"] = age
	st["launch"] = clampf(1.0 - age / maxf(launch_window * 2.2, 0.01), 0.0, 1.0)
	var prev: float = float(st["prev_speed"])
	var squash: float = float(st["squash"])
	if prev - speed > 60.0 and prev > 80.0:
		squash = maxf(squash, clampf((prev - speed) / maxf(prev, 1.0) * 1.4, 0.0, 1.0))
	squash = maxf(0.0, squash - dt * 3.2)
	st["squash"] = squash
	st["prev_speed"] = speed
	var landing := b.is_landing()
	var shape := _lc_shape(st, 0.0 if landing else speed, landing, b.landing_progress() if landing else 0.0)
	st["shape"] = shape
	if not st.has("skin"):
		st["skin"] = _circle_skin()
	_vis[id] = st
	return st


func _collect_live_bullets() -> Array[Bullet]:
	var out: Array[Bullet] = []
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight():
				var bb := c as Bullet
				if bb.has_meta("liquid_absorbed"):
					continue
				if bb.has_meta("liquid_pin"):
					bb.global_position = bb.get_meta("liquid_pin")
				out.append(bb)
	return out


func _sync_field_low_cost(delta: float) -> void:
	_apply_low_cost_visibility()
	_begin_cup_fx_frame()
	_frame_fx_by_id.clear()
	var bullets := _collect_live_bullets()
	var dt := clampf(delta, 0.0, 0.05)
	var live_ids: Dictionary = {}
	for b in bullets:
		var id := b.get_instance_id()
		live_ids[id] = true
		var speed := b.velocity.length()
		if b.has_meta("liquid_speed_override"):
			speed = float(b.get_meta("liquid_speed_override"))
		var dir := b.velocity
		dir = Vector2.from_angle(b.rotation) if dir.length_squared() < 0.0001 else dir.normalized()
		var bfx := _fx_cached(b)
		_frame_fx_by_id[id] = bfx
		_lc_state(b, dir, speed, dt, bfx)
	var keep: Array = live_ids.keys()
	_prune_vis(keep)
	_prune_fx_cache(live_ids)
	_last_active_bullets = bullets.size()
	_last_density_lod = density_lod(bullets.size())

	_step_burst_drops(dt)
	_detect_bursts(bullets, live_ids)
	_detect_wall_impacts_low_cost(bullets)
	_step_splashes(dt)
	if _fx_batch_2d != null and is_instance_valid(_fx_batch_2d):
		_fx_batch_2d.step_pools(dt)
	if _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
		_fx_batch_ov.step_pools(dt)

	if perspective_overlay_active():
		if _rect != null:
			_rect.visible = false
		if _lc != null and _lc.mm_2d != null and is_instance_valid(_lc.mm_2d):
			_lc.mm_2d.visible = false
		if _fx_batch_2d != null and is_instance_valid(_fx_batch_2d):
			_fx_batch_2d.clear_entries()
		_end_cup_fx_frame()
		return
	_draw_low_cost_2d(bullets)
	_end_cup_fx_frame()


## Wall splash without a soft ring: leading edge ~= centre distance - visual radius.
func _detect_wall_impacts_low_cost(bullets: Array[Bullet]) -> void:
	if planes.is_empty() and walls.is_empty():
		_wall_armed.clear()
		return
	var live := {}
	for b in bullets:
		var id := b.get_instance_id()
		live[id] = true
		if b.is_landing():
			continue
		var near := _nearest_wall_plane(b.global_position, 400.0)
		if near.is_empty():
			continue
		var wn: Vector2 = near["n"]
		var wd: float = float(near["d"])
		var lead := absf(b.global_position.dot(wn) - wd) - b.liquid_visual_radius()
		var armed := bool(_wall_armed.get(id, true))
		var spd := b.velocity.length()
		if lead > WALL_IMPACT_GAP + b.radius * 1.5:
			_wall_armed[id] = true
			continue
		if armed and lead <= WALL_IMPACT_GAP and spd > 60.0:
			_wall_armed[id] = false
			var st: Dictionary = _vis.get(id, {})
			if not bool(st.get("wall_splash", false)):
				st["wall_splash"] = true
				st["impact_age"] = float(st.get("age", 0.0))
				_vis[id] = st
				spawn_wall_splash(b.global_position - wn * maxf(lead, 0.0), wn, wd, spd, b.radius, b.color)
		elif lead <= WALL_IMPACT_GAP:
			_wall_armed[id] = false
	for k in _wall_armed.keys():
		if not live.has(k):
			_wall_armed.erase(k)


func _resolve_bullet_cocktail(b: Bullet, fx: Dictionary) -> Dictionary:
	var pal_rgba := _frame_palette_rgba if _frame_cup_active else IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON).to_rgba32()
	if fx.has("_cached_cocktail") and int(fx.get("_cached_cocktail_pal", -1)) == pal_rgba:
		return fx["_cached_cocktail"]
	var fx_flags := int(fx.get("fx_flags", 0))
	var has_cocktail_data := fx.has("fx_colors") or fx.has("fx_color_primary") or fx.has("fx_color_secondary")
	var cocktail: Dictionary
	if not has_cocktail_data:
		var base_meta := _bullet_fx_meta(b, fx)
		var base_tint := _palette_bullet_tint(fx.get("tint", b.color), base_meta)
		cocktail = {
			"primary": base_tint,
			"secondary": base_tint,
			"accent": base_tint,
			"has_multi": false,
			"color_count": 0,
			"raw_tint": _is_default_water_tint(fx.get("tint", b.color), base_meta),
		}
	else:
		cocktail = FxBatchLayer.resolve_cocktail_colors(
			fx.get("fx_colors", []),
			fx.get("fx_color_primary", null),
			fx.get("fx_color_secondary", null),
			IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON)
		)
		cocktail["raw_tint"] = true

	# Single-effect vibrant color upgrades (never clobber multi-color cocktail combos)
	if not bool(cocktail.get("has_multi", false)):
		if (fx_flags & FxBatchLayer.FX_BOMB) != 0:
			cocktail["primary"] = Color("#14151A")
			cocktail["secondary"] = Color("#1E2028")
			cocktail["raw_tint"] = true
		elif (fx_flags & FxBatchLayer.FX_OIL) != 0:
			cocktail["primary"] = Color("#121016")
			cocktail["secondary"] = Color("#1D1A22")
			cocktail["raw_tint"] = true
		elif (fx_flags & FxBatchLayer.FX_HOMING) != 0:
			cocktail["primary"] = FxBatchLayer.HOMING_PURPLE
			cocktail["secondary"] = FxBatchLayer.HOMING_GLOW
			cocktail["raw_tint"] = true
		elif (fx_flags & FxBatchLayer.FX_POISON) != 0:
			cocktail["primary"] = FxBatchLayer.TOXIC_EDGE
			cocktail["secondary"] = FxBatchLayer.TOXIC_BUBBLE
			cocktail["raw_tint"] = true
	fx["_cached_cocktail"] = cocktail
	fx["_cached_cocktail_pal"] = pal_rgba
	return cocktail


func _effective_bullet_visual_radius(b: Bullet, fx: Dictionary, lod_r: float) -> float:
	var fx_scl := clampf(float(fx.get("fx_scale", 1.0)), 0.45, 2.2)
	var vis_r := b.liquid_visual_radius() * float(fx.get("metaball_scale", 1.0)) * fx_scl * lod_r
	if bool(fx.get("is_compress", false)):
		vis_r *= 0.62
	return clampf(vis_r, 2.8, MAX_VISUAL_RADIUS)


func _build_fx_batch_entry(b: Bullet, pos: Vector2, dir: Vector2, radius: float, alpha: float, fx: Dictionary, cocktail: Dictionary) -> Dictionary:
	var bm := int(fx.get("fx_body_mask", 0))
	var dm := int(fx.get("fx_deco_mask", 0))
	var fm := int(fx.get("fx_field_mask", 0))
	var sm := int(fx.get("fx_shape_mask", 0))
	var color_count := int(cocktail.get("color_count", 0))
	if (bm | dm | fm | sm) == 0 and color_count < 3:
		return {}
	var bid := b.get_instance_id()
	var urgency := clampf(float(b.get_meta("bomb_urgency")) if b.has_meta("bomb_urgency") else float(fx.get("bomb_urgency", 0.0)), 0.0, 1.0)
	var fuse_ratio := -1.0
	if b.has_meta("fuse_ratio"):
		fuse_ratio = clampf(float(b.get_meta("fuse_ratio")), 0.0, 1.0)
	elif b.has_meta("fuse_time_left") and b.has_meta("fuse_duration") and float(b.get_meta("fuse_duration")) > 0.001:
		fuse_ratio = clampf(float(b.get_meta("fuse_time_left")) / float(b.get_meta("fuse_duration")), 0.0, 1.0)
	else:
		fuse_ratio = float(fx.get("fuse_ratio", -1.0))
	if fuse_ratio < 0.0:
		var st: Dictionary = _vis.get(bid, {})
		var age := float(st.get("age", 0.0))
		fuse_ratio = clampf(1.0 - age / 0.85, 0.0, 1.0)
	if (sm & FxBatchLayer.SHAPE_TIMED_BOMB) != 0 and fuse_ratio <= 0.02:
		var tr: Dictionary = _tracked.get(bid, {})
		if not bool(tr.get("bomb_detonated", false)):
			tr["bomb_detonated"] = true
			_tracked[bid] = tr
			spawn_enemy_hit_fx(b.global_position, FxBatchLayer.FX_BOMB, dir)
	return {
		"pos": pos,
		"dir": dir,
		"radius": radius,
		"body_mask": bm,
		"deco_mask": dm,
		"field_mask": fm,
		"shape_mask": sm,
		"primary": cocktail["primary"],
		"secondary": cocktail["secondary"],
		"accent": cocktail["accent"],
		"has_multi": bool(cocktail.get("has_multi", false)),
		"color_count": color_count,
		"fx_scale": clampf(float(fx.get("fx_scale", 1.0)), 0.45, 2.2),
		"bomb_urgency": urgency,
		"fuse_ratio": fuse_ratio,
		"seed": bid,
		"alpha": alpha,
	}


func _lc_bullet_item(b: Bullet, pos: Vector2, angle: float, radius: float, alpha: float, fx: Dictionary, cocktail_override: Dictionary = {}) -> Dictionary:
	var st: Dictionary = _vis.get(b.get_instance_id(), {})
	var shape: Dictionary = st.get("shape", {"variant": 0, "side": 1.0, "along": 1.0})
	var cocktail := cocktail_override if not cocktail_override.is_empty() else _resolve_bullet_cocktail(b, fx)
	var fx_flags := int(fx.get("fx_flags", 0))
	var is_pierce := (fx_flags & FxBatchLayer.FX_PIERCE) != 0
	var packed_variant := FxBatchLayer.pack_shader_variant(0, fx_flags)
	return {
		"pos": pos,
		"angle": angle,
		"sx": radius * float(shape.get("sx", shape["along"])),
		"sy": radius * float(shape.get("sy", shape["side"])),
		"screen_axes": not is_pierce,
		"variant": packed_variant,
		"tint": cocktail["primary"],
		"secondary_tint": cocktail["secondary"],
		"has_multi_fx": bool(cocktail.get("has_multi", false)),
		"rim": fx.get("rim_color", Color(0.85, 0.97, 1.0)),
		"alpha": alpha,
		"raw_tint": bool(cocktail.get("raw_tint", false)),
	}


func _lc_bead_stretch(age: float, phase: float) -> float:
	# Impact beads start compressed, then rebound into small round jelly drops.
	var deform := -0.22 * exp(-3.5 * age) * cos(TAU * 3.2 * age)
	deform += 0.035 * sin(TAU * 2.0 * age + phase)
	return exp(clampf(deform, -0.26, 0.26))


func _lc_drop_item(pos: Vector2, angle: float, radius: float, stretch: float, alpha: float, col: Color, variant: int = 0) -> Dictionary:
	var along := clampf(stretch, 0.76, 1.32)
	return {
		"pos": pos,
		"angle": angle,
		"sx": radius * 0.9 * along,
		"sy": radius * 0.9 / along,
		"variant": variant,
		"tint": _palette_bullet_tint(col),
		"rim": _palette_bullet_tint(col).lightened(0.55),
		"alpha": alpha,
		"raw_tint": _is_default_water_tint(col),
	}


func _lc_splash_items_world() -> Array:
	var out: Array = []
	var flashes: Array = []
	for c in _splash_cores:
		var age := float(c["age"])
		var t: float = clampf(age / float(c["life"]), 0.0, 1.0)
		if bool(c.get("natural", false)):
			# Flatten and spread on contact, then quickly hand over to flying beads.
			var spread := lerpf(0.85, 1.18, clampf(t / 0.25, 0.0, 1.0))
			var collapse := 1.0 - smoothstep(0.25, 1.0, t)
			var rad := float(c["r0"]) * spread * collapse
			var tangent: Vector2 = c.get("tang", Vector2.UP)
			if rad > 0.5:
				out.append({"world": c["pos"], "angle_w": tangent.angle(), "radius": rad,
					"stretch": lerpf(1.48, 1.12, t), "variant": 4 if t < 0.5 else 0,
					"alpha": 1.0 - smoothstep(0.55, 1.0, t), "color": c["color"], "core": true})
			var flash_life := float(c["flash_life"])
			if age < flash_life:
				var ft := age / flash_life
				var flash_rad := float(c["r0"]) * 0.62 * pow(1.0 - ft, 1.25)
				if flash_rad > 0.5:
					flashes.append({"world": c["pos"], "angle_w": float(c["flash_angle"]),
						"radius": flash_rad, "stretch": 1.0, "alpha": 1.0,
						"color": Color("F2EDE2"), "star": true})
		else:
			# A splash created before switching modes still renders as liquid.
			var rad := float(c["r0"]) * (1.0 - t)
			if rad > 0.5:
				out.append({"world": c["pos"], "angle_w": 0.0, "radius": rad, "stretch": 1.0,
					"alpha": 1.0 - t, "color": c["color"]})
	var cap := maxi(1, max_active_splashes)
	for d in _splashes:
		if out.size() >= cap:
			break
		var v: Vector2 = d["vel"]
		var age := float(d.get("age", 0.0))
		var phase := float(d.get("retro_phase", 0.0))
		var natural := bool(d.get("natural", false))
		var stretch := _lc_bead_stretch(age, phase)
		var alpha := 1.0
		var variant := LCRenderer.variant_for_wobble(age, phase)
		if natural:
			var motion := clampf(v.length() / 2200.0, 0.0, 0.27) * exp(-age * 5.0)
			var rebound := -0.09 * sin(TAU * 4.2 * age) * exp(-age * 8.0)
			stretch = exp(clampf(motion + rebound, -0.18, 0.27))
			var t := age / maxf(float(d["life"]), 0.01)
			alpha = 1.0 - smoothstep(0.55, 1.0, t)
			if t > 0.25:
				variant = 0
		out.append({"world": d["pos"],
			"angle_w": float(d.get("last_angle", v.angle() if v.length_squared() > 1.0 else 0.0)),
			"radius": float(d["radius"]) * 1.15, "stretch": stretch,
			"variant": variant, "alpha": alpha, "color": d["color"], "star": false})
	out.append_array(flashes)
	return out


func _draw_low_cost_2d(bullets: Array[Bullet]) -> void:
	var lc := _lc_renderer()
	lc.ensure_2d()
	var items: Array = []
	for s in _lc_splash_items_world():
		var splash_item := _lc_drop_item(to_local(s["world"]), float(s["angle_w"]) + global_rotation, float(s["radius"]),
			float(s["stretch"]), float(s["alpha"]), s["color"], int(s.get("variant", 0)))
		if bool(s.get("star", false)):
			splash_item["variant"] = LCRenderer.STAR_VARIANT
		elif bool(s.get("core", false)):
			var core_base := sqrt(float(splash_item["sx"]) * float(splash_item["sy"]))
			var core_stretch := float(s["stretch"])
			splash_item["sx"] = core_base * core_stretch
			splash_item["sy"] = core_base / core_stretch
		items.append(splash_item)
	for d in _drops:
		var dd: Vector2 = d.get("dir", Vector2.RIGHT)
		var bead_age := float(d.get("age", 0.0))
		var bead_phase := fposmod(dd.angle(), TAU)
		items.append(_lc_drop_item(to_local(_drop_center(d)), dd.angle(), _drop_radius(d), _lc_bead_stretch(bead_age, bead_phase),
			float(d.get("opacity", 1.0)), d["color"], LCRenderer.variant_for_wobble(bead_age, bead_phase)))
	var lod_r: float = float(_last_density_lod["radius_mul"])
	var lod_a: float = float(_last_density_lod["opacity_mul"])
	var vfx_lod := get_vfx_lod_level()
	var fx_entries: Array = []
	var n := 0
	for b in bullets:
		if n >= LOW_COST_MAX_BULLETS:
			break
		var fx := _fx_cached(b)
		var st: Dictionary = _vis.get(b.get_instance_id(), {})
		var dir: Vector2 = st.get("dir", Vector2.RIGHT)
		var vis_r := _effective_bullet_visual_radius(b, fx, lod_r)
		var op := clampf(b.liquid_opacity() * float(fx.get("opacity_mul", 1.0)) * lod_a, 0.08, 1.0)
		var local_pos := to_local(b.global_position)
		var cocktail := _resolve_bullet_cocktail(b, fx)
		items.append(_lc_bullet_item(b, local_pos, dir.angle(), vis_r, op, fx, cocktail))
		var entry := _build_fx_batch_entry(b, local_pos, dir, vis_r, op, fx, cocktail)
		if not entry.is_empty():
			fx_entries.append(entry)
		n += 1
	_last_rendered_metaballs = n
	low_cost_drawn_instances = lc.upload(lc.mm_2d, items)
	if not fx_entries.is_empty():
		_ensure_fx_batch_2d().set_entries(fx_entries, vfx_lod, _fx_time)
	elif _fx_batch_2d != null and is_instance_valid(_fx_batch_2d):
		_fx_batch_2d.clear_entries()
	if _rect != null:
		_rect.visible = false


func _update_overlay_low_cost() -> void:
	if _pstage == null:
		return
	if not perspective_overlay_active():
		if _ov_layer != null:
			_ov_layer.visible = false
		return
	_ensure_overlay()
	_apply_low_cost_visibility()
	_ov_layer.visible = true
	_begin_proj_frame()
	_begin_cup_fx_frame()
	var lc := _lc_renderer()
	lc.ensure_overlay(_ov_root)
	overlay_bullets = []
	_overlay_fx_auras = []
	_overlay_fx_tethers = []
	var cand_b: Array[Bullet] = []
	var cand_wp: PackedVector2Array = PackedVector2Array()
	var cand_scr: PackedVector2Array = PackedVector2Array()
	var cand_fx: Array[Dictionary] = []
	var cand_pri: PackedFloat32Array = PackedFloat32Array()
	var cand_y: PackedFloat32Array = PackedFloat32Array()
	var parent := get_parent()
	if parent != null:
		for c in parent.get_children():
			if not (c is Bullet and is_instance_valid(c) and (c as Bullet).is_in_flight()):
				continue
			var b := c as Bullet
			if b.has_meta("liquid_absorbed"):
				continue
			var wp := b.global_position
			var y_off := float(b.get_meta("visual_y_offset")) if b.has_meta("visual_y_offset") else 0.0
			var scr := _fast_project_screen(wp, y_off)
			if is_nan(scr.x):
				continue
			if _proj_cull_active and not _proj_cull_rect.has_point(scr):
				continue
			var bid := b.get_instance_id()
			var fx: Dictionary = _frame_fx_by_id[bid] if _frame_fx_by_id.has(bid) else _fx_cached(b)
			var pri := float(fx.get("metaball_scale", 1.0))
			var sfx: Array = fx.get("special_fx", [])
			if not sfx.is_empty():
				if sfx.has("ultimate"):
					pri += 4.0
				if sfx.has("vortex"):
					pri += 2.5
				if sfx.has("tether") or sfx.has("nova"):
					pri += 1.2
			cand_b.append(b)
			cand_wp.append(wp)
			cand_scr.append(scr)
			cand_fx.append(fx)
			cand_pri.append(pri)
			cand_y.append(y_off)
	var cand_count := cand_b.size()
	_last_active_bullets = cand_count
	_last_density_lod = density_lod(_last_active_bullets)
	var lod_r: float = float(_last_density_lod["radius_mul"])
	var lod_a: float = float(_last_density_lod["opacity_mul"])
	var aura_cap := maxi(1, max_active_fx_auras)
	var tether_cap := maxi(0, max_active_tethers)
	if _last_active_bullets > 60:
		aura_cap = mini(aura_cap, 12)
		tether_cap = mini(tether_cap, 8)
	elif _last_active_bullets > 36:
		aura_cap = mini(aura_cap, 18)
		tether_cap = mini(tether_cap, 12)
	var order: Array[int] = []
	order.resize(cand_count)
	for oi in cand_count:
		order[oi] = oi
	if cand_count > LOW_COST_MAX_BULLETS:
		order.sort_custom(func(ia: int, ib: int) -> bool:
			return cand_pri[ia] > cand_pri[ib])
	var items: Array = []
	for s in _lc_splash_items_world():
		var sw: Vector2 = s["world"]
		var sscr := _fast_project_screen(sw)
		if is_nan(sscr.x):
			continue
		if _proj_cull_active and not _proj_cull_rect.has_point(sscr):
			continue
		var sc := _fast_iso_scale_from_screen(sw, sscr)
		var sd := Vector2.from_angle(float(s["angle_w"]))
		var splash_item := _lc_drop_item(sscr, sd.angle(),
			float(s["radius"]) * sc, float(s["stretch"]), float(s["alpha"]), s["color"], int(s.get("variant", 0)))
		if bool(s.get("star", false)):
			splash_item["variant"] = LCRenderer.STAR_VARIANT
		elif bool(s.get("core", false)):
			var core_base := sqrt(float(splash_item["sx"]) * float(splash_item["sy"]))
			var core_stretch := float(s["stretch"])
			splash_item["sx"] = core_base * core_stretch
			splash_item["sy"] = core_base / core_stretch
		items.append(splash_item)
	overlay_splash_count = items.size()
	for d in _drops:
		var dc := to_global(_drop_center(d))
		var dscr := _fast_project_screen(dc)
		if is_nan(dscr.x):
			continue
		if _proj_cull_active and not _proj_cull_rect.has_point(dscr):
			continue
		var scd := _fast_iso_scale_from_screen(dc, dscr)
		var dd: Vector2 = d.get("dir", Vector2.RIGHT)
		dd = dd.normalized() if dd.length_squared() > 0.0001 else Vector2.RIGHT
		var bead_age := float(d.get("age", 0.0))
		var bead_phase := fposmod(dd.angle(), TAU)
		items.append(_lc_drop_item(dscr, dd.angle(), _drop_radius(d) * scd, _lc_bead_stretch(bead_age, bead_phase),
			float(d.get("opacity", 1.0)), d["color"], LCRenderer.variant_for_wobble(bead_age, bead_phase)))
	var vfx_lod := get_vfx_lod_level()
	var fx_entries: Array = []
	var tether_nodes: Array = []
	for ci in mini(cand_count, LOW_COST_MAX_BULLETS):
		var idx := order[ci]
		var b: Bullet = cand_b[idx]
		var wp: Vector2 = cand_wp[idx]
		var scr: Vector2 = cand_scr[idx]
		var fx: Dictionary = cand_fx[idx]
		var bid := b.get_instance_id()
		var st: Dictionary = _vis.get(bid, {})
		var dir: Vector2 = st.get("dir", b.velocity)
		if dir.length_squared() < 0.0001:
			dir = Vector2.from_angle(b.rotation)
		dir = dir.normalized()
		var vis_r := _effective_bullet_visual_radius(b, fx, lod_r)
		var j := _fast_jacobian_from_screen(wp, scr, cand_y[idx])
		var scr_scale := sqrt(absf(j.x.x * j.y.y - j.y.x * j.x.y))
		var sdir := _screen_dir(j, dir)
		var op := clampf(b.liquid_opacity() * float(fx.get("opacity_mul", 1.0)) * lod_a, 0.08, 1.0)
		var screen_r := vis_r * scr_scale
		var cocktail := _resolve_bullet_cocktail(b, fx)
		items.append(_lc_bullet_item(b, scr, sdir.angle(), screen_r, op, fx, cocktail))
		var entry := _build_fx_batch_entry(b, scr, sdir, screen_r, op, fx, cocktail)
		if not entry.is_empty():
			entry["world_pos"] = wp
			entry["world_dir"] = dir
			entry["world_radius"] = vis_r
			fx_entries.append(entry)
		overlay_bullets.append({"screen": scr, "radius": screen_r, "nose": sdir,
			"id": bid, "world": wp, "fx": fx, "low_cost": true})
		if bool(fx.get("has_fx", false)):
			var sfx2: Array = fx.get("special_fx", [])
			var st_name := str(fx.get("surface_style", "glossy"))
			if _overlay_fx_auras.size() < aura_cap and (not sfx2.is_empty() or st_name != "glossy"):
				_overlay_fx_auras.append({
					"world": wp, "screen": scr, "world_r": vis_r, "screen_r": screen_r,
					"style": st_name, "special": sfx2, "tint": fx["tint"], "core": fx["core_color"],
					"rim": fx["rim_color"], "rarity": fx.get("rarity_max", "common"), "seed": bid,
				})
			if sfx2.has("tether"):
				tether_nodes.append({"world": wp, "screen": scr, "color": fx["rim_color"], "core": fx["core_color"]})
	_last_rendered_metaballs = overlay_bullets.size()
	var max_d2 := tether_max_dist * tether_max_dist
	for i in tether_nodes.size():
		if _overlay_fx_tethers.size() >= tether_cap:
			break
		var a_n: Dictionary = tether_nodes[i]
		for k in range(i + 1, tether_nodes.size()):
			if _overlay_fx_tethers.size() >= tether_cap:
				break
			var b_n: Dictionary = tether_nodes[k]
			var d2: float = (a_n["world"] as Vector2).distance_squared_to(b_n["world"] as Vector2)
			if d2 <= max_d2 and d2 > 16.0:
				_overlay_fx_tethers.append({"a": a_n["screen"], "b": b_n["screen"], "color": a_n["color"],
					"core": a_n["core"], "frac": 1.0 - sqrt(d2) / tether_max_dist})
	_end_cup_fx_frame()
	_end_proj_frame()
	low_cost_drawn_instances = lc.upload(lc.mm_ov, items)
	if not fx_entries.is_empty():
		_ensure_fx_batch_overlay().set_entries(fx_entries, vfx_lod, _fx_time)
	elif _fx_batch_ov != null and is_instance_valid(_fx_batch_ov):
		_fx_batch_ov.clear_entries()
	if _ov_root != null:
		var bbc_n := _ov_root.get_node_or_null("OverlayBackBufferCopy") as BackBufferCopy
		if bbc_n != null and bbc_n.visible:
			bbc_n.copy_mode = BackBufferCopy.COPY_MODE_DISABLED
			bbc_n.visible = false
	if _ov_rect != null:
		_ov_rect.visible = false
		_ov_mat.set_shader_parameter("bullet_count", 0)
	if _ov_splash_rect != null:
		# Kept as a zero-area marker (no pixels, shader count 0) so overlay
		# visibility checks still see the splash layer while sprites draw it.
		_ov_splash_rect.visible = overlay_splash_count > 0
		_ov_splash_rect.size = Vector2.ZERO
		_ov_splash_mat.set_shader_parameter("bullet_count", 0)
	overlay_ring_count = _splash_rings.size()
	overlay_engine_fx_count = mini(_active_if_engine_fx().size(), _overlay_engine_fx_cap())
	sync_3d_ground_fx()
	if _ov_fx != null:
		_ov_fx.queue_redraw()
	_hide_stage_bullet_sprites()


## Runtime hit-ring palette. Default hit_ring (#D33A3D) keeps the original look:
## charcoal ink ring + Bayer band, crimson star, inverted ink label with surface text.
## A custom hit_ring recolours the main ring, Bayer band, star and label.
static func _print_hit_colors() -> Dictionary:
	var ink := IFUITheme.palette_color("ink", IFUITheme.INK)
	var surf := IFUITheme.palette_color("surface", IFUITheme.SURFACE)
	var hit := IFUITheme.palette_color("hit_ring", IFUITheme.CRIMSON)
	var ink_default := ink.to_html(false) == IFUITheme.INK.to_html(false)
	var surf_default := surf.to_html(false) == IFUITheme.SURFACE.to_html(false)
	var ring_ink := Color(0.180, 0.180, 0.180) if ink_default else ink
	var label_text := Color(0.988, 1.0, 1.0) if surf_default else surf
	if hit.to_html(false) == IFUITheme.CRIMSON.to_html(false):
		return {"ring": ring_ink, "star": Color(0.827, 0.227, 0.239), "label_box": ring_ink, "label": label_text}
	return {"ring": hit, "star": hit, "label_box": hit, "label": label_text}


const DEFAULT_WATER_TINT := Color("#7fd8ff")


## Default (no element override) water bullets: neutral / #7FD8FF / is_default_tint.
static func _bullet_fx_meta(b: Node, fx: Dictionary) -> Dictionary:
	if bool(fx.get("is_default_tint", false)):
		return fx
	if b != null and b.has_meta("liquid_fx"):
		var raw: Variant = b.get_meta("liquid_fx")
		if raw is Dictionary and bool((raw as Dictionary).get("is_default_tint", false)):
			var merged := fx.duplicate()
			merged["is_default_tint"] = true
			return merged
	return fx


static func _is_default_water_tint(tint: Color, fx: Dictionary = {}) -> bool:
	if bool(fx.get("is_default_tint", false)):
		return true
	return tint.to_html(false) == DEFAULT_WATER_TINT.to_html(false)


static func _palette_bullet_tint(tint: Color, fx: Dictionary = {}) -> Color:
	if _is_default_water_tint(tint, fx):
		return IFUITheme.palette_color("bullet_primary", IFUITheme.CRIMSON)
	return tint
