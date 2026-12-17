extends RefCounted
class_name DayNightCycle

## 昼夜三段循环：白天计时 → 准备(无计时) → 夜晚计时；撑过 7 天胜利。
## 吧台三瓶酒是命：死后有酒则消耗并复活，无酒则失败。

enum Phase { DAY, PREP, NIGHT, VICTORY, DEFEAT }

signal phase_changed(prev: int, next: int)
signal day_changed(day: int)
signal overtime_changed(active: bool)
signal bottles_changed(current: int, maximum: int)
signal game_ended(victory: bool)

const MAX_DAYS := 7
const DEFAULT_DAY_DURATION := 90.0
const DEFAULT_NIGHT_DURATION := 90.0
const DEFAULT_OVERTIME_DPS := 6.0

var phase: int = Phase.DAY
var day: int = 1
var day_duration: float = DEFAULT_DAY_DURATION
var night_duration: float = DEFAULT_NIGHT_DURATION
var overtime_dps: float = DEFAULT_OVERTIME_DPS
var phase_elapsed: float = 0.0
var is_overtime: bool = false
var player_in_bar: bool = false

var bar_bottles: int = 3
var max_bottles: int = 3

var _ended: bool = false


func _init(
	p_day_duration: float = DEFAULT_DAY_DURATION,
	p_night_duration: float = DEFAULT_NIGHT_DURATION,
	p_overtime_dps: float = DEFAULT_OVERTIME_DPS,
	p_bottles: int = 3
) -> void:
	day_duration = maxf(0.1, p_day_duration)
	night_duration = maxf(0.1, p_night_duration)
	overtime_dps = maxf(0.0, p_overtime_dps)
	max_bottles = maxi(1, p_bottles)
	bar_bottles = max_bottles
	phase = Phase.DAY
	day = 1
	phase_elapsed = 0.0
	is_overtime = false
	_ended = false


func reset() -> void:
	var prev := phase
	phase = Phase.DAY
	day = 1
	phase_elapsed = 0.0
	_set_overtime(false)
	bar_bottles = max_bottles
	_ended = false
	player_in_bar = false
	bottles_changed.emit(bar_bottles, max_bottles)
	day_changed.emit(day)
	if prev != phase:
		phase_changed.emit(prev, phase)


func is_terminal() -> bool:
	return phase == Phase.VICTORY or phase == Phase.DEFEAT or _ended


func phase_name() -> String:
	match phase:
		Phase.DAY:
			return "白天"
		Phase.PREP:
			return "准备"
		Phase.NIGHT:
			return "夜晚"
		Phase.VICTORY:
			return "胜利"
		Phase.DEFEAT:
			return "失败"
		_:
			return "?"


func phase_duration() -> float:
	match phase:
		Phase.DAY:
			return day_duration
		Phase.NIGHT:
			return night_duration
		_:
			return 0.0


func phase_remaining() -> float:
	var dur := phase_duration()
	if dur <= 0.0:
		return 0.0
	return maxf(0.0, dur - phase_elapsed)


## 时钟字符串。白天 05:00→17:00，夜晚 17:00→05:00；准备阶段停在 17:00。
func clock_text() -> String:
	match phase:
		Phase.DAY:
			return _format_clock(_lerp_minutes(5 * 60, 17 * 60, _day_progress()))
		Phase.PREP:
			return "17:00"
		Phase.NIGHT:
			# 17:00 → 24:00 → 05:00 = 12 小时
			var mins := _lerp_minutes(17 * 60, 17 * 60 + 12 * 60, _night_progress())
			mins = int(mins) % (24 * 60)
			return _format_clock(mins)
		Phase.VICTORY, Phase.DEFEAT:
			return "--:--"
		_:
			return "--:--"


func set_player_in_bar(inside: bool) -> void:
	if player_in_bar == inside:
		return
	player_in_bar = inside
	if phase == Phase.DAY and is_overtime and player_in_bar:
		_enter_prep()


## 每帧推进计时。返回本帧应扣的超时伤害（仅白天超时且不在酒吧时 > 0）。
func tick(delta: float) -> float:
	if _ended or phase == Phase.VICTORY or phase == Phase.DEFEAT:
		return 0.0
	if phase == Phase.PREP:
		return 0.0
	if delta <= 0.0:
		return 0.0

	if phase == Phase.DAY:
		if is_overtime:
			return overtime_dps * delta if not player_in_bar else 0.0
		phase_elapsed = minf(day_duration, phase_elapsed + delta)
		if phase_elapsed >= day_duration:
			if player_in_bar:
				_enter_prep()
				return 0.0
			_set_overtime(true)
			return 0.0
		return 0.0

	if phase == Phase.NIGHT:
		phase_elapsed = minf(night_duration, phase_elapsed + delta)
		if phase_elapsed >= night_duration:
			_complete_night()
		return 0.0

	return 0.0


## 准备阶段点「开始营业」。
func start_business() -> bool:
	if phase != Phase.PREP or _ended:
		return false
	_set_phase(Phase.NIGHT)
	phase_elapsed = 0.0
	return true


func take_bottle() -> bool:
	if bar_bottles <= 0:
		return false
	bar_bottles -= 1
	bottles_changed.emit(bar_bottles, max_bottles)
	return true


func return_bottle() -> bool:
	if bar_bottles >= max_bottles:
		return false
	bar_bottles += 1
	bottles_changed.emit(bar_bottles, max_bottles)
	return true


## 玩家死亡：有酒则喝掉一瓶并复活（返回 true）；无酒则失败（返回 false）。
func on_player_died() -> bool:
	if _ended:
		return false
	if bar_bottles > 0:
		bar_bottles -= 1
		bottles_changed.emit(bar_bottles, max_bottles)
		return true
	_set_phase(Phase.DEFEAT)
	_ended = true
	game_ended.emit(false)
	return false


func force_victory() -> void:
	if _ended:
		return
	_set_phase(Phase.VICTORY)
	_ended = true
	game_ended.emit(true)


func force_defeat() -> void:
	if _ended:
		return
	_set_phase(Phase.DEFEAT)
	_ended = true
	game_ended.emit(false)


func _enter_prep() -> void:
	_set_overtime(false)
	phase_elapsed = 0.0
	_set_phase(Phase.PREP)


func _complete_night() -> void:
	if day >= MAX_DAYS:
		_set_phase(Phase.VICTORY)
		_ended = true
		game_ended.emit(true)
		return
	day += 1
	day_changed.emit(day)
	phase_elapsed = 0.0
	_set_overtime(false)
	_set_phase(Phase.DAY)


func _set_phase(next: int) -> void:
	if phase == next:
		return
	var prev := phase
	phase = next
	phase_changed.emit(prev, next)


func _set_overtime(active: bool) -> void:
	if is_overtime == active:
		return
	is_overtime = active
	overtime_changed.emit(is_overtime)


func _day_progress() -> float:
	if day_duration <= 0.0:
		return 1.0
	return clampf(phase_elapsed / day_duration, 0.0, 1.0)


func _night_progress() -> float:
	if night_duration <= 0.0:
		return 1.0
	return clampf(phase_elapsed / night_duration, 0.0, 1.0)


func _lerp_minutes(start_min: int, end_min: int, t: float) -> int:
	return int(round(lerpf(float(start_min), float(end_min), clampf(t, 0.0, 1.0))))


func _format_clock(total_minutes: int) -> String:
	var mins := posmod(total_minutes, 24 * 60)
	var h := int(mins / 60.0)
	var m := mins % 60
	return "%02d:%02d" % [h, m]
