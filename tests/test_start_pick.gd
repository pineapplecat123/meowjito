extends GutTest


func test_start_pick_flow() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for f in 20:
		await get_tree().process_frame
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	assert_not_null(run)
	assert_true(run.awaiting_start_pick)
	assert_true(run._player.combat_locked)
	assert_false(run._spawner.enabled)
	assert_eq(run._spawner.alive_count(), 0)
	var choices := run.design.start_pick_choices()
	assert_eq(Array(choices), ["tin", "wide", "flute"])
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless": get_viewport().get_texture().get_image().save_png("/workspace/pick_preview/pick.png")
	run.choose_start_shaker("wide")
	assert_false(run.awaiting_start_pick)
	assert_eq(run._player.equipped_shaker_id, "wide")
	assert_false(run._player.combat_locked)
	assert_true(run._spawner.enabled)
	for f in 60:
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless": get_viewport().get_texture().get_image().save_png("/workspace/pick_preview/after.png")


func test_unpicked_start_cups_stay_in_cup_drop_pool() -> void:
	var d := DesignCatalog.new()
	assert_true(d.reload())
	var pool := Array(d.droppable_shaker_ids("wide"))
	assert_false(pool.has("wide"))
	assert_true(pool.has("tin"))
	assert_true(pool.has("flute"))
	assert_true(pool.has("twin"))
	assert_true(pool.has("mortar"))
	assert_true(pool.has("atomizer"))


func test_start_cards_read_card_ui() -> void:
	var d := DesignCatalog.new()
	assert_true(d.reload())
	var wide := d.start_card("wide")
	assert_eq(str(wide.get("name")), "阔口杯")
	assert_eq(int(wide.get("shots")), 5)
	assert_true(str(wide.get("pattern_text")).contains("3"))
	assert_eq(str(d.start_card("flute").get("feel")), "小快弹")


func test_choose_only_once() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for f in 5:
		await get_tree().process_frame
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	run.choose_start_shaker("flute")
	run.choose_start_shaker("tin")
	assert_eq(run._player.equipped_shaker_id, "flute")
