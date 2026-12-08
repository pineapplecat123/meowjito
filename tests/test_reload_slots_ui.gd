extends GutTest


func test_begin_reload_slots_creates_three_empty() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_reload_slots(3)
	assert_true(vis.slots_visible)
	assert_eq(vis.slot_colors.size(), 3)
	assert_lt(vis.slot_colors[0].a, 0.01)


func test_show_then_shake_commits_thumbnail_color() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_reload_slots(3)
	vis.begin_show_ammo("lemon", Color(0.9, 0.95, 1.0), 0)
	vis.show_progress = 0.9
	vis.begin_show_ammo("ice", Color(0.5, 0.7, 1.0), 1)
	assert_gt(vis.slot_colors[0].a, 0.5)
	vis.show_progress = 0.9
	vis.begin_shake()
	assert_gt(vis.slot_colors[1].a, 0.5)
	assert_true(vis.slots_visible)


func test_fire_hides_slots() -> void:
	var vis := CatVisual.new()
	add_child_autofree(vis)
	await get_tree().process_frame
	vis.begin_reload_slots(3)
	vis.begin_fire()
	assert_false(vis.slots_visible)
