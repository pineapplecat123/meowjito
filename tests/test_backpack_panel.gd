extends GutTest

func after_each() -> void:
	get_tree().paused = false


func _run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			(c as CombatRun).enter_classic_mode()
			return c
	return null


func test_owned_counts_merges_backpack_discard_and_load() -> void:
	var deck := AmmoDeck.new(3, 5, 12)
	for id in ["lemon", "lemon", "soda", "chili"]:
		deck.add_to_backpack(id, 1)
	deck.discard_load(["soda"])
	var rows := deck.owned_counts(["mint"])
	var by_id := {}
	for r in rows:
		by_id[str(r["id"])] = int(r["count"])
	assert_eq(by_id.get("lemon", 0), 2)
	assert_eq(by_id.get("soda", 0), 2)
	assert_eq(by_id.get("chili", 0), 1)
	assert_eq(by_id.get("mint", 0), 1)


func test_backpack_button_toggles_panel() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_false(run.backpack_panel_visible())
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	run.toggle_backpack_panel()
	assert_false(run.backpack_panel_visible())


func test_panel_lists_all_owned_with_catalog_names_and_effect() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var entries := run.backpack_entries()
	var by_id := {}
	var total := 0
	for e in entries:
		by_id[str(e["id"])] = e
		total += int(e["count"])
	var loaded := 0
	if run._player:
		for id in run._player.current_load_ids():
			if str(id) == "base_spirit":
				loaded += 1
	var owned := total + loaded
	assert_eq(owned, 3, "starting_ammo base_spirit x3, counting ones already loaded")
	assert_true(by_id.has("base_spirit") or loaded > 0)
	if by_id.has("base_spirit"):
		assert_eq(int(by_id["base_spirit"]["count"]) + loaded, 3)
	if by_id.has("base_spirit"):
		assert_eq(str(by_id["base_spirit"]["name"]), "基酒")
	else:
		assert_eq(run.design.ingredient_name("base_spirit"), "基酒")
	run.toggle_backpack_panel()
	await get_tree().process_frame
	var del := run._bag_panel.find_child("DeleteButton", true, false) as Button
	assert_not_null(del, "backpack has a delete button")
	assert_eq(del.text, "删除")
	run.toggle_backpack_panel()
	assert_false(get_tree().paused)


func test_opening_backpack_pauses_combat_and_closing_resumes() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_false(get_tree().paused)
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	assert_true(get_tree().paused, "opening backpack pauses combat")
	var hud := run.get_node_or_null("HUD")
	assert_not_null(hud)
	assert_eq(hud.process_mode, Node.PROCESS_MODE_ALWAYS)
	run.toggle_backpack_panel()
	assert_false(run.backpack_panel_visible())
	assert_false(get_tree().paused, "closing backpack resumes combat")


func _ids_in_box(run: CombatRun) -> Array:
	var ids := Array(run.bag_physics_box().ball_ids())
	ids.sort()
	return ids


func _sorted(a: Array) -> Array:
	var out := a.duplicate()
	out.sort()
	return out


func _clear_all(run: CombatRun) -> void:
	run.deck.clear()
	if run._player:
		run._player._current_load.clear()
	run.refresh_backpack_panel()
	await get_tree().process_frame


func _fill_bag(run: CombatRun, ids: Array) -> void:
	await _clear_all(run)
	for id in ids:
		run.deck.add_to_backpack(id, 1)
	run.refresh_backpack_panel()
	await get_tree().process_frame


func _dim_count_for(box: BagPhysicsBox, id: String) -> int:
	var ids := box.ball_ids()
	var dims := box.ball_dim_flags()
	var n := 0
	for i in ids.size():
		if ids[i] == id and dims[i]:
			n += 1
	return n


func _pos_by_id(box: BagPhysicsBox) -> Dictionary:
	var out := {}
	var ids := box.ball_ids()
	var pos := box.ball_positions()
	for i in ids.size():
		if not out.has(ids[i]):
			out[ids[i]] = []
		out[ids[i]].append(pos[i])
	return out


