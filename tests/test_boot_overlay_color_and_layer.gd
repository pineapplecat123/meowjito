extends GutTest

## 启动加载页：95 图标墙颜色（纯黑图标叠白底应为 #A8A8A8）+ 层级高于设置按钮（SettingsUI layer 30）。


func test_icon_atlas_pixels_are_pure_black_with_alpha() -> void:
	var tex := load(BootLoadingOverlay.ATLAS_PATH) as Texture2D
	assert_not_null(tex, "icons_95_atlas.png loads")
	var img := tex.get_image()
	assert_not_null(img, "atlas image readable")
	var opaque := 0
	var non_black := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			if c.a > 0.5:
				opaque += 1
				if c.r > 0.02 or c.g > 0.02 or c.b > 0.02:
					non_black += 1
	assert_gt(opaque, 1000, "atlas has opaque icon pixels")
	assert_eq(non_black, 0, "opaque icon pixels are pure black, so tint must use alpha blending")


func test_icon_color_blends_to_a8a8a8_on_white_paper() -> void:
	var icon := BootLoadingOverlay.COLOR_ICON
	var paper := BootLoadingOverlay.COLOR_PAPER
	assert_almost_eq(icon.r, 0.0, 0.001, "icon modulate rgb is black")
	assert_almost_eq(icon.a, 0.3412, 0.0005, "icon alpha 0.3412")
	var outs: Array[float] = [
		icon.r * icon.a + paper.r * (1.0 - icon.a),
		icon.g * icon.a + paper.g * (1.0 - icon.a),
		icon.b * icon.a + paper.b * (1.0 - icon.a),
	]
	for out in outs:
		assert_eq(int(round(out * 255.0)), 0xA8, "blended channel equals 0xA8")
	assert_almost_eq(BootLoadingOverlay.COLOR_LOCKED.a, 1.0, 0.0001, "locked highlight stays fully opaque black")
	assert_almost_eq(BootLoadingOverlay.COLOR_LOCKED.r, 0.0, 0.0001)


func test_boot_overlay_layer_is_above_settings_and_below_hot_patcher() -> void:
	var overlay := BootLoadingOverlay.new()
	add_child_autofree(overlay)
	var settings: CanvasLayer = (load("res://scripts/ui/settings_ui.gd") as Script).new()
	add_child_autofree(settings)
	var patcher := HotPatcher.new()
	add_child_autofree(patcher)
	await get_tree().process_frame
	assert_gt(overlay.layer, settings.layer, "BootLoadingOverlay draws above SettingsUI button during boot")
	assert_lt(overlay.layer, patcher.layer, "HotPatcher update dialog stays above boot overlay")
