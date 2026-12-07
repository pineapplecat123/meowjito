extends RefCounted
class_name StatIds

## 属性名约定：全小写蛇形。新增属性时在此登记，避免魔法字符串散落。
const DAMAGE := "damage"
const FIRE_RATE := "fire_rate"
const RANGE := "range"
const MOVE_SPEED := "move_speed"
const MAX_HP := "max_hp"

## 战斗手感默认值（也可被 data/combat_defaults.json 的 player_base 覆盖）。
static func default_base_stats() -> Dictionary:
	return {
		DAMAGE: 10.0,
		FIRE_RATE: 2.0, ## 每秒射击次数
		RANGE: 420.0,
		MOVE_SPEED: 220.0,
		MAX_HP: 100.0,
	}
