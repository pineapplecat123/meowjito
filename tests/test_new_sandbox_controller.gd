extends GutTest

## 新 95 卡沙盘核心控制层测试。


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c
	return null


func _sandbox_run() -> CombatRun:
	var run := _main_run()
	await get_tree().process_frame
	run.enter_if_sandbox()
	await get_tree().process_frame
	return run


func _cup_ids(run: CombatRun) -> Array[String]:
	var out: Array[String] = []
	for s in run.if_runtime.current_cup:
		out.append(str(s.get("card_id", "")))
	return out


func test_enter_and_exit_new_sandbox() -> void:
	var run := await _sandbox_run()
	assert_not_null(run)
	var sb: IFSandboxController = run.if_sandbox
	assert_true(sb.active, "sandbox active after enter")
	assert_true(run.sandbox_mode)
	assert_true(run.infinite_firepower_mode, "IF combat kept alive in sandbox")
	assert_false(run.if_ui.visible, "formal IF HUD hidden while sandbox UI shown")
	assert_not_null(sb.ui)
	assert_true(sb.ui is IFSandboxUI)
	assert_eq(run.ground_pickups().size(), 0, "old ground-pickup sandbox removed")
	assert_false(run.if_spawner.enabled, "formal spawner paused")
	assert_true(run._player.sandbox_invincible, "cat invincible in sandbox")
	assert_true(sb.cup_locked, "sandbox starts with cup locked")
	assert_true(run.if_runtime.cup_locked)

	sb.ui.exit_to_normal_requested.emit()
	await get_tree().process_frame
	assert_false(sb.active, "回正式局 exits sandbox")
	assert_false(run.sandbox_mode)
	assert_true(run.infinite_firepower_mode)
	assert_true(run.if_ui.visible)
	assert_true(run.if_spawner.enabled)
	assert_false(run._player.sandbox_invincible)
	assert_false(run.if_runtime.cup_locked, "cup lock released on exit")
	assert_null(sb.ui_layer)


func test_slot_add_remove_reorder_clear_and_duplicates() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.clear_slots()
	assert_eq(sb.add_card("car_linear"), 0)
	assert_eq(sb.add_card("geo_spiral"), 1)
	assert_eq(sb.add_card("car_linear"), 2, "duplicate stacking allowed")
	assert_eq(sb.slots[2], "car_linear")
	assert_eq(_cup_ids(run), ["car_linear", "geo_spiral", "car_linear"], "runtime cup recompiled immediately")

	# preferred empty slot
	assert_eq(sb.add_card("hook_hit", 6), 6)
	assert_eq(sb.slots[6], "hook_hit")

	sb.swap_slots(0, 1)
	assert_eq(sb.slots[0], "geo_spiral")
	assert_eq(sb.slots[1], "car_linear")
	assert_eq(_cup_ids(run), ["geo_spiral", "car_linear", "car_linear", "hook_hit"])

	sb.remove_slot(1)
	assert_eq(sb.slots[1], "")
	assert_eq(_cup_ids(run), ["geo_spiral", "car_linear", "hook_hit"])

	# UI signals drive the controller
	sb.ui.slot_add_requested.emit("kin_blink", -1)
	assert_eq(sb.slots[1], "kin_blink", "UI add goes to next empty slot")
	sb.ui.slot_swap_requested.emit(1, 0)
	assert_eq(sb.slots[0], "kin_blink")
	sb.ui.slot_remove_requested.emit(0)
	assert_eq(sb.slots[0], "")

	sb.ui.clear_slots_requested.emit()
	assert_eq(sb.filled_slot_ids().size(), 0)
	sb.randomize_cup()
	assert_eq(sb.filled_slot_ids().size(), 10, "random fills all 10 slots")
	assert_eq(_cup_ids(run).size(), 10)
	var ui_slots: Array = sb.ui.get("slots")
	assert_eq(str(ui_slots[0]), sb.slots[0], "UI slots mirror controller")


