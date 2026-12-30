extends GutTest

const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")

var cat: InfiniteFirepowerCatalog
var rt: InfiniteFirepowerShakerRuntime

func before_each() -> void:
	cat = InfiniteFirepowerCatalog.new()
	cat.reload()
	rt = InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat, 123)

func after_each() -> void:
	get_tree().paused = false

func _cards(ids: Array) -> Array[String]:
	var out: Array[String] = []
	for id in ids:
		out.append(str(id))
	return out

func _make_ui() -> InfiniteFirepowerUI:
	var ui := InfiniteFirepowerUI.new()
	add_child_autofree(ui)
	ui.setup(cat, rt)
	return ui

func test_cocktail_names_are_deterministic_and_reflect_product() -> void:
	var p := rt.compile_card_sequence(["car_linear", "elem_fire", "hook_hit", "elem_ice", "dmg_shockwave"])
	var n := Namer.generate(cat, p)
	assert_eq(n, Namer.generate(cat, p))
	assert_true(n.ends_with("特调"))
	assert_true(n.contains("烈焰"))
	var meteor := rt.compile_card_sequence(["car_linear", "elem_volt", "hook_kill", "fin_meteor_storm"])
	assert_eq(Namer.generate(cat, meteor), "雷暴陨石特调")
	var motion := rt.compile_card_sequence(["car_linear", "kin_pierce", "kin_homing"])
	assert_eq(Namer.generate(cat, motion), "穿透追踪特调")
	assert_eq(Namer.generate(cat, rt.compile_card_sequence([])), "小猫清爽特调")
	assert_eq(Namer.cup_label(7), "第 7 杯")
	for cid in cat.item_order:
		assert_eq(Namer.short_name(cat, cid).length(), 2, cid)

func test_instant_reroll_emits_ordered_two_stage_signals() -> void:
	var events: Array = []
	rt.ingredient_tossed.connect(func(i: int, id: String) -> void: events.append(["toss", i, id]))
	rt.cup_shaken.connect(func(p: Dictionary, n: String, c: int) -> void: events.append(["shake", p, n, c]))
	rt.reroll_cup()
	assert_false(rt.is_presenting_cup())
	assert_eq(events.size(), rt.current_cup.size() + 1)
	for i in range(rt.current_cup.size()):
		assert_eq(events[i], ["toss", i, str(rt.current_cup[i]["card_id"])])
	var last: Array = events.back()
	assert_eq(last[0], "shake")
	assert_eq(last[2], rt.get_cocktail_name())
	assert_eq(last[3], rt.total_cups_drawn)

func test_animated_stages_update_hud_sequentially() -> void:
	var ui := _make_ui()
	rt.animated_transitions = true
	var events: Array = []
	rt.cup_shake_started.connect(func(_c: int) -> void: events.append("shaking"))
	rt.cup_shaken.connect(func(_p: Dictionary, _n: String, _c: int) -> void: events.append("done"))
	rt.set_cup_cards(_cards(["car_linear", "elem_fire", "hook_hit", "host_hit_enemy", "dmg_shockwave"]))
	assert_false(rt.current_product.is_empty(), "动画期间编译结果仍立即可用")
	assert_eq(rt.presentation_phase, "tossing")
	assert_eq(str(ui.get_slot_chips()[0].get_meta("chip_mode")), "empty")
	assert_not_null(ui.get_wiring_lane())

	rt.advance_cup_presentation(rt.TOSS_FIRST_DELAY)
	assert_eq(str(ui.get_slot_chips()[0].get_meta("card_id")), "car_linear")
	assert_eq(str(ui.get_slot_chips()[1].get_meta("chip_mode")), "empty")
	assert_not_null(ui.get_wiring_lane())

	rt.advance_cup_presentation(rt.get_shake_start_time() - rt.TOSS_FIRST_DELAY)
	assert_eq(rt.presentation_phase, "shaking")
	assert_eq(events, ["shaking"])
	rt.advance_cup_presentation(rt.SHAKE_DURATION)
	assert_eq(events, ["shaking", "done"])
	assert_eq(rt.presentation_phase, "ready")
	assert_not_null(ui.get_wiring_lane())
	assert_true(ui.get_wiring_lane().visible)

	rt.reroll_cup()
	rt.finish_cup_presentation()
	assert_false(rt.is_presenting_cup())
	assert_eq(rt.tossed_count, rt.current_cup.size())

