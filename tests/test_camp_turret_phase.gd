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


func _enter_prep(run: CombatRun) -> void:
	run.day_night.day_duration = 0.05
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(0.05)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)


func test_camp_layout_boots_with_fence_bar_chest() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_not_null(run.camp_layout)
	assert_not_null(run.turret_system)
	assert_not_null(run.phase_spawner)
	assert_true(run.camp_layout.is_inside_fence(run.bar_zone_center()))
	assert_false(run.camp_layout.is_inside_fence(run.bar_zone_center() + Vector2(0, -800)))
	assert_eq(run.day_night.bar_bottles, 3)


func test_prep_fence_clamps_player_day_and_night_free() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.global_position = run.bar_zone_center() + Vector2(0, -700)
	run._apply_prep_fence_clamp()
	assert_lt(run._player.global_position.y, run.bar_zone_center().y - 400)
	_enter_prep(run)
	assert_true(run.camp_layout.is_fence_restricting())
	run._player.global_position = run.bar_zone_center() + Vector2(0, -700)
	run._apply_prep_fence_clamp()
	assert_true(run.camp_layout.is_inside_fence(run._player.global_position, 18.0))
	assert_true(run.start_business())
	assert_false(run.camp_layout.is_fence_restricting())
	run._player.global_position = run.bar_zone_center() + Vector2(0, -700)
	run._apply_prep_fence_clamp()
	assert_lt(run._player.global_position.y, run.bar_zone_center().y - 400)


func test_turret_placement_validity_move_reclaim() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	_enter_prep(run)
	run.camp.add_warehouse_materials(3)
	assert_true(run.craft_empty_cup_from_bar())
	assert_true(run.craft_empty_cup_from_bar())
	var good := run.bar_zone_center() + Vector2(120, 80)
	assert_true(run.camp_layout.is_valid_turret_placement(good, []))
	var bad_bar := run.bar_zone_center()
	assert_false(run.camp_layout.is_valid_turret_placement(bad_bar, []))
	var bad_out := run.bar_zone_center() + Vector2(0, -700)
	assert_false(run.camp_layout.is_valid_turret_placement(bad_out, []))
	var tid := run.place_turret_at(good)
	assert_ne(tid, "")
	assert_eq(run.camp.turret_ids().size(), 1)
	assert_not_null(run.turret_system.get_turret_node(tid))
	var moved := good + Vector2(40, 30)
	assert_true(run.move_turret_to(tid, moved))
	var tpos: Vector2 = run.camp.get_turret(tid)["pos"]
	assert_eq(tpos, moved)
	assert_true(run.reclaim_turret_id(tid))
	assert_eq(run.camp.turret_ids().size(), 0)
	assert_eq(run.camp.empty_cups, 2)


func test_empty_turret_does_not_fire_loaded_does() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	_enter_prep(run)
	run.camp.add_warehouse_materials(1)
	assert_true(run.craft_empty_cup_from_bar())
	var pos := run.bar_zone_center() + Vector2(100, 60)
	var tid := run.place_turret_at(pos)
	assert_ne(tid, "")
	var node := run.turret_system.get_turret_node(tid)
	assert_not_null(node)
	assert_true(node.is_empty_cup())
	assert_false(node.can_fire())
	run.deck.add_to_backpack("lemon", 1)
	assert_true(run.load_prop_into_turret_id(tid, "lemon", false))
	node = run.turret_system.get_turret_node(tid)
	assert_false(node.is_empty_cup())
	assert_true(node.can_fire())
	var enemy := Enemy.new()
	enemy.setup(run.balance, run._player, pos + Vector2(80, 0))
	run._entities.add_child(enemy)
	run._spawner.track_enemy(enemy)
	var bullets_before := 0
	for c in run._bullets.get_children():
		if c is Bullet:
			bullets_before += 1
	node._fire_timer = 0.0
	node._physics_process(0.016)
	var bullets_after := 0
	for c2 in run._bullets.get_children():
		if c2 is Bullet:
			bullets_after += 1
	assert_gt(bullets_after, bullets_before)


func test_day_night_drops_and_extra_enemy_tier() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	var mats0 := run.camp.carried_cup_materials
	var gold0 := run.camp.gold
	run.grant_cup_material_drop(2)
	run.grant_gold_drop(3)
	assert_eq(run.camp.carried_cup_materials, mats0 + 2)
	assert_eq(run.camp.gold, gold0 + 3)
	run.camp.extra_enemy_tier = 2
	assert_eq(run.camp.extra_enemy_tier, 2)
	_enter_prep(run)
	assert_true(run.start_business())
	assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)
	assert_not_null(run.phase_spawner)
	assert_false(run._spawner.enabled)


func test_wine_demon_steal_drop_and_return() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	_enter_prep(run)
	assert_true(run.start_business())
	var bottles0 := run.day_night.bar_bottles
	var demon := run.phase_spawner.spawn_demon_at(run.bar_zone_center() + Vector2(30, 0))
	assert_not_null(demon)
	assert_true(demon.is_wine_demon)
	demon.global_position = run.bar_zone_center()
	demon._try_steal()
	assert_true(demon.carrying_bottle)
	assert_eq(run.day_night.bar_bottles, bottles0 - 1)
	# 先把玩家拉开，避免掉落当帧被自动捡回。
	run._player.global_position = run.bar_zone_center() + Vector2(0, -220)
	var spawned_before := run.wine_bottles_spawned
	demon.receive_hit(9999.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_gt(run.wine_bottles_spawned, spawned_before)
	var drops := run.wine_bottle_drops()
	assert_gt(drops.size(), 0, "demon should drop a wine bottle")
	var drop = drops[0]
	run._player.global_position = drop.global_position
	run._try_wine_bottle_pickup()
	assert_eq(run.day_night.bar_bottles, bottles0)
	assert_eq(run.wine_bottle_drops().size(), 0)


func test_sandbox_still_hides_camp_systems() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run.enter_sandbox()
	await get_tree().process_frame
	assert_true(run.sandbox_mode)
	assert_false(run.phase_spawner.enabled)
	assert_false(run.camp_layout.visible)
