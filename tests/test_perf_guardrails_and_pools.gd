extends GutTest

## 性能优化回归单测：
## 1) 画质分级软上限 (high=100 / standard=80 / smooth=60) + 超限合弹保 DPS (伤害零缩水 + 弹体至多 +15%)
## 2) dmg_tether_cut 每弹至多连 2 条 + 全屏上限 32 条
## 3) meta_contagion 传染深度上限 2 层
## 4) hook_pulse 最小触发间隔 0.12s + 冷却期折算倍率
## 5) host_all_projs > 32 目标上限 + 等比增伤保 DPS
## 6) PerspectiveStage3D MultiMeshInstance3D 池合并（MeshInstance3D < 80）
## 7) SettingsUI 懒加载（启动时不构建重面板，按需打开后正常渲染）

var _orig_quality: String = "standard"


func before_each() -> void:
	_orig_quality = GameSettings.get_quality()
	GameSettings.set_quality("standard")


func after_each() -> void:
	GameSettings.set_quality(_orig_quality)


func _make_engine_fixture() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 1001)
	var p := Player.new()
	p.global_position = Vector2.ZERO
	root.add_child(p)
	var bcont := Node2D.new()
	root.add_child(bcont)
	var econt := Node2D.new()
	root.add_child(econt)
	var eng := InfiniteFirepowerCombatEngine.new()
	root.add_child(eng)
	eng.setup(cat, rt, p, bcont, func() -> Array:
		var arr: Array = []
		for c in econt.get_children():
			if c is Enemy and (c as Enemy).is_alive():
				arr.append(c)
		return arr
	, 1001)
	eng.enabled = true
	return {
		"root": root,
		"cat": cat,
		"rt": rt,
		"player": p,
		"bcont": bcont,
		"econt": econt,
		"eng": eng,
	}


func _spawn_dummy_enemy(econt: Node2D, pos: Vector2, hp: float = 5000.0) -> Enemy:
	var e := Enemy.new()
	e.global_position = pos
	e.hp = hp
	e.max_hp = hp
	e.radius = 16.0
	econt.add_child(e)
	return e


func _total_entity_damage(eng: InfiniteFirepowerCombatEngine) -> float:
	var total := 0.0
	for ent in eng._entities:
		if bool(ent.get("alive", false)):
			total += float(ent.get("damage", 0.0)) * float(ent.get("damage_mult", 1.0))
	return total


func test_soft_bullet_caps_by_quality_and_dps_preserving_merge() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]

	GameSettings.set_quality("high")
	assert_eq(eng.get_soft_bullet_cap(), 72, "high quality soft bullet cap = 72")
	GameSettings.set_quality("standard")
	assert_eq(eng.get_soft_bullet_cap(), 56, "standard quality soft bullet cap = 56")
	GameSettings.set_quality("smooth")
	assert_eq(eng.get_soft_bullet_cap(), 40, "smooth quality soft bullet cap = 40")
	assert_eq(InfiniteFirepowerCombatEngine.MAX_SPAWNS_PER_FRAME, 12, "per-frame spawn cap = 12")
	assert_lte(eng.max_recursion_depth, 2, "recursion depth capped at 2")

	# Smooth quality cap = 40; spawn 55 bullets across frames and verify:
	# - active bullet count stays <= 40
	# - total DPS across active bullets equals 55 * base_damage (100% DPS preserved)
	# - visual size boost is capped at <= +15%
	var base_dmg := float(eng.catalog.get_item("car_linear").get("params", {}).get("base_damage", 18.0))
	var expected_total_dmg := 0.0
	for i in range(55):
		eng._spawns_this_cast = 0
		eng._spawns_this_frame = 0
		eng._spawn_carrier("car_linear", Vector2(float(i), 0.0), 0.0, 0, [], [], [])
		expected_total_dmg += base_dmg

	assert_lte(eng.active_projectile_count(), 40, "smooth quality must enforce soft cap <= 40")
	assert_eq(eng.merged_overflow_count, 15, "15 overflow bullets should be merged")
	assert_almost_eq(_total_entity_damage(eng), expected_total_dmg, 0.01, "100% of overflow bullet damage must be preserved")
	for ent in eng._entities:
		var boost := float(ent.get("merge_size_boost", 0.0))
		assert_lte(boost, 0.15 + 0.0001, "merged bullet size boost must stay <= +15%")
		var expected_r := float(ent["base_radius"]) * float(ent["scale"]) * (1.0 + boost)
		assert_almost_eq(float(ent["radius"]), expected_r, 0.01, "radius matches capped boost")


