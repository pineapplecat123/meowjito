extends CanvasLayer
class_name SettingsUI

## 「设置」按钮 + 设置面板：v5 纸墨风「设置 · 配色」面板（打开即是配色页，没有标签页）。
## 暴露 ThemePalette 的 16 个颜色槽 + 淡云透明度，
## 支持实时预览、HSL 滑条 + #HEX 直填、预设切换、恢复默认、单个色槽复制 / 粘贴颜色与本地持久化。
## 色板列表支持从任意位置（色卡、色块、滑条、输入框）上下拖动滚动。
## 面板打开时暂停游戏；自身 PROCESS_MODE_ALWAYS，暂停时仍可点击。
## 关闭后发出 closed，由 CombatRun 按当前状态重新判断暂停，本来就暂停的不会被恢复。

signal opened
signal closed
signal return_to_main_menu_requested

const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")

const PANEL_HALF_W := 336.0
const PANEL_HALF_H := 560.0

var _button: Button
var _root: Control
var _dim: ColorRect
var _panel: PanelContainer
var _panel_built: bool = false
var _last_paste_status: String = ""
var _title: Label
var _close: Button
var _palette_page: Control

var _preview: Control
var _rows_box: VBoxContainer
var _color_rows: Dictionary = {}
var _expanded_key: String = ""
var _cloud_slider: HSlider
var _cloud_value_label: Label
var _preset_buttons: Dictionary = {}
var _quality_buttons: Dictionary = {}
var _quality_hint_label: Label
var _quality_cb: Callable = Callable()
var _patch_row: HBoxContainer
var _check_update_btn: Button
var _clear_patch_btn: Button
var _return_menu_btn: Button
var _return_menu_visible: bool = false
var _reset_button: Button
var _copy_button: Button
var _copy_timer: Timer
var _paste_status: Label
## 单个颜色的游戏内暂存：手机网页端无法读写系统剪贴板时也能复制、粘贴。
var _copied_slot_hex: String = ""
var _last_clipboard_written: String = ""
var _stale_clipboard: String = ""
var _copied_slot_key: String = ""
var _pasted_slot_key: String = ""
var _slot_feedback_timer: Timer
var _scroll: ScrollContainer

## 色板列表拖动滚动状态（鼠标 + 触摸）。
const DRAG_THRESHOLD := 12.0
const DRAG_VERTICAL_RATIO := 1.2
var _drag_active: bool = false
var _drag_is_touch: bool = false
var _drag_touch_index: int = -1
var _drag_scrolling: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _drag_last: Vector2 = Vector2.ZERO
var _drag_accum: float = 0.0
var _drag_slider: HSlider = null
var _drag_slider_value: float = 0.0
var _drag_line_edit: LineEdit = null
var _syncing: bool = false
var _palette_cb: Callable = Callable()


func _ready() -> void:
	name = "SettingsUI"
	layer = 30  # 高于无限火力 HUD（layer 25），设置弹窗盖在 HUD 之上
	process_mode = Node.PROCESS_MODE_ALWAYS
	V.sync_palette()
	_build_button()
	_build_panel_shell()
	_palette_cb = _on_palette_changed
	ThemePalette.connect_changed(_palette_cb)
	_quality_cb = _on_quality_changed
	GameSettings.connect_quality_changed(_quality_cb)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_layout_responsive):
		vp.size_changed.connect(_layout_responsive)
	_layout_responsive()


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)
	if _quality_cb.is_valid():
		GameSettings.disconnect_quality_changed(_quality_cb)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_layout_responsive):
		vp.size_changed.disconnect(_layout_responsive)


# ---------------------------------------------------------------- 样式小工具
func _paper() -> Color:
	return ThemePalette.get_color("paper")

func _surface() -> Color:
	return ThemePalette.get_color("surface")

func _ink() -> Color:
	return ThemePalette.get_color("ink")

func _muted() -> Color:
	return ThemePalette.get_color("muted")

func _accent() -> Color:
	return ThemePalette.get_color("accent_primary")


func _flat(bg: Color, border: Color, width: int = 2, pad: Vector2 = Vector2(10, 4)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(0)
	s.anti_aliasing = false
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s


func _style_ink_button(b: Button, filled: bool = false) -> void:
	## v5 直角硬墨线按钮；filled = 墨色实心反白字（选中态）。
	var ink := _ink()
	var normal := _flat(ink if filled else _surface(), ink, 2)
	var hover := _flat(ink.lightened(0.12) if filled else _surface().lerp(_paper(), 0.6), ink, 2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", normal)
	var fg := _surface() if filled else ink
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, fg)


func _style_accent_button(b: Button) -> void:
	var ink := _ink()
	var acc := _accent()
	var normal := _flat(acc, ink, 2)
	var hover := _flat(acc.darkened(0.12), ink, 2)
	for st in ["normal", "focus"]:
		b.add_theme_stylebox_override(st, normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, _surface())


func _make_button(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	UiFont.apply_to_control(b, size)
	return b


func _make_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := V.label(text, size, color, bold)
	return l


# ---------------------------------------------------------------- 入口按钮
func _build_button() -> void:
	var holder := Control.new()
	holder.name = "SettingsButtonHolder"
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_button = _make_button("设置", 28)
	_button.name = "SettingsButton"
	# 左上角、HUD 底板下方；右侧会被滑出的背包面板盖住，所以放左边。
	_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_button.offset_left = 16
	_button.offset_top = 260
	_button.offset_right = 136
	_button.offset_bottom = 326
	_style_ink_button(_button)
	holder.add_child(_button)
	V.attach_dither_shadow(_button, ThemePalette.get_color("shadow"), 5.0)
	_button.pressed.connect(toggle_panel)


# ---------------------------------------------------------------- 面板（懒加载，首次打开或访问子控件时再建）
func _build_panel_shell() -> void:
	_root = Control.new()
	_root.name = "SettingsPanel"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_root)

	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(_ink(), 0.45)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	_panel = PanelContainer.new()
	_panel.name = "Box"
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -PANEL_HALF_W
	_panel.offset_top = -PANEL_HALF_H
	_panel.offset_right = PANEL_HALF_W
	_panel.offset_bottom = PANEL_HALF_H
	_root.add_child(_panel)
	_root.resized.connect(_layout_responsive)


func is_panel_built() -> bool:
	return _panel_built


func _ensure_panel_built() -> void:
	if _panel_built:
		return
	if _root == null or _panel == null:
		_build_panel_shell()
	_panel_built = true
	V.attach_dither_shadow(_panel, ThemePalette.get_color("shadow"), 7.0)

	var vbox := VBoxContainer.new()
	vbox.name = "Content"
	vbox.add_theme_constant_override("separation", 14)
	_panel.add_child(vbox)

	_title = _make_label("设置 · 配色", 36, _ink(), true)
	_title.name = "Title"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title)

	_build_palette_page(vbox)

	_close = _make_button("关闭", 30)
	_close.name = "CloseSettingsButton"
	_close.custom_minimum_size = Vector2(0, 72)
	_close.pressed.connect(close_panel)
	vbox.add_child(_close)

	_apply_panel_style()
	_refresh_palette_controls()
	_layout_responsive()


