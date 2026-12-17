extends GutTest
## Soft-body slime liquid bullets (ring PBD) + watery metaball field.


const DT := 1.0 / 60.0
const CRUISE := 520.0


func _world_with_field() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	root.add_child(field)
	return {"root": root, "field": field}


func _spawn(root: Node, speed := CRUISE, life := 3.0) -> Bullet:
	var b := Bullet.new()
	b.setup(Vector2(100, 100), Vector2.RIGHT, speed, 1.0, life, 14.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	root.add_child(b)
	return b


func test_soft_blob_seeds_ring() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE, 3.0)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	w["field"]._process(DT)
	var id := b.get_instance_id()
	assert_true(w["field"]._vis.has(id), "soft state created")
	var st: Dictionary = w["field"]._vis[id]
	var blob: SlimeBlobSim = st["blob"]
	assert_not_null(blob)
	assert_gte(blob.point_n(), 16, "closed soft ring")
	assert_eq(st["skin"].size(), BulletLiquidField.SKIN)
	assert_true(blob.is_single_blob(), "ring stays one blob")


func test_speed_pulse_deforms_but_stays_connected() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE, 3.0)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	b.set_meta("liquid_speed_override", CRUISE)
	for i in 10:
		w["field"]._process(DT)
	var st0: Dictionary = w["field"]._vis[b.get_instance_id()]
	var blob: SlimeBlobSim = st0["blob"]
	var b0 := blob.bounds().size
	# Hard accel / decel pulses.
	for i in 25:
		var spd := CRUISE * (1.8 if i % 8 < 3 else 0.35)
		b.set_meta("liquid_speed_override", spd)
		b.velocity = Vector2.RIGHT * spd
		w["field"]._process(DT)
	assert_true(blob.is_single_blob(), "soft body must not tear")
	var b1 := blob.bounds().size
	var aspect0 := maxf(b0.x, 1.0) / maxf(b0.y, 1.0)
	var aspect1 := maxf(b1.x, 1.0) / maxf(b1.y, 1.0)
	assert_gt(absf(aspect1 - aspect0) + absf(b1.x - b0.x) / 20.0, 0.02, "should visibly deform")


func test_wall_plane_squashes_blob() -> void:
	var w := _world_with_field()
	w["field"].add_plane(Vector2(0, -1), Vector2(0, 240))
	var b := _spawn(w["root"], 200.0, 4.0)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", 0.0)
	b.velocity = Vector2.ZERO
	w["field"]._process(DT)
	var blob: SlimeBlobSim = w["field"]._vis[b.get_instance_id()]["blob"]
	# Drop the pin and shove downward into the floor.
	b.remove_meta("liquid_pin")
	b.global_position = Vector2(200, 200)
	for i in 55:
		b.velocity = Vector2(0, 420)
		b.global_position += b.velocity * DT
		w["field"]._process(DT)
	var maxy := -INF
	for i in blob.py.size():
		maxy = maxf(maxy, blob.py[i])
	assert_lt(maxy, 255.0, "soft ring should not fall through floor plane")
	assert_true(blob.is_single_blob())


func test_two_bullets_fuse_into_one_soft_mass() -> void:
	var w := _world_with_field()
	w["field"].merge_mul = 0.95
	w["field"].contact_mul = 1.15
	w["field"].merge_after_frames = 3
	w["field"].fuse_pull = 0.45
	var a := _spawn(w["root"], 120.0, 5.0)
	var b := _spawn(w["root"], 120.0, 5.0)
	a.set_physics_process(false)
	b.set_physics_process(false)
	a.set_meta("liquid_pin", Vector2(180, 200))
	b.set_meta("liquid_pin", Vector2(220, 200))
	a.set_meta("liquid_speed_override", 40.0)
	b.set_meta("liquid_speed_override", 40.0)
	a.velocity = Vector2.RIGHT * 40.0
	b.velocity = Vector2.LEFT * 40.0
	a.global_position = Vector2(180, 200)
	b.global_position = Vector2(220, 200)
	w["field"]._process(DT)
	assert_eq(w["field"].soft_blob_count(), 2)
	# Walk them into each other.
	for i in 50:
		var t := float(i) / 50.0
		a.set_meta("liquid_pin", Vector2(180, 200).lerp(Vector2(200, 200), t))
		b.set_meta("liquid_pin", Vector2(220, 200).lerp(Vector2(200, 200), t))
		a.global_position = a.get_meta("liquid_pin")
		b.global_position = b.get_meta("liquid_pin")
		w["field"]._process(DT)
		if w["field"].soft_blob_count() <= 1:
			break
	assert_lte(w["field"].soft_blob_count(), 1, "overlapping soft bullets should fuse")
	# One bullet absorbed.
	var live := 0
	for c in w["root"].get_children():
		if c is Bullet and is_instance_valid(c) and not c.has_meta("liquid_absorbed") and not c._spent:
			live += 1
	assert_eq(live, 1, "guest bullet absorbed into host")
	assert_eq(w["field"].burst_events, 0, "fusion must not splash-burst")


