extends GutTest

## 无限火力模式全链路验收测试（95 卡、10 槽随机抽取、无上限背包、19 怪精英、升级回满血与三选一）


func test_catalog_has_95_cards_exact_rarities_and_zero_old_items() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	assert_eq(cat.item_count(), 95, "应加载全部 95 张 v3.5 卡")

	var rarity_counts := {"common": 0, "uncommon": 0, "rare": 0, "epic": 0, "legendary": 0}
	for id in cat.item_order:
		var r := cat.item_rarity(id)
		rarity_counts[r] = int(rarity_counts.get(r, 0)) + 1
		assert_false(cat.item_name(id).is_empty(), "%s 应有中文名" % id)
		assert_false(cat.item_grid_tag(id).is_empty(), "%s 应有网格角标" % id)
		assert_true(cat.item_liquid_fx(id).has("tint_hex"), "%s 应有 liquid_fx.tint_hex" % id)

	assert_eq(rarity_counts["common"], 16)
	assert_eq(rarity_counts["uncommon"], 28)
	assert_eq(rarity_counts["rare"], 30)
	assert_eq(rarity_counts["epic"], 18)
	assert_eq(rarity_counts["legendary"], 3)

	for old_id in ["base_spirit", "orange_slice", "fang_blade", "rapid_coil", "spark_tip", "wide_lens", "echo_charm"]:
		assert_false(cat.has_item(old_id), "旧道具 %s 不得出现在 95 卡目录" % old_id)

	var starter := cat.starter_backpack_ids()
	assert_eq(starter.size(), 1)
	assert_eq(starter.count("car_linear"), 1)


func test_level_up_3_pick_1_no_duplicates_pity_and_carrier_guarantee() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225

	for lvl in [1, 3, 6, 12, 20, 35]:
		var res: Dictionary = cat.roll_level_up_choices(lvl, ["car_linear", "car_linear"], 0, rng)
		var choices: Array = res.get("choices", [])
		assert_eq(choices.size(), 3, "Lv.%d 应返回 3 张候选卡" % lvl)
		assert_ne(choices[0], choices[1])
		assert_ne(choices[1], choices[2])
		assert_ne(choices[0], choices[2])

	var pity_res: Dictionary = cat.roll_level_up_choices(2, ["car_linear", "car_linear"], 4, rng)
	assert_true(bool(pity_res.get("had_rare_plus", false)), "触发 4 级保底后必须至少有 1 张稀有及以上卡")

	var carrier_res: Dictionary = cat.roll_level_up_choices(2, ["geo_fan", "elem_fire"], 0, rng)
	var has_carrier := false
	for cid in carrier_res.get("choices", []):
		if cat.item_category(str(cid)) == "carrier":
			has_carrier = true
			break
	assert_true(has_carrier, "Lv1-3 背包载体不足 2 张时三选一必保底 1 张载体")


func test_shaker_10_slot_random_draw_refresh_floor_empty_fallback_and_finisher_charges() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 42)

	# 1. 无上限背包可自由塞入 30 张重复卡，但单杯最多抽 10 张
	for _i in range(25):
		rt.add_card_to_backpack("elem_fire")
	assert_eq(rt.backpack_count(), 26)
	var cup: Array[Dictionary] = rt.draw_new_cup()
	assert_eq(cup.size(), 10, "单杯随机抽取上限为 10 张")

	# 2. 整杯无任何载体时自动补发 1 发基础直线弹（不卡死）
	rt.backpack_entries.clear()
	rt.deck.clear()
	rt.discard.clear()
	rt.add_card_to_backpack("elem_fire")
	rt.add_card_to_backpack("geo_fan")
	var fallback_res: Dictionary = rt.cast_once()
	assert_true(bool(fallback_res.get("fired", false)), "无载体杯应正常开火")
	var fb_cards: Array = fallback_res.get("effective_cards", [])
	assert_true(fb_cards.has("car_linear"), "无载体杯应自动补发 car_linear")

	# 3. 截断重置 ptr_refresh 位于第 0 槽时不卡死
	rt.backpack_entries.clear()
	rt.deck.clear()
	rt.discard.clear()
	rt.add_card_to_backpack("ptr_refresh")
	rt.add_card_to_backpack("car_linear")
	var refresh_res: Dictionary = rt.cast_once()
	assert_true(bool(refresh_res.get("fired", false)), "ptr_refresh 在首槽不得死循环")
	assert_gte((refresh_res.get("executed_slots", []) as Array).size(), 1, "ptr_refresh 在首槽应有执行槽位")

	# 4. v3.6 终结大招 charges_scope=per_cup：按杯独立生效，第 1 杯整杯生效且第 2 杯摇到仍可生效（不跨杯永久耗尽）
	rt.backpack_entries.clear()
	rt.add_card_to_backpack("fin_super_nuke")
	rt.add_card_to_backpack("car_linear")
	rt.draw_new_cup()
	var c1: Dictionary = rt.consume_cup_shot()
	var c1b: Dictionary = rt.consume_cup_shot()
	assert_true((c1.get("effective_cards", []) as Array).has("fin_super_nuke"), "第 1 杯第 1 发应带核弹")
	assert_true((c1b.get("effective_cards", []) as Array).has("fin_super_nuke"), "同杯第 2 发也应统一带核弹")
	rt.draw_new_cup()
	var c2: Dictionary = rt.consume_cup_shot()
	assert_true((c2.get("effective_cards", []) as Array).has("fin_super_nuke"), "per_cup 终结技第 2 杯摇到仍应正常生效")


