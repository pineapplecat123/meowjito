extends GutTest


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


func test_enter_sandbox_lays_all_ingredients_including_base_spirit() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	assert_true(run.sandbox_mode)
	assert_false(run.awaiting_start_pick)
	assert_false(run._spawner.enabled, "sandbox does not spawn waves")
	var ids := Array(run.sandbox_ground_item_ids())
	var catalog := Array(run.design.all_ingredient_ids())
	assert_eq(ids.size(), catalog.size(), "one of every ingredient on the ground")
	assert_true(ids.has("base_spirit"), "base spirit is on the ground")
	for id in catalog:
		assert_true(ids.has(str(id)), "missing ground prop %s" % id)


func test_sandbox_dummy_is_immobile_no_attack_9999_hp() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	var dummy := run.sandbox_dummy()
	assert_not_null(dummy)
	assert_eq(dummy.max_hp, 9999.0)
	assert_eq(dummy.hp, 9999.0)
	assert_true(dummy.immobile)
	assert_false(dummy.deals_contact_damage)
	assert_eq(dummy.contact_damage, 0.0)
	var start := dummy.global_position
	# Player stands next to it; dummy must not move or hurt.
	run._player.global_position = start + Vector2(20, 0)
	for _i in range(30):
		await get_tree().physics_frame
	assert_lt(dummy.global_position.distance_to(start), 0.5, "dummy does not move")
	assert_eq(run._player.hp, run._player.max_hp, "dummy does not deal contact damage")


func test_sandbox_pickup_keep_respawns_same_id_in_place() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	# Clear starting ammo so keep always has room.
	run.deck.clear()
	_sync_refresh(run)
	var before_n := run.ground_pickups().size()
	var target: GroundPickup = null
	for p in run.ground_pickups():
		if (p as GroundPickup).item_id == "lemon":
			target = p
			break
	assert_not_null(target)
	var pos := target.global_position
	run._player.global_position = pos
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	assert_eq(run.ground_pickups().size(), before_n - 1)
	# Step away before keep so the respawn is not immediately re-picked.
	run._player.global_position = Vector2(0, -600)
	run.close_pickup_showcase()
	await get_tree().process_frame
	await get_tree().physics_frame
	var lemon_owned := Array(run.deck.backpack_ids()).has("lemon") or Array(run.deck.discard_ids()).has("lemon")
	if run._player:
		lemon_owned = lemon_owned or Array(run._player.current_load_ids()).has("lemon")
	assert_true(lemon_owned, "kept lemon is owned, even if it was already loaded into the cup")
	assert_eq(run.ground_pickups().size(), before_n, "kept prop respawns on the ground")
	var again := false
	for p in run.ground_pickups():
		var gp := p as GroundPickup
		if gp.item_id == "lemon" and gp.global_position.distance_to(pos) < 1.0:
			again = true
	assert_true(again, "respawn sits where the old one was")


func test_sandbox_discard_also_respawns() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	run.deck.clear()
	_sync_refresh(run)
	var before_n := run.ground_pickups().size()
	var target: GroundPickup = null
	for p in run.ground_pickups():
		if (p as GroundPickup).item_id == "mint":
			target = p
			break
	assert_not_null(target)
	var pos := target.global_position
	run._player.global_position = pos
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	run._player.global_position = Vector2(0, -600)
	run.discard_pickup_showcase()
	await get_tree().process_frame
	await get_tree().physics_frame
	assert_false(Array(run.deck.backpack_ids()).has("mint"))
	assert_eq(run.ground_pickups().size(), before_n)
	var again := false
	for p in run.ground_pickups():
		var gp := p as GroundPickup
		if gp.item_id == "mint" and gp.global_position.distance_to(pos) < 1.0:
			again = true
	assert_true(again)


func test_full_backpack_does_not_extra_spawn_in_sandbox() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	while run.deck.free_slots() > 0:
		run.deck.add_to_backpack("ice", 1)
	_sync_refresh(run)
	var before_n := run.ground_pickups().size()
	var target: GroundPickup = null
	for p in run.ground_pickups():
		if (p as GroundPickup).item_id == "soda":
			target = p
			break
	assert_not_null(target)
	var pos := target.global_position
	run._player.global_position = pos
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_false(run.pickup_showcase_visible(), "full bag: cannot pick up")
	assert_eq(run.ground_pickups().size(), before_n, "no extra prop spawned")