func test_shader_packs_real_bullets_before_drops() -> void:
	var w := _world_with_field()
	var seed_b := _spawn(w["root"], 200.0, 2.0)
	seed_b.set_meta("liquid_pin", Vector2(50, 50))
	seed_b.set_meta("liquid_speed_override", 200.0)
	seed_b.set_physics_process(false)
	seed_b.velocity = Vector2.RIGHT * 200.0
	w["field"]._process(DT)
	# Inject many burst-like drops to overflow slots.
	var skin := PackedFloat32Array()
	skin.resize(BulletLiquidField.SKIN)
	for i in BulletLiquidField.SKIN:
		skin[i] = 1.0
	for i in 40:
		w["field"]._drops.append({
			"kind": "burst",
			"pos": Vector2(10 + i, 10),
			"vel": Vector2.ZERO,
			"radius": 2.0 + float(i) * 0.01,
			"r0": 3.0,
			"life": 2.0,
			"age": 0.0,
			"color": Color.WHITE,
			"dir": Vector2.RIGHT,
			"skin": skin,
			"opacity": 1.0,
		})
	assert_gt(w["field"].drop_count(), BulletLiquidField.MAX_BULLETS)

	var real: Array = [seed_b]
	for i in 7:
		var b := _spawn(w["root"], 200.0, 2.0)
		b.set_meta("liquid_pin", Vector2(80 + i * 30, 120))
		b.set_meta("liquid_speed_override", 200.0)
		b.set_physics_process(false)
		b.velocity = Vector2.RIGHT * 200.0
		real.append(b)

	w["field"]._process(DT)
	var count: int = int(w["field"]._mat.get_shader_parameter("bullet_count"))
	assert_eq(count, BulletLiquidField.MAX_BULLETS, "shader packed full")
	var pos_r: PackedVector4Array = w["field"]._mat.get_shader_parameter("bullet_pos_r")
	for i in real.size():
		assert_gt(pos_r[i].z, 10.0, "slot %d reserved for a real bullet" % i)


func test_drops_do_not_create_bullet_nodes() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE, 3.0)
	b.set_meta("liquid_pin", Vector2(100, 100))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 30:
		w["field"]._process(DT)
	# Force a burst manually.
	w["field"]._spawn_burst({
		"pos": Vector2(100, 100),
		"radius": 12.0,
		"color": Color.WHITE,
		"dir": Vector2.RIGHT,
	}, 42)
	for i in 20:
		w["field"]._process(DT)
	var bullet_nodes: int = 0
	for c in w["root"].get_children():
		if c is Bullet:
			bullet_nodes += 1
	assert_eq(bullet_nodes, 1, "burst beads are field data only — no extra Bullet nodes")


func test_skin_samples_follow_soft_ring() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE, 3.0)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 15:
		w["field"]._process(DT)
	var skin: PackedFloat32Array = w["field"]._vis[b.get_instance_id()]["skin"]
	var amin := INF
	var amax := -INF
	for i in skin.size():
		amin = minf(amin, skin[i])
		amax = maxf(amax, skin[i])
	assert_gt(amin, 0.3)
	assert_lt(amax, 3.0)
	assert_gt(amax - amin, 0.02, "soft oval / deformation should vary skin")


func _extent(blob: SlimeBlobSim, axis: Vector2) -> float:
	var c := blob.com()
	var lo := INF
	var hi := -INF
	for i in blob.point_n():
		var d := (Vector2(blob.px[i], blob.py[i]) - c).dot(axis)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return hi - lo


func _pinned(root: Node, pos: Vector2, vel: Vector2) -> Bullet:
	var b := _spawn(root, maxf(vel.length(), 1.0), 6.0)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", pos)
	b.global_position = pos
	b.velocity = vel
	b.set_meta("liquid_speed_override", vel.length())
	return b