func _settle(box: BagPhysicsBox, frames: int = 240) -> void:
	for _i in range(frames):
		box.step(1.0 / 60.0)


func test_bag_keeps_loaded_and_discarded_props_dimmed() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var box := run.bag_physics_box()
	assert_not_null(box)
	await _fill_bag(run, ["lemon", "blueberry", "ice", "soda", "chili", "mint"])
	assert_eq(box.ball_count(), 6, "all six in draw pile are shown")
	assert_eq(box.dimmed_ball_count(), 0, "draw pile props are normal")

	# 装填：从背包抽 3 发进调酒器 → 留在包里，变暗
	var load1: Array = Array(run.deck.draw_load(3))
	run._player._current_load.assign(load1)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(load1.size(), 3)
	assert_eq(box.ball_count(), 6, "loaded bullets stay in the bag view")
	assert_eq(box.dimmed_ball_count(), 3, "cup props are dimmed")
	for id in load1:
		assert_eq(_dim_count_for(box, str(id)), load1.count(id), "each cup prop is dimmed")

	# 打出：装填进弃牌堆 → 仍留着，仍是暗色
	run._player._current_load.clear()
	run.deck.discard_load(load1)
	assert_eq(run.deck.discard_count(), 3)
	assert_eq(box.ball_count(), 6, "discarded bullets stay in the bag view")
	assert_eq(box.dimmed_ball_count(), 3, "discarded props are dimmed")

	var load2: Array = Array(run.deck.draw_load(3))
	run._player._current_load.assign(load2)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(box.ball_count(), 6, "draw pile empty: bag still shows all owned")
	assert_eq(box.dimmed_ball_count(), 6, "all owned are used now")
	run._player._current_load.clear()
	run.deck.discard_load(load2)
	assert_eq(run.deck.discard_count(), 6)
	assert_eq(box.ball_count(), 6)
	assert_eq(box.dimmed_ball_count(), 6)

	# 洗回：弃牌洗回背包再抽 3 → 6 个都还在；回到抽牌堆的 3 个恢复正常色
	var load3: Array = Array(run.deck.draw_load(3))
	run._player._current_load.assign(load3)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(load3.size(), 3)
	assert_eq(run.deck.backpack_count(), 3)
	assert_eq(box.ball_count(), 6, "reshuffle keeps every owned prop in the bag")
	assert_eq(box.dimmed_ball_count(), 3, "only the cup props stay dimmed after reshuffle")
	assert_eq(_ids_in_box(run), _sorted(["lemon", "blueberry", "ice", "soda", "chili", "mint"]))
	for id in run.deck.backpack_ids():
		assert_eq(_dim_count_for(box, str(id)), 0, "reshuffled draw-pile prop is normal again")


func test_used_props_change_dim_in_place_without_respawn() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["lemon", "blueberry", "ice", "soda", "chili", "mint"])
	_settle(box)
	var before := box.ball_positions().duplicate()
	var load1: Array = Array(run.deck.draw_load(3))
	run._player._current_load.assign(load1)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(box.ball_positions(), before, "loading into the cup does not move or respawn balls")
	run._player._current_load.clear()
	run.deck.discard_load(load1)
	assert_eq(box.ball_positions(), before, "discarding keeps balls in place")
	var load2: Array = Array(run.deck.draw_load(3))
	run._player._current_load.assign(load2)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	run._player._current_load.clear()
	run.deck.discard_load(load2)
	var load3: Array = Array(run.deck.draw_load(3))  # reshuffle 6, draw 3
	run._player._current_load.assign(load3)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(box.ball_count(), 6)
	assert_eq(box.ball_positions(), before, "reshuffled props stay where they were, only undim")
	for p in box.ball_positions():
		assert_gt(p.y, 0.0, "no ball dropped in from above on reshuffle")


