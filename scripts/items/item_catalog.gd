extends Node

## 从 data/items/*.json 加载道具定义。权威数据源：仓库内 data/。

var _by_id: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	_by_id.clear()
	var dir := DirAccess.open("res://data/items")
	if dir == null:
		push_warning("ItemCatalog: 找不到 res://data/items")
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			_load_file("res://data/items/%s" % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()


func _load_file(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("ItemCatalog: 无法读取 %s" % path)
		return
	var text := f.get_as_text()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ItemCatalog: %s 不是 JSON 对象" % path)
		return
	var item := ItemDefinition.from_dict(parsed)
	if item.id.is_empty():
		push_warning("ItemCatalog: %s 缺少 id" % path)
		return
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