func _layout_responsive() -> void:
	var safe := ViewportLayout.get_safe_rect(self)
	if _button != null:
		_button.offset_left = safe.position.x + 16.0
		_button.offset_top = safe.position.y + 260.0
		_button.offset_right = _button.offset_left + 120.0
		_button.offset_bottom = _button.offset_top + 66.0
	if _panel != null:
		var pref := Vector2(PANEL_HALF_W * 2.0, PANEL_HALF_H * 2.0)
		var rect := ViewportLayout.clamped_modal_rect(safe, pref, Vector2(18.0, 18.0))
		ViewportLayout.apply_rect_offsets(_panel, rect)


func _build_palette_page(vbox: VBoxContainer) -> void:
	_palette_page = VBoxContainer.new()
	_palette_page.name = "PalettePage"
	(_palette_page as VBoxContainer).add_theme_constant_override("separation", 10)
	_palette_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_palette_page)

	# 画质档位选择（高 / 标准 / 流畅）
	_build_quality_bar(_palette_page)

	# 顶部常驻实时预览条
	var preview_frame := PanelContainer.new()
	preview_frame.name = "PalettePreviewFrame"
	_palette_page.add_child(preview_frame)
	_preview = Control.new()
	_preview.name = "PalettePreview"
	_preview.custom_minimum_size = Vector2(0, 118)
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.draw.connect(_draw_preview)
	_preview.resized.connect(_preview.queue_redraw)
	preview_frame.add_child(_preview)

	_scroll = ScrollContainer.new()
	_scroll.name = "PaletteScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = false
	_palette_page.add_child(_scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "PaletteRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 6)
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_rows_box)

	for group in ThemePalette.GROUPS:
		var header := _make_label("〔%s〕" % str(group[0]), 22, _muted(), true)
		header.name = "Group_%s" % str(group[0])
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows_box.add_child(header)
		for key in group[1]:
			_rows_box.add_child(_make_color_row(str(key)))
		if bool(group[2]):
			_rows_box.add_child(_make_cloud_row())

	_build_action_bar()


