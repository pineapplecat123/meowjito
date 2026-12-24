extends Node

## 从 data/infinite_firepower/items_95_with_rarity.json 加载最新 v3.5 95 张道具定义（零旧道具）。

const CATALOG_PATH := "res://data/infinite_firepower/items_95_with_rarity.json"

var _by_id: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	_by_id.clear()
	if not FileAccess.file_exists(CATALOG_PATH):
		push_warning("ItemCatalog: 找不到 %s" % CATALOG_PATH)
		return
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		push_warning("ItemCatalog: 无法读取 %s" % CATALOG_PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ItemCatalog: %s 不是 JSON 对象" % CATALOG_PATH)
		return
	var items_arr: Array = (parsed as Dictionary).get("items", [])
	for raw in items_arr:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = raw
		var item := ItemDefinition.from_dict({
			"id": str(d.get("id", "")),
			"name": str(d.get("name", "")),
			"description": str(d.get("short_desc", d.get("full_desc", ""))),
			"stat_modifiers": [],
			"hooks": [],
		})
		if not item.id.is_empty():
			_by_id[item.id] = item


func register_synthetic_item(item: ItemDefinition) -> void:
	if item != null and not item.id.is_empty():
		_by_id[item.id] = item


func get_item(item_id: String) -> ItemDefinition:
	return _by_id.get(item_id, null)


func has_item(item_id: String) -> bool:
	return _by_id.has(item_id)


func all_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in _by_id.keys():
		ids.append(str(k))
	ids.sort()
	return ids


func count() -> int:
	return _by_id.size()
