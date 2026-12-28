extends GutTest

## 运行时色板 ThemePalette + 设置弹窗双标签（常规｜配色）+ 无限火力顶栏设置入口 + 实时换色。

const TEST_CFG := "user://test_theme_palette_tmp.cfg"

var _hits: int = 0


func before_each() -> void:
	GameSettings.path_override = TEST_CFG
	_remove_test_cfg()
	ThemePalette.reload()
	_hits = 0


func after_each() -> void:
	get_tree().paused = false
	ThemePalette.reset_defaults(false)
	_remove_test_cfg()
	GameSettings.path_override = ""
	ThemePalette.reload()


func _remove_test_cfg() -> void:
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG))


func _count_hit() -> void:
	_hits += 1


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c as CombatRun
	return null


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().process_frame


func _same(a: Color, hex: String) -> bool:
	var b := Color.html(hex)
	return absf(a.r - b.r) < 0.004 and absf(a.g - b.g) < 0.004 and absf(a.b - b.b) < 0.004


func test_defaults_for_all_16_slots_and_cloud_opacity() -> void:
	var expected := {
		"paper": "#F2EFE6", "surface": "#FCFFFF", "ink": "#2E2E2E", "muted": "#756C41",
		"accent_primary": "#D33A3D", "accent_secondary_1": "#1CA84C", "accent_secondary_2": "#CCB356",
		"accent_secondary_2_light": "#F1EBB1", "empty_line": "#BFB9A4", "shadow": "#2E2E2E",
		"joystick_knob": "#2E2E2E", "ground_cross": "#BFB9A4", "bullet_primary": "#D33A3D",
		"hit_ring": "#D33A3D", "enemy_tint": "#2E2E2E", "xp_gem": "#1CA84C",
	}
	assert_eq(ThemePalette.COLOR_KEYS.size(), 16)
	for key in expected:
		assert_true(_same(ThemePalette.get_color(key), expected[key]), "%s default" % key)
		assert_eq(ThemePalette.get_hex(key), expected[key], "%s hex uppercase" % key)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.10, 0.0001)


func test_set_color_and_set_hex_validation() -> void:
	ThemePalette.set_color("paper", Color.html("#123456"), false)
	assert_eq(ThemePalette.get_hex("paper"), "#123456")
	assert_true(ThemePalette.set_hex("ink", "aabbcc", false))
	assert_eq(ThemePalette.get_hex("ink"), "#AABBCC")
	assert_true(ThemePalette.set_hex("ink", " #010203 ", false))
	assert_eq(ThemePalette.get_hex("ink"), "#010203")
	for bad in ["#12345", "#1234567", "xyzxyz", "#GGHHII", "", "#12345678", "12 456"]:
		assert_false(ThemePalette.set_hex("ink", bad, false), "reject %s" % bad)
	assert_eq(ThemePalette.get_hex("ink"), "#010203", "invalid hex keeps previous color")
	assert_false(ThemePalette.set_hex("not_a_slot", "#FFFFFF", false))
	ThemePalette.set_float("cloud_opacity", 0.9, false)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.9, 0.0001, "0.90 is within the 0..1 range")
	ThemePalette.set_float("cloud_opacity", 1.0, false)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 1.0, 0.0001, "can be set up to 1.00")
	ThemePalette.set_float("cloud_opacity", 1.5, false)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 1.0, 0.0001, "clamped to 1.00")
	ThemePalette.set_float("cloud_opacity", -1.0, false)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.0, 0.0001, "clamped to 0.00")


