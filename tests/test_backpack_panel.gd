extends GutTest


func _run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c
	return null


func test_owned_counts_merges_backpack_discard_and_load() -> void:
	var deck := AmmoDeck.new(3, 5, 12)
	for id in ["lemon", "lemon", "soda", "chili"]:
		deck.add_to_backpack(id, 1)
	deck.discard_load(["soda"])
	var rows := deck.owned_counts(["mint"])
	var by_id := {}
	for r in rows:
		by_id[str(r["id"])] = int(r["count"])
	assert_eq(by_id.get("lemon", 0), 2)
	assert_eq(by_id.get("soda", 0), 2)
	assert_eq(by_id.get("chili", 0), 1)
	assert_eq(by_id.get("mint", 0), 1)


func test_backpack_button_toggles_readonly_panel() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	assert_false(run.backpack_panel_visible())
	run.toggle_backpack_panel()
	assert_true(run.backpack_panel_visible())
	run.toggle_backpack_panel()
	assert_false(run.backpack_panel_visible())


func test_panel_lists_all_owned_with_catalog_names_and_effect() -> void:
	var run := _run()
	assert_not_null(run)
	await get_tree().process_frame
	var entries := run.backpack_entries()
	var by_id := {}
	var total := 0
	for e in entries:
		by_id[str(e["id"])] = e
		total += int(e["count"])
	assert_eq(total, 10, "starting_ammo lemon2 blueberry2 ice2 soda2 chili1 mint1")
	assert_eq(int(by_id["soda"]["count"]), 2)
	assert_eq(str(by_id["soda"]["name"]), "气泡水")
	assert_eq(str(by_id["soda"]["effect"]), "弹速↑")
	assert_eq(str(by_id["lemon"]["flag"]), "pierce")
	run.toggle_backpack_panel()
	await get_tree().process_frame
	var buttons := run._bag_panel.find_children("*", "Button", true, false)
	assert_eq(buttons.size(), 0, "panel is read-only: no buttons inside")
