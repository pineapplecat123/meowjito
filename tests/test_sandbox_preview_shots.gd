extends GutTest

func after_each() -> void:
	get_tree().paused = false
	_set_gut_visible(true)


func _set_gut_visible(on: bool) -> void:
	var layer := get_tree().root.get_node_or_null("GutRunner/GutLayer")
	if layer:
		layer.visible = on


func test_capture_sandbox_preview_shots() -> void:
	if DisplayServer.get_name() == "headless":
		pending("needs a display for screenshots")
		return
	DirAccess.make_dir_recursive_absolute("/workspace/sandbox-preview")
	_set_gut_visible(false)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for _i in range(10):
		await get_tree().process_frame
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	assert_not_null(run)
	# Stand clear before sandbox props appear underfoot.
	run._player.global_position = Vector2(0, -80)
	run.enter_sandbox()
	for _i in range(15):
		await get_tree().process_frame
	# If a close-up somehow opened, discard it.
	if run.pickup_showcase_visible():
		run.discard_pickup_showcase()
		await get_tree().process_frame
	# Frame: dummy above, props below.
	run._player.global_position = Vector2(0, -80)
	for _i in range(40):
		await get_tree().process_frame
		await get_tree().physics_frame
	assert_false(run.pickup_showcase_visible(), "overview must not be blocked by close-up")
	get_viewport().get_texture().get_image().save_png("/workspace/sandbox-preview/sandbox_overview.png")

	# Backpack delete shot: fill bag, open panel, select a ball.
	run.deck.clear()
	run.deck.add_to_backpack("lemon", 1)
	run.deck.add_to_backpack("chili", 1)
	run.deck.add_to_backpack("blueberry", 1)
	run.deck.add_to_backpack("base_spirit", 1)
	run.refresh_backpack_panel()
	if not run.backpack_panel_visible():
		run.toggle_backpack_panel()
	for _i in range(140):
		await get_tree().process_frame
		await get_tree().physics_frame
	var box := run.bag_physics_box()
	assert_not_null(box)
	assert_gt(box.ball_positions().size(), 0)
	box._try_select_at(box.ball_positions()[0])
	run.refresh_backpack_panel()
	for _i in range(15):
		await get_tree().process_frame
	assert_true(run.backpack_panel_visible())
	get_viewport().get_texture().get_image().save_png("/workspace/sandbox-preview/backpack_delete.png")
	assert_file_exists("/workspace/sandbox-preview/sandbox_overview.png")
	assert_file_exists("/workspace/sandbox-preview/backpack_delete.png")
	_set_gut_visible(true)
