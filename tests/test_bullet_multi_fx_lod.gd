extends GutTest

const DT := 1.0 / 60.0
const FxBatch := preload("res://scripts/combat/bullet_fx_batch_layer.gd")


func _make_world() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	field.low_cost_mode = true
	root.add_child(field)
	return {"root": root, "field": field}


func _spawn_bullet(root: Node2D, pos: Vector2, vel: Vector2, color: Color = Color("#7fd8ff")) -> Bullet:
	var b := Bullet.new()
	b.global_position = pos
	b.velocity = vel
	b.rotation = vel.angle()
	b.radius = 9.0
	b.color = color
	root.add_child(b)
	return b


func test_cocktail_colors_0_1_2_3_and_theme_palette_override() -> void:
	# 0 colors -> ThemePalette bullet_primary
	var prev_primary: Color = ThemePalette.get_color("bullet_primary")
	ThemePalette.set_color("bullet_primary", Color("#22AACC"))
	var c0 := FxBatch.resolve_cocktail_colors([])
	assert_eq(int(c0["color_count"]), 0)
	assert_false(bool(c0["has_multi"]))
	assert_eq((c0["primary"] as Color).to_html(false), "22aacc", "0 colors falls back to ThemePalette bullet_primary")
	assert_eq((c0["secondary"] as Color).to_html(false), "22aacc")
	ThemePalette.set_color("bullet_primary", prev_primary)

	# 1 color -> vivid primary + depth secondary
	var c1 := FxBatch.resolve_cocktail_colors([Color("#FF5A1F")])
	assert_eq(int(c1["color_count"]), 1)
	assert_false(bool(c1["has_multi"]))
	assert_gt((c1["primary"] as Color).s, 0.50, "single color stays vivid")

	# 2 colors: Red (Fire) + Green (Toxic) must NOT average into muddy brown/gray
	var red := Color("#E6392E")
	var green := Color("#3BC948")
	var c2 := FxBatch.resolve_cocktail_colors([red, green])
	assert_eq(int(c2["color_count"]), 2)
	assert_true(bool(c2["has_multi"]))
	var p2: Color = c2["primary"]
	var s2: Color = c2["secondary"]
	assert_gt(p2.s, 0.52, "primary stays saturated (no muddy gray)")
	assert_gt(s2.s, 0.52, "secondary stays saturated (no muddy gray)")
	var hue_diff := absf(p2.h - s2.h)
	hue_diff = minf(hue_diff, 1.0 - hue_diff)
	assert_gt(hue_diff, 0.18, "red + green keep strong hue separation instead of averaging")

	# 3 colors: Fire + Ice + Volt -> preserves distinct 3rd accent color
	var c3 := FxBatch.resolve_cocktail_colors(PackedColorArray([Color("#FF4D2E"), Color("#7AA7FF"), Color("#FFE84A")]))
	assert_eq(int(c3["color_count"]), 3)
	assert_true(bool(c3["has_multi"]))
	var p3: Color = c3["primary"]
	var s3: Color = c3["secondary"]
	var a3: Color = c3["accent"]
	assert_gt(p3.s, 0.50)
	assert_gt(s3.s, 0.50)
	assert_gt(a3.s, 0.50)
	assert_gt(Vector3(a3.r - p3.r, a3.g - p3.g, a3.b - p3.b).length(), 0.25, "3rd accent color is distinct from primary")
	assert_gt(Vector3(a3.r - s3.r, a3.g - s3.g, a3.b - s3.b).length(), 0.25, "3rd accent color is distinct from secondary")


