extends Area2D
class_name Bullet

## 占位弹体：直线飞行；命中时用外部伤害回调结算（可走道具钩子）。

var velocity: Vector2 = Vector2.ZERO
var fallback_damage: float = 10.0
var lifetime: float = 1.6
var radius: float = 6.0
var color: Color = Color(1.0, 0.92, 0.35, 1.0)
## func(target: Node) -> float
var damage_resolver: Callable = Callable()
## func(target: Node, damage: float) -> void
var on_killed: Callable = Callable()

var _age: float = 0.0
var _spent: bool = false
var _visual: ColorRect


func setup(
	p_pos: Vector2,
	p_dir: Vector2,
	p_speed: float,
	p_fallback_damage: float,
	p_lifetime: float,
	p_radius: float,
	p_color: Color
) -> void:
	global_position = p_pos
	velocity = p_dir.normalized() * p_speed if p_dir.length_squared() > 0.0 else Vector2.ZERO
	fallback_damage = p_fallback_damage
	lifetime = p_lifetime
	radius = p_radius
	color = p_color


func _ready() -> void:
	collision_layer = 4
	collision_mask = 2
	monitoring = true
	monitorable = false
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
	body_entered.connect(_on_hit_node)
	area_entered.connect(_on_hit_node)


func _physics_process(delta: float) -> void:
	if _spent:
		return
	global_position += velocity * delta
	_age += delta
	if _age >= lifetime:
		queue_free()


func _on_hit_node(node: Node) -> void:
	if _spent or node == null or not node.has_method("receive_hit"):
		return
	_spent = true
	var dmg := fallback_damage
	if damage_resolver.is_valid():
		dmg = float(damage_resolver.call(node))
	var was_alive := true
	if node.has_method("is_alive"):
		was_alive = node.is_alive()
	node.receive_hit(dmg)
	if was_alive and node.has_method("is_alive") and not node.is_alive() and on_killed.is_valid():
		on_killed.call(node, dmg)
	queue_free()
