extends GutTest

## v5 MISSION BOARD art direction checks.

const TEST_CFG := "user://test_art_direction_v5_palette_tmp.cfg"
var _previous_cfg := ""


func before_each() -> void:
	_previous_cfg = GameSettings.path_override
	GameSettings.path_override = TEST_CFG
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG))
	ThemePalette.reload()


func after_each() -> void:
	IFUITheme.clear_palette_override()
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG))
	GameSettings.path_override = _previous_cfg
	ThemePalette.reload()


func test_theme_palette_matches_mission_board_v5() -> void:
	assert_eq(IFUITheme.PAPER, Color("#ffffff"))
	assert_eq(IFUITheme.SURFACE, Color("#fcffff"))
	assert_eq(IFUITheme.INK, Color("#000000"))
	assert_eq(IFUITheme.CRIMSON, Color("#ff1a38"))
	assert_eq(IFUITheme.TERMINAL_GREEN, Color("#888888"))
	assert_eq(IFUITheme.GOLD, Color("#ff1a38"))
	assert_eq(IFUITheme.PALE_STAR, Color("#ffffff"))
	assert_eq(IFUITheme.style("carrier")["colors"][0], Color("#000000"))
	assert_eq(IFUITheme.style("modifier")["colors"][0], Color("#fcffff"))
	assert_eq(IFUITheme.style("burst")["colors"][1], Color("#ff1a38"))
	assert_eq(IFUITheme.style("pointer")["bracket"], Color("#888888"))
	assert_eq(IFUITheme.style("host")["border_width"], 1.8)
	assert_false(IFUITheme.SHADER_CODE.contains("halo("), "chip shader has no soft glow")


func _same_color(a: Color, b: Color) -> bool:
	return a.to_html(false) == b.to_html(false)


