extends RefCounted
class_name DesignCatalog

## 权威读取 data/design/item_catalog.json（素材 / 杯子 / flag）。

const PATH := "res://data/design/item_catalog.json"

var version: String = ""
var rules: Dictionary = {}
var _ingredients: Dictionary = {} ## id -> Dictionary
var _shakers: Dictionary = {} ## id -> Dictionary
var _flags: Dictionary = {} ## id -> Dictionary
var _flag_order: PackedStringArray = PackedStringArray()


func reload(path: String = PATH) -> bool:
	_ingredients.clear()
	_shakers.clear()
	_flags.clear()
	_flag_order = PackedStringArray()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("DesignCatalog: 无法读取 %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("DesignCatalog: %s 不是 JSON 对象" % path)
		return false
	var root: Dictionary = parsed
	version = str(root.get("version", ""))
	rules = root.get("rules", {}) if typeof(root.get("rules", {})) == TYPE_DICTIONARY else {}
	var flags_raw: Variant = root.get("flags", [])
	if typeof(flags_raw) == TYPE_ARRAY:
		for entry in flags_raw:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var fid := str(entry.get("id", ""))
			if fid.is_empty():
				continue
			_flags[fid] = entry
			_flag_order.append(fid)
	var ings: Variant = root.get("ingredients", [])
	if typeof(ings) == TYPE_ARRAY:
		for entry in ings:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var iid := str(entry.get("id", ""))
			if iid.is_empty():
				continue
			_ingredients[iid] = entry
	var cups: Variant = root.get("shakers", [])
	if typeof(cups) == TYPE_ARRAY:
		for entry in cups:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var sid := str(entry.get("id", ""))
			if sid.is_empty():
				continue
			_shakers[sid] = entry
	return true


func backpack_max() -> int:
	return int(rules.get("backpack_max", 12))


func slot_count() -> int:
	return int(rules.get("slots", 3))


func has_ingredient(id: String) -> bool:
	return _ingredients.has(id)


func get_ingredient(id: String) -> Dictionary:
	return _ingredients.get(id, {})


func ingredient_flag(id: String) -> String:
	var d: Dictionary = get_ingredient(id)
	return str(d.get("flag", ""))


func ingredient_quality(id: String) -> int:
	var d: Dictionary = get_ingredient(id)
	return int(d.get("quality", 1))


func ingredient_color(id: String) -> Color:
	var d: Dictionary = get_ingredient(id)
	return _parse_hex_color(str(d.get("color", "")), Color(1.0, 0.55, 0.12, 1.0))


func ingredient_name(id: String) -> String:
	var d: Dictionary = get_ingredient(id)
	return str(d.get("name", id))


func all_ingredient_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in _ingredients.keys():
		ids.append(str(k))
	ids.sort()
	return ids


func ingredient_count() -> int:
	return _ingredients.size()


func has_shaker(id: String) -> bool:
	return _shakers.has(id)


func get_shaker(id: String) -> Dictionary:
	return _shakers.get(id, {})


func default_shaker_id() -> String:
	if _shakers.has("tin"):
		return "tin"
	var ids := all_shaker_ids()
	return ids[0] if ids.size() > 0 else "tin"


func all_shaker_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in _shakers.keys():
		ids.append(str(k))
	ids.sort()
	return ids


func shaker_count() -> int:
	return _shakers.size()


func has_flag(id: String) -> bool:
	return _flags.has(id)


func get_flag(id: String) -> Dictionary:
	return _flags.get(id, {})


func flag_color(id: String) -> Color:
	var d: Dictionary = get_flag(id)
	return _parse_hex_color(str(d.get("color", "")), Color(1, 1, 1, 1))


func flag_ids() -> PackedStringArray:
	return _flag_order.duplicate()


func flag_count() -> int:
	return _flags.size()


## 品质加权抽一个素材；weights: {quality_int: weight_float}
func pick_ingredient_by_quality(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var pool: Array[String] = []
	var wts: Array[float] = []
	for id in _ingredients.keys():
		var q := ingredient_quality(str(id))
		var w := float(weights.get(q, weights.get(str(q), 0.0)))
		if w <= 0.0:
			continue
		pool.append(str(id))
		wts.append(w)
	if pool.is_empty():
		# 回退：任意素材等权
		for id in _ingredients.keys():
			pool.append(str(id))
			wts.append(1.0)
	if pool.is_empty():
		return ""
	var total := 0.0
	for w in wts:
		total += w
	var roll := rng.randf() * total
	var acc := 0.0
	for i in pool.size():
		acc += wts[i]
		if roll <= acc:
			return pool[i]
	return pool[pool.size() - 1]


static func _parse_hex_color(hex: String, fallback: Color) -> Color:
	var h := hex.strip_edges()
	if h.is_empty():
		return fallback
	if not h.begins_with("#"):
		h = "#" + h
	if h.length() != 7 and h.length() != 9:
		return fallback
	return Color.html(h)
