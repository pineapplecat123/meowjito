extends GutTest

## 昼夜循环 + 塔防（v7）端到端联调：喵吉托主循环/仓储 + Cylinder 营地/炮塔/刷怪/恶魔。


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


func _frames(n: int = 2) -> void:
	for _i in n:
		await get_tree().process_frame


func _bullet_count(run: CombatRun) -> int:
	var n := 0
	for c in run._bullets.get_children():
		if c is Bullet and not c.is_queued_for_deletion():
			n += 1
	return n


func _clear_enemies(run: CombatRun) -> void:
	for e in run._spawner.get_alive_enemies():
		if e != null and is_instance_valid(e):
			(e as Node).queue_free()


## 白天计时走完并站在吧台 → 准备阶段。
func _day_to_prep(run: CombatRun) -> void:
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(run.day_night.day_duration + 0.01)
	await _frames()


func _night_to_next_day(run: CombatRun) -> void:
	run.day_night.tick(run.day_night.night_duration + 0.01)
	await _frames()


func test_day_phase_movement_drops_overtime_and_prep() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY)
	assert_eq(run.day_night.day, 1)
	assert_false(run.camp_layout.is_fence_restricting(), "day fence must not restrict")

	# 白天自由进出营地：走出栅栏后不会被拉回。
	var outside := run.bar_zone_center() + Vector2(0, -760)
	run._player.global_position = outside
	run._apply_prep_fence_clamp()
	await _frames(3)
	assert_false(run.camp_layout.is_inside_fence(run._player.global_position))
	assert_almost_eq(run._player.global_position.y, outside.y, 1.0)
	# 提前回家不切阶段。
	run._player.global_position = run.bar_zone_center()
	run._update_bar_presence()
	run.day_night.tick(1.0)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY, "early return must not enter prep")

	# 白天打怪掉杯材。
	run._player.global_position = outside
	run._update_bar_presence()
	var mats0 := run.camp.carried_cup_materials
	var wild := run.phase_spawner.spawn_wild_at(outside + Vector2(60, 0))
	await _frames()
	wild.receive_hit(99999.0)
	await _frames()
	assert_eq(run.camp.carried_cup_materials, mats0 + 1, "day kill grants cup material")

	# 17:00 后仍在外面 → 超时持续扣血。
	run.day_night.tick(run.day_night.day_duration + 0.01)
	assert_true(run.day_night.is_overtime)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY)
	assert_eq(run.day_night.clock_text(), "17:00")
	var hp0: float = run._player.hp
	for _i in 30:
		await get_tree().physics_frame
	assert_lt(run._player.hp, hp0, "overtime outside drains hp")

	# 回到吧台 → 准备阶段。
	run._player.global_position = run.bar_zone_center()
	for _i in 3:
		await get_tree().physics_frame
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
	assert_false(run.day_night.is_overtime)


