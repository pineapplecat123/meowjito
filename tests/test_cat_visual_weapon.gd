extends GutTest


func test_weapon_keyframes_sample_endpoints() -> void:
	assert_eq(CatVisual.kf(CatVisual.SHOW_LEAN, 0.0), 0.0)
	assert_eq(CatVisual.kf(CatVisual.SHOW_LEAN, 1.0), 0.0)
	assert_eq(CatVisual.kf(CatVisual.SHAKE_CUP_ROT, 0.0), 0.0)
	assert_eq(CatVisual.kf(CatVisual.SHAKE_CUP_ROT, 1.0), 0.0)
	assert_gt(CatVisual.kf(CatVisual.FIRE_LEAN, 0.35), 0.5)
	assert_gt(CatVisual.kf(CatVisual.FIRE_CUP_ROT, 0.55), 0.5)


func test_begin_fire_sets_anim_and_closes_cup() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_show_ammo("orange_slice")
	assert_eq(vis.anim, CatVisual.Anim.SHOW_AMMO)
	assert_eq(vis.show_ammo_visual, "orange_slice")
	vis.begin_shake()
	assert_eq(vis.anim, CatVisual.Anim.SHAKE)
	assert_true(vis.shake_active)
	assert_eq(vis.show_ammo_visual, "")
	vis.begin_fire()
	assert_eq(vis.anim, CatVisual.Anim.FIRE)
	assert_false(vis.shake_active)
	assert_eq(vis.show_ammo_visual, "")
	vis.fire_progress = 0.6
	assert_eq(vis.fire_progress, 0.6)
	vis.end_weapon_anim(false)
	assert_eq(vis.anim, CatVisual.Anim.IDLE)
	assert_eq(vis.fire_progress, 0.0)
	assert_false(vis.shake_active)


func test_set_locomotion_keeps_weapon_anim_but_tracks_legs() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_show_ammo("orange_slice")
	vis.set_locomotion(true)
	assert_eq(vis.anim, CatVisual.Anim.SHOW_AMMO)
	assert_true(vis.locomotion_moving)
	assert_true(vis.is_weapon_anim())
	vis.begin_shake()
	vis.set_locomotion(true)
	assert_eq(vis.anim, CatVisual.Anim.SHAKE)
	assert_true(vis.locomotion_moving)
	vis.begin_fire()
	vis.set_locomotion(false)
	assert_eq(vis.anim, CatVisual.Anim.FIRE)
	assert_false(vis.locomotion_moving)


func test_weapon_anim_run_blend_follows_locomotion() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_show_ammo("orange_slice")
	vis.set_locomotion(true)
	# 多帧让 _run_blend 朝跑步靠拢
	for _i in 20:
		await get_tree().process_frame
	assert_gt(vis._run_blend, 0.5)


func test_show_ammo_layer_in_front_of_rig() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	assert_not_null(vis._show_layer)
	assert_gt(vis._show_layer.z_index, 0)
	vis.begin_show_ammo("orange_slice")
	vis.show_progress = 0.3
	await get_tree().process_frame


func test_fire_seconds_balance_default() -> void:
	var bal := CombatBalance.load_defaults()
	assert_gt(bal.get_float("shaker", "fire_seconds", 0.0), 0.1)
	assert_gt(bal.get_float("shaker", "show_seconds", 0.0), 0.5)