func test_dual_format_fx_flags_and_four_channel_masks() -> void:
	# 15-bit unified fx_flags format (from 喵吉托 54fa5c9)
	var unified := FxBatch.FX_FIRE | FxBatch.FX_LIGHTNING | FxBatch.FX_ATTRACT | FxBatch.FX_PIERCE | FxBatch.FX_BOMB
	var u := FxBatch.unpack_fx_masks({"fx_flags": unified})
	assert_eq(int(u["body_mask"]), FxBatch.BODY_FIRE)
	assert_eq(int(u["deco_mask"]), FxBatch.DECO_LIGHTNING)
	assert_eq(int(u["field_mask"]), FxBatch.FIELD_GRAVITY)
	assert_eq(int(u["shape_mask"]), FxBatch.SHAPE_PIERCE | FxBatch.SHAPE_TIMED_BOMB)

	# 4-channel separate masks OR-merged with fx_flags
	var m := FxBatch.unpack_fx_masks({
		"fx_flags": FxBatch.FX_FIRE | FxBatch.FX_ICE,
		"fx_body_mask": FxBatch.BODY_HEAVY,
		"fx_field_mask": FxBatch.FIELD_VORTEX,
		"fx_shape_mask": FxBatch.SHAPE_HOMING,
	})
	assert_eq(int(m["body_mask"]), FxBatch.BODY_FIRE | FxBatch.BODY_HEAVY)
	assert_eq(int(m["deco_mask"]), FxBatch.DECO_ICE)
	assert_eq(int(m["field_mask"]), FxBatch.FIELD_VORTEX)
	assert_eq(int(m["shape_mask"]), FxBatch.SHAPE_HOMING)


func test_four_channels_superpose_in_single_batch_node_with_zero_bullet_children() -> void:
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	# Bullet 1: 4-channel liquid_fx dictionary
	var b1 := _spawn_bullet(root, Vector2(220, 260), Vector2(520, 0))
	var b1_children_before := b1.get_child_count()
	b1.set_meta("liquid_fx", {
		"fx_body_mask": FxBatch.BODY_FIRE | FxBatch.BODY_TOXIC,
		"fx_deco_mask": FxBatch.DECO_LIGHTNING | FxBatch.DECO_ICE,
		"fx_field_mask": FxBatch.FIELD_GRAVITY,
		"fx_shape_mask": FxBatch.SHAPE_PIERCE,
		"fx_colors": [Color("#FF4D2E"), Color("#FFE84A"), Color("#7A4DFF")],
		"fx_scale": 1.25,
	})

	# Bullet 2: direct Bullet node metas (fx_flags + fx_colors + bomb_urgency)
	var b2 := _spawn_bullet(root, Vector2(360, 260), Vector2(480, 120))
	var b2_children_before := b2.get_child_count()
	b2.set_meta("fx_flags", FxBatch.FX_FIRE | FxBatch.FX_LIGHTNING | FxBatch.FX_ATTRACT | FxBatch.FX_PIERCE | FxBatch.FX_BOMB)
	b2.set_meta("fx_colors", PackedColorArray([Color("#FF5A1F"), Color("#FFE84A"), Color("#7AA7FF")]))
	b2.set_meta("bomb_urgency", 0.85)

	field._sync_field(DT)

	# Zero child nodes added to bullets
	assert_eq(b1.get_child_count(), b1_children_before, "no child nodes allocated on bullet 1")
	assert_eq(b2.get_child_count(), b2_children_before, "no child nodes allocated on bullet 2")

	# Exactly ONE fixed BulletFxBatchLayer node on field
	var batch_nodes := 0
	for c in field.get_children():
		if c is BulletFxBatchLayer:
			batch_nodes += 1
	assert_eq(batch_nodes, 1, "exactly one batched FX node regardless of bullet count")

	var batch := field.get_fx_batch_layer_2d()
	assert_not_null(batch)
	assert_true(batch.visible)
	var stats: Dictionary = batch.last_draw_stats
	assert_eq(int(stats["entry_count"]), 2)
	assert_eq(int(stats["body_drawn"]), 2, "body channel drawn for both bullets")
	assert_eq(int(stats["deco_drawn"]), 2, "deco channel drawn for both bullets")
	assert_eq(int(stats["field_drawn"]), 2, "field channel drawn for both bullets")
	assert_eq(int(stats["shape_drawn"]), 2, "shape channel drawn for both bullets")
	assert_eq(int(stats["micro_details_drawn"]), 4, "LOD 0 enables fine micro details (body + deco)")
	assert_eq(int(stats["accent_glints_drawn"]), 2, "3rd cocktail color accent glint drawn")

	# Verify MultiMesh upload received multi-color primary & secondary tints
	var uploaded: Array = field._lc.last_items_2d
	assert_eq(uploaded.size(), 2)
	for it in uploaded:
		assert_true(bool(it.get("has_multi_fx", false)), "multi-fx bullet flags stratified cocktail shader")
		var p: Color = it["tint"]
		var s: Color = it["secondary_tint"]
		assert_gt(Vector3(p.r - s.r, p.g - s.g, p.b - s.b).length(), 0.2, "primary and secondary tints are distinct")


