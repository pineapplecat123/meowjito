extends Node2D
class_name CatVisual

## 定稿 B：切好的部件 sprite 拼装。待机/走路(跑步)/装弹展示/摇杯。
## 参考图：res://assets/characters/cat-b-approved.jpg
## 部件：res://assets/characters/parts/
## v0.0.5：头 ×1.3、调酒器 ×1.4、头下移贴住身体（头画在身体后面，露出领结）；
##         待机/跑步改为关键帧曲线驱动（相位 0–1，逐段 smoothstep 缓动）。
## v0.0.6：去掉眨眼（始终正脸 head）；头/光环/四肢/调酒器/尾巴加「连带」二次运动：
##         身体先动，附件用弹簧延迟跟随（follow-through / overlapping action），
##         光环再跟随头（链式滞后）；起步/停步/转身时附件因惯性往后拖。
## 武器段（SHOW_AMMO / SHAKE / FIRE）：关键帧姿态，与待机/跑步二次运动共用 _place_sec。

enum Anim { IDLE, WALK, SHOW_AMMO, SHAKE, FIRE }

const PART_DIR := "res://assets/characters/parts/"
## 把 sheet 大图缩到游戏内尺寸；脚底约在 y=38。
const PART_SCALE := 0.148
const FOOT_Y := 38.0

## 部件相对缩放（相对 PART_SCALE）。
const HEAD_MUL := 1.30
const HALO_MUL := 1.30
const SHAKER_MUL := 1.40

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
var show_ammo_color: Color = ORANGE
var show_slot_index: int = 0
## 三槽装填预览：Color.a<=0 表示空槽；装入后保留缩略色。
var slot_colors: Array[Color] = []
var slot_ids: Array[String] = []
var slots_visible: bool = false
## 与武器段独立：装弹/摇杯/射击时腿仍按这个走/停。
var locomotion_moving: bool = false
var shake_active: bool = false
## 射击倾倒相位 0→1（由 Player 驱动）；摇杯内部循环相位。
var fire_progress: float = 0.0
var _shake_phase: float = 0.0
## 摇杯循环频率（每秒几下完整左右晃）。
var shake_hz: float = 9.0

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

var _rig: Node2D
var _show_layer: ShowAmmoLayer
var _spr: Dictionary = {}  # name -> Sprite2D
var _base_pos: Dictionary = {}  # name -> Vector2
var _base_rot: Dictionary = {}  # name -> float
var _base_scale: Dictionary = {}  # name -> float (uniform)
var _tex_head: Texture2D
var _tex_shaker: Texture2D
var _tex_shaker_open: Texture2D

## ---- v0.0.6 连带二次运动（follow-through / overlapping action）----
## 每个附件是一根「系在驱动源上的弹簧」：驱动源（身体的上下起伏、左右晃、水平位移）
## 加速时，弹簧因为惯性落后，再被拉回来、轻微过冲 → 拖曳、延迟跟随。
## 阻尼作用在「相对驱动源的速度」上，所以匀速移动时不会一直拖在后面，只有加减速/起落才拖。
## 链条：身体 → 头 → 光环；身体 → 调酒器（持杯的右臂跟着杯子）；身体 → 左臂 / 腿 / 尾巴。
class FollowSpring:
	var x: float = 0.0
	var v: float = 0.0
	var prev_target: float = 0.0
	var primed: bool = false

	func reset(target: float) -> void:
		x = target
		v = 0.0
		prev_target = target
		primed = true

	## 返回相对驱动源的偏移（follower - target）。
	func step(target: float, dt: float, wn: float, zeta: float) -> float:
		if not primed or dt <= 0.0:
			reset(target)
			return 0.0
		var target_vel := (target - prev_target) / dt
		prev_target = target
		var steps := maxi(1, ceili(dt / 0.008))
		var h := dt / float(steps)
		for _i in steps:
			var a := wn * wn * (target - x) - 2.0 * zeta * wn * (v - target_vel)
			v += a * h
			x += v * h
		return x - target


## 二次运动总开关与幅度。
var secondary_enabled: bool = true
## 竖直：身体上下起伏 → 附件上下拖曳（弹簧角频率 / 阻尼比）。
const SEC_Y_WN := 11.0
const SEC_Y_ZETA := 0.5
## 旋转：身体左右晃/前倾 → 附件倾斜滞后。
const SEC_ROT_WN := 9.0
const SEC_ROT_ZETA := 0.55
## 水平：起步/停步/转身 → 附件往后拖。
const SEC_X_WN := 13.0
const SEC_X_ZETA := 0.5
## 光环第二级（跟随头）的弹簧。
const SEC_HALO_WN := 10.0
const SEC_HALO_ZETA := 0.45
## 待机慢动作的相位滞后（周期比例）：附件 = 身体曲线在这么多相位之前的值。
const IDLE_LAG_PHASE := 0.13

var _spr_y_head := FollowSpring.new()
var _spr_y_halo := FollowSpring.new()  # 链式：目标是头的跟随值
var _spr_y_cup := FollowSpring.new()
var _spr_y_limb := FollowSpring.new()
var _spr_rot_head := FollowSpring.new()
var _spr_rot_halo := FollowSpring.new()  # 链式：目标是头的跟随值
var _spr_rot_cup := FollowSpring.new()
var _spr_rot_tail := FollowSpring.new()
var _spr_x := FollowSpring.new()  # 世界坐标水平位移
var _sec_delta: float = 1.0 / 60.0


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

## ---- 武器关键帧（相位 0–1；SHOW 用 show_progress，SHAKE 用 _shake_phase，FIRE 用 fire_progress）----
## 装弹展示：略后仰举起接弹 → 杯口迎弹药 → 接住后微顿。
const SHOW_LEAN := [[0.0, 0.0], [0.28, -0.7], [0.55, -0.35], [0.82, 0.25], [1.0, 0.0]]
const SHOW_CUP_Y := [[0.0, 0.0], [0.30, -1.0], [0.55, -0.75], [0.85, -0.15], [1.0, 0.1]]
const SHOW_CUP_X := [[0.0, 0.0], [0.35, 0.35], [0.70, 0.15], [1.0, 0.0]]
const SHOW_CUP_ROT := [[0.0, 0.0], [0.25, -0.55], [0.55, -1.0], [0.85, -0.35], [1.0, -0.15]]
const SHOW_ARM_L := [[0.0, 0.0], [0.25, 1.0], [0.55, 0.85], [0.85, 0.2], [1.0, 0.0]]
## 摇杯：左右猛晃 + 上下颠；闭合杯盖。
const SHAKE_CUP_X := [[0.0, 0.0], [0.22, 1.0], [0.48, -0.15], [0.72, -1.0], [1.0, 0.0]]
const SHAKE_CUP_Y := [[0.0, 0.15], [0.18, -1.0], [0.42, 0.35], [0.68, -0.85], [0.88, 0.25], [1.0, 0.15]]
const SHAKE_CUP_ROT := [[0.0, 0.0], [0.22, 1.0], [0.48, 0.1], [0.72, -1.0], [1.0, 0.0]]
const SHAKE_LEAN := [[0.0, 0.0], [0.25, 0.55], [0.5, 0.0], [0.75, -0.55], [1.0, 0.0]]
## 射击：前倾 + 杯口朝前倾倒/喷射，再回正。
const FIRE_LEAN := [[0.0, 0.15], [0.35, 1.0], [0.70, 0.75], [1.0, 0.2]]
const FIRE_CUP_X := [[0.0, 0.0], [0.30, 0.7], [0.65, 1.0], [1.0, 0.35]]
const FIRE_CUP_Y := [[0.0, 0.0], [0.30, -0.35], [0.60, 0.55], [1.0, 0.15]]
const FIRE_CUP_ROT := [[0.0, -0.1], [0.28, 0.55], [0.55, 1.0], [0.82, 0.7], [1.0, 0.2]]
const FIRE_SQUASH := [[0.0, 1.0], [0.30, 0.92], [0.55, 1.08], [0.85, 0.98], [1.0, 1.0]]


