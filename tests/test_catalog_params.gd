extends GutTest

var _design: DesignCatalog


func before_all() -> void:
	_design = DesignCatalog.new()
	assert_true(_design.reload())


func test_pierce_reads_params_pierce_count() -> void:
	# glass_shard: pierce tier 2, params.pierce_count = 2
	var st := ShotState.merge(_design, ["glass_shard"])
	assert_eq(st.pierce_count(), 2)
	var st2 := ShotState.merge(_design, ["lemon", "glass_shard"])
	assert_eq(st2.pierce_count(), 3)


func test_homing_is_separate_from_haste() -> void:
	var soda := ShotState.merge(_design, ["soda"])
	assert_eq(soda.homing_strength(), 0.0)
	assert_gt(soda.speed_multiplier(), 1.1)
	var seeker := ShotState.merge(_design, ["seeker_dew"])
	assert_gt(seeker.homing_strength(), 0.0)
	assert_almost_eq(seeker.speed_multiplier(), 1.0, 0.001)
	assert_almost_eq(seeker.homing_range(), 180.0, 0.001)


func test_tradeoffs_apply_to_speed_and_range() -> void:
	# watermelon (aoe) tradeoffs.bullet_speed = -0.15
	var wm := ShotState.merge(_design, ["watermelon"])
	assert_almost_eq(wm.speed_multiplier(), 0.85, 0.001)
	# chili (burn) tradeoffs.range = -0.1 → 寿命 ×0.9
	var chili := ShotState.merge(_design, ["chili"])
	assert_almost_eq(chili.lifetime_multiplier(), 0.9, 0.001)


func test_drop_weights_from_rules_and_live_flag_gate() -> void:
	var w := DropTable.catalog_quality_weights(_design, "normal")
	assert_eq(float(w.get(1, 0.0)), 55.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for _i in 300:
		for kind in ["normal", "elite", "boss"]:
			for id in DropTable.roll_drops(_design, kind, rng):
				assert_true(DesignCatalog.is_live_flag(_design.ingredient_flag(id)), "stub flag dropped: %s" % id)
