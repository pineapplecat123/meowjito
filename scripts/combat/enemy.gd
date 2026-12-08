extends CharacterBody2D
class_name Enemy

## 基础近战怪：持续朝玩家靠近，接触造成伤害；可挂灼烧/减速。

signal died(enemy: Enemy)

var max_hp: float = 20.0
var hp: float = 20.0
var move_speed: float = 90.0
var radius: float = 18.0
var contact_damage: float = 10.0
var contact_cooldown: float = 0.5
var color: Color = Color(0.35, 0.75, 0.95, 1.0)
var tier: String = "normal" ## normal / elite / boss（掉落用）

var _player: Node2D
var _contact_timer: float = 0.0
var _alive: bool = true
var _visual: ColorRect
var _hitbox: Area2D
var _base_speed: float = 90.0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _burn_dps: float = 0.0
var _burn_timer: float = 0.0


func setup(bal: CombatBalance, player: Node2D, pos: Vector2, p_tier: String = "normal") -> void:
	_player = player
	global_position = pos
	tier = p_tier
	max_hp = bal.get_float("enemy", "max_hp", 20.0)
	hp = max_hp
	move_speed = bal.get_float("enemy", "move_speed", 90.0)
	_base_speed = move_speed
	radius = bal.get_float("enemy", "radius", 18.0)
	contact_damage = bal.get_float("enemy", "contact_damage", 10.0)
	contact_cooldown = bal.get_float("enemy", "contact_cooldown", 0.5)
	color = bal.get_color("enemy", "color", color)


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


func apply_slow(factor: float, duration: float) -> void:
	if duration <= 0.0:
		return
	_slow_factor = minf(_slow_factor, clampf(factor, 0.15, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func apply_burn(dps: float, duration: float) -> void:
	if duration <= 0.0 or dps <= 0.0:
		return
	_burn_dps = maxf(_burn_dps, dps)
	_burn_timer = maxf(_burn_timer, duration)


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	var shape := CircleShape2D.new()
	shape.radius = radius
	var cs := CollisionShape2D.new()
	cs.shape = shape
	add_child(cs)
	_visual = ColorRect.new()
	_visual.color = color
	_visual.size = Vector2(radius, radius) * 2.0
	_visual.position = -_visual.size * 0.5
	add_child(_visual)
	_hitbox = Area2D.new()
	_hitbox.collision_layer = 0
	_hitbox.collision_mask = 1 ## 玩家
	_hitbox.monitoring = true
	_hitbox.monitorable = true
	var hs := CollisionShape2D.new()
	var hshape := CircleShape2D.new()
	hshape.radius = radius
	hs.shape = hshape
	_hitbox.add_child(hs)
	add_child(_hitbox)
	_hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_contact_timer = maxf(0.0, _contact_timer - delta)
	_tick_status(delta)
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method("is_alive") and not _player.is_alive():
		velocity = Vector2.ZERO
		return
	var dir := Targeting.direction_toward(global_position, _player.global_position)
	var spd := _base_speed * _slow_factor
	velocity = dir * spd
	move_and_slide()
	_try_contact_damage()


func _tick_status(delta: float) -> void:
	if _slow_timer > 0.0:
		_slow_timer = maxf(0.0, _slow_timer - delta)
		if _slow_timer <= 0.0:
			_slow_factor = 1.0
	if _burn_timer > 0.0 and _burn_dps > 0.0:
		_burn_timer = maxf(0.0, _burn_timer - delta)
		receive_hit(_burn_dps * delta)
		if _burn_timer <= 0.0:
			_burn_dps = 0.0


func receive_hit(amount: float) -> void:
	if not _alive:
		return
	hp -= amount
	if _visual:
		_visual.color = color.lightened(0.35)
		var tw := create_tween()
		tw.tween_property(_visual, "color", color, 0.08)
	if hp <= 0.0:
		_die()


func _try_contact_damage() -> void:
	if _contact_timer > 0.0 or _hitbox == null:
		return
	for body in _hitbox.get_overlapping_bodies():
		_apply_contact(body)


func _on_hitbox_body_entered(body: Node) -> void:
	_apply_contact(body)


func _apply_contact(body: Node) -> void:
	if not _alive or _contact_timer > 0.0:
		return
	if body != null and body.has_method("receive_hit") and body.has_method("is_alive") and body.is_alive():
		body.receive_hit(contact_damage)
		_contact_timer = contact_cooldown


func _die() -> void:
	_alive = false
	died.emit(self)
	queue_free()
