extends RefCounted
class_name EffectContext

## 事件上下文：钩子可读写字段，实现互不点名的协同。
## 例如 on_hit 可累加 bonus_damage；属性管线算出的 damage 放在 base_damage。

var hook: String = ""
var base_damage: float = 0.0
var bonus_damage: float = 0.0
var fire_rate: float = 0.0
var range_value: float = 0.0
var payload: Dictionary = {}
var tags_present: PackedStringArray = PackedStringArray()


func total_damage() -> float:
	return base_damage + bonus_damage
