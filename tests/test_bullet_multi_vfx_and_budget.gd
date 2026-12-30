extends GutTest

## 验证 15 位正交多效果标记 + 调酒配色数组 + 重叠冲击波 0.06s 去重合并 + 全局 VFX LOD 预算。


func test_15_bit_constants_match_orthogonal_contract() -> void:
	assert_eq(LiquidFxProfile.FX_FIRE, 1 << 0)
	assert_eq(LiquidFxProfile.FX_POISON, 1 << 1)
	assert_eq(LiquidFxProfile.FX_OIL, 1 << 2)
	assert_eq(LiquidFxProfile.FX_HEAVY, 1 << 3)
	assert_eq(LiquidFxProfile.FX_ICE, 1 << 4)
	assert_eq(LiquidFxProfile.FX_LIGHTNING, 1 << 5)
	assert_eq(LiquidFxProfile.FX_CHARM, 1 << 6)
	assert_eq(LiquidFxProfile.FX_FRAGILE, 1 << 7)
	assert_eq(LiquidFxProfile.FX_ATTRACT, 1 << 8)
	assert_eq(LiquidFxProfile.FX_REPEL, 1 << 9)
	assert_eq(LiquidFxProfile.FX_VORTEX, 1 << 10)
	assert_eq(LiquidFxProfile.FX_PIERCE, 1 << 11)
	assert_eq(LiquidFxProfile.FX_HOMING, 1 << 12)
	assert_eq(LiquidFxProfile.FX_PRESSURE, 1 << 13)
	assert_eq(LiquidFxProfile.FX_BOMB, 1 << 14)


func test_multi_effect_bullet_combines_all_four_channels_and_colors() -> void:
	var plain := LiquidFxProfile.resolve_multi_vfx(["car_linear"])
	assert_eq(int(plain["fx_flags"]), 0, "plain bullet has no special fx flags")
	assert_eq((plain["fx_colors"] as Array).size(), 0, "plain bullet leaves fx_colors empty for ThemePalette fallback")

	var combo := LiquidFxProfile.resolve_multi_vfx([
		"car_linear", "elem_fire", "elem_volt", "force_attract", "kin_pierce", "dmg_delayed_detonate"
	])
	var expected_flags := (
		LiquidFxProfile.FX_FIRE
		| LiquidFxProfile.FX_LIGHTNING
		| LiquidFxProfile.FX_ATTRACT
		| LiquidFxProfile.FX_PIERCE
		| LiquidFxProfile.FX_BOMB
	)
	assert_eq(int(combo["fx_flags"]), expected_flags, "all 4 orthogonal channels coexist")
	var cols: Array = combo["fx_colors"]
	assert_gte(cols.size(), 3, "retains multiple vivid effect colors")
	assert_lte(cols.size(), 4, "capped at 4 colors")


func test_engine_attaches_fx_flags_colors_and_updates_bomb_urgency() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(42)
	run.if_runtime.animated_transitions = false
	var cards: Array[String] = ["car_linear", "elem_fire", "elem_ice", "force_vortex", "dmg_delayed_detonate"]
	run.if_runtime.set_cup_cards(cards)
	run.if_engine.cast_now()

	var found: Dictionary = {}
	for ent in run.if_engine._entities:
		if ent.get("node", null) != null:
			found = ent
			break
	assert_false(found.is_empty(), "spawned bullet entity")
	var b_node: Node = found["node"]
	var expected := (
		LiquidFxProfile.FX_FIRE
		| LiquidFxProfile.FX_ICE
		| LiquidFxProfile.FX_VORTEX
		| LiquidFxProfile.FX_BOMB
	)
	assert_eq(int(b_node.get_meta("fx_flags", 0)), expected)
	var b_cols: Array = b_node.get_meta("fx_colors", [])
	assert_gte(b_cols.size(), 3)
	assert_almost_eq(float(b_node.get_meta("bomb_urgency", -1.0)), 0.0, 0.01)

	# Simulate 0.4s -> bomb_urgency should rise toward ~0.5
	run.if_engine._physics_process(0.4)
	if is_instance_valid(b_node):
		assert_gt(float(b_node.get_meta("bomb_urgency", 0.0)), 0.35, "bomb_urgency ramps up before detonation")


func test_overlapping_ring_vfx_deduplicates_within_60ms_window() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(43)
	var eng := run.if_engine
	eng._fx_list.clear()
	eng.vfx_dedup_merged_count = 0

	# Same frame + nearby area -> merges into 1 ring keeping largest radius
	eng._add_fx("ring", Vector2(100, 100), Vector2(100, 100), 80.0, Color.RED, 0.3, 4.0)
	eng._add_fx("ring", Vector2(118, 108), Vector2(118, 108), 110.0, Color.ORANGE, 0.3, 4.0)
	eng._add_fx("ring", Vector2(105, 112), Vector2(105, 112), 90.0, Color.YELLOW, 0.3, 4.0)
	assert_eq(eng._fx_list.size(), 1, "overlapping same-window rings merged into 1")
	assert_eq(eng.vfx_dedup_merged_count, 2)
	assert_almost_eq(float(eng._fx_list[0]["radius"]), 110.0, 0.01)

	# Distant ring -> stays separate
	eng._add_fx("ring", Vector2(500, 500), Vector2(500, 500), 80.0, Color.CYAN, 0.3, 4.0)
	assert_eq(eng._fx_list.size(), 2)

	# After 0.08s (> 0.06s window) at same position -> new ring allowed
	eng._step_fx(0.08)
	eng._add_fx("ring", Vector2(100, 100), Vector2(100, 100), 80.0, Color.RED, 0.3, 4.0)
	assert_eq(eng._fx_list.size(), 3)


func test_vfx_lod_level_scales_with_active_bullet_count() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(44)
	var eng := run.if_engine
	eng._entities.clear()
	eng._sync_vfx_lod()
	assert_eq(eng.get_vfx_lod_level(), 0)

	var dummy := Node.new()
	add_child_autofree(dummy)
	for _i in range(45):
		eng._entities.append({"alive": true, "node": dummy})
	eng._sync_vfx_lod()
	assert_eq(eng.get_vfx_lod_level(), 1, ">40 bullets enters LOD 1")

	for _i in range(40):
		eng._entities.append({"alive": true, "node": dummy})
	eng._sync_vfx_lod()
	assert_eq(eng.get_vfx_lod_level(), 2, ">80 bullets enters LOD 2")
	eng._entities.clear()