func set_locomotion(moving: bool) -> void:
	## 腿的走/停与武器段解耦：始终记录移动意图；武器段只锁手臂/杯子姿态。
	locomotion_moving = moving
	if anim == Anim.SHOW_AMMO or anim == Anim.SHAKE or anim == Anim.FIRE:
		return
	anim = Anim.WALK if moving else Anim.IDLE


func is_weapon_anim() -> bool:
	return anim == Anim.SHOW_AMMO or anim == Anim.SHAKE or anim == Anim.FIRE


func begin_reload_slots(slot_count: int = 3) -> void:
	## 新一轮装填：举起杯子，显示最多 3 个虚线槽位。
	slots_visible = true
	slot_colors.clear()
	slot_ids.clear()
	var n := clampi(slot_count, 1, 3)
	for _i in n:
		slot_colors.append(Color(0, 0, 0, 0))
		slot_ids.append("")
	show_slot_index = 0


func begin_show_ammo(ammo_visual: String, ammo_color: Color = ORANGE, slot_index: int = 0) -> void:
	_cancel_brew_motion()
	_commit_active_slot_if_needed()
	anim = Anim.SHOW_AMMO
	show_ammo_visual = ammo_visual
	show_ammo_color = ammo_color
	if slot_colors.is_empty():
		begin_reload_slots(3)
	show_slot_index = clampi(slot_index, 0, maxi(0, slot_colors.size() - 1))
	show_progress = 0.0
	fire_progress = 0.0
	shake_active = false
	_shake_phase = 0.0
	slots_visible = true
	_apply_shaker_tex(true)


func _commit_active_slot_if_needed() -> void:
	if show_ammo_visual.is_empty():
		return
	if show_slot_index < 0 or show_slot_index >= slot_colors.size():
		return
	if show_progress >= 0.58 or anim != Anim.SHOW_AMMO:
		slot_colors[show_slot_index] = Color(show_ammo_color.r, show_ammo_color.g, show_ammo_color.b, 1.0)
		_remember_slot_id(show_slot_index)


func commit_current_slot() -> void:
	if show_slot_index < 0 or show_slot_index >= slot_colors.size():
		return
	slot_colors[show_slot_index] = Color(show_ammo_color.r, show_ammo_color.g, show_ammo_color.b, 1.0)
	_remember_slot_id(show_slot_index)



func _remember_slot_id(index: int) -> void:
	while slot_ids.size() < slot_colors.size():
		slot_ids.append("")
	if index >= 0 and index < slot_ids.size():
		slot_ids[index] = show_ammo_visual


func begin_shake() -> void:
	_cancel_brew_motion()
	commit_current_slot()
	anim = Anim.SHAKE
	shake_active = true
	show_ammo_visual = ""
	show_progress = 0.0
	fire_progress = 0.0
	_shake_phase = 0.0
	slots_visible = true
	_apply_shaker_tex(false)


func begin_fire() -> void:
	## 倾倒/喷射短姿态；杯子闭合。
	_cancel_brew_motion()
	_recoil_time = 0.0
	anim = Anim.FIRE
	shake_active = false
	show_ammo_visual = ""
	show_progress = 0.0
	fire_progress = 0.0
	slots_visible = false
	_apply_shaker_tex(false)


func end_weapon_anim(moving: bool) -> void:
	_cancel_brew_motion()
	shake_active = false
	show_ammo_visual = ""
	show_progress = 0.0
	fire_progress = 0.0
	_shake_phase = 0.0
	slots_visible = false
	slot_colors.clear()
	slot_ids.clear()
	locomotion_moving = moving
	anim = Anim.WALK if moving else Anim.IDLE
	_apply_shaker_tex(false)


func _ready() -> void:
	_tex_head = _load_tex("head.png")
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

	# 展示弹药画在猫前面（父节点 _draw 会画在子节点后面）。
	_show_layer = ShowAmmoLayer.new()
	_show_layer.name = "ShowAmmoLayer"
	_show_layer.z_index = 40
	_show_layer.host = self
	add_child(_show_layer)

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
	if anim == Anim.SHAKE or shake_active:
		_shake_phase = fposmod(_shake_phase + delta * shake_hz, 1.0)
	var want_run := 1.0 if (anim == Anim.WALK or (is_weapon_anim() and locomotion_moving)) else 0.0
	_run_blend = move_toward(_run_blend, want_run, delta / 0.12)
	_sec_delta = delta
	_advance_brew_motion(delta)
	_update_pose()
	queue_redraw()


