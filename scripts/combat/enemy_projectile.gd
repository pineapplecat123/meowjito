extends Node2D
class_name EnemyProjectile

## 敌方投射物：用于嫉妒模仿弹、色欲迷雾魅惑弹、傲慢 8 向环形弹幕。

var velocity: Vector2 = Vector2.ZERO
var damage: float = 10.0
var radius: float = 8.0
var lifetime: float = 3.0
var kind: String = "orb" ## mimic / charm_orb / pride_ring
var tint: Color = Color(0.95, 0.8, 0.25, 1.0)
var mimicked_flags: PackedStringArray = PackedStringArray()

## 命中附加效果
var invert_duration: float = 0.0
var pull_origin: Vector2 = Vector2.ZERO
var pull_strength: float = 0.0
var slow_mul: float = 1.0
var slow_duration: float = 0.0

var _player: Node2D
var _alive: bool = true


func setup(
	pos: Vector2,
	dir: Vector2,
	speed: float,
	p_damage: float,
	p_player: Node2D,
	p_kind: String = "orb",
	p_tint: Color = Color(0.95, 0.8, 0.25, 1.0),
	p_radius: float = 8.0
) -> void:
	global_position = pos
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
	velocity = d * maxf(10.0, speed)
	damage = maxf(0.0, p_damage)
	_player = p_player
	kind = p_kind
	tint = p_tint
	radius = maxf(4.0, p_radius)
	z_index = 4
	queue_redraw()


func _ready() -> void:
	add_to_group("enemy_projectiles")


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	lifetime -= delta
	if lifetime <= 0.0:
		_alive = false
		queue_free()
		return
	global_position += velocity * delta
	_check_player_hit()
	queue_redraw()


func _check_player_hit() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method("is_alive") and not _player.is_alive():
		return
	var pr := 28.0
	var raw_r: Variant = _player.get("_radius")
	if typeof(raw_r) == TYPE_FLOAT or typeof(raw_r) == TYPE_INT:
		pr = float(raw_r)
	if global_position.distance_to(_player.global_position) <= radius + pr:
		_hit_player()


func _hit_player() -> void:
	_alive = false
	if _player.has_method("receive_hit") and damage > 0.0:
		_player.receive_hit(damage)
	if invert_duration > 0.0 and _player.has_method("apply_control_invert"):
		_player.apply_control_invert(invert_duration)
	if pull_strength > 0.0 and _player.has_method("apply_pull_impulse"):
		_player.apply_pull_impulse(pull_origin, pull_strength)
	if slow_mul < 0.999 and slow_duration > 0.0 and _player.has_method("apply_external_slow"):
		_player.apply_external_slow(slow_mul, slow_duration)
	queue_free()


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius * 1.45, Color(tint.r, tint.g, tint.b, 0.28))
	draw_circle(Vector2.ZERO, radius, tint)
	draw_circle(Vector2(-radius * 0.25, -radius * 0.25), radius * 0.35, Color(1.0, 1.0, 1.0, 0.72))
	if kind == "charm_orb":
		draw_arc(Vector2.ZERO, radius * 1.3, 0.0, TAU, 20, Color(1.0, 0.72, 0.85, 0.8), 2.0, true)
	elif kind == "pride_ring":
		draw_arc(Vector2.ZERO, radius * 1.15, 0.0, TAU, 16, Color(1.0, 0.95, 0.6, 0.9), 2.0, true)