func test_palette_saved_to_settings_cfg_and_reloaded() -> void:
	GameSettings.save_cloud_effect(true)
	ThemePalette.set_hex("accent_primary", "#112233")
	ThemePalette.set_float("cloud_opacity", 0.22)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(TEST_CFG), OK)
	assert_eq(str(cfg.get_value("palette", "accent_primary", "")), "#112233")
	assert_almost_eq(float(cfg.get_value("palette", "cloud_opacity", 0.0)), 0.22, 0.001)
	assert_true(bool(cfg.get_value("effects", "cloud_effect", false)), "palette save keeps other sections")
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("accent_primary"), "#112233", "reloaded from disk")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.22, 0.001)
	# 云效果开关保存时也不能抹掉配色。
	GameSettings.save_cloud_effect(false)
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("accent_primary"), "#112233")


func test_presets_and_reset_defaults() -> void:
	ThemePalette.apply_preset("mono")
	assert_eq(ThemePalette.get_hex("paper"), "#F4F3EE")
	assert_eq(ThemePalette.get_hex("surface"), "#FFFFFF")
	assert_eq(ThemePalette.get_hex("ink"), "#1A1A1A")
	assert_eq(ThemePalette.get_hex("muted"), "#666666")
	assert_eq(ThemePalette.get_hex("accent_secondary_2_light"), "#D8D6CE")
	assert_eq(ThemePalette.get_hex("bullet_primary"), "#333333")
	assert_eq(ThemePalette.get_hex("xp_gem"), "#333333")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.08, 0.0001)
	assert_eq(ThemePalette.current_preset_id(), "mono")
	ThemePalette.apply_preset("terminal")
	assert_eq(ThemePalette.get_hex("paper"), "#141917")
	assert_eq(ThemePalette.get_hex("surface"), "#1D2622")
	assert_eq(ThemePalette.get_hex("ink"), "#E6F2EA")
	assert_eq(ThemePalette.get_hex("muted"), "#A7C4B3")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#FF5A5F")
	assert_eq(ThemePalette.get_hex("accent_secondary_1"), "#2FE076")
	assert_eq(ThemePalette.get_hex("accent_secondary_2"), "#E0C35A")
	assert_eq(ThemePalette.get_hex("accent_secondary_2_light"), "#4A4220")
	assert_eq(ThemePalette.get_hex("empty_line"), "#3E4F46")
	assert_eq(ThemePalette.get_hex("ground_cross"), "#3E4F46")
	assert_eq(ThemePalette.get_hex("shadow"), "#080B09")
	assert_eq(ThemePalette.get_hex("joystick_knob"), "#E6F2EA")
	assert_eq(ThemePalette.get_hex("enemy_tint"), "#CFE6D8")
	assert_eq(ThemePalette.get_hex("xp_gem"), "#2FE076")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.06, 0.0001)
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("paper"), "#141917", "preset persisted")
	ThemePalette.reset_defaults()
	assert_eq(ThemePalette.get_hex("paper"), "#F2EFE6")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#D33A3D")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.10, 0.0001)
	assert_eq(ThemePalette.current_preset_id(), "default")
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("ink"), "#2E2E2E", "reset persisted")


func test_export_palette_text_is_readable() -> void:
	var text := ThemePalette.export_palette_text()
	for key in ThemePalette.COLOR_KEYS:
		assert_true(text.contains("%s = %s" % [key, ThemePalette.get_hex(key)]), "exports %s" % key)
	assert_true(text.contains("cloud_opacity = 0.10"))
	assert_true(text.contains("{"), "contains JSON block")


func test_connect_changed_notifies_and_prunes() -> void:
	var cb := _count_hit
	ThemePalette.connect_changed(cb)
	ThemePalette.connect_changed(cb)
	ThemePalette.set_hex("paper", "#101010", false)
	assert_eq(_hits, 1, "notified once per change, no duplicate listener")
	ThemePalette.apply_preset("mono", false)
	ThemePalette.reset_defaults(false)
	assert_eq(_hits, 3)
	assert_true(_same(ThemePalette.get_previous_color("paper"), "#F4F3EE"), "previous snapshot from before reset")
	ThemePalette.set_float("cloud_opacity", 0.2, false)
	assert_eq(_hits, 4)
	ThemePalette.disconnect_changed(cb)
	ThemePalette.set_hex("paper", "#202020", false)
	assert_eq(_hits, 4, "disconnected listener not called")
	var holder := RefCounted.new()
	var before := ThemePalette.listener_count()
	ThemePalette.connect_changed(holder.notification)
	assert_eq(ThemePalette.listener_count(), before + 1)
	holder = null
	assert_eq(ThemePalette.listener_count(), before, "freed listener pruned safely")
	ThemePalette.set_hex("paper", "#303030", false)


