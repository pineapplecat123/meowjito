extends GutTest

## 运行时色板 ThemePalette + 「设置 · 配色」弹窗 + 复制 / 粘贴配色 + 列表拖动滚动 + 无限火力顶栏设置入口 + 实时换色。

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
		"paper": "#FFFFFF",
		"surface": "#FCFFFF",
		"ink": "#000000",
		"muted": "#888888",
		"accent_primary": "#FF1A38",
		"accent_secondary_1": "#888888",
		"accent_secondary_2": "#FF1A38",
		"accent_secondary_2_light": "#FFFFFF",
		"empty_line": "#888888",
		"shadow": "#888888",
		"joystick_knob": "#888888",
		"ground_cross": "#888888",
		"bullet_primary": "#90F9E4",
		"hit_ring": "#FF1A38",
		"enemy_tint": "#888888",
		"xp_gem": "#A5FF75",
	}
	assert_eq(ThemePalette.COLOR_KEYS.size(), 16)
	for key in expected:
		assert_true(_same(ThemePalette.get_color(key), expected[key]), "%s default" % key)
		assert_eq(ThemePalette.get_hex(key), expected[key], "%s hex uppercase" % key)
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.50, 0.0001)
	assert_almost_eq(ThemePalette.DEFAULT_CLOUD_OPACITY, 0.50, 0.0001)
	assert_false(FileAccess.file_exists(TEST_CFG), "first launch has no saved palette")
	assert_eq(ThemePalette.PRESET_IDS[0], "default")
	assert_eq(ThemePalette.DEFAULTS, expected)
	for key in expected:
		assert_eq(ThemePalette.PRESETS["default"][key], expected[key])
		assert_eq(ThemePalette.to_hex(ThemePalette.default_color(key)), expected[key])
		assert_false(IFUITheme.palette_is_custom([key]), "%s matches UI default" % key)
	assert_almost_eq(float(ThemePalette.PRESETS["default"]["cloud_opacity"]), 0.50, 0.0001)
	ThemePalette.apply_preset("terminal")
	ThemePalette.reset_defaults()
	ThemePalette.reload()
	var reset_expected := expected.duplicate()
	reset_expected["cloud_opacity"] = 0.50
	assert_eq(ThemePalette.snapshot(), reset_expected, "reset restores and persists every default")


func test_warm_paper_preset_preserves_previous_default() -> void:
	var warm := {
		"paper": "#F2EFE6", "surface": "#FCFFFF", "ink": "#2E2E2E", "muted": "#756C41",
		"accent_primary": "#D33A3D", "accent_secondary_1": "#1CA84C", "accent_secondary_2": "#CCB356",
		"accent_secondary_2_light": "#F1EBB1", "empty_line": "#BFB9A4", "shadow": "#2E2E2E",
		"joystick_knob": "#2E2E2E", "ground_cross": "#BFB9A4", "bullet_primary": "#D33A3D",
		"hit_ring": "#D33A3D", "enemy_tint": "#2E2E2E", "xp_gem": "#1CA84C",
		"cloud_opacity": 0.10,
	}
	assert_eq(ThemePalette.PRESET_IDS, ["default", "warm_paper", "mono", "terminal"])
	assert_eq(ThemePalette.PRESET_NAMES["warm_paper"], "暖纸复古")
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames()
	var button := ui.find_child("Preset_warm_paper", true, false) as Button
	assert_not_null(button)
	assert_eq(button.text, "暖纸复古")
	assert_eq(button.get_index(), 1)
	button.pressed.emit()
	assert_eq(ThemePalette.snapshot(), warm)
	assert_eq(ThemePalette.current_preset_id(), "warm_paper")
	ThemePalette.reload()
	assert_eq(ThemePalette.snapshot(), warm, "warm paper preset persisted")
	(ui.find_child("ResetPaletteButton", true, false) as Button).pressed.emit()
	assert_eq(ThemePalette.get_hex("paper"), "#FFFFFF")
	assert_eq(ThemePalette.current_preset_id(), "default")
	assert_almost_eq(ThemePalette.get_cloud_opacity(), 0.50, 0.0001)
	ui.close_panel()
	await _frames()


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
	var other := ConfigFile.new()
	other.set_value("effects", "future_option", 7)
	other.save(TEST_CFG)
	ThemePalette.set_hex("accent_primary", "#112233")
	ThemePalette.set_float("cloud_opacity", 0.22)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(TEST_CFG), OK)
	assert_eq(str(cfg.get_value("palette", "accent_primary", "")), "#112233")
	assert_almost_eq(float(cfg.get_value("palette", "cloud_opacity", 0.0)), 0.22, 0.001)
	assert_eq(int(cfg.get_value("effects", "future_option", 0)), 7, "palette save keeps other sections")
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("accent_primary"), "#112233", "reloaded from disk")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.22, 0.001)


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
	assert_eq(ThemePalette.get_hex("paper"), "#FFFFFF")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#FF1A38")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.50, 0.0001)
	assert_eq(ThemePalette.current_preset_id(), "default")
	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("ink"), "#000000", "reset persisted")


