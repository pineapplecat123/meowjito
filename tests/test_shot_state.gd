extends GutTest


var _design: DesignCatalog


func before_all() -> void:
	_design = DesignCatalog.new()
	assert_true(_design.reload())


func test_catalog_loads_50_and_cups() -> void:
	assert_gte(_design.ingredient_count(), 50)
	assert_gte(_design.shaker_count(), 3)
	assert_true(_design.has_shaker("tin"))
	assert_true(_design.has_shaker("wide"))
	assert_true(_design.has_shaker("flute"))
	assert_eq(int(_design.get_shaker("tin").get("shots", 0)), 10)
	assert_eq(str(_design.get_shaker("wide").get("pattern", "")), "split3")
	assert_eq(int(_design.get_shaker("flute").get("shots", 0)), 16)


func test_merge_same_flag_stacks_tier() -> void:
	var st := ShotState.merge(_design, ["lemon", "lemon", "ice"])
	assert_eq(st.tier("pierce"), 2)
	assert_eq(st.tier("slow"), 1)
	assert_eq(st.tier("burn"), 0)


func test_merge_orthogonal_flags() -> void:
	var st := ShotState.merge(_design, ["lemon", "blueberry", "chili"])
	assert_eq(st.tier("pierce"), 1)
	assert_eq(st.tier("split"), 1)
	assert_eq(st.tier("burn"), 1)
	assert_eq(st.flag_ids().size(), 3)


func test_layered_color_not_empty() -> void:
	var st := ShotState.merge(_design, ["lemon", "blueberry"])
	var c := st.layered_color(_design)
	assert_gt(c.r + c.g + c.b, 0.2)


func test_rage_multiplier_only_when_low_hp() -> void:
	var st := ShotState.merge(_design, ["blacksugar"])
	assert_eq(st.tier("rage"), 1)
	assert_lt(absf(st.damage_multiplier(1.0) - 1.0), 0.001)
	# blacksugar params.rage_dmg_mul = 1.35（catalog v0.0.3）
	assert_gt(st.damage_multiplier(0.2), 1.3)
	assert_lt(absf(st.damage_multiplier(0.2) - 1.35), 0.001)


func test_unknown_flags_still_enter_state() -> void:
	## 新 flag 占位：能进 shotState，不要求战斗全接。
	var mist := "mist" if _design.has_ingredient("mist") else ""
	if mist == "":
		pending("mist not in catalog")
		return
	var st := ShotState.merge(_design, [mist])
	assert_gte(st.tier("ghost"), 1)
