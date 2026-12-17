extends GutTest


func _deck(bag_max: int = 12, load_max: int = 3) -> AmmoDeck:
	return AmmoDeck.new(load_max, 1, bag_max)


func test_materials_deposit_withdraw() -> void:
	var camp := CampStorage.new()
	camp.add_carried_materials(5)
	assert_eq(camp.deposit_material(2), 2)
	assert_eq(camp.carried_cup_materials, 3)
	assert_eq(camp.warehouse_cup_materials, 2)
	assert_eq(camp.deposit_all_materials(), 3)
	assert_eq(camp.carried_cup_materials, 0)
	assert_eq(camp.warehouse_cup_materials, 5)
	assert_eq(camp.withdraw_material(2), 2)
	assert_eq(camp.carried_cup_materials, 2)
	assert_eq(camp.warehouse_cup_materials, 3)


func test_prop_warehouse_roundtrip() -> void:
	var deck := _deck(4)
	deck.add_to_backpack("lemon", 2)
	var camp := CampStorage.new()
	camp.bind_deck(deck)
	assert_true(camp.deposit_prop("lemon"))
	assert_eq(deck.backpack_count(), 1)
	assert_eq(camp.warehouse_props.size(), 1)
	assert_true(camp.withdraw_prop("lemon"))
	assert_eq(deck.backpack_count(), 2)
	assert_eq(camp.warehouse_props.size(), 0)


func test_craft_prefers_warehouse_materials() -> void:
	var camp := CampStorage.new()
	camp.add_warehouse_materials(1)
	camp.add_carried_materials(1)
	assert_true(camp.craft_empty_cup())
	assert_eq(camp.empty_cups, 1)
	assert_eq(camp.warehouse_cup_materials, 0)
	assert_eq(camp.carried_cup_materials, 1)
	assert_true(camp.craft_empty_cup())
	assert_eq(camp.carried_cup_materials, 0)
	assert_false(camp.craft_empty_cup())


func test_turret_place_load_unload_reclaim() -> void:
	var deck := _deck(6)
	deck.add_to_backpack("ice", 2)
	var camp := CampStorage.new()
	camp.bind_deck(deck)
	camp.add_warehouse_materials(1)
	assert_true(camp.craft_empty_cup())
	var tid := camp.place_turret(Vector2(10, 20))
	assert_ne(tid, "")
	assert_eq(camp.empty_cups, 0)
	assert_true(camp.load_prop_into_turret(tid, "ice", false))
	assert_eq(deck.backpack_count(), 1)
	var t := camp.get_turret(tid)
	assert_eq((t["props"] as Array).size(), 1)
	assert_true(camp.unload_prop_from_turret(tid, "ice"))
	assert_eq(deck.backpack_count(), 2)
	# fill backpack so unload overflow goes to warehouse
	deck.add_to_backpack("mint", 10)
	camp.warehouse_props.clear()
	camp.add_warehouse_materials(1)
	camp.craft_empty_cup()
	var tid2 := camp.place_turret(Vector2.ZERO)
	# force from warehouse load path
	camp.warehouse_props.append("soda")
	assert_true(camp.load_prop_into_turret(tid2, "soda", true))
	# backpack already full from mint flood — reclaim should push prop to warehouse
	while deck.free_slots() > 0:
		deck.add_to_backpack("mint", 1)
	assert_true(camp.reclaim_turret(tid2))
	assert_eq(camp.empty_cups, 1)
	assert_true("soda" in camp.warehouse_props or deck.backpack_ids().has("soda"))


func test_move_turret() -> void:
	var camp := CampStorage.new()
	camp.add_carried_materials(1)
	camp.craft_empty_cup()
	var tid := camp.place_turret(Vector2(1, 1))
	assert_true(camp.move_turret(tid, Vector2(5, 9)))
	assert_eq(camp.get_turret(tid)["pos"], Vector2(5, 9))


func test_shop_upgrades_and_gold() -> void:
	var deck := _deck(4, 3)
	var camp := CampStorage.new()
	camp.bind_deck(deck)
	camp.add_gold(100)
	var old_load := deck.load_max
	var old_bag := deck.backpack_max
	assert_true(camp.buy_shaker_slot_upgrade())
	assert_eq(deck.load_max, old_load + 1)
	assert_true(camp.buy_backpack_upgrade())
	assert_eq(deck.backpack_max, old_bag + 2)
	var gold_before := camp.gold
	assert_true(camp.buy_extra_enemies())
	assert_eq(camp.extra_enemy_tier, 1)
	assert_eq(camp.gold, gold_before - CampStorage.EXTRA_ENEMY_COST)


func test_death_loot_materials_clear_carried_only() -> void:
	var camp := CampStorage.new()
	camp.add_carried_materials(4)
	camp.add_warehouse_materials(7)
	camp.add_gold(12)
	assert_eq(camp.take_death_loot_materials(), 4)
	assert_eq(camp.carried_cup_materials, 0)
	assert_eq(camp.warehouse_cup_materials, 7)
	assert_eq(camp.gold, 12)