func test_export_palette_text_is_readable() -> void:
	var text := ThemePalette.export_palette_text()
	for key in ThemePalette.COLOR_KEYS:
		assert_true(text.contains("%s = %s" % [key, ThemePalette.get_hex(key)]), "exports %s" % key)
	assert_true(text.contains("cloud_opacity = 0.50"))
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
	assert_true(_same(ThemePalette.get_color("ink", Color.WHITE), "#000000"))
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


func test_settings_palette_panel_and_controls() -> void:
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	assert_not_null(ui)
	ui.open_panel()
	await _frames()
	assert_null(ui.find_child("SettingsTabs", true, false), "no tab bar")
	assert_null(ui.find_child("CloudEffectToggle", true, false), "cloud toggle removed")
	assert_null(ui.find_child("AdvancedLiquidToggle", true, false), "advanced liquid toggle removed")
	var page := ui.find_child("PalettePage", true, false) as Control
	assert_not_null(page)
	assert_true(page.is_visible_in_tree(), "opens directly on 配色")
	assert_not_null(ui.find_child("PalettePreview", true, false))
	for key in ThemePalette.COLOR_KEYS:
		assert_not_null(ui.find_child("RowButton_%s" % key, true, false), "row for %s" % key)
	var cloud := ui.find_child("CloudOpacitySlider", true, false) as HSlider
	assert_not_null(cloud)
	assert_almost_eq(cloud.max_value, 1.0, 0.0001, "cloud opacity slider goes up to 1.00")
	assert_almost_eq(cloud.step, 0.01, 0.0001)
	assert_eq((ui.find_child("CloudOpacityValue", true, false) as Label).text, "50%")
	for pid in ["default", "mono", "terminal"]:
		assert_not_null(ui.find_child("Preset_%s" % pid, true, false))
	assert_eq((ui.find_child("Preset_default", true, false) as Button).text, "默认")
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
	assert_eq(ThemePalette.get_hex("paper"), "#FFFFFF")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.50, 0.0001)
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
	assert_true(_same(hp_bar.get("left_color"), "#FF1A38"), "HP bar back to default")
	assert_true(_same(cs.bg_color, "#FCFFFF"), "cup panel back to default")


# ---------------------------------------------------------------- 粘贴 / 导入配色
func _saved_palette_value(key: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(TEST_CFG) != OK:
		return ""
	return str(cfg.get_value("palette", key, ""))


func test_import_palette_text_line_format() -> void:
	var text := "# 我的配色\n\n〔基础色〕\n[基础色]\npaper = #112233  # 背景纸底主色\nink: #AABBCC\ncloud_opacity = 0.42  # 淡云叠加透明度\n"
	var res: Dictionary = ThemePalette.import_palette_text(text)
	assert_true(bool(res["ok"]), "line format accepted")
	assert_eq(int(res["applied_colors"]), 2)
	assert_true(bool(res["applied_cloud"]))
	assert_eq(ThemePalette.get_hex("paper"), "#112233")
	assert_eq(ThemePalette.get_hex("ink"), "#AABBCC")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.42, 0.0001)
	assert_eq(ThemePalette.get_hex("surface"), "#FCFFFF", "unlisted slot untouched")
	assert_eq(_saved_palette_value("paper"), "#112233", "saved to settings.cfg")


