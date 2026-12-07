extends RefCounted
class_name ItemDefinition

## 道具是数据：id、名称、标签、效果列表。不含对其他道具 id 的硬编码。

var id: String = ""
var name: String = ""
var description: String = ""
var tags: PackedStringArray = PackedStringArray()
var effects: Array = [] ## Array[EffectDefinition]


static func from_dict(d: Dictionary) -> ItemDefinition:
	var item := ItemDefinition.new()
	item.id = str(d.get("id", ""))
	item.name = str(d.get("name", item.id))
	item.description = str(d.get("description", ""))
	var raw_tags: Variant = d.get("tags", [])
	if typeof(raw_tags) == TYPE_ARRAY:
		for t in raw_tags:
			item.tags.append(str(t))
	var raw_effects: Variant = d.get("effects", [])
	if typeof(raw_effects) == TYPE_ARRAY:
		for ed in raw_effects:
			if typeof(ed) == TYPE_DICTIONARY:
				item.effects.append(EffectDefinition.from_dict(ed))
	return item


func has_tag(tag: String) -> bool:
	return tag in tags
