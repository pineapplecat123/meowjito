extends GutTest
## Smoke tests for standalone soft-body SlimeBlobSim (PBD).


func _make() -> SlimeBlobSim:
	var sim := SlimeBlobSim.new()
	sim.point_count = 24
	sim.edge_compliance = 0.25
	sim.bend_compliance = 0.45
	sim.pressure_k = 0.5
	sim.global_damp = 0.99
	sim.substeps = 6
	sim.constraint_iters = 4
	sim.wall_bounce = 0.05
	sim.wall_friction = 0.6
	sim.collide_radius = 5.0
	return sim


func test_spawn_circle_is_roundish() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = false
	sim.spawn_circle(Vector2.ZERO, 60.0, 24)
	assert_eq(sim.point_n(), 24)
	var b := sim.bounds()
	assert_gt(b.size.x, 80.0)
	assert_gt(b.size.y, 80.0)
	assert_lt(b.size.x, 140.0)
	assert_lt(b.size.y, 140.0)
	assert_true(sim.is_single_blob())


func test_gravity_drops_and_flattens_but_stays_one() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1600)
	sim.global_damp = 0.985
	sim.add_plane(Vector2(0, -1), Vector2(0, 170))
	sim.add_plane(Vector2(1, 0), Vector2(-200, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(200, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -40))
	sim.spawn_circle(Vector2(0, 10), 55.0, 24, Vector2.ZERO)
	var y0 := sim.com().y
	var h0 := sim.bounds().size.y
	for _i in 100:
		var sub := (1.0 / 60.0) / float(sim.substeps)
		for _s in sim.substeps:
			sim._soft_step(sub)
			sim._collide()
	var y1 := sim.com().y
	var h1 := sim.bounds().size.y
	var w1 := sim.bounds().size.x
	var maxy := -INF
	for i in sim.py.size():
		maxy = maxf(maxy, sim.py[i])
	assert_gt(y1, y0 + 25.0, "COM should fall")
	assert_lt(maxy, 180.0, "should not fall through floor")
	assert_true(sim.is_single_blob(), "must remain one connected blob")
	assert_gt(w1, h1 * 0.75, "should spread sideways on the floor")
	assert_lt(h1, h0 * 1.35, "should not grow into a tall spike")


func test_zero_g_does_not_freefall() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = false
	sim.global_damp = 0.99
	sim.spawn_circle(Vector2(0, 0), 50.0, 20, Vector2.ZERO)
	for _i in 40:
		sim._soft_step(1.0 / 60.0)
	var y0 := sim.com().y
	for _i in 50:
		sim._soft_step(1.0 / 60.0)
	var y1 := sim.com().y
	assert_lt(absf(y1 - y0), 20.0, "zero-g COM should not free-fall")
	assert_true(sim.is_single_blob())


func test_impulse_deforms_but_stays_connected() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = false
	sim.global_damp = 0.995
	sim.add_plane(Vector2(1, 0), Vector2(-220, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(220, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -220))
	sim.add_plane(Vector2(0, -1), Vector2(0, 220))
	sim.spawn_circle(Vector2(0, 0), 55.0, 24)
	var x0 := sim.com().x
	sim.apply_impulse(Vector2(280, 0))
	for _i in 25:
		var sub := (1.0 / 60.0) / float(sim.substeps)
		for _s in sim.substeps:
			sim._soft_step(sub)
			sim._collide()
	var x1 := sim.com().x
	assert_true(sim.is_single_blob(), "impulse must not tear the blob apart")
	assert_gt(x1, x0 + 8.0, "blob should drift right shortly after the push")
	# Keep simulating; must stay one piece even after wall contact.
	for _i in 60:
		var sub2 := (1.0 / 60.0) / float(sim.substeps)
		for _s in sim.substeps:
			sim._soft_step(sub2)
			sim._collide()
	assert_true(sim.is_single_blob(), "still one blob after longer motion")
