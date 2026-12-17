extends Node2D
class_name TurretSystem

## 杯子炮塔放置 / 挪动 / 收回 / 装填，与 CampStorage 同步实体。

signal turret_placed(turret_id: String, pos: Vector2)
signal turret_reclaimed(turret_id: String)

var camp: CampStorage
var layout: CampLayout
var design: DesignCatalog
var balance: CombatBalance
var bullet_parent: Node
var enemies_provider: Callable = Callable()
var day_night: DayNightCycle

var placement_mode: bool = false
var moving_turret_id: String = ""
var preview_pos: Vector2 = Vector2.ZERO
var preview_valid: bool = false

var _nodes: Dictionary = {} ## turret_id -> CupTurret


func setup(
	p_camp: CampStorage,
	p_layout: CampLayout,
	p_design: DesignCatalog,
	p_balance: CombatBalance,
	p_bullets: Node,
	p_enemies: Callable,
	p_day_night: DayNightCycle
) -> void:
	camp = p_camp
	layout = p_layout
	design = p_design
	balance = p_balance
	bullet_parent = p_bullets
	enemies_provider = p_enemies
	day_night = p_day_night
	name = "TurretSystem"
	z_index = 5
	if camp and not camp.turrets_changed.is_connected(_sync_from_camp):
		camp.turrets_changed.connect(_sync_from_camp)
	_sync_from_camp()


func can_build_now() -> bool:
	if camp == null or day_night == null:
		return false
	var ph: int = day_night.phase
	return ph == DayNightCycle.Phase.PREP or ph == DayNightCycle.Phase.NIGHT


func begin_placement() -> bool:
	if not can_build_now():
		return false
	if camp == null or camp.empty_cups <= 0:
		return false
	placement_mode = true
	moving_turret_id = ""
	_update_preview(preview_pos)
	return true


func begin_move(turret_id: String) -> bool:
	if not can_build_now() or camp == null or not camp.turrets.has(turret_id):
		return false
	placement_mode = true
	moving_turret_id = turret_id
	var t: Dictionary = camp.get_turret(turret_id)
	preview_pos = t.get("pos", Vector2.ZERO)
	_update_preview(preview_pos)
	return true


func cancel_placement() -> void:
	placement_mode = false
	moving_turret_id = ""
	queue_redraw()


func set_preview_pos(pos: Vector2) -> void:
	_update_preview(pos)


func try_confirm_placement(pos: Vector2) -> String:
	if not can_build_now() or camp == null or layout == null:
		return ""
	var existing := _turret_entries()
	var exclude := moving_turret_id
	if not layout.is_valid_turret_placement(pos, existing, exclude):
		preview_valid = false
		_update_preview(pos)
		return ""
	if moving_turret_id != "":
		if camp.move_turret(moving_turret_id, pos):
			var id := moving_turret_id
			cancel_placement()
			_sync_from_camp()
			return id
		return ""
	var tid := camp.place_turret(pos)
	if tid != "":
		cancel_placement()
		_sync_from_camp()
		turret_placed.emit(tid, pos)
	return tid


func reclaim(turret_id: String) -> bool:
	if not can_build_now() or camp == null:
		return false
	var ok := camp.reclaim_turret(turret_id)
	if ok:
		_sync_from_camp()
		turret_reclaimed.emit(turret_id)
	return ok


func load_prop(turret_id: String, prop_id: String, from_warehouse: bool = false) -> bool:
	if camp == null:
		return false
	var ok := camp.load_prop_into_turret(turret_id, prop_id, from_warehouse)
	if ok:
		_sync_from_camp()
	return ok


func unload_prop(turret_id: String, prop_id: String) -> bool:
	if camp == null:
		return false
	var ok := camp.unload_prop_from_turret(turret_id, prop_id)
	if ok:
		_sync_from_camp()
	return ok


func get_turret_node(turret_id: String) -> CupTurret:
	return _nodes.get(turret_id, null) as CupTurret


func turret_nodes() -> Array:
	var out: Array = []
	for k in _nodes.keys():
		out.append(_nodes[k])
	return out


func nearest_turret_id(pos: Vector2, reach: float = 40.0) -> String:
	var best := ""
	var best_d := reach
	for tid in _nodes.keys():
		var node: CupTurret = _nodes[tid]
		if node == null or not is_instance_valid(node):
			continue
		var d := pos.distance_to(node.global_position)
		if d <= best_d:
			best_d = d
			best = str(tid)
	return best


func _turret_entries() -> Array:
	var out: Array = []
	if camp == null:
		return out
	for tid in camp.turret_ids():
		var t: Dictionary = camp.get_turret(str(tid))
		out.append({"id": str(tid), "pos": t.get("pos", Vector2.ZERO)})
	return out


func _sync_from_camp() -> void:
	if camp == null:
		return
	var live: Dictionary = {}
	for tid_v in camp.turret_ids():
		var tid := str(tid_v)
		live[tid] = true
		var data: Dictionary = camp.get_turret(tid)
		var pos: Vector2 = data.get("pos", Vector2.ZERO)
		var props: Array = data.get("props", [])
		if _nodes.has(tid) and is_instance_valid(_nodes[tid]):
			var node: CupTurret = _nodes[tid]
			node.global_position = pos
			node.set_props(props)
		else:
			var cup := CupTurret.new()
			cup.name = "CupTurret_%s" % tid
			add_child(cup)
			cup.setup(tid, pos, props, design, balance, bullet_parent, enemies_provider)
			_nodes[tid] = cup
	var remove_ids: Array[String] = []
	for tid in _nodes.keys():
		if not live.has(tid):
			remove_ids.append(str(tid))
	for tid in remove_ids:
		var node: CupTurret = _nodes[tid]
		_nodes.erase(tid)
		if node and is_instance_valid(node):
			node.queue_free()


func _update_preview(pos: Vector2) -> void:
	preview_pos = pos
	if layout == null or camp == null:
		preview_valid = false
	else:
		preview_valid = layout.is_valid_turret_placement(pos, _turret_entries(), moving_turret_id)
	queue_redraw()


func _draw() -> void:
	if not placement_mode:
		return
	var col := Color(0.3, 0.9, 0.45, 0.55) if preview_valid else Color(0.95, 0.25, 0.25, 0.55)
	draw_circle(to_local(preview_pos), CampLayout.TURRET_RADIUS, col)
	draw_arc(to_local(preview_pos), CampLayout.TURRET_RADIUS, 0.0, TAU, 28, col.lightened(0.3), 2.5)
