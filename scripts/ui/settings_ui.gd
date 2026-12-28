extends CanvasLayer
class_name SettingsUI

## 「设置」按钮 + 设置面板：v5 纸墨风双标签页（常规｜配色）。
## 「常规」保留「云效果」开关，并提供「高级子弹」开关（默认关 = 低开销液体弹）。
## 「配色」暴露 ThemePalette 的 16 个颜色槽 + 淡云透明度，
## 支持实时预览、HSL 滑条 + #HEX 直填、预设切换、恢复默认、一键复制色板与本地持久化。
## 面板打开时暂停游戏；自身 PROCESS_MODE_ALWAYS，暂停时仍可点击。
## 关闭后发出 closed，由 CombatRun 按当前状态重新判断暂停，本来就暂停的不会被恢复。

signal cloud_effect_toggled(enabled: bool)
signal advanced_liquid_fx_toggled(enabled: bool)
signal opened
signal closed

const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")

const TAB_GENERAL := "general"
const TAB_PALETTE := "palette"
const PANEL_HALF_W := 336.0
const PANEL_HALF_H := 560.0

var _button: Button
var _root: Control
var _dim: ColorRect
var _panel: PanelContainer
var _title: Label
var _toggle: Button
var _close: Button
var _cloud_enabled: bool = false
var _liquid_toggle: Button
var _advanced_liquid: bool = false

var _tab_buttons: Dictionary = {}
var _general_page: Control
var _palette_page: Control
var _active_tab: String = TAB_GENERAL

var _preview: Control
var _rows_box: VBoxContainer
var _color_rows: Dictionary = {}
var _expanded_key: String = ""
var _cloud_slider: HSlider
var _cloud_value_label: Label
var _preset_buttons: Dictionary = {}
var _reset_button: Button
var _copy_button: Button
var _copy_timer: Timer
var _syncing: bool = false
var _palette_cb: Callable = Callable()


func _ready() -> void:
	name = "SettingsUI"
	layer = 30  # 高于无限火力 HUD（layer 25），设置弹窗盖在 HUD 之上
	process_mode = Node.PROCESS_MODE_ALWAYS
	V.sync_palette()
	_build_button()
	_build_panel()
	_palette_cb = _on_palette_changed
	ThemePalette.connect_changed(_palette_cb)


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)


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


# ---------------------------------------------------------------- 面板
func _build_panel() -> void:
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
	V.attach_dither_shadow(_panel, ThemePalette.get_color("shadow"), 7.0)

	var vbox := VBoxContainer.new()
	vbox.name = "Content"
	vbox.add_theme_constant_override("separation", 14)
	_panel.add_child(vbox)

	_title = _make_label("设置", 36, _ink(), true)
	_title.name = "Title"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title)

	var tabs := HBoxContainer.new()
	tabs.name = "SettingsTabs"
	tabs.add_theme_constant_override("separation", 10)
	vbox.add_child(tabs)
	for tab in [[TAB_GENERAL, "常规"], [TAB_PALETTE, "配色"]]:
		var tb := _make_button(str(tab[1]), 26)
		tb.name = "TabGeneral" if str(tab[0]) == TAB_GENERAL else "TabPalette"
		tb.custom_minimum_size = Vector2(0, 58)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id := str(tab[0])
		tb.pressed.connect(func() -> void: set_tab(id))
		tabs.add_child(tb)
		_tab_buttons[id] = tb

	_build_general_page(vbox)
	_build_palette_page(vbox)

	_close = _make_button("关闭", 30)
	_close.name = "CloseSettingsButton"
	_close.custom_minimum_size = Vector2(0, 72)
	_close.pressed.connect(close_panel)
	vbox.add_child(_close)

	_refresh_toggle()
	_refresh_liquid_toggle()
	_apply_panel_style()
	set_tab(TAB_GENERAL)


