extends GutTest

## 证明互不点名的道具效果可以叠加。


var _catalog: Node


func before_all() -> void:
	_catalog = ItemCatalog
	_catalog.reload()


func test_catalog_loads_sample_items() -> void:
	assert_true(_catalog.has_item("fang_blade"))
	assert_true(_catalog.has_item("rapid_coil"))
	assert_true(_catalog.has_item("spark_tip"))
	assert_true(_catalog.has_item("wide_lens"))
	assert_true(_catalog.has_item("echo_charm"))
	assert_gte(_catalog.count(), 5)


func test_fang_and_coil_stack_without_knowing_each_other() -> void:
	## 伤害加成 + 射速加成同时生效；两者 JSON 互不引用。
	var inv := Inventory.new(_catalog)
	assert_true(inv.add_item("fang_blade"))
	assert_true(inv.add_item("rapid_coil"))
	var base_damage := float(StatIds.default_base_stats()[StatIds.DAMAGE])
	var base_fire := float(StatIds.default_base_stats()[StatIds.FIRE_RATE])
	assert_eq(inv.get_stat(StatIds.DAMAGE), base_damage + 5.0)
	assert_eq(inv.get_stat(StatIds.FIRE_RATE), base_fire * 1.25)
	assert_eq(inv.get_stat(StatIds.RANGE), float(StatIds.default_base_stats()[StatIds.RANGE]))


func test_damage_and_on_hit_bonus_compose() -> void:
	## fang_blade 只改属性；spark_tip 只挂 on_hit。结算应同时吃到两者。
	var inv := Inventory.new(_catalog)
	inv.add_item("fang_blade")
	inv.add_item("spark_tip")
	var base_damage := float(StatIds.default_base_stats()[StatIds.DAMAGE])
	# base + fang 5；on_hit +3
	assert_eq(inv.resolve_hit_damage(), base_damage + 5.0 + 3.0)
	assert_eq(inv.hook_handler_count(EffectHooks.ON_HIT), 1)


func test_range_and_fire_rate_together() -> void:
	var inv := Inventory.new(_catalog)
	inv.add_item("rapid_coil")
	inv.add_item("wide_lens")
	var base_fire := float(StatIds.default_base_stats()[StatIds.FIRE_RATE])
	var base_range := float(StatIds.default_base_stats()[StatIds.RANGE])
	assert_eq(inv.get_stat(StatIds.FIRE_RATE), base_fire * 1.25)
	assert_eq(inv.get_stat(StatIds.RANGE), base_range * 1.5)


func test_echo_charm_scales_with_current_damage_stat() -> void:
	## echo_charm 按当前 damage 属性比例加 bonus，不写 if has_item("fang_blade")。
	var inv := Inventory.new(_catalog)
	inv.add_item("fang_blade")
	inv.add_item("echo_charm")
	var dmg := float(StatIds.default_base_stats()[StatIds.DAMAGE]) + 5.0
	assert_eq(inv.resolve_hit_damage(), dmg + dmg * 0.2)


func test_three_way_composition() -> void:
	## 利齿 + 火花 + 回响：属性与两个互不点名的 on_hit 钩子一起生效。
	var inv := Inventory.new(_catalog)
	inv.add_item("fang_blade")
	inv.add_item("spark_tip")
	inv.add_item("echo_charm")
	var dmg := float(StatIds.default_base_stats()[StatIds.DAMAGE]) + 5.0
	assert_eq(inv.resolve_hit_damage(), dmg + 3.0 + dmg * 0.2)
	assert_eq(inv.hook_handler_count(EffectHooks.ON_HIT), 2)


func test_remove_item_rebuilds() -> void:
	var inv := Inventory.new(_catalog)
	inv.add_item("fang_blade")
	inv.add_item("spark_tip")
	var dmg := float(StatIds.default_base_stats()[StatIds.DAMAGE]) + 5.0
	assert_eq(inv.resolve_hit_damage(), dmg + 3.0)
	assert_true(inv.remove_item("spark_tip"))
	assert_eq(inv.resolve_hit_damage(), dmg)
	assert_eq(inv.hook_handler_count(EffectHooks.ON_HIT), 0)


func test_no_item_id_coupling_in_item_json() -> void:
	## 守卫：示例道具 JSON 不得出现 if-style 的其他道具 id 字段。
	var dir := DirAccess.open("res://data/items")
	assert_not_null(dir)
	dir.list_dir_begin()
	var fname := dir.get_next()
	var ids: Array[String] = []
	var bodies: Dictionary = {}
	while fname != "":
		if fname.ends_with(".json"):
			var path := "res://data/items/%s" % fname
			var text := FileAccess.get_file_as_string(path)
			var data: Variant = JSON.parse_string(text)
			assert_eq(typeof(data), TYPE_DICTIONARY)
			var id := str(data.get("id", ""))
			ids.append(id)
			bodies[id] = text
		fname = dir.get_next()
	dir.list_dir_end()
	for id in ids:
		var text: String = bodies[id]
		for other in ids:
			if other == id:
				continue
			assert_false(
				text.contains("\"%s\"" % other) or text.contains(other),
				"道具 %s 的数据不应引用其他道具 id '%s'" % [id, other]
			)