func test_dynamic_lod_tiers_10_55_95_and_external_override() -> void:
	var prev_path := GameSettings.path_override
	var prev_quality := GameSettings.get_quality()
	GameSettings.path_override = "user://test_lod_quality.cfg"
	GameSettings.reload_quality()
	GameSettings.set_quality("high")
	_check_dynamic_lod_tiers_10_55_95_and_external_override()
	GameSettings.set_quality(prev_quality)
	GameSettings.path_override = prev_path
	GameSettings.reload_quality()


func _check_dynamic_lod_tiers_10_55_95_and_external_override() -> void:
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	var bullets: Array[Bullet] = []
	for i in 10:
		var b := _spawn_bullet(root, Vector2(100 + i * 20, 200), Vector2(500, 0))
		b.set_meta("fx_flags", FxBatch.FX_POISON | FxBatch.FX_ICE | FxBatch.FX_ATTRACT | FxBatch.FX_PIERCE)
		b.set_meta("fx_colors", [Color("#47D147"), Color("#7AA7FF")])
		bullets.append(b)
	field._sync_field(DT)
	assert_eq(field.get_vfx_lod_level(), 0, "10 bullets -> LOD 0")
	assert_gt(int(field.get_fx_batch_layer_2d().last_draw_stats["micro_details_drawn"]), 0, "LOD 0 draws micro details")

	# External override works immediately on low bullet count
	field.set_vfx_lod_level(2)
	assert_eq(field.get_vfx_lod_level(), 2, "external set_vfx_lod_level(2) takes effect")
	field.set_vfx_lod_level(-1)
	assert_eq(field.get_vfx_lod_level(), 0, "set_vfx_lod_level(-1) restores auto LOD")

	# Ramp to 55 bullets -> LOD 1 (micro details turned off, main channels still active)
	for i in 45:
		var b := _spawn_bullet(root, Vector2(100 + (i % 15) * 20, 260 + int(i / 15) * 20), Vector2(500, 0))
		b.set_meta("fx_flags", FxBatch.FX_POISON | FxBatch.FX_ICE | FxBatch.FX_ATTRACT)
		b.set_meta("fx_colors", [Color("#47D147"), Color("#7AA7FF")])
		bullets.append(b)
	field._sync_field(DT)
	assert_eq(field.get_vfx_lod_level(), 1, "55 bullets -> LOD 1")
	var st1: Dictionary = field.get_fx_batch_layer_2d().last_draw_stats
	assert_eq(int(st1["lod_level"]), 1)
	assert_eq(int(st1["micro_details_drawn"]), 0, "LOD 1 turns off micro details (bubbles/sparks)")
	assert_eq(int(st1["body_drawn"]), 55, "LOD 1 still renders main body channel")
	assert_eq(int(st1["field_drawn"]), 55, "LOD 1 still renders main force-field ring")

	# Ramp to 95 bullets -> LOD 2 (hit splash ring-buffer sampling active)
	for i in 40:
		var b := _spawn_bullet(root, Vector2(100 + (i % 15) * 20, 340 + int(i / 15) * 20), Vector2(500, 0))
		b.set_meta("fx_flags", FxBatch.FX_FIRE | FxBatch.FX_LIGHTNING)
		bullets.append(b)
	field._sync_field(DT)
	assert_eq(field.get_vfx_lod_level(), 2, "95 bullets -> LOD 2")

	# Fire 24 rapid hits on the same frame: LOD 2 ring-buffer sampling must skip most and cap pools
	var skips_before := field.lod2_sampled_skips
	for h in 24:
		field.spawn_enemy_splash(Vector2(400 + h * 4, 300), Vector2.RIGHT, 600.0, 12.0, Color("#FF5A1F"), Vector2(420, 300), 18.0)
	assert_gt(field.lod2_sampled_skips, skips_before + 15, "LOD 2 samples/skips excess rapid hit splashes")
	assert_lte(field.splash_drop_count(), BulletLiquidField.LOD2_MAX_SPLASH_DROPS, "LOD 2 splash droplet pool capped")
	assert_lte(field._splash_cores.size(), BulletLiquidField.LOD2_MAX_SPLASH_CORES, "LOD 2 splash core pool capped")
	assert_lte(field._splash_rings.size(), BulletLiquidField.LOD2_MAX_SPLASH_RINGS, "LOD 2 splash ring pool capped")

	# Still only 1 batch node even at 95 bullets
	var batch_nodes := 0
	for c in field.get_children():
		if c is BulletFxBatchLayer:
			batch_nodes += 1
	assert_eq(batch_nodes, 1, "still only 1 fixed batch node at 95 bullets")


