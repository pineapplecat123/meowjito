extends GutTest


func test_orange_slice_damage_by_count() -> void:
	assert_eq(AmmoDamage.damage_for_load("orange_slice", ["orange_slice"]), 1.0)
	assert_eq(AmmoDamage.damage_for_load("orange_slice", ["orange_slice", "orange_slice"]), 2.0)
	assert_eq(AmmoDamage.damage_for_load("orange_slice", ["orange_slice", "orange_slice", "orange_slice"]), 3.0)


func test_each_projectile_uses_full_load_count() -> void:
	## 同一次装填 3 瓣时，每一发都是 3 伤，不是 1/2/3。
	var load := ["orange_slice", "orange_slice", "orange_slice"]
	for _i in 3:
		assert_eq(AmmoDamage.damage_for_load("orange_slice", load), 3.0)
