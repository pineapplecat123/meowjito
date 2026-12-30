extends Control
class_name HudJoystick

## 固定在画面下方的虚拟摇杆：鼠标拖拽 + 触屏。始终可见，不点哪出哪。
## 注意：Godot 4.7 已有原生 VirtualJoystick，故不用该 class_name。

signal direction_changed(direction: Vector2)

var base_radius: float = 96.0
var knob_radius: float = 42.0
var deadzone: float = 0.12
## v5 MISSION BOARD paper-and-ink palette: white paper + charcoal ink + olive guide ticks, no orange, no glow.
var base_color: Color = Color("#FCFFFF")
var ring_color: Color = Color("#000000")
var knob_color: Color = Color("#FCFFFF")
var knob_outline_color: Color = Color("#888888")
var guide_color: Color = Color("#888888")

var _active: bool = false
var _pointer_id: int = -9999
var _knob_offset: Vector2 = Vector2.ZERO
var _direction: Vector2 = Vector2.ZERO
var _palette_cb: Callable = Callable()


func configure(p_base_radius: float, p_knob_radius: float, p_deadzone: float) -> void:
	base_radius = p_base_radius
	knob_radius = p_knob_radius
	deadzone = p_deadzone
	custom_minimum_size = Vector2(base_radius, base_radius) * 2.0
	size = custom_minimum_size
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_palette_cb = _apply_palette
	ThemePalette.connect_changed(_palette_cb)
	_apply_palette()
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(base_radius, base_radius) * 2.0
		size = custom_minimum_size


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)


func _apply_palette() -> void:
	## v5 纸墨摇杆跟随运行时色板：外环底 = surface，描边 = ink，刻度 = muted，旋钮描边/中心点 = joystick_knob。
	base_color = ThemePalette.get_color("surface")
	ring_color = ThemePalette.get_color("ink")
	knob_color = ThemePalette.get_color("surface")
	knob_outline_color = ThemePalette.get_color("joystick_knob")
	guide_color = ThemePalette.get_color("muted")
	queue_redraw()


func get_direction() -> Vector2:
	return _direction


func _center() -> Vector2:
	return size * 0.5


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_try_press(st.position, st.index)
		elif _active and st.index == _pointer_id:
			_release()
		accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _active and sd.index == _pointer_id:
			_drag_to(sd.position)
			accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_try_press(mb.position, -1)
		elif _active and _pointer_id == -1:
			_release()
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _active and _pointer_id == -1 and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag_to(mm.position)
			accept_event()


func _try_press(local_pos: Vector2, pointer_id: int) -> void:
	if _active:
		return
	_active = true
	_pointer_id = pointer_id
	_drag_to(local_pos)


func _drag_to(local_pos: Vector2) -> void:
	var offset := local_pos - _center()
	_knob_offset = offset
	if _knob_offset.length() > base_radius:
		_knob_offset = _knob_offset.normalized() * base_radius
	var next := JoystickMath.vector_from_offset(offset, base_radius, deadzone)
	if not next.is_equal_approx(_direction):
		_direction = next
		direction_changed.emit(_direction)
	queue_redraw()


func _release() -> void:
	_active = false
	_pointer_id = -9999
	_knob_offset = Vector2.ZERO
	if _direction != Vector2.ZERO:
		_direction = Vector2.ZERO
		direction_changed.emit(_direction)
	queue_redraw()


func _draw() -> void:
	var c := _center()
	# Outer ring: white paper fill + 2px charcoal ink outline
	draw_circle(c, base_radius, base_color)
	draw_arc(c, base_radius - 1.0, 0.0, TAU, 64, ring_color, 2.0, false)
	# Four olive guide ticks
	var tick_outer := base_radius - 6.0
	var tick_inner := base_radius - 16.0
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * tick_inner, c + d * tick_outer, guide_color, 1.5, false)
	# Knob: white fill + thick charcoal outline + small ink center dot
	var k := c + _knob_offset
	draw_circle(k, knob_radius, knob_color)
	draw_arc(k, knob_radius - 1.5, 0.0, TAU, 48, knob_outline_color, 3.0, false)
	draw_circle(k, 5.0, knob_outline_color)
