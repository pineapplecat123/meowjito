extends Node2D
class_name CatVisual

## 定稿 B：切好的部件 sprite 拼装。待机/走路/装弹展示/摇杯。
## 参考图：res://assets/characters/cat-b-approved.jpg
## 部件：res://assets/characters/parts/

enum Anim { IDLE, WALK, SHOW_AMMO, SHAKE }

const PART_DIR := "res://assets/characters/parts/"
## 把 sheet 大图缩到游戏内身高约 85–95px；脚底约在 y=38。
const PART_SCALE := 0.148
const FOOT_Y := 38.0

const ORANGE := Color(1.0, 0.55, 0.12)

var facing: float = 1.0
var anim: int = Anim.IDLE
var bounce_amp: float = 11.0
var bounce_hz: float = 6.2
var idle_bob_amp: float = 2.5
var idle_bob_hz: float = 1.6
var squash: float = 0.18
var show_progress: float = 0.0
var show_ammo_visual: String = ""
var shake_active: bool = false

var _time: float = 0.0
var _blink_t: float = 0.0
var _blinking: bool = false

var _rig: Node2D
var _spr: Dictionary = {}  # name -> Sprite2D
var _tex_head: Texture2D
var _tex_head_blink: Texture2D
var _tex_shaker: Texture2D
var _tex_shaker_open: Texture2D

## 部件本地锚点（未缩放、相对身体中心；y 向下）。
## 身体中心放在脚底上方，总高约 PART_SCALE * 装配高度。
const _BODY_POS := Vector2(0, -22)
const _HEAD_OFF := Vector2(0, -48)
const _HALO_OFF := Vector2(0, -72)
const _TAIL_OFF := Vector2(-28, 2)
const _ARM_L_OFF := Vector2(-22, -6)
const _ARM_R_OFF := Vector2(24, -4)
const _LEG_L_OFF := Vector2(-12, 18)
const _LEG_R_OFF := Vector2(12, 18)
const _SHAKER_OFF := Vector2(22, -2)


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
	_apply_shaker_tex(true)


func begin_shake() -> void:
	anim = Anim.SHAKE
	shake_active = true
	show_ammo_visual = ""
	show_progress = 0.0
	_apply_shaker_tex(false)


func end_weapon_anim(moving: bool) -> void:
	shake_active = false
	show_ammo_visual = ""
	show_progress = 0.0
	anim = Anim.WALK if moving else Anim.IDLE
	_apply_shaker_tex(false)


func _ready() -> void:
	_tex_head = _load_tex("head.png")
	_tex_head_blink = _load_tex("head_blink.png")
	_tex_shaker = _load_tex("shaker.png")
	_tex_shaker_open = _load_tex("shaker_open.png")

	_rig = Node2D.new()
	_rig.name = "Rig"
	_rig.position = Vector2(0, FOOT_Y)
	add_child(_rig)

	# 绘制顺序：尾 → 光环 → 腿 → 身体 → 臂 → 头 → 调酒器
	_add_part("tail", "tail.png", _BODY_POS + _TAIL_OFF)
	_add_part("halo", "halo.png", _BODY_POS + _HALO_OFF)
	_add_part("leg_l", "leg_l.png", _BODY_POS + _LEG_L_OFF)
	_add_part("leg_r", "leg_r.png", _BODY_POS + _LEG_R_OFF)
	_add_part("body", "body.png", _BODY_POS)
	_add_part("arm_l", "arm_l.png", _BODY_POS + _ARM_L_OFF)
	_add_part("arm_r", "arm_r.png", _BODY_POS + _ARM_R_OFF)
	_add_part("head", "head.png", _BODY_POS + _HEAD_OFF)
	_add_part("shaker", "shaker.png", _BODY_POS + _SHAKER_OFF)

	# 手臂朝向：sheet 里左臂偏左下、右臂偏右下，略旋到持杯姿势
	if _spr.has("arm_l"):
		_spr["arm_l"].rotation = 0.35
	if _spr.has("arm_r"):
		_spr["arm_r"].rotation = -0.15

	_blink_t = 2.2
	set_process(true)


func _load_tex(file_name: String) -> Texture2D:
	var path := PART_DIR + file_name
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("CatVisual missing texture: %s" % path)
	return tex


func _add_part(key: String, file_name: String, local_pos: Vector2) -> void:
	var tex := _load_tex(file_name)
	var spr := Sprite2D.new()
	spr.name = key
	spr.texture = tex
	spr.centered = true
	spr.scale = Vector2(PART_SCALE, PART_SCALE)
	spr.position = local_pos
	_rig.add_child(spr)
	_spr[key] = spr


