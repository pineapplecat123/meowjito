extends GutTest


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			(c as CombatRun).enter_classic_mode()
			return c
	return null


func test_main_run_boots_day_night_systems() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_false(run.sandbox_mode)
	assert_not_null(run.day_night)
	assert_not_null(run.camp)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY)
	assert_eq(run.day_night.bar_bottles, 3)
	assert_not_null(run.find_child("BarZone", true, false))
	assert_not_null(run.find_child("StartBusinessButton", true, false))
	assert_not_null(run.find_child("BarPanelButton", true, false))


func test_sandbox_hides_day_night_ui() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	assert_true(run.sandbox_mode)
	var start_btn := run.find_child("StartBusinessButton", true, false) as Button
	var bar_btn := run.find_child("BarPanelButton", true, false) as Button
	assert_false(start_btn.visible)
	assert_false(bar_btn.visible)


func test_prep_start_business_and_bar_craft() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	# Force short day and stand in bar.
	run.day_night.day_duration = 0.2
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(0.2)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
	run.camp.add_warehouse_materials(2)
	assert_true(run.craft_empty_cup_from_bar())
	assert_eq(run.camp.empty_cups, 1)
	assert_true(run.start_business())
	assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)


func test_death_drops_loot_and_revives_with_bottle() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.combat_locked = true
	run.camp.add_carried_materials(3)
	run.deck.clear()
	run._player.clear_current_load()
	run.deck.add_to_backpack("lemon", 2)
	var bottles_before := run.day_night.bar_bottles
	run._player.global_position = Vector2(120, -80)
	run._player.receive_hit(9999.0)
	await get_tree().process_frame
	assert_true(run._player.is_alive(), "should revive using a bottle")
	assert_eq(run.day_night.bar_bottles, bottles_before - 1)
	assert_eq(run.camp.carried_cup_materials, 0)
	assert_eq(run.deck.total_count(), 0)
	assert_eq(run._player.current_load_ids().size(), 0)
	assert_gt(run.loot_drops().size(), 0)
	var bag: LootDrop = run.loot_drops()[0]
	assert_eq(bag.cup_materials, 3)
	assert_eq(bag.props.size(), 2)
	assert_eq(bag.props[0], "lemon")
	assert_eq(bag.props[1], "lemon")


func test_defeat_when_no_bottles_left() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.day_night.bar_bottles = 0
	run._player.receive_hit(9999.0)
	await get_tree().process_frame
	assert_false(run._player.is_alive())
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DEFEAT)
	assert_true(run._overlay.visible)


func test_loot_bag_pickup_restores_carried() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.deck.clear()
	var bag := LootDrop.new()
	bag.setup(2, ["ice", "mint"])
	run._loot_layer.add_child(bag)
	bag.global_position = run._player.global_position
	run._try_loot_pickup()
	assert_eq(run.camp.carried_cup_materials, 2)
	assert_eq(run.deck.backpack_count(), 2)
	assert_eq(run.loot_drops().size(), 0)
