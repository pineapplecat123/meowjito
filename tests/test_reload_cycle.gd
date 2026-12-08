extends GutTest


func test_shows_each_ammo_then_shakes_then_fires() -> void:
	var cycle := ReloadCycle.new()
	cycle.start(["orange_slice", "orange_slice", "orange_slice"], 0.2, 0.3)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHOWING)
	assert_eq(cycle.current_show_id(), "orange_slice")
	assert_eq(cycle.show_index, 0)

	cycle.tick(0.2)
	assert_eq(cycle.show_index, 1)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHOWING)

	cycle.tick(0.2)
	assert_eq(cycle.show_index, 2)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHOWING)

	cycle.tick(0.2)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHAKING)

	cycle.tick(0.3)
	assert_eq(cycle.phase, ReloadCycle.Phase.FIRING)


func test_single_ammo_still_shows_before_shake() -> void:
	var cycle := ReloadCycle.new()
	cycle.start(["orange_slice"], 0.1, 0.1)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHOWING)
	cycle.tick(0.1)
	assert_eq(cycle.phase, ReloadCycle.Phase.SHAKING)
	cycle.tick(0.1)
	assert_eq(cycle.phase, ReloadCycle.Phase.FIRING)


func test_empty_load_is_done() -> void:
	var cycle := ReloadCycle.new()
	cycle.start([], 0.1, 0.1)
	assert_eq(cycle.phase, ReloadCycle.Phase.DONE)
