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
var split_dmg_ratio: float = 0.45
var harvest_chance: float = 0.0
var charm_duration: float = 0.0
var freeze_duration: float = 0.0
var poison_dps: float = 0.0
var poison_duration: float = 0.0
var bounces_left: int = 0
var chain_jumps: int = 0
var chain_dmg_ratio: float = 0.0
var mark_duration: float = 0.0
var mark_vuln: float = 0.0
var drill_hits: int = 1

const DRILL_REHIT_INTERVAL := 0.12 ## drill: gap between judgements on the same enemy
const CHAIN_RANGE := 260.0 ## chain: max jump distance (catalog has no range field)
const BOUNCE_SEPARATION := 4.0

var _age: float = 0.0
var _spent: bool = false
var _spin: float = 0.0
var _hit_ids: Dictionary = {}
var _bounce_sep: Dictionary = {} ## nid -> enemy; bounced-off enemies waiting to separate
var _drill_queue: Array = [] ## scheduled drill judgements: {target, left, timer}
var _drill_pending_free: bool = false
var _drill_anchor: Dictionary = {} ## enemies this bullet drilled into; while parked, others are ignored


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
	charm_duration = state.charm_duration()
	freeze_duration = state.freeze_duration()
	poison_dps = state.poison_dps()
	poison_duration = state.poison_duration()
	bounces_left = state.bounce_count()
	chain_jumps = state.chain_jumps()
	chain_dmg_ratio = state.chain_dmg_ratio()
	mark_duration = state.mark_duration()
	mark_vuln = state.mark_vuln()
	drill_hits = state.drill_hits()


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
	if bounces_left > 0:
		_bounce_on_view_edges()
	_release_separated_bounces()
	_tick_drill(delta)
	if _age >= lifetime:
		if _drill_queue.is_empty():
			_expire()
		else:
			velocity = Vector2.ZERO
	elif _drill_pending_free and _drill_queue.is_empty():
		_spent = true
		queue_free()


func _draw() -> void:
	match visual_kind:
		"liquid", "drink", "splash":
			_draw_liquid()
		"orange_slice":
			_draw_liquid()
		_:
			_draw_liquid()


func _draw_liquid() -> void:
	## 圆形弹头 + 后方渐隐拖尾，颜色保留素材叠色。
	var r := radius
	var outline := Color(0.08, 0.06, 0.05, color.a)
	# 拖尾：沿本地 -X（飞行方向后方）画若干渐小渐淡的圆。
	var trail_n := 8
	for i in range(trail_n, 0, -1):
		var t := float(i) / float(trail_n)
		var trail_r := r * lerpf(0.35, 0.85, 1.0 - t)
		var trail_x := -r * (0.55 + t * 2.6)
		var wobble_y := sin(_spin * 2.1 + float(i)) * r * 0.06 * t
		var tc := Color(color.r, color.g, color.b, color.a * lerpf(0.15, 0.55, 1.0 - t))
		draw_circle(Vector2(trail_x, wobble_y), trail_r, tc)
	# 主体圆
	draw_circle(Vector2.ZERO, r, color)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 28, outline, 2.0, true)
	var hi := color.lightened(0.42)
	hi.a = color.a * 0.8
	draw_circle(Vector2(r * 0.28, -r * 0.28), r * 0.32, hi)


