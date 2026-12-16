extends GutTest
## Smoke tests for soft-body SlimeBlobSim + multi-blob fusion field.


func _make() -> SlimeBlobSim:
	var sim := SlimeBlobSim.new()
	sim.point_count = 24
	sim.edge_compliance = 0.90
	sim.bend_compliance = 0.97
	sim.pressure_k = 0.018
	sim.global_damp = 0.97
	sim.substeps = 8
	sim.constraint_iters = 2
	sim.rest_plasticity = 0.05
	sim.wall_bounce = 0.05
	sim.wall_friction = 0.6
	sim.collide_radius = 5.0
	sim.auto_step = false
	return sim


func _make_field() -> SlimeBlobField:
	var field := SlimeBlobField.new()
	field.gravity_enabled = false
	field.edge_compliance = 0.90
	field.bend_compliance = 0.97
	field.pressure_k = 0.015
	field.rest_plasticity = 0.05
	field.global_damp = 0.97
	field.substeps = 8
	field.constraint_iters = 2
	field.merge_mul = 0.90
	field.contact_mul = 1.10
	field.soft_push = 0.10
	field.fuse_pull = 0.30
	return field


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
	sim.global_damp = 0.978
	sim.edge_compliance = 0.84
	sim.bend_compliance = 0.94
	sim.pressure_k = 0.04
	sim.add_plane(Vector2(0, -1), Vector2(0, 170))
	sim.add_plane(Vector2(1, 0), Vector2(-200, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(200, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -40))
	sim.spawn_circle(Vector2(0, 10), 55.0, 24, Vector2.ZERO)
	var y0 := sim.com().y
	var h0 := sim.bounds().size.y
	for _i in 100:
		sim.step_full(1.0 / 60.0)
	var y1 := sim.com().y
	var h1 := sim.bounds().size.y
	var w1 := sim.bounds().size.x
	var maxy := -INF
	for i in sim.py.size():
		maxy = maxf(maxy, sim.py[i])
	assert_gt(y1, y0 + 25.0, "COM should fall")
	assert_lt(maxy, 180.0, "should not fall through floor")
	assert_true(sim.is_single_blob(), "must remain one connected blob")
	assert_gt(w1, h1 * 0.85, "soft blob should spread sideways on the floor")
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
	sim.global_damp = 0.99
	sim.edge_compliance = 0.85
	sim.pressure_k = 0.035
	sim.add_plane(Vector2(1, 0), Vector2(-220, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(220, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -220))
	sim.add_plane(Vector2(0, -1), Vector2(0, 220))
	sim.spawn_circle(Vector2(0, 0), 55.0, 24)
	var x0 := sim.com().x
	sim.apply_impulse(Vector2(280, 0))
	for _i in 25:
		sim.step_full(1.0 / 60.0)
	var x1 := sim.com().x
	assert_true(sim.is_single_blob(), "impulse must not tear the blob apart")
	assert_gt(x1, x0 + 8.0, "blob should drift right shortly after the push")
	for _i in 60:
		sim.step_full(1.0 / 60.0)
	assert_true(sim.is_single_blob(), "still one blob after longer motion")


func test_field_starts_with_separate_blobs() -> void:
	var field := _make_field()
	add_child_autofree(field)
	field.spawn_blob(Vector2(-120, 0), 40.0, 20, Vector2.ZERO)
	field.spawn_blob(Vector2(120, 0), 40.0, 20, Vector2.ZERO)
	field.spawn_blob(Vector2(0, 120), 36.0, 18, Vector2.ZERO)
	assert_eq(field.blob_count(), 3, "three separate blobs at start")
	assert_true(field.all_single_connected())


func test_field_merges_on_contact_into_one() -> void:
	var field := _make_field()
	add_child_autofree(field)
	field.merge_mul = 0.85
	field.gravity_enabled = false
	# Head-on collision course.
	field.spawn_blob(Vector2(-90, 0), 45.0, 22, Vector2(140, 0))
	field.spawn_blob(Vector2(90, 0), 45.0, 22, Vector2(-140, 0))
	var area0 := field.total_rest_area()
	assert_eq(field.blob_count(), 2)
	for _i in 90:
		field._physics_process(1.0 / 60.0)
		if field.blob_count() <= 1:
			break
	assert_eq(field.blob_count(), 1, "blobs should fuse into one after contact")
	assert_true(field.all_single_connected(), "fused result stays connected")
	var area1 := field.total_rest_area()
	assert_gt(area1, area0 * 0.75, "fused area roughly preserves mass")
	assert_lt(area1, area0 * 1.35, "fused area should not explode")


func test_field_three_can_become_one() -> void:
	var field := _make_field()
	add_child_autofree(field)
	field.merge_mul = 0.90
	field.fuse_pull = 0.35
	field.soft_push = 0.08
	field.gravity_enabled = false
	# Start closer so all three meet in the middle.
	field.spawn_blob(Vector2(-55, 0), 40.0, 20, Vector2(90, 0))
	field.spawn_blob(Vector2(55, 0), 40.0, 20, Vector2(-90, 0))
	field.spawn_blob(Vector2(0, -55), 36.0, 18, Vector2(0, 90))
	assert_eq(field.blob_count(), 3)
	for _i in 180:
		field._physics_process(1.0 / 60.0)
		if field.blob_count() <= 1:
			break
	assert_eq(field.blob_count(), 1, "three blobs should be able to end as one")
	assert_true(field.all_single_connected())


func test_soft_gravity_conserves_area_floor() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1800)
	sim.edge_compliance = 0.90
	sim.bend_compliance = 0.96
	sim.pressure_k = 0.025
	sim.rest_plasticity = 0.04
	sim.global_damp = 0.985
	sim.add_plane(Vector2(0, -1), Vector2(0, 170))
	sim.add_plane(Vector2(1, 0), Vector2(-200, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(200, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -40))
	sim.spawn_circle(Vector2(0, 20), 55.0, 24, Vector2.ZERO)
	var floor0 := sim.area_floor
	var rest0 := sim.rest_area
	for _i in 150:
		sim.step_full(1.0 / 60.0)
	assert_gte(sim.rest_area, floor0 * 0.98, "rest_area must not collapse below floor")
	assert_gte(sim.rest_area, rest0 * 0.85, "rest_area stays near spawn mass")
	assert_true(sim.is_single_blob())
	var b := sim.bounds()
	assert_gt(b.size.x * b.size.y, 4000.0, "visible puddle should stay sizable")


func test_soft_params_do_not_explode() -> void:
	var sim := _make()
	add_child_autofree(sim)
	sim.gravity_enabled = true
	sim.gravity = Vector2(0, 1800)
	sim.edge_compliance = 0.93
	sim.bend_compliance = 0.98
	sim.pressure_k = 0.01
	sim.rest_plasticity = 0.07
	sim.global_damp = 0.96
	sim.add_plane(Vector2(0, -1), Vector2(0, 160))
	sim.add_plane(Vector2(1, 0), Vector2(-180, 0))
	sim.add_plane(Vector2(-1, 0), Vector2(180, 0))
	sim.add_plane(Vector2(0, 1), Vector2(0, -40))
	sim.spawn_circle(Vector2(0, 0), 50.0, 28, Vector2(30, 40))
	for _i in 120:
		sim.step_full(1.0 / 60.0)
	assert_true(sim.is_single_blob(), "very soft blob must not fly apart")
	var b := sim.bounds()
	assert_lt(b.size.x, 420.0, "should not explode horizontally")
	assert_lt(b.size.y, 320.0, "should not explode vertically")
	for i in sim.px.size():
		assert_true(is_finite(sim.px[i]) and is_finite(sim.py[i]), "positions stay finite")