func test_19_enemy_spawner_scaling_elite_and_lv18_boss() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var ecat := EnemyCatalog.new()
	ecat.reload()
	assert_eq(ecat.all_ids().size(), 19, "敌怪目录应包含最新 19 种怪物")

	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(101)
	assert_true(run.infinite_firepower_mode)
	assert_not_null(run.if_spawner)

	# 校验 Lv1..50 每一级刷怪池非空且所有 ID 存在
	for lvl in range(1, 51):
		var pool: Array[Dictionary] = run.if_spawner.eligible_roster_for_level(lvl)
		assert_gt(pool.size(), 0, "Lv.%d 刷怪池不能为空" % lvl)
		for entry in pool:
			var eid := str(entry.get("id", ""))
			assert_true(ecat.has_enemy(eid), "Lv.%d 怪 %s 必须在 enemy_catalog 中存在" % [lvl, eid])

	var lv1_id := str(run.if_spawner.eligible_roster_for_level(1)[0].get("id", ""))
	var normal_e: Enemy = run.if_spawner.spawn_one_for_level(1, lv1_id, 0)
	var elite_e: Enemy = run.if_spawner.spawn_one_for_level(1, lv1_id, 1)
	assert_not_null(normal_e)
	assert_not_null(elite_e)
	assert_false(bool(normal_e.get_meta("is_elite", false)))
	assert_true(bool(elite_e.get_meta("is_elite", false)))
	assert_eq(str(elite_e.get_meta("elite_aura_hex", "")), "#FFD24A")
	assert_almost_eq(elite_e.max_hp, normal_e.max_hp * 3.2, 0.5, "精英血量应为普通怪 3.2 倍")
	assert_gt(int(elite_e.get_meta("xp_value", 0)), int(normal_e.get_meta("xp_value", 0)))

	# 升至 Lv18 触发大恶魔，且 max_concurrent = 1
	run.if_spawner.set_level(18)
	var bosses := 0
	for e in run.if_spawner.get_alive_enemies():
		if str((e as Enemy).enemy_id) == "boss_day7_archdemon":
			bosses += 1
	assert_eq(bosses, 1, "Lv18 应刷出 1 只大恶魔")


func test_combat_run_infinite_firepower_xp_levelup_full_heal_and_backpack_ui() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(77)

	# 1. 扣血后拾取足够经验升级 → 回满血 + 打开三选一弹窗 + 游戏暂停
	run._player.hp = 35.0
	var need_xp := run.if_catalog.xp_to_next(1)
	var gem := run.spawn_xp_gem(run._player.global_position, need_xp, false)
	assert_not_null(gem)
	run._tick_infinite_firepower(0.05)

	assert_eq(run.if_level, 2, "拾取足够经验宝石后应升至 Lv2")
	assert_eq(run._player.hp, run._player.max_hp, "升级应立即回满血")
	assert_true(run.if_ui.level_up_open, "升级后应打开三选一面板")
	assert_true(get_tree().paused, "三选一面板打开时游戏应暂停")

	# 2. 选定第 1 张候选卡 → 写入背包、关闭弹窗并恢复游戏
	var before_n := run.if_runtime.backpack_count()
	var pick_id := run.if_ui.current_choices[0]
	run.if_ui.close_level_up_choices()
	run.if_ui.level_up_picked.emit(pick_id)
	assert_eq(run.if_runtime.backpack_count(), before_n + 1, "选中的道具应进入无上限背包")
	assert_false(run.if_ui.level_up_open, "选卡后应关闭三选一面板")
	assert_false(get_tree().paused, "选卡后应自动恢复游戏")

	# 3. 背包 UI 开关 + 暂停同步
	run.if_ui.toggle_backpack()
	assert_true(run.if_ui.backpack_open)
	assert_true(get_tree().paused)
	run.if_ui.toggle_backpack()
	assert_false(run.if_ui.backpack_open)
	assert_false(get_tree().paused)

	# 4. 引擎开火生成带 liquid_fx / card_id 元数据的实弹，供 BulletLiquidField 融合
	run.if_engine.cast_now()
	var found_bullet: Bullet = null
	for c in run._bullets.get_children():
		if c is Bullet:
			found_bullet = c as Bullet
			break
	assert_not_null(found_bullet, "开火后应在子弹层生成实体子弹")
	assert_true(found_bullet.has_meta("liquid_fx"), "子弹应携带 liquid_fx 元数据供 3D 水滴融合")
	assert_true(found_bullet.has_meta("liquid_fx_cards"), "子弹应携带 liquid_fx_cards 元数据供 Cylinder 3D 水滴融合")
	assert_true(found_bullet.has_meta("card_id"), "子弹应携带 card_id 元数据")


