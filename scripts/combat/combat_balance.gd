extends RefCounted
class_name CombatBalance

## 从 data/combat_defaults.json 读取战斗默认数值，方便调手感。

const PATH := "res://data/combat_defaults.json"

var raw: Dictionary = {}


static func load_defaults() -> CombatBalance:
	var bal := CombatBalance.new()
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		push_warning("CombatBalance: 无法读取 %s，使用内置回退" % PATH)
		bal.raw = {}
		return bal
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	bal.raw = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return bal


func section(name: String) -> Dictionary:
	var v: Variant = raw.get(name, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func player_base_stats() -> Dictionary:
	var base := StatIds.default_base_stats()
	var override := section("player_base")
	for k in override.keys():
		base[str(k)] = float(override[k])
	return base


func get_float(sec: String, key: String, fallback: float) -> float:
	var s := section(sec)
	if s.has(key):
		return float(s[key])
	return fallback


func get_color(sec: String, key: String, fallback: Color) -> Color:
	var s := section(sec)
	if not s.has(key):
		return fallback
	var arr: Variant = s[key]
	if typeof(arr) != TYPE_ARRAY or arr.size() < 3:
		return fallback
	var a := 1.0 if arr.size() < 4 else float(arr[3])
	return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
