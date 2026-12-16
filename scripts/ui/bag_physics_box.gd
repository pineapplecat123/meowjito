class_name BagPhysicsBox
extends Control
## Physics for bullets still in the draw pile: gravity, collisions, walls.
## Ported disc physics inside a Control, no RigidBody2D.
## Ammo id is a string.

signal ball_clicked(ammo_id: String)

const GRAVITY := 1800.0
const DEFAULT_RADIUS := 34.0
const MIN_RADIUS := 20.0
const RESTITUTION := 0.28
const WALL_FRICTION := 0.82
const AIR_DRAG := 0.995
const SLEEP_SPEED := 14.0
const WALL_PAD := 10.0
const SPAWN_JITTER := 60.0
const SOLVER_ITERATIONS := 3

## Keep simulating while the backpack is closed so items are already settled when it opens.
var simulate_when_hidden: bool = true

var color_lookup: Callable = Callable()  ## (ammo_id: String) -> Color
var name_lookup: Callable = Callable()  ## (ammo_id: String) -> String

var _balls: Array = []  # each: {id:String, pos:Vector2, vel:Vector2, r:float, asleep:bool, freeze:int}
var _pending_spawn: Array[String] = []  # queued until the box has a size

var _bg_color := Color(0.16, 0.10, 0.07, 0.96)
var _wall_color := Color(0.45, 0.28, 0.15, 1.0)
var _rim_color := Color(0.86, 0.66, 0.36, 0.9)
var _selected_index: int = -1


func _ready() -> void:
	# Accept taps so a ball can be selected for delete.
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	# Continue while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS


func ball_count() -> int:
	return _balls.size() + _pending_spawn.size()


func ball_ids() -> Array[String]:
	var out: Array[String] = []
	for b in _balls:
		out.append(str(b["id"]))
	out.append_array(_pending_spawn)
	return out


func ball_positions() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for b in _balls:
		out.append(b["pos"])
	return out


func ball_radius() -> float:
	return _radius_for_count(ball_count())


func clear_balls() -> void:
	_balls.clear()
	_pending_spawn.clear()
	_selected_index = -1
	queue_redraw()


func clear_selection() -> void:
	_selected_index = -1
	queue_redraw()


func selected_ammo_id() -> String:
	if _selected_index < 0 or _selected_index >= _balls.size():
		return ""
	return str(_balls[_selected_index]["id"])


