extends GutTest


func test_starts_in_day_with_full_bottles() -> void:
	var c := DayNightCycle.new(90.0, 90.0, 6.0, 3)
	assert_eq(c.phase, DayNightCycle.Phase.DAY)
	assert_eq(c.day, 1)
	assert_eq(c.bar_bottles, 3)
	assert_eq(c.clock_text(), "05:00")
	assert_false(c.is_overtime)


func test_early_return_home_does_not_enter_prep() -> void:
	var c := DayNightCycle.new(10.0, 10.0)
	c.set_player_in_bar(true)
	c.tick(3.0)
	assert_eq(c.phase, DayNightCycle.Phase.DAY)
	assert_false(c.is_overtime)
	c.set_player_in_bar(false)
	c.tick(1.0)
	assert_eq(c.phase, DayNightCycle.Phase.DAY)


func test_day_end_in_bar_enters_prep() -> void:
	var c := DayNightCycle.new(5.0, 5.0)
	c.set_player_in_bar(true)
	c.tick(5.0)
	assert_eq(c.phase, DayNightCycle.Phase.PREP)
	assert_eq(c.clock_text(), "17:00")
	assert_false(c.is_overtime)


func test_day_end_outside_enters_overtime_then_prep_on_return() -> void:
	var c := DayNightCycle.new(4.0, 4.0, 6.0)
	c.set_player_in_bar(false)
	var drain := c.tick(4.0)
	assert_eq(c.phase, DayNightCycle.Phase.DAY)
	assert_true(c.is_overtime)
	assert_eq(drain, 0.0)
	drain = c.tick(1.0)
	assert_almost_eq(drain, 6.0, 0.001)
	c.set_player_in_bar(true)
	assert_eq(c.phase, DayNightCycle.Phase.PREP)
	assert_false(c.is_overtime)


func test_start_business_enters_night() -> void:
	var c := DayNightCycle.new(2.0, 8.0)
	c.set_player_in_bar(true)
	c.tick(2.0)
	assert_true(c.start_business())
	assert_eq(c.phase, DayNightCycle.Phase.NIGHT)
	assert_eq(c.clock_text(), "17:00")
	c.tick(4.0)
	assert_eq(c.clock_text(), "23:00")


func test_night_end_advances_day() -> void:
	var c := DayNightCycle.new(1.0, 2.0)
	c.set_player_in_bar(true)
	c.tick(1.0)
	c.start_business()
	c.tick(2.0)
	assert_eq(c.phase, DayNightCycle.Phase.DAY)
	assert_eq(c.day, 2)
	assert_eq(c.clock_text(), "05:00")


func test_day7_night_end_victory() -> void:
	var c := DayNightCycle.new(1.0, 1.0)
	c.day = 7
	c.set_player_in_bar(true)
	c.tick(1.0)
	c.start_business()
	watch_signals(c)
	c.tick(1.0)
	assert_eq(c.phase, DayNightCycle.Phase.VICTORY)
	assert_true(c.is_terminal())
	assert_signal_emitted(c, "game_ended")


func test_bottles_and_defeat() -> void:
	var c := DayNightCycle.new()
	assert_true(c.take_bottle())
	assert_eq(c.bar_bottles, 2)
	assert_true(c.return_bottle())
	assert_eq(c.bar_bottles, 3)
	assert_true(c.on_player_died())
	assert_eq(c.bar_bottles, 2)
	assert_true(c.on_player_died())
	assert_eq(c.bar_bottles, 1)
	assert_true(c.on_player_died())
	assert_eq(c.bar_bottles, 0)
	assert_false(c.on_player_died())
	assert_eq(c.phase, DayNightCycle.Phase.DEFEAT)


func test_prep_ignores_tick() -> void:
	var c := DayNightCycle.new(1.0, 1.0)
	c.set_player_in_bar(true)
	c.tick(1.0)
	assert_eq(c.phase, DayNightCycle.Phase.PREP)
	assert_eq(c.tick(99.0), 0.0)
	assert_eq(c.phase, DayNightCycle.Phase.PREP)
