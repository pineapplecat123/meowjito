extends RefCounted
class_name StatPipeline

## 分阶段属性管道：base → ADD → MULTIPLY → OVERRIDE。
## 道具只声明修饰，不互相点名。


static func resolve(base_stats: Dictionary, modifiers: Array) -> Dictionary:
	var result: Dictionary = base_stats.duplicate()
	var sorted_mods: Array = modifiers.duplicate()
	sorted_mods.sort_custom(_compare_modifiers)

	for mod in sorted_mods:
		if not (mod is StatModifier):
			continue
		var m: StatModifier = mod
		if m.stat_id.is_empty():
			continue
		var current: float = float(result.get(m.stat_id, 0.0))
		match m.stage:
			StatModifier.Stage.ADD:
				result[m.stat_id] = current + m.value
			StatModifier.Stage.MULTIPLY:
				result[m.stat_id] = current * m.value
			StatModifier.Stage.OVERRIDE:
				result[m.stat_id] = m.value
	return result


static func _compare_modifiers(a: Variant, b: Variant) -> bool:
	var ma: StatModifier = a
	var mb: StatModifier = b
	if ma.stage != mb.stage:
		return ma.stage < mb.stage
	if ma.source_item_id != mb.source_item_id:
		return ma.source_item_id < mb.source_item_id
	return ma.order_index < mb.order_index
