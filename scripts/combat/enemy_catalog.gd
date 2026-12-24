extends RefCounted
class_name EnemyCatalog

## 数据驱动读取 data/design/enemy_catalog.json（19 只怪物：4 白天小怪 + 7 七宗罪小 Boss + 8 夜晚恶魔）。

const PATH := "res://data/design/enemy_catalog.json"

const REQUIRED_FIELDS := [
	"id",
	"name",
	"faction",
	"phase",
	"tier",
	"unlock_day",
	"max_hp",
	"move_speed",
	"radius",
	"contact_damage",
	"contact_cooldown",
	"skill_damage",
	"placeholder_color",
	"spawn_weight",
	"group_size",
	"behavior",
	"drops",
]

var schema_version: String = ""
var source_design: String = ""
var baseline_reference: Dictionary = {}
var _enemies: Dictionary = {} ## id -> Dictionary
var _order: PackedStringArray = PackedStringArray()


static func load_default() -> EnemyCatalog:
	var cat := EnemyCatalog.new()
	cat.reload(PATH)
	return cat


func reload(path: String = PATH) -> bool:
	_enemies.clear()
	_order = PackedStringArray()
	schema_version = ""
	source_design = ""
	baseline_reference = {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("EnemyCatalog: 无法读取 %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("EnemyCatalog: %s 不是 JSON 对象" % path)
		return false
	var root: Dictionary = parsed
	schema_version = str(root.get("schema_version", ""))
	source_design = str(root.get("source_design", ""))
	var base_raw: Variant = root.get("baseline_reference", {})
	if typeof(base_raw) == TYPE_DICTIONARY:
		baseline_reference = base_raw
	var list_raw: Variant = root.get("enemies", [])
	if typeof(list_raw) != TYPE_ARRAY:
		push_warning("EnemyCatalog: enemies 字段不是数组")
		return false
	for entry in list_raw:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var eid := str(d.get("id", ""))
		if eid.is_empty():
			continue
		_enemies[eid] = d.duplicate(true)
		_order.append(eid)
	return not _order.is_empty()


func count() -> int:
	return _order.size()


func all_ids() -> PackedStringArray:
	return _order.duplicate()


func has_enemy(id: String) -> bool:
	return _enemies.has(id)


func get_enemy(id: String) -> Dictionary:
	if not _enemies.has(id):
		return {}
	return (_enemies[id] as Dictionary).duplicate(true)


func color_of(id: String, fallback: Color = Color(0.5, 0.5, 0.5, 1.0)) -> Color:
	if not _enemies.has(id):
		return fallback
	var hex := str((_enemies[id] as Dictionary).get("placeholder_color", ""))
	if hex.is_empty():
		return fallback
	return Color.html(hex)


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if _order.is_empty():
		errors.append("catalog is empty")
		return errors
	for eid in _order:
		var d: Dictionary = _enemies[eid]
		for field in REQUIRED_FIELDS:
			if not d.has(field):
				errors.append("%s missing field: %s" % [eid, field])
		if float(d.get("max_hp", 0.0)) <= 0.0:
			errors.append("%s max_hp must be > 0" % eid)
		if float(d.get("move_speed", -1.0)) < 0.0:
			errors.append("%s move_speed must be >= 0" % eid)
		if float(d.get("radius", 0.0)) <= 0.0:
			errors.append("%s radius must be > 0" % eid)
		var beh: Variant = d.get("behavior", {})
		if typeof(beh) != TYPE_DICTIONARY or str((beh as Dictionary).get("type", "")).is_empty():
			errors.append("%s behavior.type missing" % eid)
		var drp: Variant = d.get("drops", {})
		if typeof(drp) != TYPE_DICTIONARY:
			errors.append("%s drops must be Dictionary" % eid)
	return errors


func enemies_for_phase(phase: String, day: int, include_bosses: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for eid in _order:
		var d: Dictionary = _enemies[eid]
		if str(d.get("phase", "")) != phase:
			continue
		if int(d.get("unlock_day", 1)) > day:
			continue
		var tier := str(d.get("tier", "normal"))
		if not include_bosses and (tier == "miniboss" or tier == "boss"):
			continue
		out.append(d.duplicate(true))
	return out


func weighted_pool(phase: String, day: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for eid in _order:
		var d: Dictionary = _enemies[eid]
		if str(d.get("phase", "")) != phase:
			continue
		if int(d.get("unlock_day", 1)) > day:
			continue
		if float(d.get("spawn_weight", 0.0)) <= 0.0:
			continue
		out.append(d.duplicate(true))
	return out


func pick_weighted(phase: String, day: int, rng: RandomNumberGenerator) -> Dictionary:
	var pool := weighted_pool(phase, day)
	if pool.is_empty():
		return {}
	var total := 0.0
	for d in pool:
		total += maxf(0.0, float(d.get("spawn_weight", 0.0)))
	if total <= 0.0:
		return pool[0]
	var roll := rng.randf() * total
	var acc := 0.0
	for d in pool:
		acc += maxf(0.0, float(d.get("spawn_weight", 0.0)))
		if roll <= acc:
			return d
	return pool[pool.size() - 1]


func sin_boss_for_day(day: int) -> Dictionary:
	for eid in _order:
		var d: Dictionary = _enemies[eid]
		if str(d.get("faction", "")) != "day_sin_boss":
			continue
		if _matches_spawn_day(d, day):
			return d.duplicate(true)
	return {}


func night_boss_for_day(day: int) -> Dictionary:
	for eid in _order:
		var d: Dictionary = _enemies[eid]
		if str(d.get("phase", "")) != "night":
			continue
		if str(d.get("tier", "")) != "boss":
			continue
		if _matches_spawn_day(d, day):
			return d.duplicate(true)
	return {}


static func _matches_spawn_day(d: Dictionary, day: int) -> bool:
	var days: Variant = d.get("spawn_days", [])
	if typeof(days) != TYPE_ARRAY:
		return false
	for item in days:
		if int(item) == day:
			return true
	return false
