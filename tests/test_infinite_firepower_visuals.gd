extends GutTest

## Tests for Infinite Firepower Part A (95-card LiquidFxProfile x BulletLiquidField + anti-clutter caps)
## and Part B (19-enemy + Elite procedural 2.5D textures + PerspectiveStage3D integration).


func test_all_95_cards_parse_with_valid_liquid_fx() -> void:
	var prof := LiquidFxProfile.new()
	assert_true(prof.load_default(), "items_95_with_rarity.json should load")
	assert_eq(prof._loaded_path, "res://data/infinite_firepower/items_95_with_rarity.json", "Must load from res://data/infinite_firepower/ for Web export")
	assert_eq(prof.card_count(), 95, "Expected all 95 Infinite Firepower cards")
	var valid_styles := ["glossy", "plasma", "radiant", "void", "boiling", "frosted", "toxic", "oil", "acid"]
	for cid in prof.all_card_ids():
		var res := prof.resolve_cards([cid])
		assert_true(bool(res["has_fx"]), "Card %s should resolve has_fx=true" % cid)
		assert_true(valid_styles.has(str(res["surface_style"])), "Valid surface_style for %s" % cid)
		var ms := float(res["metaball_scale"])
		assert_true(ms >= 0.65 and ms <= 2.35 and not is_nan(ms), "Valid metaball_scale for %s" % cid)
		var tint: Color = res["tint"]
		assert_false(is_nan(tint.r) or is_nan(tint.g) or is_nan(tint.b), "Non-NaN tint for %s" % cid)


func test_multi_card_composition_preserves_element_and_special_fx() -> void:
	var prof := LiquidFxProfile.shared()
	assert_eq(prof.card_count(), 95)

	# Carrier + Fire element: Fire color must dominate over carrier cyan (#7FD8FF)
	var fire_combo := prof.resolve_cards(["car_linear", "elem_fire"])
	var fire_tint: Color = fire_combo["tint"]
	assert_true(fire_tint.r > fire_tint.b, "Fire element tint should be warm red-orange, not washed out by carrier cyan")
	assert_eq(str(fire_combo["surface_style"]), "boiling")
	assert_eq(str(fire_combo["splash_style"]), "ember_splash")

	# Carrier + Void Blackhole + Legendary Ultimate
	var bh_ult := prof.resolve_cards(["car_linear", "force_attract", "fin_super_nuke"])
	assert_eq(str(bh_ult["surface_style"]), "void", "Void should take top surface_style priority")
	assert_gt(float(bh_ult["metaball_scale"]), 1.8, "Stacked blackhole + nuke should significantly scale metaball")
	var sfx: Array = bh_ult["special_fx"]
	assert_true(sfx.has("vortex"), "Should enable vortex FX")
	assert_true(sfx.has("ultimate"), "Should enable ultimate aura FX")
	assert_eq(str(bh_ult["rarity_max"]), "legendary")

	# Electric + Tether combo
	var tether_combo := prof.resolve_cards(["car_linear", "elem_volt", "dmg_tether_cut"])
	assert_eq(str(tether_combo["surface_style"]), "plasma")
	assert_true((tether_combo["special_fx"] as Array).has("tether"))

	# Larpa ghost trail opacity
	var ghost := prof.resolve_cards(["car_linear", "life_larpa"])
	assert_lt(float(ghost["opacity_mul"]), 0.7, "Larpa copy should be semi-transparent (~0.6)")


func test_duck_typed_bullet_meta_resolution() -> void:
	var b := Bullet.new()
	b.color = Color(0.2, 0.7, 0.9, 1.0)
	add_child_autofree(b)

	# Default bullet without meta keeps exact legacy behavior
	var p0 := LiquidFxProfile.resolve_bullet(b)
	assert_false(bool(p0["has_fx"]))
	assert_eq(p0["tint"], b.color)
	assert_eq(float(p0["metaball_scale"]), 1.0)

	# 1-line card IDs hook
	b.set_meta("liquid_fx_cards", ["car_linear", "elem_ice"])
	var p1 := LiquidFxProfile.resolve_bullet(b)
	assert_true(bool(p1["has_fx"]))
	assert_eq(str(p1["surface_style"]), "frosted")
	assert_eq(str(p1["splash_style"]), "crystal_shards")

	# Direct dict hook
	b.remove_meta("liquid_fx_cards")
	b.set_meta("liquid_fx", {"tint_hex": "#78E84A", "surface_style": "toxic", "metaball_scale": 1.35, "splash_style": "bubble_splash"})
	var p2 := LiquidFxProfile.resolve_bullet(b)
	assert_true(bool(p2["has_fx"]))
	assert_eq(str(p2["surface_style"]), "toxic")
	assert_almost_eq(float(p2["metaball_scale"]), 1.35, 0.01)


