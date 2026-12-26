extends CanvasLayer
class_name SettingsUI

## 「设置」按钮 + 设置面板（目前只有「云效果」开关）。
## 面板打开时暂停游戏；自身 PROCESS_MODE_ALWAYS，暂停时仍可点击。
## 关闭后发出 closed，由 CombatRun 按当前状态重新判断暂停，本来就暂停的不会被恢复。

signal cloud_effect_toggled(enabled: bool)
signal opened
signal closed

var _button: Button
var _root: Control
var _toggle: Button
var _cloud_enabled: bool = false


func _ready() -> void:
	name = "SettingsUI"
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_button()
	_build_panel()


func _build_button() -> void:
	var holder := Control.new()
	holder.name = "SettingsButtonHolder"
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_button = Button.new()
	_button.name = "SettingsButton"
	_button.text = "设置"
	_button.focus_mode = Control.FOCUS_NONE
	# 左上角、HUD 底板下方；右侧会被滑出的背包面板盖住，所以放左边。
	_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_button.offset_left = 16
	_button.offset_top = 260
	_button.offset_right = 136
	_button.offset_bottom = 326
	_button.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.2, 0.92)
	sb.border_color = Color(1, 1, 1, 0.85)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(18)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = Color(0.26, 0.24, 0.32, 0.96)
	_button.add_theme_stylebox_override("normal", sb)
	_button.add_theme_stylebox_override("hover", sb_hover)
	_button.add_theme_stylebox_override("pressed", sb_hover)
	_button.add_theme_stylebox_override("focus", sb)
	UiFont.apply_to_control(_button, 28)
	holder.add_child(_button)
	_button.pressed.connect(toggle_panel)


func _build_panel() -> void:
	_root = Control.new()
	_root.name = "SettingsPanel"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_root)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.03, 0.03, 0.06, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.name = "Box"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -250
	panel.offset_top = -190
	panel.offset_right = 250
	panel.offset_bottom = 190
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.24, 0.15, 0.09, 0.97)
	psb.border_color = Color(0.86, 0.66, 0.36, 0.9)
	psb.set_border_width_all(4)
	psb.set_corner_radius_all(28)
	psb.content_margin_left = 28
	psb.content_margin_right = 28
	psb.content_margin_top = 22
	psb.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", psb)
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 22)
	panel.add_child(vbox)

	var title := Label.new()
	title.name = "Title"
	title.text = "设置"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(title, 36)
	vbox.add_child(title)

	var row := HBoxContainer.new()
	row.name = "CloudRow"
	row.add_theme_constant_override("separation", 16)
	vbox.add_child(row)
	var label := Label.new()
	label.name = "CloudLabel"
	label.text = "云效果"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(label, 30)
	row.add_child(label)
	_toggle = Button.new()
	_toggle.name = "CloudEffectToggle"
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.custom_minimum_size = Vector2(150, 72)
	_toggle.mouse_filter = Control.MOUSE_FILTER_STOP
	UiFont.apply_to_control(_toggle, 30)
	row.add_child(_toggle)
	_toggle.pressed.connect(_on_toggle_pressed)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	var close := Button.new()
	close.name = "CloseSettingsButton"
	close.text = "关闭"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(0, 76)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.15, 0.2, 0.96)
	csb.border_color = Color(1, 1, 1, 0.85)
	csb.set_border_width_all(3)
	csb.set_corner_radius_all(16)
	var csb_hover := csb.duplicate() as StyleBoxFlat
	csb_hover.bg_color = Color(0.26, 0.24, 0.32, 0.98)
	close.add_theme_stylebox_override("normal", csb)
	close.add_theme_stylebox_override("hover", csb_hover)
	close.add_theme_stylebox_override("pressed", csb_hover)
	close.add_theme_stylebox_override("focus", csb)
	UiFont.apply_to_control(close, 30)
	close.pressed.connect(close_panel)
	vbox.add_child(close)
	_refresh_toggle()


func _refresh_toggle() -> void:
	if _toggle == null:
		return
	_toggle.text = "开" if _cloud_enabled else "关"
	var sb := StyleBoxFlat.new()
	if _cloud_enabled:
		sb.bg_color = Color(0.12, 0.28, 0.26, 0.96)
		sb.border_color = Color(0.55, 0.9, 0.75, 0.9)
	else:
		sb.bg_color = Color(0.3, 0.22, 0.22, 0.96)
		sb.border_color = Color(0.8, 0.7, 0.65, 0.9)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(16)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = sb.bg_color.lightened(0.1)
	for st in ["normal", "focus"]:
		_toggle.add_theme_stylebox_override(st, sb)
	_toggle.add_theme_stylebox_override("hover", sb_hover)
	_toggle.add_theme_stylebox_override("pressed", sb_hover)


func set_cloud_effect_enabled(enabled: bool) -> void:
	_cloud_enabled = enabled
	_refresh_toggle()


func cloud_effect_enabled() -> bool:
	return _cloud_enabled


func _on_toggle_pressed() -> void:
	_cloud_enabled = not _cloud_enabled
	_refresh_toggle()
	cloud_effect_toggled.emit(_cloud_enabled)


func is_open() -> bool:
	return _root != null and _root.visible


func open_panel() -> void:
	if is_open():
		return
	_root.visible = true
	opened.emit()


func close_panel() -> void:
	if not is_open():
		return
	_root.visible = false
	closed.emit()


func toggle_panel() -> void:
	if is_open():
		close_panel()
	else:
		open_panel()


func settings_button() -> Button:
	return _button


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	if event.is_action_pressed("ui_cancel"):
		close_panel()
		get_viewport().set_input_as_handled()
