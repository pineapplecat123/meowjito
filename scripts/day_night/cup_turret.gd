extends Node2D
class_name CupTurret

## 杯子炮塔实体：空杯不射；装入道具后按 ShotState.merge 自动瞄准射击。

const RANGE := 420.0
const BASE_INTERVAL := 0.55
const MUZZLE := 22.0

var turret_id: String = ""
var props: Array[String] = []
var design: DesignCatalog
var balance: CombatBalance
var bullet_parent: Node
var enemies_provider: Callable = Callable()
var enabled: bool = true

var _shot_state: ShotState
var _fire_timer: float = 0.0
var _radius: float = 22.0


func setup(
	p_id: String,
	pos: Vector2,
	p_props: Array,
	p_design: DesignCatalog,
	p_balance: CombatBalance,
	p_bullets: Node,
	p_enemies: Callable
) -> void:
	turret_id = p_id
	global_position = pos
	design = p_design
	balance = p_balance
	bullet_parent = p_bullets
	enemies_provider = p_enemies
	set_props(p_props)
	queue_redraw()


func set_props(p_props: Array) -> void:
	props.clear()
	for p in p_props:
		props.append(str(p))
	_shot_state = ShotState.merge(design, props) if design != null and not props.is_empty() else null
	_fire_timer = 0.15
	queue_redraw()


func is_empty_cup() -> bool:
	return props.is_empty()


func can_fire() -> bool:
	return enabled and not props.is_empty() and _shot_state != null and bullet_parent != null


func _physics_process(delta: float) -> void:
	if not can_fire():
		return
	_fire_timer = maxf(0.0, _fire_timer - delta)
	if _fire_timer > 0.0:
		return
	var enemies: Array = enemies_provider.call() if enemies_provider.is_valid() else []
	var target := Targeting.find_nearest(global_position, enemies, RANGE)
	if target == null:
		return
	var dir := Targeting.direction_toward(global_position, target.global_position)
	if dir == Vector2.ZERO:
		return
	_fire_at(dir)
	var rate := 1.0
	if _shot_state:
		rate = maxf(0.25, _shot_state.fire_rate_multiplier())
	_fire_timer = BASE_INTERVAL / rate


func _fire_at(dir: Vector2) -> void:
	var state := _shot_state if _shot_state else ShotState.new()
	var shot_base := balance.get_float("bullet", "base_damage", 1.0) if balance else 1.0
	var dmg := shot_base * state.damage_multiplier(1.0)
	var speed := balance.get_float("bullet", "speed", 420.0) if balance else 420.0
	var life := balance.get_float("bullet", "lifetime", 1.4) if balance else 1.4
	var br := balance.get_float("bullet", "radius", 10.0) if balance else 10.0
	var col := state.base_color if state else Color(0.75, 0.85, 0.95, 1.0)
	var pattern := "straight"
	var spread := 0.12
	var dirs := ShakerPattern.directions(pattern, dir, spread)
	for d in dirs:
		var bullet := Bullet.new()
		bullet.setup(
			global_position + d * MUZZLE,
			d,
			speed,
			dmg,
			life,
			br,
			col,
			"liquid",
			"tin"
		)
		bullet.apply_shot_flags(state)
		bullet.homing_target = func() -> Node2D:
			var list: Array = enemies_provider.call() if enemies_provider.is_valid() else []
			return Targeting.find_nearest(bullet.global_position, list, 520.0)
		bullet.aoe_query = func(origin: Vector2, rad: float) -> Array:
			var out: Array = []
			var list: Array = enemies_provider.call() if enemies_provider.is_valid() else []
			for e in list:
				if e is Node2D and (e as Node2D).global_position.distance_to(origin) <= rad:
					out.append(e)
			return out
		bullet_parent.add_child(bullet)


func _draw() -> void:
	var fill := Color(0.7, 0.75, 0.8, 0.95) if props.is_empty() else Color(0.45, 0.75, 0.95, 0.98)
	var rim := Color(0.95, 0.9, 0.55, 1.0) if not props.is_empty() else Color(0.6, 0.6, 0.65, 1.0)
	draw_circle(Vector2.ZERO, _radius, fill)
	draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 32, rim, 3.0)
	draw_rect(Rect2(Vector2(-10, -_radius - 6), Vector2(20, 10)), rim, true)
	if not props.is_empty():
		draw_circle(Vector2(0, -4), 6.0, Color(1.0, 1.0, 1.0, 0.55))
		var n := mini(props.size(), 4)
		for i in n:
			var a := -PI * 0.5 + float(i) * 0.4
			draw_circle(Vector2(cos(a), sin(a)) * 10.0, 3.0, Color(0.95, 0.55, 0.3, 1.0))
