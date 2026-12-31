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


func test_kin_pierce_passes_through_multiple_enemies_and_emits_effect_hit() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(51)
	run.if_runtime.animated_transitions = false
	var hit_events: Array = []
	run.if_engine.bullet_effect_hit.connect(func(wp: Vector2, flags: int, en: Node) -> void:
		hit_events.append({"pos": wp, "flags": flags, "enemy": en})
	)
	var e1 := Enemy.new()
	e1.setup(run.balance, run._player, run._player.global_position + Vector2(90, 0))
	e1.max_hp = 500.0
	e1.hp = 500.0
	run._entities.add_child(e1)
	var e2 := Enemy.new()
	e2.setup(run.balance, run._player, run._player.global_position + Vector2(180, 0))
	e2.max_hp = 500.0
	e2.hp = 500.0
	run._entities.add_child(e2)
	run.if_engine.enemies_provider = func() -> Array: return [e1, e2]

	var cards: Array[String] = ["car_linear", "kin_pierce", "elem_fire", "elem_fragile"]
	run.if_runtime.set_cup_cards(cards)
	run.if_engine.cast_now()
	assert_false(run.if_engine._entities.is_empty())
	var ent: Dictionary = run.if_engine._entities[0]
	assert_gte(int(ent["pierce_left"]), 99, "kin_pierce sets pierce_left >= 99")
	ent["vel"] = Vector2(560.0, 0.0)
	ent["pos"] = run._player.global_position + Vector2(20, 0)

	for _i in range(25):
		run.if_engine._physics_process(1.0 / 60.0)
	assert_true(bool(ent["alive"]), "piercing bullet survives hitting two enemies")
	assert_lt(e1.hp, 500.0, "first enemy damaged")
	assert_lt(e2.hp, 500.0, "second enemy behind first also damaged by pierce")
	assert_gte(hit_events.size(), 2, "bullet_effect_hit emitted for each struck enemy")
	var expected_flags := LiquidFxProfile.FX_PIERCE | LiquidFxProfile.FX_FIRE | LiquidFxProfile.FX_FRAGILE
	assert_eq(int(hit_events[0]["flags"]), expected_flags)


func test_geo_compress_shrinks_bullet_node_and_fx_scale() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(52)
	run.if_runtime.animated_transitions = false
	var cards: Array[String] = ["car_linear", "geo_compress"]
	run.if_runtime.set_cup_cards(cards)
	run.if_engine.cast_now()
	var ent: Dictionary = run.if_engine._entities[0]
	var b_node: Bullet = ent["node"]
	assert_lte(float(ent["scale"]), 0.55)
	assert_lte(float(b_node.get_meta("fx_scale", 1.0)), 0.55, "Bullet fx_scale shrunk for geo_compress")
	assert_true(bool(b_node.get_meta("is_compress", false)), "Bullet meta marks is_compress=true")
	assert_lt(b_node.radius, float(ent["base_radius"]) * 0.65, "Bullet radius visibly smaller")


func test_timed_bomb_detonates_and_clears_when_fuse_burns_out() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(53)
	run.if_runtime.animated_transitions = false
	var bomb_hits: Array = []
	run.if_engine.bullet_effect_hit.connect(func(_wp: Vector2, flags: int, _en: Node) -> void:
		if (flags & LiquidFxProfile.FX_BOMB) != 0:
			bomb_hits.append(flags)
	)
	var cards: Array[String] = ["car_linear", "dmg_delayed_detonate"]
	run.if_runtime.set_cup_cards(cards)
	run.if_engine.cast_now()
	var ent: Dictionary = run.if_engine._entities[0]
	ent["vel"] = Vector2.ZERO
	for _i in range(60):
		run.if_engine._physics_process(1.0 / 60.0)
	assert_true(bool(ent["bomb_exploded"]), "bomb detonated after fuse")
	assert_false(bool(ent["alive"]), "bomb bullet cleared on detonation")
	assert_gte(bomb_hits.size(), 1, "FX_BOMB detonation event emitted")


func test_volt_chain_jump_emits_electric_yellow_lightning_fx() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(54)
	var e1 := Enemy.new()
	e1.setup(run.balance, run._player, run._player.global_position + Vector2(80, 0))
	e1.max_hp = 500.0
	e1.hp = 500.0
	run._entities.add_child(e1)
	var e2 := Enemy.new()
	e2.setup(run.balance, run._player, run._player.global_position + Vector2(160, 20))
	e2.max_hp = 500.0
	e2.hp = 500.0
	run._entities.add_child(e2)
	var e3 := Enemy.new()
	e3.setup(run.balance, run._player, run._player.global_position + Vector2(240, -10))
	e3.max_hp = 500.0
	e3.hp = 500.0
	run._entities.add_child(e3)
	run.if_engine._fx_list.clear()
	run.if_engine._rebuild_enemy_grid([e1, e2, e3])
	run.if_engine._trigger_chain_jump(e1.global_position, 2, 180.0, 14.0, {}, [e1, e2, e3], e1)
	var bolt_count := 0
	for fx in run.if_engine.get_active_fx():
		if str(fx.get("kind", "")) == "lightning":
			bolt_count += 1
			var col: Color = fx["color"]
			assert_gt(col.r, 0.9, "lightning arc is electric yellow, not blue")
			assert_gt(col.g, 0.8, "lightning arc has high yellow-green channel")
			assert_lt(col.b, 0.4, "lightning arc has low blue channel")
			assert_true(fx.has("seed"), "lightning arc carries deterministic flicker seed")
			assert_gt((fx["pos"] as Vector2).distance_to(fx["pos2"] as Vector2), 1.0, "lightning arc does not waste jump on self")
	assert_eq(bolt_count, 2, "excluding initial hit enemy lets 2 jumps hit both neighbors")
	assert_eq(e1.hp, 500.0, "initial hit enemy is excluded from chain jump damage")
	assert_lt(e2.hp, 500.0, "first neighbor takes chain jump damage")
	assert_lt(e3.hp, 500.0, "second neighbor takes chain jump damage")
