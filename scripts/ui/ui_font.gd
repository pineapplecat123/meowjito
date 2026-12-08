extends RefCounted
class_name UiFont

## 统一加载中文 UI 字体子集，避免 Label 落到默认英文字体出豆腐块。

const PATH := "res://assets/fonts/NotoSansSC-UI.ttf"
static var _font: Font = null


static func get_font() -> Font:
	if _font != null:
		return _font
	if ResourceLoader.exists(PATH):
		_font = load(PATH) as Font
	if _font == null:
		push_warning("UiFont: 无法加载 %s" % PATH)
	return _font


static func apply_to_control(ctrl: Control, size: int = 22) -> void:
	if ctrl == null:
		return
	var f := get_font()
	if f != null:
		ctrl.add_theme_font_override("font", f)
	ctrl.add_theme_font_size_override("font_size", size)
