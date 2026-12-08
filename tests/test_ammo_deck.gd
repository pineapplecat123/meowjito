extends GutTest


func test_draw_up_to_three() -> void:
	var deck := AmmoDeck.new(3, 1)
	deck.add_to_backpack("orange_slice", 5)
	var load := deck.draw_load()
	assert_eq(load.size(), 3)
	assert_eq(deck.backpack_count(), 2)
	assert_eq(deck.discard_count(), 0)


func test_draw_all_when_less_than_max() -> void:
	var deck := AmmoDeck.new(3, 2)
	deck.add_to_backpack("orange_slice", 2)
	var load := deck.draw_load()
	assert_eq(load.size(), 2)
	assert_eq(deck.backpack_count(), 0)


func test_discard_then_reshuffle_when_empty() -> void:
	var deck := AmmoDeck.new(3, 3)
	deck.add_to_backpack("orange_slice", 2)
	var load1 := deck.draw_load()
	assert_eq(load1.size(), 2)
	deck.discard_load(load1)
	assert_eq(deck.backpack_count(), 0)
	assert_eq(deck.discard_count(), 2)
	var load2 := deck.draw_load()
	assert_eq(load2.size(), 2)
	assert_eq(deck.discard_count(), 0)
	assert_eq(deck.backpack_count(), 0)


func test_load_max_cap() -> void:
	var deck := AmmoDeck.new(3, 4)
	deck.add_to_backpack("orange_slice", 10)
	var load := deck.draw_load(99)
	assert_eq(load.size(), 3)


func test_empty_deck_draws_nothing() -> void:
	var deck := AmmoDeck.new(3, 5)
	var load := deck.draw_load()
	assert_eq(load.size(), 0)


func test_backpack_max_cap() -> void:
	var deck := AmmoDeck.new(3, 9, 5)
	var added := deck.add_to_backpack("lemon", 10)
	assert_eq(added, 5)
	assert_eq(deck.total_count(), 5)
	assert_eq(deck.free_slots(), 0)
