extends GutTest

func _make_overlay(width: float = 400.0) -> IFSlotWireOverlay:
	var ov := IFSlotWireOverlay.new()
	ov.size = Vector2(width, 30.0)
	add_child_autofree(ov)
	ov.set_slot_anchors(PackedFloat32Array(), 30.0)
	return ov


func _graph(mains: Array, edges: Array, count: int = 10) -> Dictionary:
	return {"main_slots": mains, "trigger_edges": edges, "slot_count": count}


func _edge(from: int, tos: Array, kind: String = "on_hit") -> Dictionary:
	return {"from_slot": from, "to_slots": tos, "kind": kind, "trigger_id": kind}


func test_graph_parses_main_and_trigger_edges() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph(_graph([0, 1, 2, 4], [_edge(3, [5, 6], "on_hit"), _edge(7, [8], "on_kill")]))
	assert_eq(ov.get_main_slots(), [0, 1, 2, 4] as Array[int])
	var edges := ov.get_trigger_edges()
	assert_eq(edges.size(), 2)
	assert_eq(int(edges[0]["from_slot"]), 3)
	assert_eq(edges[0]["to_slots"], [5, 6])
	assert_eq(str(edges[1]["kind"]), "on_kill")


func test_track_assignment_uses_at_most_two_tracks() -> void:
	var ov := _make_overlay()
	# 0 groups
	ov.set_logic_graph(_graph([0, 1], []))
	assert_eq(ov.get_trigger_tracks().size(), 0)
	# 1 group -> track 0
	ov.set_logic_graph(_graph([0], [_edge(1, [2])]))
	assert_eq(ov.get_trigger_tracks(), [0] as Array[int])
	# 2 overlapping groups -> different tracks
	ov.set_logic_graph(_graph([0], [_edge(1, [5]), _edge(2, [6])]))
	var t2 := ov.get_trigger_tracks()
	assert_eq(t2.size(), 2)
	assert_ne(t2[0], t2[1])
	# 2 non-overlapping groups -> both can stay on track 0
	ov.set_logic_graph(_graph([0], [_edge(0, [2]), _edge(6, [8])]))
	assert_eq(ov.get_trigger_tracks(), [0, 0] as Array[int])
	# 3 overlapping groups -> reuse within 2 tracks, with X nudge
	ov.set_logic_graph(_graph([0], [_edge(1, [6]), _edge(2, [7]), _edge(3, [8])]))
	var t3 := ov.get_trigger_tracks()
	assert_eq(t3.size(), 3)
	var shifted := false
	for e in ov.get_trigger_edges():
		assert_between(int(e["track"]), 0, 1)
		if absf(float(e["x_shift"])) > 0.0:
			shifted = true
	assert_true(shifted, "third overlapping group is nudged on X")
	# 4 groups all overlapping
	ov.set_logic_graph(_graph([], [_edge(0, [9]), _edge(1, [8]), _edge(2, [7]), _edge(3, [6])]))
	for t in ov.get_trigger_tracks():
		assert_between(t, 0, 1)


func test_energize_and_pulses_activate_and_decay() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph(_graph([0, 1, 2, 4], [_edge(3, [5, 6]), _edge(7, [8, 9], "on_kill")]))
	assert_false(ov.is_animating())

	ov.play_shake_energize()
	assert_true(ov.is_energizing())
	assert_between(ov.get_energize_duration(), 0.42, 0.6)
	ov.advance(0.2)
	assert_true(ov.is_energizing())
	ov.advance(0.45)
	assert_false(ov.is_energizing())
	assert_false(ov.is_animating())

	ov.pulse_main_fire()
	assert_gt(ov.get_main_fire_pulse(), 0.9)
	ov.advance(0.08)
	var mid := ov.get_main_fire_pulse()
	assert_between(mid, 0.1, 0.9)
	ov.advance(0.09)
	assert_eq(ov.get_main_fire_pulse(), 0.0)
	assert_false(ov.is_animating())

	ov.pulse_trigger(3)
	assert_gt(ov.get_trigger_pulse(3), 0.9)
	assert_eq(ov.get_trigger_pulse(7), 0.0)
	ov.advance(0.1)
	assert_between(ov.get_trigger_pulse(3), 0.1, 0.9)
	ov.advance(0.13)
	assert_eq(ov.get_trigger_pulse(3), 0.0)
	assert_false(ov.is_animating())

	# Match by kind (with or without on_ prefix)
	ov.pulse_trigger(-1, "kill")
	assert_gt(ov.get_trigger_pulse(7), 0.9)
	assert_eq(ov.get_trigger_pulse(3), 0.0)
	ov.advance(0.3)
	assert_false(ov.is_animating())


