extends GutTest

## 设置面板「常规」页「高级子弹」开关：默认关（低开销液体弹）、实时切换渲染器、持久化、UI 控件。

const TEST_CFG := "user://test_settings_advanced_liquid_tmp.cfg"
const DT := 0.016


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


func _spawn(run: CombatRun, i: int) -> Bullet:
	var b := Bullet.new()
	var pos := Vector2(200 + i * 60, 520)
	b.setup(pos, Vector2.RIGHT.rotated(float(i) * 0.4), 500.0, 1.0, 30.0, 14.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	run._bullets.add_child(b)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", pos)
	b.set_meta("liquid_speed_override", 500.0)
	b.velocity = Vector2.RIGHT.rotated(float(i) * 0.4) * 500.0
	return b


func _mm_visible_count(mmi: MultiMeshInstance2D) -> int:
	if mmi == null or not is_instance_valid(mmi) or not mmi.visible:
		return 0
	return mmi.multimesh.visible_instance_count


func _assert_low_cost_active(field: BulletLiquidField, msg: String) -> void:
	assert_true(field.is_low_cost_mode(), msg + ": low_cost_mode")
	assert_not_null(field._lc, msg + ": low-cost renderer exists")
	if field._lc == null:
		return
	var drawn := _mm_visible_count(field._lc.mm_2d) + _mm_visible_count(field._lc.mm_ov)
	assert_gt(drawn, 0, msg + ": sprite batch draws bullets")
	if field._rect != null:
		assert_false(field._rect.visible, msg + ": 2D metaball rect hidden")
	if field._ov_rect != null:
		assert_false(field._ov_rect.visible, msg + ": overlay metaball rect hidden")
	assert_eq(field.soft_blob_count(), 0, msg + ": no soft blobs")


func _assert_full_active(field: BulletLiquidField, msg: String) -> void:
	assert_false(field.is_low_cost_mode(), msg + ": full mode")
	if field._lc != null:
		assert_eq(_mm_visible_count(field._lc.mm_2d), 0, msg + ": low-cost 2D batch hidden/cleared")
		assert_eq(_mm_visible_count(field._lc.mm_ov), 0, msg + ": low-cost overlay batch hidden/cleared")
		assert_eq(field._lc.last_items_2d.size(), 0, msg + ": no stale 2D sprite items")
		assert_eq(field._lc.last_items_ov.size(), 0, msg + ": no stale overlay sprite items")
	var metaball_on := (field._rect != null and field._rect.visible) or (field._ov_rect != null and field._ov_rect.visible)
	assert_true(metaball_on, msg + ": metaball rect visible in full mode")
	assert_gt(field.soft_blob_count(), 0, msg + ": soft blobs rebuilt")


func test_default_is_off_and_gameplay_uses_low_cost() -> void:
	assert_false(GameSettings.load_advanced_liquid_fx(), "missing file -> advanced liquid off")
	var run := _main_run()
	assert_not_null(run)
	await _frames()
	var field := run.liquid_field_or_null()
	assert_not_null(field)
	assert_true(field.is_low_cost_mode(), "default gameplay uses low-cost liquid bullets")
	assert_false(run.settings_ui.advanced_liquid_fx_enabled(), "settings UI shows advanced liquid off")
	var toggle := run.settings_ui.find_child("AdvancedLiquidToggle", true, false) as Button
	assert_not_null(toggle)
	assert_eq(toggle.text, "关")


func test_settings_ui_toggle_exists_and_shows_label() -> void:
	var run := _main_run()
	await _frames()
	var ui := run.settings_ui
	ui.open_panel()
	await _frames()
	var label := ui.find_child("AdvancedLiquidLabel", true, false) as Label
	assert_not_null(label, "label exists")
	assert_eq(label.text, "高级子弹")
	var toggle := ui.find_child("AdvancedLiquidToggle", true, false) as Button
	assert_not_null(toggle, "toggle exists")
	assert_eq(toggle, ui.advanced_liquid_toggle())
	# Same row layout as the cloud toggle.
	var cloud := ui.find_child("CloudEffectToggle", true, false) as Button
	assert_eq(toggle.custom_minimum_size, cloud.custom_minimum_size)
	assert_gt(toggle.get_global_rect().position.y, cloud.get_global_rect().position.y, "placed below 云效果")
	var box := ui.find_child("Box", true, false) as Control
	assert_true(box.get_global_rect().encloses(toggle.get_global_rect()), "toggle inside panel")
	assert_true(box.get_global_rect().encloses(label.get_global_rect()), "label inside panel")
	var close := ui.find_child("CloseSettingsButton", true, false) as Control
	assert_false(toggle.get_global_rect().intersects(close.get_global_rect()), "no overlap with 关闭")


func test_toggle_switches_renderer_live_and_cleanly() -> void:
	var run := _main_run()
	await _frames()
	var field := run.liquid_field_or_null()
	for i in 8:
		_spawn(run, i)
	await _frames(4)
	_assert_low_cost_active(field, "start")

	run.settings_ui.open_panel()
	var toggle := run.settings_ui.find_child("AdvancedLiquidToggle", true, false) as Button
	# ON -> full soft-body / metaball renderer, immediately.
	toggle.pressed.emit()
	assert_true(run.settings_ui.advanced_liquid_fx_enabled())
	assert_eq(toggle.text, "开")
	assert_false(field.is_low_cost_mode(), "turning ON switches to full mode immediately")
	if field._lc != null:
		assert_eq(_mm_visible_count(field._lc.mm_2d), 0, "low-cost batch hidden right at switch")
		assert_eq(_mm_visible_count(field._lc.mm_ov), 0, "low-cost overlay batch hidden right at switch")
	run.settings_ui.close_panel()
	await _frames(6)
	_assert_full_active(field, "advanced on")

	# OFF -> low-cost renderer, immediately, no leftover metaball / blobs.
	run.settings_ui.open_panel()
	toggle.pressed.emit()
	assert_false(run.settings_ui.advanced_liquid_fx_enabled())
	assert_eq(toggle.text, "关")
	assert_true(field.is_low_cost_mode(), "turning OFF switches to low-cost immediately")
	if field._rect != null:
		assert_false(field._rect.visible, "metaball rect hidden right at switch")
	if field._ov_rect != null:
		assert_false(field._ov_rect.visible, "overlay metaball rect hidden right at switch")
	assert_eq(field.soft_blob_count(), 0, "soft blobs dropped right at switch")
	run.settings_ui.close_panel()
	await _frames(6)
	_assert_low_cost_active(field, "advanced off again")

	# Back ON once more to make sure repeated switching stays clean.
	run.settings_ui.open_panel()
	toggle.pressed.emit()
	run.settings_ui.close_panel()
	await _frames(6)
	_assert_full_active(field, "advanced on again")


func test_persistence_roundtrip_and_new_runs_read_saved_setting() -> void:
	var run := _main_run()
	await _frames()
	run.settings_ui.open_panel()
	var toggle := run.settings_ui.find_child("AdvancedLiquidToggle", true, false) as Button
	toggle.pressed.emit()
	await _frames()
	assert_true(FileAccess.file_exists(TEST_CFG), "toggle writes the config")
	assert_true(GameSettings.load_advanced_liquid_fx(), "saved as on")
	assert_false(GameSettings.load_cloud_effect(), "cloud setting untouched (still default off)")
	run.settings_ui.close_panel()
	run.get_parent().queue_free()
	await _frames()

	var run2 := _main_run()
	await _frames()
	assert_true(run2.settings_ui.advanced_liquid_fx_enabled(), "new run UI reflects saved on")
	assert_false(run2.liquid_field_or_null().is_low_cost_mode(), "new run uses full liquid when saved on")
	var toggle2 := run2.settings_ui.find_child("AdvancedLiquidToggle", true, false) as Button
	assert_eq(toggle2.text, "开")

	run2.settings_ui.open_panel()
	toggle2.pressed.emit()
	await _frames()
	assert_false(GameSettings.load_advanced_liquid_fx(), "saved as off")
	assert_true(run2.liquid_field_or_null().is_low_cost_mode())
	run2.settings_ui.close_panel()
	run2.get_parent().queue_free()
	await _frames()

	var run3 := _main_run()
	await _frames()
	assert_false(run3.settings_ui.advanced_liquid_fx_enabled(), "new run UI reflects saved off")
	assert_true(run3.liquid_field_or_null().is_low_cost_mode(), "new run uses low-cost when saved off")


func test_settings_keys_do_not_clobber_each_other() -> void:
	GameSettings.save_advanced_liquid_fx(true)
	GameSettings.save_cloud_effect(false)
	assert_true(GameSettings.load_advanced_liquid_fx(), "saving cloud keeps advanced liquid")
	assert_false(GameSettings.load_cloud_effect())
	GameSettings.save_advanced_liquid_fx(false)
	assert_false(GameSettings.load_cloud_effect(), "saving advanced liquid keeps cloud")
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(TEST_CFG), OK)
	assert_false(bool(cfg.get_value("effects", "advanced_liquid_fx", true)))


