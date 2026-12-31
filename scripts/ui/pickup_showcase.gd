extends CanvasLayer
class_name PickupShowcase

## Close-up of a picked-up prop: black mask, big icon, name, effect text.
## Runs while the tree is paused. It only closes through one of the two
## buttons: "keep" (prop goes to the backpack) or "discard" (prop vanishes).
## Taps elsewhere and key presses do nothing.

signal kept
signal discarded

var item_id: String = ""
var _root: Control
var _icon: Control
var _name_label: Label
var _effect_label: Label
var _decided: bool = false
var _keep_button: Button
var _discard_button: Button


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(id: String, item_name: String, effect: String) -> void:
	item_id = id
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_root)

	var mask := ColorRect.new()
	mask.name = "BlackMask"
	mask.color = Color(0, 0, 0, 1.0)
	mask.set_anchors_preset(Control.PRESET_FULL_RECT)
	mask.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(mask)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -320
	box.offset_right = 320
	box.offset_top = -440
	box.offset_bottom = 440
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 28)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)

	_icon = _IconView.new()
	_icon.name = "Icon"
	(_icon as _IconView).item_id = id
	var safe := ViewportLayout.get_safe_rect(self)
	_icon.custom_minimum_size = Vector2(minf(640.0, maxf(240.0, safe.size.x - 80.0)), minf(380.0, maxf(180.0, safe.size.y * 0.35)))
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_icon)

	_name_label = Label.new()
	_name_label.name = "ItemName"
	_name_label.text = item_name
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_name_label, 60)
	box.add_child(_name_label)

	_effect_label = Label.new()
	_effect_label.name = "Effect"
	_effect_label.text = effect
	_effect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effect_label.modulate = Color(1.0, 0.88, 0.55, 1.0)
	_effect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_effect_label, 36)
	box.add_child(_effect_label)

	var row := HBoxContainer.new()
	row.name = "ChoiceRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 48)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)

	_keep_button = _make_button("KeepButton", "保留",
		Color(0.55, 0.40, 0.12, 0.96), Color(0.70, 0.52, 0.16, 0.98), Color(1.0, 0.86, 0.45, 1.0))
	_keep_button.pressed.connect(_choose.bind(true))
	row.add_child(_keep_button)

	_discard_button = _make_button("DiscardButton", "丢弃",
		Color(0.16, 0.15, 0.2, 0.92), Color(0.26, 0.24, 0.32, 0.96), Color(1, 1, 1, 0.7))
	_discard_button.pressed.connect(_choose.bind(false))
	row.add_child(_discard_button)


func _make_button(node_name: String, text: String, bg: Color, bg_hover: Color, border: Color) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(240, 104)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(22)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = bg_hover
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_hover)
	b.add_theme_stylebox_override("pressed", sb_hover)
	b.add_theme_stylebox_override("focus", sb)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
	UiFont.apply_to_control(b, 44)
	return b


func keep_button() -> Button:
	return _keep_button


func discard_button() -> Button:
	return _discard_button


func shown_name() -> String:
	return _name_label.text if _name_label else ""


func shown_effect() -> String:
	return _effect_label.text if _effect_label else ""




## One decision per showcase: a second press must not fire twice.
func _choose(keep: bool) -> void:
	if _decided or not is_inside_tree() or is_queued_for_deletion():
		return
	_decided = true
	if keep:
		kept.emit()
	else:
		discarded.emit()


class _IconView extends Control:
	var item_id: String = ""

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.46
		# Soft halo behind the prop.
		draw_circle(c, r * 1.25, Color(1.0, 0.9, 0.6, 0.06))
		draw_circle(c, r * 1.05, Color(1.0, 0.9, 0.6, 0.08))
		PropShapes.draw(self, item_id, c, r, 1.0)