func _on_hit_node(node: Node) -> void:
	if _spent or node == null or not node.has_method("receive_hit"):
		return
	var nid := node.get_instance_id()
	# Parked for drill: do not pick up another enemy just because this bullet lingers.
	if _drill_pending_free and not _drill_anchor.has(nid) and pierce_left <= 0 and bounces_left <= 0:
		return
	if _hit_ids.has(nid):
		return
	_hit_ids[nid] = true
	var dmg := _resolve_damage(node)
	dmg = _marked_damage(node, dmg)
	var was_alive := true
	if node.has_method("is_alive"):
		was_alive = node.is_alive()
	node.receive_hit(dmg)
	_apply_status(node)
	if was_alive and node.has_method("is_alive") and not node.is_alive() and on_killed.is_valid():
		on_killed.call(node, dmg)
	if chain_jumps > 0:
		_do_chain(node, dmg)
	if split_on_hit > 0 and spawn_child.is_valid():
		_spawn_splits(dmg)
	if aoe_radius > 0.0:
		_do_aoe(dmg, node)
	# drill: extra judgements of this same bullet on this same enemy, spaced in time.
	if drill_hits > 1 and was_alive and _node_alive(node):
		_drill_anchor[nid] = true
		_drill_queue.append({"target": node, "left": drill_hits - 1, "timer": DRILL_REHIT_INTERVAL})
	if bounces_left > 0:
		bounces_left -= 1
		_reflect_off_enemy(node)
		return
	if pierce_left > 0:
		pierce_left -= 1
		return
	if not _drill_queue.is_empty():
		# Keep the bullet alive (parked) until its drill judgements are done.
		_drill_pending_free = true
		velocity = Vector2.ZERO
		return
	_spent = true
	queue_free()


