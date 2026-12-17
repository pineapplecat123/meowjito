extends GutTest

## Cloud ground: dual-layer 2.5D occlusion + dents + floor tile.


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c as CombatRun
	return null


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().process_frame


func _wait_sec(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().process_frame


func test_cloud_ground_shader_loads_on_combat_run() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	assert_not_null(run.cloud_ground, "CloudGround should be mounted")
	var mat := run.cloud_ground.material_or_null()
	assert_not_null(mat)
	assert_not_null(mat.shader)
	assert_eq(mat.shader.resource_path, "res://shaders/cloud_ground.gdshader")
	assert_true(run.cloud_ground.has_foreground_layer())
	assert_eq(run.cloud_ground.back_layer_z(), -10)
	assert_eq(run.cloud_ground.front_layer_z(), 6)
	var front_mat := run.cloud_ground.front_material_or_null()
	assert_not_null(front_mat)
	assert_almost_eq(float(front_mat.get_shader_parameter("layer_mode")), 1.0, 0.01)
	assert_almost_eq(float(mat.get_shader_parameter("layer_mode")), 0.0, 0.01)


func test_foreground_above_turrets_below_bullets() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	# TurretSystem z=5, BulletLiquidField z=8 — front clouds sit in between.
	assert_gt(run.cloud_ground.front_layer_z(), 5)
	assert_lt(run.cloud_ground.front_layer_z(), 8)


func test_units_uniform_tracks_player_for_occlusion() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	run._player.global_position = Vector2(40, -50)
	await _frames(3)
	assert_gt(run.cloud_ground.last_unit_count, 0)
	var mat := run.cloud_ground.front_material_or_null()
	assert_gt(int(mat.get_shader_parameter("unit_count")), 0)


func test_dents_track_player_enemies_and_turrets() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(run.day_night.day_duration + 0.05)
	await _frames()
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
	run.camp.add_carried_materials(2)
	run.deposit_all_materials_from_bar()
	run.craft_empty_cup_from_bar()
	var tpos := run.bar_zone_center() + Vector2(90, -120)
	var tid := run.place_turret_at(tpos)
	assert_ne(tid, "", "turret should place")
	var ppos := run.bar_zone_center() + Vector2(-160, -80)
	run._player.global_position = ppos
	var wild := run.phase_spawner.spawn_wild_at(ppos + Vector2(110, 30))
	assert_not_null(wild)
	await _frames(5)
	var cg := run.cloud_ground
	assert_gt(cg.last_dent_count, 2, "player + enemy + turret (+camp) dents")
	var saw_player := false
	var saw_enemy := false
	var saw_turret := false
	for i in cg.last_dent_count:
		var d: Vector4 = cg.last_dents[i]
		if d.z <= 0.0 or d.w <= 0.0:
			continue
		var pos := Vector2(d.x, d.y)
		if pos.distance_to(ppos) < 6.0 and d.z < 90.0:
			saw_player = true
			assert_gt(d.w, 0.5)
		if pos.distance_to(wild.global_position) < 6.0:
			saw_enemy = true
		if pos.distance_to(tpos) < 6.0:
			saw_turret = true
	assert_true(saw_player, "player dent present")
	assert_true(saw_enemy, "enemy dent present")
	assert_true(saw_turret, "turret dent present")
	assert_gte(cg.last_unit_count, 3, "occlusion units include player/enemy/turret")


func test_moving_player_leaves_decaying_trail_dents() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var cg := run.cloud_ground
	if run.phase_spawner:
		run.phase_spawner.enabled = false
	for e in run._spawner.get_alive_enemies():
		if e != null and is_instance_valid(e):
			(e as Node).queue_free()
	await _frames(2)
	run._player.global_position = Vector2(0, -100)
	await _frames(2)
	for i in 8:
		run._player.global_position = Vector2(float(i) * 28.0, -100.0)
		await _frames(2)
	assert_gt(cg.trail_count(), 0, "moving player should spawn trails")
	run._player.velocity = Vector2.ZERO
	run._player.set_move_intent(Vector2.ZERO)
	run._player.global_position = Vector2(8.0 * 28.0, -100.0)
	await _frames(6)
	var trails_before := cg.trail_count()
	assert_gt(trails_before, 0)
	# Age out: trail life ~1.05s; wait past it while player stays still.
	var t0 := Time.get_ticks_msec()
	while cg.trail_count() >= trails_before and Time.get_ticks_msec() - t0 < 2500:
		await get_tree().process_frame
	assert_lt(cg.trail_count(), trails_before, "trails should decay over time")
	t0 = Time.get_ticks_msec()
	while cg.trail_count() > 0 and Time.get_ticks_msec() - t0 < 2500:
		await get_tree().process_frame
	assert_eq(cg.trail_count(), 0, "trails should clear after life")


func test_phase_palette_updates_across_day_prep_night() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(4)
	var cg := run.cloud_ground
	assert_almost_eq(cg.phase_blend(), 0.0, 0.15, "day starts near 0")
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(run.day_night.day_duration + 0.05)
	await _frames()
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
	await _wait_sec(0.55)
	assert_almost_eq(cg.phase_blend(), 1.0, 0.2, "prep blends toward 1")
	assert_true(run.start_business())
	await _frames()
	assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)
	await _wait_sec(0.55)
	assert_almost_eq(cg.phase_blend(), 2.0, 0.25, "night blends toward 2")


func test_hud_backdrop_exists_for_readability() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var bd := run.find_child("HudBackdrop", true, false) as ColorRect
	assert_not_null(bd, "top HUD needs a dark backdrop over bright clouds")
	assert_gt(bd.color.a, 0.3)


func test_floor_tile_bound_or_fallback() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var cg := run.cloud_ground
	assert_not_null(cg)
	if ResourceLoader.exists("res://assets/ground/tile_wild_floor.png"):
		assert_true(cg.has_floor_texture, "wild floor tile should bind when present")
		assert_not_null(cg.floor_texture)
	else:
		assert_false(cg.has_floor_texture)
	var mat := cg.material_or_null()
	assert_not_null(mat)
	assert_almost_eq(float(mat.get_shader_parameter("tile_world_size")), 460.0, 0.1)
