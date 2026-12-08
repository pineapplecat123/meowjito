extends Node2D
class_name CatVisual

## 定稿 B：白猫光环 + 马甲。程序绘制，粗描边；待机/走路/装弹展示/摇杯。
## 参考图：res://assets/characters/cat-b-approved.jpg

enum Anim { IDLE, WALK, SHOW_AMMO, SHAKE }

const FUR := Color(0.97, 0.94, 0.86)
const FUR_SHADOW := Color(0.90, 0.86, 0.76)
const OUTLINE := Color(0.08, 0.07, 0.06)
const VEST := Color(0.78, 0.70, 0.55)
const VEST_DARK := Color(0.62, 0.54, 0.40)
const SHIRT := Color(0.98, 0.97, 0.94)
const BOW := Color(0.72, 0.62, 0.45)
const HALO := Color(0.95, 0.88, 0.55)
const METAL := Color(0.72, 0.76, 0.80)
const METAL_DARK := Color(0.48, 0.52, 0.56)
const ORANGE := Color(1.0, 0.55, 0.12)

var facing: float = 1.0
var anim: int = Anim.IDLE
var bounce_amp: float = 11.0
var bounce_hz: float = 6.2
var idle_bob_amp: float = 2.5
var idle_bob_hz: float = 1.6
var squash: float = 0.18
## 装弹展示：当前弹药进度 0..1，以及弹药视觉
var show_progress: float = 0.0
var show_ammo_visual: String = ""
var shake_active: bool = false

var _time: float = 0.0


func set_locomotion(moving: bool) -> void:
	## 装弹/摇杯时保留武器动画优先，但仍可叠轻微移动。
	if anim == Anim.SHOW_AMMO or anim == Anim.SHAKE:
		return
	anim = Anim.WALK if moving else Anim.IDLE


func begin_show_ammo(ammo_visual: String) -> void:
	anim = Anim.SHOW_AMMO
	show_ammo_visual = ammo_visual
	show_progress = 0.0
	shake_active = false


func begin_shake() -> void:
	anim = Anim.SHAKE
	shake_active = true
	show_ammo_visual = ""
	show_progress = 0.0


func end_weapon_anim(moving: bool) -> void:
	shake_active = false
	show_ammo_visual = ""
	show_progress = 0.0
	anim = Anim.WALK if moving else Anim.IDLE


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var scale_x := 1.0
	var scale_y := 1.0
	var bounce := 0.0
	match anim:
		Anim.WALK:
			var wave := sin(_time * TAU * bounce_hz)
			bounce = -absf(wave) * bounce_amp
			scale_y = 1.0 - squash * absf(wave)
			scale_x = 1.0 + squash * absf(wave) * 0.85
		Anim.IDLE:
			bounce = sin(_time * TAU * idle_bob_hz) * idle_bob_amp
			scale_y = 1.0 + sin(_time * TAU * idle_bob_hz) * 0.03
			scale_x = 1.0 - sin(_time * TAU * idle_bob_hz) * 0.02
		Anim.SHOW_AMMO, Anim.SHAKE:
			bounce = sin(_time * TAU * idle_bob_hz) * idle_bob_amp * 0.4
		_:
			pass

	var origin := Vector2(0, bounce)
	# 挤压以脚底为支点；左右朝向由节点 scale.x = facing 控制
	draw_set_transform(origin + Vector2(0, 36), 0.0, Vector2(scale_x, scale_y))
	var o := Vector2(0, -36)

	_draw_halo(o + Vector2(0, -40))
	_draw_tail(o + Vector2(-16, 18))
	_draw_body(o)
	_draw_head(o + Vector2(0, -10))
	_draw_arms_and_shaker(o)
	_draw_legs(o)

	if anim == Anim.SHOW_AMMO and not show_ammo_visual.is_empty():
		_draw_shown_ammo(Vector2(0, -36))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_halo(center: Vector2) -> void:
	var bob := sin(_time * 3.2) * 1.5
	var c := center + Vector2(0, bob)
	draw_arc(c, 14.0, 0.0, TAU, 28, OUTLINE, 4.0, true)
	draw_arc(c, 14.0, 0.0, TAU, 28, HALO, 2.2, true)


func _draw_tail(base: Vector2) -> void:
	var wag := sin(_time * (8.0 if anim == Anim.WALK else 2.5)) * (0.45 if anim == Anim.WALK else 0.15)
	var p0 := base
	var p1 := base + Vector2(-10, -6).rotated(wag)
	var p2 := base + Vector2(-18, -16).rotated(wag * 1.2)
	draw_line(p0, p1, OUTLINE, 6.0, true)
	draw_line(p1, p2, OUTLINE, 5.0, true)
	draw_line(p0, p1, FUR, 3.2, true)
	draw_line(p1, p2, FUR, 2.6, true)


func _draw_body(o: Vector2) -> void:
	# 身体底
	_blob(o + Vector2(0, 14), Vector2(20, 16), FUR, 4.2)
	# 衬衫领
	_blob(o + Vector2(0, 2), Vector2(10, 5), SHIRT, 2.5)
	# 马甲
	var vest_pts := PackedVector2Array([
		o + Vector2(-14, 4),
		o + Vector2(14, 4),
		o + Vector2(13, 26),
		o + Vector2(-13, 26),
	])
	_poly(vest_pts, VEST, 3.5)
	# 马甲开口
	draw_line(o + Vector2(0, 6), o + Vector2(0, 24), VEST_DARK, 2.0, true)
	draw_circle(o + Vector2(0, 14), 2.2, OUTLINE)
	draw_circle(o + Vector2(0, 14), 1.4, FUR)
	# 领结
	_poly(PackedVector2Array([
		o + Vector2(-7, 1), o + Vector2(-1, -2), o + Vector2(-1, 4)
	]), BOW, 2.2)
	_poly(PackedVector2Array([
		o + Vector2(7, 1), o + Vector2(1, -2), o + Vector2(1, 4)
	]), BOW, 2.2)
	draw_circle(o + Vector2(0, 1), 2.0, OUTLINE)
	draw_circle(o + Vector2(0, 1), 1.2, BOW)


