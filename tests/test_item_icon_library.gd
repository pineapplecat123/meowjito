extends GutTest

## Verify all 95 approved item icons (ink + white) load cleanly and level-up cards render Nearest icons.


func test_all_95_catalog_items_have_ink_and_white_icons() -> void:
	var catalog := InfiniteFirepowerCatalog.new()
	catalog.reload()
	var ids: Array = catalog.items.keys()
	assert_eq(ids.size(), 95, "catalog has 95 items")
	for cid_v in ids:
		var cid := str(cid_v)
		var ink := ItemIconLibrary.get_icon(cid, false)
		var white := ItemIconLibrary.get_icon(cid, true)
		assert_not_null(ink, "ink icon exists for %s" % cid)
		assert_not_null(white, "white icon exists for %s" % cid)
		if ink != null:
			assert_gt(ink.get_size().x, 16.0)
			assert_gt(ink.get_size().y, 16.0)


func test_get_icon_for_bg_and_centered_aspect_rect() -> void:
	var light_tex := ItemIconLibrary.get_icon_for_bg("car_ray", Color.html("#FFFFFF"))
	var dark_tex := ItemIconLibrary.get_icon_for_bg("car_ray", Color.html("#181A1F"))
	assert_eq(light_tex, ItemIconLibrary.get_icon("car_ray", false))
	assert_eq(dark_tex, ItemIconLibrary.get_icon("car_ray", true))
	assert_ne(light_tex, dark_tex)

	var bounds := Rect2(Vector2(10, 20), Vector2(64, 64))
	var dst := ItemIconLibrary.icon_rect_in(bounds, light_tex, 0.14)
	assert_true(bounds.encloses(dst), "padded icon rect fits inside bounds")
	assert_almost_eq(dst.get_center().x, bounds.get_center().x, 0.5)
	assert_almost_eq(dst.get_center().y, bounds.get_center().y, 0.5)


func test_level_up_cards_display_nearest_icons() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(77)
	var picks: Array[String] = ["car_ray", "kin_pinball", "elem_fire"]
	run.if_ui.open_level_up_choices(2, picks)
	assert_true(run.if_ui.level_up_open)
	for slot in run.if_ui._level_up_slots:
		var ir: TextureRect = slot.get("icon_rect", null)
		assert_not_null(ir, "level-up card has IconRect")
		assert_not_null(ir.texture, "level-up card IconRect has texture")
		assert_eq(ir.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
		assert_eq(ir.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)


func test_five_rarity_ticket_cards_enforce_single_base_color_and_inverted_icons() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(78)
	var picks: Array[String] = ["elem_volt", "geo_ring", "fin_super_nuke"]
	run.if_ui.open_level_up_choices(5, picks)
	assert_true(run.if_ui.level_up_open)
	assert_gte(run.if_ui._level_up_overlay.offset_top, 280.0, "top 10-slot HUD stays visible above 3-pick-1 overlay")
	var c0: IFLevelUpTicketCard = run.if_ui._level_up_slots[0]["card"]
	var c1: IFLevelUpTicketCard = run.if_ui._level_up_slots[1]["card"]
	var c2: IFLevelUpTicketCard = run.if_ui._level_up_slots[2]["card"]
	assert_eq(c0.rarity, "common")
	assert_eq(c1.rarity, "epic")
	assert_eq(c2.rarity, "legendary")
	assert_eq(c0.icon_texture, ItemIconLibrary.get_icon("elem_volt", false), "common uses ink icon")
	assert_eq(c1.icon_texture, ItemIconLibrary.get_icon("geo_ring", true), "epic uses inverted white icon")
	assert_eq(c2.icon_texture, ItemIconLibrary.get_icon("fin_super_nuke", true), "legendary uses inverted white icon")
	assert_gt(c0.position.y, c1.position.y, "higher rarity ticket is visually elevated")
	assert_gt(c1.position.y, c2.position.y, "legendary ticket sits highest in stagger")
