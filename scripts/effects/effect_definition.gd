extends RefCounted
class_name EffectDefinition

## 单个效果定义（来自道具 JSON 的 effects[] 一项）。
## kind:
##   - modify_stat: 走属性管道（stage + stat + value）
##   - hook: 注册事件钩子（hook + action + params）

const KIND_MODIFY_STAT := "modify_stat"
const KIND_HOOK := "hook"

## hook action 约定（骨架内置，后续可扩展注册表）
const ACTION_ADD_BONUS_DAMAGE := "add_bonus_damage"
const ACTION_SCALE_BONUS_BY_STAT := "scale_bonus_by_stat"
const ACTION_TAG_FLAG := "tag_flag"

var kind: String = ""
var stage: String = "add"
var stat: String = ""
var value: float = 0.0
var hook: String = ""
var action: String = ""
var params: Dictionary = {}


static func from_dict(d: Dictionary) -> EffectDefinition:
	var e := EffectDefinition.new()
	e.kind = str(d.get("kind", ""))
	e.stage = str(d.get("stage", "add"))
	e.stat = str(d.get("stat", ""))
	e.value = float(d.get("value", 0.0))
	e.hook = str(d.get("hook", ""))
	e.action = str(d.get("action", ""))
	var p: Variant = d.get("params", {})
	e.params = p if typeof(p) == TYPE_DICTIONARY else {}
	return e
