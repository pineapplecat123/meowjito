extends CanvasLayer
class_name PickupShowcase

## Close-up of a picked-up prop: black mask, big icon, name, effect text.
## Runs while the tree is paused. A tap / click / key press closes it.

signal closed

var item_id: String = ""
var _root: Control
var _icon: Control
var _name_label: Label
var _effect_label: Label
var _close_emitted: bool = false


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
	_icon.custom_minimum_size = Vector2(640, 380)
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

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = "点击任意处继续"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(hint, 26)
	box.add_child(hint)



func shown_name() -> String:
	return _name_label.text if _name_label else ""


func shown_effect() -> String:
	return _effect_label.text if _effect_label else ""




## Catches presses anywhere, even when another HUD control (joystick, bag button)
## swallows the GUI event first.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_request_close()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		_request_close()
	elif event is InputEventKey and event.pressed and not event.echo:
		_request_close()


## One close per showcase: a touch plus its emulated mouse click must not close twice.
func _request_close() -> void:
	if _close_emitted or not is_inside_tree() or is_queued_for_deletion():
		return
	_close_emitted = true
	get_viewport().set_input_as_handled()
	closed.emit()


class _IconView extends Control:
	var item_id: String = ""

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.46
		# Soft halo behind the prop.
		draw_circle(c, r * 1.25, Color(1.0, 0.9, 0.6, 0.06))
		draw_circle(c, r * 1.05, Color(1.0, 0.9, 0.6, 0.08))
		PropShapes.draw(self, item_id, c, r, 1.0)
