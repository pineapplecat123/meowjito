extends Area2D
class_name Bullet

## 弹体：直线飞行；可画橘子瓣外形。

var velocity: Vector2 = Vector2.ZERO
var fallback_damage: float = 1.0
var lifetime: float = 1.6
var radius: float = 10.0
var color: Color = Color(1.0, 0.55, 0.12, 1.0)
var visual_kind: String = "orange_slice"
var ammo_id: String = ""
## func(target: Node) -> float
var damage_resolver: Callable = Callable()
## func(target: Node, damage: float) -> void
var on_killed: Callable = Callable()

var _age: float = 0.0
var _spent: bool = false
var _spin: float = 0.0


func setup(
	p_pos: Vector2,
	p_dir: Vector2,
	p_speed: float,
	p_fallback_damage: float,
	p_lifetime: float,
	p_radius: float,
	p_color: Color,
	p_visual: String = "orange_slice",
	p_ammo_id: String = ""
) -> void:
	global_position = p_pos
	velocity = p_dir.normalized() * p_speed if p_dir.length_squared() > 0.0 else Vector2.ZERO
	fallback_damage = p_fallback_damage
	lifetime = p_lifetime
	radius = p_radius
	color = p_color
	visual_kind = p_visual
	ammo_id = p_ammo_id
	rotation = p_dir.angle() if p_dir.length_squared() > 0.0 else 0.0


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
	body_entered.connect(_on_hit_node)
	area_entered.connect(_on_hit_node)


func _physics_process(delta: float) -> void:
	if _spent:
		return
	global_position += velocity * delta
	_spin += delta * 10.0
	_age += delta
	queue_redraw()
	if _age >= lifetime:
		queue_free()


func _draw() -> void:
	match visual_kind:
		"orange_slice":
			_draw_orange_slice()
		_:
			draw_circle(Vector2.ZERO, radius, color)
			draw_arc(Vector2.ZERO, radius, 0, TAU, 18, Color(0.08, 0.06, 0.05), 2.5, true)


func _draw_orange_slice() -> void:
	var outline := Color(0.08, 0.06, 0.05)
	var r := radius
	var pts := PackedVector2Array([Vector2.ZERO])
	var segs := 10
	var start := -PI * 0.55 + _spin * 0.15
	var end := PI * 0.55 + _spin * 0.15
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var a := lerpf(start, end, t)
		pts.append(Vector2(cos(a), sin(a)) * r)
	for i in pts.size():
		draw_line(pts[i], pts[(i + 1) % pts.size()], outline, 3.0, true)
	draw_colored_polygon(pts, color)
	# 瓣筋
	draw_line(Vector2.ZERO, Vector2(cos((start + end) * 0.5), sin((start + end) * 0.5)) * r * 0.85, Color(1, 0.85, 0.45), 1.5, true)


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
