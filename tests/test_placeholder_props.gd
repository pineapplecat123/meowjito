extends GutTest

var _design: DesignCatalog


func before_each() -> void:
	_design = DesignCatalog.new()
	assert_true(_design.reload())


func test_new_props_are_in_catalog_and_drop_pool() -> void:
	var ids := [
		"flat_bean_candy", "pulled_candy", "twist_candy", "twin_cherry", "grape_bunch",
		"syrup_honey", "pop_candy", "thick_cream", "demon_bitters", "giant_pomelo",
		"blade_peel", "absinthe_lob", "tether_dew", "swallow_bead", "clot_liqueur",
		"coil_liqueur", "four_way_absinthe", "cross_eye_candy", "falling_cup_bitters",
		"bounce_eye_candy",
	]
	assert_eq(_design.ingredient_count(), 55)
	for id in ids:
		assert_true(_design.has_ingredient(id), id)
		assert_true(_design.ingredient_in_drop_pool(id), "%s should drop" % id)


func test_numeric_props_use_table_params() -> void:
	var syrup := ShotState.merge(_design, ["syrup_honey"])
	assert_almost_eq(syrup.speed_multiplier(), 0.7, 0.001)
	var pop := ShotState.merge(_design, ["pop_candy"])
	assert_almost_eq(pop.fire_rate_multiplier(), 1.3, 0.001)
	var cream := ShotState.merge(_design, ["thick_cream"])
	assert_almost_eq(cream.fire_rate_multiplier(), 0.7, 0.001)
	assert_almost_eq(cream.damage_multiplier(1.0), 1.35, 0.001)
	var cherry := ShotState.merge(_design, ["twin_cherry"])
	assert_eq(cherry.extra_shot_count(), 1)
	assert_eq(cherry.extra_layout, "parallel")
	var grape := ShotState.merge(_design, ["grape_bunch"])
	assert_eq(grape.extra_shot_count(), 2)
	assert_eq(grape.extra_layout, "fan")
	var both := ShotState.merge(_design, ["twin_cherry", "grape_bunch"])
	assert_eq(both.extra_shot_count(), 3)
	assert_eq(both.extra_layout, "fan")


func test_special_placeholder_still_uses_plain_liquid_numbers() -> void:
	var demon := ShotState.merge(_design, ["demon_bitters"])
	assert_almost_eq(demon.speed_multiplier(), 1.0, 0.001)
	assert_almost_eq(demon.fire_rate_multiplier(), 1.0, 0.001)
	assert_eq(demon.extra_shot_count(), 0)
	var pomelo := ShotState.merge(_design, ["giant_pomelo"])
	assert_almost_eq(pomelo.speed_multiplier(), 1.0, 0.001)
	assert_almost_eq(pomelo.fire_rate_multiplier(), 1.0, 0.001)
	assert_almost_eq(pomelo.scale_multiplier(), 1.0, 0.001)
	assert_almost_eq(pomelo.damage_multiplier(1.0), 1.0, 0.001)
	assert_eq(pomelo.extra_shot_count(), 0)



func test_base_spirit_stays_out_of_drop_pool_and_new_props_can_load() -> void:
	assert_false(_design.ingredient_in_drop_pool("base_spirit"), "基酒照旧不进掉落池")
	var ids := [
		"flat_bean_candy", "pulled_candy", "twist_candy", "twin_cherry", "grape_bunch",
		"syrup_honey", "pop_candy", "thick_cream", "demon_bitters", "giant_pomelo",
		"blade_peel", "absinthe_lob", "tether_dew", "swallow_bead", "clot_liqueur",
		"coil_liqueur", "four_way_absinthe", "cross_eye_candy", "falling_cup_bitters",
		"bounce_eye_candy",
	]
	for id in ids:
		var deck := AmmoDeck.new(3, 1, 12)
		assert_eq(deck.add_to_backpack(id, 1), 1, id)
		var drawn := deck.draw_load()
		assert_true(drawn.has(id), "%s can be loaded into the cup" % id)
		var state := ShotState.merge(_design, drawn)
		assert_true(state.load_ids.has(id), "%s stays in the loaded shot" % id)