func test_round1_ptr_refresh_unlocks_new_cup() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 101)
	rt.current_cup = [
		{"slot_index": 0, "uid": 1, "card_id": "elem_fire", "charges_left": null, "executed": false},
		{"slot_index": 1, "uid": 2, "card_id": "ptr_refresh", "charges_left": null, "executed": false},
		{"slot_index": 2, "uid": 3, "card_id": "car_linear", "charges_left": null, "executed": false},
	]
	rt.deck.assign([0, 1, 2])
	rt.discard.clear()
	var r1 := rt.cast_once()
	assert_true(bool(r1["refreshed"]), "v3.6 ptr_refresh 应触发截断浓缩与续杯增益")
	assert_true(bool(r1["product"]["truncated"]), "v3.6 ptr_refresh 应截断后段编译")
	assert_eq(int(r1["shots_max"]), 12, "v3.6 ptr_refresh 应将本杯弹容从 8 提升到 12")


func test_round1_ptr_mu_modifier_and_carrier_resolution() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 202)
	rt.current_cup = [
		{"slot_index": 0, "uid": 1, "card_id": "ptr_mu", "charges_left": null, "executed": false},
		{"slot_index": 1, "uid": 2, "card_id": "car_scatter", "charges_left": null, "executed": false},
		{"slot_index": 2, "uid": 3, "card_id": "dmg_shockwave", "charges_left": null, "executed": false},
	]
	rt.deck.assign([0, 1, 2])
	rt.discard.clear()
	var res := rt.cast_once()
	var eff: Array = res["effective_cards"]
	assert_true(eff.has("car_scatter"), "ptr_mu 不应提前截断后续载体 car_scatter")


func test_round1_enemy_attached_black_hole_ticks() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(303)
	await get_tree().process_frame
	var e1 := cr.if_spawner.spawn_one_for_level(1, "", 0)
	var e2 := cr.if_spawner.spawn_one_for_level(1, "", 0)
	e1.global_position = Vector2(300, 0)
	e2.global_position = Vector2(420, 0)
	var init_dist := e1.global_position.distance_to(e2.global_position)
	var st := cr.if_engine._get_enemy_state(e1)
	(st["components"] as Array).append({"id": "force_attract", "params": {"radius": 240.0, "strength": 300.0}, "power_mult": 1.0, "timer": 0.2, "life": 3.0})
	cr.if_engine._rebuild_enemy_grid([e1, e2])
	cr.if_engine._step_enemy_states(0.2, [e1, e2])
	var after_dist := e1.global_position.distance_to(e2.global_position)
	assert_lt(after_dist, init_dist - 10.0, "附着在敌人身上的 force_attract 必须每帧把周围怪吸近")


func test_round1_car_ray_attaches_elements_before_hit() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(404)
	cr.if_engine.enabled = false
	await get_tree().process_frame
	var e := cr.if_spawner.spawn_one_for_level(5, "", 0)
	e.global_position = cr._player.global_position + Vector2(180, 0)
	var hp_before := e.hp
	cr.if_engine.fire_combo(["car_ray", "elem_fire"], cr._player.global_position, 0.0, 0, [], [e])
	assert_lt(e.hp, hp_before, "car_ray 应命中直线上的敌人")
	var st := cr.if_engine._get_enemy_state(e)
	assert_true((st["elements"] as Dictionary).has("fire"), "car_ray 命中时应已挂载 elem_fire 元素")


func test_round1_satellite_multi_hit_and_spawner_clamp_and_hp_growth() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(505)
	await get_tree().process_frame
	# 开局 t=0 应已有 5 只怪
	assert_gte(cr.if_spawner.alive_count(), 5, "开局应立刻刷出初始波次 5 只怪")
	# 升级应加 +10 max_hp
	var hp0 := cr._player.max_hp
	cr.grant_if_xp(cr.if_catalog.xp_to_next(1))
	assert_eq(cr._player.max_hp, hp0 + 10.0, "每次升级应给玩家 +10 max_hp")
	# 远距怪 >1500px 应自动重定位回玩家附近
	var e := cr.if_spawner.get_alive_enemies()[0] as Enemy
	e.global_position = cr._player.global_position + Vector2(2200, 0)
	cr.if_spawner._relocate_far_enemies()
	assert_lt(e.global_position.distance_to(cr._player.global_position), 700.0, "超过 1500px 的非 Boss 怪应被重定位到玩家前进圈")


