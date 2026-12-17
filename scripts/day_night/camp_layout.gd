extends Node2D
class_name CampLayout

## 营地基础场景：吧台（酒瓶可视化）、大箱子、外圈栅栏。
## 栅栏在 PREP 限制玩家外出；白天/夜晚不挡。吧台区沿用 CombatRun.bar_zone。

const FENCE_HALF := Vector2(340, 300)
const TURRET_RADIUS := 28.0
const CHEST_RADIUS := 36.0
const BAR_COUNTER_SIZE := Vector2(140, 48)
const BOTTLE_SLOT_COUNT := 3

var bar_center: Vector2 = Vector2(0, 280)
var bar_radius: float = 160.0
var fence_half: Vector2 = FENCE_HALF
var chest_offset: Vector2 = Vector2(-150, 40)

var _bottles: int = 3
var _max_bottles: int = 3
var _fence_restrict: bool = false
## When false, skip fence rails (preview / debug — bar+chest still draw).
var draw_fence: bool = true


func configure(p_bar_center: Vector2, p_bar_radius: float, bottles: int = 3, max_bottles: int = 3) -> void:
	bar_center = p_bar_center
	bar_radius = p_bar_radius
	_bottles = bottles
	_max_bottles = maxi(1, max_bottles)
	name = "CampLayout"
	z_index = -2
	queue_redraw()


func fence_rect() -> Rect2:
	return Rect2(bar_center - fence_half, fence_half * 2.0)


func is_inside_fence(pos: Vector2, margin: float = 0.0) -> bool:
	var r := fence_rect().grow(-margin)
	return r.has_point(pos)


func clamp_inside_fence(pos: Vector2, margin: float = 18.0) -> Vector2:
	var r := fence_rect().grow(-margin)
	return Vector2(
		clampf(pos.x, r.position.x, r.position.x + r.size.x),
		clampf(pos.y, r.position.y, r.position.y + r.size.y)
	)


func set_fence_restrict(active: bool) -> void:
	_fence_restrict = active
	queue_redraw()


func is_fence_restricting() -> bool:
	return _fence_restrict


func chest_position() -> Vector2:
	return bar_center + chest_offset


func is_near_chest(pos: Vector2, reach: float = 48.0) -> bool:
	return pos.distance_to(chest_position()) <= reach + CHEST_RADIUS


func is_overlapping_bar(pos: Vector2, radius: float = TURRET_RADIUS) -> bool:
	var counter := Rect2(
		bar_center - BAR_COUNTER_SIZE * 0.5 - Vector2(radius, radius),
		BAR_COUNTER_SIZE + Vector2(radius, radius) * 2.0
	)
	if counter.has_point(pos):
		return true
	return pos.distance_to(bar_center) <= bar_radius * 0.45 + radius


func is_overlapping_chest(pos: Vector2, radius: float = TURRET_RADIUS) -> bool:
	return pos.distance_to(chest_position()) <= CHEST_RADIUS + radius


func is_valid_turret_placement(
	pos: Vector2,
	existing: Array,
	exclude_id: String = "",
	min_sep: float = TURRET_RADIUS * 2.2
) -> bool:
	if not is_inside_fence(pos, TURRET_RADIUS + 8.0):
		return false
	if is_overlapping_bar(pos):
		return false
	if is_overlapping_chest(pos):
		return false
	for entry in existing:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var tid := str(entry.get("id", ""))
		if exclude_id != "" and tid == exclude_id:
			continue
		var p: Vector2 = entry.get("pos", Vector2.ZERO)
		if pos.distance_to(p) < min_sep:
			return false
	return true


func sync_bottles(current: int, maximum: int = -1) -> void:
	_bottles = maxi(0, current)
	if maximum >= 0:
		_max_bottles = maxi(1, maximum)
	queue_redraw()


func _draw() -> void:
	_draw_fence()
	_draw_bar()
	_draw_chest()
	_draw_bottles()


func _draw_fence() -> void:
	if not draw_fence:
		return
	var r := fence_rect()
	var col := Color(0.85, 0.55, 0.3, 0.95) if _fence_restrict else Color(0.55, 0.48, 0.32, 0.8)
	var fill := Color(0.2, 0.14, 0.08, 0.12) if _fence_restrict else Color(0.12, 0.1, 0.08, 0.06)
	draw_rect(r, fill, true)
	draw_rect(r, col, false, 4.0)
	var step := 48.0
	var x := r.position.x
	while x <= r.position.x + r.size.x + 0.1:
		draw_line(
			Vector2(x, r.position.y),
			Vector2(x, r.position.y + r.size.y),
			col.darkened(0.15),
			2.0
		)
		x += step


func _draw_bar() -> void:
	var half := BAR_COUNTER_SIZE * 0.5
	var rect := Rect2(bar_center - half, BAR_COUNTER_SIZE)
	draw_rect(rect, Color(0.28, 0.16, 0.1, 0.95), true)
	draw_rect(rect, Color(0.85, 0.65, 0.35, 0.9), false, 2.5)
	draw_arc(bar_center, bar_radius, 0.0, TAU, 48, Color(0.95, 0.8, 0.4, 0.18), 2.0)


func _draw_chest() -> void:
	var c := chest_position()
	var r := Rect2(c - Vector2(30, 22), Vector2(60, 44))
	draw_rect(r, Color(0.42, 0.26, 0.12, 1.0), true)
	draw_rect(r, Color(0.9, 0.7, 0.35, 0.95), false, 2.5)
	draw_line(c + Vector2(-30, 0), c + Vector2(30, 0), Color(0.7, 0.5, 0.25, 1.0), 2.0)
	draw_circle(c + Vector2(0, 2), 5.0, Color(0.95, 0.85, 0.35, 1.0))


func _draw_bottles() -> void:
	for i in BOTTLE_SLOT_COUNT:
		if i >= _bottles:
			continue
		var p := bar_center + Vector2((i - 1) * 28.0, -28.0)
		draw_circle(p + Vector2(0, 6), 8.0, Color(0.35, 0.12, 0.18, 1.0))
		draw_rect(Rect2(p + Vector2(-6, -18), Vector2(12, 24)), Color(0.55, 0.12, 0.22, 1.0), true)
		draw_rect(Rect2(p + Vector2(-4, -26), Vector2(8, 10)), Color(0.75, 0.85, 0.9, 0.85), true)
		draw_circle(p + Vector2(0, -28), 4.0, Color(0.9, 0.75, 0.35, 1.0))