func test_empty_single_and_invalid_graphs_are_safe() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph({})
	ov.play_shake_energize()
	ov.pulse_main_fire()
	ov.pulse_trigger(0)
	ov.advance(0.7)
	assert_false(ov.is_animating())

	ov.set_logic_graph(_graph([4], []))
	assert_eq(ov.get_main_slots(), [4] as Array[int])

	ov.set_logic_graph({"main_slots": [-1, 3, 99, "x", 3, 2.0], "trigger_edges": [
		"bad", 5, {"from_slot": 42, "to_slots": [1]}, {"from_slot": 2, "to_slots": [-3, 50, 4, "q"]},
		{"to_slots": [1]}, {"from_slot": 6, "to_slots": 7}], "slot_count": 10})
	assert_eq(ov.get_main_slots(), [3, 2] as Array[int])
	var edges := ov.get_trigger_edges()
	assert_eq(edges.size(), 2)
	assert_eq(edges[0]["to_slots"], [4])
	assert_eq(edges[1]["to_slots"], [7])
	ov.play_shake_energize()
	ov.pulse_trigger(99, "nope")
	ov.advance(1.0)
	assert_false(ov.is_animating())
	await wait_process_frames(2)
	assert_true(is_instance_valid(ov))

	# Zero-size overlay (headless before layout) still resolves anchors.
	var tiny := IFSlotWireOverlay.new()
	add_child_autofree(tiny)
	tiny.set_logic_graph(_graph([0, 9], [_edge(1, [3])]))
	assert_eq(tiny.get_slot_anchor_xs().size() >= 10, true)


func test_slot_holders_convert_to_local_centers() -> void:
	var lane := Control.new()
	lane.position = Vector2(50, 10)
	lane.size = Vector2(400, 30)
	add_child_autofree(lane)
	var ov := IFSlotWireOverlay.new()
	lane.add_child(ov)
	ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var holders: Array = []
	for i in 10:
		var h := Control.new()
		h.position = Vector2(50 + i * 40.0, 40)
		h.size = Vector2(36, 44)
		add_child_autofree(h)
		holders.append(h)
	await wait_process_frames(1)
	ov.set_slot_holders(holders)
	var xs := ov.get_slot_anchor_xs()
	assert_eq(xs.size(), 10)
	assert_almost_eq(xs[0], 18.0, 0.01)
	assert_almost_eq(xs[9], 18.0 + 9 * 40.0, 0.01)
	# Array form through set_slot_anchors also accepts holders.
	ov.set_slot_anchors(holders)
	assert_almost_eq(ov.get_slot_anchor_xs()[1], 58.0, 0.01)


