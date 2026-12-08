extends Node2D
class_name CatVisual

## 程序化二头身小猫 + 调酒器，粗描边，移动时弹跳。

var facing: float = 1.0 ## 1 右，-1 左
var moving: bool = false
var bounce_amp: float = 7.0
var bounce_hz: float = 7.5
var shake_t: float = 0.0 ## >0 时调酒器摇摆

var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	if shake_t > 0.0:
		shake_t = maxf(0.0, shake_t - delta)
	queue_redraw()


func _draw() -> void:
	var bounce := 0.0
	if moving:
		bounce = -absf(sin(_time * TAU * bounce_hz)) * bounce_amp
	var origin := Vector2(0, bounce)

	# 身体
	_draw_blob(origin + Vector2(0, 18), Vector2(22, 18), Color(0.98, 0.78, 0.42), 4.0)
	# 头
	_draw_blob(origin + Vector2(0, -6), Vector2(20, 18), Color(0.98, 0.78, 0.42), 4.0)
	# 耳朵
	_draw_tri(origin + Vector2(-14 * facing, -22), origin + Vector2(-4 * facing, -34), origin + Vector2(-2 * facing, -18), Color(0.98, 0.78, 0.42), 3.5)
	_draw_tri(origin + Vector2(14 * facing, -22), origin + Vector2(4 * facing, -34), origin + Vector2(2 * facing, -18), Color(0.98, 0.78, 0.42), 3.5)
	# 眼睛
	draw_circle(origin + Vector2(-6 * facing, -8), 2.6, Color(0.12, 0.1, 0.1))
	draw_circle(origin + Vector2(6 * facing, -8), 2.6, Color(0.12, 0.1, 0.1))
	# 腮红
	draw_circle(origin + Vector2(-11 * facing, -2), 3.2, Color(1, 0.55, 0.55, 0.55))
	draw_circle(origin + Vector2(11 * facing, -2), 3.2, Color(1, 0.55, 0.55, 0.55))
	# 脚
	_draw_blob(origin + Vector2(-10, 34), Vector2(7, 5), Color(0.95, 0.7, 0.35), 3.0)
	_draw_blob(origin + Vector2(10, 34), Vector2(7, 5), Color(0.95, 0.7, 0.35), 3.0)

	# 调酒器（手持）
	var shaker_pos := origin + Vector2(20 * facing, 8)
	var shake_rot := 0.0
	if shake_t > 0.0:
		shake_rot = sin(_time * 40.0) * 0.45
	_draw_shaker(shaker_pos, facing, shake_rot)


func _draw_blob(center: Vector2, radii: Vector2, fill: Color, outline_w: float) -> void:
	var pts := PackedVector2Array()
	var n := 20
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	# outline
	var outline := Color(0.08, 0.06, 0.05)
	for i in n:
		draw_line(pts[i], pts[(i + 1) % n], outline, outline_w, true)
	draw_colored_polygon(pts, fill)


func _draw_tri(a: Vector2, b: Vector2, c: Vector2, fill: Color, outline_w: float) -> void:
	var outline := Color(0.08, 0.06, 0.05)
	draw_line(a, b, outline, outline_w, true)
	draw_line(b, c, outline, outline_w, true)
	draw_line(c, a, outline, outline_w, true)
	draw_colored_polygon(PackedVector2Array([a, b, c]), fill)


func _draw_shaker(pos: Vector2, face: float, rot: float) -> void:
	var outline := Color(0.08, 0.06, 0.05)
	var body := Color(0.85, 0.9, 0.95)
	var metal := Color(0.55, 0.62, 0.7)
	var tip := pos + Vector2(face * 6.0, -18.0).rotated(rot)
	var base := pos + Vector2(face * 2.0, 14.0).rotated(rot)
	# 杯身
	var left := base + Vector2(-8, 0).rotated(rot)
	var right := base + Vector2(8, 0).rotated(rot)
	var top_l := tip + Vector2(-6, 0).rotated(rot)
	var top_r := tip + Vector2(6, 0).rotated(rot)
	var poly := PackedVector2Array([left, right, top_r, top_l])
	for i in 4:
		draw_line(poly[i], poly[(i + 1) % 4], outline, 3.5, true)
	draw_colored_polygon(poly, body)
	# 盖
	draw_line(top_l, top_r, outline, 4.0, true)
	draw_circle(tip + Vector2(0, -3).rotated(rot), 3.5, metal)
	draw_arc(tip + Vector2(0, -3).rotated(rot), 3.5, 0, TAU, 16, outline, 2.0, true)