func test_anti_clutter_safety_valves_under_110_bullets() -> void:
	var root := Node2D.new()
	add_child_autofree(root)

	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var cam := Camera2D.new()
	root.add_child(cam)
	stage.setup(null, null, null, null, null, root, root, null, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)

	var field := BulletLiquidField.new()
	root.add_child(field)
	field.set_perspective_stage(stage)

	var combos := [
		["car_linear", "elem_fire"],
		["car_linear", "elem_ice"],
		["car_linear", "elem_volt", "dmg_tether_cut"],
		["car_linear", "force_attract"],
		["car_linear", "fin_meteor_storm"],
		["car_linear", "elem_poison"],
	]
	for i in 110:
		var b := Bullet.new()
		var ang := TAU * float(i) / 110.0
		var dist := 60.0 + float(i % 12) * 18.0
		b.global_position = Vector2(cos(ang), sin(ang)) * dist
		b.velocity = Vector2.from_angle(ang) * 420.0
		b.radius = 12.0
		b.lifetime = 3.0
		b.set_meta("liquid_fx_cards", combos[i % combos.size()])
		root.add_child(b)

	# Trigger heavy splash bursts across multiple styles
	var prof := LiquidFxProfile.shared()
	for s in 30:
		var fx := prof.resolve_cards(combos[s % combos.size()])
		field.spawn_fx_splash(Vector2(float(s) * 8.0, 0.0), Vector2.RIGHT, 500.0, 14.0, fx, Vector2.ZERO, 20.0)

	field._sync_field(0.016)
	field._update_perspective_overlay()

	var stats := field.get_fx_stats()
	assert_gt(int(stats["active_bullets"]), 80, "Should track high-density bullet wave")
	assert_lte(int(stats["rendered_metaballs"]), BulletLiquidField.MAX_BULLETS, "Metaballs must stay capped at MAX_BULLETS")
	assert_lte(int(stats["splash_count"]), field.max_active_splashes, "Splashes must stay capped")
	assert_lte(int(stats["splash_core_count"]), field.max_active_splash_cores, "Splash cores must stay capped")
	assert_lte(int(stats["ring_count"]), field.max_active_splash_rings, "Rings must stay capped")
	assert_lte(int(stats["tether_count"]), field.max_active_tethers, "Tethers must stay capped")
	assert_lte(int(stats["aura_count"]), field.max_active_fx_auras, "FX auras must stay capped")

	var lod: Dictionary = stats["density_lod"]
	assert_lt(float(lod["radius_mul"]), 0.85, "Density LOD should shrink radius under 110 bullets")
	assert_lt(float(lod["opacity_mul"]), 0.85, "Density LOD should soften opacity under 110 bullets")
	for ob in field.overlay_bullets:
		var sc: Vector2 = ob["screen"]
		assert_false(is_nan(sc.x) or is_nan(sc.y), "Overlay screen pos must never be NaN")


func test_all_19_enemies_and_elite_textures_in_perspective_stage_3d() -> void:
	EnemyStageVisuals.clear_cache()
	var cat := EnemyCatalog.load_default()
	var ids := cat.all_ids()
	assert_eq(ids.size(), 19, "Expected 19 enemies in EnemyCatalog")

	var seen_sigs := {}
	for eid in ids:
		var tex := EnemyStageVisuals.get_texture(eid, false, false)
		assert_not_null(tex, "Normal texture should bake for %s" % eid)
		var img := tex.get_image()
		# v10 cutout art keeps its own aspect (longest side 256 + outline padding).
		assert_true(EnemyStageVisuals.has_cutout(eid), "Cutout PNG should load for %s" % eid)
		assert_eq(maxi(img.get_width(), img.get_height()), 256 + EnemyStageVisuals.CUTOUT_PAD * 2, "Cutout canvas for %s" % eid)
		# Verify non-empty body pixel near the centre
		var center_px := img.get_pixel(img.get_width() / 2, int(img.get_height() * 0.56))
		assert_gt(center_px.a, 0.5, "Center pixel should be opaque for %s" % eid)

		# Verify elite texture differs from normal texture
		var etex := EnemyStageVisuals.get_texture(eid, true, false)
		assert_not_null(etex)
		assert_ne(tex, etex, "Elite texture should be distinct from normal for %s" % eid)
		seen_sigs[eid] = center_px

	# Verify PerspectiveStage3D._sync_enemies binds distinct textures & elite_ring
	var entities := Node2D.new()
	add_child_autofree(entities)
	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var cam := Camera2D.new()
	entities.add_child(cam)
	stage.setup(null, null, null, null, null, entities, entities, null, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)

	var e_norm := Enemy.new()
	entities.add_child(e_norm)
	e_norm.setup_from_catalog(cat.get_enemy("sin_day7_pride"), null, Vector2(-80.0, 0.0))

	var e_elite := Enemy.new()
	entities.add_child(e_elite)
	e_elite.setup_from_catalog(cat.get_enemy("night_pyro_demon"), null, Vector2(80.0, 0.0))
	e_elite.set_meta("is_elite", true)

	stage._sync_enemies()
	assert_gte(stage._enemy_pool.size(), 2)
	var v0 := stage._enemy_pool[0]
	var v1 := stage._enemy_pool[1]
	assert_true(v0.sprite.visible)
	assert_true(v1.sprite.visible)
	assert_ne(v0.sprite.texture, v1.sprite.texture, "Different enemy IDs must get distinct 3D textures")
	assert_false(v0.elite_ring.visible, "Normal enemy should not show elite ring")
	assert_true(v1.elite_ring.visible, "Elite enemy must show golden elite ring")