func test_import_palette_text_json_and_mixed_export() -> void:
	var json_text := "随便一段说明\n{\"paper\": \"#101112\", \"accent_primary\": \"#131415\", \"cloud_opacity\": 1.7, \"unknown\": \"#FFFFFF\"}\n结尾"
	var res: Dictionary = ThemePalette.import_palette_text(json_text, false)
	assert_true(bool(res["ok"]), "JSON embedded in other text accepted")
	assert_eq(int(res["applied_colors"]), 2, "unknown keys ignored")
	assert_eq(ThemePalette.get_hex("paper"), "#101112")
	assert_eq(ThemePalette.get_hex("accent_primary"), "#131415")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 1.0, 0.0001, "cloud opacity clamped to 1")

	ThemePalette.apply_preset("terminal", false)
	var exported := ThemePalette.export_palette_text()
	ThemePalette.reset_defaults(false)
	var res2: Dictionary = ThemePalette.import_palette_text(exported, false)
	assert_true(bool(res2["ok"]), "mixed export accepted")
	assert_eq(int(res2["applied_colors"]), 16)
	assert_true(bool(res2["applied_cloud"]))
	assert_eq(ThemePalette.get_hex("paper"), "#141917")
	assert_eq(ThemePalette.get_hex("enemy_tint"), "#CFE6D8")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.06, 0.0001)


func test_import_palette_text_partial_and_single_notification() -> void:
	var cb := _count_hit
	ThemePalette.subscribe(cb)
	var rev := ThemePalette.get_revision()
	var res: Dictionary = ThemePalette.import_palette_text("xp_gem = #010203\nbullet_primary = nope\ncloud_opacity = -3", false)
	assert_true(bool(res["ok"]))
	assert_eq(int(res["applied_colors"]), 1, "invalid color skipped")
	assert_eq(ThemePalette.get_hex("xp_gem"), "#010203")
	assert_eq(ThemePalette.get_hex("bullet_primary"), "#90F9E4", "invalid color not applied")
	assert_almost_eq(ThemePalette.get_float("cloud_opacity"), 0.0, 0.0001, "negative cloud opacity clamped to 0")
	assert_eq(_hits, 1, "batch import notifies once")
	assert_eq(ThemePalette.get_revision(), rev + 1, "batch import bumps revision once")
	var only_cloud: Dictionary = ThemePalette.import_palette_text("cloud_opacity: 0.5", false)
	assert_true(bool(only_cloud["ok"]))
	assert_eq(int(only_cloud["applied_colors"]), 0)
	assert_true(bool(only_cloud["applied_cloud"]))
	ThemePalette.unsubscribe(cb)


func test_import_palette_text_rejects_garbage_without_changes() -> void:
	ThemePalette.set_hex("paper", "#445566", false)
	var before := ThemePalette.snapshot()
	var rev := ThemePalette.get_revision()
	for bad in ["", "   \n\n", "hello world", "{\"paper\": \"zzz\"}", "paper = #12", "{"]:
		var res: Dictionary = ThemePalette.import_palette_text(str(bad))
		assert_false(bool(res["ok"]), "reject " + str(bad))
		assert_eq(int(res["applied_colors"]), 0)
		assert_false(bool(res["applied_cloud"]))
		assert_ne(str(res["error"]), "", "clear error message")
	assert_eq(ThemePalette.snapshot(), before, "palette untouched")
	assert_eq(ThemePalette.get_revision(), rev, "no revision bump on failure")


func _set_test_clipboard(text: String) -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)


func _system_clipboard_works() -> bool:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return false
	DisplayServer.clipboard_set("#010203")
	var ok := DisplayServer.clipboard_get() == "#010203"
	DisplayServer.clipboard_set("")
	return ok