func test_hud_motion_mounts_single_overlay_and_links_events() -> void:
	var motion := IFHudMotion.new()
	add_child_autofree(motion)
	var lane := Control.new()
	lane.size = Vector2(400, 30)
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child_autofree(lane)
	assert_null(motion.get_wire_overlay())
	motion.pulse_main_fire()
	motion.pulse_trigger(1)

	var g := _graph([0, 1, 2], [_edge(3, [4, 5])])
	motion.set_slot_logic_graph(g, lane, [])
	var ov := motion.get_wire_overlay()
	assert_not_null(ov)
	assert_eq(ov.get_parent(), lane)
	assert_eq(ov.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	motion.set_slot_logic_graph(g, lane, [])
	motion.set_slot_logic_graph(g, lane, [])
	await wait_process_frames(1)
	var count := 0
	for c in lane.get_children():
		if c is IFSlotWireOverlay:
			count += 1
	assert_eq(count, 1)
	assert_eq(ov.get_main_slots(), [0, 1, 2] as Array[int])

	motion.play_wire_energize()
	assert_true(ov.is_energizing())
	motion._reveal()
	assert_true(ov.is_energizing())
	ov.advance(0.7)

	motion._on_shot_fired([])
	assert_gt(ov.get_main_fire_pulse(), 0.9)
	ov.advance(0.2)
	motion.pulse_main_fire()
	assert_gt(ov.get_main_fire_pulse(), 0.9)
	ov.advance(0.2)

	motion.pulse_trigger(3)
	assert_gt(ov.get_trigger_pulse(3), 0.9)
	ov.advance(0.3)
	motion._on_hook_triggered("on_hit", [3])
	assert_gt(ov.get_trigger_pulse(3), 0.9)
	ov.advance(0.3)
	assert_false(ov.is_animating())

	# Palette override refreshes overlay colors through refresh_skin.
	var before := IFUITheme.palette_color("accent_primary")
	IFUITheme.set_palette_override({"accent_primary": Color("#1234AB"), "paper": Color("#101010")})
	var after := IFUITheme.palette_color("accent_primary")
	assert_ne(before, after)
	motion.refresh_skin()
	assert_eq(ov._trigger_color(0).to_html(false), ov._ensure_contrast(Color("#1234AB")).to_html(false))
	IFUITheme.clear_palette_override()
	await wait_process_frames(1)


func after_each() -> void:
	IFUITheme.clear_palette_override()


func _finite_points(pts: PackedVector2Array) -> bool:
	for p in pts:
		if not (is_finite(p.x) and is_finite(p.y)):
			return false
	return true


func test_build_rounded_polyline_rounds_right_angle_corners() -> void:
	var raw := PackedVector2Array([Vector2(0, 20), Vector2(0, 0), Vector2(40, 0), Vector2(40, 20)])
	var rounded := IFSlotWireOverlay.build_rounded_polyline(raw, 5.0, 5)
	assert_gt(rounded.size(), raw.size(), "rounded path has arc points")
	assert_eq(rounded[0], raw[0])
	assert_eq(rounded[rounded.size() - 1], raw[raw.size() - 1])
	assert_true(_finite_points(rounded))
	# The sharp corner vertices themselves are cut away.
	assert_false(rounded.has(Vector2(0, 0)))
	assert_false(rounded.has(Vector2(40, 0)))
	# Arc starts ~5px before the corner on each leg.
	assert_true(rounded.has(Vector2(0, 5)))
	assert_true(rounded.has(Vector2(5, 0)))
	for p in rounded:
		assert_between(p.x, -0.01, 40.01)
		assert_between(p.y, -0.01, 20.01)
	# Straight / degenerate inputs stay safe.
	var straight := IFSlotWireOverlay.build_rounded_polyline(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(20, 0)]))
	assert_eq(straight.size(), 3)
	assert_eq(IFSlotWireOverlay.build_rounded_polyline(PackedVector2Array()).size(), 0)
	var with_nan := PackedVector2Array([Vector2(0, 0), Vector2(NAN, 3), Vector2(0, 10), Vector2(10, 10)])
	assert_true(_finite_points(IFSlotWireOverlay.build_rounded_polyline(with_nan)))


func test_build_rounded_polyline_clamps_radius_on_short_edges() -> void:
	# Legs are only 4px: radius must clamp to half (2px) and never overshoot.
	var raw := PackedVector2Array([Vector2(0, 4), Vector2(0, 0), Vector2(4, 0)])
	var rounded := IFSlotWireOverlay.build_rounded_polyline(raw, 5.0, 5)
	assert_true(_finite_points(rounded))
	assert_eq(rounded[0], Vector2(0, 4))
	assert_eq(rounded[rounded.size() - 1], Vector2(4, 0))
	for p in rounded:
		assert_between(p.x, -0.01, 4.01)
		assert_between(p.y, -0.01, 4.01)
	# Tangent points sit at most 2px from the corner.
	assert_true(rounded.has(Vector2(0, 2)))
	assert_true(rounded.has(Vector2(2, 0)))


