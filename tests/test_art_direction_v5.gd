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
