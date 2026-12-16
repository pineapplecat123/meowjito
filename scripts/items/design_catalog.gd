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


## ---- item_catalog v0.0.3 结构化字段 ----

## 战斗侧已实装的 flag（原 10 个 + 拆出的 homing）。其余创意 flag 留在表里，代码侧不进掉落池。
const LIVE_FLAGS := [
	"pierce", "split", "aoe", "burn", "slow", "haste", "homing", "sticky", "curve", "harvest", "rage",
	"charm",
	"freeze", "poison", "bounce", "chain", "mark", "drill",
	# Placeholder props from catalog v0.0.9. They drop and load, and still fire the current liquid bullet.
	"flatten", "stretch", "twist", "extra_shot", "drag", "rapid", "sluggish",
	"beam", "giant", "blade", "lob", "tether", "swallow", "burst_ring", "liquid_ring",
	"four_way", "diagonal", "sky_drop", "linger_bounce",
]


static func is_live_flag(flag: String) -> bool:
	return LIVE_FLAGS.has(flag)


func ingredient_in_drop_pool(id: String) -> bool:
	return is_live_flag(ingredient_flag(id))


func ingredient_tier(id: String) -> int:
	var d: Dictionary = get_ingredient(id)
	return maxi(1, int(d.get("tier", d.get("quality", 1))))


func ingredient_params(id: String) -> Dictionary:
	var d: Dictionary = get_ingredient(id)
	var p: Variant = d.get("params", {})
	return p if typeof(p) == TYPE_DICTIONARY else {}


func ingredient_tradeoffs(id: String) -> Dictionary:
	var d: Dictionary = get_ingredient(id)
	var t: Variant = d.get("tradeoffs", {})
	return t if typeof(t) == TYPE_DICTIONARY else {}


## rules.drops[kind]：{chance, count, extra_chance, quality_weights, extra_quality_weights}
func drop_rule(kind: String) -> Dictionary:
	var drops: Variant = rules.get("drops", {})
	if typeof(drops) != TYPE_DICTIONARY:
		return {}
	var r: Variant = (drops as Dictionary).get(kind, {})
	return r if typeof(r) == TYPE_DICTIONARY else {}


## rules.patterns[pattern]：{projectiles_per_shot, spread_deg, spacing_px, cone_deg, dmg_apply}
func pattern_rule(pattern: String) -> Dictionary:
	var pats: Variant = rules.get("patterns", {})
	if typeof(pats) != TYPE_DICTIONARY:
		return {}
	var r: Variant = (pats as Dictionary).get(pattern, {})
	return r if typeof(r) == TYPE_DICTIONARY else {}


func shaker_params(id: String) -> Dictionary:
	var d: Dictionary = get_shaker(id)
	var p: Variant = d.get("params", {})
	return p if typeof(p) == TYPE_DICTIONARY else {}


## ---- 开局调酒器三选一（item_catalog v0.0.4 rules.start_shaker_pick）----

func start_pick_rule() -> Dictionary:
	var r: Variant = rules.get("start_shaker_pick", {})
	return r if typeof(r) == TYPE_DICTIONARY else {}


func start_pick_enabled() -> bool:
	return bool(start_pick_rule().get("enabled", false))


## 开局可选杯：rules.start_shaker_pick.choices，过滤掉表里不存在的 id。
func start_pick_choices() -> PackedStringArray:
	var out := PackedStringArray()
	var raw: Variant = start_pick_rule().get("choices", [])
	if typeof(raw) == TYPE_ARRAY:
		for c in raw:
			var id := str(c)
			if _shakers.has(id) and not out.has(id):
				out.append(id)
	return out


## 卡面文案：card_ui[id] 覆盖 shaker 自身字段。
func start_card(id: String) -> Dictionary:
	var cup := get_shaker(id)
	var ui: Variant = start_pick_rule().get("card_ui", {})
	var card: Dictionary = {}
	if typeof(ui) == TYPE_DICTIONARY and (ui as Dictionary).get(id) is Dictionary:
		card = (ui as Dictionary)[id]
	return {
		"id": id,
		"name": str(card.get("name", cup.get("name", id))),
		"shots": int(card.get("shots", cup.get("shots", 0))),
		"pattern_text": str(card.get("pattern_text", cup.get("pattern", ""))),
		"feel": str(card.get("feel", cup.get("start_card", ""))),
	}


## 局内可掉落的杯子池。开局三选一只决定初始装备：未选中的开局杯仍可掉；twin/mortar/atomizer 仍掉。
## 只排除本局已装备的杯子。
func droppable_shaker_ids(equipped_id: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for id in all_shaker_ids():
		if str(id) == equipped_id:
			continue
		out.append(str(id))
	return out


## 品质加权抽一个素材；weights: {quality_int: weight_float}
func pick_ingredient_by_quality(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var pool: Array[String] = []
	var wts: Array[float] = []
	for id in _ingredients.keys():
		if not ingredient_in_drop_pool(str(id)):
			continue
		var q := ingredient_quality(str(id))
		var w := float(weights.get(q, weights.get(str(q), 0.0)))
		if w <= 0.0:
			continue
		# tradeoffs.drop_weight：该素材进入掉落池的相对权重乘数
		var dw: Variant = ingredient_tradeoffs(str(id)).get("drop_weight", 1.0)
		w *= maxf(0.0, float(dw))
		if w <= 0.0:
			continue
		pool.append(str(id))
		wts.append(w)
	if pool.is_empty():
		# 回退：已实装 flag 的素材等权
		for id in _ingredients.keys():
			if ingredient_in_drop_pool(str(id)):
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
