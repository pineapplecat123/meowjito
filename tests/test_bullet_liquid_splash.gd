extends GutTest
## Liquid impact splash (水爆开) on wall impact and enemy hit.

const DT := 1.0 / 60.0


func _world_with_field() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	field.name = "LiquidField"
	root.add_child(field)
	return {"root": root, "field": field}


func _pinned(root: Node, pos: Vector2, vel: Vector2, radius := 15.0) -> Bullet:
	var b := Bullet.new()
	b.setup(pos, vel.normalized(), vel.length(), 1.0, 6.0, radius, Color(0.38, 0.76, 1.0), "liquid", "tin")
	root.add_child(b)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", pos)
	b.set_meta("liquid_speed_override", vel.length())
	b.velocity = vel
	return b


func _enemy(pos: Vector2) -> Enemy:
	var e := Enemy.new()
	e.setup(CombatBalance.load_defaults(), null, pos)
	add_child_autofree(e)
	e.global_position = pos
	e.hp = 9999.0
	e.max_hp = 9999.0
	return e


func test_wall_impact_spawns_splash_on_legal_side_and_cleans_up() -> void:
	var w := _world_with_field()
	var field: BulletLiquidField = w["field"]
	var wall_x := 900.0
	field.add_plane(Vector2(-1, 0), Vector2(wall_x, 0)) # legal side: x <= wall_x
	var speed := 900.0
	var b := _pinned(w["root"], Vector2(300, 300), Vector2.RIGHT * speed)
	var pos := Vector2(300, 300)
	var stopped := false
	var spawned_at := -1
	var spawn_count := 0
	for i in 120:
		if not stopped:
			pos.x += speed * DT
			if pos.x >= wall_x - b.radius * 1.25:
				pos.x = wall_x - b.radius * 1.25
				stopped = true
				b.velocity = Vector2.ZERO
				b.set_meta("liquid_speed_override", 0.0)
		b.set_meta("liquid_pin", pos)
		b.global_position = pos
		field._process(DT)
		if spawned_at < 0 and field.splash_wall_events > 0:
			spawned_at = i
			spawn_count = field.splash_drop_count()
	assert_eq(field.splash_wall_events, 1, "wall impact splashes exactly once")
	assert_gte(spawned_at, 0)
	assert_gt(spawn_count, 0, "splash droplets exist right after impact")
	var worst := -INF
	var finite := true
	for k in 90:
		field._process(DT)
		for d in field.splash_drops():
			var p: Vector2 = d["pos"]
			var v: Vector2 = d["vel"]
			finite = finite and is_finite(p.x) and is_finite(p.y) and is_finite(v.x) and is_finite(v.y)
			# Droplet centre must stay on the legal side, at least its own radius away from the face.
			worst = maxf(worst, p.x + float(d["radius"]) * 0.5 - wall_x)
	assert_true(finite, "finite splash positions/velocities")
	assert_lte(worst, 0.0, "no splash droplet crosses the wall face (worst %.2f)" % worst)
	for k in 120:
		field._process(DT)
	assert_eq(field.splash_drop_count(), 0, "splash droplets cleaned up after expiry")
	assert_eq(field._splash_rings.size(), 0, "rings cleaned up")
	assert_eq(field._splash_cores.size(), 0, "cores cleaned up")


func test_enemy_hit_spawns_splash_and_scales_with_speed_and_radius() -> void:
	var counts := {}
	var speeds := {}
	for cfg in [[560.0, 15.0], [1300.0, 15.0], [1300.0, 26.0]]:
		var w := _world_with_field()
		var field: BulletLiquidField = w["field"]
		var b := Bullet.new()
		b.setup(Vector2(100, 100), Vector2.RIGHT, cfg[0], 1.0, 3.0, cfg[1], Color(0.38, 0.76, 1.0), "liquid", "tin")
		w["root"].add_child(b)
		b.set_physics_process(false)
		b.velocity = Vector2.RIGHT * cfg[0]
		for i in 5:
			b.global_position += b.velocity * DT
			field._process(DT)
		var e := _enemy(b.global_position + Vector2(b.radius + 18.0, 0))
		var hit_near := b.global_position
		b._on_hit_node(e)
		field._process(DT)
		assert_eq(field.splash_enemy_events, 1, "enemy hit spawns one splash")
		var n := field.splash_drop_count()
		assert_gt(n, 5, "several splash droplets on enemy hit")
		var vmax := 0.0
		for d in field.splash_drops():
			var p: Vector2 = d["pos"]
			var v: Vector2 = d["vel"]
			assert_true(is_finite(p.x) and is_finite(p.y) and is_finite(v.x) and is_finite(v.y))
			assert_lt(p.distance_to(hit_near), 80.0, "droplets start at the hit location")
			vmax = maxf(vmax, v.length())
		counts[str(cfg)] = n
		speeds[str(cfg)] = vmax
		for k in 150:
			field._process(DT)
		assert_eq(field.splash_drop_count(), 0, "enemy splash cleaned up")
		b.queue_free()
	assert_gt(float(speeds[str([1300.0, 15.0])]), float(speeds[str([560.0, 15.0])]), "faster shot → faster spray")
	assert_gte(int(counts[str([1300.0, 26.0])]), int(counts[str([1300.0, 15.0])]), "bigger blob → at least as many droplets")
	assert_gt(float(speeds[str([1300.0, 26.0])]), float(speeds[str([1300.0, 15.0])]), "bigger blob → stronger spray")


func test_splash_droplet_cap() -> void:
	var w := _world_with_field()
	var field: BulletLiquidField = w["field"]
	for i in 20:
		field.spawn_enemy_splash(Vector2(100, 100), Vector2.RIGHT, 1300.0, 26.0, Color(0.38, 0.76, 1.0), Vector2(130, 100), 18.0)
	assert_lte(field.splash_drop_count(), BulletLiquidField.SPLASH_MAX_DROPS, "active splash droplets capped")