func test_dmg_tether_cut_max_2_per_bullet_and_32_global_cap() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]
	GameSettings.set_quality("high")

	# 1) Single bullet with dmg_tether_cut surrounded by 5 nearby bullets -> at most 2 tethers
	var center := eng._spawn_carrier("car_linear", Vector2.ZERO, 0.0, 0, [], [], [])
	center["pos"] = Vector2.ZERO
	center["components"].append({"id": "dmg_tether_cut", "power_mult": 1.0, "params": {"damage": 20.0}})
	(center["_comp_set"] as Dictionary)["dmg_tether_cut"] = true
	center["grind_timer"] = 0.0
	for k in range(5):
		eng._spawns_this_cast = 0
		eng._spawns_this_frame = 0
		var b := eng._spawn_carrier("car_linear", Vector2(40.0 + float(k) * 15.0, 0.0), 0.0, 0, [], [], [])
		b["pos"] = Vector2(40.0 + float(k) * 15.0, 0.0)
	eng._tethers_this_frame = 0
	eng._step_entity_components(center, 0.016, [])
	assert_eq(eng._tethers_this_frame, 2, "each bullet with dmg_tether_cut links to at most 2 nearest bullets")

	# 2) 30 bullets all with dmg_tether_cut -> global cap is strictly <= 32 per frame
	eng.clear_all()
	for i in range(30):
		eng._spawns_this_cast = 0
		eng._spawns_this_frame = 0
		var b := eng._spawn_carrier("car_linear", Vector2(float(i % 6) * 20.0, float(i / 6) * 20.0), 0.0, 0, [], [], [])
		b["pos"] = Vector2(float(i % 6) * 20.0, float(i / 6) * 20.0)
		b["components"].append({"id": "dmg_tether_cut", "power_mult": 1.0, "params": {"damage": 20.0}})
		(b["_comp_set"] as Dictionary)["dmg_tether_cut"] = true
		b["grind_timer"] = 0.0
	eng._tethers_this_frame = 0
	for ent in eng._entities:
		eng._step_entity_components(ent, 0.016, [])
	assert_eq(eng._tethers_this_frame, 32, "global tether count per frame must be capped at 32")


func test_meta_contagion_capped_at_depth_2() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]
	var econt: Node2D = fix["econt"]

	# Chain of 4 enemies within 100px of each other: e0 -> e1 (depth 1) -> e2 (depth 2) -X-> e3 (blocked!)
	var e0 := _spawn_dummy_enemy(econt, Vector2(0.0, 0.0))
	var e1 := _spawn_dummy_enemy(econt, Vector2(100.0, 0.0))
	var e2 := _spawn_dummy_enemy(econt, Vector2(200.0, 0.0))
	var e3 := _spawn_dummy_enemy(econt, Vector2(300.0, 0.0))
	var enemies := [e0, e1, e2, e3]
	eng._rebuild_enemy_grid(enemies)

	# Apply fire to e0 at depth 0
	var st0 := eng._get_enemy_state(e0)
	st0["elements"]["elem_fire"] = 3.0
	st0["contagion_depth"] = 0

	# Hop 1: e0 (depth 0) -> e1 (depth 1)
	eng._spread_contagion(e0, {}, [e0, e1])
	var st1 := eng._get_enemy_state(e1)
	assert_true(st1["elements"].has("elem_fire"), "hop 1 should spread to depth 1")
	assert_eq(int(st1["contagion_depth"]), 1)

	# Hop 2: e1 (depth 1) -> e2 (depth 2)
	eng._spread_contagion(e1, {}, [e1, e2])
	var st2 := eng._get_enemy_state(e2)
	assert_true(st2["elements"].has("elem_fire"), "hop 2 should spread to depth 2")
	assert_eq(int(st2["contagion_depth"]), 2)

	# Hop 3: e2 (depth 2) -> e3 MUST BE BLOCKED
	eng._spread_contagion(e2, {}, [e2, e3])
	var st3 := eng._get_enemy_state(e3)
	assert_false(st3["elements"].has("elem_fire"), "hop 3 beyond depth 2 must be blocked")


