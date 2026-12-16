extends GutTest
## Smoke tests for standalone LiquidFlowSim (not game bullets).


func _make_sim() -> LiquidFlowSim:
	var sim := LiquidFlowSim.new()
	sim.particle_radius = 8.0
	sim.interact_h = 24.0
	sim.gas_k = 160.0
	sim.rest_dens_mul = 0.85
	sim.viscosity = 30.0
	sim.cohesion = 55.0
	sim.world_damp = 0.5
	sim.substeps = 4
	sim.wall_bounce = 0.0
	sim.wall_friction = 0.7
	return sim


func test_spawn_disk_packs_particles() -> void:
	var sim := _make_sim()
	add_child_autofree(sim)
	sim.gravity_enabled = false
	sim.spawn_disk(Vector2.ZERO, 40.0, 40, 0.0)
	assert_eq(sim.particle_count(), 40)
	var b := sim.bounds()
	assert_gt(b.size.x, 10.0)
	assert_gt(b.size.y, 10.0)
	assert_lt(b.size.x, 100.0)
	assert_lt(b.size.y, 100.0)


func test_gravity_moves_com_downward() -> void:
	var sim := _make_sim()
	add_child_autofree(sim)
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 2500)
	sim.world_damp = 0.05
	sim.cohesion = 20.0
	sim.gas_k = 80.0
	sim.viscosity = 10.0
	sim.clear_walls()
	sim.spawn_disk(Vector2(0, 0), 24.0, 24, 0.0, Vector2.ZERO)
	var y0 := sim.com().y
	for _i in 50:
		sim._sph_step(1.0 / 60.0)
	var y1 := sim.com().y
	assert_gt(y1, y0 + 20.0, "COM should fall under gravity")


func test_zero_g_keeps_gravity_off() -> void:
	var sim := _make_sim()
	add_child_autofree(sim)
	sim.gravity_enabled = false
	sim.world_damp = 2.5
	sim.cohesion = 80.0
	sim.gas_k = 120.0
	sim.spawn_disk(Vector2(0, 0), 28.0, 30, 0.0, Vector2.ZERO)
	for _i in 30:
		sim._sph_step(1.0 / 60.0)
	var y0 := sim.com().y
	for _i in 40:
		sim._sph_step(1.0 / 60.0)
	var y1 := sim.com().y
	# Without gravity, COM should not steadily fall the way a free blob does under g.
	assert_lt(absf(y1 - y0), 50.0, "zero-g COM should not free-fall")


func test_wall_blocks_fall() -> void:
	var sim := _make_sim()
	add_child_autofree(sim)
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1400)
	sim.world_damp = 1.0
	sim.gas_k = 120.0
	sim.cohesion = 40.0
	sim.add_plane(Vector2(0, -1), Vector2(0, 100))
	sim.add_plane(Vector2(1, 0), Vector2(-90, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(90, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -20))
	sim.spawn_disk(Vector2(0, 30), 26.0, 28, 0.0, Vector2(0, 10))
	for _i in 80:
		var sub := (1.0 / 60.0) / float(sim.substeps)
		for _s in sim.substeps:
			sim._sph_step(sub)
			sim._collide_walls()
	var c := sim.com()
	var maxy := -INF
	for i in sim.py.size():
		maxy = maxf(maxy, sim.py[i])
	assert_lt(maxy, 112.0, "no particle should fall through the floor")
	assert_lt(c.y, 108.0, "COM should stay above / on the floor")
	assert_gt(c.y, 35.0, "liquid should rest near the floor")