func _build_general_page(vbox: VBoxContainer) -> void:
	_general_page = VBoxContainer.new()
	_general_page.name = "GeneralTab"
	(_general_page as VBoxContainer).add_theme_constant_override("separation", 22)
	_general_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_general_page)

	var row := HBoxContainer.new()
	row.name = "CloudRow"
	row.add_theme_constant_override("separation", 16)
	_general_page.add_child(row)
	var label := _make_label("云效果", 30, _ink())
	label.name = "CloudLabel"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_toggle = _make_button("", 30)
	_toggle.name = "CloudEffectToggle"
	_toggle.custom_minimum_size = Vector2(150, 72)
	row.add_child(_toggle)
	_toggle.pressed.connect(_on_toggle_pressed)

	var lrow := HBoxContainer.new()
	lrow.name = "AdvancedLiquidRow"
	lrow.add_theme_constant_override("separation", 16)
	_general_page.add_child(lrow)
	var ltext := VBoxContainer.new()
	ltext.name = "AdvancedLiquidText"
	ltext.add_theme_constant_override("separation", 2)
	ltext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ltext.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lrow.add_child(ltext)
	var llabel := _make_label("高级子弹", 30, _ink())
	llabel.name = "AdvancedLiquidLabel"
	ltext.add_child(llabel)
	var lsub := _make_label("开启高质量流体渲染（关闭省电）", 19, _muted())
	lsub.name = "AdvancedLiquidSubtitle"
	ltext.add_child(lsub)
	_liquid_toggle = _make_button("", 30)
	_liquid_toggle.name = "AdvancedLiquidToggle"
	_liquid_toggle.custom_minimum_size = Vector2(150, 72)
	_liquid_toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lrow.add_child(_liquid_toggle)
	_liquid_toggle.pressed.connect(_on_liquid_toggle_pressed)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_general_page.add_child(spacer)


func _build_palette_page(vbox: VBoxContainer) -> void:
	_palette_page = VBoxContainer.new()
	_palette_page.name = "PaletteTab"
	(_palette_page as VBoxContainer).add_theme_constant_override("separation", 10)
	_palette_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_page.visible = false
	vbox.add_child(_palette_page)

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

	var scroll := ScrollContainer.new()
	scroll.name = "PaletteScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_palette_page.add_child(scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "PaletteRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_rows_box)

	for group in ThemePalette.GROUPS:
		var header := _make_label("〔%s〕" % str(group[0]), 22, _muted(), true)
		header.name = "Group_%s" % str(group[0])
		_rows_box.add_child(header)
		for key in group[1]:
			_rows_box.add_child(_make_color_row(str(key)))
		if bool(group[2]):
			_rows_box.add_child(_make_cloud_row())

	_build_action_bar()


func _make_color_row(key: String) -> Control:
	var wrap := VBoxContainer.new()
	wrap.name = "Row_%s" % key
	wrap.add_theme_constant_override("separation", 4)

	var head := Button.new()
	head.name = "RowButton_%s" % key
	head.focus_mode = Control.FOCUS_NONE
	head.custom_minimum_size = Vector2(0, 52)
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.pressed.connect(func() -> void: toggle_editor(key))
	wrap.add_child(head)

	var line := HBoxContainer.new()
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12
	line.offset_right = -12
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 12)
	head.add_child(line)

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
	line.add_child(nm)

	var hex := _make_label(ThemePalette.get_hex(key), 21, _muted(), true)
	hex.name = "Hex_%s" % key
	line.add_child(hex)

	# 行内调色器：H / S / L 三条滑条 + #HEX 输入框
	var editor := VBoxContainer.new()
	editor.name = "Editor_%s" % key
	editor.visible = false
	editor.add_theme_constant_override("separation", 4)
	wrap.add_child(editor)

	var sliders: Dictionary = {}
	var value_labels: Dictionary = {}
	for ch in [["h", "H"], ["s", "S"], ["l", "L"]]:
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 10)
		editor.add_child(srow)
		var tag := _make_label(str(ch[1]), 20, _ink(), true)
		tag.custom_minimum_size = Vector2(26, 0)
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
		srow.add_child(sl)
		var vl := _make_label("", 18, _muted())
		vl.custom_minimum_size = Vector2(52, 0)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		srow.add_child(vl)
		var comp := str(ch[0])
		sl.value_changed.connect(func(v: float) -> void: _on_hsl_changed(key, comp, v))
		sliders[comp] = sl
		value_labels[comp] = vl

	var hex_row := HBoxContainer.new()
	hex_row.add_theme_constant_override("separation", 10)
	editor.add_child(hex_row)
	var hex_tag := _make_label("#HEX", 20, _ink(), true)
	hex_row.add_child(hex_tag)
	var edit := LineEdit.new()
	edit.name = "HexEdit_%s" % key
	edit.max_length = 7
	edit.custom_minimum_size = Vector2(160, 44)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiFont.apply_to_control(edit, 22)
	edit.text = ThemePalette.get_hex(key)
	hex_row.add_child(edit)
	edit.text_changed.connect(func(t: String) -> void: _on_hex_typed(key, t))
	edit.text_submitted.connect(func(t: String) -> void:
		_on_hex_typed(key, t)
		edit.text = ThemePalette.get_hex(key))

	_color_rows[key] = {
		"wrap": wrap, "head": head, "swatch": swatch, "name": nm, "hex": hex,
		"editor": editor, "sliders": sliders, "values": value_labels, "edit": edit,
	}
	return wrap


