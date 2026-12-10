extends GutTest


func after_each() -> void:
	get_tree().paused = false


func _run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	if run and run.awaiting_start_pick:
		run.choose_start_shaker("tin")
	return run


func _spawn_enemy(run: CombatRun, tier: String, pos: Vector2) -> Enemy:
	var e := Enemy.new()
	e.setup(run.balance, run._player, pos, tier)
	run._entities.add_child(e)
	run._spawner.enemy_spawned.emit(e)
	return e


func test_kill_drop_lands_on_ground_not_in_backpack() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	var e := _spawn_enemy(run, "elite", Vector2(300, 300))
	e.receive_hit(99999.0, false)
	await get_tree().process_frame
	var drops := run.ground_pickups()
	assert_gte(drops.size(), 1, "elite kill leaves a ground drop")
	assert_eq(run.deck.backpack_count(), before, "drop does not go straight into the backpack")
	for p in drops:
		var gp := p as GroundPickup
		assert_true(run.design.has_ingredient(gp.item_id))
		assert_lt(gp.global_position.distance_to(Vector2(300, 300)), 120.0, "drop lies where the enemy died")


func test_full_backpack_spawns_no_ground_drop() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	while run.deck.free_slots() > 0:
		run.deck.add_to_backpack("lemon", 1)
	var e := _spawn_enemy(run, "elite", Vector2(300, 300))
	e.receive_hit(99999.0, false)
	await get_tree().process_frame
	assert_eq(run.ground_pickups().size(), 0, "full backpack: nothing on the ground")


func test_walk_over_opens_showcase_and_pauses_then_close_adds_to_backpack() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	run.spawn_ground_pickup("lemon", Vector2(400, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_false(run.pickup_showcase_visible(), "far away: no pickup")
	run._player.global_position = Vector2(380, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible(), "walking over the prop opens the close-up")
	assert_true(get_tree().paused, "close-up pauses the game")
	assert_eq(run.ground_pickups().size(), 0, "picked prop leaves the ground")
	assert_eq(run.deck.backpack_count(), before, "not in backpack while the close-up shows")
	var sc := run.pickup_showcase()
	assert_eq(sc.shown_name(), run.design.ingredient_name("lemon"))
	assert_eq(sc.shown_effect(), run.ingredient_effect_text("lemon"))
	assert_ne(sc.shown_effect(), "")
	run.close_pickup_showcase()
	assert_false(run.pickup_showcase_visible())
	assert_false(get_tree().paused, "closing the close-up resumes the game")
	assert_eq(run.deck.backpack_count(), before + 1, "prop enters the backpack on close")
	assert_true(Array(run.deck.backpack_ids()).has("lemon"))


func test_tap_on_showcase_closes_it() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	run.spawn_ground_pickup("chili", run._player.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = Vector2(360, 640)
	var vp := get_viewport()
	vp.push_input(tap)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(run.pickup_showcase_visible(), "tap closes the close-up")
	assert_false(get_tree().paused)
	assert_eq(run.deck.backpack_count(), before + 1)


func test_full_backpack_at_pickup_leaves_prop_on_ground() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	run.spawn_ground_pickup("ice", run._player.global_position + Vector2(20, 0))
	while run.deck.free_slots() > 0:
		run.deck.add_to_backpack("lemon", 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_false(run.pickup_showcase_visible())
	assert_eq(run.ground_pickups().size(), 1, "full backpack: prop stays on the ground")


func test_closing_showcase_keeps_pause_if_backpack_open() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	run.spawn_ground_pickup("mint", run._player.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(run.pickup_showcase_visible())
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	run.close_pickup_showcase()
	assert_true(get_tree().paused, "backpack still open keeps the pause")
	run.toggle_backpack_panel()
	assert_false(get_tree().paused)


func test_cup_drop_still_unlocks_directly() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	run._unlock_shaker("twin")
	assert_true(run.unlocked_shakers.has("twin"))
	assert_eq(run.ground_pickups().size(), 0)
	assert_eq(run.deck.backpack_count(), before)
