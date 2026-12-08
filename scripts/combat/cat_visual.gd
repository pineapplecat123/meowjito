extends Node2D
class_name CatVisual

## 定稿 B：切好的部件 sprite 拼装。待机/走路(跑步)/装弹展示/摇杯。
## 参考图：res://assets/characters/cat-b-approved.jpg
## 部件：res://assets/characters/parts/
## v0.0.5：头 ×1.3、调酒器 ×1.4、头下移贴住身体（头画在身体后面，露出领结）；
##         待机/跑步改为关键帧曲线驱动（相位 0–1，逐段 smoothstep 缓动）。

enum Anim { IDLE, WALK, SHOW_AMMO, SHAKE }

const PART_DIR := "res://assets/characters/parts/"
## 把 sheet 大图缩到游戏内尺寸；脚底约在 y=38。
const PART_SCALE := 0.148
const FOOT_Y := 38.0

## 部件相对缩放（相对 PART_SCALE）。
const HEAD_MUL := 1.30
const HALO_MUL := 1.30
const SHAKER_MUL := 1.40
## head_blink 原图比 head 小，且是另一张侧一点的眨眼头；按内容高度比例放大并对齐下巴。
const BLINK_TEX_MUL := 1.29

const ORANGE := Color(1.0, 0.55, 0.12)

## 绘制顺序：头在身体后面，下巴塞进领口，领结露出来。
const DRAW_ORDER := ["tail", "halo", "leg_l", "leg_r", "head", "body", "arm_l", "arm_r", "shaker"]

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

## 关键帧节奏：待机一次呼吸的秒数；跑步每秒跳几下（每跳左右腿交替一次）。
var idle_cycle_s: float = 2.4
var run_hop_hz: float = 2.7
var run_bounce_amp: float = 15.0
## 待机起伏幅度（像素）与呼吸挤压量；小跳高度。
var idle_amp: float = 2.2
var idle_stretch_amt: float = 0.06
var idle_hop_amp: float = 6.0

var _time: float = 0.0
var _idle_phase: float = 0.0
var _run_phase: float = 0.0
var _run_blend: float = 0.0  # 0 待机 → 1 跑步，切换时平滑过渡
var _blink_t: float = 0.0
var _blinking: bool = false

var _rig: Node2D
var _spr: Dictionary = {}  # name -> Sprite2D
var _base_pos: Dictionary = {}  # name -> Vector2
var _base_rot: Dictionary = {}  # name -> float
var _base_scale: Dictionary = {}  # name -> float (uniform)
var _tex_head: Texture2D
var _tex_head_blink: Texture2D
var _tex_shaker: Texture2D
var _tex_shaker_open: Texture2D

## 部件本地锚点（相对身体中心；y 向下）。
const _BODY_POS := Vector2(0, -22)
const _HEAD_OFF := Vector2(0, -44.5)
const _HALO_OFF := Vector2(0, -77.1)
const _TAIL_OFF := Vector2(-28, 2)
const _ARM_L_OFF := Vector2(-22, -6)
const _ARM_R_OFF := Vector2(24, -4)
const _LEG_L_OFF := Vector2(-12, 18)
const _LEG_R_OFF := Vector2(12, 18)
const _SHAKER_OFF := Vector2(26, 2)

## ---- 关键帧表：每项 [相位 0–1, 值]，首尾值相同保证循环。段内 smoothstep。----
## 呼吸：慢慢吸气挺起 → 顶点停 → 呼气回落 → 底部停。
const IDLE_BODY_Y := [[0.0, 0.0], [0.40, -1.0], [0.52, -1.0], [0.86, 0.2], [1.0, 0.0]]
const IDLE_STRETCH := [[0.0, 0.0], [0.40, 1.0], [0.52, 1.0], [0.86, -0.4], [1.0, 0.0]]
## 左右轻晃（一次呼吸晃一个来回）
const IDLE_SWAY := [[0.0, 0.0], [0.25, 1.0], [0.5, 0.0], [0.75, -1.0], [1.0, 0.0]]
## 每个待机循环末尾的小跳：蓄力下蹲 → 起跳 → 落地压扁 → 回弹
const IDLE_HOP := [[0.0, 0.0], [0.66, 0.0], [0.72, 0.35], [0.80, -1.0], [0.86, -0.7], [0.92, 0.25], [0.96, -0.08], [1.0, 0.0]]
## 小跳配套挤压：蓄力压扁 → 空中拉伸 → 落地压扁 → 回弹
const IDLE_HOP_SY := [[0.0, 1.0], [0.66, 1.0], [0.72, 0.93], [0.80, 1.06], [0.86, 1.03], [0.92, 0.93], [0.96, 1.02], [1.0, 1.0]]

