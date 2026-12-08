extends RefCounted
class_name AmmoDefinition

## 弹药类型数据。新增弹药只加 JSON，不改旧弹药点名逻辑。

const DAMAGE_COUNT_IN_LOAD := "count_in_load"
const DAMAGE_FLAT := "flat"

var id: String = ""
var name: String = ""
var tags: PackedStringArray = PackedStringArray()
var damage_mode: String = DAMAGE_COUNT_IN_LOAD
var flat_damage: float = 1.0
var visual: String = ""
var color: Color = Color(1, 0.55, 0.12, 1)


static func from_dict(d: Dictionary) -> AmmoDefinition:
	var a := AmmoDefinition.new()
	a.id = str(d.get("id", ""))
	a.name = str(d.get("name", a.id))
	a.damage_mode = str(d.get("damage_mode", DAMAGE_COUNT_IN_LOAD))
	a.flat_damage = float(d.get("flat_damage", 1.0))
	a.visual = str(d.get("visual", a.id))
	var raw_tags: Variant = d.get("tags", [])
	if typeof(raw_tags) == TYPE_ARRAY:
		for t in raw_tags:
			a.tags.append(str(t))
	var c: Variant = d.get("color", null)
	if typeof(c) == TYPE_ARRAY and c.size() >= 3:
		var alpha := 1.0 if c.size() < 4 else float(c[3])
		a.color = Color(float(c[0]), float(c[1]), float(c[2]), alpha)
	return a