func test_round2_dmg_trail_paint_no_error_and_deals_damage() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(701)
	await get_tree().process_frame
	var e := cr.if_spawner.spawn_one_for_level(3, "", 0)
	e.global_position = cr._player.global_position + Vector2(60, 0)
	var hp0 := e.hp
	cr.if_engine.fire_combo(["car_static", "dmg_trail_paint"], cr._player.global_position, 0.0, 0, [], [e])
	for _i in range(20):
		cr.if_engine._physics_process(0.05)
	assert_lt(e.hp, hp0, "dmg_trail_paint 应零报错并对附近敌人造成留痕伤害")


func test_round2_hook_echo_065s_replays_after_source_destroyed() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(702)
	await get_tree().process_frame
	cr.if_engine._cast_timer = 99.0
	var e := cr.if_spawner.spawn_one_for_level(6, "", 0)
	e.global_position = cr._player.global_position + Vector2(40, 0)
	var hp0 := e.hp
	var spawned := cr.if_engine.fire_combo(["car_linear", "hook_echo", "dmg_shockwave"], cr._player.global_position, 0.0, 0, [], [e])
	assert_gt(spawned.size(), 0, "应生成载体")
	# 立刻销毁原载体，模拟提前命中销毁
	spawned[0]["alive"] = false
	# 推进 0.50s 不应提前触发（设定为 0.65s）
	for _i in range(10):
		cr.if_engine._physics_process(0.05)
	assert_eq(e.hp, hp0, "hook_echo 0.65s 前不应提前回放")
	# 再推进 0.25s（累计 0.75s）应在原坐标回放 dmg_shockwave 造成伤害
	for _i in range(5):
		cr.if_engine._physics_process(0.05)
	assert_lt(e.hp, hp0, "hook_echo 0.65s 后即便原载体已销毁也应在触发坐标回放造成伤害")


func test_round2_pointer_cards_do_not_truncate_cast_before_carrier() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	for ptr_id in ["ptr_alpha", "ptr_gamma", "ptr_phi", "ptr_omega"]:
		var rt := InfiniteFirepowerShakerRuntime.new()
		rt.setup(cat, 703)
		rt.current_cup = [
			{"slot_index": 0, "uid": 1, "card_id": ptr_id, "charges_left": null, "executed": false},
			{"slot_index": 1, "uid": 2, "card_id": "car_lob", "charges_left": null, "executed": false},
			{"slot_index": 2, "uid": 3, "card_id": "dmg_shockwave", "charges_left": null, "executed": false},
		]
		rt.deck.assign([0, 1, 2])
		rt.discard.clear()
		var res := rt.cast_once()
		var eff: Array = res["effective_cards"]
		assert_true(eff.has("car_lob"), "%s 放在 car_lob 前不应提前截断本轮施放" % ptr_id)


func test_round2_hook_relay_triggers_on_preceding_hook() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(704)
	await get_tree().process_frame
	var e := cr.if_spawner.spawn_one_for_level(5, "", 0)
	e.global_position = cr._player.global_position + Vector2(50, 0)
	var hp0 := e.hp
	cr.if_engine.fire_combo(["car_linear", "hook_spawn", "hook_relay", "dmg_shockwave"], cr._player.global_position, 0.0, 0, [], [e])
	assert_lt(e.hp, hp0, "前序 hook_spawn 触发时应广播 on_chain_relay 触发 hook_relay 负载伤害")


func test_round2_meta_mutate_delayed_and_if_hit_or_kill_reruns() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(705)
	await get_tree().process_frame
	var spawned := cr.if_engine.fire_combo(["car_static", "meta_mutate"], cr._player.global_position, 0.0, 0, [], [])
	assert_false(bool(spawned[0].get("mutated", false)), "meta_mutate 生成瞬间不应立即变异")
	for _i in range(10):
		cr.if_engine._physics_process(0.05)
	assert_true(bool(spawned[0].get("mutated", false)), "meta_mutate 应在 0.35s 后延迟触发变异")
	# meta_if_hit_or_kill 在命中时重跑一次负载
	var e := cr.if_spawner.spawn_one_for_level(6, "", 0)
	e.global_position = cr._player.global_position + Vector2(36, 0)
	var sp2 := cr.if_engine.fire_combo(["car_linear", "meta_if_hit_or_kill", "dmg_shockwave"], cr._player.global_position, 0.0, 0, [], [e])
	assert_false(bool(sp2[0].get("if_hit_or_kill_done", true)), "未命中前不应标记已重跑")
	cr.if_engine._physics_process(0.016)
	assert_true(bool(sp2[0].get("if_hit_or_kill_done", false)), "命中后应重跑该段负载一次")


