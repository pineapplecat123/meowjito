extends RefCounted
class_name ReloadCycle

## 装弹展示状态机纯逻辑：一发一发展示 → 摇杯 → 射击。便于单测。

enum Phase { READY, SHOWING, SHAKING, FIRING, DONE }

var phase: int = Phase.READY
var load_ids: Array[String] = []
var show_index: int = 0 ## 正在展示的下标
var timer: float = 0.0
var show_seconds: float = 0.65
var shake_seconds: float = 0.48


func start(p_load: Array, p_show_seconds: float, p_shake_seconds: float) -> void:
	load_ids.clear()
	for id in p_load:
		load_ids.append(str(id))
	show_seconds = maxf(0.05, p_show_seconds)
	shake_seconds = maxf(0.05, p_shake_seconds)
	show_index = 0
	if load_ids.is_empty():
		phase = Phase.DONE
		timer = 0.0
		return
	phase = Phase.SHOWING
	timer = show_seconds


func tick(delta: float) -> void:
	if phase == Phase.DONE or phase == Phase.READY or phase == Phase.FIRING:
		return
	timer -= delta
	if timer > 0.0:
		return
	match phase:
		Phase.SHOWING:
			show_index += 1
			if show_index >= load_ids.size():
				phase = Phase.SHAKING
				timer = shake_seconds
			else:
				timer = show_seconds
		Phase.SHAKING:
			phase = Phase.FIRING
			timer = 0.0


func current_show_id() -> String:
	if phase != Phase.SHOWING or show_index < 0 or show_index >= load_ids.size():
		return ""
	return load_ids[show_index]


func showing_progress() -> float:
	## 0 刚举起，1 即将丢进杯。
	if phase != Phase.SHOWING or show_seconds <= 0.0:
		return 0.0
	return 1.0 - clampf(timer / show_seconds, 0.0, 1.0)
