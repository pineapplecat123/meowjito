extends Enemy
class_name WineDemon

## 夜晚抱酒恶魔：靠近吧台 take_bottle，抱酒逃跑；被击杀掉落由 CombatRun 生成可捡酒瓶。

enum DemonPhase { APPROACH, CARRY_FLEE }

var _phase: int = DemonPhase.APPROACH


func setup_demon(
	bal: CombatBalance,
	player: Node2D,
	pos: Vector2,
	p_day_night: DayNightCycle,
	p_bar_center: Vector2,
	_on_drop: Callable = Callable()
) -> void:
	setup(bal, player, pos, "elite")
	day_night = p_day_night
	bar_center = p_bar_center
	is_wine_demon = true
	carrying_bottle = false
	carried_bottles = 0
	steal_radius = 56.0
	_phase = DemonPhase.APPROACH
	color = Color(0.55, 0.12, 0.45, 1.0)
	move_speed = bal.get_float("enemy", "move_speed", 90.0) * 1.15
	_base_speed = move_speed
	max_hp = bal.get_float("enemy", "max_hp", 20.0) * 1.6
	hp = max_hp
	radius = maxf(radius, 20.0)
	_base_radius = radius
	contact_damage = bal.get_float("enemy", "contact_damage", 10.0) * 0.6
	deals_contact_damage = true
	faction = "night_demon"
	_sync_body_shapes()
	set_meta("wine_demon", true)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_contact_timer = maxf(0.0, _contact_timer - delta)
	_tick_status(delta)
	if not _alive:
		return
	if immobile or is_frozen():
		velocity = Vector2.ZERO
		return
	var spd := _base_speed * _slow_factor
	match _phase:
		DemonPhase.APPROACH:
			var dir := Targeting.direction_toward(global_position, bar_center)
			facing_dir = dir
			velocity = dir * spd
			move_and_slide()
			if global_position.distance_to(bar_center) <= steal_radius:
				_try_steal()
		DemonPhase.CARRY_FLEE:
			if _flee_dir.length_squared() < 0.01:
				_flee_dir = (global_position - bar_center).normalized()
				if _flee_dir.length_squared() < 0.01:
					_flee_dir = Vector2.RIGHT
			facing_dir = _flee_dir
			velocity = _flee_dir * spd * 1.25
			move_and_slide()
	_try_contact_damage()
	queue_redraw()


func _try_steal() -> void:
	if carrying_bottle or day_night == null:
		return
	if day_night.take_bottle():
		carrying_bottle = true
		carried_bottles = 1
		_phase = DemonPhase.CARRY_FLEE
		_flee_dir = (global_position - bar_center).normalized()
		if _flee_dir.length_squared() < 0.01:
			_flee_dir = Vector2.RIGHT.rotated(randf() * TAU)
		queue_redraw()
