extends RefCounted
class_name StatModifier

## 修饰阶段：先全部 ADD，再全部 MULTIPLY，最后 OVERRIDE。
enum Stage { ADD = 0, MULTIPLY = 1, OVERRIDE = 2 }

var stage: int = Stage.ADD
var stat_id: String = ""
var value: float = 0.0
## 来源道具 id，仅用于调试与稳定排序，不参与协同逻辑。
var source_item_id: String = ""
var order_index: int = 0


func _init(
	p_stage: int = Stage.ADD,
	p_stat_id: String = "",
	p_value: float = 0.0,
	p_source_item_id: String = "",
	p_order_index: int = 0
) -> void:
	stage = p_stage
	stat_id = p_stat_id
	value = p_value
	source_item_id = p_source_item_id
	order_index = p_order_index


static func stage_from_string(s: String) -> int:
	match s:
		"add":
			return Stage.ADD
		"multiply":
			return Stage.MULTIPLY
		"override":
			return Stage.OVERRIDE
		_:
			push_warning("未知修饰阶段 '%s'，回退为 add" % s)
			return Stage.ADD
