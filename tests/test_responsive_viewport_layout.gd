extends GutTest

const IFUI = preload("res://scripts/infinite_firepower/if_ui.gd")
const IFCatalog = preload("res://scripts/infinite_firepower/if_catalog.gd")
const IFRuntime = preload("res://scripts/infinite_firepower/if_shaker_runtime.gd")
const Stage3D = preload("res://scripts/visuals/perspective_stage_3d.gd")


func after_each() -> void:
	ViewportLayout.clear_debug_safe_area_insets()


func _make_vp(sz: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = sz
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child_autofree(vp)
	return vp


func test_project_godot_uses_expand_and_cover_splash() -> void:
	var txt := FileAccess.get_file_as_string("res://project.godot")
	assert_true(txt.contains('window/stretch/mode="canvas_items"'), "stretch/mode should stay canvas_items")
	assert_true(txt.contains('window/stretch/aspect="expand"'), "stretch/aspect should be expand")
	assert_true(txt.contains("window/size/viewport_width=720"), "base viewport_width should remain 720")
	assert_true(txt.contains("window/size/viewport_height=1280"), "base viewport_height should remain 1280")
	assert_true(txt.contains("boot_splash/stretch_mode=4"), "boot_splash/stretch_mode should be 4 (Cover)")


func test_android_export_preset_enables_immersive_and_edge_to_edge() -> void:
	var txt := FileAccess.get_file_as_string("res://export_presets.cfg")
	var idx := txt.find("[preset.1.options]")
	assert_true(idx >= 0, "Android [preset.1.options] section must exist")
	var android_section := txt.substr(idx)
	assert_true(android_section.contains("screen/immersive_mode=true"), "Android preset must enable screen/immersive_mode=true")
	assert_true(android_section.contains("screen/edge_to_edge=true"), "Android preset must enable screen/edge_to_edge=true")


func test_web_shell_has_viewport_fit_cover_and_full_bleed_loader() -> void:
	var html := FileAccess.get_file_as_string("res://web/meowjito_shell.html")
	assert_true(html.contains("viewport-fit=cover"), "web shell must declare viewport-fit=cover")
	assert_true(html.contains("100dvh"), "web shell must use 100dvh full-bleed height")
	assert_true(html.contains("100vw"), "web shell must use 100vw full-bleed width")
	assert_true(html.contains("syncLoaderSize"), "web loader must dynamically resize to any aspect ratio")
	assert_true(html.contains("env(safe-area-inset-bottom)"), "clear-cache button should respect safe-area-inset-bottom")


func test_safe_area_physical_to_logical_conversion() -> void:
	# 20:9 phone: 1080x2400 physical -> 720x1600 logical, notch top=120px, gesture bottom=72px
	var insets := ViewportLayout.compute_safe_area_insets(
		Rect2i(0, 120, 1080, 2208),
		Vector2i(1080, 2400),
		Vector2(720.0, 1600.0)
	)
	assert_almost_eq(float(insets["top"]), 80.0, 0.01)
	assert_almost_eq(float(insets["bottom"]), 48.0, 0.01)
	assert_almost_eq(float(insets["left"]), 0.0, 0.01)
	assert_almost_eq(float(insets["right"]), 0.0, 0.01)

	# Landscape with left cutout + bottom bar: 2400x1080 -> 1280x576
	var land := ViewportLayout.compute_safe_area_insets(
		Rect2i(120, 0, 2280, 1020),
		Vector2i(2400, 1080),
		Vector2(1280.0, 576.0)
	)
	assert_almost_eq(float(land["left"]), 64.0, 0.01)
	assert_almost_eq(float(land["bottom"]), 32.0, 0.01)
	assert_almost_eq(float(land["top"]), 0.0, 0.01)
	assert_almost_eq(float(land["right"]), 0.0, 0.01)

	# Invalid / headless zero fallback
	var zero := ViewportLayout.compute_safe_area_insets(Rect2i(0, 0, 0, 0), Vector2i(0, 0), Vector2(720, 1280))
	assert_eq(float(zero["top"]), 0.0)
	assert_eq(float(zero["bottom"]), 0.0)
	assert_eq(float(zero["left"]), 0.0)
	assert_eq(float(zero["right"]), 0.0)


func test_clamped_modal_and_hud_band_math() -> void:
	var safe_land := Rect2(Vector2(40, 0), Vector2(1200, 720))
	var band := ViewportLayout.centered_band_x(safe_land, ViewportLayout.MAX_HUD_WIDTH, 18.0)
	assert_almost_eq(band.y - band.x, ViewportLayout.MAX_HUD_WIDTH, 0.01)
	assert_true(band.x >= safe_land.position.x and band.y <= safe_land.end.x)

	var modal := ViewportLayout.clamped_modal_rect(safe_land, Vector2(672, 1120), Vector2(18, 18))
	assert_true(modal.size.y <= 720.0 - 36.0 + 0.01, "modal height must clamp on 16:9 landscape")
	assert_true(modal.position.y >= safe_land.position.y)
	assert_true(modal.end.y <= safe_land.end.y)


func test_if_ui_hud_and_level_up_modal_adapt_across_aspects() -> void:
	var vp := _make_vp(Vector2i(720, 1280))
	var cat := IFCatalog.new()
	var rt := IFRuntime.new()
	rt.setup(cat)
	var ui := IFUI.new()
	vp.add_child(ui)
	ui.setup(cat, rt)
	await get_tree().process_frame

	var choices: Array[String] = []
	for id in cat.items.keys():
		choices.append(id)
		if choices.size() == 3:
			break
	ui.open_level_up_choices(2, choices)

	var cases := [
		{"name": "20:9_notched", "size": Vector2i(720, 1600), "top": 72.0, "bottom": 48.0, "left": 0.0, "right": 0.0},
		{"name": "16:9_base", "size": Vector2i(720, 1280), "top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0},
		{"name": "4:3_tablet", "size": Vector2i(960, 1280), "top": 24.0, "bottom": 20.0, "left": 0.0, "right": 0.0},
		{"name": "16:9_landscape", "size": Vector2i(1280, 720), "top": 0.0, "bottom": 0.0, "left": 48.0, "right": 48.0},
	]
	for c in cases:
		ViewportLayout.set_debug_safe_area_insets(c["top"], c["bottom"], c["left"], c["right"])
		vp.size = c["size"]
		ui.call("_on_viewport_resized")
		await get_tree().process_frame
		var hud := ui.get_hud_root()
		assert_true(hud.offset_top >= float(c["top"]), "%s: HUD must respect safe_top" % c["name"])
		assert_true(hud.offset_left >= float(c["left"]), "%s: HUD must respect safe_left" % c["name"])
		assert_true(hud.offset_right <= float((c["size"] as Vector2i).x) - float(c["right"]) + 0.5, "%s: HUD must respect safe_right" % c["name"])
		assert_true((hud.offset_right - hud.offset_left) <= ViewportLayout.MAX_HUD_WIDTH + 1.0, "%s: HUD width must clamp" % c["name"])

		var overlay := ui.get_node("InfiniteFirepowerRoot/LevelUpOverlay") as Control
		var cards_box := overlay.get_node("LevelUpCards") as Control
		var prev_right := -1.0
		for child in cards_box.get_children():
			if child is IFLevelUpTicketCard and child.visible:
				var card := child as IFLevelUpTicketCard
				var left_x := card.position.x
				var right_x := left_x + card.size.x * card.scale.x
				assert_true(left_x >= float(c["left"]) - 1.0, "%s: card left inside safe_left" % c["name"])
				assert_true(right_x <= float((c["size"] as Vector2i).x) - float(c["right"]) + 1.0, "%s: card right inside safe_right" % c["name"])
				assert_true(left_x >= prev_right - 0.5, "%s: cards must not overlap horizontally" % c["name"])
				prev_right = right_x

	ui.close_level_up_choices()
	ui.set_backpack_open(true)
	ViewportLayout.set_debug_safe_area_insets(72.0, 48.0, 0.0, 0.0)
	vp.size = Vector2i(960, 1280)
	ui.call("_on_viewport_resized")
	await get_tree().process_frame
	var bag_panel := ui.get_node("InfiniteFirepowerRoot/InfiniteBackpackOverlay/BackpackPanel") as Control
	var bag_rect := bag_panel.get_rect()
	assert_true(bag_rect.position.y >= 72.0 - 0.5, "Backpack must respect safe_top")
	assert_true(bag_rect.end.y <= 1280.0 - 48.0 + 0.5, "Backpack must respect safe_bottom")
	assert_true(bag_rect.size.x <= ViewportLayout.MAX_MODAL_WIDTH + 1.0, "Backpack width must clamp on 4:3")


func test_settings_ui_and_hot_patcher_never_overflow_landscape() -> void:
	var vp := _make_vp(Vector2i(1280, 720))
	ViewportLayout.set_debug_safe_area_insets(0.0, 24.0, 40.0, 40.0)
	var settings := SettingsUI.new()
	vp.add_child(settings)
	var patcher := HotPatcher.new()
	vp.add_child(patcher)
	await get_tree().process_frame
	settings.call("_layout_responsive")
	patcher.call("_layout_dialog")

	var s_panel := settings.get_node("SettingsPanel/Box") as Control
	assert_true(s_panel.offset_top >= 0.0, "Settings panel top must not overflow 1280x720")
	assert_true(s_panel.offset_bottom <= 720.0 - 24.0 + 0.5, "Settings panel bottom must respect safe_bottom")
	assert_true(s_panel.offset_left >= 40.0, "Settings panel left must respect safe_left")
	assert_true(s_panel.offset_right <= 1280.0 - 40.0 + 0.5, "Settings panel right must respect safe_right")

	var hp_panel := patcher.get_node("HotPatchRoot/HotPatchDialogPanel") as Control
	assert_true(hp_panel.offset_top >= 0.0 and hp_panel.offset_bottom <= 720.0 - 24.0 + 0.5, "HotPatcher dialog must fit 1280x720")


func test_perspective_stage_3d_subviewport_resizes_and_adjusts_fov() -> void:
	var vp := _make_vp(Vector2i(720, 1280))
	var stage := Stage3D.new()
	vp.add_child(stage)
	await get_tree().process_frame
	var sub_vp := stage.get("_viewport") as SubViewport
	var cam := stage.get("_camera_3d") as Camera3D
	var q_scale := float(stage.get("_quality_scale_3d"))
	var max_edge := int(GameSettings.get_quality_profile().get("max_3d_long_edge", 1280))

	vp.size = Vector2i(720, 1600)
	stage.call("_sync_viewport_size")
	var scale_720 := minf(q_scale, float(max_edge) / 1600.0)
	assert_eq(sub_vp.size, Vector2i(int(round(720.0 * scale_720)), int(round(1600.0 * scale_720))), "SubViewport should resize to 20:9")
	assert_true(cam.fov > Stage3D.CAMERA_FOV + 1.0, "Tall 20:9 should widen vertical FOV to preserve horizontal framing")

	vp.size = Vector2i(960, 1280)
	stage.call("_sync_viewport_size")
	var scale_960 := minf(q_scale, float(max_edge) / 1280.0)
	assert_eq(sub_vp.size, Vector2i(int(round(960.0 * scale_960)), int(round(1280.0 * scale_960))), "SubViewport should resize to 4:3")
	assert_almost_eq(cam.fov, Stage3D.CAMERA_FOV, 0.01, "4:3 should keep base vertical FOV")

	vp.size = Vector2i(1280, 720)
	stage.call("_sync_viewport_size")
	var scale_1280 := minf(q_scale, float(max_edge) / 1280.0)
	assert_eq(sub_vp.size, Vector2i(int(round(1280.0 * scale_1280)), int(round(720.0 * scale_1280))), "SubViewport should resize to 16:9 landscape")
	assert_almost_eq(cam.fov, Stage3D.CAMERA_FOV, 0.01, "16:9 landscape should keep base vertical FOV")

	var prev_path := GameSettings.path_override
	var prev_quality := GameSettings.get_quality()
	GameSettings.path_override = "user://test_responsive_viewport_quality.cfg"
	GameSettings.reload_quality()
	for tier in [["high", 1280], ["standard", 960], ["smooth", 720]]:
		GameSettings.set_quality(str(tier[0]))
		stage.call("_apply_quality_profile")
		vp.size = Vector2i(2160, 3840)
		stage.call("_sync_viewport_size")
		assert_eq(sub_vp.size.y, int(tier[1]), "%s quality caps 3D SubViewport long edge" % str(tier[0]))
		assert_almost_eq(float(sub_vp.size.x) / float(sub_vp.size.y), 2160.0 / 3840.0, 0.002)
	GameSettings.set_quality(prev_quality)
	GameSettings.path_override = prev_path
	GameSettings.reload_quality()


func test_boot_loading_overlay_adapts_to_arbitrary_aspect_ratios() -> void:
	var vp := _make_vp(Vector2i(720, 1600))
	var overlay := BootLoadingOverlay.new()
	vp.add_child(overlay)
	await get_tree().process_frame
	var wall := overlay.get_node("TiltedIconWall") as Control
	assert_eq(wall.size, Vector2(720.0, 1600.0), "BootLoadingOverlay wall should fill 20:9")
	overlay._process(0.1)

	vp.size = Vector2i(1280, 720)
	await get_tree().process_frame
	assert_eq(wall.size, Vector2(1280.0, 720.0), "BootLoadingOverlay wall should fill 16:9 landscape")
	overlay._process(0.1)
	overlay.dismiss()