func test_toggle_works_in_infinite_firepower_and_sandbox_modes() -> void:
	var run := _main_run()
	await _frames()
	var field := run.liquid_field_or_null()
	var toggle := run.settings_ui.find_child("AdvancedLiquidToggle", true, false) as Button
	assert_not_null(toggle)

	run.enter_infinite_firepower()
	await _frames()
	assert_true(run.infinite_firepower_mode, "in infinite firepower")
	assert_true(field.is_low_cost_mode(), "IF default low-cost")
	toggle.pressed.emit()
	assert_false(field.is_low_cost_mode(), "IF: advanced bullets on switches to metaball")
	toggle.pressed.emit()
	assert_true(field.is_low_cost_mode(), "IF: advanced bullets off restores low-cost")

	run.enter_sandbox()
	await _frames()
	assert_true(run.sandbox_mode, "in sandbox")
	toggle.pressed.emit()
	assert_false(field.is_low_cost_mode(), "sandbox: advanced bullets on switches to metaball")
	toggle.pressed.emit()
	assert_true(field.is_low_cost_mode(), "sandbox: advanced bullets off restores low-cost")

	if run.has_method("enter_classic_mode"):
		run.enter_classic_mode()
		await _frames()
		toggle.pressed.emit()
		assert_false(field.is_low_cost_mode(), "classic: advanced bullets on switches to metaball")
		toggle.pressed.emit()
		assert_true(field.is_low_cost_mode(), "classic: advanced bullets off restores low-cost")