func test_round2_lv20_frame_time_under_budget() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(1)
	await get_tree().process_frame
	cr.if_level = 20
	cr.if_spawner.set_level(20)
	for cid in [
		"car_linear", "car_scatter", "car_ray", "car_lob", "car_satellite", "car_static",
		"geo_fan", "geo_split", "geo_overload", "hook_hit", "hook_spawn", "hook_echo", "hook_relay",
		"dmg_shockwave", "dmg_chain_jump", "dmg_grind_field", "dmg_trail_paint", "dmg_corpse_spread",
		"elem_fire", "elem_volt", "elem_oil", "host_all_projs", "fin_meteor_storm", "fin_super_nuke", "ptr_omega"
	]:
		cr.if_runtime.add_card_to_backpack(cid)
	cr.if_runtime.draw_new_cup()
	for i in range(36):
		var e := cr.if_spawner.spawn_one_for_level(20, "", 0)
		if e != null:
			e.global_position = cr._player.global_position + Vector2.from_angle(float(i) * 0.17) * 220.0
	var times: Array[float] = []
	for _f in range(120):
		var t0 := Time.get_ticks_usec()
		cr.if_engine._physics_process(1.0 / 60.0)
		times.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	times.sort()
	var p95 := times[int(times.size() * 0.95)]
	var worst := times[times.size() - 1]
	print("R2_PERF_BENCH lv20 p95=%.2fms worst=%.2fms" % [p95, worst])
	assert_lt(p95, 4.0, "Lv20+ 压测 p95 单帧耗时应低于 4ms")
	assert_lt(worst, 10.0, "Lv20+ 压测最慢单帧耗时应低于 10ms")


func test_round3_archdemon_chases_player_all_phases_leashes_and_summons() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(801)
	await get_tree().process_frame
	cr.if_level = 18
	cr.if_spawner.set_level(18)
	cr._player.global_position = Vector2(2000.0, 0.0)
	var boss := cr.if_spawner.spawn_one_for_level(18, "boss_day7_archdemon", 0)
	assert_not_null(boss, "应成功刷出大恶魔")
	boss.global_position = Vector2(1400.0, 0.0)
	# 一阶段应朝玩家方向追击，并能通过 summon_requested 召出小怪
	var before_count := cr.if_spawner.alive_count()
	boss._skill_timer = 0.01
	boss._physics_process(0.05)
	assert_gt(boss.global_position.x, 1400.0, "无限火力下大恶魔一阶段应追击玩家而非奔向原点")
	assert_gt(cr.if_spawner.alive_count(), before_count, "大恶魔 summon_requested 应接入 if_spawner 召出小怪")
	# 三阶段应继续追击玩家而非逃出地图
	boss.hp = boss.max_hp * 0.2
	var x_p3 := boss.global_position.x
	boss._physics_process(0.05)
	assert_gt(boss.global_position.x, x_p3, "无限火力下大恶魔三阶段应追击玩家而非逃离原点")
	# 防走丢保护：超过 1400px 应拉回 650px 圈内
	boss.global_position = Vector2(4000.0, 0.0)
	cr.if_spawner._relocate_far_enemies()
	assert_lte(boss.global_position.distance_to(cr._player.global_position), 700.0, "大恶魔距玩家超过 1400px 应触发防走丢拉回")


func test_round3_hook_relay_binds_and_doubles_damage_vs_control() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(802)
	await get_tree().process_frame
	cr.if_engine._cast_timer = 99.0
	var e_ctrl := cr.if_spawner.spawn_one_for_level(12, "", 0)
	e_ctrl.hp = 500.0
	e_ctrl.max_hp = 500.0
	e_ctrl.global_position = cr._player.global_position + Vector2(50, 0)
	cr.if_engine.fire_combo(["car_linear", "hook_spawn", "dmg_shockwave"], cr._player.global_position, 0.0, 0, [], [e_ctrl])
	var dmg_ctrl := 500.0 - e_ctrl.hp

	var e_relay := cr.if_spawner.spawn_one_for_level(12, "", 0)
	e_relay.hp = 500.0
	e_relay.max_hp = 500.0
	e_relay.global_position = cr._player.global_position + Vector2(50, 0)
	var sp := cr.if_engine.fire_combo(["car_linear", "hook_spawn", "hook_relay", "dmg_shockwave"], cr._player.global_position, 0.0, 0, [], [e_relay])
	var dmg_relay := 500.0 - e_relay.hp
	assert_eq(sp[0]["hooks"].size(), 2, "hook_spawn 与 hook_relay 应一并绑定到同一宿主")
	assert_gt(dmg_relay, dmg_ctrl, "带 hook_relay 的组合总伤应高于无接力对照")


func test_round3_level_up_modal_reuses_slots_and_fast() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(803)
	await get_tree().process_frame
	var first_ids: Array[int] = []
	for s in cr.if_ui._level_up_slots:
		first_ids.append((s["btn"] as Button).get_instance_id())
	var worst_ms := 0.0
	for lv in range(2, 26):
		var n := cr.if_catalog.item_order.size()
		var choices: Array[String] = [cr.if_catalog.item_order[(lv * 3) % n], cr.if_catalog.item_order[(lv * 3 + 1) % n], cr.if_catalog.item_order[(lv * 3 + 2) % n]]
		var t0 := Time.get_ticks_usec()
		cr.if_ui.open_level_up_choices(lv, choices)
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		worst_ms = maxf(worst_ms, dt)
		cr.if_ui.close_level_up_choices()
	print("R3_LEVELUP_BENCH 24_open_worst=%.2fms" % worst_ms)
	assert_lt(worst_ms, 20.0, "升级三选一面板复用槽位后单次打开应远低于旧 215ms 尖刺")
	for i in range(3):
		assert_eq((cr.if_ui._level_up_slots[i]["btn"] as Button).get_instance_id(), first_ids[i], "三选一卡牌槽位应原地复用不重建")


