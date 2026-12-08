extends GutTest


func test_straight_one_dir() -> void:
	var dirs := ShakerPattern.directions("straight", Vector2.RIGHT)
	assert_eq(dirs.size(), 1)


func test_split3_three_dirs() -> void:
	var dirs := ShakerPattern.directions("split3", Vector2.RIGHT, 0.25)
	assert_eq(dirs.size(), 3)
	assert_eq(ShakerPattern.projectiles_per_shot("split3"), 3)


func test_unknown_pattern_falls_back_to_straight() -> void:
	var dirs := ShakerPattern.directions("not_a_real_pattern", Vector2.UP)
	assert_eq(dirs.size(), 1)


func test_dual_and_cone5_supported() -> void:
	assert_eq(ShakerPattern.directions("dual", Vector2.RIGHT).size(), 2)
	assert_eq(ShakerPattern.directions("cone5", Vector2.RIGHT).size(), 5)
