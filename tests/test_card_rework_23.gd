extends GutTest

const DT := 1.0 / 60.0


func _make_run() -> CombatRun:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(42)
	run.if_spawner.enabled = false
	run.if_engine.enabled = true
	run.if_runtime.animated_transitions = false
	run.if_engine.enemies_provider = func() -> Array:
		var out: Array = []
		if run._entities != null:
			for c in run._entities.get_children():
				if c is Enemy and (c as Enemy).is_alive():
					out.append(c)
		return out
	# Clear initial wave
	for c in run._entities.get_children():
		if c is Enemy:
			# 立即移出并释放：queue_free 要到帧末才生效，残留的初始波敌人仍会被索敌命中。
			run._entities.remove_child(c)
			c.free()
	return run


func _spawn_enemy(run: CombatRun, pos: Vector2, hp: float = 500.0) -> Enemy:
	var e := Enemy.new()
	e.global_position = pos
	e.hp = hp
	e.max_hp = hp
	e.radius = 18.0
	e.move_speed = 0.0
	e._base_speed = 0.0
	run._entities.add_child(e)
	return e


func _step(run: CombatRun, frames: int) -> void:
	for _i in range(frames):
		run.if_engine._physics_process(DT)
		for c in run._entities.get_children():
			if c is Enemy and is_instance_valid(c):
				(c as Enemy)._physics_process(DT)


func test_player_target_range_380_no_empty_fire() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -520.0), 500.0) # > 380px
	run.if_runtime.set_cup_cards(["car_linear"])
	run.if_engine._cast_timer = 0.0
	_step(run, 10)
	assert_eq(run.if_engine.active_projectile_count(), 0, "enemies beyond PLAYER_TARGET_RANGE (380px) must not trigger empty auto-fire")

	_spawn_enemy(run, Vector2(0.0, -240.0), 500.0) # within 380px
	run.if_engine._cast_timer = 0.0
	_step(run, 5)
	assert_gt(run.if_engine.active_projectile_count(), 0, "enemy within 380px triggers auto-fire")


func test_car_lob_parabolic_arc_flies_over_front_row_and_emits_fx() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var front := _spawn_enemy(run, Vector2(0.0, -110.0), 500.0)
	var back := _spawn_enemy(run, Vector2(0.0, -260.0), 500.0)
	run.if_runtime.set_cup_cards(["car_lob"])
	run.if_engine.cast_now(false)
	assert_eq(run.if_engine._entities.size(), 1)
	var ent: Dictionary = run.if_engine._entities[0]
	assert_true(bool(ent["is_lob"]))
	var saw_lob_target := false
	for fx in run.if_engine._fx_list:
		if str(fx.get("kind", "")) == "lob_target":
			saw_lob_target = true
	assert_true(saw_lob_target, "car_lob emits lob_target ring on launch")

	var peak_h := 0.0
	var front_hp_mid := front.hp
	for i in range(60):
		_step(run, 1)
		if i == 20 and not run.if_engine._entities.is_empty():
			var e0: Dictionary = run.if_engine._entities[0]
			peak_h = maxf(peak_h, float(e0.get("lob_height", 0.0)))
			front_hp_mid = front.hp
	assert_gt(peak_h, 80.0, "car_lob reaches high 3D parabolic arc height")
	assert_eq(front_hp_mid, 500.0, "car_lob flies OVER front-row enemy while airborne")
	assert_lt(back.hp, 500.0, "car_lob lands and damages back-row target")


func test_car_sky_drop_vertical_drop_and_slam_wave() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var e := _spawn_enemy(run, Vector2(0.0, -200.0), 500.0)
	run.if_runtime.set_cup_cards(["car_sky_drop"])
	run.if_engine.cast_now(false)
	var b_node: Bullet = run.if_engine._entities[0]["node"]
	assert_gt(float(b_node.get_meta("visual_y_offset", 0.0)), 200.0, "car_sky_drop starts high at visual_y_offset ~260")
	_step(run, 40)
	assert_lt(e.hp, 500.0, "car_sky_drop deals heavy landing impact damage")


func test_geo_spiral_spawns_curved_projectiles() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -260.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "geo_spiral"])
	run.if_engine.cast_now(false)
	var saw_curved := false
	var max_bul := 0
	for _i in range(45):
		_step(run, 1)
		max_bul = maxi(max_bul, run.if_engine._entities.size())
		for ent in run.if_engine._entities:
			if absf(float(ent.get("spiral_curve_omega", 0.0))) > 1.0:
				saw_curved = true
	assert_true(saw_curved, "geo_spiral spawns projectiles with spiral_curve_omega")
	assert_gte(max_bul, 4, "geo_spiral rapidly spawns multiple spiral arms")


func test_kin_blink_teleports_to_nearest_enemy_with_blink_trail() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(180.0, -220.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "kin_blink"])
	run.if_engine.cast_now(false)
	var saw_trail := false
	for _i in range(25):
		_step(run, 1)
		for fx in run.if_engine._fx_list:
			if str(fx.get("kind", "")) == "blink_trail":
				saw_trail = true
	assert_true(saw_trail, "kin_blink emits blink_trail FX on teleport")


