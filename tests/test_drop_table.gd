extends GutTest


func test_normal_drop_sometimes_empty() -> void:
	var design := DesignCatalog.new()
	assert_true(design.reload())
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var empty_hits := 0
	var got := 0
	for _i in 40:
		var ids := DropTable.roll_drops(design, "normal", rng)
		if ids.is_empty():
			empty_hits += 1
		else:
			got += 1
			assert_true(design.has_ingredient(ids[0]))
	assert_gt(empty_hits, 0)
	assert_gt(got, 0)


func test_elite_always_drops_one() -> void:
	var design := DesignCatalog.new()
	assert_true(design.reload())
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for _i in 20:
		var ids := DropTable.roll_drops(design, "elite", rng)
		assert_gte(ids.size(), 1)