func test_newly_picked_up_prop_still_drops_in_from_above() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["lemon", "blueberry", "ice"])
	_settle(box)
	run.deck.add_to_backpack("mint", 1)
	await get_tree().process_frame
	assert_eq(box.ball_count(), 4)
	var ids := box.ball_ids()
	var idx := ids.find("mint")
	assert_lt(box.ball_positions()[idx].y, 0.0, "new pickup spawns above the open bag mouth")


func test_starting_cup_props_show_dimmed_in_bag() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var box := run.bag_physics_box()
	var cup := run._player.current_load_ids().size()
	assert_eq(box.ball_count(), run.bag_owned_count())
	assert_eq(box.dimmed_ball_count(), cup + run.deck.discard_count())


func _select_ball(run: CombatRun, want_dim: bool, id: String = "") -> String:
	var box := run.bag_physics_box()
	var ids := box.ball_ids()
	var dims := box.ball_dim_flags()
	var pos := box.ball_positions()
	for i in ids.size():
		if dims[i] == want_dim and (id == "" or ids[i] == id):
			box._try_select_at(pos[i])
			return ids[i]
	return ""


func test_delete_dimmed_discard_prop_removes_it_from_discard() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["lemon", "lemon", "chili", "mint"])
	run.deck.discard_load(run.deck.draw_load(2))
	await get_tree().process_frame
	assert_eq(box.ball_count(), 4)
	assert_eq(box.dimmed_ball_count(), 2)
	_settle(box)
	run.toggle_backpack_panel()
	await get_tree().process_frame
	var picked := _select_ball(run, true)
	assert_ne(picked, "")
	assert_true(box.selected_ball_dimmed())
	var disc_before := run.deck.discard_ids().count(picked)
	var draw_before := run.deck.backpack_ids().count(picked)
	assert_true(run.delete_selected_backpack_item())
	await get_tree().process_frame
	assert_eq(run.deck.discard_ids().count(picked), disc_before - 1, "dimmed copy removed from discard")
	assert_eq(run.deck.backpack_ids().count(picked), draw_before, "draw-pile copies untouched")
	assert_eq(box.ball_count(), 3, "no ghost ball left")
	assert_eq(box.dimmed_ball_count(), 1)
	run.toggle_backpack_panel()


func test_delete_dimmed_cup_prop_removes_it_from_cup() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["soda", "ice"])
	var load1: Array = Array(run.deck.draw_load(2))
	run._player._current_load.assign(load1)
	run.refresh_backpack_panel()
	await get_tree().process_frame
	assert_eq(box.ball_count(), 2)
	assert_eq(box.dimmed_ball_count(), 2)
	_settle(box)
	var picked := _select_ball(run, true, "soda")
	assert_eq(picked, "soda")
	assert_true(run.delete_selected_backpack_item())
	assert_eq(run._player.current_load_ids().count("soda"), 0, "removed from the cup")
	assert_eq(run._player._cycle.load_ids.count("soda"), 0, "reload cycle copy stays in sync")
	assert_eq(box.ball_count(), 1)
	assert_eq(Array(box.ball_ids()), ["ice"])
	assert_eq(run.deck.total_count(), 0)


func test_delete_normal_prop_prefers_draw_pile_copy() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["lemon", "lemon", "lemon"])
	run.deck.discard_load(run.deck.draw_load(1))
	run.refresh_backpack_panel()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(box.ball_count(), 3)
	_settle(box)
	var picked := _select_ball(run, false, "lemon")
	assert_eq(picked, "lemon")
	assert_true(run.delete_selected_backpack_item())
	assert_eq(run.deck.backpack_ids().count("lemon"), 1, "one draw-pile lemon deleted")
	assert_eq(run.deck.discard_ids().count("lemon"), 1, "dimmed copy stays")
	assert_eq(box.ball_count(), 2)
	assert_eq(_dim_count_for(box, "lemon"), 1)