func _draw_head(o: Vector2) -> void:
	_blob(o, Vector2(18, 16), FUR, 4.2)
	# 耳朵
	_tri(o + Vector2(-12, -10), o + Vector2(-6, -24), o + Vector2(-2, -10), FUR, 3.5)
	_tri(o + Vector2(12, -10), o + Vector2(6, -24), o + Vector2(2, -10), FUR, 3.5)
	_tri(o + Vector2(-10, -11), o + Vector2(-6, -20), o + Vector2(-4, -11), Color(1, 0.78, 0.82), 0.0)
	_tri(o + Vector2(10, -11), o + Vector2(6, -20), o + Vector2(4, -11), Color(1, 0.78, 0.82), 0.0)
	# 杏仁眼（偏酷）
	_almond(o + Vector2(-6, -2), 1.0)
	_almond(o + Vector2(6, -2), -1.0)
	# 小鼻子
	draw_circle(o + Vector2(0, 4), 1.6, Color(0.35, 0.25, 0.22))


func _almond(center: Vector2, slant: float) -> void:
	var pts := PackedVector2Array()
	for i in 12:
		var a := TAU * float(i) / 12.0
		var rx := 5.2
		var ry := 3.4
		var p := Vector2(cos(a) * rx, sin(a) * ry)
		# 轻微倾斜
		p = Vector2(p.x, p.y + slant * p.x * 0.15)
		pts.append(center + p)
	_poly(pts, OUTLINE, 0.0)
	# 高光
	draw_circle(center + Vector2(-1.5, -1.0), 1.1, Color(1, 1, 1, 0.35))


func _draw_legs(o: Vector2) -> void:
	var step := 0.0
	if anim == Anim.WALK:
		step = sin(_time * TAU * bounce_hz) * 5.0
	_blob(o + Vector2(-9, 30 + step * 0.3), Vector2(6.5, 4.5), FUR, 3.0)
	_blob(o + Vector2(9, 30 - step * 0.3), Vector2(6.5, 4.5), FUR, 3.0)


func _draw_arms_and_shaker(o: Vector2) -> void:
	var shaker_pos := o + Vector2(18, 8)
	var shaker_rot := 0.0
	if anim == Anim.SHAKE or shake_active:
		shaker_rot = sin(_time * 42.0) * 0.55
		shaker_pos += Vector2(sin(_time * 42.0) * 2.0, cos(_time * 38.0) * 1.5)
	# 手臂
	draw_line(o + Vector2(-12, 8), o + Vector2(-4, 14), OUTLINE, 5.5, true)
	draw_line(o + Vector2(-12, 8), o + Vector2(-4, 14), FUR, 3.0, true)
	draw_line(o + Vector2(10, 8), shaker_pos + Vector2(-2, 4), OUTLINE, 5.5, true)
	draw_line(o + Vector2(10, 8), shaker_pos + Vector2(-2, 4), FUR, 3.0, true)
	_draw_shaker(shaker_pos, shaker_rot)


func _draw_shown_ammo(o: Vector2) -> void:
	## 举起 → 移向调酒器（本地朝右坐标系）。
	var hand := o + Vector2(8.0, -28.0)
	var cup := o + Vector2(18.0, 6.0)
	var t := clampf(show_progress, 0.0, 1.0)
	var lift := smoothstep(0.0, 0.35, t)
	var toss := smoothstep(0.45, 1.0, t)
	var pos := hand.lerp(cup, toss)
	pos.y -= 18.0 * lift * (1.0 - toss)
	var pts := PackedVector2Array([pos])
	var start := -PI * 0.55
	var end := PI * 0.55
	for i in 11:
		var a := lerpf(start, end, float(i) / 10.0)
		pts.append(pos + Vector2(cos(a), sin(a)) * 9.0)
	_poly(pts, ORANGE, 3.0)


func _draw_shaker(pos: Vector2, rot: float) -> void:
	var tip := pos + Vector2(2.0, -16.0).rotated(rot)
	var base := pos + Vector2(0.0, 12.0).rotated(rot)
	var left := base + Vector2(-7, 0).rotated(rot)
	var right := base + Vector2(7, 0).rotated(rot)
	var top_l := tip + Vector2(-5.5, 0).rotated(rot)
	var top_r := tip + Vector2(5.5, 0).rotated(rot)
	var poly := PackedVector2Array([left, right, top_r, top_l])
	_poly(poly, METAL, 3.4)
	draw_line(top_l, top_r, OUTLINE, 3.5, true)
	draw_circle(tip + Vector2(0, -2.5).rotated(rot), 3.2, METAL_DARK)
	draw_arc(tip + Vector2(0, -2.5).rotated(rot), 3.2, 0, TAU, 14, OUTLINE, 2.0, true)


func _blob(center: Vector2, radii: Vector2, fill: Color, outline_w: float) -> void:
	var pts := PackedVector2Array()
	var n := 18
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	_poly(pts, fill, outline_w)


func _tri(a: Vector2, b: Vector2, c: Vector2, fill: Color, outline_w: float) -> void:
	_poly(PackedVector2Array([a, b, c]), fill, outline_w)


func _poly(pts: PackedVector2Array, fill: Color, outline_w: float) -> void:
	if outline_w > 0.0:
		for i in pts.size():
			draw_line(pts[i], pts[(i + 1) % pts.size()], OUTLINE, outline_w, true)
	draw_colored_polygon(pts, fill)