func test_kin_wave_large_amplitude() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -340.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "kin_wave"])
	run.if_engine.cast_now(false)
	var max_lat := 0.0
	for _i in range(30):
		_step(run, 1)
		if not run.if_engine._entities.is_empty():
			var p: Vector2 = run.if_engine._entities[0]["pos"]
			max_lat = maxf(max_lat, absf(p.x))
	assert_gt(max_lat, 40.0, "kin_wave produces large unmistakable lateral S-wave displacement")


func test_dmg_pull_slam_lifts_enemy_and_slams() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var e := _spawn_enemy(run, Vector2(0.0, -110.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "dmg_pull_slam"])
	run.if_engine.cast_now(false)
	var peak_lift := 0.0
	for _i in range(35):
		_step(run, 1)
		peak_lift = maxf(peak_lift, float(e.get_meta("visual_lift_px", 0.0)))
	assert_gt(peak_lift, 60.0, "dmg_pull_slam lifts enemy via visual_lift_px meta")
	assert_lt(e.hp, 500.0, "dmg_pull_slam deals lift + slam damage")


func test_3_reworked_host_meta_cards() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -340.0), 500.0)

	# 1. host_self_proj (蓄能弹芯)
	run.if_runtime.set_cup_cards(["car_linear", "host_self_proj"])
	run.if_engine.cast_now(false)
	_step(run, 25)
	assert_false(run.if_engine._entities.is_empty())
	var ent: Dictionary = run.if_engine._entities[0]
	var bn: Bullet = ent["node"]
	assert_gt(float(ent.get("charge_ratio", 0.0)), 0.25, "host_self_proj ramps charge_ratio over flight")
	assert_gt(float(bn.get_meta("fx_scale", 1.0)), 1.15, "host_self_proj updates b_node fx_scale meta")

	# 2. host_bounce_target (精准折射)
	run.if_engine.clear_all()
	_spawn_enemy(run, Vector2(0.0, -120.0), 500.0)
	_spawn_enemy(run, Vector2(120.0, -180.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "host_bounce_target"])
	run.if_engine.cast_now(false)
	var saw_refract := false
	for _i in range(30):
		_step(run, 1)
		for fx in run.if_engine._fx_list:
			if str(fx.get("kind", "")) == "blink_trail":
				saw_refract = true
	assert_true(saw_refract, "host_bounce_target emits blink_trail refraction on bounce")

	# 3. meta_random_host (随机空投)
	run.if_engine.clear_all()
	var e1 := _spawn_enemy(run, Vector2(-150.0, -200.0), 500.0)
	var e2 := _spawn_enemy(run, Vector2(150.0, -200.0), 500.0)
	run.if_runtime.set_cup_cards(["car_linear", "meta_random_host"])
	run.if_engine.cast_now(false)
	assert_true(e1.hp < 500.0 or e2.hp < 500.0, "meta_random_host airdrops directly onto random alive enemies")


func test_all_14_hooks_trigger_standalone_hook_pulse() -> void:
	var hooks := [
		"hook_spawn", "hook_timer", "hook_pulse", "hook_distance",
		"hook_hit", "hook_land", "hook_bounce", "hook_midpoint",
		"hook_kill", "hook_expire", "hook_reaction", "hook_echo",
		"hook_proximity", "hook_relay",
	]
	for hid in hooks:
		var run := _make_run()
		run._player.global_position = Vector2.ZERO
		var e_hp := 20.0 if hid == "hook_kill" else 400.0
		_spawn_enemy(run, Vector2(0.0, -160.0), e_hp)
		_spawn_enemy(run, Vector2(70.0, -220.0), e_hp)
		run.if_runtime.set_cup_cards(["car_linear", hid])
		run.if_engine.cast_now(false)
		if hid in ["hook_timer", "hook_pulse", "hook_midpoint"]:
			# 直线弹约 560px/s，160px 处的敌人会在 ~0.2s 命中并销毁弹体，
			# 早于定时 0.4s / 脉冲 0.28s / 中点 1.1s；发射后把敌人挪远，让弹体存活到触发时刻。
			for c in run._entities.get_children():
				if c is Enemy:
					(c as Node2D).global_position += Vector2(0.0, -2000.0)
		var saw_pulse := false
		for _i in range(120):
			_step(run, 1)
			for fx in run.if_engine._fx_list:
				if str(fx.get("kind", "")) == "hook_pulse" and not str(fx.get("style", "")).is_empty():
					saw_pulse = true
		assert_true(saw_pulse, "%s must trigger standalone hook_pulse FX with 0 downstream cards" % hid)


func test_bomb_knockback_and_capped_camera_shake() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var e := _spawn_enemy(run, Vector2(60.0, 0.0), 500.0)
	var before_x := e.global_position.x
	run.if_engine._trigger_aoe_damage(Vector2.ZERO, 180.0, 40.0, 450.0, Color.ORANGE, {}, [e])
	assert_gt(e.global_position.x, before_x + 20.0, "bomb explosion applies strong radial knockback")
	assert_eq(run.if_engine.bomb_shake_count, 1, "bomb triggers capped camera shake")
	# Immediate chain explosion within 0.12s cooldown must be capped
	run.if_engine._trigger_aoe_damage(Vector2.ZERO, 180.0, 40.0, 450.0, Color.ORANGE, {}, [e])
	assert_eq(run.if_engine.bomb_shake_count, 1, "chain explosions within cooldown are capped cleanly")
