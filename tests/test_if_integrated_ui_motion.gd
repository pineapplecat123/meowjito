extends GutTest

func after_each() -> void:
	get_tree().paused = false

func test_combat_run_drives_integrated_chips_motion_and_cat() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(77)
	var rt := run.if_runtime
	var ui := run.if_ui
	var motion := ui.get_hud_motion() as IFHudMotion
	assert_not_null(motion)
	var cat: Node = run._player._visual
	assert_eq(motion.bound_cat, cat)
	assert_eq(rt.ingredient_tossed.get_connections().filter(func(c: Dictionary) -> bool: return c["callable"].get_object() == motion).size(), 1)

	rt.animated_transitions = true
	var ids: Array[String] = ["car_linear", "elem_fire", "hook_spawn", "host_self_proj", "dmg_shockwave"]
	rt.set_cup_cards(ids)
	rt.advance_cup_presentation(rt.TOSS_FIRST_DELAY)
	assert_true((ui.get_slot_chips()[0] as IFItemChip).is_animating())
	assert_eq(cat.get("_tosses").size(), 1)

	rt.advance_cup_presentation(rt.get_shake_start_time() - rt.TOSS_FIRST_DELAY)
	assert_eq(rt.presentation_phase, "shaking")
	assert_true(motion._shaking)
	assert_gt(float(cat.get("_cup_shake_time")), -0.5)
	motion.advance(0.2)
	assert_false(motion._revealed)

	rt.advance_cup_presentation(rt.SHAKE_DURATION)
	assert_eq(rt.presentation_phase, "ready")
	assert_true(motion._revealed)
	assert_eq(int(motion.get_meta("last_cup_index", -1)), rt.get_cup_index())

	motion.clear()
	run.if_engine.cast_now()
	assert_eq(cat.get("anim"), CatVisual.Anim.FIRE)
	assert_true(motion.is_animating())

	motion.clear()
	rt.hook_triggered.emit("spawn", [4])
	assert_gt((ui.get_logic_row_chips(1)[0] as IFItemChip)._sweep_t, -0.5)

	for chip in ui.get_slot_chips() + ui.get_logic_row_chips(0) + ui.get_logic_row_chips(1):
		assert_eq((chip as Node).get_script().resource_path, "res://scripts/ui/if_item_chip.gd")
	ui.set_backpack_open(true)
	var bag_chips: Array = ui._bag_grid.find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n is IFItemChip)
	assert_gt(bag_chips.size(), 0)
	for chip in bag_chips:
		assert_eq((chip as IFItemChip).display_mode, "backpack")
	ui.set_backpack_open(false)
