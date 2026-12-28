extends GutTest

## v5 MISSION BOARD art direction checks.


func test_theme_palette_matches_mission_board_v5() -> void:
	assert_eq(IFUITheme.PAPER, Color("#f2efe6"))
	assert_eq(IFUITheme.SURFACE, Color("#fcffff"))
	assert_eq(IFUITheme.INK, Color("#2e2e2e"))
	assert_eq(IFUITheme.CRIMSON, Color("#d33a3d"))
	assert_eq(IFUITheme.TERMINAL_GREEN, Color("#1ca84c"))
	assert_eq(IFUITheme.GOLD, Color("#ccb356"))
	assert_eq(IFUITheme.PALE_STAR, Color("#f1ebb1"))
	assert_eq(IFUITheme.style("carrier")["colors"][0], Color("#2e2e2e"))
	assert_eq(IFUITheme.style("modifier")["colors"][0], Color("#fcffff"))
	assert_eq(IFUITheme.style("burst")["colors"][1], Color("#d33a3d"))
	assert_eq(IFUITheme.style("pointer")["bracket"], Color("#1ca84c"))
	assert_eq(IFUITheme.style("host")["border_width"], 1.8)
	assert_false(IFUITheme.SHADER_CODE.contains("halo("), "chip shader has no soft glow")


func _same_color(a: Color, b: Color) -> bool:
	return a.to_html(false) == b.to_html(false)


func test_enemy_textures_use_ink_and_white_print_style() -> void:
	EnemyStageVisuals.clear_cache()
	var ids := EnemyCatalog.load_default().all_ids()
	assert_eq(ids.size(), 19)
	var ink := Color("#2e2e2e")
	var white := Color("#fcffff")
	for eid in ids:
		var img := EnemyStageVisuals.get_texture(eid, false, false).get_image()
		var ink_n := 0
		var white_n := 0
		var other := 0
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a < 0.5:
					continue
				if c.is_equal_approx(ink):
					ink_n += 1
				elif c.is_equal_approx(white):
					white_n += 1
				elif not c.is_equal_approx(Color("#d33a3d")):
					other += 1
		assert_gt(ink_n, 50, "%s has charcoal ink lines" % eid)
		assert_gt(white_n, 50, "%s has white body" % eid)
		assert_eq(other, 0, "%s uses only ink / white / crimson" % eid)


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
	var tint_px := 0
	var old_ink := 0
	for y in monster_after.get_height():
		for x in monster_after.get_width():
			var c := monster_after.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if _same_color(c, Color("#401060")):
				tint_px += 1
			if _same_color(c, Color("#2e2e2e")):
				old_ink += 1
	assert_gt(tint_px, 20, "monster outline uses custom enemy_tint")
	assert_eq(old_ink, 0, "monster no longer uses default charcoal ink")
	var demon_after := EnemyStageVisuals.get_texture("night_imp").get_image().get_data()
	assert_ne(demon_after, demon_before, "night monsters rebake too")


	var surface_px := 0
	for y in monster_after.get_height():
		for x in monster_after.get_width():
			var c := monster_after.get_pixel(x, y)
			if c.a >= 0.5 and _same_color(c, Color("#fff4d0")):
				surface_px += 1
	assert_gt(surface_px, 50, "monster fill uses custom surface")
	var demon_eye := Vector2(64.0 + 128.0 * 0.295 * (0.12 - 0.30), 128.0 * 0.56 - 128.0 * 0.295 * 0.06)
	var demon_img := EnemyStageVisuals.get_texture("night_imp").get_image()
	assert_true(_same_color(demon_img.get_pixel(int(demon_eye.x), int(demon_eye.y)), Color("#fff4d0")), "light monster eyes use custom surface")
	var boss_img := EnemyStageVisuals.get_texture("boss_day7_archdemon").get_image()
	var boss_px := 0
	for y in boss_img.get_height():
		for x in boss_img.get_width():
			var c := boss_img.get_pixel(x, y)
			if c.a >= 0.5 and _same_color(c, Color("#2255ee")):
				boss_px += 1
	assert_gt(boss_px, 0, "boss accents use custom accent_primary")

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
	assert_true(_same_color(dhit["star"], Color("#d33a3d")), "default hit star stays crimson")
	assert_true(_same_color(gem.gem_color, IFUITheme.TERMINAL_GREEN), "gem restored to xp_gem default")
