extends CharacterBody2D
class_name Player

## 玩家：摇杆移动 + 自动射击最近敌人。属性来自 Inventory 管道。

signal died
signal stats_changed
signal fired(bullet: Bullet)

var inventory: Inventory
var balance: CombatBalance

var move_intent: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0

var _alive: bool = true
var _fire_cd: float = 0.0
var _radius: float = 22.0
var _visual: ColorRect
var _color: Color = Color(0.95, 0.45, 0.35, 1.0)
var _bullet_container: Node
var _enemies_provider: Callable


func setup(
	p_inventory: Inventory,
	p_balance: CombatBalance,
	bullet_container: Node,
	enemies_provider: Callable
) -> void:
	inventory = p_inventory
	balance = p_balance
	_bullet_container = bullet_container
	_enemies_provider = enemies_provider
	_radius = balance.get_float("player", "radius", 22.0)
	_color = balance.get_color("player", "color", _color)
	_sync_from_stats()


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


func set_move_intent(dir: Vector2) -> void:
	move_intent = dir


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var shape := CircleShape2D.new()
	shape.radius = _radius
	var cs := CollisionShape2D.new()
	cs.shape = shape
	add_child(cs)
	_visual = ColorRect.new()
	_visual.color = _color
	_visual.size = Vector2(_radius, _radius) * 2.0
	_visual.position = -_visual.size * 0.5
	add_child(_visual)
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 10.0
	add_child(cam)
	cam.make_current()


func _physics_process(delta: float) -> void:
	if not _alive:
		velocity = Vector2.ZERO
		return
	var speed := inventory.get_stat(StatIds.MOVE_SPEED) if inventory else 220.0
	velocity = JoystickMath.move_intent(move_intent, speed)
	move_and_slide()
	_fire_cd = maxf(0.0, _fire_cd - delta)
	_try_auto_fire()


func receive_hit(amount: float) -> void:
	if not _alive:
		return
	hp = maxf(0.0, hp - amount)
	stats_changed.emit()
	if _visual:
		_visual.color = Color(1, 1, 1, 1)
		var tw := create_tween()
		tw.tween_property(_visual, "color", _color, 0.1)
	if inventory:
		var ctx := EffectContext.new()
		ctx.base_damage = amount
		inventory.emit_hook(EffectHooks.ON_HURT, ctx)
	if hp <= 0.0:
		_die()


func _sync_from_stats() -> void:
	if inventory == null:
		return
	max_hp = inventory.get_stat(StatIds.MAX_HP)
	hp = max_hp
	stats_changed.emit()


func _try_auto_fire() -> void:
	if _fire_cd > 0.0 or inventory == null:
		return
	var fire_rate := maxf(0.05, inventory.get_stat(StatIds.FIRE_RATE))
	var max_range := inventory.get_stat(StatIds.RANGE)
	var enemies: Array = _enemies_provider.call() if _enemies_provider.is_valid() else []
	var target := Targeting.find_nearest(global_position, enemies, max_range)
	if target == null:
		return
	var dir := Targeting.direction_toward(global_position, target.global_position)
	if dir == Vector2.ZERO:
		return
	_spawn_bullet(dir)
	_fire_cd = 1.0 / fire_rate
	var ctx := EffectContext.new()
	ctx.base_damage = inventory.get_stat(StatIds.DAMAGE)
	ctx.fire_rate = fire_rate
	ctx.range_value = max_range
	inventory.emit_hook(EffectHooks.ON_FIRE, ctx)


func _spawn_bullet(dir: Vector2) -> void:
	var bullet := Bullet.new()
	var speed := balance.get_float("bullet", "speed", 560.0)
	var life := balance.get_float("bullet", "lifetime", 1.6)
	var br := balance.get_float("bullet", "radius", 6.0)
	var bcol := balance.get_color("bullet", "color", Color(1, 0.92, 0.35, 1))
	var base_dmg := inventory.get_stat(StatIds.DAMAGE)
	bullet.setup(global_position + dir * (_radius + 4.0), dir, speed, base_dmg, life, br, bcol)
	bullet.damage_resolver = func(_target: Node) -> float:
		return inventory.resolve_hit_damage()
	bullet.on_killed = func(_target: Node, dmg: float) -> void:
		var ctx := EffectContext.new()
		ctx.base_damage = dmg
		inventory.emit_hook(EffectHooks.ON_KILL, ctx)
	if _bullet_container:
		_bullet_container.add_child(bullet)
	else:
		add_child(bullet)
	fired.emit(bullet)


func _die() -> void:
	_alive = false
	velocity = Vector2.ZERO
	died.emit()
	stats_changed.emit()
