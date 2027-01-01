extends GutTest

const SandboxUI = preload("res://scripts/infinite_firepower/if_sandbox_ui.gd")
const RangeRing = preload("res://scripts/infinite_firepower/if_sandbox_range_ring.gd")


func _make_catalog() -> InfiniteFirepowerCatalog:
	var cat := InfiniteFirepowerCatalog.new()
	assert_true(cat.reload(), "catalog loads all 95 items")
	assert_eq(cat.item_order.size(), 95, "catalog has 95 items")
	return cat


func test_sandbox_loads_95_cards_filters_categories_rework23_and_search() -> void:
	var cat := _make_catalog()
	var ui := SandboxUI.new()
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.size = Vector2(720, 1280)
	add_child_autofree(ui)
	ui.set_catalog(cat)

	assert_eq(ui.get_visible_card_ids().size(), 95, "all 95 cards visible initially")

	ui.set_category("carrier", true)
	assert_eq(ui.get_visible_card_ids().size(), 8, "carrier category shows 8 cards")

	ui.set_category("hook", true)
	assert_eq(ui.get_visible_card_ids().size(), 14, "hook category shows 14 cards")

	ui.set_rework_only(true)
	assert_eq(ui.get_visible_card_ids().size(), 23, "rework_23 filter shows exact 23 reworked cards")

	ui.set_rework_only(false)
	ui.set_category("all", true)
	ui.set_search_text("螺旋")
	var spiral_hits := ui.get_visible_card_ids()
	assert_true(spiral_hits.has("geo_spiral"), "keyword search finds geo_spiral")
	assert_lt(spiral_hits.size(), 20, "keyword search narrows card list")

	ui.set_search_text("")
	assert_eq(ui.get_visible_card_ids().size(), 95, "clearing search restores all 95 cards")


func test_sandbox_dual_orientation_and_drawer_spring_settles_to_idle() -> void:
	var cat := _make_catalog()
	var ui := SandboxUI.new()
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.size = Vector2(720, 1280)
	add_child_autofree(ui)
	ui.set_catalog(cat)

	assert_false(ui.is_landscape(), "720x1280 is portrait")
	ui.set_drawer_open(true, false)
	assert_true(ui.is_processing(), "drawer spring wakes _process")
	for _i in range(90):
		ui.step_motion(1.0 / 60.0)
	assert_true(ui.is_motion_idle(), "drawer spring settles cleanly to idle (zero perf leak)")

	# Switch to landscape: drawer docks on right
	ui.size = Vector2(1280, 720)
	ui._layout_all()
	assert_true(ui.is_landscape(), "1280x720 is landscape")
	var drawer: Control = ui.get_node("SandboxDrawer")
	assert_gt(drawer.position.x, 500.0, "landscape drawer docks on the right half")


func test_sandbox_slots_badges_fly_in_wave_shuffle_and_idle_cleanup() -> void:
	var cat := _make_catalog()
	var ui := SandboxUI.new()
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.size = Vector2(720, 1280)
	add_child_autofree(ui)
	ui.set_catalog(cat)
	ui.set_drawer_open(true, true)

	# Stack same card in slots 0 and 3 -> badge should show "#1,#4"
	ui.set_slots(["car_lob", "hook_pulse", "geo_spiral", "car_lob"], "高抛弹 -> 脉冲 -> 螺旋 -> 高抛弹", false)
	var lob_cell: Control = ui._card_cells["car_lob"]
	assert_eq(str(lob_cell.get("slot_badge_text")), "#1,#4", "stacked card shows both slot numbers")

	# Trigger fly-in + wave shuffle + telemetry update
	ui.play_card_fly_to_slot("geo_spiral", 2)
	ui.play_slots_wave_shuffle()
	ui.set_telemetry(120.0, 14800.0, 28, 30)
	assert_eq(ui._fps_label.text, "FPS 120")
	assert_eq(ui._dps_label.text, "DPS 14.8k")
	assert_eq(ui._count_label.text, "弹 28 · 怪 30")

	for _i in range(90):
		ui.step_motion(1.0 / 60.0)
	assert_true(ui.is_motion_idle(), "all fly/pulse/wave/badge/logic animations settle to idle")


func test_sandbox_380px_range_ring_breathing_and_rotation() -> void:
	var ring := RangeRing.new()
	add_child_autofree(ring)
	ring.set_screen_center_override(Vector2(360.0, 640.0), true)
	assert_almost_eq(ring.range_radius_px, 380.0, 0.01, "default targeting ring radius is 380px")
	var r0 := ring.get_current_breathing_radius()
	ring.step_animation(0.5)
	var r1 := ring.get_current_breathing_radius()
	assert_ne(r0, r1, "range ring breathes gently over time")
	assert_lte(absf(r1 - 380.0), RangeRing.BREATH_AMPLITUDE_PX + 0.01, "breathing stays within amplitude")
