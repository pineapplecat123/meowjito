extends RefCounted
class_name StatIds

## 属性名约定：全小写蛇形。新增属性时在此登记，避免魔法字符串散落。
const DAMAGE := "damage"
const FIRE_RATE := "fire_rate"
const RANGE := "range"
const MOVE_SPEED := "move_speed"
const MAX_HP := "max_hp"

static func default_base_stats() -> Dictionary:
	return {
		DAMAGE: 10.0,
		FIRE_RATE: 1.0,
		RANGE: 100.0,
		MOVE_SPEED: 200.0,
		MAX_HP: 100.0,
	}