func _slot_button(ui: SettingsUI, prefix: String, key: String) -> Button:
	return ui.find_child("%s_%s" % [prefix, key], true, false) as Button


func test_single_slot_copy_and_paste_changes_only_target() -> void:
	_set_test_clipboard("")
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames()
	assert_null(ui.find_child("PastePaletteButton", true, false), "whole-palette paste removed")
	assert_null(ui.find_child("PasteInputBox", true, false), "whole-palette paste input removed")
	assert_not_null(ui.find_child("CopyPaletteButton", true, false))
	assert_not_null(ui.find_child("ResetPaletteButton", true, false))

	ThemePalette.set_hex("accent_primary", "#E04080")
	var before := ThemePalette.snapshot()
	_slot_button(ui, "CopySlot", "accent_primary").pressed.emit()
	assert_eq(ui.paste_status_text(), "已复制 #E04080")
	assert_eq(str(ui.get("_copied_slot_hex")), "#E04080")
	assert_eq(ui.expanded_key(), "", "copy does not expand the row")
	assert_eq(ThemePalette.snapshot(), before, "copying changes no colors")

	# 源色随后改变，不应影响已经复制的颜色。
	ThemePalette.set_hex("accent_primary", "#102030")
	ui.toggle_editor("bullet_primary")
	var edit := ui.find_child("HexEdit_bullet_primary", true, false) as LineEdit
	edit.grab_focus()
	edit.text = "#12"
	before = ThemePalette.snapshot()
	_slot_button(ui, "PasteSlot", "bullet_primary").pressed.emit()
	assert_eq(ThemePalette.get_hex("bullet_primary"), "#E04080")
	assert_eq(ui.paste_status_text(), "已粘贴 #E04080")
	assert_eq(_saved_palette_value("bullet_primary"), "#E04080", "pasted color saved")
	var after := ThemePalette.snapshot()
	for key in before:
		if str(key) != "bullet_primary":
			assert_eq(after[key], before[key], "%s unchanged" % str(key))
	var target := ui.color_row("bullet_primary")
	assert_eq((target["hex"] as Label).text, "#E04080")
	assert_eq(edit.text, "#E04080", "target editor input updated")
	var hsl := SettingsUI.rgb_to_hsl(Color.html("#E04080"))
	assert_almost_eq((target["sliders"]["h"] as HSlider).value, roundf(hsl.x), 1.0)
	assert_almost_eq((target["sliders"]["s"] as HSlider).value, roundf(hsl.y * 100.0), 1.0)
	assert_almost_eq((target["sliders"]["l"] as HSlider).value, roundf(hsl.z * 100.0), 1.0)

	# 系统剪贴板为空或不是单个颜色时，使用游戏内暂存。
	_set_test_clipboard("")
	_slot_button(ui, "PasteSlot", "xp_gem").pressed.emit()
	assert_eq(ThemePalette.get_hex("xp_gem"), "#E04080")
	_set_test_clipboard(ThemePalette.export_palette_text())
	before = ThemePalette.snapshot()
	_slot_button(ui, "PasteSlot", "hit_ring").pressed.emit()
	assert_eq(ThemePalette.get_hex("hit_ring"), "#E04080")
	after = ThemePalette.snapshot()
	for key in before:
		if str(key) != "hit_ring":
			assert_eq(after[key], before[key], "whole-palette text never applied: %s" % str(key))

	ThemePalette.reload()
	assert_eq(ThemePalette.get_hex("bullet_primary"), "#E04080", "reloaded pasted color")
	# 重新加载会改回磁盘值；所有粘贴都已保存。
	edit.release_focus()
	_set_test_clipboard("")
	ui.close_panel()