func test_hook_pulse_min_interval_and_folded_multiplier() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]
	var econt: Node2D = fix["econt"]
	var enemy := _spawn_dummy_enemy(econt, Vector2(40.0, 0.0), 10000.0)
	var enemies := [enemy]
	eng._rebuild_enemy_grid(enemies)

	var ent := eng._spawn_carrier("car_linear", Vector2.ZERO, 0.0, 0, [], [], enemies)
	ent["pos"] = Vector2(40.0, 0.0)
	ent["hooks"].append({
		"hook_id": "hook_pulse",
		"event": "on_pulse",
		"host_selector": "host_self_proj",
		"payload": ["dmg_shockwave"],
		"depth": 0,
	})

	# First pulse at t = 1.0s fires normally (mult = 1.0)
	eng._sim_time = 1.0
	var hp_before_1 := enemy.hp
	eng._fire_entity_hooks(ent, "on_pulse", null, null, enemies)
	var dmg_1 := hp_before_1 - enemy.hp
	assert_gt(dmg_1, 0.0, "first pulse should deal shockwave damage")

	# Two rapid pulses within 0.12s (t = 1.04s, 1.08s) must be suppressed and folded into pulse_accum_mult
	eng._sim_time = 1.04
	var hp_mid := enemy.hp
	eng._fire_entity_hooks(ent, "on_pulse", null, null, enemies)
	eng._sim_time = 1.08
	eng._fire_entity_hooks(ent, "on_pulse", null, null, enemies)
	assert_almost_eq(enemy.hp, hp_mid, 0.001, "pulses inside 0.12s cooldown must be suppressed")
	assert_eq(int(ent["pulse_suppressed_count"]), 2, "2 suppressed pulses tracked")
	assert_almost_eq(float(ent["pulse_accum_mult"]), 3.0, 0.001, "accumulated multiplier = 1 + 2 = 3.0")

	# Next pulse after 0.12s (t = 1.15s) applies 3x folded multiplier
	eng._sim_time = 1.15
	var hp_before_2 := enemy.hp
	eng._fire_entity_hooks(ent, "on_pulse", null, null, enemies)
	var dmg_2 := hp_before_2 - enemy.hp
	assert_almost_eq(dmg_2, dmg_1 * 3.0, 0.5, "next pulse must apply 3x folded multiplier preserving total DPS")
	assert_almost_eq(float(ent["pulse_accum_mult"]), 1.0, 0.001, "multiplier resets after firing")


func test_host_all_projs_caps_at_32_with_proportional_damage_multiplier() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]
	GameSettings.set_quality("high")

	# Spawn 48 active projectiles
	for i in range(48):
		eng._spawns_this_cast = 0
		eng._spawns_this_frame = 0
		eng._spawn_carrier("car_linear", Vector2(float(i) * 10.0, 0.0), 0.0, 0, [], [], [])
	assert_eq(eng.active_projectile_count(), 48)

	var targets := eng._resolve_hosts("host_all_projs", eng._entities[0], null, null, false, [])
	assert_eq(targets.size(), 48)

	# Broadcast life_larpa across all 48 projectiles via host_all_projs:
	# Must attach to only 32 targets, and each of those 32 gets damage_mult *= (48 / 32 = 1.5)
	eng._apply_cards_to_hosts(["life_larpa"], targets, eng._entities[0], [], 0, 1.0, "host_all_projs")
	var with_larpa := 0
	for i in range(48):
		var ent := eng._entities[i]
		if eng._entity_has_comp(ent, "life_larpa"):
			with_larpa += 1
			assert_almost_eq(float(ent["damage_mult"]), 1.5, 0.001, "broadcast targets get 48/32 = 1.5x damage_mult")
		else:
			assert_almost_eq(float(ent["damage_mult"]), 1.0, 0.001, "non-broadcast targets remain 1.0x")
	assert_eq(with_larpa, 32, "host_all_projs spawn/contagion broadcast capped at 32 targets")


func test_perspective_stage_3d_multimesh_pool_consolidation() -> void:
	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	await get_tree().process_frame

	# Trigger full FX pool initialization (~1,056 slots previously created 1,056 MeshInstance3D nodes)
	stage._ensure_shard_pool()

	var mesh_count := 0
	var multimesh_count := 0
	for n in stage._entity_root.get_children():
		if n is MeshInstance3D:
			mesh_count += 1
		elif n is MultiMeshInstance3D:
			multimesh_count += 1

	assert_lt(mesh_count, 80, "Entities3D MeshInstance3D count must be < 80 after MultiMesh consolidation (was 1,524)")
	assert_gte(multimesh_count, 10, "FX pools must be backed by MultiMeshInstance3D batches")
	assert_eq(stage._shard_pool.size(), EnemyMotionFx.SHARD_POOL_CAP, "slot pool capacities remain unchanged")
	assert_eq(stage._blood_pool.size(), EnemyMotionFx.BLOOD_POOL_CAP)
	assert_eq(stage._decal_pool.size(), EnemyMotionFx.DECAL_POOL_CAP)