func test_backward_compatibility_without_new_fx_fields() -> void:
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	for i in 6:
		_spawn_bullet(root, Vector2(150 + i * 30, 300), Vector2(540, 0))
	field._sync_field(DT)
	assert_eq(field._lc.last_items_2d.size(), 6)
	for it in field._lc.last_items_2d:
		assert_false(bool(it.get("has_multi_fx", false)), "legacy bullets keep single-color water-bead path")
	var batch := field.get_fx_batch_layer_2d()
	assert_true(batch == null or not batch.visible, "no batch overlay drawn for plain legacy bullets")


func test_shader_high_bit_packing_for_heavy_pierce_homing_bomb_oil() -> void:
	# Low 5 bits stay atlas variant (0..16), high bits pack 5 orthogonal shader flags
	assert_eq(FxBatch.pack_shader_variant(0, 0), 0)
	assert_eq(FxBatch.pack_shader_variant(5, FxBatch.FX_HEAVY), 5 | FxBatch.SHADER_BIT_HEAVY_OUTLINE)
	assert_eq(FxBatch.pack_shader_variant(0, FxBatch.FX_PIERCE), FxBatch.SHADER_BIT_PIERCE_SPEAR)
	assert_eq(FxBatch.pack_shader_variant(0, FxBatch.FX_HOMING), FxBatch.SHADER_BIT_HOMING_GLOW)
	assert_eq(FxBatch.pack_shader_variant(0, FxBatch.FX_BOMB), FxBatch.SHADER_BIT_BOMB_BLACK)
	assert_eq(FxBatch.pack_shader_variant(0, FxBatch.FX_OIL), FxBatch.SHADER_BIT_OIL_DARK)
	var combo := FxBatch.FX_HEAVY | FxBatch.FX_PIERCE | FxBatch.FX_HOMING | FxBatch.FX_BOMB | FxBatch.FX_OIL
	var packed := FxBatch.pack_shader_variant(3, combo)
	assert_eq(packed & 31, 3, "low 5 bits preserve atlas variant")
	assert_eq(packed >> 5, 31, "all 5 high bits packed cleanly")

	# Verify MultiMesh upload carries packed shader bits and spear screen_axes=false
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	var b_heavy := _spawn_bullet(root, Vector2(120, 200), Vector2(400, 0))
	b_heavy.set_meta("fx_flags", FxBatch.FX_HEAVY)

	var b_pierce := _spawn_bullet(root, Vector2(200, 200), Vector2(400, 0))
	b_pierce.set_meta("fx_flags", FxBatch.FX_PIERCE)

	var b_homing := _spawn_bullet(root, Vector2(280, 200), Vector2(400, 0))
	b_homing.set_meta("fx_flags", FxBatch.FX_HOMING)

	var b_bomb := _spawn_bullet(root, Vector2(360, 200), Vector2(400, 0))
	b_bomb.set_meta("fx_flags", FxBatch.FX_BOMB)
	b_bomb.set_meta("fuse_ratio", 0.65)

	var b_oil := _spawn_bullet(root, Vector2(440, 200), Vector2(400, 0))
	b_oil.set_meta("fx_flags", FxBatch.FX_OIL)

	field._sync_field(DT)
	var items: Array = field._lc.last_items_2d
	assert_eq(items.size(), 5)
	assert_eq(int(items[0]["variant"]) & FxBatch.SHADER_BIT_HEAVY_OUTLINE, FxBatch.SHADER_BIT_HEAVY_OUTLINE, "heavy packs HEAVY_OUTLINE")
	assert_eq(int(items[1]["variant"]) & FxBatch.SHADER_BIT_PIERCE_SPEAR, FxBatch.SHADER_BIT_PIERCE_SPEAR, "pierce packs PIERCE_SPEAR")
	assert_false(bool(items[1]["screen_axes"]), "pierce spear disables screen_axes so tip follows velocity")
	assert_eq(int(items[2]["variant"]) & FxBatch.SHADER_BIT_HOMING_GLOW, FxBatch.SHADER_BIT_HOMING_GLOW, "homing packs HOMING_GLOW")
	assert_eq((items[2]["tint"] as Color).to_html(false), FxBatch.HOMING_PURPLE.to_html(false), "homing bullet uses bright fluorescent purple")
	assert_eq(int(items[3]["variant"]) & FxBatch.SHADER_BIT_BOMB_BLACK, FxBatch.SHADER_BIT_BOMB_BLACK, "bomb packs BOMB_BLACK")
	assert_lt((items[3]["tint"] as Color).v, 0.16, "bomb bullet body is dark/black")
	assert_eq(int(items[4]["variant"]) & FxBatch.SHADER_BIT_OIL_DARK, FxBatch.SHADER_BIT_OIL_DARK, "oil packs OIL_DARK")
	assert_lt((items[4]["tint"] as Color).v, 0.16, "oil bullet body is deep tar black")