func test_top_hud_binds_single_row_ten_slots_and_wiring_graph() -> void:
	rt.set_cup_cards(_cards(["car_linear", "elem_fire", "kin_homing", "hook_hit", "host_hit_enemy", "dmg_shockwave", "ptr_alpha"]))
	var ui := _make_ui()
	ui.refresh_hud(3, 5, 10, 80, 100, 12, 4)
	assert_eq(ui.get_slot_chips().size(), 10)
	assert_eq(ui.get_logic_row_nodes().size(), 0, "redundant upper logic rows removed")
	assert_null(ui.find_child("LogicFlow", true, false), "LogicFlow removed")
	assert_null(ui.find_child("NoHookLabel", true, false), "middle text explanation removed")
	var lane := ui.get_wiring_lane()
	assert_not_null(lane, "SlotWiringLane exists above the 10 slots")
	assert_gte(lane.custom_minimum_size.y, 26.0, "wiring lane reserves 26-32px")
	assert_lte(lane.custom_minimum_size.y, 32.0, "wiring lane stays compact")
	var graph := ui.get_slot_logic_graph()
	var main_slots: Array = graph.get("main_slots", [])
	var edges: Array = graph.get("trigger_edges", [])
	assert_true(main_slots.has(0), "carrier slot 0 in main_slots")
	assert_true(main_slots.has(1), "modifier slot 1 in main_slots")
	assert_true(main_slots.has(2), "modifier slot 2 in main_slots")
	assert_eq(edges.size(), 1, "one trigger edge for hook_hit")
	assert_eq(int(edges[0]["from_slot"]), 3, "hook_hit is slot 3")
	assert_eq(str(edges[0]["kind"]), "on_hit")
	var to_slots: Array = edges[0]["to_slots"]
	assert_true(to_slots.has(4), "host_hit_enemy slot 4 in trigger to_slots")
	assert_true(to_slots.has(5), "dmg_shockwave slot 5 in trigger to_slots")
	var xs := ui.get_slot_anchor_xs()
	assert_eq(xs.size(), 10, "10 slot anchor X positions")
	for i in range(10):
		var ch: Control = ui.get_slot_chips()[i]
		if i < rt.current_cup.size():
			assert_eq(str(ch.get_meta("card_id")), str(rt.current_cup[i]["card_id"]))
		else:
			assert_eq(str(ch.get_meta("chip_mode")), "empty")
	assert_eq(ui.get_cocktail_name_label().text, rt.get_cocktail_logic_summary())
	assert_not_null(ui.get_shaker_icon_node())
	assert_not_null(ui.get_ammo_bar_node())
	assert_eq(ui._xp_label.text, "Lv.3")

func test_combat_shot_and_hook_signals_bridge_to_run() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(77)
	run.if_runtime.finish_cup_presentation()
	run.if_runtime.animated_transitions = false
	run.if_runtime.set_cup_cards(_cards(["car_linear", "elem_fire", "hook_spawn", "host_self_proj", "dmg_shockwave"]))
	var shots: Array = []
	var hooks: Array = []
	var bridged: Array = []
	run.if_engine.shot_fired.connect(func(slots: Array) -> void: shots.append(slots))
	run.if_engine.hook_triggered.connect(func(kind: String, slots: Array) -> void: hooks.append([kind, slots]))
	run.shot_fired.connect(func(slots: Array) -> void: bridged.append(slots))
	run.if_engine.cast_now()
	assert_eq(shots.size(), 1)
	assert_eq(bridged, shots)
	if shots.size() > 0:
		assert_true((shots[0] as Array).has(0))
		assert_true((shots[0] as Array).has(1))
		assert_false((shots[0] as Array).has(4))
	assert_gt(hooks.size(), 0)
	if hooks.size() > 0:
		assert_eq(hooks[0][0], "spawn")
		assert_true((hooks[0][1] as Array).has(4))