func test_settings_ui_lazy_build_reduces_boot_nodes_and_opens_on_demand() -> void:
	var ui := SettingsUI.new()
	add_child_autofree(ui)
	await get_tree().process_frame

	assert_false(ui.is_panel_built(), "SettingsUI panel must NOT be eagerly built at boot")
	assert_false(ui.is_open())
	var boot_nodes := _count_subtree_nodes(ui)
	assert_lt(boot_nodes, 25, "SettingsUI boot node count should be lightweight (< 25 vs ~550+ previously)")

	# Opening on demand lazily builds the full panel
	ui.open_panel()
	assert_true(ui.is_panel_built(), "opening SettingsUI lazily builds panel contents")
	assert_true(ui.is_open())
	var opened_nodes := _count_subtree_nodes(ui)
	assert_gt(opened_nodes, 200, "full color customizer controls exist once opened")
	ui.close_panel()
	assert_false(ui.is_open())


func _count_subtree_nodes(root: Node) -> int:
	var total := 1
	for c in root.get_children():
		total += _count_subtree_nodes(c)
	return total


func test_fx_caps_by_quality_and_screen_space_culling() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]

	GameSettings.set_quality("high")
	assert_eq(eng.get_fx_cap(), 16, "high quality _fx_list cap = 16")
	GameSettings.set_quality("standard")
	assert_eq(eng.get_fx_cap(), 10, "standard quality _fx_list cap = 10")
	GameSettings.set_quality("smooth")
	assert_eq(eng.get_fx_cap(), 6, "smooth quality _fx_list cap = 6")

	for i in range(20):
		eng._add_fx("beam", Vector2(float(i) * 10.0, 100.0), Vector2(float(i) * 10.0 + 40.0, 140.0), 12.0, Color.WHITE, 0.5, 4.0)
	assert_lte(eng._fx_list.size(), 6, "smooth quality must enforce _fx_list cap <= 6")

	# Off-screen pure visual FX is culled by screen-space bounds
	var culled_before := eng.culled_fx_count
	var far_fx := eng._add_fx("ring", Vector2(99999.0, 99999.0), Vector2(99999.0, 99999.0), 32.0, Color.WHITE, 0.3, 3.0)
	assert_true(far_fx.is_empty(), "far off-screen visual FX should be culled")
	assert_eq(eng.culled_fx_count, culled_before + 1, "culled_fx_count increments for off-screen FX")


func test_bullet_node_pooling_reuses_nodes_without_churn() -> void:
	var fix := _make_engine_fixture()
	var eng: InfiniteFirepowerCombatEngine = fix["eng"]
	var bcont: Node2D = fix["bcont"]

	for _round in range(3):
		eng._spawns_this_cast = 0
		eng._spawns_this_frame = 0
		for i in range(8):
			eng._spawn_carrier("car_linear", Vector2(float(i) * 10.0, 0.0), 0.0, 0, [], [], [])
		eng.clear_all()
	assert_eq(bcont.get_child_count(), 8, "Bullet nodes should be pooled and reused across waves (no unbounded churn)")
	assert_eq(eng._bullet_node_pool.size(), 8, "all 8 recycled Bullet nodes sit in _bullet_node_pool")


func test_enemy_damage_popup_pooling_coalescing_and_culling() -> void:
	var root := Node2D.new()
	add_child_autofree(root)
	var e_on := _spawn_dummy_enemy(root, Vector2(120.0, 120.0), 5000.0)
	var e_off := _spawn_dummy_enemy(root, Vector2(99999.0, 99999.0), 5000.0)

	Enemy.popup_alloc_count = 0
	Enemy.popup_coalesced_count = 0
	Enemy.popup_culled_count = 0

	# Rapid hits on same visible enemy coalesce into 1 pooled Label
	for _i in range(6):
		e_on.receive_hit(10.0, true)
	assert_eq(Enemy.popup_alloc_count, 1, "same-enemy rapid hits allocate at most 1 pooled Label")
	assert_eq(Enemy.popup_coalesced_count, 5, "5 rapid follow-up hits coalesce into active popup")

	# Off-screen enemy damage popup is culled while damage still applies
	var hp_before := e_off.hp
	e_off.receive_hit(25.0, true)
	assert_almost_eq(e_off.hp, hp_before - 25.0, 0.01, "off-screen enemy still takes full damage")
	assert_eq(Enemy.popup_culled_count, 1, "off-screen enemy damage popup is culled")
