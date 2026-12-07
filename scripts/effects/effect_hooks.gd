extends RefCounted
class_name EffectHooks

## 事件钩子名。新效果挂到这些钩子上，而不是 if has_item。
const ON_PICKUP := "on_pickup"
const ON_REMOVE := "on_remove"
const ON_FIRE := "on_fire"
const ON_HIT := "on_hit"
const ON_KILL := "on_kill"
const ON_HURT := "on_hurt"
const ON_TICK := "on_tick"

const ALL := [
	ON_PICKUP,
	ON_REMOVE,
	ON_FIRE,
	ON_HIT,
	ON_KILL,
	ON_HURT,
	ON_TICK,
]