func _build_quality_bar(parent: VBoxContainer) -> void:
	var wrap := VBoxContainer.new()
	wrap.name = "QualitySection"
	wrap.add_theme_constant_override("separation", 4)
	parent.add_child(wrap)

	var row := HBoxContainer.new()
	row.name = "QualityRow"
	row.add_theme_constant_override("separation", 8)
	wrap.add_child(row)

	var lbl := _make_label("画质", 22, _ink(), true)
	lbl.name = "QualityLabel"
	lbl.custom_minimum_size = Vector2(56, 0)
	row.add_child(lbl)

	for qid in GameSettings.QUALITY_IDS:
		var b := _make_button(str(GameSettings.QUALITY_NAMES[qid]), 22)
		b.name = "Quality_%s" % qid
		b.custom_minimum_size = Vector2(0, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(qid)
		b.pressed.connect(func() -> void: GameSettings.set_quality(id))
		row.add_child(b)
		_quality_buttons[id] = b

	_quality_hint_label = _make_label("", 17, _muted(), true)
	_quality_hint_label.name = "QualityHintLabel"
	_quality_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wrap.add_child(_quality_hint_label)


func _on_quality_changed(_profile: Dictionary) -> void:
	if not _panel_built:
		return
	_style_quality_buttons()
	if _check_update_btn != null:
		_style_ink_button(_check_update_btn)
	if _clear_patch_btn != null:
		_style_ink_button(_clear_patch_btn)


func _style_quality_buttons() -> void:
	var cur := GameSettings.get_quality()
	for qid in _quality_buttons:
		var b: Button = _quality_buttons[qid]
		if str(qid) == cur:
			_style_accent_button(b)
		else:
			_style_ink_button(b)
	if _quality_hint_label != null:
		_quality_hint_label.text = str(GameSettings.QUALITY_HINTS.get(cur, ""))
		_quality_hint_label.add_theme_color_override("font_color", _muted())
	var qlbl := _palette_page.get_node_or_null("QualitySection/QualityRow/QualityLabel") as Label if _palette_page != null else null
	if qlbl != null:
		qlbl.add_theme_color_override("font_color", _ink())


func _make_color_row(key: String) -> Control:
	var wrap := VBoxContainer.new()
	wrap.name = "Row_%s" % key
	wrap.add_theme_constant_override("separation", 4)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var head := Button.new()
	head.name = "RowButton_%s" % key
	head.focus_mode = Control.FOCUS_NONE
	head.custom_minimum_size = Vector2(0, 52)
	head.mouse_filter = Control.MOUSE_FILTER_PASS
	head.pressed.connect(func() -> void: toggle_editor(key))
	# 复制 / 粘贴与展开按钮互为独立控件，点击复制或粘贴不会展开色槽。
	var stack := MarginContainer.new()
	stack.name = "RowStack_%s" % key
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(stack)
	stack.add_child(head)

	var inset := MarginContainer.new()
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_theme_constant_override("margin_left", 12)
	inset.add_theme_constant_override("margin_right", 12)
	stack.add_child(inset)

	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 10)
	inset.add_child(line)

	var swatch := Control.new()
	swatch.name = "Swatch_%s" % key
	swatch.custom_minimum_size = Vector2(36, 36)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.draw.connect(func() -> void:
		var r := Rect2(Vector2.ZERO, swatch.size)
		swatch.draw_rect(r, ThemePalette.get_color(key))
		swatch.draw_rect(r, ThemePalette.get_color("ink"), false, 2.0))
	swatch.resized.connect(swatch.queue_redraw)
	line.add_child(swatch)

	var nm := _make_label(str(ThemePalette.SLOT_NAMES.get(key, key)), 22, _ink(), true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(nm)

	var hex := _make_label(ThemePalette.get_hex(key), 21, _muted(), true)
	hex.name = "Hex_%s" % key
	hex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(hex)

	# 每个色槽都能直接复制 / 粘贴单个颜色，无需展开调色器。
	var copy_slot := _make_button("复制", 19)
	copy_slot.name = "CopySlot_%s" % key
	copy_slot.mouse_filter = Control.MOUSE_FILTER_PASS
	copy_slot.custom_minimum_size = Vector2(58, 40)
	copy_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy_slot.tooltip_text = "复制这个颜色"
	copy_slot.pressed.connect(func() -> void: copy_slot_color(key))
	line.add_child(copy_slot)

	var paste_slot := _make_button("粘贴", 19)
	paste_slot.name = "PasteSlot_%s" % key
	paste_slot.mouse_filter = Control.MOUSE_FILTER_PASS
	paste_slot.custom_minimum_size = Vector2(58, 40)
	paste_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	paste_slot.tooltip_text = "粘贴到这个颜色"
	paste_slot.pressed.connect(func() -> void: paste_slot_color(key))
	line.add_child(paste_slot)

	# 行内调色器：H / S / L 三条滑条 + #HEX 输入框
	var editor := VBoxContainer.new()
	editor.name = "Editor_%s" % key
	editor.visible = false
	editor.add_theme_constant_override("separation", 4)
	editor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(editor)

	var sliders: Dictionary = {}
	var value_labels: Dictionary = {}
	for ch in [["h", "H"], ["s", "S"], ["l", "L"]]:
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 10)
		srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		editor.add_child(srow)
		var tag := _make_label(str(ch[1]), 20, _ink(), true)
		tag.custom_minimum_size = Vector2(26, 0)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		srow.add_child(tag)
		var sl := HSlider.new()
		sl.name = "Slider_%s_%s" % [str(ch[1]), key]
		sl.min_value = 0.0
		sl.max_value = 360.0 if str(ch[0]) == "h" else 100.0
		sl.step = 1.0
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.custom_minimum_size = Vector2(0, 34)
		sl.focus_mode = Control.FOCUS_NONE
		sl.mouse_filter = Control.MOUSE_FILTER_PASS
		srow.add_child(sl)
		var vl := _make_label("", 18, _muted())
		vl.custom_minimum_size = Vector2(52, 0)
		vl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		srow.add_child(vl)
		var comp := str(ch[0])
		sl.value_changed.connect(func(v: float) -> void: _on_hsl_changed(key, comp, v))
		sliders[comp] = sl
		value_labels[comp] = vl

	var hex_row := HBoxContainer.new()
	hex_row.add_theme_constant_override("separation", 10)
	hex_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	editor.add_child(hex_row)
	var hex_tag := _make_label("#HEX", 20, _ink(), true)
	hex_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hex_row.add_child(hex_tag)
	var edit := LineEdit.new()
	edit.name = "HexEdit_%s" % key
	edit.max_length = 7
	edit.custom_minimum_size = Vector2(160, 44)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiFont.apply_to_control(edit, 22)
	edit.mouse_filter = Control.MOUSE_FILTER_PASS
	edit.text = ThemePalette.get_hex(key)
	hex_row.add_child(edit)
	edit.text_changed.connect(func(t: String) -> void: _on_hex_typed(key, t))
	edit.text_submitted.connect(func(t: String) -> void:
		_on_hex_typed(key, t)
		edit.text = ThemePalette.get_hex(key))

	_color_rows[key] = {
		"wrap": wrap, "head": head, "swatch": swatch, "name": nm, "hex": hex,
		"copy": copy_slot, "paste": paste_slot,
		"editor": editor, "sliders": sliders, "values": value_labels, "edit": edit,
	}
	return wrap


func _make_cloud_row() -> Control:
	var wrap := VBoxContainer.new()
	wrap.name = "Row_cloud_opacity"
	wrap.add_theme_constant_override("separation", 4)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(line)
	var nm := _make_label("淡云叠加透明度", 22, _ink(), true)
	nm.custom_minimum_size = Vector2(190, 48)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(nm)
	_cloud_slider = HSlider.new()
	_cloud_slider.name = "CloudOpacitySlider"
	_cloud_slider.min_value = ThemePalette.CLOUD_OPACITY_MIN
	_cloud_slider.max_value = ThemePalette.CLOUD_OPACITY_MAX
	_cloud_slider.step = 0.01
	_cloud_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cloud_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cloud_slider.custom_minimum_size = Vector2(0, 40)
	_cloud_slider.focus_mode = Control.FOCUS_NONE
	_cloud_slider.mouse_filter = Control.MOUSE_FILTER_PASS
	_cloud_slider.value = ThemePalette.get_float("cloud_opacity")
	line.add_child(_cloud_slider)
	_cloud_value_label = _make_label("", 21, _muted(), true)
	_cloud_value_label.name = "CloudOpacityValue"
	_cloud_value_label.custom_minimum_size = Vector2(64, 0)
	_cloud_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cloud_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(_cloud_value_label)
	_cloud_slider.value_changed.connect(_on_cloud_slider_changed)
	_refresh_cloud_label()
	return wrap


