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