func test_single_slot_paste_without_color_and_external_clipboard() -> void:
	var clip_ok := _system_clipboard_works()
	_set_test_clipboard("")
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames()
	var before := ThemePalette.snapshot()
	var rev := ThemePalette.get_revision()
	_slot_button(ui, "PasteSlot", "xp_gem").pressed.emit()
	assert_eq(ThemePalette.snapshot(), before, "nothing pasted before copying")
	assert_eq(ThemePalette.get_revision(), rev)
	assert_eq(ui.paste_status_text(), "请先复制一个颜色")

	if clip_ok:
		DisplayServer.clipboard_set(ThemePalette.export_palette_text())
		_slot_button(ui, "PasteSlot", "ink").pressed.emit()
		assert_eq(ThemePalette.snapshot(), before, "whole palette is not a single color")

		DisplayServer.clipboard_set("  #abcdef \n")
		_slot_button(ui, "PasteSlot", "ink").pressed.emit()
		assert_eq(ThemePalette.get_hex("ink"), "#ABCDEF", "external hex pasted")
		assert_eq(_saved_palette_value("ink"), "#ABCDEF")

		_slot_button(ui, "CopySlot", "xp_gem").pressed.emit()
		assert_eq(DisplayServer.clipboard_get(), "#A5FF75")
		DisplayServer.clipboard_set("#123456")
		_slot_button(ui, "PasteSlot", "hit_ring").pressed.emit()
		assert_eq(ThemePalette.get_hex("hit_ring"), "#123456", "newer external color wins")

		# 模拟手机浏览器剪贴板写入失败：粘贴仍使用游戏内复制的颜色。
		ui.copy_slot_color("accent_primary")
		DisplayServer.clipboard_set("#777777")
		ui.set("_stale_clipboard", "#777777")
		_slot_button(ui, "PasteSlot", "ground_cross").pressed.emit()
		assert_eq(ThemePalette.get_hex("ground_cross"), "#FF1A38", "stale clipboard falls back to in-app copy")
	_set_test_clipboard("")
	ui.close_panel()


func test_single_slot_buttons_layout_taps_and_drag_scroll() -> void:
	_set_test_clipboard("")
	var root := get_tree().root
	var old_size := root.size
	root.size = Vector2i(720, 1280)
	var run := _main_run()
	await _frames(4)
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames(4)
	var scroll := ui.palette_scroll()
	var vp := ui.get_viewport()
	var saved := _gut_overlay_ignore()
	scroll.scroll_vertical = 0
	await _frames(2)

	var scroll_rect := scroll.get_global_rect()
	for key in ThemePalette.COLOR_KEYS:
		var row := ui.color_row(key)
		var head := row["head"] as Control
		var controls: Array[Control] = [row["swatch"], row["name"], row["hex"], row["copy"], row["paste"]]
		assert_lte(head.get_global_rect().end.x, scroll_rect.end.x + 1.0, "%s row fits" % key)
		for i in controls.size():
			var c := controls[i]
			assert_true(head.get_global_rect().grow(1.0).encloses(c.get_global_rect()), "%s control %d inside row: %s in %s" % [key, i, str(c.get_global_rect()), str(head.get_global_rect())])
			if i > 0:
				assert_lte(controls[i - 1].get_global_rect().end.x, c.get_global_rect().position.x + 0.5, "%s controls do not overlap" % key)
		for field in ["name", "hex"]:
			var l := row[field] as Label
			var width := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
			assert_lte(width, l.size.x + 1.0, "%s %s text fully visible" % [key, field])
		for prefix in ["CopySlot", "PasteSlot"]:
			var b := _slot_button(ui, str(prefix), key)
			assert_not_null(b)
			assert_true(b.is_visible_in_tree(), "available without expanding")
			assert_eq(b.mouse_filter, Control.MOUSE_FILTER_PASS)

	# 先拖动粘贴：没有复制内容，也不会触发提示。
	var paste := _slot_button(ui, "PasteSlot", "surface")
	var copy := _slot_button(ui, "CopySlot", "surface")
	await _drag_vertical(vp, paste.get_global_rect().get_center(), -120.0)
	await _frames(2)
	assert_gt(scroll.scroll_vertical, 30, "drag on paste scrolls")
	assert_eq(ui.paste_status_text(), "", "drag on empty paste does not trigger it")

	scroll.scroll_vertical = 0
	await _frames(2)
	await _drag_vertical(vp, copy.get_global_rect().get_center(), -120.0)
	await _frames(2)
	assert_gt(scroll.scroll_vertical, 30, "drag on copy scrolls")
	assert_eq(str(ui.get("_copied_slot_hex")), "", "drag on copy does not copy")
	assert_eq(ui.expanded_key(), "")

	# 真正轻点：复制和粘贴生效，不展开色槽。
	scroll.scroll_vertical = 0
	await _frames(2)
	var source := _slot_button(ui, "CopySlot", "ink")
	var pos := source.get_global_rect().get_center()
	vp.push_input(_mouse_button(pos, true), true)
	vp.push_input(_mouse_button(pos, false), true)
	await _frames(2)
	assert_eq(str(ui.get("_copied_slot_hex")), "#000000", "tap copies")
	assert_eq(ui.expanded_key(), "", "tapping copy does not expand")

	var before := ThemePalette.snapshot()
	scroll.scroll_vertical = 0
	await _frames(2)
	await _drag_vertical(vp, paste.get_global_rect().get_center(), -120.0)
	await _frames(2)
	assert_gt(scroll.scroll_vertical, 30, "drag on paste scrolls after copying")
	assert_eq(ThemePalette.snapshot(), before, "drag on paste does not paste")

	scroll.scroll_vertical = 0
	await _frames(2)
	pos = paste.get_global_rect().get_center()
	vp.push_input(_mouse_button(pos, true), true)
	vp.push_input(_mouse_button(pos, false), true)
	await _frames(2)
	assert_eq(ThemePalette.get_hex("surface"), "#000000", "tap pastes")
	assert_eq(ui.expanded_key(), "", "tapping paste does not expand")

	_gut_overlay_restore(saved)
	ui.close_panel()
	root.size = old_size
	_set_test_clipboard("")