func test_sample_polyline_segment_follows_path_by_arc_length() -> void:
	var pts := PackedVector2Array([Vector2(0, 10), Vector2(0, 0), Vector2(10, 0)])
	var full := IFSlotWireOverlay.sample_polyline_segment(pts, 0.0, 1.0)
	assert_eq(full[0], Vector2(0, 10))
	assert_eq(full[full.size() - 1], Vector2(10, 0))
	var mid := IFSlotWireOverlay.sample_polyline_segment(pts, 0.25, 0.75)
	assert_almost_eq(mid[0].y, 5.0, 0.01)
	assert_true(mid.has(Vector2(0, 0)), "sub segment keeps the corner vertex")
	assert_almost_eq(mid[mid.size() - 1].x, 5.0, 0.01)
	var swapped := IFSlotWireOverlay.sample_polyline_segment(pts, 0.75, 0.25)
	assert_eq(swapped.size(), mid.size())


func test_activation_spawns_traveling_current_beams_that_advance_and_clear() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph(_graph([0, 1, 2, 4], [_edge(3, [5, 6]), _edge(7, [8, 9], "on_kill")]))
	assert_eq(ov.get_current_pulse_count(), 0)
	assert_true(ov.has_live_wires())

	ov.pulse_main_fire()
	assert_eq(ov.get_current_pulse_count(), 1)
	assert_true(ov.is_animating())
	ov.advance(0.05)
	var p1 := ov.get_current_pulse_progresses()[0]
	assert_gt(p1, 0.0)
	ov.advance(0.05)
	assert_gt(ov.get_current_pulse_progresses()[0], p1)
	ov.advance(0.07)
	assert_eq(ov.get_current_pulse_count(), 0)
	assert_false(ov.is_animating())

	ov.pulse_trigger(3)
	assert_eq(ov.get_current_pulse_count(), 2, "one beam per target branch")
	ov.advance(0.1)
	assert_gt(ov.get_current_pulse_progresses()[0], 0.0)
	ov.advance(0.13)
	assert_eq(ov.get_current_pulse_count(), 0)
	assert_false(ov.is_animating())

	ov.pulse_trigger(-1, "kill")
	assert_eq(ov.get_current_pulse_count(), 2)
	ov.advance(0.3)
	assert_eq(ov.get_current_pulse_count(), 0)

	ov.play_shake_energize()
	assert_gt(ov.get_current_pulse_count(), 0)
	ov.advance(0.1)
	assert_gt(ov.get_current_pulse_progresses()[0], 0.0)
	ov.advance(0.2)
	# Trigger branches have started flowing after the main sweep.
	var any_trigger_flow := false
	for pr in ov.get_current_pulse_progresses():
		if pr > 0.0:
			any_trigger_flow = true
	assert_true(any_trigger_flow)
	ov.advance(0.4)
	assert_eq(ov.get_current_pulse_count(), 0)
	assert_false(ov.is_energizing())
	assert_false(ov.is_animating())
	assert_eq(ov.get_child_count(), 0, "drawing stays node-free")


func test_current_pulse_concurrency_is_capped_and_node_free() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph(_graph([0, 1, 2, 3], [_edge(4, [5, 6, 7]), _edge(8, [9])]))
	for i in 40:
		ov.pulse_main_fire()
		ov.pulse_trigger(4)
		ov.pulse_trigger(8)
		assert_lte(ov.get_current_pulse_count(), 24)
	assert_eq(ov.get_current_pulse_count(), 24)
	assert_eq(ov.get_child_count(), 0)
	ov.advance(0.3)
	assert_eq(ov.get_current_pulse_count(), 0)
	assert_false(ov.is_animating())


func test_ambient_phase_advances_without_marking_animating() -> void:
	var ov := _make_overlay()
	ov.set_logic_graph(_graph([0, 1, 2], [_edge(3, [4])]))
	assert_false(ov.is_animating())
	var a := ov.get_ambient_phase()
	ov.advance(0.5)
	var b := ov.get_ambient_phase()
	assert_almost_eq(b - a, 0.5, 0.001)
	ov.advance(0.5)
	assert_almost_eq(ov.get_ambient_phase() - b, 0.5, 0.001)
	assert_false(ov.is_animating(), "ambient micro-flow is not an active animation")
	await wait_process_frames(3)
	assert_gt(ov.get_ambient_phase(), a, "live wires keep processing for the ambient flow")