func _update_pose() -> void:
	var w := _run_blend * _run_blend * (3.0 - 2.0 * _run_blend)

	# ---------- 待机关键帧 ----------
	var ip := _idle_phase
	var idle_y := kf(IDLE_BODY_Y, ip) * idle_amp
	var idle_stretch := kf(IDLE_STRETCH, ip)
	var idle_sway := kf(IDLE_SWAY, ip)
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

	# ---------- 混合 ----------
	var rig_y := lerpf(idle_y + idle_hop, run_y, w)
	var idle_sy := (1.0 + idle_stretch * idle_stretch_amt) * kf(IDLE_HOP_SY, ip)
	var sy := lerpf(idle_sy, run_sy, w)
	var sx := lerpf(1.0 + (1.0 - idle_sy) * 0.7, run_sx, w)
	var rig_rot := lerpf(idle_sway * 0.045, run_lean, w)

	# 武器姿态叠在 locomotion 之上：身体只轻叠；走时腿保持跑步关键帧。
	var weapon_body_mul := 0.35 if locomotion_moving else 1.0
	var weapon_lean := 0.0
	if anim == Anim.SHOW_AMMO:
		weapon_lean = kf(SHOW_LEAN, show_progress) * 0.10 * weapon_body_mul
		rig_y += kf(SHOW_CUP_Y, show_progress) * 1.2 * weapon_body_mul
	elif anim == Anim.SHAKE or shake_active:
		weapon_lean = kf(SHAKE_LEAN, _shake_phase) * 0.12 * weapon_body_mul
		rig_y += kf(SHAKE_CUP_Y, _shake_phase) * 1.6 * weapon_body_mul
	elif anim == Anim.FIRE:
		var fp := clampf(fire_progress, 0.0, 1.0)
		weapon_lean = kf(FIRE_LEAN, fp) * 0.18 * weapon_body_mul
		var fsq := kf(FIRE_SQUASH, fp)
		# 走路时少挤身体，腿步态更清楚
		var squash_blend := lerpf(fsq, 1.0, 0.65 if locomotion_moving else 0.0)
		sy *= squash_blend
		sx *= 2.0 - squash_blend
		rig_y += kf(FIRE_CUP_Y, fp) * 2.0 * weapon_body_mul
	rig_rot += weapon_lean

	_rig.position = Vector2(0, FOOT_Y + rig_y)
	_rig.scale = Vector2(sx, sy)
	_rig.rotation = rig_rot

	# ---------- 连带二次运动：弹簧延迟跟随 ----------
	var dt := clampf(_sec_delta, 0.0, 0.05)
	var face := -1.0 if scale.x < 0.0 else 1.0
	# 水平弹簧在世界坐标里跟随（转身镜像时不会跳变），再换算到角色本地（朝向）坐标
	var e_x := _spr_x.step(global_position.x, dt, SEC_X_WN, SEC_X_ZETA) * face
	var e_y_head := _spr_y_head.step(rig_y, dt, SEC_Y_WN, SEC_Y_ZETA)
	var e_y_halo := _spr_y_halo.step(_spr_y_head.x, dt, SEC_HALO_WN, SEC_HALO_ZETA)
	var e_y_cup := _spr_y_cup.step(rig_y, dt, SEC_Y_WN * 0.85, SEC_Y_ZETA * 0.9)
	var e_y_limb := _spr_y_limb.step(rig_y, dt, SEC_Y_WN, SEC_Y_ZETA)
	var e_r_head := _spr_rot_head.step(rig_rot, dt, SEC_ROT_WN, SEC_ROT_ZETA)
	var e_r_halo := _spr_rot_halo.step(_spr_rot_head.x, dt, SEC_HALO_WN, SEC_HALO_ZETA)
	var e_r_cup := _spr_rot_cup.step(rig_rot, dt, SEC_ROT_WN * 0.8, SEC_ROT_ZETA * 0.9)
	var e_r_tail := _spr_rot_tail.step(rig_y, dt, SEC_ROT_WN, SEC_ROT_ZETA)
	# 慢速待机呼吸/左右晃：弹簧对低频几乎不滞后，这里用「相位滞后差分」补上，
	# 仍然是身体曲线的延迟版本（身体先动），只在待机权重下生效。
	var idle_w := 1.0 - w
	var lag_breath := (kf(IDLE_BODY_Y, ip - IDLE_LAG_PHASE) - kf(IDLE_BODY_Y, ip)) * idle_amp * idle_w
	var lag_sway := (kf(IDLE_SWAY, ip - IDLE_LAG_PHASE) - kf(IDLE_SWAY, ip)) * idle_w
	var lag_breath_2 := (kf(IDLE_BODY_Y, ip - IDLE_LAG_PHASE * 1.8) - kf(IDLE_BODY_Y, ip)) * idle_amp * idle_w
	var lag_sway_2 := (kf(IDLE_SWAY, ip - IDLE_LAG_PHASE * 1.8) - kf(IDLE_SWAY, ip)) * idle_w
	if not secondary_enabled:
		lag_breath = 0.0
		lag_sway = 0.0
		lag_breath_2 = 0.0
		lag_sway_2 = 0.0
		e_x = 0.0
		e_y_head = 0.0
		e_y_halo = 0.0
		e_y_cup = 0.0
		e_y_limb = 0.0
		e_r_head = 0.0
		e_r_halo = 0.0
		e_r_cup = 0.0
		e_r_tail = 0.0

	# 头：绕脖子（下巴附近）滞后点头 + 上下拖曳
	var head_dy := clampf(e_y_head * 0.5 + lag_breath * 1.2, -2.2, 3.2)
	var head_dx := clampf(e_x * 0.28, -3.5, 3.5)
	var head_rot := clampf(e_r_head * 2.2 + e_x * 0.012 + lag_sway * 0.10, -0.12, 0.12)
	_place_sec("head", Vector2.ZERO, 0.0, Vector2(head_dx, head_dy), head_rot)

	# 光环：跟随「头」再滞后一级（链式），上下漂 + 倾斜
	var halo_dy := clampf(e_y_halo * 0.32 + lag_breath_2 * 1.4, -2.0, 2.4)
	var halo_dx := clampf(e_x * 0.42, -5.0, 5.0)
	var halo_rot := clampf(e_r_halo * 3.0 + e_x * 0.016 + lag_sway_2 * 0.16, -0.18, 0.18)
	_place_sec("halo", Vector2.ZERO, 0.0, Vector2(halo_dx, halo_dy), halo_rot)

	# 尾巴：原有慢摇/甩尾保留，叠加身体起伏带来的滞后甩动（绕尾根）
	var idle_tail := kf(IDLE_SWAY, ip - 0.1) * 0.26
	var run_tail := sin((rp - 0.18) * TAU) * 0.42
	var tail_sec := clampf(e_r_tail * 0.035, -0.22, 0.22)
	_place_sec("tail", Vector2.ZERO, lerpf(idle_tail, run_tail, w), Vector2.ZERO, tail_sec)

	# 腿：跑步左右交替前后摆 + 摆动腿抬起；待机不动。叠加竖直拖曳（绕胯）
	var swing := kf(RUN_LEG_SWING, rp)
	var leg_lift := kf(RUN_LEG_LIFT, rp)
	var swing_r := swing * alt
	var swing_l := -swing * alt
	# 待机慢呼吸/左右晃时腿也绕胯轻微滞后（相位滞后差分），跑步时腿本身在交替摆
	var leg_drag := clampf(e_y_limb * 0.28 + lag_breath * 0.6, -2.6, 2.6)
	var leg_drag_rot := clampf(e_x * 0.012 + lag_sway * 0.12, -0.12, 0.12)
	if _spr.has("leg_r"):
		var lift_r := leg_lift if alt > 0.0 else leg_lift * 0.25
		_place_sec("leg_r", Vector2(swing_r * 6.0, -lift_r * 7.0) * w, -swing_r * 0.35 * w, Vector2(0, leg_drag), leg_drag_rot)
	if _spr.has("leg_l"):
		var lift_l := leg_lift if alt < 0.0 else leg_lift * 0.25
		_place_sec("leg_l", Vector2(swing_l * 6.0, -lift_l * 7.0) * w, -swing_l * 0.35 * w, Vector2(0, leg_drag), leg_drag_rot)

	# 身体
	if _spr.has("body"):
		_place("body", Vector2.ZERO, 0.0)

	# 手臂 + 调酒器（武器关键帧 → 再叠二次运动）
	var shaker_pos: Vector2 = _base_pos.get("shaker", _BODY_POS + _SHAKER_OFF)
	var shaker_rot := 0.0
	var arm_swing := 0.0
	var arm_l_extra := 0.0
	var arm_l_lift := Vector2.ZERO
	if anim == Anim.SHAKE or shake_active:
		var sp := _shake_phase
		shaker_pos += Vector2(kf(SHAKE_CUP_X, sp) * 5.5, kf(SHAKE_CUP_Y, sp) * 3.2)
		shaker_rot = kf(SHAKE_CUP_ROT, sp) * 0.72
		arm_l_extra = 0.22 + absf(kf(SHAKE_CUP_ROT, sp)) * 0.18
	elif anim == Anim.SHOW_AMMO:
		var tp := clampf(show_progress, 0.0, 1.0)
		# 装弹时明显举起杯子（抬高 + 略前），方便看槽位白圈
		shaker_pos += Vector2(2.0 + kf(SHOW_CUP_X, tp) * 3.0, -10.0 + kf(SHOW_CUP_Y, tp) * 10.0)
		shaker_rot = kf(SHOW_CUP_ROT, tp) * 0.22
		var al := kf(SHOW_ARM_L, tp)
		arm_l_extra = al * 0.55
		arm_l_lift = Vector2(-al * 4.0, -al * 12.0)
		# 丢进杯子瞬间杯子胀一下再回落
		var toss_u := smoothstep(0.55, 1.0, tp)
		var cup_pulse := sin(clampf(toss_u, 0.0, 1.0) * PI) * 0.38
		if _spr.has("shaker"):
			var bs := float(_base_scale.get("shaker", PART_SCALE * SHAKER_MUL))
			_spr["shaker"].scale = Vector2(bs * (1.0 + cup_pulse), bs * (1.0 + cup_pulse))
	elif anim == Anim.FIRE:
		var fp2 := clampf(fire_progress, 0.0, 1.0)
		shaker_pos += Vector2(kf(FIRE_CUP_X, fp2) * 8.0, kf(FIRE_CUP_Y, fp2) * 4.0)
		shaker_rot = kf(FIRE_CUP_ROT, fp2) * 0.95  # 杯口朝前倾倒/喷射
		arm_l_extra = 0.28
		arm_l_lift = Vector2(-2.0, -3.0)
	else:
		arm_swing = sin((rp - 0.1) * TAU) * 0.18 * w

	# 调酒器二次运动：跟随身体滞后上下拖、倾斜；水平惯性往后拖
	var cup_sec := Vector2(clampf(e_x * 0.34, -4.5, 4.5), clampf(e_y_cup * 0.5 + lag_breath_2 * 1.3, -3.0, 3.8))
	var cup_sec_rot := clampf(e_r_cup * 2.6 + e_x * 0.014 + lag_sway_2 * 0.12, -0.18, 0.18)
	# 武器动作本身已经很大时，略收二次运动幅度，避免糊成一团
	var cup_sec_mul := 0.35 if (anim == Anim.SHAKE or anim == Anim.FIRE or anim == Anim.SHOW_AMMO) else 1.0
	shaker_pos += cup_sec * cup_sec_mul
	shaker_rot += cup_sec_rot * cup_sec_mul

	if _spr.has("shaker"):
		_spr["shaker"].position = shaker_pos
		_spr["shaker"].rotation = shaker_rot
		# SHOW_AMMO 入杯胀杯在上面已设 scale；其它段回到基准
		if anim != Anim.SHOW_AMMO:
			var bs2 := float(_base_scale.get("shaker", PART_SCALE * SHAKER_MUL))
			_spr["shaker"].scale = Vector2(bs2, bs2)

	# 左臂：绕肩滞后摆（水平拖曳 + 竖直拖曳）；装弹时抬起「展示」
	var arm_l_sec_rot := clampf(e_x * 0.02 + e_y_limb * 0.012 + lag_sway * 0.14, -0.2, 0.2)
	var arm_l_sec_pos := Vector2(clampf(e_x * 0.12, -2.0, 2.0), clampf(e_y_limb * 0.22, -2.2, 2.2))
	if _spr.has("arm_l"):
		_place_sec(
			"arm_l",
			arm_l_lift + Vector2(-arm_swing * 6.0, 0),
			0.35 + arm_swing + arm_l_extra,
			arm_l_sec_pos,
			arm_l_sec_rot
		)
	# 右臂握杯：跟着调酒器一起滞后，保持握持关系
	if _spr.has("arm_r"):
		var reach := shaker_pos - (_BODY_POS + _ARM_R_OFF)
		# reach 含杯子二次位移；扣掉后再按 0.85 跟随杯子的二次位移，保持握持
		_spr["arm_r"].position = _BODY_POS + _ARM_R_OFF + reach * 0.15 - cup_sec * 0.15 * cup_sec_mul + cup_sec * 0.85 * cup_sec_mul
		_spr["arm_r"].rotation = -0.15 + shaker_rot * 0.4 - arm_swing * 0.5
	_apply_brew_pose()