func test_oil_drips_and_compress_radius_reduction() -> void:
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	# Oil bullet emits pooled falling drips while flying (zero child nodes)
	var b_oil := _spawn_bullet(root, Vector2(180, 240), Vector2(360, 0))
	b_oil.set_meta("fx_flags", FxBatch.FX_OIL)
	for _f in 12:
		field._fx_time += DT
		field._sync_field(DT)
	var batch := field.get_fx_batch_layer_2d()
	assert_not_null(batch)
	assert_gt(int(batch.last_draw_stats.get("oil_drips_spawned_total", 0)), 0, "flying oil bullet drips oil droplets")
	assert_lte(int(batch.last_draw_stats.get("oil_drips_active", 0)), FxBatch.MAX_OIL_DRIPS, "oil drip pool stays capped")

	# geo_compress visibly shrinks bullet visual radius (~0.62x) compared to plain bullet
	var b_normal := _spawn_bullet(root, Vector2(260, 240), Vector2(360, 0))
	var b_comp := _spawn_bullet(root, Vector2(340, 240), Vector2(360, 0))
	b_comp.set_meta("liquid_fx_cards", ["geo_compress"])
	b_comp.set_meta("fx_flags", FxBatch.FX_PRESSURE)
	field._sync_field(DT)
	var r_norm := float(field._lc.last_items_2d[1]["sx"])
	var r_comp := float(field._lc.last_items_2d[2]["sx"])
	assert_lt(r_comp, r_norm * 0.72, "geo_compress bullet renders clearly smaller than normal bullet")


