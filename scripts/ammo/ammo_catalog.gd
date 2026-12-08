extends RefCounted
class_name AmmoCatalog

## 从 data/ammo/*.json 加载弹药定义。

var _by_id: Dictionary = {}


func reload() -> void:
	_by_id.clear()
	var dir := DirAccess.open("res://data/ammo")
	if dir == null:
		push_warning("AmmoCatalog: 找不到 res://data/ammo")
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			_load_file("res://data/ammo/%s" % fname)
		fname = dir.get_next()
	dir.list_dir_end()


func _load_file(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var def := AmmoDefinition.from_dict(parsed)
	if def.id.is_empty():
		return
	_by_id[def.id] = def


func get_ammo(ammo_id: String) -> AmmoDefinition:
	return _by_id.get(ammo_id, null)


func has_ammo(ammo_id: String) -> bool:
	return _by_id.has(ammo_id)