func test_prep_phase_storage_turrets_shop_and_start_business() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	await _day_to_prep(run)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
	assert_true(run.camp_layout.is_fence_restricting())
	var start_btn := run.find_child("StartBusinessButton", true, false) as Button
	var bar_btn := run.find_child("BarPanelButton", true, false) as Button
	assert_true(start_btn.visible, "start business visible in prep")
	assert_true(bar_btn.visible, "bar button visible in prep")

	# 栅栏把玩家限制在营地内。
	for off in [Vector2(0, -900), Vector2(900, 0), Vector2(-900, 300), Vector2(0, 900)]:
		run._player.global_position = run.bar_zone_center() + off
		await get_tree().physics_frame
		await get_tree().physics_frame
		assert_true(
			run.camp_layout.is_inside_fence(run._player.global_position),
			"prep fence keeps player inside (%s)" % str(off)
		)

	# 存杯材、合成空杯。
	run._player.global_position = run.bar_zone_center() + Vector2(0, -200)
	run.camp.add_carried_materials(3)
	assert_eq(run.deposit_all_materials_from_bar(), 3)
	assert_eq(run.camp.carried_cup_materials, 0)
	assert_eq(run.camp.warehouse_cup_materials, 3)
	assert_true(run.craft_empty_cup_from_bar())
	assert_true(run.craft_empty_cup_from_bar())
	assert_eq(run.camp.empty_cups, 2)
	assert_eq(run.camp.warehouse_cup_materials, 1)

	# 放置规则：压吧台 / 栅栏外 / 压箱子 都不合法。
	var bar := run.bar_zone_center()
	assert_false(run.camp_layout.is_valid_turret_placement(bar, []))
	assert_false(run.camp_layout.is_valid_turret_placement(bar + Vector2(0, -800), []))
	assert_false(run.camp_layout.is_valid_turret_placement(run.camp_layout.chest_position(), []))
	assert_eq(run.place_turret_at(bar), "", "cannot place on the bar")
	assert_eq(run.place_turret_at(bar + Vector2(0, -800)), "", "cannot place outside fence")
	assert_eq(run.camp.turret_ids().size(), 0)
	assert_eq(run.camp.empty_cups, 2)

	# 吧台按钮进入放置模式（不再立刻确认），走到合适位置确认。
	run.toggle_bar_panel()
	assert_true(run.begin_turret_placement_from_bar())
	assert_true(run.turret_placement_active())
	assert_false(run._bar_panel.visible, "bar panel closes for placement")
	var confirm := run.find_child("TurretConfirmButton", true, false) as Button
	assert_true(confirm.visible, "confirm button shown in placement mode")
	# 预览压在吧台上：确认失败并保持放置模式。
	run._player.global_position = bar + Vector2(-64, 0)
	run._player._aim_dir = Vector2.RIGHT
	assert_eq(run.confirm_turret_placement(), "")
	assert_true(run.turret_placement_active())
	assert_eq(run.camp.turret_ids().size(), 0)
	run._player.global_position = bar + Vector2(120, -200)
	run._player._aim_dir = Vector2.DOWN
	var tid := run.confirm_turret_placement()
	assert_ne(tid, "", "confirm places turret at preview")
	assert_false(run.turret_placement_active())
	assert_false(confirm.visible)
	assert_eq(run.camp.turret_ids().size(), 1)
	assert_eq(run.camp.empty_cups, 1)
	var placed: Vector2 = run.camp.get_turret(tid)["pos"]
	assert_true(run.camp_layout.is_inside_fence(placed))
	assert_not_null(run.turret_system.get_turret_node(tid))
	# 不能与已有炮塔重叠。
	assert_eq(run.place_turret_at(placed), "")

	# 装填道具（背包）。
	var node := run.turret_system.get_turret_node(tid)
	assert_true(node.is_empty_cup())
	run.deck.add_to_backpack("lemon", 1)
	assert_true(run.load_nearest_turret_from_bar())
	node = run.turret_system.get_turret_node(tid)
	assert_false(node.is_empty_cup())
	assert_eq(node.props, ["lemon"] as Array[String])

	# 挪动：吧台按钮进入挪动模式，确认后位置改变，道具保留。
	run._player.global_position = placed
	assert_true(run.begin_turret_move_from_bar())
	assert_eq(run.turret_system.moving_turret_id, tid)
	run._player.global_position = bar + Vector2(-140, -200)
	run._player._aim_dir = Vector2.DOWN
	assert_eq(run.confirm_turret_placement(), tid)
	var moved: Vector2 = run.camp.get_turret(tid)["pos"]
	assert_ne(moved, placed)
	assert_eq(run.turret_system.get_turret_node(tid).global_position, moved)
	assert_false(run.turret_system.get_turret_node(tid).is_empty_cup())
	# 非法挪动（吧台上）被拒绝。
	assert_false(run.move_turret_to(tid, bar))
	assert_eq(run.camp.get_turret(tid)["pos"], moved)

	# 收回：空杯与道具返还。
	var cups_before := run.camp.empty_cups
	var bag_before := run.deck.backpack_count() + run.camp.warehouse_props.size()
	run._player.global_position = moved
	assert_true(run.reclaim_nearest_turret_from_bar())
	assert_eq(run.camp.turret_ids().size(), 0)
	assert_eq(run.camp.empty_cups, cups_before + 1)
	assert_eq(run.deck.backpack_count() + run.camp.warehouse_props.size(), bag_before + 1)
	await _frames()
	assert_null(run.turret_system.get_turret_node(tid))

	# 商店：升级 + 加怪。
	run.camp.add_gold(500)
	var gold0 := run.camp.gold
	var load_max0 := run.deck.load_max
	var bag_max0 := run.deck.backpack_max
	assert_true(run.buy_shaker_upgrade_from_bar())
	assert_eq(run.deck.load_max, load_max0 + 1)
	assert_true(run.buy_backpack_upgrade_from_bar())
	assert_eq(run.deck.backpack_max, bag_max0 + 2)
	assert_true(run.buy_extra_enemies_from_bar())
	assert_eq(run.camp.extra_enemy_tier, 1)
	assert_lt(run.camp.gold, gold0)

	# 开始营业 → 夜晚。
	assert_true(run.start_business())
	assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)
	assert_false(start_btn.visible)
	assert_false(run.camp_layout.is_fence_restricting(), "night fence does not restrict")