func _place(key: String, delta_pos: Vector2, delta_rot: float) -> void:
	if not _spr.has(key):
		return
	var spr: Sprite2D = _spr[key]
	spr.position = (_base_pos[key] as Vector2) + delta_pos
	spr.rotation = float(_base_rot[key]) + delta_rot


## 旋转枢轴（贴图像素，相对贴图中心；y 向下）。关节处：头=脖子/下巴，光环=下沿，手臂=肩，腿=胯，尾=尾根。
const PIVOT_TEX := {
	"head": Vector2(0, 140),
	"halo": Vector2(0, 30),
	"arm_l": Vector2(50, -82),
	"arm_r": Vector2(-48, -82),
	"leg_l": Vector2(0, -74),
	"leg_r": Vector2(-8, -72),
	"tail": Vector2(80, 30),
}


## 先按原来的方式摆好姿态（绕贴图中心转 authored_rot），再叠加二次运动：
## sec_rot 绕部件关节枢轴旋转，sec_pos 平移枢轴。sec 为 0 时与旧版完全一致。
func _place_sec(key: String, authored_pos: Vector2, authored_rot: float, sec_pos: Vector2, sec_rot: float) -> void:
	if not _spr.has(key):
		return
	var spr: Sprite2D = _spr[key]
	var base_rot := float(_base_rot[key])
	var c0: Vector2 = (_base_pos[key] as Vector2) + authored_pos
	var r0 := base_rot + authored_rot
	if not PIVOT_TEX.has(key):
		spr.position = c0 + sec_pos
		spr.rotation = r0 + sec_rot
		return
	var piv_local: Vector2 = (PIVOT_TEX[key] as Vector2) * float(_base_scale[key])
	var pivot := c0 + piv_local.rotated(r0)
	spr.position = pivot + sec_pos + (c0 - pivot).rotated(sec_rot)
	spr.rotation = r0 + sec_rot


## 装弹展示层：画在猫部件之上（z_index），避免素材被身体挡住。
class ShowAmmoLayer extends Node2D:
	var host: CatVisual

	func _init() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if host:
			host._draw_show_ammo(self)


func _draw_show_ammo(ci: CanvasItem) -> void:
	_draw_brew_effects(ci)
	var cup := _cup_mouth_local()
	# 举杯期间：玩家头顶 3 个虚线白圈（横向微拱）；有缩略图的槽不画虚线
	if slots_visible and not slot_colors.is_empty():
		_draw_slot_rings(ci, cup)
	if anim != Anim.SHOW_AMMO or show_ammo_visual.is_empty():
		return
	## 素材：更大掏出展示 → 缩小 → 更高弧线丢进开盖调酒器。
	var hand := Vector2(-16.0, FOOT_Y + _BODY_POS.y - 40.0)
	var t := clampf(show_progress, 0.0, 1.0)
	# 0–0.14 举起；0.14–0.42 放大展示；0.42–0.58 缩小蓄力；0.58–1.0 抛入杯
	var lift := smoothstep(0.0, 0.14, t)
	var grow := smoothstep(0.14, 0.42, t)
	var shrink := smoothstep(0.42, 0.58, t)
	var toss := smoothstep(0.58, 1.0, t)
	var show_pos := hand + Vector2(-6.0, -42.0)
	var pos := hand.lerp(show_pos, lift)
	pos = pos.lerp(show_pos, grow)
	var mid := show_pos.lerp(cup, 0.45) + Vector2(-4.0, -36.0)
	var arc_pos := show_pos.lerp(mid, smoothstep(0.0, 0.45, toss)).lerp(cup, smoothstep(0.35, 1.0, toss))
	arc_pos.y -= 30.0 * sin(clampf(toss, 0.0, 1.0) * PI)
	pos = pos.lerp(arc_pos, toss)
	# 半径：掏出更大，抛入时再缩小
	var radius := lerpf(10.0, 16.0, lift)
	radius = lerpf(radius, 28.0, grow)
	radius = lerpf(radius, 12.0, shrink)
	radius = lerpf(radius, 6.0, toss * toss)
	var col := show_ammo_color
	col.a = lerpf(1.0, 0.4, toss * toss)
	if _show_ticket_id != show_ammo_visual or _show_ticket_rarity.is_empty():
		_show_ticket_id = show_ammo_visual
		_show_ticket_rarity = resolve_toss_rarity(show_ammo_visual)
	var ticket_angle := lerpf(-12.0, 12.0, smoothstep(0.42, 1.0, t))
	draw_toss_ticket(ci, pos, radius / 28.0 * 1.16, deg_to_rad(ticket_angle),
		show_ammo_visual, _show_ticket_rarity, show_ammo_color, col.a)
	# 入杯瞬间：更大溅点 + 杯口亮圈 + 当前槽写入缩略图
	if toss > 0.72:
		var splash_a := clampf((toss - 0.72) / 0.28, 0.0, 1.0)
		var sc := Color(col.r, col.g, col.b, 0.75 * splash_a)
		ci.draw_circle(cup + Vector2(-4.0, 1.0), 3.4 + splash_a * 2.2, sc)
		ci.draw_circle(cup + Vector2(4.5, -2.0), 2.6 + splash_a * 1.6, sc)
		ci.draw_circle(cup + Vector2(0.0, -3.0), 2.0 + splash_a, Color(1, 1, 1, 0.55 * splash_a))
		ci.draw_arc(cup, 10.0 + splash_a * 6.0, 0.0, TAU, 24, Color(1, 1, 1, 0.7 * splash_a), 2.2, true)
		if show_slot_index >= 0 and show_slot_index < slot_colors.size():
			slot_colors[show_slot_index] = Color(show_ammo_color.r, show_ammo_color.g, show_ammo_color.b, 1.0)
			_remember_slot_id(show_slot_index)