func test_sandbox_backpack_delete_works() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	run.deck.clear()
	run.deck.add_to_backpack("chili", 2)
	_sync_refresh(run)
	run._selected_backpack_id = "chili"
	assert_true(run.delete_selected_backpack_item())
	assert_eq(run.deck.backpack_count(), 1)
	assert_eq(str(run.deck.backpack_ids()[0]), "chili")


func _find_ground(run: CombatRun, id: String) -> GroundPickup:
	for p in run.ground_pickups():
		if (p as GroundPickup).item_id == id:
			return p
	return null


func _has_ground_at(run: CombatRun, id: String, pos: Vector2) -> bool:
	for p in run.ground_pickups():
		var gp := p as GroundPickup
		if gp.item_id == id and gp.global_position.distance_to(pos) < 1.0:
			return true
	return false


func _frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame
		await get_tree().physics_frame


func _check_waits_until_player_leaves(id: String, keep: bool) -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.global_position = Vector2(0, -80)
	run.enter_sandbox()
	await get_tree().process_frame
	run.deck.clear()
	_sync_refresh(run)
	var before_n := run.ground_pickups().size()
	var target := _find_ground(run, id)
	assert_not_null(target)
	var pos := target.global_position
	run._player.global_position = pos
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	assert_eq(run.ground_pickups().size(), before_n - 1)
	# Close the close-up while still standing on the spot.
	if keep:
		run.close_pickup_showcase()
	else:
		run.discard_pickup_showcase()
	await _frames(10)
	assert_false(_has_ground_at(run, id, pos), "just taken: spot stays empty")
	assert_eq(run.ground_pickups().size(), before_n - 1)
	# Still inside the pickup range: no respawn.
	var reach := run._player._radius + run.PICKUP_REACH
	run._player.global_position = pos + Vector2(reach - 2.0, 0)
	await _frames(10)
	assert_false(_has_ground_at(run, id, pos), "inside pickup range: still empty")
	assert_eq(run.ground_pickups().size(), before_n - 1)
	assert_false(run.pickup_showcase_visible())
	# Walked out of the pickup range: same id respawns in place.
	run._player.global_position = pos + Vector2(reach + 4.0, 0)
	await _frames(4)
	assert_true(_has_ground_at(run, id, pos), "after leaving: %s respawns in place" % id)
	assert_eq(run.ground_pickups().size(), before_n)


func test_sandbox_keep_respawns_only_after_player_leaves() -> void:
	await _check_waits_until_player_leaves("lemon", true)


func test_sandbox_discard_respawns_only_after_player_leaves() -> void:
	await _check_waits_until_player_leaves("mint", false)


func test_sandbox_standing_still_does_not_reopen_closeup() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.global_position = Vector2(0, -80)
	run.enter_sandbox()
	await get_tree().process_frame
	run.deck.clear()
	_sync_refresh(run)
	var target := _find_ground(run, "lemon")
	assert_not_null(target)
	var pos := target.global_position
	run._player.global_position = pos
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	run.close_pickup_showcase()
	await _frames(60)
	assert_false(run.pickup_showcase_visible(), "standing on the spot does not reopen the close-up")
	assert_false(_has_ground_at(run, "lemon", pos))


func _sync_refresh(run: CombatRun) -> void:
	run.refresh_backpack_panel()


func test_sandbox_props_are_spaced_beyond_pickup_overlap() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.global_position = Vector2(0, -80)
	run.enter_sandbox()
	await get_tree().process_frame
	var picks := run.ground_pickups()
	assert_gt(picks.size(), 1)
	var reach := run._player._radius + run.PICKUP_REACH
	var min_d := INF
	for i in picks.size():
		for j in range(i + 1, picks.size()):
			var d: float = (picks[i] as GroundPickup).global_position.distance_to((picks[j] as GroundPickup).global_position)
			min_d = minf(min_d, d)
	assert_gt(min_d, reach * 2.0, "neighbors must not share a pickup range, min distance %s" % min_d)
