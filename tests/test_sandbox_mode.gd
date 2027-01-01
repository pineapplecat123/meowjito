extends GutTest

## 旧「地上捡道具」沙盘已删除，改为新 95 卡无限火力沙盘。
## 这里只校验入口与旧行为确实消失；控制层细节见 test_new_sandbox_controller.gd。


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c
	return null


func test_start_pick_has_sandbox_entry() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_false(run.awaiting_start_pick, "start cup pick stays closed")
	var btn := run.find_child("SandboxButton", true, false)
	assert_not_null(btn, "opening has a Sandbox button")
	assert_eq((btn as Button).text, "沙盘")
	# v5: default Infinite Firepower hides the old bottom-left sandbox button; the top-right one is used.
	assert_true(run.infinite_firepower_mode, "opening defaults to Infinite Firepower")
	assert_false((btn as Button).visible, "duplicate bottom-left sandbox button hidden in Infinite Firepower")
	var top_btn := run.if_ui.find_child("InfiniteSandboxButton", true, false) as Button
	assert_not_null(top_btn, "top-right v5 sandbox button exists")
	assert_true(top_btn.is_visible_in_tree(), "top-right v5 sandbox button is visible")


func test_enter_sandbox_opens_new_95_card_sandbox_without_ground_props() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	assert_true(run.sandbox_mode)
	assert_true(run.infinite_firepower_mode, "new sandbox keeps the infinite firepower combat running")
	assert_not_null(run.if_sandbox, "new sandbox controller mounted")
	assert_true(run.if_sandbox.active)
	assert_not_null(run.if_sandbox.ui, "new sandbox UI mounted")
	assert_eq(run.sandbox_ground_item_ids().size(), 0, "old ground-pickup props are gone")
	assert_eq(run.ground_pickups().size(), 0, "no props laid on the ground")
	assert_false(run.if_spawner.enabled, "formal wave spawner paused in sandbox")


func test_sandbox_dummy_is_immobile_no_attack_high_hp() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	var dummy := run.sandbox_dummy()
	assert_not_null(dummy)
	assert_eq(dummy.max_hp, 999999.0)
	assert_eq(dummy.hp, 999999.0)
	assert_true(dummy.immobile)
	assert_false(dummy.deals_contact_damage)
	assert_eq(dummy.contact_damage, 0.0)
	var start := dummy.global_position
	run._player.global_position = start + Vector2(20, 0)
	for _i in range(30):
		await get_tree().physics_frame
	assert_lt(dummy.global_position.distance_to(start), 0.5, "dummy does not move")
	assert_eq(run._player.hp, run._player.max_hp, "cat stays at full hp in sandbox")


func test_exit_sandbox_returns_to_formal_run() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	run.exit_if_sandbox()
	await get_tree().process_frame
	assert_false(run.sandbox_mode)
	assert_true(run.infinite_firepower_mode)
	assert_true(run.if_spawner.enabled, "formal spawner restored")
	assert_true(run.if_ui.visible, "formal IF HUD restored")
	assert_false(run._player.sandbox_invincible, "cat vulnerable again")
	assert_null(run.if_sandbox.ui, "sandbox UI torn down")
