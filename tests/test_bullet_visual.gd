extends GutTest


func test_setup_defaults_to_liquid() -> void:
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, 100.0, 1.0, 1.0, 10.0, Color(1, 0.5, 0.1), "liquid", "orange_slice")
	assert_eq(b.visual_kind, "liquid")
	assert_eq(b.ammo_id, "orange_slice")
	assert_eq(b.color, Color(1, 0.5, 0.1))


func test_orange_slice_kind_still_draws_as_liquid_path() -> void:
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, 100.0, 1.0, 1.0, 8.0, Color.ORANGE, "orange_slice")
	assert_eq(b.visual_kind, "orange_slice")
	b.queue_redraw()
	await get_tree().process_frame