func test_launch_inertia_stretches_lengthwise() -> void:
	var w := _world_with_field()
	var b := _pinned(w["root"], Vector2(200, 200), Vector2.RIGHT * 1200.0)
	var field: BulletLiquidField = w["field"]
	var best := 0.0
	for i in 7:
		field._process(DT)
		var blob: SlimeBlobSim = field._vis[b.get_instance_id()]["blob"]
		best = maxf(best, _extent(blob, Vector2.RIGHT) / maxf(_extent(blob, Vector2.DOWN), 1.0))
	assert_gt(best, 1.3, "muzzle launch should stretch the liquid along flight (got %.2f)" % best)


func test_sudden_stop_forward_squash() -> void:
	var w := _world_with_field()
	var field: BulletLiquidField = w["field"]
	var b := _pinned(w["root"], Vector2(200, 200), Vector2.RIGHT * 900.0)
	for i in 14:
		field._process(DT)
	var blob: SlimeBlobSim = field._vis[b.get_instance_id()]["blob"]
	# Let it settle shape reference then stop dead.
	var before := _extent(blob, Vector2.RIGHT) / maxf(_extent(blob, Vector2.DOWN), 1.0)
	b.velocity = Vector2.ZERO
	b.set_meta("liquid_speed_override", 0.0)
	var min_ratio := INF
	for i in 12:
		field._process(DT)
		min_ratio = minf(min_ratio, _extent(blob, Vector2.RIGHT) / maxf(_extent(blob, Vector2.DOWN), 1.0))
	assert_lt(min_ratio, before * 0.85, "sudden stop should squash along flight (before %.2f, min %.2f)" % [before, min_ratio])
	assert_true(blob.is_single_blob())


func test_flight_forms_streamlined_teardrop_not_pancake() -> void:
	var w := _world_with_field()
	var field: BulletLiquidField = w["field"]
	var st := _pinned(w["root"], Vector2(200, 200), Vector2.ZERO)
	var f := _pinned(w["root"], Vector2(200, 500), Vector2.RIGHT * 1500.0)
	var sum := 0.0
	var cnt := 0
	var min_ratio := INF
	for i in 40:
		# constant speed: isolate aerodynamic shape from deceleration inertia
		f.set_meta("liquid_speed_override", 1500.0)
		f.velocity = Vector2.RIGHT * 1500.0
		field._process(DT)
		if i >= 10:
			var fbb: SlimeBlobSim = field._vis[f.get_instance_id()]["blob"]
			var rr := _extent(fbb, Vector2.RIGHT) / maxf(_extent(fbb, Vector2.DOWN), 1.0)
			sum += rr
			cnt += 1
			min_ratio = minf(min_ratio, rr)
	var sb: SlimeBlobSim = field._vis[st.get_instance_id()]["blob"]
	var still_ratio := _extent(sb, Vector2.RIGHT) / maxf(_extent(sb, Vector2.DOWN), 1.0)
	var mean_ratio := sum / float(cnt)
	assert_gt(mean_ratio, 1.25, "in flight the drop should be elongated along velocity (mean %.2f)" % mean_ratio)
	assert_gt(mean_ratio, still_ratio * 1.1, "flight shape should be more streamlined than stationary (still %.2f, fly %.2f)" % [still_ratio, mean_ratio])
	assert_gt(min_ratio, 1.0, "in flight the drop must never become a sideways pancake (min %.2f)" % min_ratio)


func test_high_speed_and_stop_stay_finite() -> void:
	var w := _world_with_field()
	var field: BulletLiquidField = w["field"]
	var b := _pinned(w["root"], Vector2(300, 300), Vector2.RIGHT * 4000.0)
	for i in 20:
		b.velocity = Vector2.RIGHT.rotated(float(i) * 0.15) * 4000.0
		b.set_meta("liquid_speed_override", 4000.0)
		field._process(DT)
	b.velocity = Vector2.ZERO
	b.set_meta("liquid_speed_override", 0.0)
	for i in 20:
		field._process(DT)
	var blob: SlimeBlobSim = field._vis[b.get_instance_id()]["blob"]
	for i in blob.point_n():
		assert_true(is_finite(blob.px[i]) and is_finite(blob.py[i]), "vertex finite")
	assert_gt(absf(blob.current_area()), 20.0, "blob not collapsed")
	assert_true(blob.is_single_blob())