func test_cup_lock_prevents_auto_redraw() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.set_slots(["car_linear", "geo_spiral"])
	sb.set_cup_locked(true)
	var before := _cup_ids(run)
	for _i in range(40):
		run.if_runtime.consume_cup_shot()
	run.if_runtime.tick_cup(30.0)
	assert_eq(_cup_ids(run), before, "locked cup is not auto-redrawn after shots / duration")
	assert_eq(before, ["car_linear", "geo_spiral"])

	sb.ui.lock_cup_toggled.emit(false)
	assert_false(sb.cup_locked)
	assert_false(run.if_runtime.cup_locked)
	run.if_runtime.tick_cup(30.0)
	# unlocked: duration expiry redraws from backpack (cup may differ, but redraw happened)
	assert_gt(run.if_runtime.total_cups_drawn, 0)
	sb.set_cup_locked(true)
	sb.set_slots(["hook_pulse"])
	assert_eq(_cup_ids(run), ["hook_pulse"], "editing locked cup recompiles immediately")


func test_presets() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.set_slots(["geo_spiral", "car_linear", "hook_hit"])
	sb.ui.preset_requested.emit("single_card")
	assert_eq(sb.filled_slot_ids(), ["geo_spiral"], "单卡隔离 keeps only the first card")

	sb.ui.preset_requested.emit("stress_00")
	assert_eq(sb.filled_slot_ids(), IFSandboxController.STRESS_00_CUP, "极限压力#00 loads extreme cup")
	assert_eq(sb.get_enemy_count(), 80, "极限压力#00 spawns 80 enemies")

	sb.ui.preset_requested.emit("random_10")
	assert_eq(sb.filled_slot_ids().size(), 10)

	sb.ui.preset_requested.emit("rework_23")
	assert_true(bool(sb.ui.get("drawer_open")), "23张重做专页 opens the drawer")
	assert_eq(sb.ui.get_visible_card_ids().size(), 23, "23张重做专页 filters to 23 cards")


func test_spawn_modes_freeze_and_clear() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	assert_eq(sb.get_enemy_count(), 1, "entering sandbox spawns the dummy")
	var dummy := sb.sandbox_dummy()
	assert_not_null(dummy)
	assert_eq(dummy.max_hp, 999999.0)

	for mode in ["wave_10", "wave_30", "wave_80"]:
		sb.ui.spawn_mode_requested.emit(mode)
		var want: int = IFSandboxController.SPAWN_COUNTS[mode]
		assert_eq(sb.get_enemy_count(), want, "%s spawns %d" % [mode, want])
		for e in run.if_spawner.get_alive_enemies():
			var d: float = (e as Node2D).global_position.distance_to(run._player.global_position)
			assert_lte(d, 380.0, "spawned inside 380px targeting zone")

	sb.ui.freeze_enemies_toggled.emit(true)
	assert_true(sb.enemies_frozen)
	for e in run.if_spawner.get_alive_enemies():
		assert_true((e as Enemy).immobile, "定身 freezes enemies")
	sb.set_enemies_frozen(false)
	var any_mobile := false
	for e in run.if_spawner.get_alive_enemies():
		if not (e as Enemy).immobile:
			any_mobile = true
	assert_true(any_mobile, "unfreeze restores movement")

	sb.ui.clear_enemies_requested.emit()
	await get_tree().process_frame
	assert_eq(sb.get_enemy_count(), 0, "清怪 removes all enemies")
	sb.ui.spawn_mode_requested.emit("dummy")
	assert_eq(sb.get_enemy_count(), 1)
	assert_not_null(sb.sandbox_dummy())


func test_sliding_dps_and_reset() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.reset_dps()
	assert_eq(sb.get_sliding_dps(), 0.0)
	var dummy := sb.sandbox_dummy()
	assert_not_null(dummy)
	dummy.receive_hit(500.0, true)
	assert_gt(sb.get_sliding_dps(), 0.0, "damage dealt is tracked")
	sb.ui.reset_dps_requested.emit()
	assert_eq(sb.get_sliding_dps(), 0.0, "清DPS resets window")
	sb.record_damage(50.0)
	sb._clock += 6.0
	assert_eq(sb.get_sliding_dps(), 0.0, "damage older than 5s slides out of the window")
	sb.set_telemetry_now()
	assert_true(sb.ui._count_label.text.begins_with("弹 "), "telemetry pushed to UI")


func test_cat_invincible_in_sandbox() -> void:
	var run := await _sandbox_run()
	var p := run._player
	p.receive_hit(9999.0)
	assert_eq(p.hp, p.max_hp, "cat ignores damage in sandbox")
	assert_true(p.is_alive())
	run.exit_if_sandbox()
	p.receive_hit(5.0)
	assert_lt(p.hp, p.max_hp, "cat vulnerable again in formal run")