func _make_cloud_row() -> Control:
	var wrap := VBoxContainer.new()
	wrap.name = "Row_cloud_opacity"
	wrap.add_theme_constant_override("separation", 4)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	wrap.add_child(line)
	var nm := _make_label("淡云叠加透明度", 22, _ink(), true)
	nm.custom_minimum_size = Vector2(190, 48)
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
	_cloud_slider.value = ThemePalette.get_float("cloud_opacity")
	line.add_child(_cloud_slider)
	_cloud_value_label = _make_label("", 21, _muted(), true)
	_cloud_value_label.name = "CloudOpacityValue"
	_cloud_value_label.custom_minimum_size = Vector2(64, 0)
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
	var short_names := {"default": "默认纸墨", "mono": "复古纯黑白", "terminal": "深夜终端"}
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
func set_tab(tab: String) -> void:
	if tab != TAB_GENERAL and tab != TAB_PALETTE:
		return
	_active_tab = tab
	if _general_page != null:
		_general_page.visible = tab == TAB_GENERAL
	if _palette_page != null:
		_palette_page.visible = tab == TAB_PALETTE
	_refresh_tabs()
	if tab == TAB_PALETTE:
		_refresh_palette_controls()


func active_tab() -> String:
	return _active_tab


func tab_button(tab: String) -> Button:
	return _tab_buttons.get(tab, null) as Button


func toggle_editor(key: String) -> void:
	_expanded_key = "" if _expanded_key == key else key
	for k in _color_rows:
		var ed: Control = _color_rows[k]["editor"]
		ed.visible = str(k) == _expanded_key
	if _expanded_key != "":
		_sync_editor(_expanded_key)


func expanded_key() -> String:
	return _expanded_key


func color_row(key: String) -> Dictionary:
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
	DisplayServer.clipboard_set(text)
	if _copy_button != null:
		_copy_button.text = "已复制"
		if _copy_timer != null:
			_copy_timer.start()
	return text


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


func _refresh_tabs() -> void:
	for id in _tab_buttons:
		_style_ink_button(_tab_buttons[id], str(id) == _active_tab)


func _on_palette_changed() -> void:
	V.sync_palette()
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
	_refresh_tabs()
	_refresh_toggle()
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
	if _rows_box != null:
		for c in _rows_box.get_children():
			if c is Label and str(c.name).begins_with("Group_"):
				(c as Label).add_theme_color_override("font_color", _muted())
	if _cloud_slider != null:
		_style_slider(_cloud_slider)
	if _cloud_value_label != null:
		_cloud_value_label.add_theme_color_override("font_color", _muted())
	if _general_page != null:
		var cl := _general_page.find_child("CloudLabel", true, false) as Label
		if cl != null:
			cl.add_theme_color_override("font_color", ink)
		var ll := _general_page.find_child("AdvancedLiquidLabel", true, false) as Label
		if ll != null:
			ll.add_theme_color_override("font_color", ink)
		var ls := _general_page.find_child("AdvancedLiquidSubtitle", true, false) as Label
		if ls != null:
			ls.add_theme_color_override("font_color", _muted())
	_refresh_liquid_toggle()
	if _reset_button != null:
		_style_ink_button(_reset_button)
	if _copy_button != null:
		_style_ink_button(_copy_button)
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


func _refresh_toggle() -> void:
	_style_toggle(_toggle, _cloud_enabled)


func _refresh_liquid_toggle() -> void:
	_style_toggle(_liquid_toggle, _advanced_liquid)


func _style_toggle(btn: Button, on: bool) -> void:
	if btn == null:
		return
	btn.text = "开" if on else "关"
	var ink := _ink()
	var sb := _flat(_accent() if on else _surface(), ink, 2)
	var sb_hover := _flat(sb.bg_color.lerp(ink, 0.12), ink, 2)
	for st in ["normal", "focus"]:
		btn.add_theme_stylebox_override(st, sb)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	var fg := _surface() if on else ink
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(k, fg)


func set_advanced_liquid_fx_enabled(enabled: bool) -> void:
	_advanced_liquid = enabled
	_refresh_liquid_toggle()


func advanced_liquid_fx_enabled() -> bool:
	return _advanced_liquid


func advanced_liquid_toggle() -> Button:
	return _liquid_toggle


func _on_liquid_toggle_pressed() -> void:
	_advanced_liquid = not _advanced_liquid
	_refresh_liquid_toggle()
	advanced_liquid_fx_toggled.emit(_advanced_liquid)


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


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	if event.is_action_pressed("ui_cancel"):
		close_panel()
		get_viewport().set_input_as_handled()