func _head_top_local() -> Vector2:
	## ShowAmmoLayer 坐标：头顶略上一点。
	if _spr.has("head"):
		var hs := float(_base_scale.get("head", PART_SCALE * HEAD_MUL))
		return Vector2(0, FOOT_Y) + (_spr["head"].position as Vector2) + Vector2(0.0, -90.0 * hs)
	return Vector2(0.0, FOOT_Y + _BODY_POS.y - 36.0)


func _cup_mouth_local() -> Vector2:
	var shaker_local := Vector2(0, FOOT_Y) + _BODY_POS + _SHAKER_OFF
	var cup := shaker_local + Vector2(2.0, -232.0 * PART_SCALE * SHAKER_MUL * 0.5 + 2.0)
	if _spr.has("shaker"):
		cup = Vector2(0, FOOT_Y) + (_spr["shaker"].position as Vector2) + Vector2(0.0, -14.0)
	return cup


func _draw_slot_rings(ci: CanvasItem, _cup: Vector2) -> void:
	## 三圈横向微向上拱形，悬在玩家头顶；已有缩略图的槽不画虚线。
	var n := slot_colors.size()
	if n <= 0:
		return
	var head_c := _head_top_local()
	var base := head_c + Vector2(0.0, -32.0)
	var spacing := 28.0
	var arch := 6.0
	for i in n:
		var t := 0.0 if n == 1 else float(i) / float(n - 1)
		var x := lerpf(-(n - 1) * spacing * 0.5, (n - 1) * spacing * 0.5, t)
		var y := -arch * (1.0 - absf(t * 2.0 - 1.0))  # 中间更高
		var c := base + Vector2(x, y)
		var filled: Color = slot_colors[i]
		if filled.a > 0.01:
			# 装填后：画这个道具的外形，不画虚线圈
			var thumb_r := 12.0
			var sid := slot_ids[i] if i < slot_ids.size() else ""
			PropShapes.draw(ci, sid, c, thumb_r, 1.0)
		else:
			# 空槽：虚线圈；当前正在装的空槽略亮
			var bright := i == show_slot_index and anim == Anim.SHOW_AMMO and show_progress < 0.58
			_draw_dashed_circle(ci, c, 13.0 if bright else 12.0, Color(1, 1, 1, 1.0 if bright else 0.9), 2.2 if bright else 1.8, 12)


func _draw_dashed_circle(ci: CanvasItem, center: Vector2, radius: float, color: Color, width: float, dashes: int) -> void:
	var segs := maxi(6, dashes * 2)
	for i in segs:
		if i % 2 == 1:
			continue
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		ci.draw_line(center + Vector2(cos(a0), sin(a0)) * radius, center + Vector2(cos(a1), sin(a1)) * radius, color, width, true)


## ---- UI_SPEC_V1：呼吸、开火后坐力、逐颗抛料与双手摇杯 ----
const BREATH_PERIOD := 1.5
const RECOIL_DURATION := 0.28
const TOSS_FLIGHT_DURATION := 0.28
const TOSS_SPLASH_DURATION := 0.38

var alive: bool = true
var breathing_enabled: bool = true
var breath_value: float = 0.0
var recoil_value: float = 0.0

var _recoil_time: float = -1.0
var _tosses: Array[Dictionary] = []
var _cup_shake_time: float = -1.0
var _cup_shake_duration: float = 0.65
var _cup_shake_liquid: Color = ORANGE
var _brew_texture_owned: bool = false


func play_ingredient_toss(slot_idx: int = 0, item_color: Color = ORANGE, item_id: String = "", rarity: String = "") -> void:
	_cup_shake_time = -1.0
	if _tosses.size() >= 10:
		_tosses.pop_front()
	var resolved := resolve_toss_rarity(item_id, rarity)
	var inverted := bool(IFLevelUpTicketCard.STYLE[resolved]["inverted"])
	ItemIconLibrary.get_icon(item_id, inverted)
	# Only plain data: the 3D mirror deep-copies these entries every frame.
	_tosses.append({
		"slot": slot_idx, "color": item_color, "t": 0.0,
		"item_id": item_id, "rarity": resolved, "inverted": inverted,
	})
	_cup_shake_liquid = item_color
	_brew_texture_owned = true
	_apply_shaker_tex(true)
	if _rig != null:
		_update_pose()


func play_cup_shake(duration: float = 0.65) -> void:
	# Finish any in-flight tosses visually by replacing them with the shake.
	_tosses.clear()
	_cup_shake_duration = maxf(duration, 0.05)
	_cup_shake_time = 0.0
	_brew_texture_owned = true
	_apply_shaker_tex(false)
	if _rig != null:
		_update_pose()


func _cancel_brew_motion() -> void:
	_tosses.clear()
	_cup_shake_time = -1.0
	if _brew_texture_owned:
		_brew_texture_owned = false
		_apply_shaker_tex(false)


func _visual_alive() -> bool:
	if not alive:
		return false
	var parent := get_parent()
	if parent != null and parent.has_method("is_alive"):
		return bool(parent.call("is_alive"))
	return true