func test_overlay_projects_if_engine_beams_and_rings_and_caps_under_load() -> void:
	var world := Node2D.new()
	add_child_autofree(world)
	var bullets_node := Node2D.new()
	world.add_child(bullets_node)

	var eng := InfiniteFirepowerCombatEngine.new()
	eng.name = "InfiniteFirepowerCombatEngine"
	world.add_child(eng)
	eng._add_fx("beam", Vector2(-120, 0), Vector2(180, 40), 0.0, Color.html("#FFE45E"), 0.4, 8.0)
	eng._add_fx("ring", Vector2(40, -20), Vector2.ZERO, 160.0, Color.html("#FF4D4D"), 0.5, 6.0)

	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var cam := Camera2D.new()
	world.add_child(cam)
	stage.setup(null, null, null, null, null, world, bullets_node, null, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)

	var field := BulletLiquidField.new()
	bullets_node.add_child(field)
	field.set_perspective_stage(stage)
	field._sync_field(0.016)
	field._update_perspective_overlay()

	assert_eq(field.overlay_engine_fx_count, 2, "Auto-discovered IF engine beam & ring should project to layer 2 overlay")
	assert_eq(int(field.get_fx_stats()["engine_fx_count"]), 2)

	# Heavy load cap: add 40 FX + 70 bullets -> engine FX cap tightens to 16
	for k in 40:
		eng._add_fx("ring", Vector2(float(k) * 5.0, 0.0), Vector2.ZERO, 80.0, Color.CYAN, 0.5, 4.0)
	for i in 70:
		var b := Bullet.new()
		b.global_position = Vector2(float(i % 10) * 20.0, float(i / 10) * 20.0)
		b.velocity = Vector2(300.0, 0.0)
		b.radius = 12.0
		b.lifetime = 3.0
		b.set_meta("liquid_fx_cards", ["car_linear", "elem_volt", "dmg_tether_cut"])
		bullets_node.add_child(b)
	field._sync_field(0.016)
	field._update_perspective_overlay()
	assert_lte(field.overlay_engine_fx_count, 16, "Heavy LOD should cap projected engine FX to 16")
	assert_lte(int(field.get_fx_stats()["aura_count"]), 12, "Heavy LOD should cap auras to 12")
	assert_lte(int(field.get_fx_stats()["tether_count"]), 8, "Heavy LOD should cap tethers to 8")


func test_perspective_stage_colors_xp_gems_and_highlights_elite_gems() -> void:
	var root := Node2D.new()
	add_child_autofree(root)
	var ground := Node2D.new()
	root.add_child(ground)
	var cam := Camera2D.new()
	root.add_child(cam)

	var g_small := XpGem.new()
	g_small.setup(Vector2(-40, 0), 1, false)
	ground.add_child(g_small)

	var g_blue := XpGem.new()
	g_blue.setup(Vector2(0, 0), 5, false)
	ground.add_child(g_blue)

	var g_elite := XpGem.new()
	g_elite.setup(Vector2(40, 0), 12, true)
	ground.add_child(g_elite)

	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	stage.setup(null, null, null, null, null, root, root, ground, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)
	stage._sync_pickups_and_drops()

	assert_gte(stage._pickup_pool.size(), 3, "Three XP gem sprites should be pooled")
	var s0: Sprite3D = stage._pickup_pool[0]
	var s1: Sprite3D = stage._pickup_pool[1]
	var s2: Sprite3D = stage._pickup_pool[2]
	assert_eq(s0.modulate, g_small.gem_color, "Small gem should use its mint gem_color")
	assert_eq(s1.modulate, g_blue.gem_color, "Mid gem should use its blue gem_color")
	assert_eq(s2.modulate, g_elite.gem_color, "Elite gem should use its gold gem_color")
	assert_gt(s2.scale.x, s0.scale.x * 1.3, "Elite gem should render noticeably larger than normal gem")
	assert_ne(s2.texture, s0.texture, "Elite gem should use dedicated halo texture")