# ---------------------------------------------------------------- 列表拖动滚动
func _collect_stop_blockers(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is ScrollContainer or c is ScrollBar:
			continue
		if c is Control:
			var ctl := c as Control
			if ctl.mouse_filter == Control.MOUSE_FILTER_STOP:
				out.append(str(ctl.get_path()) + " (" + ctl.get_class() + ")")
		_collect_stop_blockers(c, out)


func _mouse_button(pos: Vector2, pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return e


func _mouse_motion(pos: Vector2, rel: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	return e


## GUT 的输出面板盖在游戏画面上方，会挡住 GUI 拾取；测试指针操作时先把它设为不接收鼠标。
func _gut_overlay_ignore() -> Array:
	var saved: Array = []
	var layer := get_tree().root.get_node_or_null("GutRunner/GutLayer")
	if layer == null:
		return saved
	for n in layer.find_children("*", "Control", true, false):
		var c := n as Control
		saved.append([c, c.mouse_filter])
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return saved


func _gut_overlay_restore(saved: Array) -> void:
	for pair in saved:
		var c: Control = pair[0]
		if is_instance_valid(c):
			c.mouse_filter = pair[1]


func _drag_vertical(vp: Viewport, start: Vector2, dy_total: float, steps: int = 6) -> void:
	vp.push_input(_mouse_button(start, true), true)
	var prev := start
	for i in steps:
		var p := start + Vector2(0, dy_total * float(i + 1) / float(steps))
		vp.push_input(_mouse_motion(p, p - prev), true)
		prev = p
	await get_tree().process_frame
	vp.push_input(_mouse_button(prev, false), true)
	await get_tree().process_frame


func test_palette_scroll_has_no_mouse_stop_blockers() -> void:
	var run := _main_run()
	await _frames()
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames()
	var scroll := ui.palette_scroll()
	assert_not_null(scroll)
	assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
	assert_eq(scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_AUTO)
	assert_false(scroll.follow_focus)
	ui.toggle_editor("paper")
	await _frames()
	var blockers: Array = []
	_collect_stop_blockers(scroll, blockers)
	assert_eq(blockers.size(), 0, "no MOUSE_FILTER_STOP blockers inside palette scroll: %s" % str(blockers))
	var head := ui.find_child("RowButton_paper", true, false) as Button
	assert_eq(head.mouse_filter, Control.MOUSE_FILTER_PASS, "row button passes drag to scroll")
	var swatch := ui.find_child("Swatch_paper", true, false) as Control
	assert_eq(swatch.mouse_filter, Control.MOUSE_FILTER_IGNORE, "swatch ignores mouse")
	ui.close_panel()


func test_vertical_drag_scrolls_palette_from_row_button_and_slider() -> void:
	var run := _main_run()
	await _frames(4)
	var ui: SettingsUI = run.settings_ui
	ui.open_panel()
	await _frames(3)
	var scroll := ui.palette_scroll()
	var vp := ui.get_viewport()
	var saved := _gut_overlay_ignore()

	# 从色卡按钮开始竖向拖动
	scroll.scroll_vertical = 0
	await _frames(2)
	var head := ui.find_child("RowButton_surface", true, false) as Button
	var start := head.get_global_rect().get_center()
	assert_true(scroll.get_global_rect().has_point(start), "row visible inside scroll")
	await _drag_vertical(vp, start, -160.0)
	await _frames(2)
	assert_gt(scroll.scroll_vertical, 40, "vertical drag starting on a color row scrolls the list")
	assert_eq(ui.expanded_key(), "", "drag on row button does not toggle the editor")

	# 轻点仍然展开
	scroll.scroll_vertical = 0
	await _frames(2)
	start = head.get_global_rect().get_center()
	vp.push_input(_mouse_button(start, true), true)
	vp.push_input(_mouse_button(start, false), true)
	await _frames(2)
	assert_eq(ui.expanded_key(), "surface", "quick tap still opens the editor")

	# 从展开的 HSL 滑条开始竖向拖动：滚动且滑条值还原
	await _frames(2)
	var sl := ui.find_child("Slider_L_surface", true, false) as HSlider
	assert_not_null(sl)
	assert_true(sl.is_visible_in_tree())
	var before_val := sl.value
	var before_hex := ThemePalette.get_hex("surface")
	var before_scroll := scroll.scroll_vertical
	var sstart := sl.get_global_rect().get_center() + Vector2(40, 0)
	assert_true(scroll.get_global_rect().has_point(sstart), "slider visible inside scroll")
	await _drag_vertical(vp, sstart, -120.0)
	await _frames(2)
	assert_gt(scroll.scroll_vertical, before_scroll + 30, "vertical drag starting on a slider scrolls the list")
	assert_almost_eq(sl.value, before_val, 0.001, "slider value restored after vertical scroll gesture")
	# 还原滑条值会按滑条上取整后的 H/S/L 重算颜色，允许 1 级取整误差。
	var restored := ThemePalette.get_color("surface")
	var orig := Color.html(before_hex)
	assert_lt(maxf(absf(restored.r - orig.r), maxf(absf(restored.g - orig.g), absf(restored.b - orig.b))), 3.0 / 255.0 + 0.0001, "color restored after vertical scroll over slider")

	# 横向拖动滑条仍然改值
	scroll.scroll_vertical = 0
	await _frames(2)
	sstart = sl.get_global_rect().get_center()
	var target := sstart + Vector2(sl.size.x * 0.3, 0)
	vp.push_input(_mouse_button(sstart, true), true)
	vp.push_input(_mouse_motion(sstart + Vector2(20, 1), Vector2(20, 1)), true)
	vp.push_input(_mouse_motion(target, target - sstart - Vector2(20, 1)), true)
	vp.push_input(_mouse_button(target, false), true)
	await _frames(2)
	var expect_h := (target.x - sl.get_global_rect().position.x) / sl.size.x * 100.0
	assert_gt(absf(sl.value - before_val), 5.0, "horizontal drag still moves the slider")
	assert_almost_eq(sl.value, expect_h, 3.0, "slider follows horizontal drag to pointer")
	assert_eq(scroll.scroll_vertical, 0, "horizontal slider drag does not scroll")
	_gut_overlay_restore(saved)
	ui.close_panel()
	ThemePalette.reset_defaults()
