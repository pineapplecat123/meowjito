extends Control
class_name IFSandboxRangeRing

## 沙盘 380 px 虚线索敌圈（支持 3D 透视投影与 2D 兜底，零 AA、零每帧数组分配）。

const DEFAULT_RADIUS_PX := 380.0
const SEGMENT_COUNT := 48
const ROTATION_SPEED := 0.22
const BREATH_SPEED := 1.85
const BREATH_AMPLITUDE_PX := 4.0

var range_radius_px: float = DEFAULT_RADIUS_PX:
	set(v):
		range_radius_px = maxf(32.0, v)
		queue_redraw()

var ring_enabled: bool = true:
	set(v):
		ring_enabled = v
		visible = v
		set_process(v and _has_target())
		queue_redraw()

var ring_color: Color = Color(0.0, 0.0, 0.0, 0.44)
var accent_color: Color = Color(1.0, 0.102, 0.22, 0.72)
var line_width: float = 2.0

var _player: Node2D = null
var _perspective_stage: Node = null
var _fallback_center: Vector2 = Vector2.ZERO
var _use_fallback_center: bool = false

var _phase_rot: float = 0.0
var _phase_breath: float = 0.0
var _pts: PackedVector2Array = PackedVector2Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pts.resize(SEGMENT_COUNT)
	set_process(false)


func bind_world(player: Node2D, perspective_stage: Node = null) -> void:
	_player = player
	_perspective_stage = perspective_stage
	_use_fallback_center = false
	set_process(ring_enabled and _has_target())
	queue_redraw()


func set_screen_center_override(center: Vector2, enabled: bool = true) -> void:
	_fallback_center = center
	_use_fallback_center = enabled
	set_process(ring_enabled and _has_target())
	queue_redraw()


func _has_target() -> bool:
	if _use_fallback_center:
		return true
	return _player != null and is_instance_valid(_player)


func step_animation(delta: float) -> void:
	_phase_rot = fmod(_phase_rot + delta * ROTATION_SPEED, TAU)
	_phase_breath = fmod(_phase_breath + delta * BREATH_SPEED, TAU)
	queue_redraw()


func _process(delta: float) -> void:
	if not ring_enabled or not visible or not _has_target():
		set_process(false)
		return
	step_animation(delta)


func _project_point(world_pt: Vector2) -> Vector2:
	if _perspective_stage != null and is_instance_valid(_perspective_stage) and _perspective_stage.has_method("project_world_2d"):
		var vp_pt: Vector2 = _perspective_stage.project_world_2d(world_pt, 0.02)
		var sub_vp = _perspective_stage.get("_viewport")
		var cont = _perspective_stage.get("_container")
		if sub_vp is SubViewport and cont is Control:
			var vp_sz := Vector2((sub_vp as SubViewport).size)
			var rect := (cont as Control).get_global_rect()
			if vp_sz.x > 1.0 and vp_sz.y > 1.0 and rect.size.x > 1.0 and rect.size.y > 1.0:
				return Vector2(rect.position.x + vp_pt.x * (rect.size.x / vp_sz.x), rect.position.y + vp_pt.y * (rect.size.y / vp_sz.y))
		return vp_pt
	if _use_fallback_center:
		return world_pt
	if _player != null and is_instance_valid(_player):
		var ct: Transform2D = _player.get_viewport().get_canvas_transform()
		return ct * world_pt
	return world_pt


func _get_world_center() -> Vector2:
	if _use_fallback_center:
		return _fallback_center
	if _player != null and is_instance_valid(_player):
		return _player.global_position
	return size * 0.5


func get_current_breathing_radius() -> float:
	return range_radius_px + sin(_phase_breath) * BREATH_AMPLITUDE_PX


func _draw() -> void:
	if not ring_enabled or not _has_target():
		return
	var center := _get_world_center()
	var rad := get_current_breathing_radius()
	var breath01 := 0.5 + 0.5 * sin(_phase_breath)
	var col := Color(ring_color.r, ring_color.g, ring_color.b, lerpf(0.32, 0.54, breath01))
	var acc := Color(accent_color.r, accent_color.g, accent_color.b, lerpf(0.45, 0.78, breath01))

	for i in range(SEGMENT_COUNT):
		var a := _phase_rot + (float(i) / float(SEGMENT_COUNT)) * TAU
		_pts[i] = _project_point(center + Vector2(cos(a) * rad, sin(a) * rad))

	# 虚线：偶数段绘制，零 AA 保证移动端高帧率
	for i in range(0, SEGMENT_COUNT, 2):
		var p0 := _pts[i]
		var p1 := _pts[(i + 1) % SEGMENT_COUNT]
		draw_line(p0, p1, col, line_width, false)

	# 四个主方位红墨小刻度，增强呼吸旋转读感
	var quarter := SEGMENT_COUNT / 4
	for q in range(4):
		var idx := (q * quarter) % SEGMENT_COUNT
		var a := _phase_rot + (float(idx) / float(SEGMENT_COUNT)) * TAU
		var p_in := _project_point(center + Vector2(cos(a) * (rad - 10.0), sin(a) * (rad - 10.0)))
		var p_out := _project_point(center + Vector2(cos(a) * (rad + 6.0), sin(a) * (rad + 6.0)))
		draw_line(p_in, p_out, acc, line_width + 0.5, false)