func test_backpack_pause_filter_stack_badge_and_detail_transition() -> void:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(77)
	var r := run.if_runtime
	r.finish_cup_presentation()
	r.animated_transitions = false
	for id in ["fin_meteor_storm", "hook_kill", "host_ground", "ptr_gamma", "dmg_shockwave", "dmg_shockwave"]:
		r.add_card_to_backpack(id)
	r.set_cup_cards(_cards(["car_linear", "dmg_shockwave", "hook_kill"]))
	var ui := run.if_ui
	ui.set_backpack_open(true)
	assert_true(get_tree().paused)
	var bag = ui._bag_overlay
	assert_true(bag.visible)
	assert_eq(bag.grid.columns, 4)
	assert_eq(bag.filters.get_child_count(), 7)
	assert_eq(bag._cup_strip.get_child_count(), 10)

	var shock: Button = bag.grid.get_node("BagCell_dmg_shockwave")
	assert_not_null(shock.get_node_or_null("InCupBadge"))
	assert_true(shock.get_node("StackBadge").visible)
	assert_eq((shock.get_node("StackBadge").get_child(0) as Label).text, "×2")
	assert_not_null(shock.get_node_or_null("RarityBar"))
	var meteor: Button = bag.grid.get_node("BagCell_fin_meteor_storm")
	assert_null(meteor.get_node_or_null("InCupBadge"))

	ui.set_backpack_filter("爆发")
	assert_eq(bag.grid.get_child_count(), 2)
	for tile in bag.grid.get_children():
		assert_eq(Namer.visual_type(cat.get_item(str(tile.get_meta("card_id")))), "burst")
	ui.set_backpack_filter("全部")

	# 完成筛选引起的过渡，再检查一次独立切换。
	bag.advance_detail_transition(1.0)
	bag.select_item("car_linear")
	bag.advance_detail_transition(1.0)
	assert_eq(bag.displayed_id, "car_linear")
	bag.select_item("fin_meteor_storm")
	bag.advance_detail_transition(0.06)
	assert_eq(bag.displayed_id, "car_linear")
	assert_lt(bag.detail_content.modulate.a, 1.0)
	assert_gt(bag.detail_content.modulate.a, 0.0)
	bag.select_item("dmg_shockwave") # 快速切换只保留最后选择
	bag.advance_detail_transition(0.07)
	assert_eq(bag.displayed_id, "dmg_shockwave")
	assert_false(bag.detail_content.visible)
	assert_almost_eq(bag.detail_content.modulate.a, 0.0, 0.001)
	bag.advance_detail_transition(0.10)
	assert_true(bag.detail_content.visible)
	assert_gt(bag.detail_content.modulate.a, 0.0)
	bag.advance_detail_transition(0.20)
	assert_eq(bag.transition_phase, "idle")
	assert_almost_eq(bag.detail_content.modulate.a, 1.0, 0.001)

	bag.resume_button.pressed.emit()
	assert_false(ui.backpack_open)
	assert_false(get_tree().paused)

func test_backpack_loads_large_inventory_incrementally() -> void:
	for cid in cat.item_order:
		rt.add_card_to_backpack(cid)
	var ui := _make_ui()
	ui.set_backpack_open(true)
	var bag = ui._bag_overlay
	assert_eq(bag.grid.get_child_count(), bag.PAGE_SIZE)
	bag.load_all_items()
	assert_eq(bag.grid.get_child_count(), cat.item_count())
	ui.set_backpack_open(false)
	assert_false(get_tree().paused)


func test_natural_language_logic_summary() -> void:
	var cat := InfiniteFirepowerCatalog.new()
	cat.reload()
	var rt := InfiniteFirepowerShakerRuntime.new()
	rt.setup(cat)
	var p1 := rt.compile_card_sequence(["car_linear", "hook_hit", "force_vortex", "elem_volt"])
	assert_eq(Namer.describe_logic(cat, p1), "直线弹 → 命中时触发漩涡与雷击")
	var p2 := rt.compile_card_sequence(["car_lob", "hook_land", "fin_super_nuke"])
	assert_eq(Namer.describe_logic(cat, p2), "抛物弹 → 落地时引爆超级核弹")
	var p3 := rt.compile_card_sequence(["car_linear", "kin_pierce", "elem_fire"])
	assert_eq(Namer.describe_logic(cat, p3), "直线弹 · 穿透与火焰")
	var p4 := rt.compile_card_sequence([])
	assert_eq(Namer.describe_logic(cat, p4), "基础直线弹")