func _node_alive(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node.has_method("is_alive"):
		return node.is_alive()
	return true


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
	if node.has_method("apply_charm") and charm_duration > 0.0:
		node.apply_charm(charm_duration)
	if node.has_method("apply_freeze") and freeze_duration > 0.0:
		node.apply_freeze(freeze_duration)
	if node.has_method("apply_poison") and poison_dps > 0.0 and poison_duration > 0.0:
		node.apply_poison(poison_dps, poison_duration)
	if node.has_method("apply_mark") and mark_duration > 0.0 and mark_vuln > 0.0:
		node.apply_mark(mark_duration, mark_vuln, get_instance_id())


func _spawn_splits(parent_dmg: float) -> void:
	var n := split_on_hit
	var base_ang := velocity.angle() if velocity.length_squared() > 0.0 else rotation
	var child_dmg := parent_dmg * split_dmg_ratio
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


func _marked_damage(node: Node, dmg: float) -> float:
	## mark: bonus only if the target was branded before this hit, by a different bullet.
	if node != null and is_instance_valid(node) and node.has_method("mark_vuln_for"):
		var vuln := float(node.mark_vuln_for(get_instance_id()))
		if vuln > 0.0:
			return dmg * (1.0 + vuln)
	return dmg


func _enemy_radius(node: Node) -> float:
	var r: Variant = node.get("radius")
	if typeof(r) == TYPE_FLOAT or typeof(r) == TYPE_INT:
		return float(r)
	return 18.0


func view_rect() -> Rect2:
	## Visible screen rect in world coords (camera follows the player).
	var vp := get_viewport()
	if vp == null:
		return Rect2(Vector2.ZERO, Vector2(720.0, 1280.0))
	var size := vp.get_visible_rect().size
	var cam := vp.get_camera_2d()
	if cam != null and is_instance_valid(cam):
		var z := cam.zoom
		if z.x > 0.0 and z.y > 0.0:
			size = Vector2(size.x / z.x, size.y / z.y)
		var c := cam.get_screen_center_position()
		return Rect2(c - size * 0.5, size)
	var inv := vp.get_canvas_transform().affine_inverse()
	var vr := vp.get_visible_rect()
	var a := inv * vr.position
	var b := inv * vr.end
	return Rect2(a, b - a).abs()


func _bounce_on_view_edges() -> void:
	if bounces_left <= 0:
		return
	var vr := view_rect().grow(-radius)
	if vr.size.x <= 0.0 or vr.size.y <= 0.0:
		return
	var bounced := false
	if global_position.x - vr.position.x <= 0.0 and velocity.x < 0.0:
		velocity.x = -velocity.x
		global_position.x = vr.position.x
		bounced = true
	elif vr.end.x - global_position.x <= 0.0 and velocity.x > 0.0:
		velocity.x = -velocity.x
		global_position.x = vr.end.x
		bounced = true
	if global_position.y - vr.position.y <= 0.0 and velocity.y < 0.0:
		velocity.y = -velocity.y
		global_position.y = vr.position.y
		bounced = true
	elif vr.end.y - global_position.y <= 0.0 and velocity.y > 0.0:
		velocity.y = -velocity.y
		global_position.y = vr.end.y
		bounced = true
	if bounced:
		bounces_left -= 1


func _reflect_off_enemy(node: Node) -> void:
	if not (node is Node2D):
		return
	var e := node as Node2D
	var n := global_position - e.global_position
	if n.length_squared() < 0.0001:
		n = -velocity
	if n.length_squared() < 0.0001:
		return
	n = n.normalized()
	if velocity.dot(n) < 0.0:
		velocity = velocity.bounce(n)
	var sep := radius + _enemy_radius(node) + 1.0
	if global_position.distance_to(e.global_position) < sep:
		global_position = e.global_position + n * sep
	_bounce_sep[node.get_instance_id()] = node


func _release_separated_bounces() -> void:
	for nid in _bounce_sep.keys():
		var e: Variant = _bounce_sep[nid]
		if e == null or not is_instance_valid(e) or not _node_alive(e):
			_bounce_sep.erase(nid)
			_hit_ids.erase(nid)
			continue
		var need := radius + _enemy_radius(e) + BOUNCE_SEPARATION
		if global_position.distance_to((e as Node2D).global_position) > need:
			_bounce_sep.erase(nid)
			_hit_ids.erase(nid)


func _tick_drill(delta: float) -> void:
	for i in range(_drill_queue.size() - 1, -1, -1):
		var job: Dictionary = _drill_queue[i]
		var t: Variant = job.get("target")
		if t == null or not is_instance_valid(t) or not _node_alive(t):
			_drill_queue.remove_at(i)
			continue
		job["timer"] = float(job.get("timer", 0.0)) - delta
		if float(job["timer"]) > 0.0:
			continue
		var node: Node = t
		var dmg := _marked_damage(node, _resolve_damage(node))
		var was_alive := _node_alive(node)
		node.receive_hit(dmg)
		_apply_status(node)
		if was_alive and not _node_alive(node) and on_killed.is_valid():
			on_killed.call(node, dmg)
		var left := int(job.get("left", 1)) - 1
		if left <= 0 or not _node_alive(node):
			_drill_queue.remove_at(i)
		else:
			job["left"] = left
			job["timer"] = DRILL_REHIT_INTERVAL


func _do_chain(origin: Node, hit_dmg: float) -> void:
	## chain: from the hit enemy, jump to the nearest other living enemy, chain_jumps times.
	## No target is struck twice in one chain. Status (freeze/poison/mark/...) only on the direct hit.
	if chain_jumps <= 0 or chain_dmg_ratio <= 0.0 or not is_inside_tree():
		return
	if not (origin is Node2D):
		return
	var visited := {origin.get_instance_id(): true}
	var from := origin as Node2D
	var dmg := hit_dmg * chain_dmg_ratio
	for _j in chain_jumps:
		var best: Node2D = null
		var best_d := CHAIN_RANGE
		for n in get_tree().get_nodes_in_group("enemies"):
			if not (n is Node2D) or visited.has(n.get_instance_id()):
				continue
			if not _node_alive(n) or not n.has_method("receive_hit"):
				continue
			var d := from.global_position.distance_to((n as Node2D).global_position)
			if d <= best_d:
				best_d = d
				best = n
		if best == null:
			return
		visited[best.get_instance_id()] = true
		var was_alive := _node_alive(best)
		best.receive_hit(dmg)
		if was_alive and not _node_alive(best) and on_killed.is_valid():
			on_killed.call(best, dmg)
		from = best


func _expire() -> void:
	if _spent:
		return
	if aoe_radius > 0.0:
		_do_aoe(fallback_damage, null)
	_spent = true
	queue_free()
