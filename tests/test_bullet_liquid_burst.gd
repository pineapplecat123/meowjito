extends GutTest

## Bullet end -> burst into several small beads in the shared metaball field.


const DT := 1.0 / 60.0
const CRUISE := 1120.0


func _world_with_field() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	root.add_child(field)
	return {"root": root, "field": field}


func _spawn(root: Node2D, pos: Vector2 = Vector2.ZERO, life: float = 0.8) -> Bullet:
	var bal := CombatBalance.load_defaults()
	var b := Bullet.new()
	b.muzzle_speed_mul = bal.get_float("bullet", "muzzle_speed_mul", b.muzzle_speed_mul)
	b.end_speed_mul = bal.get_float("bullet", "end_speed_mul", b.end_speed_mul)
	b.landing_seconds = bal.get_float("bullet", "landing_seconds", b.landing_seconds)
	b.setup(pos, Vector2.RIGHT, CRUISE, 1.0, life, 15.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	root.add_child(b)
	return b


func _enemy(pos: Vector2) -> Enemy:
	var e := Enemy.new()
	e.setup(CombatBalance.load_defaults(), null, pos)
	add_child_autofree(e)
	e.global_position = pos
	e.hp = 9999.0
	e.max_hp = 9999.0
	return e


func _burst_drops(field: BulletLiquidField) -> Array:
	var out: Array = []
	for d in field._drops:
		if str(d.get("kind", "")) == "burst":
			out.append(d)
	return out


func _step(w: Dictionary) -> void:
	w["field"]._process(DT)


func test_hit_enemy_bursts_into_several_beads() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	var e := _enemy(Vector2(300, 0))
	for i in 8:
		b._physics_process(DT)
		_step(w)
	assert_eq(w["field"].burst_events, 0, "no burst while flying")
	var hit_pos := b.global_position
	b._on_hit_node(e)
	assert_true(b._spent, "hit without pierce/bounce/drill ends the bullet")
	_step(w)
	var beads := _burst_drops(w["field"])
	assert_between(beads.size(), 5, 8, "5-8 burst beads on hit end")
	assert_eq(w["field"].burst_events, 1)
	for d in beads:
		assert_lt((d["pos"] as Vector2).distance_to(hit_pos), b.radius * 1.0, "beads start at the end point")
	# Sizes differ a little.
	var rmin := INF
	var rmax := 0.0
	for d in beads:
		rmin = minf(rmin, float(d["radius"]))
		rmax = maxf(rmax, float(d["radius"]))
	assert_gt(rmax, rmin, "bead sizes vary")


func test_landing_end_bursts_when_puddle_fades() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	var guard := 0
	while not b.is_landing() and guard < 600:
		b._physics_process(DT)
		_step(w)
		guard += 1
	assert_true(b.is_landing(), "range limit starts landing splat")
	var land_pos := b.global_position
	var burst_at_opacity := -1.0
	var burst_pos_err := 0.0
	guard = 0
	while not b._spent and guard < 600:
		b._physics_process(DT)
		_step(w)
		if burst_at_opacity < 0.0 and w["field"].burst_events > 0:
			burst_at_opacity = b.liquid_opacity()
			for d in _burst_drops(w["field"]):
				burst_pos_err = maxf(burst_pos_err, (d["pos"] as Vector2).distance_to(land_pos))
		guard += 1
	assert_true(b._spent, "landing finished")
	_step(w)
	_step(w)
	assert_eq(w["field"].burst_events, 1, "burst exactly once for the landing end")
	assert_gte(burst_at_opacity, 0.0, "burst happened")
	assert_lt(burst_at_opacity, BulletLiquidField.BODY_VISIBLE_OPACITY, "burst only once the puddle faded out")
	assert_gt(burst_at_opacity, 0.2, "burst right as the puddle fades, not long after")
	assert_lt(burst_pos_err, b.radius * 0.5, "burst at the landing spot")


func test_drill_end_bursts() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	_step(w)
	b._drill_pending_free = true
	b._physics_process(DT)
	assert_true(b._spent)
	_step(w)
	assert_eq(w["field"].burst_events, 1, "drill end bursts")


func test_pierce_does_not_burst() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	var e := _enemy(Vector2(300, 0))
	b.pierce_left = 1
	_step(w)
	b._on_hit_node(e)
	_step(w)
	assert_false(b._spent, "pierce keeps the bullet")
	assert_eq(w["field"].burst_events, 0, "pierce: no burst")
	assert_eq(_burst_drops(w["field"]).size(), 0)


func test_bounce_does_not_burst() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	var e := _enemy(Vector2(300, 0))
	b.bounces_left = 1
	_step(w)
	b._on_hit_node(e)
	_step(w)
	assert_false(b._spent, "bounce keeps the bullet")
	assert_eq(w["field"].burst_events, 0, "bounce: no burst")


func test_burst_beads_scatter_shrink_and_go_away() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	_step(w)
	var end_pos := b.global_position
	b._spent = true
	b.queue_free()
	_step(w)
	var beads := _burst_drops(w["field"])
	assert_between(beads.size(), 5, 8)
	var r0: Array = []
	for d in beads:
		r0.append(float(d["radius"]))
	# Scatter outward: distance from end point grows.
	var spread_early := 0.0
	for d in beads:
		spread_early += (d["pos"] as Vector2).distance_to(end_pos)
	for i in 12:
		_step(w)
	beads = _burst_drops(w["field"])
	var spread_mid := 0.0
	for d in beads:
		spread_mid += (d["pos"] as Vector2).distance_to(end_pos)
	assert_gt(spread_mid, spread_early + 10.0, "beads scatter outward")
	# Directions cover more than one side.
	var dirs: Array = []
	for d in beads:
		var v: Vector2 = (d["pos"] as Vector2) - end_pos
		if v.length() > 0.01:
			dirs.append(v.normalized())
	var opposite := false
	for i in dirs.size():
		for j in range(i + 1, dirs.size()):
			if (dirs[i] as Vector2).dot(dirs[j]) < -0.3:
				opposite = true
	assert_true(opposite, "beads fly to different sides")
	# Shrink and remove.
	var smaller := false
	for i in 60:
		_step(w)
		var now := _burst_drops(w["field"])
		for d in now:
			if float(d["radius"]) < float(d["r0"]) * 0.8:
				smaller = true
	assert_true(smaller or _burst_drops(w["field"]).is_empty(), "beads shrink")
	assert_eq(_burst_drops(w["field"]).size(), 0, "beads gone after their life")


func test_burst_beads_are_visual_only() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	var layer := b.collision_layer
	var mask := b.collision_mask
	_step(w)
	b._spent = true
	b.queue_free()
	_step(w)
	assert_gt(_burst_drops(w["field"]).size(), 0)
	var bullet_nodes := 0
	var areas := 0
	for c in w["root"].get_children():
		if c is Bullet:
			bullet_nodes += 1
		if c is CollisionObject2D:
			areas += 1
	assert_eq(bullet_nodes, 1, "burst adds no Bullet nodes (only the spent one, pending free)")
	assert_eq(areas, 1, "burst adds no collision objects")
	assert_eq(b.collision_layer, layer)
	assert_eq(b.collision_mask, mask)


func test_burst_beads_do_not_take_real_bullet_slots() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"])
	_step(w)
	b._spent = true
	b.queue_free()
	_step(w)
	assert_gt(_burst_drops(w["field"]).size(), 0)
	var real: Array = []
	for i in 4:
		var nb := _spawn(w["root"], Vector2(40.0 * i, 200))
		real.append(nb)
	_step(w)
	var pos_r: PackedVector4Array = w["field"]._mat.get_shader_parameter("bullet_pos_r")
	var count: int = int(w["field"]._mat.get_shader_parameter("bullet_count"))
	assert_gte(count, real.size())
	for i in real.size():
		assert_gt(pos_r[i].z, 10.0, "slot %d reserved for a real bullet" % i)