func _advance_brew_motion(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	if _recoil_time >= 0.0:
		_recoil_time += dt
		if _recoil_time >= RECOIL_DURATION:
			_recoil_time = -1.0
	var had_tosses := not _tosses.is_empty()
	for toss in _tosses:
		toss["t"] = float(toss["t"]) + dt
	_tosses = _tosses.filter(func(toss: Dictionary) -> bool:
		return float(toss["t"]) < TOSS_FLIGHT_DURATION + TOSS_SPLASH_DURATION
	)
	if had_tosses and _tosses.is_empty() and _cup_shake_time < 0.0:
		_restore_brew_texture()
	if _cup_shake_time >= 0.0:
		_cup_shake_time += dt
		if _cup_shake_time >= _cup_shake_duration:
			_cup_shake_time = -1.0
			_restore_brew_texture()


func _restore_brew_texture() -> void:
	if _brew_texture_owned:
		_brew_texture_owned = false
		_apply_shaker_tex(anim == Anim.SHOW_AMMO)


func _apply_brew_pose() -> void:
	if _rig == null:
		return
	var living := _visual_alive()
	breath_value = sin(_time * TAU / BREATH_PERIOD) if living and breathing_enabled else 0.0
	recoil_value = 0.0
	if living and _recoil_time >= 0.0:
		if _recoil_time < 0.035:
			recoil_value = lerpf(0.65, 1.0, _recoil_time / 0.035)
		else:
			recoil_value = pow(1.0 - (_recoil_time - 0.035) / 0.245, 1.6)

	var b := breath_value
	var f := recoil_value
	if _spr.has("body"):
		var body: Sprite2D = _spr["body"]
		var bs := float(_base_scale["body"])
		body.scale = Vector2(bs * (1.0 - 0.018 * b), bs * (1.0 + 0.035 * b))
	if _spr.has("head"):
		var head: Sprite2D = _spr["head"]
		var hs := float(_base_scale["head"])
		head.position += Vector2(sin(_time * 2.1 - 0.4) * 0.5 if living and breathing_enabled else 0.0, -b * 1.2)
		# Ears are part of the head sprite; a subtle delayed tilt gives them secondary motion.
		var ear := sin(_time * TAU / BREATH_PERIOD - 0.5) * 0.018 if living and breathing_enabled else 0.0
		head.rotation += ear
		head.scale = Vector2(hs * (1.0 - 0.008 * b), hs * (1.0 + 0.012 * b))
	if _spr.has("halo"):
		(_spr["halo"] as Sprite2D).position.y -= b * 1.5

	if f > 0.0:
		var jitter := sin(_recoil_time * TAU * 18.0) * f
		_rig.position += Vector2(-3.0 * f + jitter * 1.2, 4.0 * f)
		_rig.rotation -= deg_to_rad(5.0) * f
		_rig.scale += Vector2(0.06 * f, -0.07 * f)
		if _spr.has("shaker"):
			var cup: Sprite2D = _spr["shaker"]
			cup.position += Vector2(-4.0 * f, -8.0 * f)
			cup.rotation -= deg_to_rad(16.0) * f
		if _spr.has("arm_r"):
			(_spr["arm_r"] as Sprite2D).position += Vector2(-4.0 * f, -8.0 * f) * 0.85

	if not _spr.has("shaker"):
		return
	var shaker: Sprite2D = _spr["shaker"]
	var arm_l: Sprite2D = _spr.get("arm_l")
	var arm_r: Sprite2D = _spr.get("arm_r")

	if not _tosses.is_empty():
		var latest: Dictionary = _tosses[-1]
		var t := float(latest["t"])
		var toss_amount := 0.0
		var land := 0.0
		if t < TOSS_FLIGHT_DURATION:
			var u := t / TOSS_FLIGHT_DURATION
			toss_amount = sin(PI * u)
			if u < 0.22:
				_rig.position.y += 3.0 * sin(PI * u / 0.22)
				_rig.scale += Vector2(0.045, -0.055)
			else:
				_rig.position.y -= 5.0 * sin(PI * (u - 0.22) / 0.78)
				_rig.scale += Vector2(-0.025, 0.035) * toss_amount
		else:
			var q := clampf((t - TOSS_FLIGHT_DURATION) / 0.28, 0.0, 1.0)
			land = cos(q * TAU) * (1.0 - q)
			_rig.position.y += land * 3.0
			_rig.scale += Vector2(0.055, -0.065) * land
		var env := 1.0
		if t >= TOSS_FLIGHT_DURATION:
			env = 1.0 - smoothstep(TOSS_FLIGHT_DURATION, TOSS_FLIGHT_DURATION + TOSS_SPLASH_DURATION, t)
		var shift := Vector2(8.0, -10.0) * env
		shaker.position += shift
		shaker.rotation += deg_to_rad(-12.0 + sin(t / TOSS_FLIGHT_DURATION * PI) * 7.0) * env
		shaker.scale *= 1.0 + land * 0.16
		if arm_r:
			arm_r.position += shift * 0.85
			arm_r.rotation += deg_to_rad(-12.0) * 0.35 * env
		if arm_l:
			arm_l.position += Vector2(-2.0, -2.0 - 8.0 * toss_amount) * env
			arm_l.rotation += deg_to_rad(15.0 + 30.0 * toss_amount) * env

	if _cup_shake_time >= 0.0:
		var t2 := _cup_shake_time
		var d := _cup_shake_duration
		var edge := minf(0.10, d * 0.2)
		var lift := smoothstep(0.0, edge, t2) * (1.0 - smoothstep(d - edge, d, t2))
		var phase := t2 * TAU * 5.0
		var w := cos(phase) * lift
		var v := sin(phase) * lift
		_rig.position += Vector2(w * 3.0, -lift * (4.0 + absf(w) * 7.0))
		_rig.rotation += deg_to_rad(w * 5.0)
		_rig.scale += Vector2(-0.025, 0.045) * absf(w)
		var target := Vector2(10.0 + w * 7.0, -58.0 + v * 10.0)
		shaker.position = shaker.position.lerp(target, lift)
		shaker.rotation = lerpf(shaker.rotation, deg_to_rad(24.0) * cos(phase), lift)
		shaker.scale *= 1.0 + lift * 0.08
		if arm_l:
			var left_target := shaker.position + Vector2(-20.0, 5.0).rotated(shaker.rotation)
			arm_l.position = arm_l.position.lerp(left_target, lift)
			arm_l.rotation = lerpf(arm_l.rotation, deg_to_rad(125.0 + w * 22.0), lift)
		if arm_r:
			var right_target := shaker.position + Vector2(18.0, 5.0).rotated(shaker.rotation)
			arm_r.position = arm_r.position.lerp(right_target, lift)
			arm_r.rotation = lerpf(arm_r.rotation, deg_to_rad(-125.0 + w * 22.0), lift)
		if _spr.has("head"):
			(_spr["head"] as Sprite2D).rotation -= deg_to_rad(w * 4.0)


## Copy the additive animation state to the 3D stage's mirrored cat.
func sync_brew_motion_from(src: CatVisual) -> void:
	if src == null:
		return
	alive = src._visual_alive()
	breathing_enabled = src.breathing_enabled
	_time = src._time
	_recoil_time = src._recoil_time
	_tosses = src._tosses.duplicate(true)
	_cup_shake_time = src._cup_shake_time
	_cup_shake_duration = src._cup_shake_duration
	_cup_shake_liquid = src._cup_shake_liquid
	if src._brew_texture_owned:
		_brew_texture_owned = true
		_apply_shaker_tex(not _tosses.is_empty())
	elif _brew_texture_owned:
		_restore_brew_texture()


func _rig_to_layer(p: Vector2) -> Vector2:
	if _rig == null:
		return p + Vector2(0, FOOT_Y)
	return _rig.transform * p


func _brew_mouth() -> Vector2:
	if _spr.has("shaker"):
		var shaker: Sprite2D = _spr["shaker"]
		var open_ := not _tosses.is_empty()
		return _rig_to_layer(shaker.position + Vector2(0, -10.0 if open_ else -23.0).rotated(shaker.rotation))
	return _cup_mouth_local()


func _toss_point(toss: Dictionary, u: float) -> Vector2:
	var v := clampf(u, 0.0, 1.0)
	var idx := posmod(int(toss["slot"]), 10)
	var start := Vector2(-43.0 - float(idx % 3) * 3.0, -5.0)
	var end := _brew_mouth()
	var c1 := Vector2(-95.0, -105.0)
	var c2 := Vector2(85.0, -125.0)
	return start.bezier_interpolate(c1, c2, end, v)


func _brew_star(ci: CanvasItem, pos: Vector2, radius: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var a := -PI * 0.5 + float(i) * PI / 4.0
		pts.append(pos + Vector2(cos(a), sin(a)) * radius * (1.0 if i % 2 == 0 else 0.36))
	ci.draw_colored_polygon(pts, color)


func _brew_ellipse(ci: CanvasItem, center: Vector2, radii: Vector2, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * float(i) / 32.0
		pts.append(center + Vector2(cos(a), sin(a)) * radii)
	ci.draw_polyline(pts, color, width, true)


func _draw_brew_effects(ci: CanvasItem) -> void:
	var mouth := _brew_mouth()
	for toss in _tosses:
		var t := float(toss["t"])
		var col: Color = toss["color"]
		if t < TOSS_FLIGHT_DURATION:
			var u := t / TOSS_FLIGHT_DURATION
			for k in range(4, -1, -1):
				var tv := u - float(k + 1) * 0.055
				if tv >= 0.0:
					var tc := Color(col, (1.0 - float(k) / 5.0) * 0.65 * minf(1.0, u * 5.0))
					ci.draw_circle(_toss_point(toss, tv), (9.0 - float(k) * 1.3) * 0.35, tc, true, -1.0, true)
			var pos := _toss_point(toss, u)
			draw_toss_ticket(ci, pos, toss_ticket_scale(u), toss_ticket_rotation(u),
				str(toss.get("item_id", "")), str(toss.get("rarity", "common")), col)
		else:
			var v2 := clampf((t - TOSS_FLIGHT_DURATION) / TOSS_SPLASH_DURATION, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - v2, 3.0)
			_brew_ellipse(ci, mouth, Vector2(lerpf(12.0, 48.0, e), lerpf(6.0, 24.0, e)) * 0.5, Color(col, 1.0 - v2), 2.0)
			for k in 9:
				var a := -PI + (0.08 + 0.84 * float(k) / 8.0) * PI
				var dist := e * (23.0 + float(k % 3) * 8.0)
				var dp := mouth + Vector2(cos(a) * dist, sin(a) * dist + 35.0 * v2 * v2)
				var dc := Color("#fff8d6") if k % 3 == 0 else col
				dc.a *= 1.0 - v2
				if k % 2 == 1:
					_brew_star(ci, dp, 4.0, dc)
				else:
					ci.draw_circle(dp, 2.5, dc, true, -1.0, true)

	if _cup_shake_time >= 0.0 and _spr.has("shaker"):
		var shaker: Sprite2D = _spr["shaker"]
		var center := _rig_to_layer(shaker.position)
		var t3 := _cup_shake_time
		var d := _cup_shake_duration
		var edge := minf(0.10, d * 0.2)
		var env := smoothstep(0.0, edge, t3) * (1.0 - smoothstep(d - edge, d, t3))
		var w := cos(t3 * TAU * 5.0) * env
		for k in 2:
			var side := 1.0 if k == 0 else -1.0
			var pts := PackedVector2Array()
			for j in 9:
				var q := float(j) / 8.0
				pts.append(center + Vector2(side * (29.0 + sin(q * PI) * 7.0), lerpf(-25.0, 25.0, q)))
			ci.draw_polyline(pts, Color(Color("#ffd45c") if k == 0 else Color("#8ff5ff"), env * (0.65 + 0.35 * absf(w))), 3.0, true)
		for k in 18:
			var born := (0.02 + float(k % 9) * 0.105 + (0.05 if k >= 9 else 0.0)) / 1.15 * d
			var life := 0.48 / 1.15 * d
			var u2 := (t3 - born) / life
			if u2 < 0.0 or u2 >= 1.0:
				continue
			var a2 := -PI * 0.95 + float(k) / 17.0 * PI * 0.9
			var dist2 := (1.0 - pow(1.0 - u2, 3.0)) * (30.0 + float(k % 4) * 8.0)
			var dp2 := center + Vector2(cos(a2) * dist2, sin(a2) * dist2 + 36.0 * u2 * u2)
			var dc2 := _cup_shake_liquid if k % 2 else Color("#ffe078")
			dc2.a *= (1.0 - u2) * 0.95
			if k % 3 == 0:
				_brew_star(ci, dp2, 5.0, Color(Color("#ffe078"), (1.0 - u2) * 0.95))
			else:
				ci.draw_circle(dp2, 2.5, dc2, true, -1.0, true)

## ---- Mini blueprint tickets (same 5-rarity palette as the 3-pick cards) ----
const TICKET_W := 36.0
const TICKET_H := 47.0

static var _ticket_catalog_rarity: Dictionary = {}
static var _ticket_geometry: Dictionary = {}
var _show_ticket_id: String = ""
var _show_ticket_rarity: String = ""


static func known_ticket_rarity(value: Variant) -> String:
	if not (value is String or value is StringName):
		return ""
	var key := str(value).strip_edges().to_lower()
	if IFLevelUpTicketCard.STYLE.has(key):
		return key
	match key:
		"普通":
			return "common"
		"优秀":
			return "uncommon"
		"稀有":
			return "rare"
		"史诗":
			return "epic"
		"传说":
			return "legendary"
	return ""


static func catalog_ticket_rarity(item_id: String) -> String:
	if item_id.is_empty():
		return ""
	if _ticket_catalog_rarity.is_empty() and FileAccess.file_exists(InfiniteFirepowerCatalog.ITEMS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(InfiniteFirepowerCatalog.ITEMS_PATH))
		if parsed is Dictionary:
			var entries: Variant = (parsed as Dictionary).get("items", [])
			if entries is Array:
				for entry in entries:
					if entry is Dictionary:
						_ticket_catalog_rarity[str(entry.get("id", ""))] = known_ticket_rarity(entry.get("rarity", ""))
	return str(_ticket_catalog_rarity.get(item_id, ""))


static func resolve_toss_rarity(item_id: String, rarity: Variant = "") -> String:
	var explicit := known_ticket_rarity(rarity)
	if not explicit.is_empty():
		return explicit
	var from_catalog := catalog_ticket_rarity(item_id)
	return from_catalog if not from_catalog.is_empty() else "common"


static func get_toss_ticket_icon(toss: Dictionary) -> Texture2D:
	var id := str(toss.get("item_id", ""))
	var rarity := resolve_toss_rarity(id, toss.get("rarity", ""))
	return ItemIconLibrary.get_icon(id, bool(IFLevelUpTicketCard.STYLE[rarity]["inverted"]))


static func toss_ticket_scale(u: float) -> float:
	var v := clampf(u, 0.0, 1.0)
	if v < 0.22:
		return lerpf(0.32, 1.18, 1.0 - pow(1.0 - v / 0.22, 3.0))
	if v < 0.62:
		return lerpf(1.18, 1.08, smoothstep(0.22, 0.62, v))
	return lerpf(1.08, 0.20, smoothstep(0.62, 1.0, v))


static func toss_ticket_rotation(u: float) -> float:
	var v := clampf(u, 0.0, 1.0)
	return deg_to_rad(lerpf(-15.0, 13.0, smoothstep(0.0, 1.0, v)) - 4.0 * sin(TAU * v))


static func _ticket_color(c: Color, alpha: float) -> Color:
	return c if alpha >= 0.999 else Color(c.r, c.g, c.b, c.a * alpha)


static func _build_ticket_geometry() -> void:
	var w := TICKET_W
	var h := TICKET_H
	var tab := 7.0
	var tabw := 31.0
	var c := 2.0
	var chamfer := 4.0
	var split := 35.0
	var notch := 2.2
	var o := Vector2(-w * 0.5, -h * 0.5)
	var pts := PackedVector2Array([
		Vector2(0, c), Vector2(c, 0), Vector2(tabw - c, 0),
		Vector2(tabw, c), Vector2(tabw, tab), Vector2(w, tab),
		Vector2(w, split - notch),
	])
	for i in range(1, 6):
		var a := -PI * 0.5 - PI * float(i) / 6.0
		pts.append(Vector2(w + cos(a) * notch, split + sin(a) * notch))
	pts.append_array(PackedVector2Array([
		Vector2(w, split + notch), Vector2(w, h - chamfer),
		Vector2(w - chamfer, h), Vector2(chamfer, h),
		Vector2(0, h - chamfer), Vector2(0, split + notch),
	]))
	for i in range(1, 6):
		var a := PI * 0.5 - PI * float(i) / 6.0
		pts.append(Vector2(cos(a) * notch, split + sin(a) * notch))
	pts.append(Vector2(0, split - notch))

	var tab_pts := PackedVector2Array([
		Vector2(0, c), Vector2(c, 0), Vector2(tabw - c, 0),
		Vector2(tabw, c), Vector2(tabw, tab), Vector2(0, tab),
	])
	var foot_pts := PackedVector2Array([
		Vector2(0, 41.0), Vector2(w, 41.0), Vector2(w, h - chamfer),
		Vector2(w - chamfer, h), Vector2(chamfer, h), Vector2(0, h - chamfer),
	])
	for i in pts.size():
		pts[i] += o
	for i in tab_pts.size():
		tab_pts[i] += o
	for i in foot_pts.size():
		foot_pts[i] += o
	var loop := pts.duplicate()
	loop.append(pts[0])
	_ticket_geometry = {"body": pts, "loop": loop, "tab": tab_pts, "foot": foot_pts}


static func draw_toss_ticket(ci: CanvasItem, pos: Vector2, ticket_scale: float, angle: float,
		item_id: String, rarity: String, fallback_color: Color = ORANGE, alpha: float = 1.0) -> void:
	if ticket_scale <= 0.001 or alpha <= 0.001:
		return
	if _ticket_geometry.is_empty():
		_build_ticket_geometry()
	var rar := rarity if IFLevelUpTicketCard.STYLE.has(rarity) else resolve_toss_rarity(item_id, rarity)
	var st: Dictionary = IFLevelUpTicketCard.STYLE[rar]
	var base_c := _ticket_color(st["base"], alpha)
	var fg := _ticket_color(st["fg"], alpha)
	var tab_c := _ticket_color(st["tab"], alpha)
	var tabfg := _ticket_color(st["tabfg"], alpha)
	var border := _ticket_color(st["border"], alpha)
	var shadow := _ticket_color(st["shadow"], alpha)
	var btn := _ticket_color(st["btn"], alpha)
	var btnfg := _ticket_color(st["btnfg"], alpha)
	var bw := 1.0 if rar != "legendary" else 1.3
	var off := 2.2 if rar in ["epic", "legendary"] else 1.8

	ci.draw_set_transform(pos + Vector2(off, off).rotated(angle) * ticket_scale, angle, Vector2.ONE * ticket_scale)
	ci.draw_colored_polygon(_ticket_geometry["body"], shadow)
	ci.draw_set_transform(pos, angle, Vector2.ONE * ticket_scale)
	ci.draw_colored_polygon(_ticket_geometry["body"], base_c)

	var l := -TICKET_W * 0.5
	var top := -TICKET_H * 0.5
	if (st["tab"] as Color) != (st["base"] as Color):
		ci.draw_colored_polygon(_ticket_geometry["tab"], tab_c)
		ci.draw_line(Vector2(l, top + 7.0), Vector2(l + 31.0, top + 7.0), border, bw)
	ci.draw_colored_polygon(_ticket_geometry["foot"], btn)
	if rar == "common":
		ci.draw_line(Vector2(l, top + 41.0), Vector2(-l, top + 41.0), border, 0.8)

	# Five rarity pips on the raised tab.
	var level := int(IFLevelUpTicketCard.RARITY_LEVEL[rar])
	var pip := 2.8
	var gap := 1.8
	var px := l + (31.0 - (5.0 * pip + 4.0 * gap)) * 0.5
	for j in 5:
		ci.draw_rect(Rect2(Vector2(px + float(j) * (pip + gap), top + 2.2), Vector2(pip, pip)),
			tabfg, j < level, -1.0 if j < level else 0.6)

	# Blueprint corner brackets around the printed icon.
	var bl := l + 3.2
	var br := -l - 3.2
	var bt := top + 9.2
	var bb := top + 32.8
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var cp := Vector2(bl if corner.x < 0 else br, bt if corner.y < 0 else bb)
		ci.draw_line(cp, cp + Vector2(-corner.x * 3.0, 0), fg, 0.75)
		ci.draw_line(cp, cp + Vector2(0, -corner.y * 3.0), fg, 0.75)

	var bounds := Rect2(Vector2(l + 4.5, top + 9.0), Vector2(TICKET_W - 9.0, 24.0))
	var tex := ItemIconLibrary.get_icon(item_id, bool(st["inverted"]))
	if tex != null:
		ci.draw_texture_rect(tex, ItemIconLibrary.icon_rect_in(bounds, tex, 0.0), false, Color(1, 1, 1, alpha))
	else:
		var center := bounds.get_center()
		var mark := fg if fallback_color.a <= 0.01 else Color(
			lerpf(fg.r, fallback_color.r, 0.55),
			lerpf(fg.g, fallback_color.g, 0.55),
			lerpf(fg.b, fallback_color.b, 0.55), alpha)
		var diamond := PackedVector2Array([
			center + Vector2(0, -8), center + Vector2(8, 0),
			center + Vector2(0, 8), center + Vector2(-8, 0),
		])
		ci.draw_colored_polygon(diamond, mark)
		var closed := diamond.duplicate()
		closed.append(diamond[0])
		ci.draw_polyline(closed, fg, 1.0, false)
		ci.draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), base_c)

	# Dashed tear line between the two side notches.
	var xx := l + 4.0
	while xx < -l - 4.0:
		ci.draw_line(Vector2(xx, top + 35.0), Vector2(minf(xx + 2.6, -l - 4.0), top + 35.0), fg, 0.75)
		xx += 4.4

	# Small printed spec lines and barcode below the perforation.
	ci.draw_line(Vector2(l + 4.0, top + 38.0), Vector2(l + 17.0, top + 38.0), fg, 0.8)
	for j in 4:
		var bx := -l - 11.0 + float(j) * 2.0
		ci.draw_line(Vector2(bx, top + 36.7), Vector2(bx, top + 39.3), fg, 1.0 if j % 2 == 0 else 0.6)
	ci.draw_line(Vector2(-3.0, top + 44.0), Vector2(3.0, top + 44.0), btnfg, 0.8)
	ci.draw_line(Vector2(0.0, top + 42.5), Vector2(0.0, top + 45.5), btnfg, 0.8)

	ci.draw_polyline(_ticket_geometry["loop"], border, bw, false)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
