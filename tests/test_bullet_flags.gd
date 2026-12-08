extends GutTest


func test_pierce_and_burn_apply_from_shot_state() -> void:
	var design := DesignCatalog.new()
	assert_true(design.reload())
	var st := ShotState.merge(design, ["lemon", "chili"])
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, 100.0, 1.0, 1.0, 8.0, Color.WHITE, "liquid", "tin")
	b.apply_shot_flags(st)
	assert_eq(b.pierce_left, 1)
	assert_gt(b.burn_dps, 0.0)
	assert_gt(b.burn_duration, 0.0)


func test_split_count_from_blueberry() -> void:
	var design := DesignCatalog.new()
	assert_true(design.reload())
	var st := ShotState.merge(design, ["blueberry"])
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, 100.0, 1.0, 1.0, 8.0, Color.WHITE)
	b.apply_shot_flags(st)
	assert_eq(b.split_on_hit, 2)