var _signal_hits: int = 0


func _count_signal() -> void:
	_signal_hits += 1


func test_cylinder_static_api_contract() -> void:
	# get_color 带可选 fallback：已知槽返回槽色，未知槽返回 fallback（默认白色）。
	assert_true(_same(ThemePalette.get_color("ink", Color.WHITE), "#2E2E2E"))
	assert_eq(ThemePalette.get_color("not_a_slot"), Color.WHITE)
	assert_eq(ThemePalette.get_color("not_a_slot", Color.BLUE), Color.BLUE)
	# get_cloud_opacity 与 get_float("cloud_opacity") 一致。
	ThemePalette.set_float("cloud_opacity", 0.21, false)
	assert_almost_eq(ThemePalette.get_cloud_opacity(), ThemePalette.get_float("cloud_opacity"), 0.0001)
	assert_almost_eq(ThemePalette.get_cloud_opacity(), 0.21, 0.0001)
	# get_revision 每次状态变更 +1。
	var rev := ThemePalette.get_revision()
	assert_eq(ThemePalette.revision(), rev)
	ThemePalette.set_color("paper", Color.html("#111111"), false)
	assert_eq(ThemePalette.get_revision(), rev + 1, "set_color bumps revision")
	ThemePalette.set_hex("ink", "#222222", false)
	assert_eq(ThemePalette.get_revision(), rev + 2, "set_hex bumps revision")
	ThemePalette.set_float("cloud_opacity", 0.05, false)
	assert_eq(ThemePalette.get_revision(), rev + 3, "set_float bumps revision")
	ThemePalette.apply_preset("mono", false)
	assert_eq(ThemePalette.get_revision(), rev + 4, "apply_preset bumps revision")
	ThemePalette.reset_defaults(false)
	assert_eq(ThemePalette.get_revision(), rev + 5, "reset_defaults bumps revision")
	ThemePalette.reload()
	assert_eq(ThemePalette.get_revision(), rev + 6, "reload bumps revision")
	load("res://scripts/ui/theme_palette.gd").call("reload")
	assert_eq(ThemePalette.get_revision(), rev + 7, "explicit reload() bumps revision")
	# subscribe / unsubscribe 与 connect_changed / disconnect_changed 互通。
	var cb := _count_hit
	ThemePalette.subscribe(cb)
	ThemePalette.subscribe(cb)
	ThemePalette.set_hex("paper", "#121212", false)
	assert_eq(_hits, 1, "subscribe notifies once, no duplicates")
	ThemePalette.disconnect_changed(cb)
	ThemePalette.set_hex("paper", "#131313", false)
	assert_eq(_hits, 1, "disconnect_changed removes a subscribed listener")
	ThemePalette.connect_changed(cb)
	ThemePalette.unsubscribe(cb)
	ThemePalette.set_hex("paper", "#141414", false)
	assert_eq(_hits, 1, "unsubscribe removes a connected listener")
	# events() 返回持久单例，每次变更发出 palette_changed。
	var ev: RefCounted = ThemePalette.events()
	assert_not_null(ev)
	assert_true(ev.has_signal("palette_changed"))
	assert_true(ThemePalette.events() == ev, "events() is a persistent singleton")
	_signal_hits = 0
	ev.connect("palette_changed", _count_signal)
	ThemePalette.set_hex("paper", "#151515", false)
	ThemePalette.set_float("cloud_opacity", 0.12, false)
	ThemePalette.apply_preset("terminal", false)
	ThemePalette.reset_defaults(false)
	assert_eq(_signal_hits, 4, "palette_changed emitted on every change")
	ev.disconnect("palette_changed", _count_signal)