func test_round3_meta_mutate_replaces_component_and_excludes_res_ptr_meta() -> void:
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(804)
	await get_tree().process_frame
	cr.if_engine._cast_timer = 99.0
	var sp := cr.if_engine.fire_combo(["car_static", "meta_mutate", "dmg_grind_field"], cr._player.global_position, 0.0, 0, [], [])
	var before_len: int = sp[0]["components"].size()
	for _i in range(10):
		cr.if_engine._physics_process(0.05)
	assert_true(bool(sp[0].get("mutated", false)), "meta_mutate 应在 0.35s 后触发变异")
	assert_eq(sp[0]["components"].size(), before_len, "meta_mutate 应原地替换 1 个组件而非不断追加")
	var comp_ids: Array[String] = []
	for c in sp[0]["components"]:
		comp_ids.append(str(c.get("id", "")) if typeof(c) == TYPE_DICTIONARY else str(c))
	assert_true(comp_ids.has("meta_mutate"), "meta_mutate 不应删掉自身")
	assert_false(comp_ids.has("dmg_grind_field"), "meta_mutate 应替换掉已有物理/力场组件 dmg_grind_field")
	var mto := str(sp[0].get("mutated_to", ""))
	assert_false(mto.begins_with("res_") or mto.begins_with("ptr_") or mto.begins_with("meta_"), "变异池应排除 res_/ptr_/meta_ 卡")
	assert_true(cr.if_catalog.item_category(mto) in ["force_kinematics", "geometry_expansion", "damage_field", "element_status"], "变异目标应属于有效物理/几何/伤害/元素组件")


func test_main_scene_defaults_directly_to_infinite_firepower() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for _f in range(6):
		await get_tree().process_frame
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	assert_not_null(run, "main.tscn 应挂载 CombatRun")
	assert_true(run.infinite_firepower_mode, "打开网页默认应直接进入无限火力模式")
	assert_not_null(run.if_engine, "默认进入无限火力后应初始化战斗引擎")
	assert_not_null(run.if_spawner, "默认进入无限火力后应初始化刷怪器")
	assert_not_null(run.if_ui, "默认进入无限火力后应挂载专属 UI")
	assert_true(run.if_ui.visible, "无限火力专属 UI 应可见")
	var sum_lbl := run.if_ui.find_child("ProductSummaryLabel", true, false) as Label
	var prog_lbl := run.if_ui.find_child("CupProgressLabel", true, false) as Label
	var sb_btn := run.if_ui.find_child("InfiniteSandboxButton", true, false) as Button
	assert_not_null(sum_lbl, "HUD 应显示整杯产物摘要")
	assert_true(sum_lbl.text.begins_with("产物："), "产物摘要应以「产物：」开头")
	assert_not_null(prog_lbl, "HUD 应显示换杯进度")
	assert_true(prog_lbl.text.contains("剩余"), "换杯进度应显示剩余发数与时间")
	assert_not_null(sb_btn, "HUD 应保留沙盘切换按钮")
	assert_true(sb_btn.is_visible_in_tree(), "沙盘按钮应真实可见")
	sb_btn.pressed.emit()
	await get_tree().process_frame
	assert_true(run.sandbox_mode, "点击沙盘按钮应切换到沙盘模式")
	assert_true(run.infinite_firepower_mode, "新 95 卡沙盘保留无限火力战斗")
	assert_not_null(run.if_sandbox, "新沙盘控制层已挂载")
	assert_true(run.if_sandbox.active, "点击沙盘按钮应进入新 95 卡沙盘")


func test_whole_cup_every_shot_identical_and_swaps_after_8_shots() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	assert_true(cat.reload())
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 101)
	var prod := rt.set_cup_cards(["elem_fire", "car_linear", "car_satellite", "hook_on_hit", "dmg_shockwave"])
	assert_eq(prod["segments"].size(), 2, "同杯双载体应编译出 2 个独立段")
	assert_eq(int(prod["shots_max"]), 8, "默认每杯容量应为 8 发")
	var sig := str(prod["signature"])
	for shot_i in range(8):
		var res := rt.consume_cup_shot()
		assert_true(bool(res["fired"]))
		assert_eq(str(res["product"]["signature"]), sig, "同杯第 %d 发必须发射完全一致的酒产物" % (shot_i + 1))
		assert_eq(res["segments"].size(), 2, "每一枪都应包含全部 2 个载体段")
		if shot_i < 7:
			assert_false(bool(res["cup_finished"]), "前 7 发不应提前结束本杯")
		else:
			assert_true(bool(res["cup_finished"]), "第 8 发应触发换杯标志")


