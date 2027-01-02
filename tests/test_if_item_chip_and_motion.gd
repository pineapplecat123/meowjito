extends GutTest


class SignalSource extends Node:
	signal ingredient_tossed(slot_idx: int, item_id: String)
	signal cup_shaken(compiled_product: Dictionary, cocktail_name: String)
	signal shot_fired
	signal hook_triggered(hook_id: String)


class ThreeArgSource extends Node:
	signal cup_shaken(compiled_product: Dictionary, cocktail_name: String, cup_index: int)


func _items() -> Array:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(InfiniteFirepowerCatalog.ITEMS_PATH))
	return (data as Dictionary).get("items", [])


func _control(pos: Vector2 = Vector2.ZERO, dimensions: Vector2 = Vector2(60, 40)) -> Control:
	var c := Control.new()
	add_child_autofree(c)
	c.position = pos
	c.size = dimensions
	return c


func _chip(id: Variant, mode: String = "slot") -> IFItemChip:
	var c := IFItemChip.create(id, mode)
	add_child_autofree(c)
	return c


func _motion() -> IFHudMotion:
	var m := IFHudMotion.new()
	add_child_autofree(m)
	return m


func _cat() -> CatVisual:
	var c := CatVisual.new()
	add_child_autofree(c)
	c.set_process(false)
	return c


func test_all_95_items_classify_and_have_labels() -> void:
	var items := _items()
	assert_eq(items.size(), 95)
	var counts: Dictionary = {}
	var shorts: Dictionary = {}
	var expected := {
		"carrier": "carrier", "host": "host", "hook": "hook",
		"force_kinematics": "modifier", "geometry_expansion": "modifier",
		"element_status": "modifier", "damage_field": "burst", "meta_chaos": "pointer"
	}
	for raw in items:
		var d: Dictionary = raw
		var cid := str(d["id"])
		var kind := IFItemChip.classify_item(d)
		assert_true(kind in ["carrier", "modifier", "burst", "hook", "host", "pointer"], cid)
		assert_eq(kind, str(expected[d["category"]]), cid)
		assert_eq(IFItemChip.classify_item({"id": cid}), kind, cid + " id-only classification")
		counts[kind] = int(counts.get(kind, 0)) + 1
		var c := _chip(cid, "slot")
		assert_eq(c.short_name.length(), 2, cid)
		assert_false(c.short_name.strip_edges().is_empty(), cid)
		assert_false(shorts.has(c.short_name), cid + " duplicate short name")
		shorts[c.short_name] = cid
		c.setup(cid, "backpack")
		assert_eq(c.display_text, c.short_name)
		c.setup(cid, "logic")
		assert_eq(c.display_text, c.full_name)
		assert_false(c.display_text.is_empty(), cid)
	assert_eq(counts.size(), 6)


func test_catalog_dictionary_and_compatibility_wrapper() -> void:
	var catalog := InfiniteFirepowerCatalog.new()
	assert_true(catalog.reload())
	var c := IFItemChip.create({"card_id": "elem_volt"}, "logic", catalog)
	add_child_autofree(c)
	assert_eq(c.item_id, "elem_volt")
	assert_eq(c.kind, "modifier")
	assert_eq(c.palette, "volt")
	assert_eq(c.display_text, "雷·感电")
	var alias := IFCardChip.create("hook_hit", "backpack", catalog)
	add_child_autofree(alias)
	assert_true(alias is IFItemChip)
	assert_eq(alias.kind, "hook")
	assert_eq(IFItemChip.classify_item({}), "empty")
	assert_eq(IFItemChip.classify_item({"id": "custom", "category": "ultimate"}), "burst")
	assert_eq(IFItemChip.classify_item({"id": "ptr_custom"}), "pointer")


func test_modifier_palettes() -> void:
	var cases := {
		"elem_fire": "fire", "elem_ice": "ice", "elem_volt": "volt",
		"elem_poison": "poison", "kin_homing": "green", "geo_fan": "gold"
	}
	for id in cases:
		var c := _chip(id)
		assert_eq(c.palette, str(cases[id]))
	var blue := _chip({"id": "custom_blue", "category": "modifier", "name": "蓝色", "element": "blue"})
	assert_eq(blue.palette, "blue")


