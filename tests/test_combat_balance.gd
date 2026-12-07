extends GutTest


func test_loads_json_and_player_base() -> void:
	var bal := CombatBalance.load_defaults()
	var base := bal.player_base_stats()
	assert_gt(float(base[StatIds.RANGE]), 100.0)
	assert_gt(float(base[StatIds.FIRE_RATE]), 0.0)
	assert_gt(bal.get_float("spawner", "max_alive", 0.0), 0.0)
	assert_gt(bal.get_float("enemy", "move_speed", 0.0), 0.0)