func test_compile_cup_profile_unifies_shots_and_reflects_order_and_swap() -> void:
	var prof := LiquidFxProfile.shared()
	assert_eq(prof.card_count(), 95)

	# 1. Compile two different orders of the same ingredients -> distinct signature & shifted tint
	var cup_fire_last := LiquidFxProfile.compile_cup(
		["elem_frost", "car_linear", "geo_fan5", "elem_fire"], 1
	)
	var cup_frost_last := LiquidFxProfile.compile_cup(
		["elem_fire", "car_linear", "geo_fan5", "elem_frost"], 2
	)
	assert_true(bool(cup_fire_last["is_cup_profile"]))
	assert_true(bool(cup_fire_last["has_fx"]))
	assert_ne(str(cup_fire_last["cup_signature"]), str(cup_frost_last["cup_signature"]),
		"Reordering cup ingredients must produce a distinct cup_signature")
	var t_fl: Color = cup_fire_last["tint"]
	var t_frl: Color = cup_frost_last["tint"]
	assert_gt(t_fl.r - t_fl.b, t_frl.r - t_frl.b,
		"Later finishing element slot should shift cocktail tint noticeably")

	# 2. Same cup unifies bullets with different segment cards
	var cup_void := LiquidFxProfile.compile_cup(
		["car_linear", "elem_poison", "ult_blackhole", "geo_fan5"], 3
	)
	var b_seg_a := Bullet.new()
	b_seg_a.set_meta("liquid_fx_cards", ["car_linear", "elem_fire"])
	b_seg_a.set_meta("cup_liquid_fx", cup_void)
	var b_seg_b := Bullet.new()
	b_seg_b.set_meta("liquid_fx_cards", ["car_orbital", "elem_frost"])
	b_seg_b.set_meta("cup_liquid_fx", cup_void)
	add_child_autofree(b_seg_a)
	add_child_autofree(b_seg_b)

	var fx_a := LiquidFxProfile.resolve_bullet(b_seg_a)
	var fx_b := LiquidFxProfile.resolve_bullet(b_seg_b)
	assert_eq(str(fx_a["surface_style"]), str(cup_void["surface_style"]),
		"All segments in the same cup share the cup surface_style")
	assert_eq(str(fx_b["surface_style"]), str(cup_void["surface_style"]))
	assert_eq(str(fx_a["splash_style"]), str(cup_void["splash_style"]),
		"All segments in the same cup share the cup splash_style")
	assert_eq(str(fx_b["splash_style"]), str(cup_void["splash_style"]))
	var ca: Color = fx_a["tint"]
	var cb: Color = fx_b["tint"]
	var rgb_dist := Vector3(ca.r - cb.r, ca.g - cb.g, ca.b - cb.b).length()
	assert_lt(rgb_dist, 0.30, "Bullets from the same cup should share a unified liquid hue")

	# 3. BulletLiquidField cup swap refreshes active cup and enemy splash style
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	root.add_child(field)

	var cup_a := field.set_cup_cards(["car_linear", "elem_fire", "ult_meteor"], 10)
	assert_eq(field._cup_swap_count, 1)
	assert_gt(field._cup_flash_timer, 0.0)
	field.spawn_enemy_splash(Vector2.ZERO, Vector2.RIGHT, 400.0, 12.0, Color.WHITE, Vector2(20, 0), 14.0)
	assert_gt(field._splash_rings.size(), 0)
	assert_eq(str(field._splash_rings[field._splash_rings.size() - 1].get("style", "")),
		str(cup_a["splash_style"]), "Enemy splash should adopt Cup A splash_style")

	var cup_b := field.set_cup_cards(["car_linear", "elem_frost", "ult_blackhole"], 11)
	assert_eq(field._cup_swap_count, 2, "Swapping to a new cup should increment _cup_swap_count")
	assert_ne(str(cup_a["surface_style"]), str(cup_b["surface_style"]))
	field.spawn_enemy_splash(Vector2(10, 0), Vector2.RIGHT, 400.0, 12.0, Color.WHITE, Vector2(30, 0), 14.0)
	assert_eq(str(field._splash_rings[field._splash_rings.size() - 1].get("style", "")),
		str(cup_b["splash_style"]), "After cup swap, enemy splash should immediately use Cup B style")