func _count_opaque(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a >= 0.5:
				n += 1
	return n


func _count_transparent(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a < 0.05:
				n += 1
	return n


func _distinct_colours(img: Image) -> int:
	var seen := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a >= 0.9:
				seen[c.to_html(false)] = true
	return seen.size()


func test_enemy_textures_use_v10_cutout_art_in_original_colours() -> void:
	IFUITheme.clear_palette_override()
	EnemyStageVisuals.clear_cache()
	var ids := EnemyCatalog.load_default().all_ids()
	assert_eq(ids.size(), 19)
	for eid in ids:
		var path := EnemyStageVisuals.cutout_path(eid)
		assert_true(ResourceLoader.exists(path), "%s cutout PNG exists" % eid)
		var src := (load(path) as Texture2D).get_image()
		assert_gt(_count_transparent(src), 100, "%s PNG has a transparent background" % eid)
		assert_gt(_count_opaque(src), 1000, "%s PNG has an opaque body" % eid)
		assert_true(EnemyStageVisuals.has_cutout(eid), "%s cutout loads" % eid)
		var tex := EnemyStageVisuals.get_texture(eid, false, false)
		assert_true(bool(tex.get_meta("cutout", false)), "%s uses cutout art" % eid)
		var img := tex.get_image()
		assert_gt(_count_transparent(img), 100, "%s keeps transparent background" % eid)
		assert_gt(_distinct_colours(img), 8, "%s keeps its painted multi-colour art under default enemy_tint" % eid)
		# Default palette must not darken the art: opaque pixels match the source PNG.
		var pad := EnemyStageVisuals.CUTOUT_PAD
		var diff := 0
		for y in src.get_height():
			for x in src.get_width():
				var a := src.get_pixel(x, y)
				var b := img.get_pixel(x + pad, y + pad)
				if a.a >= 0.9 and (absf(a.r - b.r) > 0.02 or absf(a.g - b.g) > 0.02 or absf(a.b - b.b) > 0.02):
					diff += 1
		assert_eq(diff, 0, "%s default enemy_tint leaves art pixel-identical" % eid)
		assert_true(tex.has_meta("foot_offset_y"), "%s stores foot anchor" % eid)
	var stage_src := FileAccess.get_file_as_string("res://scripts/visuals/perspective_stage_3d.gd")
	assert_true(stage_src.contains("v.sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST"), "enemy sprites render with nearest filtering")
	assert_true(stage_src.contains("EnemyStageVisuals.sprite_offset_for"), "enemy sprites use the cutout foot anchor")
	for eid in ids:
		var cfg := ConfigFile.new()
		assert_eq(cfg.load(EnemyStageVisuals.cutout_path(eid) + ".import"), OK)
		assert_eq(int(cfg.get_value("params", "mipmaps/generate", true)), 0, "%s import has no mipmaps" % eid)
		assert_eq(int(cfg.get_value("params", "compress/mode", -1)), 0, "%s import is lossless" % eid)
	# Unknown ids still fall back to the procedural baker.
	var unk := EnemyStageVisuals.get_texture("unknown_enemy_xyz")
	assert_eq(unk.get_width(), EnemyStageVisuals.TEX_SIZE)
	assert_false(bool(unk.get_meta("cutout", false)))


func test_enemy_elite_and_sleep_variants_keep_cutout_alpha() -> void:
	IFUITheme.clear_palette_override()
	EnemyStageVisuals.clear_cache()
	for eid in ["day_mud_slime", "night_imp", "sin_day1_sloth"]:
		var base := EnemyStageVisuals.get_texture(eid, false, false)
		var elite := EnemyStageVisuals.get_texture(eid, true, false)
		var asleep := EnemyStageVisuals.get_texture(eid, false, true)
		assert_ne(base, elite, "%s elite texture is distinct" % eid)
		assert_ne(base.get_image().get_data(), elite.get_image().get_data(), "%s elite adds outline" % eid)
		assert_ne(base.get_image().get_data(), asleep.get_image().get_data(), "%s sleep variant differs" % eid)
		var bimg := base.get_image()
		var eimg := elite.get_image()
		assert_gt(_count_transparent(eimg), 100, "%s elite keeps transparency" % eid)
		assert_gt(_count_transparent(asleep.get_image()), 100, "%s sleep keeps transparency" % eid)
		var gold := 0
		for y in eimg.get_height():
			for x in eimg.get_width():
				var c := eimg.get_pixel(x, y)
				if c.a >= 0.5 and bimg.get_pixel(x, y).a < 0.5 and absf(c.r - EnemyStageVisuals.ELITE_AURA_COLOR.r) < 0.01 and absf(c.g - EnemyStageVisuals.ELITE_AURA_COLOR.g) < 0.01 and absf(c.b - EnemyStageVisuals.ELITE_AURA_COLOR.b) < 0.01:
					gold += 1
		assert_gt(gold, 50, "%s elite outline is golden" % eid)


func test_shockwave_fx_is_tagged_as_compact_print_hit() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/infinite_firepower/if_combat_engine.gd")
	assert_true(src.contains("print_hit"))
	assert_true(src.contains("near_r * 2.7"))


const EngineScript = preload("res://scripts/infinite_firepower/if_combat_engine.gd")


func test_runtime_palette_recolors_chips_motion_monsters_bullets_hits_and_gems() -> void:
	var kinds := ["carrier", "modifier", "burst", "hook", "host", "pointer"]
	var before := {}
	for k in kinds:
		before[k] = IFUITheme.style(k).duplicate(true)
	var motion_before := IFUITheme.motion("gold")
	EnemyStageVisuals.clear_cache()
	var monster_before := EnemyStageVisuals.get_texture("day_tin_beetle").get_image().get_data()
	var demon_before := EnemyStageVisuals.get_texture("night_imp").get_image().get_data()

	IFUITheme.set_palette_override({
		"ink": Color("#102040"),
		"surface": Color("#fff4d0"),
		"paper": Color("#e0d8ff"),
		"accent_primary": Color("#2255ee"),
		"accent_secondary_1": Color("#ee22aa"),
		"accent_secondary_2": Color("#22aaaa"),
		"accent_secondary_2_light": Color("#ccffee"),
		"empty_line": Color("#884422"),
		"bullet_primary": Color("#22cc66"),
		"hit_ring": Color("#3366ff"),
		"enemy_tint": Color("#401060"),
		"xp_gem": Color("#ff8800"),
	})
	var rev := IFUITheme.palette_revision()
	assert_gt(rev, 0, "palette override bumps revision")

	assert_true(_same_color(IFUITheme.style("carrier")["colors"][0], Color("#102040")), "carrier follows ink")
	assert_true(_same_color(IFUITheme.style("carrier")["text"], Color("#fff4d0")), "carrier text follows surface")
	assert_true(_same_color(IFUITheme.style("modifier")["colors"][0], Color("#fff4d0")), "modifier follows surface")
	assert_true(_same_color(Color.html(str(IFUITheme.palette("green")[0])), Color("#fff4d0")), "modifier palette follows surface")
	assert_true(_same_color(IFUITheme.style("burst")["colors"][0], Color("#2255ee")), "burst follows accent_primary")
	assert_true(_same_color(IFUITheme.style("hook")["colors"][0], Color("#ccffee")), "hook gradient follows light end")
	assert_true(_same_color(IFUITheme.style("hook")["colors"][1], Color("#22aaaa")), "hook gradient follows accent_secondary_2")
	assert_true(_same_color(IFUITheme.style("host")["border"], Color("#102040")), "host follows ink")
	assert_true(_same_color(IFUITheme.style("pointer")["bracket"], Color("#ee22aa")), "pointer follows accent_secondary_1")
	assert_true(_same_color(IFUITheme.style("empty")["border"], Color("#884422")), "empty slot follows empty_line")
	assert_true(_same_color(IFUITheme.motion("gold"), Color("#22aaaa")), "motion gold follows accent_secondary_2")
	assert_false(_same_color(IFUITheme.motion("gold"), motion_before))

	var chip := IFItemChip.new()
	add_child_autofree(chip)
	chip.refresh_skin()

	var monster_after := EnemyStageVisuals.get_texture("day_tin_beetle").get_image()
	assert_ne(monster_after.get_data(), monster_before, "monster texture rebakes on palette change")
	var demon_after := EnemyStageVisuals.get_texture("night_imp").get_image().get_data()
	assert_ne(demon_after, demon_before, "night monsters rebake too")
	# v10 cutout art: a custom enemy_tint only gently shifts the painted colours.
	var mul := EnemyStageVisuals.cutout_tint_multiplier()
	var expect_mul := Color.WHITE.lerp(Color("#401060"), EnemyStageVisuals.CUSTOM_TINT_STRENGTH)
	assert_true(_same_color(mul, expect_mul), "custom enemy_tint blends softly from white")
	assert_gt(mul.r + mul.g + mul.b, 2.0, "custom tint multiplier stays light, never a dark silhouette")
	assert_gt(_distinct_colours(monster_after), 8, "custom enemy_tint keeps the beetle multi-colour art")
	var dark_px := 0
	var body_px := 0
	for y in monster_after.get_height():
		for x in monster_after.get_width():
			var c := monster_after.get_pixel(x, y)
			if c.a < 0.5:
				continue
			body_px += 1
			if c.r + c.g + c.b < 0.25:
				dark_px += 1
	assert_lt(float(dark_px) / float(maxi(body_px, 1)), 0.6, "custom enemy_tint does not crush the monster to black")

	var water := BulletLiquidField._palette_bullet_tint(Color("#7FD8FF"))
	assert_true(_same_color(water, Color("#22cc66")), "default water bullet follows bullet_primary")
	assert_true(BulletLiquidField._is_default_water_tint(Color("#7FD8FF")))
	assert_true(_same_color(BulletLiquidField._palette_bullet_tint(Color("#ff6a2a")), Color("#ff6a2a")), "element tint is preserved")

	var hit: Dictionary = BulletLiquidField._print_hit_colors()
	assert_true(_same_color(hit["ring"], Color("#3366ff")), "custom hit_ring recolours shockwave ring")
	assert_true(_same_color(hit["star"], Color("#3366ff")), "custom hit_ring recolours star")
	var ehit: Dictionary = EngineScript._print_hit_colors()
	assert_true(_same_color(ehit["ring"], Color("#3366ff")), "engine shockwave ring follows hit_ring")

	var gem := XpGem.new()
	add_child_autofree(gem)
	gem.setup(Vector2.ZERO, 1, false)
	assert_true(_same_color(gem.gem_color, Color("#ff8800")), "normal xp gem follows xp_gem")
	var elite := XpGem.new()
	add_child_autofree(elite)
	elite.setup(Vector2.ZERO, 12, true)
	assert_true(_same_color(elite.gem_color, Color("#22aaaa")), "elite xp gem follows accent_secondary_2")

	IFUITheme.clear_palette_override()
	for k in kinds:
		var st := IFUITheme.style(k)
		var b: Dictionary = before[k]
		assert_true(_same_color(IFUITheme._color(st["accent"]), IFUITheme._color(b["accent"])), "%s accent restored" % k)
		assert_true(_same_color(IFUITheme._color(st["text"]), IFUITheme._color(b["text"])), "%s text restored" % k)
	assert_true(_same_color(IFUITheme.motion("gold"), motion_before), "motion restored")
	assert_eq(EnemyStageVisuals.get_texture("day_tin_beetle").get_image().get_data(), monster_before, "monster restored pixel-identical")
	assert_eq(EnemyStageVisuals.get_texture("night_imp").get_image().get_data(), demon_before, "demon restored pixel-identical")
	var dhit: Dictionary = EngineScript._print_hit_colors()
	assert_true(_same_color(dhit["star"], Color("#ff1a38")), "default hit star stays crimson")
	assert_true(_same_color(gem.gem_color, Color("#a5ff75")), "gem restored to xp_gem default")