func test_settings_dual_tabs_and_palette_controls() -> void:
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	assert_not_null(ui)
	ui.open_panel()
	await _frames()
	var general := ui.tab_button("general")
	var palette := ui.tab_button("palette")
	assert_not_null(general)
	assert_not_null(palette)
	assert_eq(general.text, "常规")
	assert_eq(palette.text, "配色")
	assert_eq(ui.active_tab(), "general")
	var toggle := ui.find_child("CloudEffectToggle", true, false) as Button
	assert_not_null(toggle, "常规 keeps cloud toggle")
	assert_true(toggle.is_visible_in_tree())
	palette.pressed.emit()
	await _frames()
	assert_eq(ui.active_tab(), "palette")
	assert_false(toggle.is_visible_in_tree(), "常规 page hidden on 配色 tab")
	assert_not_null(ui.find_child("PalettePreview", true, false))
	for key in ThemePalette.COLOR_KEYS:
		assert_not_null(ui.find_child("RowButton_%s" % key, true, false), "row for %s" % key)
	var cloud := ui.find_child("CloudOpacitySlider", true, false) as HSlider
	assert_not_null(cloud)
	assert_almost_eq(cloud.max_value, 1.0, 0.0001, "cloud opacity slider goes up to 1.00")
	assert_almost_eq(cloud.step, 0.01, 0.0001)
	assert_eq((ui.find_child("CloudOpacityValue", true, false) as Label).text, "10%")
	for pid in ["default", "mono", "terminal"]:
		assert_not_null(ui.find_child("Preset_%s" % pid, true, false))
	assert_eq((ui.find_child("Preset_default", true, false) as Button).text, "默认纸墨")
	assert_eq((ui.find_child("Preset_mono", true, false) as Button).text, "复古纯黑白")
	assert_eq((ui.find_child("Preset_terminal", true, false) as Button).text, "深夜终端")

	# 展开行内调色器，输入合法 / 非法 hex
	var row_btn := ui.find_child("RowButton_accent_primary", true, false) as Button
	row_btn.pressed.emit()
	assert_eq(ui.expanded_key(), "accent_primary")
	var edit := ui.find_child("HexEdit_accent_primary", true, false) as LineEdit
	assert_not_null(edit)
	edit.text_changed.emit("#00AA88")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#00AA88")
	edit.text_changed.emit("#00AA")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#00AA88", "invalid typing ignored")
	var sl_l := ui.find_child("Slider_L_accent_primary", true, false) as HSlider
	assert_not_null(sl_l)
	sl_l.value = 80.0
	assert_gt(SettingsUI.rgb_to_hsl(ThemePalette.get_color("accent_primary")).z, 0.7, "L slider applies")
	row_btn.pressed.emit()
	assert_eq(ui.expanded_key(), "", "clicking again collapses")

	cloud.value = 0.25
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.25, 0.0001)

	(ui.find_child("Preset_terminal", true, false) as Button).pressed.emit()
	assert_eq(ThemePalette.get_hex("paper"), "#141917")
	(ui.find_child("ResetPaletteButton", true, false) as Button).pressed.emit()
	assert_eq(ThemePalette.get_hex("paper"), "#F2EFE6")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.10, 0.0001)
	var copy := ui.find_child("CopyPaletteButton", true, false) as Button
	assert_eq(copy.text, "复制色板")
	var copied := ui.copy_palette()
	assert_eq(copied, ThemePalette.export_palette_text())
	assert_eq(copy.text, "已复制")
	ui.close_panel()
	await _frames()


