extends GutTest

## 证明 95 卡目录已替换旧被动道具，且 Inventory 组合语义保持完整。


var _catalog: Node


func before_each() -> void:
	_catalog = ItemCatalog
	_catalog.reload()


func test_catalog_loads_95_v35_cards_and_no_legacy_passives() -> void:
	assert_eq(_catalog.count(), 95, "ItemCatalog 应载入全部 95 张 v3.5 卡")
	assert_true(_catalog.has_item("car_linear"))
	assert_true(_catalog.has_item("geo_fan"))
	assert_true(_catalog.has_item("elem_fire"))
	assert_true(_catalog.has_item("fin_super_nuke"))
	for old_id in ["fang_blade", "rapid_coil", "spark_tip", "wide_lens", "echo_charm", "orange_slice"]:
		assert_false(_catalog.has_item(old_id), "旧道具 %s 不应再存在于 ItemCatalog" % old_id)


func test_inventory_stat_and_hook_composition() -> void:
	var flat_dmg := ItemDefinition.from_dict({
		"id": "_test_flat_dmg",
		"name": "测试加伤",
		"effects": [{"kind": "modify_stat", "stage": "add", "stat": StatIds.DAMAGE, "value": 5.0}],
	})
	var mul_rate := ItemDefinition.from_dict({
		"id": "_test_mul_rate",
		"name": "测试攻速",
		"effects": [{"kind": "modify_stat", "stage": "multiply", "stat": StatIds.FIRE_RATE, "value": 1.25}],
	})
	var hit_bonus := ItemDefinition.from_dict({
		"id": "_test_hit_bonus",
		"name": "测试命中附加",
		"effects": [{"kind": "hook", "hook": EffectHooks.ON_HIT, "action": "add_bonus_damage", "value": 3.0, "params": {"amount": 3.0}}],
	})
	var hit_scale := ItemDefinition.from_dict({
		"id": "_test_hit_scale",
		"name": "测试按伤害比例附加",
		"effects": [{"kind": "hook", "hook": EffectHooks.ON_HIT, "action": "scale_bonus_by_stat", "params": {"stat": StatIds.DAMAGE, "factor": 0.2}}],
	})
	_catalog.register_synthetic_item(flat_dmg)
	_catalog.register_synthetic_item(mul_rate)
	_catalog.register_synthetic_item(hit_bonus)
	_catalog.register_synthetic_item(hit_scale)

	var inv := Inventory.new(_catalog)
	assert_true(inv.add_item("_test_flat_dmg"))
	assert_true(inv.add_item("_test_mul_rate"))
	assert_true(inv.add_item("_test_hit_bonus"))
	assert_true(inv.add_item("_test_hit_scale"))

	var base_damage := float(StatIds.default_base_stats()[StatIds.DAMAGE])
	var base_fire := float(StatIds.default_base_stats()[StatIds.FIRE_RATE])
	var dmg := base_damage + 5.0
	assert_eq(inv.get_stat(StatIds.DAMAGE), dmg)
	assert_eq(inv.get_stat(StatIds.FIRE_RATE), base_fire * 1.25)
	assert_eq(inv.resolve_hit_damage(), dmg + 3.0 + dmg * 0.2)
	assert_eq(inv.hook_handler_count(EffectHooks.ON_HIT), 2)

	assert_true(inv.remove_item("_test_hit_bonus"))
	assert_eq(inv.resolve_hit_damage(), dmg + dmg * 0.2)
	assert_eq(inv.hook_handler_count(EffectHooks.ON_HIT), 1)