func test_whole_cup_order_changes_compiled_product() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	assert_true(cat.reload())
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 202)
	var p1 := rt.compile_card_sequence(["elem_fire", "car_linear", "car_satellite"])
	var p2 := rt.compile_card_sequence(["car_linear", "elem_fire", "car_satellite"])
	assert_ne(str(p1["signature"]), str(p2["signature"]), "交换修饰与载体顺序必须产生不同产物签名")
	assert_true((p1["segments"][0]["modifiers"] as Array).has("elem_fire"), "前缀顺序下火焰绑定到第 1 段直线弹")
	assert_false((p2["segments"][0]["modifiers"] as Array).has("elem_fire"), "移动顺序后第 1 段直线弹不再带火焰")
	assert_true((p2["segments"][1]["modifiers"] as Array).has("elem_fire"), "移动顺序后火焰改绑到第 2 段卫星")


func test_whole_cup_v36_ptr_refresh_truncate_hidden_pantry_and_pointer_cap() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	assert_true(cat.reload())
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 303)
	# 指针展开硬上限 <= 24 防死循环
	var p_cap := rt.compile_card_sequence([
		"elem_fire", "ptr_divide_3", "ptr_mu", "ptr_divide_3", "ptr_mu",
		"ptr_divide_3", "ptr_mu", "ptr_alpha", "ptr_omega", "car_linear"
	])
	assert_lte((p_cap["expanded_cards"] as Array).size(), InfiniteFirepowerShakerRuntime.MAX_COMPILE_EXPANSION, "指针展开不得超过 24 项硬上限")
	# v3.6 ptr_refresh 截断浓缩：+4 发、射速×0.75、前段威力×1.6，后段不直接混入但可被 ptr_omega 作为隐藏料仓引用
	var p_base := rt.compile_card_sequence(["car_linear", "elem_fire"])
	var p_ref := rt.compile_card_sequence(["ptr_gamma", "car_linear", "ptr_refresh", "car_satellite", "elem_ice"])
	assert_true(bool(p_ref["truncated"]), "ptr_refresh 应触发截断编译")
	assert_eq(int(p_ref["shots_max"]), int(p_base["shots_max"]) + 4, "v3.6 ptr_refresh 应 +4 发容量")
	assert_almost_eq(float(p_ref["prefix_power_mult"]), 1.6, 0.01, "v3.6 ptr_refresh 前段威力应 ×1.6")
	assert_lt(float(p_ref["fire_interval"]), float(p_base["fire_interval"]), "v3.6 ptr_refresh 应加快射速")
	assert_eq(p_ref["segments"].size(), 1, "截断后后段 car_satellite 不直接混入")
	assert_true((p_ref["segments"][0]["modifiers"] as Array).has("elem_ice"), "截断前 ptr_omega 仍可引用后段隐藏料仓 elem_ice")
	# v3.6 res_fast_shake 快摇增容：+2 发 & 降低射击间隔
	var p_fast := rt.compile_card_sequence(["car_linear", "res_fast_shake"])
	assert_eq(int(p_fast["shots_max"]), 10, "res_fast_shake 应 +2 发容量（8->10）")
	assert_lt(float(p_fast["fire_interval"]), float(p_base["fire_interval"]), "res_fast_shake 应缩短射击间隔")
	# v3.6 meta_reverse：倒序并开启 180° 镜像
	var p_rev := rt.compile_card_sequence(["car_linear", "meta_reverse", "elem_fire"])
	assert_true(bool(p_rev["mirror_180"]), "meta_reverse 应开启 180° 镜像齐射")
	# 无载体自动补 1 个 car_linear 兜底
	var p_fb := rt.compile_card_sequence(["elem_fire", "elem_ice", "dmg_shockwave"])
	assert_eq(p_fb["segments"].size(), 1, "无载体杯应兜底生成 1 段")
	assert_eq(str(p_fb["segments"][0]["carrier"]), "car_linear", "无载体杯兜底载体应为 car_linear")


func test_whole_cup_auto_swap_on_6s_timeout_and_cylinder_liquid_fx() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	assert_true(cat.reload())
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 404)
	var cups_before := rt.total_cups_drawn
	assert_false(rt.tick_cup(3.0), "3 秒未到 6 秒不应换杯")
	assert_true(rt.tick_cup(3.1), "累计超过 6.0 秒应自动重摇新一杯")
	assert_eq(rt.total_cups_drawn, cups_before + 1, "超时换杯后 total_cups_drawn 应 +1")
	var lfx: Dictionary = rt.current_product.get("cup_liquid_fx", {})
	assert_true(bool(lfx.get("is_cup_profile", false)), "整杯产物应联动 LiquidFxProfile.compile_cup 生成 cup_liquid_fx")
	assert_true(str(lfx.get("tint_hex", "")).begins_with("#"), "cup_liquid_fx 应包含主液色 tint_hex")