func test_all_types_render_in_all_modes() -> void:
	var ids := ["car_linear", "elem_fire", "dmg_shockwave", "hook_hit", "host_hit_enemy", "ptr_gamma"]
	for mode in ["logic", "slot", "backpack", "empty"]:
		for id in ids:
			var c := _chip(id, mode)
			assert_gt(c.custom_minimum_size.x, 0.0)
			assert_gt(c.custom_minimum_size.y, 0.0)
			assert_true(c.mouse_filter in [Control.MOUSE_FILTER_PASS, Control.MOUSE_FILTER_IGNORE])
			if mode == "empty":
				assert_eq(c.kind, "empty")
				assert_eq(c.display_text, "空")
			elif id == "dmg_shockwave":
				assert_almost_eq(c.scale.x, 1.03, 0.0001)
		var empty := _chip(null, mode)
		assert_eq(empty.kind, "empty")
		if mode == "slot":
			assert_eq(empty.display_text, "空")
	await get_tree().process_frame
	await get_tree().process_frame


func test_chip_animations_complete_and_restore() -> void:
	for id in ["car_linear", "dmg_shockwave", "hook_hit"]:
		var c := _chip(id)
		var base := c.base_scale()
		c.play_pop_flash()
		assert_true(c.is_animating())
		c.advance(0.10)
		assert_gt(c.scale.x, base)
		assert_gt(c._flash, 0.0)
		c.advance(0.31)
		assert_false(c.is_animating())
		assert_almost_eq(c.scale.x, base, 0.0001)

		c.play_pulse()
		c.advance(0.14)
		assert_gt(c._pulse, 0.9)
		c.advance(0.20)
		assert_false(c.is_animating())

		c.play_hook_sweep()
		c.advance(0.19)
		assert_gt(c._sweep_t, 0.0)
		c.advance(0.50)
		assert_false(c.is_animating())
		assert_almost_eq(c.scale.x, base, 0.0001)
		assert_eq(c._flash, 0.0)
		assert_eq(c._pulse, 0.0)

		c.play_pop_flash()
		c.setup("", "empty")
		assert_false(c.is_animating())
		assert_eq(c.kind, "empty")


