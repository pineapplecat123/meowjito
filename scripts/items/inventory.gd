extends RefCounted
class_name Inventory

## 持有已获得道具，重建修饰栈与事件钩子。
## 协同来自标签、属性和事件，禁止 if has_item("xxx")。

signal changed

var _owned: Array[String] = [] ## 道具 id，可重复堆叠
var _catalog: Node = null
var _base_stats: Dictionary = {}
var _cached_stats: Dictionary = {}
var _modifiers: Array = [] ## Array[StatModifier]
## hook_name -> Array[Dictionary] {action, params, source_item_id, order_index}
var _hooks: Dictionary = {}
var _tags: PackedStringArray = PackedStringArray()
var _rebuild_serial: int = 0


func _init(catalog: Node = null, base_stats: Dictionary = {}) -> void:
	_catalog = catalog
	_base_stats = base_stats if not base_stats.is_empty() else StatIds.default_base_stats()
	_rebuild()


func set_catalog(catalog: Node) -> void:
	_catalog = catalog
	_rebuild()


func owned_ids() -> Array[String]:
	return _owned.duplicate()


func add_item(item_id: String) -> bool:
	if _catalog == null or not _catalog.has_item(item_id):
		push_warning("Inventory: 未知道具 %s" % item_id)
		return false
	_owned.append(item_id)
	_rebuild()
	changed.emit()
	return true


func remove_item(item_id: String) -> bool:
	var idx := _owned.find(item_id)
	if idx < 0:
		return false
	_owned.remove_at(idx)
	_rebuild()
	changed.emit()
	return true


func clear() -> void:
	_owned.clear()
	_rebuild()
	changed.emit()


func get_stat(stat_id: String) -> float:
	return float(_cached_stats.get(stat_id, 0.0))


func get_stats() -> Dictionary:
	return _cached_stats.duplicate()


func get_tags() -> PackedStringArray:
	return _tags.duplicate()


func has_tag(tag: String) -> bool:
	return tag in _tags


func modifier_count() -> int:
	return _modifiers.size()


func hook_handler_count(hook_name: String) -> int:
	var list: Array = _hooks.get(hook_name, [])
	return list.size()


## 派发事件钩子。处理器可改写 context（如 bonus_damage）。
func emit_hook(hook_name: String, context: EffectContext) -> EffectContext:
	context.hook = hook_name
	context.tags_present = get_tags()
	var list: Array = _hooks.get(hook_name, [])
	for entry in list:
		_run_hook_action(entry, context)
	return context


## 用当前属性 + on_hit 钩子结算一次命中伤害（骨架探针，非完整战斗）。
func resolve_hit_damage() -> float:
	var ctx := EffectContext.new()
	ctx.base_damage = get_stat(StatIds.DAMAGE)
	ctx.fire_rate = get_stat(StatIds.FIRE_RATE)
	ctx.range_value = get_stat(StatIds.RANGE)
	emit_hook(EffectHooks.ON_HIT, ctx)
	return ctx.total_damage()


func _rebuild() -> void:
	_rebuild_serial += 1
	_modifiers.clear()
	_hooks.clear()
	for h in EffectHooks.ALL:
		_hooks[h] = []
	var tag_set: Dictionary = {}
	var order := 0

	for item_id in _owned:
		var def: ItemDefinition = _catalog.get_item(item_id) if _catalog else null
		if def == null:
			continue
		for t in def.tags:
			tag_set[t] = true
		for effect in def.effects:
			var ed: EffectDefinition = effect
			match ed.kind:
				EffectDefinition.KIND_MODIFY_STAT:
					var mod := StatModifier.new(
						StatModifier.stage_from_string(ed.stage),
						ed.stat,
						ed.value,
						item_id,
						order
					)
					_modifiers.append(mod)
					order += 1
				EffectDefinition.KIND_HOOK:
					var hook_name := ed.hook
					if hook_name.is_empty():
						continue
					if not _hooks.has(hook_name):
						_hooks[hook_name] = []
					(_hooks[hook_name] as Array).append({
						"action": ed.action,
						"params": ed.params.duplicate(true),
						"value": ed.value,
						"source_item_id": item_id,
						"order_index": order,
					})
					order += 1
				_:
					push_warning("Inventory: 未知效果 kind '%s'（道具 %s）" % [ed.kind, item_id])

	var tags := PackedStringArray()
	var keys: Array = tag_set.keys()
	keys.sort()
	for k in keys:
		tags.append(str(k))
	_tags = tags

	# 钩子按 source_item_id + order_index 稳定排序
	for hook_name in _hooks.keys():
		var arr: Array = _hooks[hook_name]
		arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := str(a.get("source_item_id", ""))
			var sb := str(b.get("source_item_id", ""))
			if sa != sb:
				return sa < sb
			return int(a.get("order_index", 0)) < int(b.get("order_index", 0))
		)

	_cached_stats = StatPipeline.resolve(_base_stats, _modifiers)


func _run_hook_action(entry: Dictionary, context: EffectContext) -> void:
	var action := str(entry.get("action", ""))
	var params: Dictionary = entry.get("params", {})
	match action:
		EffectDefinition.ACTION_ADD_BONUS_DAMAGE:
			var amount := float(entry.get("value", params.get("amount", 0.0)))
			context.bonus_damage += amount
		EffectDefinition.ACTION_SCALE_BONUS_BY_STAT:
			## 按某属性比例追加 bonus，不点名其他道具。
			var stat_id := str(params.get("stat", StatIds.DAMAGE))
			var factor := float(params.get("factor", 0.0))
			var stat_val := get_stat(stat_id)
			context.bonus_damage += stat_val * factor
		EffectDefinition.ACTION_TAG_FLAG:
			## 仅当背包已有某标签时生效——用标签协同，不是道具 id。
			var need_tag := str(params.get("tag", ""))
			if need_tag.is_empty() or need_tag in context.tags_present:
				var amount := float(entry.get("value", params.get("amount", 0.0)))
				context.bonus_damage += amount
		_:
			push_warning("Inventory: 未知 hook action '%s'" % action)