func test_enemy_hit_fx_pool_for_fire_poison_ice_fragile_bomb_and_auto_bomb_detonation() -> void:
	var w := _make_world()
	var root: Node2D = w["root"]
	var field: BulletLiquidField = w["field"]

	# Direct public API spawn_enemy_hit_fx for all 5 elemental hit FX
	field.spawn_enemy_hit_fx(Vector2(100, 100), FxBatch.FX_FIRE, Vector2.RIGHT)
	field.spawn_enemy_hit_fx(Vector2(180, 100), FxBatch.FX_POISON, Vector2.RIGHT)
	field.spawn_enemy_hit_fx(Vector2(260, 100), FxBatch.FX_ICE, Vector2.RIGHT)
	field.spawn_enemy_hit_fx(Vector2(340, 100), FxBatch.FX_FRAGILE, Vector2.RIGHT)
	field.spawn_enemy_hit_fx(Vector2(420, 100), FxBatch.FX_BOMB, Vector2.RIGHT)

	var batch := field.get_fx_batch_layer_2d()
	assert_not_null(batch)
	assert_eq(int(batch.last_draw_stats.get("hit_fx_active", 0)), 5, "all 5 hit FX spawned into pool")
	assert_true(batch.visible, "batch layer stays visible while hit FX animate")

	# Fallback via spawn_fx_splash automatically triggers hit FX
	field.spawn_fx_splash(Vector2(500, 100), Vector2.RIGHT, 500.0, 10.0, {"fx_flags": FxBatch.FX_ICE, "tint": Color("#7AA7FF")}, Vector2(520, 100), 18.0)
	assert_eq(int(batch.last_draw_stats.get("hit_fx_active", 0)), 6, "spawn_fx_splash triggers hit FX fallback")

	# Timed bomb auto-explodes when fuse_ratio hits 0
	var b_bomb := _spawn_bullet(root, Vector2(600, 200), Vector2(200, 0))
	b_bomb.set_meta("fx_flags", FxBatch.FX_BOMB)
	b_bomb.set_meta("fuse_ratio", 0.5)
	field._sync_field(DT)
	var before_det := int(batch.last_draw_stats.get("hit_fx_spawned_total", 0))
	b_bomb.set_meta("fuse_ratio", 0.0)
	field._sync_field(DT)
	assert_eq(int(batch.last_draw_stats.get("hit_fx_spawned_total", 0)), before_det + 1, "burning fuse to 0 triggers bomb explosion")

	# Step pool past max lifetime -> all hit FX cleanly expire
	for _i in 60:
		field._sync_field(DT)
	assert_eq(int(batch.last_draw_stats.get("hit_fx_active", 0)), 0, "pooled hit FX expire cleanly")

func test_chain_lightning_bolt_has_jagged_trunk_and_branching_forks() -> void:
	var p1 := Vector2(100.0, 200.0)
	var p2 := Vector2(260.0, 220.0)
	var bolt := FxBatch.build_lightning_bolt(p1, p2, 1.0, 6)
	var main: PackedVector2Array = bolt["main"]
	var forks: Array = bolt["forks"]

	assert_eq(main.size(), 7, "6-segment lightning trunk has 7 vertices")
	assert_eq(main[0], p1, "bolt starts at source enemy")
	assert_eq(main[main.size() - 1], p2, "bolt ends at target enemy")
	assert_gte(forks.size(), 1, "bolt spawns at least 1 branching fork")
	assert_lte(forks.size(), 2, "bolt spawns at most 2 branching forks")

	# Verify trunk is genuinely jagged (not a straight line)
	var dir := (p2 - p1).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var max_dev := 0.0
	for i in range(1, main.size() - 1):
		max_dev = maxf(max_dev, absf((main[i] - p1).dot(perp)))
	assert_gt(max_dev, 5.0, "lightning trunk deviates from straight line into jagged bends")

	# Verify flicker seed changes interior bend positions dynamically
	var bolt2 := FxBatch.build_lightning_bolt(p1, p2, 8.31, 6)
	var main2: PackedVector2Array = bolt2["main"]
	var moved := false
	for i in range(1, main.size() - 1):
		if main[i].distance_to(main2[i]) > 1.0:
			moved = true
			break
	assert_true(moved, "different flicker step produces dynamic crackling path")

