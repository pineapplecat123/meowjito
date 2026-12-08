extends Area2D
class_name Bullet

## 弹体：直线飞行；默认液体飞溅外形（颜色由装填素材决定）。

var velocity: Vector2 = Vector2.ZERO
var fallback_damage: float = 1.0
var lifetime: float = 1.6
var radius: float = 10.0
var color: Color = Color(1.0, 0.55, 0.12, 1.0)
var visual_kind: String = "liquid"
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
	p_visual: String = "liquid",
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
		"liquid", "drink", "splash":
			_draw_liquid()
		"orange_slice":
			# 兼容旧调用：射出物也改走液体外形
			_draw_liquid()
		_:
			_draw_liquid()


func _draw_liquid() -> void:
	## 液体弹：沿飞行方向拉长的水滴 + 尾迹，颜色保留素材叠色。
	var outline := Color(0.08, 0.06, 0.05, color.a)
	var r := radius
	var wobble := sin(_spin * 1.7) * 0.12
	var tail := Vector2(-r * 1.15, 0.0)
	var pts := PackedVector2Array()
	var segs := 14
	for i in range(segs + 1):
		var u := float(i) / float(segs)
		var a := lerpf(-PI * 0.85, PI * 0.85, u) + wobble
		var rr := r * (0.72 + 0.28 * cos(a * 0.5))
		# 前端更尖、尾部略扁
		var taper := 1.0 + 0.45 * cos(clampf(a, -PI, PI) * 0.55)
		var p := Vector2(cos(a) * rr * taper, sin(a) * rr * 0.78)
		p.x += r * 0.18
		pts.append(p)
	# 闭合到尾部
	pts.append(tail + Vector2(0, 0))
	draw_colored_polygon(pts, color)
	for i in pts.size():
		draw_line(pts[i], pts[(i + 1) % pts.size()], outline, 2.0, true)
	# 高光
	var hi := color.lightened(0.4)
	hi.a = color.a * 0.75
	draw_circle(Vector2(r * 0.25, -r * 0.22), r * 0.28, hi)
	# 尾迹小滴
	var drip := Color(color.r, color.g, color.b, color.a * 0.55)
	draw_circle(Vector2(-r * 0.95, sin(_spin) * r * 0.15), r * 0.28, drip)
	draw_circle(Vector2(-r * 1.35, -sin(_spin * 1.3) * r * 0.12), r * 0.16, Color(drip.r, drip.g, drip.b, drip.a * 0.7))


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
