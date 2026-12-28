extends GutTest

## 设置按钮 + 设置面板 + 云效果开关 + 持久化。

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


func _cloud_rects(run: CombatRun) -> Array:
	return [
		run.cloud_ground.get_node_or_null("CloudBack"),
		run.cloud_ground.get_node_or_null("CloudFront"),
	]


func test_settings_button_opens_and_closes_panel() -> void:
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var ui := run.settings_ui
	assert_not_null(ui, "SettingsUI should be mounted")
	var btn := ui.settings_button()
	assert_not_null(btn)
	assert_eq(btn.text, "设置")
	assert_true(btn.is_visible_in_tree())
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


func test_cloud_effect_default_off_and_toggle_shows_clouds() -> void:
	var run := _main_run()
	await _frames()
	var rects := _cloud_rects(run)
	assert_not_null(rects[0])
	assert_not_null(rects[1])
	assert_false(run.cloud_ground.is_cloud_effect_enabled(), "default off")
	assert_false(run.settings_ui.cloud_effect_enabled())
	assert_false(rects[0].visible)
	assert_false(rects[1].visible)
	var floor_rect := run.cloud_ground.floor_layer_or_null()
	assert_not_null(floor_rect, "floor base exists under the clouds")
	assert_true(floor_rect.visible, "floor stays visible when clouds are off")

	run.settings_ui.open_panel()
	var toggle := run.settings_ui.find_child("CloudEffectToggle", true, false) as Button
	assert_not_null(toggle)
	assert_eq(toggle.text, "关")
	toggle.pressed.emit()
	await _frames()
	assert_eq(toggle.text, "开")
	assert_true(run.cloud_ground.is_cloud_effect_enabled())
	assert_true(rects[0].visible, "CloudBack shown")
	assert_true(rects[1].visible, "CloudFront shown")

	toggle.pressed.emit()
	await _frames()
	assert_eq(toggle.text, "关")
	assert_false(run.cloud_ground.is_cloud_effect_enabled())
	assert_false(rects[0].visible, "CloudBack hidden again")
	assert_false(rects[1].visible, "CloudFront hidden again")
	run.settings_ui.close_panel()


func test_cloud_setting_persists_and_reloads() -> void:
	assert_false(GameSettings.load_cloud_effect(), "missing file -> default false")
	var run := _main_run()
	await _frames()
	run.settings_ui.open_panel()
	var toggle := run.settings_ui.find_child("CloudEffectToggle", true, false) as Button
	toggle.pressed.emit()
	await _frames()
	assert_true(FileAccess.file_exists(TEST_CFG), "toggle writes the config")
	assert_true(GameSettings.load_cloud_effect(), "saved as on")
	run.settings_ui.close_panel()
	run.get_parent().queue_free()
	await _frames()

	var run2 := _main_run()
	await _frames()
	assert_true(run2.settings_ui.cloud_effect_enabled(), "new run loads saved on")
	assert_true(run2.cloud_ground.is_cloud_effect_enabled())
	var rects := _cloud_rects(run2)
	assert_true(rects[0].visible)
	assert_true(rects[1].visible)

	run2.settings_ui.open_panel()
	var toggle2 := run2.settings_ui.find_child("CloudEffectToggle", true, false) as Button
	toggle2.pressed.emit()
	await _frames()
	assert_false(GameSettings.load_cloud_effect(), "saved as off")
	assert_false(rects[0].visible)


func test_save_keeps_other_settings_keys() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("effects", "future_option", 7)
	cfg.save(TEST_CFG)
	GameSettings.save_cloud_effect(false)
	var back := ConfigFile.new()
	assert_eq(back.load(TEST_CFG), OK)
	assert_eq(int(back.get_value("effects", "future_option", 0)), 7)
	assert_false(bool(back.get_value("effects", "cloud_effect", true)))


func test_settings_button_not_covered_by_open_backpack() -> void:
	var run := _main_run()
	await _frames(5)
	run.toggle_backpack_panel()
	await _frames(40)
	var panel := run.find_child("BackpackPanel", true, false) as Control
	assert_not_null(panel)
	var r := run.settings_ui.settings_button().get_global_rect()
	assert_false(r.intersects(panel.get_global_rect()), "open backpack drawer does not cover 设置")


func _cloud_sea_visible(run: CombatRun) -> bool:
	var root := run.perspective_stage.find_child("Clouds3D", true, false) as Node3D
	return root != null and root.visible


func _check_cloud_toggle_drives_3d_sea(run: CombatRun, mode: String) -> void:
	var stage := run.perspective_stage
	assert_not_null(stage, mode + ": stage exists")
	var toggle := run.settings_ui.find_child("CloudEffectToggle", true, false) as Button
	assert_not_null(toggle)
	assert_false(_cloud_sea_visible(run), mode + ": default paper ground, 3D cloud sea hidden")
	run.settings_ui.open_panel()
	toggle.pressed.emit()
	await _frames(3)
	assert_true(stage.is_cloud_effect_enabled(), mode + ": stage cloud effect on")
	assert_true(_cloud_sea_visible(run), mode + ": turning 云效果 ON shows the 3D cloud sea")
	assert_gt(stage.visible_cloud_count(), 0, mode + ": 3D clouds populated")
	toggle.pressed.emit()
	await _frames(3)
	assert_false(stage.is_cloud_effect_enabled(), mode + ": stage cloud effect off")
	assert_false(_cloud_sea_visible(run), mode + ": turning it OFF hides the 3D cloud sea again")
	run.settings_ui.close_panel()


func test_cloud_effect_toggle_actually_shows_3d_cloud_sea_in_if_and_sandbox() -> void:
	var run := _main_run()
	await _frames(4)
	await _check_cloud_toggle_drives_3d_sea(run, "infinite firepower")
	run.enter_sandbox()
	await _frames(4)
	await _check_cloud_toggle_drives_3d_sea(run, "sandbox")