## 跑步（一跳）：落地压扁 → 蹬地拉伸上升 → 最高点 → 下落 → 落地前伸展 → 落地压扁。
const RUN_LIFT := [[0.0, 0.0], [0.10, 0.0], [0.30, 0.62], [0.46, 1.0], [0.62, 0.80], [0.84, 0.18], [1.0, 0.0]]
const RUN_SY := [[0.0, 0.85], [0.10, 0.88], [0.30, 1.12], [0.46, 1.07], [0.66, 1.04], [0.86, 0.97], [1.0, 0.85]]
## 摆动腿前后：+1 前（朝向方向），-1 后。落地时前腿在前。
const RUN_LEG_SWING := [[0.0, 1.0], [0.30, 0.2], [0.46, -0.8], [0.70, -1.0], [0.88, 0.3], [1.0, 1.0]]
## 摆动腿抬起高度 0–1（空中收腿）。
const RUN_LEG_LIFT := [[0.0, 0.0], [0.25, 0.3], [0.46, 1.0], [0.70, 0.8], [0.90, 0.1], [1.0, 0.0]]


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

	for key in DRAW_ORDER:
		_add_part(key, key + ".png", _BODY_POS + _offset_for(key), _mul_for(key))

	# 手臂朝向：sheet 里左臂偏左下、右臂偏右下，略旋到持杯姿势
	_set_base_rot("arm_l", 0.35)
	_set_base_rot("arm_r", -0.15)

	_blink_t = 2.2
	set_process(true)


func _offset_for(key: String) -> Vector2:
	match key:
		"tail":
			return _TAIL_OFF
		"halo":
			return _HALO_OFF
		"leg_l":
			return _LEG_L_OFF
		"leg_r":
			return _LEG_R_OFF
		"arm_l":
			return _ARM_L_OFF
		"arm_r":
			return _ARM_R_OFF
		"head":
			return _HEAD_OFF
		"shaker":
			return _SHAKER_OFF
	return Vector2.ZERO


func _mul_for(key: String) -> float:
	match key:
		"head":
			return HEAD_MUL
		"halo":
			return HALO_MUL
		"shaker":
			return SHAKER_MUL
	return 1.0


func _load_tex(file_name: String) -> Texture2D:
	var path := PART_DIR + file_name
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("CatVisual missing texture: %s" % path)
	return tex


func _add_part(key: String, file_name: String, local_pos: Vector2, mul: float) -> void:
	var tex := _load_tex(file_name)
	var spr := Sprite2D.new()
	spr.name = key
	spr.texture = tex
	spr.centered = true
	var s := PART_SCALE * mul
	spr.scale = Vector2(s, s)
	spr.position = local_pos
	_rig.add_child(spr)
	_spr[key] = spr
	_base_pos[key] = local_pos
	_base_rot[key] = 0.0
	_base_scale[key] = s


func _set_base_rot(key: String, rot: float) -> void:
	_base_rot[key] = rot
	if _spr.has(key):
		_spr[key].rotation = rot


func _apply_shaker_tex(open_: bool) -> void:
	if not _spr.has("shaker"):
		return
	var tex := _tex_shaker_open if open_ and _tex_shaker_open else _tex_shaker
	if tex:
		_spr["shaker"].texture = tex


## 关键帧采样：keys 为 [[相位, 值], ...]，段内 smoothstep（两端速度为 0 → 有停顿感）。
static func kf(keys: Array, phase: float) -> float:
	var p := fposmod(phase, 1.0)
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if p >= float(a[0]) and p <= float(b[0]):
			var span := float(b[0]) - float(a[0])
			var u := 0.0 if span <= 0.0 else (p - float(a[0])) / span
			u = u * u * (3.0 - 2.0 * u)
			return lerpf(float(a[1]), float(b[1]), u)
	return float(keys[-1][1])


func _process(delta: float) -> void:
	_time += delta
	_idle_phase = fposmod(_idle_phase + delta / idle_cycle_s, 1.0)
	_run_phase += delta * run_hop_hz
	var want_run := 1.0 if anim == Anim.WALK else 0.0
	_run_blend = move_toward(_run_blend, want_run, delta / 0.12)
	_update_blink(delta)
	_update_pose()
	queue_redraw()