func test_bomb_explosion_leaves_pooled_ground_scorch_marks() -> void:
	var w := _make_world()
	var field: BulletLiquidField = w["field"]
	field.spawn_enemy_hit_fx(Vector2(240, 260), FxBatch.FX_BOMB, Vector2.RIGHT)
	var batch := field.get_fx_batch_layer_2d()
	assert_not_null(batch)
	assert_eq(int(batch.last_draw_stats.get("scorch_marks_active", 0)), 1, "bomb explosion leaves a ground scorch mark")
	assert_eq(int(batch.last_draw_stats.get("scorch_marks_spawned_total", 0)), 1)

	# Cap enforcement: spawning 45 bombs never exceeds MAX_SCORCH_MARKS
	for i in 45:
		batch.spawn_hit_fx(Vector2(50 + i * 25, 100 + (i % 5) * 30), FxBatch.FX_BOMB, Vector2.RIGHT)
	assert_lte(int(batch.last_draw_stats.get("scorch_marks_active", 0)), FxBatch.MAX_SCORCH_MARKS, "scorch pool stays bounded")


func test_quality_profiles_drive_3d_scale_vfx_lod_pools_and_wire_idle() -> void:
	var prev_path := GameSettings.path_override
	GameSettings.path_override = "user://test_render_quality_profiles.cfg"
	GameSettings.reload_quality()
	GameSettings.set_quality("high")

	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var wire := IFSlotWireOverlay.new()
	add_child_autofree(wire)
	wire.set_slot_anchors([30.0, 100.0, 170.0, 240.0], 30.0)
	wire.set_logic_graph({"main_slots": [0, 1, 2], "triggers": [{"from_slot": 1, "to_slots": [3], "kind": "hit"}]})
	var batch := BulletFxBatchLayer.new()
	add_child_autofree(batch)

	# High tier: native 3D size, 40/80 LOD, idle wire active
	stage._sync_viewport_size()
	var vp_high := (stage.get("_viewport") as SubViewport).size
	assert_eq(BulletLiquidField.compute_auto_vfx_lod(30), 0, "high tier: 30 bullets stays LOD0")
	assert_true(wire.is_processing(), "high tier: idle wire ambient flow active")

	# Standard tier: 0.80x 3D scale, tighter 28/52 LOD, 22 scorch cap
	GameSettings.set_quality("standard")
	var vp_std := (stage.get("_viewport") as SubViewport).size
	assert_lt(vp_std.x * vp_std.y, vp_high.x * vp_high.y, "standard tier shrinks 3D SubViewport fill-rate")
	assert_eq(BulletLiquidField.compute_auto_vfx_lod(30), 1, "standard tier: 30 bullets enters LOD1 (>28)")
	assert_eq(int(stage.get("_quality_cloud_detail")), 1, "standard tier uses fast 1-tile cloud detail")
	for i in 30:
		batch.spawn_hit_fx(Vector2(float(i) * 40.0, 100.0), BulletFxBatchLayer.FX_BOMB, Vector2.RIGHT, 1.0)
	assert_lte((batch.get("_scorch_marks") as Array).size(), 22, "standard tier caps scorch marks at 22")

	# Smooth tier: 0.65x 3D scale, 18/32 LOD, 12 scorch cap, 0 idle wire processing
	GameSettings.set_quality("smooth")
	var vp_smooth := (stage.get("_viewport") as SubViewport).size
	assert_lt(vp_smooth.x * vp_smooth.y, vp_std.x * vp_std.y, "smooth tier shrinks 3D SubViewport further")
	assert_eq(BulletLiquidField.compute_auto_vfx_lod(35), 2, "smooth tier: 35 bullets enters LOD2 (>32)")
	assert_eq(int(stage.get("_quality_cloud_detail")), 0, "smooth tier skips cloud tile texture lookups")
	assert_false(wire.is_processing(), "smooth tier disables idle wire processing")
	wire.pulse_main_fire()
	assert_true(wire.is_processing(), "smooth tier still animates active fire pulses at full speed")
	batch.spawn_hit_fx(Vector2(2000.0, 100.0), BulletFxBatchLayer.FX_BOMB, Vector2.RIGHT, 1.0)
	assert_lte((batch.get("_scorch_marks") as Array).size(), 12, "smooth tier caps scorch marks at 12")

	GameSettings.set_quality("high")
	GameSettings.path_override = prev_path
	GameSettings.reload_quality()
