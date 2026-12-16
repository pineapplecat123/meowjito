extends GutTest


func after_each() -> void:
	get_tree().paused = false



## Starting ammo is drawn into the cup as soon as the fixed tin start begins,
## so owned count must include the draw pile, the discard, and the current load.
func _owned_count(run: CombatRun, item_id: String = "") -> int:
	var ids: Array = []
	ids.append_array(run.deck.backpack_ids())
	ids.append_array(run.deck.discard_ids())
	if run._player:
		ids.append_array(run._player.current_load_ids())
	if item_id == "":
		return ids.size()
	var n := 0
	for id in ids:
		if str(id) == item_id:
			n += 1
	return n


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
	var before := _owned_count(run)
	var e := _spawn_enemy(run, "elite", Vector2(300, 300))
	e.receive_hit(99999.0, false)
	await get_tree().process_frame
	var drops := run.ground_pickups()
	assert_gte(drops.size(), 1, "elite kill leaves a ground drop")
	assert_eq(_owned_count(run), before, "drop does not go straight into the backpack")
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
	var before := _owned_count(run, "lemon")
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
	assert_eq(_owned_count(run, "lemon"), before, "not in backpack while the close-up shows")
	var sc := run.pickup_showcase()
	assert_eq(sc.shown_name(), run.design.ingredient_name("lemon"))
	assert_eq(sc.shown_effect(), run.ingredient_effect_text("lemon"))
	assert_ne(sc.shown_effect(), "")
	run.close_pickup_showcase()
	assert_false(run.pickup_showcase_visible())
	assert_false(get_tree().paused, "closing the close-up resumes the game")
	assert_eq(_owned_count(run, "lemon"), before + 1, "prop enters the backpack on close")


## The GUT panel sits on top of the game and would swallow GUI clicks, so its
## controls ignore the mouse while a click is sent.
func _set_gut_mouse_passthrough(on: bool) -> void:
	var layer := get_tree().root.get_node_or_null("GutRunner/GutLayer")
	if layer == null:
		return
	var stack: Array = [layer]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Control:
			var ctl := n as Control
			if on:
				ctl.set_meta("saved_mouse_filter", ctl.mouse_filter)
				ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			elif ctl.has_meta("saved_mouse_filter"):
				ctl.mouse_filter = ctl.get_meta("saved_mouse_filter")


func _click_at(pos: Vector2) -> void:
	var vp := get_viewport()
	_set_gut_mouse_passthrough(true)
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	vp.push_input(motion, true)
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		vp.push_input(ev, true)
		await get_tree().process_frame
	await get_tree().process_frame
	_set_gut_mouse_passthrough(false)


func _click_control(c: Control) -> void:
	await _click_at(c.get_global_rect().get_center())


func _open_showcase(run: CombatRun, id: String) -> void:
	run.spawn_ground_pickup(id, run._player.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame


func test_showcase_has_keep_and_discard_buttons() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await _open_showcase(run, "lemon")
	assert_true(run.pickup_showcase_visible())
	var sc := run.pickup_showcase()
	assert_not_null(sc.keep_button())
	assert_not_null(sc.discard_button())
	assert_eq(sc.keep_button().text, "保留")
	assert_eq(sc.discard_button().text, "丢弃")
	assert_null(sc.find_child("Hint", true, false), "old tap-anywhere hint is gone")
	run.close_pickup_showcase()


func test_blank_tap_or_key_does_not_close_or_collect() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	await _open_showcase(run, "chili")
	assert_true(run.pickup_showcase_visible())
	# Tap blank spots: corners and just above the buttons.
	await _click_at(Vector2(20, 20))
	await _click_at(Vector2(360, 1240))
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = Vector2(700, 30)
	get_viewport().push_input(touch, true)
	await get_tree().process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	get_viewport().push_input(key, true)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(run.pickup_showcase_visible(), "blank tap / key does not close the close-up")
	assert_true(get_tree().paused, "still paused while waiting for a choice")
	assert_eq(run.deck.backpack_count(), before, "blank tap does not collect the prop")
	assert_eq(run.ground_pickups().size(), 0)
	run.close_pickup_showcase()


func test_keep_button_adds_to_backpack() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := run.deck.backpack_count()
	await _open_showcase(run, "chili")
	assert_true(run.pickup_showcase_visible())
	var kb := run.pickup_showcase().keep_button()
	await _click_control(kb)
	assert_false(run.pickup_showcase_visible(), "keep closes the close-up")
	assert_false(get_tree().paused, "keep resumes the game")
	assert_eq(_owned_count(run, "chili"), 1, "keep puts the prop in the backpack")
	assert_eq(run.ground_pickups().size(), 0)


func test_discard_button_removes_prop_without_backpack() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var before := _owned_count(run, "mint")
	await _open_showcase(run, "mint")
	assert_true(run.pickup_showcase_visible())
	await _click_control(run.pickup_showcase().discard_button())
	assert_false(run.pickup_showcase_visible(), "discard closes the close-up")
	assert_false(get_tree().paused, "discard resumes the game")
	assert_eq(_owned_count(run, "mint"), before, "discard does not add to the backpack")
	assert_eq(run.ground_pickups().size(), 0, "discarded prop is gone from the ground")


func test_discard_keeps_pause_if_backpack_open() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await _open_showcase(run, "ice")
	assert_true(run.pickup_showcase_visible())
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	run.discard_pickup_showcase()
	assert_true(get_tree().paused, "backpack still open keeps the pause after discard")
	run.toggle_backpack_panel()
	assert_false(get_tree().paused)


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