func test_delete_selected_backpack_item_in_normal_run() -> void:
	var run := _run()
	assert_not_null(run)
	if run.awaiting_start_pick:
		run.choose_start_shaker("tin")
	await get_tree().process_frame
	run.deck.clear()
	assert_eq(run.deck.add_to_backpack("lemon", 2), 2)
	run._selected_backpack_id = "lemon"
	assert_true(run.delete_selected_backpack_item())
	assert_eq(run.deck.backpack_count(), 1)
	assert_eq(str(run.deck.backpack_ids()[0]), "lemon")
	assert_eq(run._selected_backpack_id, "")


func test_bag_slides_in_from_right_and_back_while_paused() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_almost_eq(run.bag_slide_amount(), 0.0, 0.001)
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	assert_true(get_tree().paused)
	assert_true(run._bag_panel.visible)
	await get_tree().create_timer(0.6, true, false, true).timeout
	# Headless frame timing can leave the final tween step pending.
	var deadline := Time.get_ticks_msec() + 2000
	while run._bag_tween != null and run._bag_tween.is_valid() and run._bag_tween.is_running() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	assert_almost_eq(run.bag_slide_amount(), 1.0, 0.01, "slide-in animates while tree is paused")
	var vw := run.get_viewport().get_visible_rect().size.x
	assert_almost_eq(run._bag_panel.get_global_rect().end.x, vw, 1.0, "open panel sits on the right edge")
	run.toggle_backpack_panel()
	assert_false(run.backpack_panel_visible())
	assert_false(get_tree().paused, "closing resumes combat right away")
	await get_tree().create_timer(0.6, true, false, true).timeout
	# Headless frame timing can leave the final tween step pending.
	var close_deadline := Time.get_ticks_msec() + 2000
	while run._bag_tween != null and run._bag_tween.is_valid() and run._bag_tween.is_running() and Time.get_ticks_msec() < close_deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	assert_almost_eq(run.bag_slide_amount(), 0.0, 0.01, "slide-out")
	assert_true(run._bag_panel.visible, "closed panel stays laid out off the right edge")
	assert_gte(run._bag_panel.get_global_rect().position.x, vw - 1.0, "closed panel is off the right edge")


func test_bag_physics_keeps_running_while_backpack_pauses_combat() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var box := run.bag_physics_box()
	await _fill_bag(run, ["lemon", "blueberry", "ice", "chili"])
	run.toggle_backpack_panel()
	assert_true(get_tree().paused)
	for _i in range(3):
		await get_tree().process_frame
	var before: Array = box.ball_positions()
	assert_eq(before.size(), 4, "balls exist once the open panel has a size")
	for _i in range(12):
		await get_tree().physics_frame
	var after: Array = box.ball_positions()
	var moved := 0
	for i in before.size():
		if (after[i] as Vector2).y > (before[i] as Vector2).y + 5.0:
			moved += 1
	assert_gt(moved, 0, "bullets keep falling while combat is paused")
	assert_eq(box.process_mode, Node.PROCESS_MODE_ALWAYS)
	run.toggle_backpack_panel()


func test_closed_backpack_settles_bullets_before_it_opens() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	await get_tree().process_frame
	var box := run.bag_physics_box()
	assert_false(run.backpack_panel_visible(), "bag starts closed")
	assert_true(box.simulate_when_hidden, "closed bag keeps simulating")
	await _fill_bag(run, ["lemon", "blueberry", "ice", "soda", "chili", "mint"])
	for _i in range(180):
		await get_tree().physics_frame
	assert_gt(box.ball_positions().size(), 0, "balls exist while the bag is closed")
	for p in box.ball_positions():
		assert_gt(p.y, box.size.y * 0.5, "closed bag already settled bullets at the bottom")
	run.toggle_backpack_panel()
	await get_tree().create_timer(0.4, true, false, true).timeout
	for p in box.ball_positions():
		assert_gt(p.y, box.size.y * 0.5, "opening shows them already at the bottom")
	run.toggle_backpack_panel()