func test_if_top_bar_settings_entry_pauses_and_resumes() -> void:
	var run := _main_run()
	await _frames(5)
	assert_true(run.infinite_firepower_mode, "default run is infinite firepower")
	var btn := run.if_ui.settings_button()
	assert_not_null(btn, "top bar 设置 button exists")
	assert_eq(btn.text, "设置")
	assert_true(btn.is_visible_in_tree())
	assert_false(get_tree().paused)
	btn.pressed.emit()
	await _frames()
	assert_true(run.settings_ui.is_open(), "top bar entry opens settings")
	assert_true(get_tree().paused, "opening settings pauses combat")
	assert_eq(run.settings_ui.process_mode, Node.PROCESS_MODE_ALWAYS)
	run.settings_ui.set_tab("palette")
	var cloud := run.settings_ui.find_child("CloudOpacitySlider", true, false) as HSlider
	cloud.value = 0.2
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.2, 0.0001, "slider works while paused")
	(run.settings_ui.find_child("CloseSettingsButton", true, false) as Button).pressed.emit()
	await _frames()
	assert_false(run.settings_ui.is_open())
	assert_false(get_tree().paused, "closing resumes combat")

	run.if_ui.set_backpack_open(true)
	await _frames()
	assert_true(get_tree().paused)
	run.settings_ui.open_panel()
	await _frames()
	run.settings_ui.close_panel()
	await _frames()
	assert_true(get_tree().paused, "IF backpack still open: stays paused")
	run.if_ui.set_backpack_open(false)
	await _frames(20)
	assert_false(get_tree().paused)
	ThemePalette.reset_defaults()


func test_palette_change_updates_owned_ui_and_ground_live() -> void:
	var run := _main_run()
	await _frames(5)
	ThemePalette.apply_preset("terminal", false)
	await _frames()
	var joy: HudJoystick = run._joystick
	assert_not_null(joy, "joystick exists")
	if joy != null:
		assert_true(_same(joy.base_color, "#1D2622"), "joystick base follows surface")
		assert_true(_same(joy.knob_outline_color, "#E6F2EA"), "joystick knob follows joystick_knob")
		assert_true(_same(joy.guide_color, "#A7C4B3"), "joystick ticks follow muted")
	var hp := run.if_ui.get_node_or_null("InfiniteFirepowerRoot")
	assert_not_null(hp)
	var hp_bar: Control = run.if_ui._hp_bar
	assert_true(_same(hp_bar.get("left_color"), "#FF5A5F"), "HP bar follows accent_primary")
	var cup := run.if_ui.find_child("CupStripPanel", true, false) as PanelContainer
	var cs := cup.get_theme_stylebox("panel") as StyleBoxFlat
	assert_true(_same(cs.bg_color, "#1D2622"), "cup panel follows surface")
	assert_true(_same(cs.border_color, "#E6F2EA"), "cup panel border follows ink")
	var cocktail: Label = run.if_ui.get_cocktail_name_label()
	assert_true(_same(cocktail.get_theme_color("font_color"), "#E6F2EA"), "cocktail label follows ink")
	var stage = run.perspective_stage
	if stage != null and stage.get("_cloud_tile_mat") != null:
		var mat: ShaderMaterial = stage.get("_cloud_tile_mat")
		var pc: Vector3 = mat.get_shader_parameter("paper_color")
		assert_almost_eq(pc.x, Color.html("#141917").r, 0.01, "ground paper uniform follows palette")
		assert_almost_eq(float(mat.get_shader_parameter("cloud_opacity")), 0.06, 0.001, "cloud opacity follows palette")
	assert_almost_eq(run.cloud_ground.cloud_texture_opacity, 0.06, 0.001)
	ThemePalette.reset_defaults(false)
	await _frames()
	assert_true(_same(hp_bar.get("left_color"), "#D33A3D"), "HP bar back to default")
	assert_true(_same(cs.bg_color, "#FCFFFF"), "cup panel back to default")