func _ball_index_at(local_pos: Vector2) -> int:
	# Topmost (later draw / higher index) wins when overlapping.
	for i in range(_balls.size() - 1, -1, -1):
		var b: Dictionary = _balls[i]
		var pos: Vector2 = b["pos"]
		var r: float = float(b["r"])
		if local_pos.distance_to(pos) <= r:
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_try_select_at(st.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_try_select_at(mb.position)


func _try_select_at(local_pos: Vector2) -> void:
	var idx := _ball_index_at(local_pos)
	if idx < 0:
		return
	_selected_index = idx
	ball_clicked.emit(str(_balls[idx]["id"]))
	queue_redraw()
	accept_event()


func _has_area() -> bool:
	return size.x >= 40.0 and size.y >= 40.0


## Sync with draw pile. New ones spawn above; extras are removed.
## Existing balls keep position.
func sync_ammo_ids(ammo_ids: Array) -> int:
	var want: Dictionary = {}
	var want_order: Array[String] = []
	for raw in ammo_ids:
		var k := str(raw)
		if not want.has(k):
			want[k] = 0
			want_order.append(k)
		want[k] = int(want[k]) + 1
	var have: Dictionary = {}
	for id in ball_ids():
		have[id] = int(have.get(id, 0)) + 1
	for k in have.keys():
		var extra := int(have[k]) - int(want.get(k, 0))
		while extra > 0:
			_remove_one_ball(str(k))
			extra -= 1
	var spawned := 0
	for k in want_order:
		var miss := int(want[k]) - int(have.get(k, 0))
		for _i in range(maxi(0, miss)):
			if _has_area():
				_spawn_ball(k)
			else:
				_pending_spawn.append(k)
			spawned += 1
	_update_radii_for_count()
	queue_redraw()
	return spawned


func _radius_for_count(n: int) -> float:
	var r := DEFAULT_RADIUS
	if n > 12:
		r = maxf(MIN_RADIUS, DEFAULT_RADIUS * 12.0 / float(n))
	return r


func _update_radii_for_count() -> void:
	var r := _radius_for_count(_balls.size())
	for b in _balls:
		b["r"] = r


func _spawn_ball(ammo_id: String) -> void:
	var r := _radius_for_count(_balls.size() + 1)
	var left := WALL_PAD + r
	var right := maxf(left, size.x - WALL_PAD - r)
	var x := size.x * 0.5 + randf_range(-SPAWN_JITTER, SPAWN_JITTER)
	x = clampf(x, left, right)
	# Spawn above the open top so the ball falls in.
	var y := -r * 0.4 - randf_range(0.0, r * 0.8)
	_balls.append({
		"id": ammo_id,
		"pos": Vector2(x, y),
		"vel": Vector2(randf_range(-60.0, 60.0), randf_range(0.0, 40.0)),
		"r": r,
		"asleep": false,
		"freeze": 0,
	})


func _remove_one_ball(ammo_id: String) -> void:
	var pi := _pending_spawn.find(ammo_id)
	if pi >= 0:
		_pending_spawn.remove_at(pi)
		return
	var best_i := -1
	var best_top := INF
	for i in _balls.size():
		var b: Dictionary = _balls[i]
		if str(b["id"]) != ammo_id:
			continue
		if float(b["pos"].y) < best_top:
			best_top = float(b["pos"].y)
			best_i = i
	if best_i >= 0:
		_balls.remove_at(best_i)
		if _selected_index == best_i:
			_selected_index = -1
		elif _selected_index > best_i:
			_selected_index -= 1
		_wake_all()


func _wake_all() -> void:
	for b in _balls:
		b["asleep"] = false
		b["freeze"] = 0


func _flush_pending() -> void:
	if _pending_spawn.is_empty() or not _has_area():
		return
	var pending := _pending_spawn.duplicate()
	_pending_spawn.clear()
	for id in pending:
		_spawn_ball(id)


## Manual physics step for tests.
func step(delta: float) -> void:
	_flush_pending()
	if _balls.is_empty() or not _has_area():
		return
	var sz := size
	var left := WALL_PAD
	var right := sz.x - WALL_PAD
	var bottom := sz.y - WALL_PAD
	for b in _balls:
		if bool(b["asleep"]):
			continue
		var vel: Vector2 = b["vel"]
		vel.y += GRAVITY * delta
		vel *= AIR_DRAG
		var pos: Vector2 = b["pos"]
		pos += vel * delta
		var r: float = float(b["r"])
		if pos.x - r < left:
			pos.x = left + r
			vel.x = -vel.x * RESTITUTION
			vel.y *= WALL_FRICTION
		elif pos.x + r > right:
			pos.x = right - r
			vel.x = -vel.x * RESTITUTION
			vel.y *= WALL_FRICTION
		# Top is open so reshuffled bullets can fall in.
		if pos.y + r > bottom:
			pos.y = bottom - r
			vel.y = -vel.y * RESTITUTION
			vel.x *= WALL_FRICTION
			if absf(vel.y) < SLEEP_SPEED and absf(vel.x) < SLEEP_SPEED:
				b["freeze"] = int(b["freeze"]) + 1
				if int(b["freeze"]) > 8:
					vel = Vector2.ZERO
					b["asleep"] = true
			else:
				b["freeze"] = 0
		else:
			b["freeze"] = 0
		b["pos"] = pos
		b["vel"] = vel
	var n := _balls.size()
	for _it in range(SOLVER_ITERATIONS):
		for i in n:
			var a: Dictionary = _balls[i]
			for j in range(i + 1, n):
				var c: Dictionary = _balls[j]
				var pa: Vector2 = a["pos"]
				var pc: Vector2 = c["pos"]
				var dp: Vector2 = pc - pa
				var dist_sq := dp.length_squared()
				var min_d: float = float(a["r"]) + float(c["r"])
				if dist_sq >= min_d * min_d:
					continue
				var nrm: Vector2
				var dist: float
				if dist_sq <= 0.0001:
					nrm = Vector2.RIGHT.rotated(randf() * TAU)
					dist = 0.0
				else:
					dist = sqrt(dist_sq)
					nrm = dp / dist
				var overlap := min_d - dist
				var push := nrm * (overlap * 0.5)
				a["pos"] = Vector2(a["pos"]) - push
				c["pos"] = Vector2(c["pos"]) + push
				if _it == 0:
					var va: Vector2 = a["vel"]
					var vc: Vector2 = c["vel"]
					var rel := (vc - va).dot(nrm)
					if rel < 0.0:
						var impulse := -(1.0 + RESTITUTION) * rel * 0.5
						a["vel"] = va - nrm * impulse
						c["vel"] = vc + nrm * impulse
					a["asleep"] = false
					c["asleep"] = false
					a["freeze"] = 0
					c["freeze"] = 0
		# Clamp back inside after separation.
		for b in _balls:
			var r2: float = float(b["r"])
			var p: Vector2 = b["pos"]
			p.x = clampf(p.x, left + r2, maxf(left + r2, right - r2))
			p.y = minf(p.y, bottom - r2)
			b["pos"] = p
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_visible_in_tree() and not simulate_when_hidden:
		return
	step(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_flush_pending()
		queue_redraw()


func _color_for(id: String) -> Color:
	if color_lookup.is_valid():
		var c = color_lookup.call(id)
		if typeof(c) == TYPE_COLOR:
			return c
	return Color(0.85, 0.85, 0.88)


func _label_for(id: String) -> String:
	if name_lookup.is_valid():
		return str(name_lookup.call(id))
	return id


func _draw() -> void:
	var sz := size
	# lining + walls
	draw_rect(Rect2(Vector2.ZERO, sz), _wall_color, true)
	draw_rect(Rect2(WALL_PAD, WALL_PAD, sz.x - WALL_PAD * 2.0, sz.y - WALL_PAD * 2.0), _bg_color, true)
	draw_rect(Rect2(Vector2.ZERO, sz), _rim_color, false, 3.0)
	var font := UiFont.get_font()
	if font == null:
		font = get_theme_default_font()
	for i in _balls.size():
		var b: Dictionary = _balls[i]
		var id := str(b["id"])
		var pos: Vector2 = b["pos"]
		var r: float = float(b["r"])
		draw_circle(pos + Vector2(2, 3), r * 0.72, Color(0, 0, 0, 0.18))
		if i == _selected_index:
			draw_arc(pos, r * 1.05, 0.0, TAU, 40, Color(1.0, 0.85, 0.35, 0.95), 4.0, true)
		PropShapes.draw(self, id, pos, r * 0.92, 1.0)
	if _balls.is_empty() and _pending_spawn.is_empty() and font != null:
		var empty := "背包是空的"
		var es := font.get_string_size(empty, HORIZONTAL_ALIGNMENT_LEFT, -1, 26)
		var ea := font.get_ascent(26)
		draw_string(font, Vector2(sz.x * 0.5 - es.x * 0.5, sz.y * 0.5 - es.y * 0.5 + ea), empty,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(0.75, 0.66, 0.55))
