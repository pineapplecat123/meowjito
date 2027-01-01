extends GutTest

## 设置按钮 + 「设置 · 配色」面板：打开 / 关闭 / Esc / 暂停，且不再有「云效果」「高级子弹」开关。

const TEST_CFG := "user://test_settings_ui_tmp.cfg"


func before_each() -> void:
	GameSettings.path_override = TEST_CFG
	_remove_test_cfg()


func after_each() -> void:
	get_tree().paused = false
	_remove_test_cfg()
	GameSettings.path_override = ""


func _remove_test_cfg() -> void:
	if FileAccess.file_exists(TEST_CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG))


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


func test_settings_button_opens_and_closes_panel() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var ui := run.settings_ui
	assert_not_null(ui, "SettingsUI should be mounted")
	var btn := ui.settings_button()
	assert_not_null(btn)
	assert_eq(btn.text, "设置")
	assert_false(btn.is_visible_in_tree(), "floating 设置 button hidden in IF mode")
	run.exit_infinite_firepower_to_sandbox()
	await _frames()
	assert_true(run.sandbox_mode, "entered new 95-card sandbox")
	assert_false(btn.is_visible_in_tree(), "floating 设置 button stays hidden in new sandbox (IF HUD rules)")
	assert_false(ui.is_open(), "panel starts closed")
	assert_eq(ui.process_mode, Node.PROCESS_MODE_ALWAYS)

	btn.pressed.emit()
	await _frames()
	assert_true(ui.is_open(), "clicking 设置 opens the panel")
	assert_true(get_tree().paused, "opening settings pauses combat")

	var close := ui.find_child("CloseSettingsButton", true, false) as Button
	assert_not_null(close)
	close.pressed.emit()
	await _frames()
	assert_false(ui.is_open(), "close button closes the panel")
	assert_false(get_tree().paused, "closing resumes combat")

	btn.pressed.emit()
	await _frames()
	assert_true(ui.is_open())
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	ui._input(esc)
	await _frames()
	assert_false(ui.is_open(), "Esc closes the panel")
	assert_false(get_tree().paused)


func test_settings_button_does_not_overlap_hud_or_bottom_buttons() -> void:
	var run := _main_run()
	await _frames(5)
	var r := run.settings_ui.settings_button().get_global_rect()
	var hud := run.get_node("HUD").find_child("HudBackdrop", true, false) as Control
	assert_false(r.intersects(hud.get_global_rect()), "no overlap with HUD")
	for n in ["BackpackButton", "SandboxButton", "BarPanelButton"]:
		var b := run.find_child(n, true, false) as Control
		if b:
			assert_false(r.intersects(b.get_global_rect()), "no overlap with %s" % n)


func test_closing_settings_keeps_existing_pause() -> void:
	var run := _main_run()
	await _frames()
	run.toggle_backpack_panel()
	await _frames()
	assert_true(run.backpack_panel_visible())
	assert_true(get_tree().paused)
	run.settings_ui.open_panel()
	await _frames()
	run.settings_ui.close_panel()
	await _frames()
	assert_true(get_tree().paused, "backpack still open: stays paused")
	run.toggle_backpack_panel()
	await _frames(20)
	assert_false(get_tree().paused)


func test_settings_button_not_covered_by_open_backpack() -> void:
	var run := _main_run()
	await _frames(5)
	run.toggle_backpack_panel()
	await _frames(40)
	var panel := run.find_child("BackpackPanel", true, false) as Control
	assert_not_null(panel)
	var r := run.settings_ui.settings_button().get_global_rect()
	assert_false(r.intersects(panel.get_global_rect()), "open backpack drawer does not cover 设置")


func test_settings_opens_directly_on_palette_without_graphics_toggles() -> void:
	var run := _main_run()
	await _frames()
	var ui := run.settings_ui
	ui.open_panel()
	await _frames()
	assert_null(ui.find_child("CloudEffectToggle", true, false), "云效果 toggle removed")
	assert_null(ui.find_child("AdvancedLiquidToggle", true, false), "高级子弹 toggle removed")
	assert_null(ui.find_child("SettingsTabs", true, false), "tab bar removed")
	assert_null(ui.find_child("GeneralTab", true, false), "empty 常规 page removed")
	var title := ui.find_child("Title", true, false) as Label
	assert_not_null(title)
	assert_eq(title.text, "设置 · 配色")
	var page := ui.find_child("PalettePage", true, false) as Control
	assert_not_null(page)
	assert_true(page.is_visible_in_tree(), "palette view is shown directly")
	assert_not_null(ui.find_child("CloudOpacitySlider", true, false), "cloud opacity slider kept")
	assert_not_null(ui.find_child("CloseSettingsButton", true, false))
	ui.close_panel()


func _cloud_sea_visible(run: CombatRun) -> bool:
	var root := run.perspective_stage.find_child("Clouds3D", true, false) as Node3D
	return root != null and root.visible


func test_runtime_keeps_paper_ground_and_low_cost_bullets_even_with_old_saved_flags() -> void:
	# 旧版本保存过 cloud_effect=true / advanced_liquid_fx=true，也不再生效。
	var cfg := ConfigFile.new()
	cfg.set_value("effects", "cloud_effect", true)
	cfg.set_value("effects", "advanced_liquid_fx", true)
	cfg.save(TEST_CFG)
	for mode in ["infinite firepower", "sandbox", "classic"]:
		var run := _main_run()
		await _frames(3)
		if mode == "sandbox":
			run.enter_sandbox()
		elif mode == "classic":
			run.enter_classic_mode()
		await _frames(3)
		assert_false(run.cloud_ground.is_cloud_effect_enabled(), mode + ": simulated clouds off")
		assert_false(run.perspective_stage.is_cloud_effect_enabled(), mode + ": 3D cloud sea off")
		assert_false(_cloud_sea_visible(run), mode + ": paper ground")
		var field := run.liquid_field_or_null()
		assert_not_null(field)
		assert_true(field.is_low_cost_mode(), mode + ": low-cost liquid bullets")
		run.get_parent().queue_free()
		await _frames()