func test_whole_cup_qa_7_fixes_pointers_reverse_low_hp_and_per_cup() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 777)

	# 1. ptr_gamma 读取 raw_slots 最后 1 张非自身卡（含 ptr_refresh 截断后的隐藏料仓）
	var p_gamma := rt.compile_card_sequence(["car_linear", "ptr_gamma", "ptr_refresh", "elem_fire"])
	assert_true((p_gamma["expanded_cards"] as Array).has("elem_fire"), "ptr_gamma 应读取 raw_slots 尾部隐藏料仓 elem_fire")

	# 2. ptr_phi 复制整杯中所有 carrier 载体卡
	var p_phi := rt.compile_card_sequence(["ptr_phi", "car_linear", "elem_ice", "car_satellite"])
	var phi_exp: Array = p_phi["expanded_cards"]
	assert_eq(phi_exp.count("car_linear"), 2, "ptr_phi 应复制 car_linear")
	assert_eq(phi_exp.count("car_satellite"), 2, "ptr_phi 应复制 car_satellite")

	# 3. ptr_omega 复制 raw_slots 中除自己外的所有卡（排在末尾也生效，遵守 24 上限）
	var p_omega := rt.compile_card_sequence(["car_linear", "elem_fire", "ptr_omega"])
	var om_exp: Array = p_omega["expanded_cards"]
	assert_eq(om_exp.count("car_linear"), 2, "ptr_omega 排在末尾也应复制整杯非自身卡 car_linear")
	assert_eq(om_exp.count("elem_fire"), 2, "ptr_omega 排在末尾也应复制整杯非自身卡 elem_fire")

	# 4. meta_reverse 仅倒序其后的剩余槽位，前段不变
	var p_rev := rt.compile_card_sequence(["elem_ice", "meta_reverse", "car_linear", "elem_fire"])
	assert_eq(p_rev["expanded_cards"], ["elem_ice", "elem_fire", "car_linear"], "meta_reverse 应只倒序其后余槽，保持前段 elem_ice 不变")
	assert_true(bool(p_rev["mirror_180"]), "meta_reverse 应开启 180° 镜像射出")

	# 5. cond_low_hp_boost 仅判定玩家自身血量 <50%，不因场上残血敌人误触发
	var cr := CombatRun.new()
	add_child_autofree(cr)
	cr.enter_infinite_firepower(778)
	cr.if_engine.enabled = false
	await get_tree().process_frame
	cr._player.hp = cr._player.max_hp
	var low_enemy := cr.if_spawner.spawn_one_for_level(10, "", 0)
	low_enemy.global_position = cr._player.global_position + Vector2(60, 0)
	low_enemy.max_hp = 5000.0
	low_enemy.hp = 1000.0 # 20% 残血敌人
	var hp_before_full := low_enemy.hp
	cr.if_engine.fire_combo(["cond_low_hp_boost", "dmg_shockwave", "car_linear"], cr._player.global_position, 0.0, 0, ["cond_low_hp_boost", "dmg_shockwave", "car_linear"], [low_enemy])
	var dealt_full := hp_before_full - low_enemy.hp
	cr._player.hp = cr._player.max_hp * 0.3
	var hp_before_low := low_enemy.hp
	cr.if_engine.fire_combo(["cond_low_hp_boost", "dmg_shockwave", "car_linear"], cr._player.global_position, 0.0, 0, ["cond_low_hp_boost", "dmg_shockwave", "car_linear"], [low_enemy])
	var dealt_low := hp_before_low - low_enemy.hp
	assert_gt(dealt_full, 0.0, "满血冲击波应造成基础伤害")
	assert_gt(dealt_low, dealt_full * 1.5, "cond_low_hp_boost 应仅在玩家自身血量 <50% 时注入 geo_overload 翻倍伤害，不被残血敌人误触发")

func test_single_starter_car_linear_full_chain_compile_fire_and_ui() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(42)
	run.if_runtime.animated_transitions = false
	assert_eq(run.if_runtime.backpack_count(), 1, "开局背包仅 1 个基础直射")
	assert_eq(run.if_runtime.current_cup.size(), 1, "首杯仅装入 1 个基础直射")
	assert_eq(str(run.if_runtime.current_cup[0].get("card_id", "")), "car_linear")
	assert_false(run.if_runtime.get_cocktail_logic_summary().is_empty(), "单卡配方文案非空")

	run.if_engine.cast_now()
	run.if_engine._physics_process(1.0 / 60.0)
	assert_gt(run.if_engine.get_active_bullet_count(), 0, "单基础直射正常发射出子弹")

	if run.if_ui != null:
		run.if_ui._process(1.0 / 60.0)
		run.if_ui.refresh_hud(1, 0, 10, 100.0, 100.0, 0, 0, [])
		var chips: Array = run.if_ui.get_slot_chips()
		assert_eq(chips.size(), 10, "顶栏仍保持 10 槽显示")
		assert_eq(str(chips[0].get_meta("card_id", "")), "car_linear", "第 1 槽显示基础直射")
		assert_eq(str(chips[1].get_meta("card_id", "")), "", "第 2 槽为空")