func _update_blink(delta: float) -> void:
	if not _spr.has("head") or _tex_head == null:
		return
	var head: Sprite2D = _spr["head"]
	if anim != Anim.IDLE:
		_blinking = false
		_set_head_tex(false)
		return
	_blink_t -= delta
	if _blinking:
		if _blink_t <= 0.0:
			_blinking = false
			_set_head_tex(false)
			_blink_t = 2.4 + randf() * 2.8
	else:
		if _blink_t <= 0.0:
			_blinking = true
			_set_head_tex(true)
			_blink_t = 0.13


func _set_head_tex(blink: bool) -> void:
	var head: Sprite2D = _spr["head"]
	var base_s: float = _base_scale["head"]
	if blink and _tex_head_blink:
		head.texture = _tex_head_blink
		var s := base_s * BLINK_TEX_MUL
		head.scale = Vector2(s, s)
		# 对齐下巴：眨眼头放大后中心上移 (放大后高度 - 原高度)/2
		var dh := (_tex_head_blink.get_height() * s - _tex_head.get_height() * base_s) * 0.5
		head.set_meta("blink_dy", -dh)
	else:
		head.texture = _tex_head
		head.scale = Vector2(base_s, base_s)
		head.set_meta("blink_dy", 0.0)


func _update_pose() -> void:
	var w := _run_blend * _run_blend * (3.0 - 2.0 * _run_blend)

	# ---------- 待机关键帧 ----------
	var ip := _idle_phase
	var idle_y := kf(IDLE_BODY_Y, ip) * idle_amp
	var idle_stretch := kf(IDLE_STRETCH, ip)
	var idle_sway := kf(IDLE_SWAY, ip)
	# 头部比身体晚 0.07 相位（跟随/重叠动作）
	var idle_head_y := kf(IDLE_BODY_Y, ip - 0.07) * idle_amp * 0.8
	var idle_head_tilt := kf(IDLE_SWAY, ip - 0.1) * 0.05
	var idle_hop := kf(IDLE_HOP, ip) * idle_hop_amp

	# ---------- 跑步关键帧 ----------
	var hop := floorf(_run_phase)
	var rp := _run_phase - hop
	var alt := 1.0 if int(hop) % 2 == 0 else -1.0  # 哪条腿在前
	var lift := kf(RUN_LIFT, rp)
	var run_y := -lift * run_bounce_amp
	var run_sy := kf(RUN_SY, rp)
	var run_sx := 1.0 + (1.0 - run_sy) * 0.85
	# 身体前倾 + 随跳轻微点头
	var run_lean := 0.07 + sin(rp * TAU) * 0.025
	# 头滞后 0.07 相位：落地时头还在往下压
	var rp_lag := rp - 0.07
	var run_head_rel := (kf(RUN_LIFT, rp) - kf(RUN_LIFT, rp_lag)) * run_bounce_amp * 0.55
	var run_head_tilt := sin((rp - 0.1) * TAU) * 0.06

	# ---------- 混合 ----------
	var rig_y := lerpf(idle_y + idle_hop, run_y, w)
	var idle_sy := (1.0 + idle_stretch * idle_stretch_amt) * kf(IDLE_HOP_SY, ip)
	var sy := lerpf(idle_sy, run_sy, w)
	var sx := lerpf(1.0 + (1.0 - idle_sy) * 0.7, run_sx, w)
	var rig_rot := lerpf(idle_sway * 0.045, run_lean, w)


	_rig.position = Vector2(0, FOOT_Y + rig_y)
	_rig.scale = Vector2(sx, sy)
	_rig.rotation = rig_rot

	# 头：相对身体的二次运动
	var blink_dy := 0.0
	if _spr.has("head"):
		blink_dy = float(_spr["head"].get_meta("blink_dy", 0.0))
		var head_dy := lerpf(idle_head_y, run_head_rel, w)
		var head_rot := lerpf(idle_head_tilt, run_head_tilt, w)
		_place("head", Vector2(0, head_dy + blink_dy), head_rot)

	# 光环：比头再晚一点，空中漂浮
	if _spr.has("halo"):
		var idle_halo := sin((ip - 0.18) * TAU) * 1.6
		var run_halo := (kf(RUN_LIFT, rp - 0.14) - kf(RUN_LIFT, rp)) * run_bounce_amp * 0.45
		var halo_dy := lerpf(idle_halo, run_halo, w)
		var halo_rot := lerpf(sin((ip - 0.2) * TAU) * 0.05, sin((rp - 0.15) * TAU) * 0.10, w)
		_place("halo", Vector2(0, halo_dy), halo_rot)

	# 尾巴：待机慢摇，跑步随跳上下甩（滞后）
	if _spr.has("tail"):
		var idle_tail := kf(IDLE_SWAY, ip - 0.1) * 0.26
		var run_tail := sin((rp - 0.18) * TAU) * 0.42
		_place("tail", Vector2.ZERO, lerpf(idle_tail, run_tail, w))

	# 腿：跑步左右交替前后摆 + 摆动腿抬起；待机不动
	# 每跳换一条摆动腿：alt=+1 时右腿（前腿）向前迈并抬起，左腿留在后面蹬地
	var swing := kf(RUN_LEG_SWING, rp)
	var leg_lift := kf(RUN_LEG_LIFT, rp)
	var swing_r := swing * alt
	var swing_l := -swing * alt
	if _spr.has("leg_r"):
		var lift_r := leg_lift if alt > 0.0 else leg_lift * 0.25
		_place("leg_r", Vector2(swing_r * 6.0, -lift_r * 7.0) * w, -swing_r * 0.35 * w)
	if _spr.has("leg_l"):
		var lift_l := leg_lift if alt < 0.0 else leg_lift * 0.25
		_place("leg_l", Vector2(swing_l * 6.0, -lift_l * 7.0) * w, -swing_l * 0.35 * w)

	# 身体
	if _spr.has("body"):
		_place("body", Vector2.ZERO, 0.0)

	# 手臂 + 调酒器
	var shaker_pos: Vector2 = _base_pos.get("shaker", _BODY_POS + _SHAKER_OFF)
	var shaker_rot := 0.0
	var arm_swing := 0.0
	if anim == Anim.SHAKE or shake_active:
		shaker_rot = sin(_time * 42.0) * 0.55
		shaker_pos += Vector2(sin(_time * 42.0) * 2.0, cos(_time * 38.0) * 1.5)
	elif anim == Anim.SHOW_AMMO:
		# 略抬杯接弹
		shaker_pos += Vector2(2.0, -4.0)
		shaker_rot = -0.12
	else:
		# 待机：杯子随呼吸轻晃；跑步：杯子滞后弹跳 + 前后摆
		var idle_cup := kf(IDLE_BODY_Y, ip - 0.15) * 0.8
		var run_cup := (kf(RUN_LIFT, rp - 0.12) - kf(RUN_LIFT, rp)) * run_bounce_amp * 0.5
		shaker_pos += Vector2(0, lerpf(idle_cup, run_cup, w))
		shaker_rot = lerpf(kf(IDLE_SWAY, ip - 0.15) * 0.03, sin((rp - 0.12) * TAU) * 0.10, w)
		arm_swing = sin((rp - 0.1) * TAU) * 0.18 * w

	if _spr.has("shaker"):
		_spr["shaker"].position = shaker_pos
		_spr["shaker"].rotation = shaker_rot

	if _spr.has("arm_l"):
		_place("arm_l", Vector2(-arm_swing * 6.0, 0), 0.35 + arm_swing + (0.15 if anim == Anim.SHAKE else 0.0))
	if _spr.has("arm_r"):
		var reach := shaker_pos - (_BODY_POS + _ARM_R_OFF)
		_spr["arm_r"].position = _BODY_POS + _ARM_R_OFF + reach * 0.15
		_spr["arm_r"].rotation = -0.15 + shaker_rot * 0.4 - arm_swing * 0.5


func _place(key: String, delta_pos: Vector2, delta_rot: float) -> void:
	if not _spr.has(key):
		return
	var spr: Sprite2D = _spr[key]
	spr.position = (_base_pos[key] as Vector2) + delta_pos
	spr.rotation = float(_base_rot[key]) + delta_rot


func _draw() -> void:
	if anim != Anim.SHOW_AMMO or show_ammo_visual.is_empty():
		return
	## 举起 → 移向调酒器（本地朝右坐标系）。坐标含 rig 的 FOOT_Y 偏移。
	var shaker_local := Vector2(0, FOOT_Y) + _BODY_POS + _SHAKER_OFF
	var cup := shaker_local + Vector2(0, -232.0 * PART_SCALE * SHAKER_MUL * 0.5 + 2.0)
	var hand := Vector2(-10.0, FOOT_Y + _BODY_POS.y - 30.0)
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
