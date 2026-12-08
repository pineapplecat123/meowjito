extends Area2D
class_name Bullet

## 液体弹：杯型发数/弹道 + shotState flag 效果（优先原 10 flag）。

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
## 分裂子弹生成：func(origin: Vector2, dir: Vector2, dmg: float, child_state: Dictionary) -> void
var spawn_child: Callable = Callable()
## 范围伤查询：func(origin: Vector2, radius: float) -> Array
var aoe_query: Callable = Callable()
## 追踪目标：func() -> Node2D
var homing_target: Callable = Callable()

var pierce_left: int = 0
var split_on_hit: int = 0
var aoe_radius: float = 0.0
var aoe_damage_ratio: float = 0.0
var burn_dps: float = 0.0
var burn_duration: float = 0.0
var slow_factor: float = 1.0
var slow_duration: float = 0.0
var homing: float = 0.0
var curve_rate: float = 0.0
var is_split_child: bool = false
var harvest_chance: float = 0.0

var _age: float = 0.0
var _spent: bool = false
var _spin: float = 0.0
var _hit_ids: Dictionary = {}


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


func apply_shot_flags(state: ShotState) -> void:
	if state == null:
		return
	pierce_left = state.pierce_count()
	split_on_hit = 0 if is_split_child else state.split_count()
	aoe_radius = state.aoe_radius()
	aoe_damage_ratio = state.aoe_damage_ratio()
	burn_dps = state.burn_dps()
	burn_duration = state.burn_duration()
	slow_factor = state.slow_factor()
	slow_duration = state.slow_duration()
	homing = state.homing_strength()
	curve_rate = state.curve_strength()
	harvest_chance = state.harvest_bonus_chance()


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
	if curve_rate != 0.0:
		velocity = velocity.rotated(curve_rate * delta)
	if homing > 0.0 and homing_target.is_valid():
		var tgt: Variant = homing_target.call()
		if tgt != null and is_instance_valid(tgt) and tgt is Node2D:
			var desired := ((tgt as Node2D).global_position - global_position).normalized()
			var speed := velocity.length()
			if speed > 0.0:
				var cur := velocity / speed
				var blended := cur.lerp(desired, clampf(homing * delta, 0.0, 1.0)).normalized()
				velocity = blended * speed
	global_position += velocity * delta
	if velocity.length_squared() > 0.0001:
		rotation = velocity.angle()
	_spin += delta * 10.0
	_age += delta
	queue_redraw()
	if _age >= lifetime:
		_expire()


func _draw() -> void:
	match visual_kind:
		"liquid", "drink", "splash":
			_draw_liquid()
		"orange_slice":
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
		var taper := 1.0 + 0.45 * cos(clampf(a, -PI, PI) * 0.55)
		var p := Vector2(cos(a) * rr * taper, sin(a) * rr * 0.78)
		p.x += r * 0.18
		pts.append(p)
	pts.append(tail + Vector2(0, 0))
	draw_colored_polygon(pts, color)
	for i in pts.size():
		draw_line(pts[i], pts[(i + 1) % pts.size()], outline, 2.0, true)
	var hi := color.lightened(0.4)
	hi.a = color.a * 0.75
	draw_circle(Vector2(r * 0.25, -r * 0.22), r * 0.28, hi)
	var drip := Color(color.r, color.g, color.b, color.a * 0.55)
	draw_circle(Vector2(-r * 0.95, sin(_spin) * r * 0.15), r * 0.28, drip)
	draw_circle(Vector2(-r * 1.35, -sin(_spin * 1.3) * r * 0.12), r * 0.16, Color(drip.r, drip.g, drip.b, drip.a * 0.7))


func _on_hit_node(node: Node) -> void:
	if _spent or node == null or not node.has_method("receive_hit"):
		return
	var nid := node.get_instance_id()
	if _hit_ids.has(nid):
		return
	_hit_ids[nid] = true
	var dmg := _resolve_damage(node)
	var was_alive := true
	if node.has_method("is_alive"):
		was_alive = node.is_alive()
	node.receive_hit(dmg)
	_apply_status(node)
	if was_alive and node.has_method("is_alive") and not node.is_alive() and on_killed.is_valid():
		on_killed.call(node, dmg)
	if split_on_hit > 0 and spawn_child.is_valid():
		_spawn_splits(dmg)
	if aoe_radius > 0.0:
		_do_aoe(dmg, node)
	if pierce_left > 0:
		pierce_left -= 1
		return
	_spent = true
	queue_free()


func _resolve_damage(node: Node) -> float:
	var dmg := fallback_damage
	if damage_resolver.is_valid():
		dmg = float(damage_resolver.call(node))
	return dmg


func _apply_status(node: Node) -> void:
	if node.has_method("apply_burn") and burn_dps > 0.0 and burn_duration > 0.0:
		node.apply_burn(burn_dps, burn_duration)
	if node.has_method("apply_slow") and slow_duration > 0.0 and slow_factor < 0.999:
		node.apply_slow(slow_factor, slow_duration)


func _spawn_splits(parent_dmg: float) -> void:
	var n := split_on_hit
	var base_ang := velocity.angle() if velocity.length_squared() > 0.0 else rotation
	var child_dmg := parent_dmg * 0.45
	for i in n:
		var t := 0.0 if n == 1 else float(i) / float(n - 1)
		var ang := lerpf(-0.55, 0.55, t) if n > 1 else 0.0
		var dir := Vector2.from_angle(base_ang + ang)
		spawn_child.call(global_position, dir, child_dmg)


func _do_aoe(parent_dmg: float, exclude: Node) -> void:
	if not aoe_query.is_valid():
		return
	var targets: Variant = aoe_query.call(global_position, aoe_radius)
	if typeof(targets) != TYPE_ARRAY:
		return
	var splash := parent_dmg * aoe_damage_ratio
	for t in targets:
		if t == null or t == exclude:
			continue
		if not (t is Node) or not (t as Node).has_method("receive_hit"):
			continue
		var node: Node = t
		var nid := node.get_instance_id()
		if _hit_ids.has(nid):
			continue
		_hit_ids[nid] = true
		node.receive_hit(splash)
		_apply_status(node)


func _expire() -> void:
	if _spent:
		return
	if aoe_radius > 0.0:
		_do_aoe(fallback_damage, null)
	_spent = true
	queue_free()