func _apply_shaker_tex(open_: bool) -> void:
	if not _spr.has("shaker"):
		return
	var tex := _tex_shaker_open if open_ and _tex_shaker_open else _tex_shaker
	if tex:
		_spr["shaker"].texture = tex


func _process(delta: float) -> void:
	_time += delta
	_update_blink(delta)
	_update_pose()
	queue_redraw()


func _update_blink(delta: float) -> void:
	if not _spr.has("head") or _tex_head == null:
		return
	if anim != Anim.IDLE:
		_blinking = false
		_spr["head"].texture = _tex_head
		return
	_blink_t -= delta
	if _blinking:
		if _blink_t <= 0.0:
			_blinking = false
			_spr["head"].texture = _tex_head
			_blink_t = 2.4 + randf() * 2.8
	else:
		if _blink_t <= 0.0:
			_blinking = true
			if _tex_head_blink:
				_spr["head"].texture = _tex_head_blink
			_blink_t = 0.11


func _update_pose() -> void:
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

	# 挤压以脚底为支点（rig 原点在脚底）
	_rig.position = Vector2(0, FOOT_Y + bounce)
	_rig.scale = Vector2(scale_x, scale_y)

	# 光环微颤
	if _spr.has("halo"):
		var bob := sin(_time * 3.2) * 1.5
		_spr["halo"].position = _BODY_POS + _HALO_OFF + Vector2(0, bob)

	# 尾巴轻甩
	if _spr.has("tail"):
		var wag_hz := 8.0 if anim == Anim.WALK else 2.5
		var wag_amp := 0.35 if anim == Anim.WALK else 0.12
		_spr["tail"].rotation = sin(_time * wag_hz) * wag_amp
		_spr["tail"].position = _BODY_POS + _TAIL_OFF

	# 腿交替
	var step := 0.0
	if anim == Anim.WALK:
		step = sin(_time * TAU * bounce_hz) * 5.0
	if _spr.has("leg_l"):
		_spr["leg_l"].position = _BODY_POS + _LEG_L_OFF + Vector2(0, step * 0.35)
		_spr["leg_l"].rotation = step * 0.03
	if _spr.has("leg_r"):
		_spr["leg_r"].position = _BODY_POS + _LEG_R_OFF + Vector2(0, -step * 0.35)
		_spr["leg_r"].rotation = -step * 0.03

	# 身体/头随呼吸轻移
	if _spr.has("body"):
		_spr["body"].position = _BODY_POS
	if _spr.has("head"):
		_spr["head"].position = _BODY_POS + _HEAD_OFF + Vector2(0, bounce * 0.05)

	# 手臂 + 调酒器
	var shaker_pos := _BODY_POS + _SHAKER_OFF
	var shaker_rot := 0.0
	if anim == Anim.SHAKE or shake_active:
		shaker_rot = sin(_time * 42.0) * 0.55
		shaker_pos += Vector2(sin(_time * 42.0) * 2.0, cos(_time * 38.0) * 1.5)
	elif anim == Anim.SHOW_AMMO:
		# 略抬杯接弹
		shaker_pos += Vector2(2.0, -4.0)
		shaker_rot = -0.12

	if _spr.has("shaker"):
		_spr["shaker"].position = shaker_pos
		_spr["shaker"].rotation = shaker_rot

	if _spr.has("arm_l"):
		_spr["arm_l"].position = _BODY_POS + _ARM_L_OFF
		_spr["arm_l"].rotation = 0.35 + (0.15 if anim == Anim.SHAKE else 0.0)
	if _spr.has("arm_r"):
		var reach := shaker_pos - (_BODY_POS + _ARM_R_OFF)
		_spr["arm_r"].position = _BODY_POS + _ARM_R_OFF + reach * 0.15
		_spr["arm_r"].rotation = -0.15 + shaker_rot * 0.4


func _draw() -> void:
	if anim != Anim.SHOW_AMMO or show_ammo_visual.is_empty():
		return
	## 举起 → 移向调酒器（本地朝右坐标系；与旧程序猫路径接近）。
	var bounce := sin(_time * TAU * idle_bob_hz) * idle_bob_amp * 0.4
	var o := Vector2(0, bounce)
	var hand := o + Vector2(6.0, -40.0)
	var cup := o + Vector2(22.0, -4.0)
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
	draw_colored_polygon(pts, ORANGE)
	for i in pts.size():
		draw_line(pts[i], pts[(i + 1) % pts.size()], Color(0.08, 0.07, 0.06), 2.0, true)