func _build_action_bar() -> void:
	var bar := VBoxContainer.new()
	bar.name = "PaletteActions"
	bar.add_theme_constant_override("separation", 8)
	_palette_page.add_child(bar)

	var presets := HBoxContainer.new()
	presets.name = "PresetRow"
	presets.add_theme_constant_override("separation", 8)
	bar.add_child(presets)
	var short_names := {"default": "默认", "warm_paper": "暖纸复古", "mono": "复古纯黑白", "terminal": "深夜终端"}
	for pid in ThemePalette.PRESET_IDS:
		var b := _make_button(str(short_names[pid]), 21)
		b.name = "Preset_%s" % pid
		b.tooltip_text = str(ThemePalette.PRESET_NAMES[pid])
		b.custom_minimum_size = Vector2(0, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(pid)
		b.pressed.connect(func() -> void: ThemePalette.apply_preset(id))
		presets.add_child(b)
		_preset_buttons[id] = b

	var actions := HBoxContainer.new()
	actions.name = "ActionRow"
	actions.add_theme_constant_override("separation", 8)
	bar.add_child(actions)
	_reset_button = _make_button("恢复默认", 23)
	_reset_button.name = "ResetPaletteButton"
	_reset_button.custom_minimum_size = Vector2(0, 58)
	_reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_button.pressed.connect(func() -> void: ThemePalette.reset_defaults())
	actions.add_child(_reset_button)
	_copy_button = _make_button("复制色板", 23)
	_copy_button.name = "CopyPaletteButton"
	_copy_button.custom_minimum_size = Vector2(0, 58)
	_copy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_copy_button.pressed.connect(copy_palette)
	actions.add_child(_copy_button)
	_patch_row = HBoxContainer.new()
	_patch_row.name = "HotPatchRow"
	_patch_row.add_theme_constant_override("separation", 8)
	_patch_row.visible = HotPatcher.is_hot_patch_platform() or HotPatcher.has_local_patch()
	bar.add_child(_patch_row)
	_check_update_btn = _make_button("检查更新", 21)
	_check_update_btn.name = "CheckUpdateButton"
	_check_update_btn.custom_minimum_size = Vector2(0, 52)
	_check_update_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_check_update_btn.pressed.connect(_on_check_update_pressed)
	_patch_row.add_child(_check_update_btn)
	_clear_patch_btn = _make_button("清除热更", 21)
	_clear_patch_btn.name = "ClearPatchButton"
	_clear_patch_btn.custom_minimum_size = Vector2(0, 52)
	_clear_patch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clear_patch_btn.pressed.connect(_on_clear_patch_pressed)
	_patch_row.add_child(_clear_patch_btn)

	_paste_status = _make_label("", 19, _muted(), true)
	_paste_status.name = "PasteStatusLabel"
	_paste_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paste_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_paste_status.visible = false
	bar.add_child(_paste_status)

	_return_menu_btn = _make_button("返回主菜单", 23)
	_return_menu_btn.name = "ReturnMainMenuButton"
	_return_menu_btn.custom_minimum_size = Vector2(0, 56)
	_return_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_return_menu_btn.visible = _return_menu_visible
	_return_menu_btn.pressed.connect(func() -> void:
		close_panel()
		return_to_main_menu_requested.emit()
	)
	bar.add_child(_return_menu_btn)

	_slot_feedback_timer = Timer.new()
	_slot_feedback_timer.one_shot = true
	_slot_feedback_timer.wait_time = 1.4
	_slot_feedback_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_slot_feedback_timer.timeout.connect(func() -> void:
		_pasted_slot_key = ""
		_style_slot_clipboard_buttons())
	add_child(_slot_feedback_timer)

	_copy_timer = Timer.new()
	_copy_timer.one_shot = true
	_copy_timer.wait_time = 1.4
	_copy_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_copy_timer.timeout.connect(func() -> void:
		if _copy_button != null:
			_copy_button.text = "复制色板")
	add_child(_copy_timer)


# ---------------------------------------------------------------- 预览条绘制
func _draw_preview() -> void:
	var ci := _preview
	var w := ci.size.x
	var h := ci.size.y
	if w <= 0.0 or h <= 0.0:
		return
	var paper := _paper()
	var surface := _surface()
	var ink := _ink()
	var muted := _muted()
	var accent := _accent()
	var green := ThemePalette.get_color("accent_secondary_1")
	var gold := ThemePalette.get_color("accent_secondary_2")
	var gold_light := ThemePalette.get_color("accent_secondary_2_light")
	var font := UiFont.get_font()
	if font == null:
		font = ThemeDB.fallback_font
	ci.draw_rect(Rect2(0, 0, w, h), paper)

	# 迷你血条
	var hp := Rect2(12, 12, w * 0.42, 16)
	var cta_x := w - 118.0 - 12.0
	ci.draw_rect(hp, surface)
	ci.draw_rect(hp, ink, false, 1.5)
	var inner := hp.grow(-3)
	var segs := 10
	var gap := 2.0
	var sw := (inner.size.x - gap * float(segs - 1)) / float(segs)
	for i in segs:
		var r := Rect2(inner.position.x + float(i) * (sw + gap), inner.position.y, sw, inner.size.y)
		if i < 7:
			ci.draw_rect(r, accent)
		else:
			V.draw_bayer(ci, r, muted, 2.0, 8)
	# 指针绿四角标小样
	var px := hp.end.x + 18.0
	var pv := "预览"
	var pvw := font.get_string_size(pv, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	if px + pvw < cta_x - 8.0:
		ci.draw_string(font, Vector2(px, 26), pv, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, muted)

	# 6 类迷你芯片：载体 / 修饰 / 钩子 / 宿主 / 爆发 / 指针
	var names := ["载体", "修饰", "钩子", "宿主", "爆发", "指针"]
	var top := 46.0
	var ch := 60.0
	var margin := 12.0
	var cgap := 8.0
	var cw := (w - margin * 2.0 - cgap * 5.0) / 6.0
	for i in 6:
		var x := margin + float(i) * (cw + cgap)
		var r := Rect2(x, top, cw, ch)
		var fg := ink
		match i:
			0: # 载体：纯墨实心
				ci.draw_rect(r, ink)
				fg = surface
			1: # 修饰：亮白底 + 四角加粗 L 边
				ci.draw_rect(r, surface)
				ci.draw_rect(r, ink, false, 1.5)
				var L := 9.0
				var t := 3.0
				for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
					var sx := 1.0 if (c as Vector2).x == r.position.x else -1.0
					var sy := 1.0 if (c as Vector2).y == r.position.y else -1.0
					ci.draw_rect(Rect2(minf(c.x, c.x + sx * L), minf(c.y, c.y + sy * t), L, t), ink)
					ci.draw_rect(Rect2(minf(c.x, c.x + sx * t), minf(c.y, c.y + sy * L), t, L), ink)
			2: # 钩子：沙金 Bayer 4×4 像素渐变右指箭头
				var notch := 12.0
				var pts := PackedVector2Array([
					r.position, Vector2(r.end.x - notch, r.position.y), Vector2(r.end.x, r.position.y + ch * 0.5),
					Vector2(r.end.x - notch, r.end.y), Vector2(r.position.x, r.end.y),
					Vector2(r.position.x + notch * 0.6, r.position.y + ch * 0.5)])
				ci.draw_colored_polygon(pts, gold_light)
				var cell := 3.0
				var yy := r.position.y
				while yy < r.end.y:
					var xx := r.position.x
					while xx < r.end.x:
						var u := (xx - r.position.x) / maxf(1.0, r.size.x)
						var bx := int(floor(xx / cell)) % 4
						var by := int(floor(yy / cell)) % 4
						var b: int = V.BAYER4[by * 4 + bx]
						if float(b) / 16.0 < u:
							var q := Rect2(xx, yy, minf(cell, r.end.x - xx), minf(cell, r.end.y - yy))
							# 只在箭头多边形内部粗略裁剪：避开右侧尖角外
							if Geometry2D.is_point_in_polygon(q.get_center(), pts):
								ci.draw_rect(q, gold)
						xx += cell
					yy += cell
				ci.draw_polyline(pts + PackedVector2Array([pts[0]]), ink, 1.5, false)
			3: # 宿主：细黑虚线框
				ci.draw_rect(r, surface)
				var dash := 5.0
				var xx2 := r.position.x
				while xx2 < r.end.x:
					var e := minf(dash, r.end.x - xx2)
					ci.draw_rect(Rect2(xx2, r.position.y, e, 1.5), ink)
					ci.draw_rect(Rect2(xx2, r.end.y - 1.5, e, 1.5), ink)
					xx2 += dash * 2.0
				var yy2 := r.position.y
				while yy2 < r.end.y:
					var e2 := minf(dash, r.end.y - yy2)
					ci.draw_rect(Rect2(r.position.x, yy2, 1.5, e2), ink)
					ci.draw_rect(Rect2(r.end.x - 1.5, yy2, 1.5, e2), ink)
					yy2 += dash * 2.0
			4: # 爆发：绯红 + Y2K 四芒星
				ci.draw_rect(r, accent)
				ci.draw_rect(r, ink, false, 1.5)
				var c := Vector2(r.end.x - 11.0, r.position.y + 11.0)
				var star := PackedVector2Array([
					c + Vector2(0, -8), c + Vector2(2, -2), c + Vector2(8, 0), c + Vector2(2, 2),
					c + Vector2(0, 8), c + Vector2(-2, 2), c + Vector2(-8, 0), c + Vector2(-2, -2)])
				ci.draw_colored_polygon(star, surface)
				fg = surface
			5: # 指针：终端绿悬空四角标
				var k := 8.0
				var t2 := 2.5
				for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
					var sx := 1.0 if (c as Vector2).x == r.position.x else -1.0
					var sy := 1.0 if (c as Vector2).y == r.position.y else -1.0
					ci.draw_rect(Rect2(minf(c.x, c.x + sx * k), minf(c.y, c.y + sy * t2), k, t2), green)
					ci.draw_rect(Rect2(minf(c.x, c.x + sx * t2), minf(c.y, c.y + sy * k), t2, k), green)
		var ts := font.get_string_size(names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
		ci.draw_string(font, Vector2(r.position.x + (cw - ts.x) * 0.5 - (3.0 if i == 2 else 0.0), top + ch * 0.5 + 7.0), names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, fg)

	# 迷你主按钮 CTA
	var bw := 118.0
	var cta := Rect2(cta_x, 7.0, bw, 28.0)
	V.draw_checker(ci, Rect2(cta.position + Vector2(4, 4), cta.size), ThemePalette.get_color("shadow"), 3.0)
	ci.draw_rect(cta, accent)
	ci.draw_rect(cta, ink, false, 2.0)
	var ct := "继续战斗"
	var cts := font.get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	ci.draw_string(font, Vector2(cta.position.x + (bw - cts.x) * 0.5, cta.position.y + 18.0), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, surface)


# ---------------------------------------------------------------- 配色交互
func toggle_editor(key: String) -> void:
	_ensure_panel_built()
	_expanded_key = "" if _expanded_key == key else key
	for k in _color_rows:
		var ed: Control = _color_rows[k]["editor"]
		ed.visible = str(k) == _expanded_key
	if _expanded_key != "":
		_sync_editor(_expanded_key)


func expanded_key() -> String:
	return _expanded_key


func color_row(key: String) -> Dictionary:
	_ensure_panel_built()
	return _color_rows.get(key, {})


static func rgb_to_hsl(c: Color) -> Vector3:
	var mx := maxf(c.r, maxf(c.g, c.b))
	var mn := minf(c.r, minf(c.g, c.b))
	var l := (mx + mn) * 0.5
	var h := 0.0
	var s := 0.0
	var d := mx - mn
	if d > 0.00001:
		s = d / (1.0 - absf(2.0 * l - 1.0)) if absf(2.0 * l - 1.0) < 0.99999 else 0.0
		if mx == c.r:
			h = fmod((c.g - c.b) / d, 6.0)
		elif mx == c.g:
			h = (c.b - c.r) / d + 2.0
		else:
			h = (c.r - c.g) / d + 4.0
		h *= 60.0
		if h < 0.0:
			h += 360.0
	return Vector3(h, clampf(s, 0.0, 1.0), clampf(l, 0.0, 1.0))


static func hsl_to_rgb(h: float, s: float, l: float) -> Color:
	h = fmod(fmod(h, 360.0) + 360.0, 360.0)
	s = clampf(s, 0.0, 1.0)
	l = clampf(l, 0.0, 1.0)
	var c := (1.0 - absf(2.0 * l - 1.0)) * s
	var x := c * (1.0 - absf(fmod(h / 60.0, 2.0) - 1.0))
	var m := l - c * 0.5
	var r := 0.0
	var g := 0.0
	var b := 0.0
	if h < 60.0:
		r = c; g = x
	elif h < 120.0:
		r = x; g = c
	elif h < 180.0:
		g = c; b = x
	elif h < 240.0:
		g = x; b = c
	elif h < 300.0:
		r = x; b = c
	else:
		r = c; b = x
	return Color(r + m, g + m, b + m)


func _on_hsl_changed(key: String, comp: String, v: float) -> void:
	if _syncing or not _color_rows.has(key):
		return
	var sl: Dictionary = _color_rows[key]["sliders"]
	var h := float((sl["h"] as HSlider).value)
	var s := float((sl["s"] as HSlider).value) / 100.0
	var l := float((sl["l"] as HSlider).value) / 100.0
	ThemePalette.set_color(key, hsl_to_rgb(h, s, l), true)


func _on_hex_typed(key: String, text: String) -> void:
	if _syncing:
		return
	ThemePalette.set_hex(key, text, true)


func _on_cloud_slider_changed(v: float) -> void:
	if _syncing:
		return
	ThemePalette.set_float("cloud_opacity", v, true)


func _refresh_cloud_label() -> void:
	if _cloud_value_label != null:
		_cloud_value_label.text = "%d%%" % int(round(ThemePalette.get_float("cloud_opacity") * 100.0))


func _sync_editor(key: String) -> void:
	if not _color_rows.has(key):
		return
	var row: Dictionary = _color_rows[key]
	var col := ThemePalette.get_color(key)
	var hsl := rgb_to_hsl(col)
	var sl: Dictionary = row["sliders"]
	_syncing = true
	# 灰阶颜色没有色相：保留滑条上已有的色相，方便继续调。
	if hsl.y > 0.001:
		(sl["h"] as HSlider).value = round(hsl.x)
	(sl["s"] as HSlider).value = round(hsl.y * 100.0)
	(sl["l"] as HSlider).value = round(hsl.z * 100.0)
	(row["values"]["h"] as Label).text = "%d°" % int(round((sl["h"] as HSlider).value))
	(row["values"]["s"] as Label).text = "%d%%" % int(round((sl["s"] as HSlider).value))
	(row["values"]["l"] as Label).text = "%d%%" % int(round((sl["l"] as HSlider).value))
	var edit: LineEdit = row["edit"]
	if not edit.has_focus() or ThemePalette.parse_hex(edit.text) != null:
		if edit.text.strip_edges().trim_prefix("#").to_upper() != ThemePalette.get_hex(key).trim_prefix("#"):
			edit.text = ThemePalette.get_hex(key)
	_syncing = false


func copy_palette() -> String:
	var text := ThemePalette.export_palette_text()
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)
	if _copy_button != null:
		_copy_button.text = "已复制"
		if _copy_timer != null:
			_copy_timer.start()
	_show_paste_status("已复制配色到剪贴板", false)
	return text


func _show_paste_status(msg: String, is_error: bool) -> void:
	_last_paste_status = msg
	if _paste_status == null:
		return
	_paste_status.set_meta("is_error", is_error)
	_paste_status.text = msg
	_paste_status.visible = msg != ""
	_paste_status.add_theme_color_override("font_color", _accent() if is_error else _ink())


func paste_status_text() -> String:
	return _paste_status.text if _paste_status != null else _last_paste_status


## 复制单个色槽的颜色到游戏内暂存，并尽量写入系统剪贴板。
func copy_slot_color(key: String) -> String:
	if not ThemePalette.is_color_key(key):
		return ""
	var hex := ThemePalette.get_hex(key)
	_copied_slot_hex = hex
	_last_clipboard_written = hex
	_stale_clipboard = ""
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		var previous := DisplayServer.clipboard_get().strip_edges()
		DisplayServer.clipboard_set(hex)
		# 部分手机浏览器不允许写入剪贴板：记住旧内容，避免粘贴到旧颜色。
		if previous != hex:
			_stale_clipboard = previous
	_copied_slot_key = key
	_pasted_slot_key = ""
	if _slot_feedback_timer != null:
		_slot_feedback_timer.stop()
	_show_paste_status("已复制 %s" % hex, false)
	_style_slot_clipboard_buttons()
	return hex


## 只把一个颜色粘贴到指定色槽，不影响其它色槽。
func paste_slot_color(key: String) -> bool:
	if not ThemePalette.is_color_key(key):
		return false
	var clip := ""
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		clip = DisplayServer.clipboard_get().strip_edges()
	var clip_color: Variant = ThemePalette.parse_hex(clip)
	if clip != "" and clip == _last_clipboard_written:
		# 系统剪贴板已同步，之后出现的旧内容视为外部新复制的颜色。
		_stale_clipboard = ""
	elif clip_color != null and clip != _stale_clipboard:
		_stale_clipboard = ""

	var resolved := ""
	if clip_color != null and clip != _last_clipboard_written and not (_copied_slot_hex != "" and clip == _stale_clipboard):
		resolved = ThemePalette.to_hex(clip_color as Color)
	elif _copied_slot_hex != "":
		resolved = _copied_slot_hex
	elif clip_color != null:
		resolved = ThemePalette.to_hex(clip_color as Color)

	var col: Variant = ThemePalette.parse_hex(resolved)
	if col == null:
		_pasted_slot_key = ""
		_show_paste_status("请先复制一个颜色", true)
		_style_slot_clipboard_buttons()
		return false

	ThemePalette.set_color(key, col as Color)
	_refresh_palette_controls()
	if _color_rows.has(key):
		_sync_editor(key)
		(_color_rows[key]["edit"] as LineEdit).text = ThemePalette.get_hex(key)
	_pasted_slot_key = key
	if _slot_feedback_timer != null:
		_slot_feedback_timer.start()
	_show_paste_status("已粘贴 %s" % resolved, false)
	_style_slot_clipboard_buttons()
	return true


func _style_slot_clipboard_buttons() -> void:
	var ink := _ink()
	for key in _color_rows:
		var row: Dictionary = _color_rows[key]
		for field in ["copy", "paste"]:
			var b := row[field] as Button
			var filled: bool = (field == "copy" and str(key) == _copied_slot_key) or (field == "paste" and str(key) == _pasted_slot_key)
			_style_ink_button(b, filled)
			for st in ["normal", "hover", "pressed", "focus"]:
				var style := (b.get_theme_stylebox(st) as StyleBoxFlat).duplicate() as StyleBoxFlat
				style.content_margin_left = 6
				style.content_margin_right = 6
				style.content_margin_top = 2
				style.content_margin_bottom = 2
				style.border_color = ink
				b.add_theme_stylebox_override(st, style)


func _refresh_palette_controls() -> void:
	for key in _color_rows:
		var row: Dictionary = _color_rows[key]
		(row["hex"] as Label).text = ThemePalette.get_hex(key)
		(row["swatch"] as Control).queue_redraw()
	if _expanded_key != "":
		_sync_editor(_expanded_key)
	if _cloud_slider != null:
		_syncing = true
		_cloud_slider.value = ThemePalette.get_float("cloud_opacity")
		_syncing = false
	_refresh_cloud_label()
	if _preview != null:
		_preview.queue_redraw()
	_refresh_presets()


func _refresh_presets() -> void:
	var cur := ThemePalette.current_preset_id()
	for pid in _preset_buttons:
		_style_ink_button(_preset_buttons[pid], str(pid) == cur)


func _on_palette_changed() -> void:
	V.sync_palette()
	if _button != null:
		_style_ink_button(_button)
		V.set_shadow_color(_button, ThemePalette.get_color("shadow"))
	if _panel_built:
		_apply_panel_style()
		_refresh_palette_controls()


func _apply_panel_style() -> void:
	if _panel == null:
		return
	var ink := _ink()
	_panel.add_theme_stylebox_override("panel", _flat(_paper(), ink, 2, Vector2(22, 18)))
	V.set_shadow_color(_panel, ThemePalette.get_color("shadow"))
	if _dim != null:
		_dim.color = Color(ink, 0.45)
	if _title != null:
		_title.add_theme_color_override("font_color", ink)
	if _button != null:
		_style_ink_button(_button)
		V.set_shadow_color(_button, ThemePalette.get_color("shadow"))
	if _close != null:
		_style_accent_button(_close)
	_style_quality_buttons()
	var frame := _palette_page.get_node_or_null("PalettePreviewFrame") as PanelContainer if _palette_page != null else null
	if frame != null:
		frame.add_theme_stylebox_override("panel", _flat(_paper(), ink, 2, Vector2(4, 4)))
	for key in _color_rows:
		var row: Dictionary = _color_rows[key]
		_style_ink_button(row["head"])
		(row["name"] as Label).add_theme_color_override("font_color", ink)
		(row["hex"] as Label).add_theme_color_override("font_color", _muted())
		(row["swatch"] as Control).queue_redraw()
		var edit: LineEdit = row["edit"]
		edit.add_theme_color_override("font_color", ink)
		edit.add_theme_color_override("caret_color", ink)
		edit.add_theme_stylebox_override("normal", _flat(_surface(), ink, 2, Vector2(8, 4)))
		edit.add_theme_stylebox_override("focus", _flat(_surface(), _accent(), 2, Vector2(8, 4)))
		for comp in row["sliders"]:
			_style_slider(row["sliders"][comp])
		for comp in row["values"]:
			(row["values"][comp] as Label).add_theme_color_override("font_color", _muted())
	_style_slot_clipboard_buttons()
	if _rows_box != null:
		for c in _rows_box.get_children():
			if c is Label and str(c.name).begins_with("Group_"):
				(c as Label).add_theme_color_override("font_color", _muted())
	if _cloud_slider != null:
		_style_slider(_cloud_slider)
	if _cloud_value_label != null:
		_cloud_value_label.add_theme_color_override("font_color", _muted())
	if _reset_button != null:
		_style_ink_button(_reset_button)
	if _copy_button != null:
		_style_ink_button(_copy_button)
	if _return_menu_btn != null:
		_style_ink_button(_return_menu_btn)
	if _paste_status != null and _paste_status.visible:
		_paste_status.add_theme_color_override("font_color", _accent() if bool(_paste_status.get_meta("is_error", false)) else ink)
	_refresh_presets()


func _style_slider(sl: HSlider) -> void:
	var track := _flat(ThemePalette.get_color("empty_line"), ThemePalette.get_color("empty_line"), 0, Vector2.ZERO)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := _flat(_ink(), _ink(), 0, Vector2.ZERO)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)


func is_open() -> bool:
	return _root != null and _root.visible


func open_panel() -> void:
	if is_open():
		return
	_ensure_panel_built()
	_root.visible = true
	_refresh_palette_controls()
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


func set_floating_button_visible(shown: bool) -> void:
	if _button != null:
		_button.visible = shown


func set_return_to_main_menu_visible(shown: bool) -> void:
	_return_menu_visible = shown
	if _return_menu_btn != null:
		_return_menu_btn.visible = shown


func return_to_main_menu_button() -> Button:
	_ensure_panel_built()
	return _return_menu_btn


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	if event.is_action_pressed("ui_cancel"):
		close_panel()
		get_viewport().set_input_as_handled()
		return
	_handle_palette_drag(event)


# ---------------------------------------------------------------- 色板列表拖动滚动
func palette_scroll() -> ScrollContainer:
	_ensure_panel_built()
	return _scroll


func _palette_scroll_active() -> bool:
	return _scroll != null and _scroll.is_visible_in_tree() and _palette_page != null and _palette_page.is_visible_in_tree()


func _find_drag_targets(pos: Vector2) -> void:
	_drag_slider = null
	_drag_line_edit = null
	if _rows_box == null:
		return
	for node in _rows_box.find_children("*", "Control", true, false):
		var c := node as Control
		if c == null or not c.is_visible_in_tree():
			continue
		if not c.get_global_rect().has_point(pos):
			continue
		if c is HSlider and _drag_slider == null:
			_drag_slider = c as HSlider
			# _input 先于 GUI 处理：此时滑条还没被这次按下改值。
			_drag_slider_value = _drag_slider.value
		elif c is LineEdit and _drag_line_edit == null:
			_drag_line_edit = c as LineEdit


func _begin_drag(pos: Vector2, touch: bool, index: int) -> void:
	_drag_active = true
	_drag_is_touch = touch
	_drag_touch_index = index
	_drag_scrolling = false
	_drag_start = pos
	_drag_last = pos
	_drag_accum = 0.0
	_find_drag_targets(pos)


func _cancel_child_interaction() -> void:
	## 竖向拖动开始：撤销这次按下对子控件的误触。
	if _rows_box != null:
		for node in _rows_box.find_children("*", "BaseButton", true, false):
			var b := node as BaseButton
			if b != null and b.button_pressed:
				# 临时禁用会清掉按下状态，松开时不会再触发 pressed。
				var was_toggle := b.toggle_mode
				b.disabled = true
				b.disabled = false
				b.toggle_mode = was_toggle
	if _drag_slider != null and is_instance_valid(_drag_slider):
		if not is_equal_approx(_drag_slider.value, _drag_slider_value):
			_drag_slider.value = _drag_slider_value
	if _drag_line_edit != null and is_instance_valid(_drag_line_edit) and _drag_line_edit.has_focus():
		_drag_line_edit.release_focus()
	var vp := get_viewport()
	if vp != null and vp.gui_get_focus_owner() != null:
		var f := vp.gui_get_focus_owner()
		if _rows_box != null and _rows_box.is_ancestor_of(f):
			f.release_focus()


func _drag_move(pos: Vector2) -> bool:
	## 返回 true 表示这次移动属于竖向滚动，应当吞掉事件。
	var total := pos - _drag_start
	if not _drag_scrolling:
		var adx := absf(total.x)
		var ady := absf(total.y)
		if ady > DRAG_THRESHOLD and ady > adx * DRAG_VERTICAL_RATIO:
			_drag_scrolling = true
			_cancel_child_interaction()
			_scroll_by(-(pos.y - _drag_start.y))
			_drag_last = pos
			return true
		_drag_last = pos
		return false
	_scroll_by(-(pos.y - _drag_last.y))
	_drag_last = pos
	# 拖动过程中滑条若仍跟着指针改值，持续还原。
	if _drag_slider != null and is_instance_valid(_drag_slider) and not is_equal_approx(_drag_slider.value, _drag_slider_value):
		_drag_slider.value = _drag_slider_value
	return true


func _scroll_by(delta_px: float) -> void:
	if _scroll == null:
		return
	_drag_accum += delta_px
	var whole := int(round(_drag_accum))
	if whole != 0:
		_scroll.scroll_vertical += whole
		_drag_accum -= float(whole)


func _end_drag() -> bool:
	var was_scrolling := _drag_scrolling
	if was_scrolling and _drag_slider != null and is_instance_valid(_drag_slider):
		if not is_equal_approx(_drag_slider.value, _drag_slider_value):
			_drag_slider.value = _drag_slider_value
	_drag_active = false
	_drag_scrolling = false
	_drag_touch_index = -1
	_drag_slider = null
	_drag_line_edit = null
	return was_scrolling


func _handle_palette_drag(event: InputEvent) -> void:
	if not _palette_scroll_active():
		_drag_active = false
		return
	var rect := _scroll.get_global_rect()
	var emulate_touch := bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var emulated := mb.device == InputEvent.DEVICE_ID_EMULATION
		if mb.pressed:
			if rect.has_point(mb.position):
				_begin_drag(mb.position, emulated, -1)
			else:
				_drag_active = false
			return
		if _drag_active and (not _drag_is_touch or emulated):
			if _end_drag():
				get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _drag_active:
			return
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_end_drag()
			return
		if _drag_move(mm.position):
			get_viewport().set_input_as_handled()
		return

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if emulate_touch:
				return
			if rect.has_point(st.position):
				_begin_drag(st.position, true, st.index)
			return
		if emulate_touch:
			# 松开由模拟鼠标处理；这里只吞掉滚动后的触摸松开，避免误触。
			return
		if _drag_active and _drag_is_touch and st.index == _drag_touch_index:
			if _end_drag():
				get_viewport().set_input_as_handled()
		return

	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if emulate_touch:
			# 模拟鼠标的移动负责滚动；若已进入滚动，吞掉触摸拖动，避免 ScrollContainer 再滚一次。
			if _drag_active and _drag_scrolling:
				get_viewport().set_input_as_handled()
			return
		if not _drag_active or not _drag_is_touch or sd.index != _drag_touch_index:
			return
		if _drag_move(sd.position):
			get_viewport().set_input_as_handled()
		return

func _on_check_update_pressed() -> void:
	var tree := get_tree()
	var patcher: HotPatcher = null
	if tree != null and tree.root != null:
		patcher = tree.root.find_child("HotPatcher", true, false) as HotPatcher
	if patcher == null:
		if _paste_status != null:
			_paste_status.text = "当前环境未启用热更服务"
			_paste_status.visible = true
		return
	if not patcher.status_changed.is_connected(_on_hot_patch_status):
		patcher.status_changed.connect(_on_hot_patch_status)
	if _paste_status != null:
		_paste_status.text = "正在检查更新…"
		_paste_status.visible = true
	patcher.check_for_update(true)


func _on_hot_patch_status(msg: String) -> void:
	if _paste_status != null:
		_paste_status.text = msg
		_paste_status.visible = true


func _on_clear_patch_pressed() -> void:
	var had := HotPatcher.has_local_patch()
	HotPatcher.clear_patch_cache()
	if _paste_status != null:
		_paste_status.text = "已清除热更缓存，正在回退内置版…" if had else "当前已是内置版，无需清除"
		_paste_status.visible = true
	if had and is_inside_tree():
		get_tree().paused = false
		get_tree().reload_current_scene()
