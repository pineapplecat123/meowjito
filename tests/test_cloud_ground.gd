extends GutTest

## 2.5D 分层云片云海：对象池 Sprite2D、前后分层视差、前景遮挡、踩压（身后不凹陷）、脚印衰减、昼夜、底图、开关。


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			(c as CombatRun).enter_classic_mode()
			# 模拟云默认关闭；这些用例测的是模拟云本身的行为，先打开。
			(c as CombatRun)._apply_cloud_effect(true)
			return c as CombatRun
	return null


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().process_frame


func _wait_sec(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(sec * 1000.0):
		await get_tree().process_frame


func _clear_enemies(run: CombatRun) -> void:
	if run.phase_spawner:
		run.phase_spawner.enabled = false
	for e in run._spawner.get_alive_enemies():
		if e != null and is_instance_valid(e):
			(e as Node).queue_free()
	await _frames(2)


func test_cloud_layers_mounted_without_heavy_fullscreen_shader() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var cg := run.cloud_ground
	assert_not_null(cg, "CloudGround should be mounted")
	assert_true(cg.has_foreground_layer())
	assert_eq(cg.back_layer_z(), -10)
	assert_eq(cg.front_layer_z(), 6)
	assert_false(cg.uses_heavy_fullscreen_shader(), "cloud layers must not be fullscreen shader rects")
	assert_eq(cg.back_layer_or_null().get_class(), "Node2D", "CloudBack is a sprite container, not a fullscreen rect")
	var back := cg.back_layer_or_null()
	var sprites := 0
	for c in back.get_children():
		if c is Sprite2D:
			sprites += 1
			assert_true((c as Sprite2D).material == null, "back puffs use plain sprite drawing")
	assert_gt(sprites, 0, "pooled cloud sprites exist")
	assert_eq(cg.texture_count(), 5, "5 prebaked puff textures")
	assert_between(cg.visible_puff_count(), 60, 260, "viewport puff count stays light")


func test_foreground_above_turrets_below_bullets() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	# TurretSystem z=5, BulletLiquidField z=8 — front clouds sit in between.
	assert_gt(run.cloud_ground.front_layer_z(), 5)
	assert_lt(run.cloud_ground.front_layer_z(), 8)
	assert_lt(run.cloud_ground.back_layer_z(), 0, "back clouds under units")


func test_rows_are_layered_and_parallax_differs_front_vs_back() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(4)
	var cg := run.cloud_ground
	var puffs: Array = cg.active_puffs()
	assert_gt(puffs.size(), 30)
	var rows: Dictionary = {}
	for p in puffs:
		rows[int(p["row"])] = true
	assert_gte(rows.size(), 8, "multiple distinct rows on screen")
	# 不同排的深度不同，前排（屏幕下方）视差系数更大
	var cam_y: float = cg.camera.get_screen_center_position().y if cg.camera else run._player.global_position.y
	var top: Dictionary = {}
	var bottom: Dictionary = {}
	for p in puffs:
		var wy := float((p["world"] as Vector2).y)
		if wy < cam_y - 150.0 and wy > cam_y - 420.0:
			if top.is_empty() or wy < float((top["world"] as Vector2).y):
				top = p
		if wy > cam_y + 150.0 and wy < cam_y + 420.0:
			if bottom.is_empty() or wy > float((bottom["world"] as Vector2).y):
				bottom = p
	assert_false(top.is_empty() or bottom.is_empty(), "found back and front rows")
	if top.is_empty() or bottom.is_empty():
		return
	assert_gt(float(bottom["depth"]), float(top["depth"]), "lower rows are foreground")
	assert_gt(float(bottom["factor"]), float(top["factor"]) + 0.1, "foreground rows move more with the camera")
	# 同一片云：镜头下移后，显示位置相对世界锚点的偏移随视差变化
	var key_row := int(top["row"])
	var key_col := int(top["col"])
	var b_row := int(bottom["row"])
	var b_col := int(bottom["col"])
	var before_top := (top["pos"] as Vector2) - (top["world"] as Vector2)
	var before_bottom := (bottom["pos"] as Vector2) - (bottom["world"] as Vector2)
	run._player.global_position += Vector2(0.0, 200.0)
	await _wait_sec(0.9)
	var after_top := Vector2.INF
	var after_bottom := Vector2.INF
	for p in cg.active_puffs():
		if int(p["row"]) == key_row and int(p["col"]) == key_col:
			after_top = (p["pos"] as Vector2) - (p["world"] as Vector2)
		if int(p["row"]) == b_row and int(p["col"]) == b_col:
			after_bottom = (p["pos"] as Vector2) - (p["world"] as Vector2)
	assert_ne(after_top, Vector2.INF, "same back puff still tracked")
	assert_ne(after_bottom, Vector2.INF, "same front puff still tracked")
	if after_top == Vector2.INF or after_bottom == Vector2.INF:
		return
	var shift_top := (after_top - before_top).y
	var shift_bottom := (after_bottom - before_bottom).y
	gut.p("parallax shift back=%f front=%f" % [shift_top, shift_bottom])
	assert_gt(absf(shift_top - shift_bottom), 8.0, "front and back rows shift differently (parallax): %f vs %f" % [shift_top, shift_bottom])


func test_front_puffs_cover_units_from_front() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	await _clear_enemies(run)
	run._player.global_position = run.bar_zone_center() + Vector2(-40, -420)
	await _frames(4)
	var cg := run.cloud_ground
	assert_gt(cg.last_unit_count, 0)
	assert_gt(cg.front_puff_count(), 0, "some puffs in front of units are drawn on CloudFront")
	var py := run._player.global_position.y
	for p in cg.active_puffs():
		if bool(p["front"]):
			# 前景云片必须位于某个单位脚底的前方（更靠屏幕下方）
			assert_gt(float(p["base_y"]), py - 400.0)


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


func test_press_dents_front_puffs_but_not_behind_player() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	await _clear_enemies(run)
	var cg := run.cloud_ground
	run._player.global_position = run.bar_zone_center() + Vector2(-60, -520)
	await _wait_sec(0.8)
	var pp := run._player.global_position
	var front_pressed := 0.0
	var behind_pressed := 0.0
	var behind_seen := 0
	for p in cg.active_puffs():
		var w: Vector2 = p["world"]
		if absf(w.x - pp.x) > 120.0:
			continue
		var dy := float(p["base_y"]) - pp.y
		if dy > 0.0 and dy < 110.0:
			front_pressed = maxf(front_pressed, float(p["press"]))
		elif dy < -25.0 and dy > -200.0:
			behind_seen += 1
			behind_pressed = maxf(behind_pressed, float(p["press"]))
	assert_gt(behind_seen, 0, "there are puffs behind the player")
	assert_gt(front_pressed, 0.2, "puffs under / in front of the player are pressed")
	assert_lt(behind_pressed, 0.02, "puffs behind the player stay full")


func test_moving_player_leaves_decaying_trail_dents() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var cg := run.cloud_ground
	await _clear_enemies(run)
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
	var day_tint: Color = cg.cloud_tint()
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
	var night_tint: Color = cg.cloud_tint()
	assert_lt(night_tint.r, day_tint.r - 0.2, "night tint darkens clouds via modulate")
	assert_gt(night_tint.b, night_tint.r, "night tint is bluish")
	var checked := 0
	for p in cg.active_puffs():
		var m: Color = p["modulate"]
		assert_lt(m.r, 0.95, "puff modulate follows night tint")
		assert_gt(m.b, m.r, "puff modulate is bluish at night")
		checked += 1
		if checked > 5:
			break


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
	var floor_rect := cg.floor_layer_or_null()
	assert_not_null(floor_rect)
	assert_eq(floor_rect.z_index, -10)
	assert_true(floor_rect.visible)


func test_toggle_hides_and_restores_puffs_and_skips_updates() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(3)
	var cg := run.cloud_ground
	var back := cg.back_layer_or_null()
	var front := cg.front_layer_or_null()
	assert_true(back.visible and front.visible)
	cg.set_cloud_effect_enabled(false)
	await _frames(3)
	assert_false(cg.is_cloud_effect_enabled())
	assert_false(back.visible, "CloudBack hidden")
	assert_false(front.visible, "CloudFront hidden")
	assert_true(cg.floor_layer_or_null().visible, "floor stays visible")
	var pos_before: Vector2 = (back.get_child(0) as Sprite2D).position
	run._player.global_position += Vector2(150, 150)
	await _frames(5)
	var moved := false
	for c in back.get_children():
		if (c as Sprite2D).visible and (c as Sprite2D).position != pos_before:
			pass
	# 关闭时云片不更新：第一个池节点位置保持不变
	assert_eq((back.get_child(0) as Sprite2D).position, pos_before, "puffs are not updated while disabled")
	cg.set_cloud_effect_enabled(true)
	await _frames(3)
	assert_true(back.visible and front.visible, "clouds restored")
	assert_gt(cg.visible_puff_count(), 0)


func test_cpu_update_cost_is_low() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(5)
	var cg := run.cloud_ground
	var acc := 0
	var n := 60
	for i in n:
		run._player.global_position += Vector2(3.0, 1.5)
		await get_tree().process_frame
		acc += cg.last_update_usec()
	var avg := float(acc) / float(n)
	gut.p("cloud CPU update avg usec = %f, puffs = %d" % [avg, cg.visible_puff_count()])
	assert_lt(avg, 2500.0, "cloud CPU update should stay low (avg %.0f us)" % avg)


func test_perspective_stage_3d_near_big_far_small() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(4)
	var stage := run.perspective_stage
	assert_not_null(stage, "PerspectiveStage3D should be mounted")
	var cam := stage.camera_3d()
	assert_not_null(cam, "PerspectiveStage3D has a real Camera3D")
	assert_eq(cam.projection, Camera3D.PROJECTION_PERSPECTIVE, "camera uses true perspective projection")
	# Same 200px world width projects wider in foreground than far background
	var near_a := stage.project_world_2d(Vector2(-100.0, 260.0))
	var near_b := stage.project_world_2d(Vector2(100.0, 260.0))
	var far_a := stage.project_world_2d(Vector2(-100.0, -540.0))
	var far_b := stage.project_world_2d(Vector2(100.0, -540.0))
	var near_w := absf(near_b.x - near_a.x)
	var far_w := absf(far_b.x - far_a.x)
	gut.p("3D perspective projected width near=%f far=%f ratio=%f" % [near_w, far_w, near_w / maxf(far_w, 1.0)])
	assert_gt(near_w, far_w * 1.4, "foreground objects project noticeably larger than distant ones")


func test_perspective_3d_walk_through_cloud_depth_and_toggle() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames(4)
	var stage := run.perspective_stage
	assert_not_null(stage)
	assert_gt(stage.visible_cloud_count(), 60, "3D ground clouds populate the perspective frustum")
	var clouds := stage.active_3d_clouds()
	assert_gt(clouds.size(), 0)
	var sample_cloud: Dictionary = clouds[clouds.size() / 2]
	var cw: Vector2 = sample_cloud["world"]
	var cy: float = sample_cloud["base_y"]
	# Behind cloud -> cat depth > cloud depth (cloud renders in front of cat)
	var d_cloud := stage.camera_depth_of_world_2d(Vector2(cw.x, cy))
	var d_behind := stage.camera_depth_of_world_2d(Vector2(cw.x, cy - 35.0))
	var d_front := stage.camera_depth_of_world_2d(Vector2(cw.x, cy + 35.0))
	assert_gt(d_behind, d_cloud, "player behind cloud has greater 3D camera depth than the cloud")
	assert_lt(d_front, d_cloud, "player in front of cloud has smaller 3D camera depth than the cloud")

	# 游戏内固定纸面地面：设置面板不再有云开关，打开设置也不会打开 3D 云海。
	run.settings_ui.open_panel()
	await _frames(2)
	assert_null(run.settings_ui.find_child("CloudEffectToggle", true, false), "cloud toggle removed from settings")
	run.settings_ui.close_panel()
	# CombatRun 内部开关仍能隐藏 / 恢复 3D 云（仅供测试模拟云本身）。
	run._apply_cloud_effect(false)
	await _frames(3)
	assert_false(stage.is_cloud_effect_enabled(), "3D cloud effect disabled")
	run._apply_cloud_effect(true)
	await _frames(3)
	assert_true(stage.is_cloud_effect_enabled(), "3D cloud effect re-enabled")