func test_hud_motion_runs_and_restores_controls() -> void:
	var m := _motion()
	assert_eq(m.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_gt(m.z_index, 4)
	assert_eq(m.anchor_right, 1.0)
	assert_eq(m.anchor_bottom, 1.0)
	var slots: Array = [_chip("car_linear"), _chip("elem_fire"), _chip("hook_hit"), _chip("dmg_shockwave"), _chip(null)]
	var row1: Array = [_chip("car_linear", "logic"), _chip("elem_fire", "logic")]
	var hook := _chip("hook_hit", "logic")
	var row2: Array = [hook, _chip("dmg_shockwave", "logic")]
	var cup := _control(Vector2(20, 20), Vector2(40, 40))
	var title := Label.new()
	add_child_autofree(title)
	var ammo := _control(Vector2(80, 50), Vector2(300, 10))
	cup.rotation = 0.1
	title.scale = Vector2(1.1, 1.1)

	m.play_slot_toss(slots[0], 0)
	assert_true((slots[0] as IFItemChip).is_animating())
	assert_gt(m._effects.size(), 0)

	m.play_shake_flow(slots, [row1, row2], cup, title, ammo)
	m.advance(0.15)
	assert_false(is_equal_approx(cup.rotation, 0.1))
	await get_tree().process_frame
	m.advance(1.05)
	assert_true(m._revealed)
	var types: Array = []
	for e in m._effects:
		types.append(e["type"])
	assert_true("ding" in types)
	assert_true("ammo" in types)
	m.advance(1.0)
	assert_false(m.is_animating())
	assert_almost_eq(cup.rotation, 0.1, 0.0001)
	assert_almost_eq(title.scale.x, 1.1, 0.0001)

	for c in row1 + slots:
		(c as IFItemChip).advance(1.0)
	m.play_fire_wave(row1, slots)
	assert_true((row1[0] as IFItemChip).is_animating())
	assert_false((row1[1] as IFItemChip).is_animating())
	m.advance(0.07)
	assert_true((row1[1] as IFItemChip).is_animating())
	assert_false((slots[4] as IFItemChip).is_animating())

	m.play_hook_flash(hook, row2, [slots[3]])
	assert_gt(hook._sweep_t, -0.5)
	assert_true((row2[1] as IFItemChip).is_animating())
	assert_true((slots[3] as IFItemChip).is_animating())
	await get_tree().process_frame
	m.advance(2.0)
	assert_false(m.is_animating())


func test_hud_motion_tolerates_null_empty_and_freed_controls() -> void:
	var m := _motion()
	m.play_slot_toss(null, 0)
	m.play_shake_flow([], [])
	m.play_shake_flow([null], [null], null, null, null)
	m.play_fire_wave([], [])
	m.play_fire_wave([null], [null])
	m.play_hook_flash(null, [], [])
	m.play_hook_flash(null, [null], [null])
	m.connect_runtime(null, null)
	m.advance(2.0)
	assert_false(m.is_animating())

	var temporary := Control.new()
	add_child(temporary)
	var target := _control()
	m.play_shake_flow([temporary], [target], temporary, null, null)
	temporary.free()
	m.advance(0.1)
	await get_tree().process_frame
	m.advance(2.0)
	assert_false(m.is_animating())


func test_runtime_binding_supports_both_cup_signal_signatures() -> void:
	var m := _motion()
	var slots: Array = [_chip("car_linear"), _chip("hook_hit"), _chip("dmg_shockwave")]
	var hook := _chip("hook_hit", "logic")
	var rows: Array = [[_chip("car_linear", "logic")], [hook, _chip("dmg_shockwave", "logic")]]
	var title := Label.new()
	add_child_autofree(title)
	var cat := _cat()
	m.bind_controls(slots, rows, _control(), title, _control(), cat)

	var two := SignalSource.new()
	add_child_autofree(two)
	m.connect_runtime(two)
	m.connect_runtime(two)
	assert_eq(two.cup_shaken.get_connections().size(), 1)
	two.ingredient_tossed.emit(0, "car_linear")
	assert_eq(cat._tosses.size(), 1)
	two.cup_shaken.emit({}, "烈焰冰爆特调")
	assert_eq(title.text, "烈焰冰爆特调")
	assert_true(m._shaking)
	assert_gt(cat._cup_shake_time, -0.5)
	two.shot_fired.emit()
	assert_eq(cat.anim, CatVisual.Anim.FIRE)
	two.hook_triggered.emit("hook_hit")
	assert_gt(hook._sweep_t, -0.5)

	var three := ThreeArgSource.new()
	add_child_autofree(three)
	m.connect_runtime(null, three)
	assert_eq(two.cup_shaken.get_connections().size(), 0)
	three.cup_shaken.emit({}, "雷暴陨石特调", 7)
	assert_eq(title.text, "雷暴陨石特调")
	assert_eq(int(m.get_meta("last_cup_index")), 7)
	m.advance(2.0)


func test_cat_breathing_and_recoil() -> void:
	var c := _cat()
	c._process(0.375)
	assert_gt(c.breath_value, 0.9)
	var body: Sprite2D = c._spr["body"]
	var head: Sprite2D = c._spr["head"]
	var first_body := body.scale
	var first_head := head.position
	c._process(0.75)
	assert_lt(c.breath_value, -0.9)
	assert_ne(body.scale, first_body)
	assert_ne(head.position, first_head)

	c.begin_fire()
	c._process(0.035)
	assert_almost_eq(c.recoil_value, 1.0, 0.001)
	var peak := c.recoil_value
	c._process(0.10)
	assert_lt(c.recoil_value, peak)
	c._process(0.20)
	assert_eq(c.recoil_value, 0.0)
	assert_eq(c.anim, CatVisual.Anim.FIRE)

	c.alive = false
	c._process(0.1)
	assert_eq(c.breath_value, 0.0)


func test_cat_toss_and_shake_preserve_legacy_api() -> void:
	var c := _cat()
	c.begin_reload_slots(3)
	c.begin_show_ammo("orange_slice", Color.RED, 1)
	c.play_ingredient_toss(4, Color.CYAN)
	assert_eq(c._tosses.size(), 1)
	assert_eq(int(c._tosses[0]["slot"]), 4)
	assert_eq(c.anim, CatVisual.Anim.SHOW_AMMO)
	c._process(0.14)
	await get_tree().process_frame
	c._process(0.16)
	assert_eq(c._tosses.size(), 1)
	await get_tree().process_frame
	c._process(0.40)
	assert_eq(c._tosses.size(), 0)

	var mirror := _cat()
	c.play_cup_shake()
	c._process(0.20)
	assert_gt(c._cup_shake_time, 0.0)
	var shaker: Sprite2D = c._spr["shaker"]
	assert_lt(shaker.position.y, -35.0)
	assert_lt((c._spr["arm_l"] as Sprite2D).position.x, shaker.position.x)
	assert_gt((c._spr["arm_r"] as Sprite2D).position.x, shaker.position.x)
	mirror.sync_brew_motion_from(c)
	assert_almost_eq(mirror._cup_shake_time, c._cup_shake_time, 0.0001)
	await get_tree().process_frame
	c._process(0.50)
	assert_eq(c._cup_shake_time, -1.0)

	c.play_ingredient_toss(0)
	c.begin_shake()
	assert_eq(c.anim, CatVisual.Anim.SHAKE)
	assert_true(c.shake_active)
	assert_eq(c._tosses.size(), 0)
	c.play_cup_shake(0.0)
	c.begin_fire()
	assert_eq(c._cup_shake_time, -1.0)
	c.end_weapon_anim(true)
	assert_eq(c.anim, CatVisual.Anim.WALK)
	c._process(0.5)
	assert_false(c.slots_visible)


func test_cat_new_animations_before_ready() -> void:
	var c := CatVisual.new()
	c.play_ingredient_toss(0)
	c.play_cup_shake(0.3)
	add_child_autofree(c)
	c._process(0.1)
	c._process(0.5)
	assert_eq(c._cup_shake_time, -1.0)

func test_shared_theme_updates_existing_chips_and_resets() -> void:
	var c := _chip("car_linear")
	IFUITheme.apply_skin({"styles": {"carrier": {"border": Color.RED, "border_width": 3.0, "accent": Color.RED}}})
	var border: Variant = c._mat.get_shader_parameter("skin_border")
	var width: Variant = c._mat.get_shader_parameter("skin_border_width")
	var accent := c.accent_color
	IFUITheme.reset_skin()
	assert_eq(border, Color.RED)
	assert_eq(float(width), 3.0)
	assert_eq(accent, Color.RED)
	assert_eq(c._mat.get_shader_parameter("skin_border"), ThemePalette.get_color("ink"))

func test_reused_chip_syncs_material_without_resizing() -> void:
	var c := _chip("car_linear", "slot")
	var original_size := c.size
	assert_eq(c._mat.get_shader_parameter("kind"), IFItemChip.KINDS.find("carrier"))
	c.setup("elem_fire", "slot")
	assert_eq(c.size, original_size)
	assert_eq(c._mat.get_shader_parameter("kind"), IFItemChip.KINDS.find("modifier"))
	assert_ne(c._mat.get_shader_parameter("skin_border"), null)
	assert_eq(c._mat.get_shader_parameter("skin_border"), IFUITheme._color(IFUITheme.style("modifier")["border"]))
	c.setup({}, "empty")
	assert_eq(c._mat.get_shader_parameter("kind"), IFItemChip.KINDS.find("empty"))


func test_chip_animation_updates_material_until_finished() -> void:
	var c := _chip("hook_timer", "logic")
	c.play_hook_sweep()
	c.advance(0.1)
	assert_almost_eq(float(c._mat.get_shader_parameter("sweep")), 0.1 / IFItemChip.SWEEP_DURATION, 0.001)
	c.play_pulse(Color.RED)
	c.advance(0.05)
	assert_gt(float(c._mat.get_shader_parameter("pulse")), 0.0)
	c.advance(1.0)
	assert_almost_eq(float(c._mat.get_shader_parameter("pulse")), 0.0, 0.001)
	assert_almost_eq(float(c._mat.get_shader_parameter("sweep")), -1.0, 0.001)
	c.setup("car_linear", "logic")
	assert_eq(c._mat.get_shader_parameter("kind"), IFItemChip.KINDS.find("carrier"))


func test_item_chip_uses_nearest_pixel_icons_in_slot_and_backpack_modes() -> void:
	IFUITheme.clear_palette_override()
	# Carrier has dark ink fill in default theme -> white icon; modifier has light surface fill -> ink icon.
	var carrier_slot := _chip("car_linear", "slot")
	var mod_slot := _chip("elem_fire", "slot")
	var host_bag := _chip("host_hit_enemy", "backpack")
	var burst_bag := _chip("fin_super_nuke", "backpack")
	var logic_chip := _chip("car_linear", "logic")
	var empty_chip := _chip({}, "empty")

	assert_eq(carrier_slot.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(carrier_slot.get_icon_texture(), ItemIconLibrary.get_icon("car_linear", true), "dark carrier slot picks white icon")
	assert_eq(mod_slot.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", false), "light modifier slot picks ink icon")
	assert_eq(host_bag.get_icon_texture(), ItemIconLibrary.get_icon("host_hit_enemy", false), "host on light surface picks ink icon")
	assert_eq(burst_bag.get_icon_texture(), ItemIconLibrary.get_icon("fin_super_nuke", true), "crimson burst picks white icon")
	assert_null(logic_chip.get_icon_texture(), "logic pill keeps text rather than icon")
	assert_null(empty_chip.get_icon_texture(), "empty slot has no icon")

	# Switching to a dark surface/light ink palette flips carrier (to ink) and modifier/host (to white).
	IFUITheme.set_palette_override({
		"surface": Color("#14181d"),
		"ink": Color("#f2f4f8"),
	})
	assert_eq(carrier_slot.get_icon_texture(), ItemIconLibrary.get_icon("car_linear", false), "light carrier fill in dark theme picks ink icon")
	assert_eq(mod_slot.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", true), "dark modifier fill in dark theme picks white icon")
	assert_eq(host_bag.get_icon_texture(), ItemIconLibrary.get_icon("host_hit_enemy", true), "host on dark surface picks white icon")
	IFUITheme.clear_palette_override()


func test_item_chip_icon_covers_all_95_catalog_items() -> void:
	var items := _items()
	assert_eq(items.size(), 95)
	for raw in items:
		var d: Dictionary = raw
		var cid := str(d["id"])
		var chip := IFItemChip.create(cid, "slot")
		assert_not_null(chip.get_icon_texture(), "slot chip icon missing for " + cid)
		chip.free()

func test_slot_activation_uses_pixel_lockon_red_black_flash_and_inverts_icon() -> void:
	IFUITheme.clear_palette_override()
	var chip := _chip("elem_fire", "slot")
	assert_eq(chip.get_activation_phase(), "", "idle slot has no activation phase")
	assert_eq(chip.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", false), "idle light slot uses ink icon")

	# 0-65ms: red flash + white inverted icon
	chip.play_pulse()
	assert_eq(chip.get_activation_phase(), "red", "0ms enters red flash phase")
	assert_eq(chip.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", true), "red flash flips to white icon")

	chip.advance(0.040)
	assert_eq(chip.get_activation_phase(), "red", "40ms stays in red flash phase")

	# 65-140ms: black flash + white inverted icon
	chip.advance(0.040)
	assert_eq(chip.get_activation_phase(), "black", "80ms enters black flash phase")
	assert_eq(chip.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", true), "black flash keeps white icon")

	# 140-260ms: recover to white bg + ink icon while thin red rect ripple fades out
	chip.advance(0.080)
	assert_eq(chip.get_activation_phase(), "recover", "160ms enters recover phase")
	assert_eq(chip.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", false), "recover restores ink icon")

	# >260ms: animation finishes cleanly
	chip.advance(0.150)
	assert_false(chip.is_animating(), "activation finishes after 260ms")
	assert_eq(chip.get_activation_phase(), "", "activation phase resets to idle")
	assert_eq(chip.get_icon_texture(), ItemIconLibrary.get_icon("elem_fire", false))


class TicketCatRecorder extends Node2D:
	var calls: Array = []

	func play_ingredient_toss(slot_idx: int, item_color: Color = Color.WHITE, item_id: String = "", rarity: String = "") -> void:
		calls.append([slot_idx, item_color, item_id, rarity])


class LegacyTossCat extends Node2D:
	var calls: Array = []

	func play_ingredient_toss(slot_idx: int, item_color: Color = Color.WHITE) -> void:
		calls.append([slot_idx, item_color])


func test_cat_toss_tickets_support_legacy_and_all_five_rarities() -> void:
	var c := _cat()
	var items := _items()
	var rarities := ["common", "uncommon", "rare", "epic", "legendary"]
	c.call("play_ingredient_toss", 2, Color.CYAN)
	assert_eq(c._tosses[-1]["item_id"], "")
	assert_eq(c._tosses[-1]["rarity"], "common")
	assert_eq(c._tosses[-1]["color"], Color.CYAN)
	assert_false(c._tosses[-1]["inverted"])
	assert_null(CatVisual.get_toss_ticket_icon(c._tosses[-1]))

	c.call("play_ingredient_toss", 1)
	assert_eq(c._tosses[-1]["color"], CatVisual.ORANGE)
	c.call("play_ingredient_toss")
	assert_eq(int(c._tosses[-1]["slot"]), 0)
	c._tosses.clear()

	for i in rarities.size():
		var rar: String = rarities[i]
		var chosen := ""
		for raw in items:
			if str(raw["rarity"]) == rar:
				chosen = str(raw["id"])
				break
		assert_false(chosen.is_empty(), rar)
		c.play_ingredient_toss(i, Color.WHITE, chosen, rar)
		var toss: Dictionary = c._tosses[-1]
		var inverted := rar == "epic" or rar == "legendary"
		assert_eq(toss["item_id"], chosen)
		assert_eq(toss["rarity"], rar)
		assert_eq(toss["inverted"], inverted)
		var icon := CatVisual.get_toss_ticket_icon(toss)
		assert_not_null(icon, rar)
		assert_eq(icon, ItemIconLibrary.get_icon(chosen, inverted))

		# Missing or invalid rarity resolves from the catalog.
		c.play_ingredient_toss(i, Color.WHITE, chosen, "")
		assert_eq(c._tosses[-1]["rarity"], rar)
		# Avoid exceeding the ten-entry toss limit.
		var saved: Dictionary = c._tosses[-1]
		c.play_ingredient_toss(i, Color.WHITE, chosen, "not-a-rarity")
		assert_eq(c._tosses[-1]["rarity"], rar)
		c._tosses = [saved]

	c._tosses.clear()
	c.play_ingredient_toss(0, Color.RED, "fin_super_nuke", "  LEGENDARY ")
	assert_eq(c._tosses[-1]["rarity"], "legendary")
	c.play_ingredient_toss(0, Color.RED, "car_linear", "epic")
	assert_eq(c._tosses[-1]["rarity"], "epic", "explicit rarity takes precedence")
	c.play_ingredient_toss(0, Color.RED, "missing_ticket_item", "unknown")
	assert_eq(c._tosses[-1]["rarity"], "common")
	assert_null(CatVisual.get_toss_ticket_icon(c._tosses[-1]))
	assert_eq(c._show_layer.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)

	var mirror := _cat()
	mirror.sync_brew_motion_from(c)
	assert_eq(mirror._tosses, c._tosses)
	await get_tree().process_frame
	for j in rarities.size():
		c._tosses.clear()
		c.play_ingredient_toss(0, Color.CYAN, "car_linear", rarities[j])
		c._process(0.10)
		await get_tree().process_frame
	c.begin_show_ammo("elem_fire", Color.RED, 0)
	c.show_progress = 0.3
	await get_tree().process_frame


func test_cat_toss_ticket_animation_showcases_then_shrinks() -> void:
	assert_gt(CatVisual.toss_ticket_scale(0.22), CatVisual.toss_ticket_scale(0.0))
	assert_gt(CatVisual.toss_ticket_scale(0.22), 1.0)
	assert_lt(CatVisual.toss_ticket_scale(0.85), CatVisual.toss_ticket_scale(0.62))
	assert_lt(CatVisual.toss_ticket_scale(1.0), CatVisual.toss_ticket_scale(0.85))
	assert_lt(CatVisual.toss_ticket_rotation(0.1), CatVisual.toss_ticket_rotation(0.9))


func test_hud_motion_forwards_toss_item_and_rarity() -> void:
	var m := _motion()
	var cat := _cat()
	var ids := ["car_linear", "car_ground", "car_clone", "host_all_projs", "fin_super_nuke"]
	var rarities := ["common", "uncommon", "rare", "epic", "legendary"]
	var slots: Array = []
	for id in ids:
		slots.append(_chip(id))
	m.bind_controls(slots, [], null, null, null, cat)
	for i in ids.size():
		m._on_ingredient_tossed(i, ids[i])
		assert_eq(int(cat._tosses[-1]["slot"]), i)
		assert_eq(cat._tosses[-1]["item_id"], ids[i])
		assert_eq(cat._tosses[-1]["rarity"], rarities[i])

	cat._tosses.clear()
	m._on_ingredient_tossed(0)
	assert_eq(cat._tosses[-1]["item_id"], "car_linear")
	assert_eq(cat._tosses[-1]["rarity"], "common")

	# A stale slot must not override the item actually emitted by the runtime.
	m._on_ingredient_tossed(0, "fin_super_nuke")
	assert_eq(cat._tosses[-1]["item_id"], "fin_super_nuke")
	assert_eq(cat._tosses[-1]["rarity"], "legendary")

	(slots[0] as IFItemChip).item["rarity"] = "epic"
	m._on_ingredient_tossed(0, "car_linear")
	assert_eq(cat._tosses[-1]["rarity"], "epic")

	m._on_ingredient_tossed(99, {"item_id": "custom", "rarity": "rare"})
	assert_eq(cat._tosses[-1]["item_id"], "custom")
	assert_eq(cat._tosses[-1]["rarity"], "rare")
	m._on_ingredient_tossed(-1, "unknown_item")
	assert_eq(cat._tosses[-1]["item_id"], "unknown_item")
	assert_eq(cat._tosses[-1]["rarity"], "common")
	m._on_ingredient_tossed(99)
	assert_eq(cat._tosses[-1]["item_id"], "")
	assert_eq(cat._tosses[-1]["rarity"], "common")

	var recorder := TicketCatRecorder.new()
	add_child_autofree(recorder)
	m.bind_controls(slots, [], null, null, null, recorder)
	m._on_ingredient_tossed(2, "car_clone")
	assert_eq(recorder.calls.size(), 1)
	assert_eq(recorder.calls[0][0], 2)
	assert_eq(recorder.calls[0][2], "car_clone")
	assert_eq(recorder.calls[0][3], "rare")

	var legacy := LegacyTossCat.new()
	add_child_autofree(legacy)
	m.bind_controls(slots, [], null, null, null, legacy)
	m._on_ingredient_tossed(1, "car_ground")
	assert_eq(legacy.calls.size(), 1)
	assert_eq(legacy.calls[0][0], 1)


func test_hud_motion_uses_matching_runtime_cup_rarity() -> void:
	var m := _motion()
	var recorder := TicketCatRecorder.new()
	add_child_autofree(recorder)
	m.bind_controls([_chip("car_linear")], [], null, null, null, recorder)
	var rt := InfiniteFirepowerShakerRuntime.new()
	var runtime: Object = rt
	runtime.set("animated_transitions", true)
	var cup: Array = runtime.get("current_cup")
	cup.append({"card_id": "car_linear", "rarity": "legendary"})
	m.connect_runtime(runtime)
	runtime.emit_signal("ingredient_tossed", 0, "car_linear")
	assert_eq(recorder.calls.size(), 1)
	if recorder.calls.size() == 1:
		assert_eq(recorder.calls[0][2], "car_linear")
		assert_eq(recorder.calls[0][3], "legendary")
	m.connect_runtime(null)
	if runtime is Node:
		(runtime as Node).free()