func test_night_defense_turret_demon_bottle_gold_and_next_day() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	await _day_to_prep(run)
	run.camp.add_warehouse_materials(1)
	assert_true(run.craft_empty_cup_from_bar())
	var bar := run.bar_zone_center()
	var tid := run.place_turret_at(bar + Vector2(130, -150))
	assert_ne(tid, "")
	run.deck.add_to_backpack("lemon", 1)
	assert_true(run.load_prop_into_turret_id(tid, "lemon", false))
	assert_true(run.start_business())
	assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)
	_clear_enemies(run)
	await _frames()

	# 夜晚装填炮塔自动射击。
	var tpos: Vector2 = run.camp.get_turret(tid)["pos"]
	var target := run.phase_spawner.spawn_wild_at(tpos + Vector2(90, 0))
	target.immobile = true
	var before := _bullet_count(run)
	var node := run.turret_system.get_turret_node(tid)
	for _i in 40:
		await get_tree().physics_frame
		if _bullet_count(run) > before:
			break
	assert_gt(_bullet_count(run), before, "loaded turret fires at night")
	assert_true(node.can_fire())

	# 夜晚打怪掉金币。
	var gold0 := run.camp.gold
	if is_instance_valid(target):
		target.receive_hit(99999.0)
	await _frames()
	assert_eq(run.camp.gold, gold0 + 1, "night kill grants gold")

	# 恶魔抱酒 → 吧台酒瓶减少。
	run._player.global_position = bar + Vector2(0, -220)
	var bottles0 := run.day_night.bar_bottles
	var demon := run.phase_spawner.spawn_demon_at(bar + Vector2(20, 0))
	demon.global_position = bar
	demon._try_steal()
	assert_true(demon.carrying_bottle)
	assert_eq(run.day_night.bar_bottles, bottles0 - 1)
	await _frames()
	assert_eq(run.camp_layout._bottles, bottles0 - 1, "bar visual follows bottle count")

	# 打死恶魔 → 掉酒瓶；走过酒瓶 → 回到吧台。
	var spawned0 := run.wine_bottles_spawned
	demon.receive_hit(99999.0)
	await _frames()
	assert_eq(run.wine_bottles_spawned, spawned0 + 1)
	var drops := run.wine_bottle_drops()
	assert_eq(drops.size(), 1)
	run._player.global_position = (drops[0] as Node2D).global_position
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _frames()
	assert_eq(run.day_night.bar_bottles, bottles0, "walking over bottle returns it")
	assert_eq(run.wine_bottle_drops().size(), 0)

	# 撑过夜晚 → 第 2 天白天。
	await _night_to_next_day(run)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY)
	assert_eq(run.day_night.day, 2)
	assert_true(run._hud_label.text.contains("第 2/7 天"))


func test_day7_night_victory_and_no_bottle_death_defeat() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	for d in range(1, DayNightCycle.MAX_DAYS + 1):
		assert_eq(run.day_night.day, d)
		assert_eq(run.day_night.phase, DayNightCycle.Phase.DAY)
		await _day_to_prep(run)
		assert_eq(run.day_night.phase, DayNightCycle.Phase.PREP)
		assert_true(run.start_business())
		assert_eq(run.day_night.phase, DayNightCycle.Phase.NIGHT)
		if d < DayNightCycle.MAX_DAYS:
			await _night_to_next_day(run)
	await _night_to_next_day(run)
	assert_eq(run.day_night.phase, DayNightCycle.Phase.VICTORY)
	assert_true(run._overlay.visible)
	assert_true(run._overlay.text.contains("胜利"))

	var run2 := _main_run()
	assert_not_null(run2)
	await _frames()
	await _day_to_prep(run2)
	assert_true(run2.start_business())
	# 恶魔把酒全抱走。
	while run2.day_night.bar_bottles > 0:
		assert_true(run2.day_night.take_bottle())
	assert_eq(run2.day_night.bar_bottles, 0)
	run2._player.receive_hit(99999.0)
	await _frames()
	assert_false(run2._player.is_alive())
	assert_eq(run2.day_night.phase, DayNightCycle.Phase.DEFEAT)
	assert_true(run2._overlay.visible)
	assert_true(run2._overlay.text.contains("失败"))


func test_sandbox_mode_unaffected_by_day_night() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	run.enter_sandbox()
	await _frames(3)
	assert_true(run.sandbox_mode)
	assert_false(run.phase_spawner.enabled)
	assert_false(run.camp_layout.visible)
	assert_false(run.turret_system.visible)
	assert_not_null(run.sandbox_dummy())
	var phase0 := run.day_night.phase
	var elapsed0 := run.day_night.phase_elapsed
	run.day_night.day_duration = 0.05
	for _i in 20:
		await get_tree().physics_frame
	assert_eq(run.day_night.phase, phase0, "sandbox does not tick day-night")
	assert_eq(run.day_night.phase_elapsed, elapsed0)
	run._player.global_position = run.bar_zone_center() + Vector2(0, -900)
	await get_tree().physics_frame
	assert_false(run.camp_layout.is_inside_fence(run._player.global_position), "no fence clamp in sandbox")
	for n in ["StartBusinessButton", "BarPanelButton", "TurretConfirmButton", "TurretCancelButton"]:
		var b := run.find_child(n, true, false) as Control
		assert_not_null(b)
		assert_false(b.visible, "%s hidden in sandbox" % n)
	assert_false(run._hud_label.text.contains("第 1/7 天"))
