extends CanvasLayer
class_name MainMenuUI

## Meowjito 主菜单（方案 C · 极简无框贴纸风）：
## 挂载在 layer 36，直接叠加在继续平滑滚动的 BootLoadingOverlay（layer 35）之上，零缝衔接。
## 竖屏 720×1280 严格对齐 hero_c.png，横屏自动分左右两栏适配安全区。
## 全部动效（阶梯弹性入场、猫酒保呼吸轻晃、星芒微闪、按钮按压回弹）由 _process 驱动，
## 零 Tween 泄漏，隐藏时自动停掉 _process（局内 0 CPU 开销）。

signal start_infinite_requested
signal start_sandbox_requested
signal open_settings_requested

const CAT_STICKER_PATH := "res://assets/ui/main_menu/cat_hero_sticker.png"
const TITLE_STICKER_PATH := "res://assets/ui/main_menu/title_meowjito_sticker.png"
const SHAKER_ICON_PATH := "res://assets/characters/parts/shaker.png"
const DICE_ICON_PATH := "res://assets/icons/items/ink/meta_chaos_dice.png"

const COLOR_WHITE := Color(1.0, 1.0, 1.0, 1.0)
const COLOR_BLACK := Color(0.0, 0.0, 0.0, 1.0)
const COLOR_RED := Color(1.0, 0.102, 0.220, 1.0)     # #FF1A38
const COLOR_MINT := Color(0.5647, 0.9765, 0.8941, 1.0) # #90F9E4
const COLOR_MUTED := Color(0.5333, 0.5333, 0.5333, 1.0) # #888888

const DESIGN_W := 720.0
const DESIGN_H := 1280.0
const MAX_ANIM_DELTA := 0.05

# 阶梯弹性入场时间表（秒）：猫 -> 标题 -> 胶囊副标 -> 无限模式 -> 沙盒模式 -> 设置
const ENTRANCE_DELAYS: Array[float] = [0.0, 0.06, 0.11, 0.15, 0.20, 0.25]
const ENTRANCE_DURATIONS: Array[float] = [0.34, 0.32, 0.28, 0.28, 0.28, 0.26]

var _root: Control
var _stage: Control
var _sparkle_canvas: Control
var _cat_holder: Control
var _cat_rect: TextureRect
var _title_holder: Control
var _title_rect: TextureRect
var _pill_holder: Control
var _pill_bg: Control
var _pill_name_label: Label
var _pill_ver_label: Label

var _infinite_btn: Button
var _sandbox_btn: Button
var _settings_btn: Button
var _btn_holders: Array[Control] = []
var _btn_visuals: Array[Control] = []
var _btn_press_t: Array[float] = [0.0, 0.0, 0.0]
var _btn_pressed_down: Array[bool] = [false, false, false]
var _btn_rebound_vel: Array[float] = [0.0, 0.0, 0.0]

var _cat_tex: Texture2D
var _title_tex: Texture2D
var _shaker_tex: Texture2D
var _dice_tex: Texture2D

var _menu_visible: bool = true
var _idle_time: float = 0.0
var _entrance_time: float = 0.0
var _entrance_active: bool = false
var _is_landscape: bool = false

# 竖屏 720x1280 坐标系下的 4 颗星芒（完全对齐 hero_c.png）
var _sparkles: Array[Dictionary] = [
	{"pos": Vector2(548.0, 278.0), "r": 25.0, "color": COLOR_RED, "edge": 3.0, "phase": 0.0},
	{"pos": Vector2(580.0, 324.0), "r": 12.0, "color": COLOR_MINT, "edge": 2.0, "phase": 1.7},
	{"pos": Vector2(151.0, 235.0), "r": 21.0, "color": COLOR_MINT, "edge": 3.0, "phase": 3.1},
	{"pos": Vector2(122.0, 278.0), "r": 10.0, "color": COLOR_RED, "edge": 2.0, "phase": 4.6},
]
var _sparkle_origin_offset: Vector2 = Vector2.ZERO


func _ready() -> void:
	name = "MainMenuUI"
	layer = 36  # 高于 BootLoadingOverlay (35)，低于主菜单弹出的 SettingsUI (37) 与 HotPatcher (40)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_textures()
	_build_ui()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_layout_responsive):
		vp.size_changed.connect(_layout_responsive)
	_layout_responsive()
	play_entrance()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_layout_responsive):
		vp.size_changed.disconnect(_layout_responsive)


func _load_textures() -> void:
	if ResourceLoader.exists(CAT_STICKER_PATH):
		_cat_tex = ResourceLoader.load(CAT_STICKER_PATH) as Texture2D
	if ResourceLoader.exists(TITLE_STICKER_PATH):
		_title_tex = ResourceLoader.load(TITLE_STICKER_PATH) as Texture2D
	if ResourceLoader.exists(SHAKER_ICON_PATH):
		_shaker_tex = ResourceLoader.load(SHAKER_ICON_PATH) as Texture2D
	if ResourceLoader.exists(DICE_ICON_PATH):
		_dice_tex = ResourceLoader.load(DICE_ICON_PATH) as Texture2D


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MainMenuRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_root)

	_stage = Control.new()
	_stage.name = "MenuStage"
	_stage.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_stage)

	# 1. 星芒装饰层（位于猫酒保两侧）
	_sparkle_canvas = Control.new()
	_sparkle_canvas.name = "HeroSparkles"
	_sparkle_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sparkle_canvas.draw.connect(_on_draw_sparkles)
	_stage.add_child(_sparkle_canvas)

	# 2. 无框贴纸猫酒保
	_cat_holder = Control.new()
	_cat_holder.name = "CatHeroHolder"
	_cat_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_cat_holder)

	_cat_rect = TextureRect.new()
	_cat_rect.name = "CatHeroSticker"
	_cat_rect.texture = _cat_tex
	_cat_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cat_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cat_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_cat_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cat_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cat_holder.add_child(_cat_rect)

	# 3. MEOWJITO 红青立体白边贴纸标题
	_title_holder = Control.new()
	_title_holder.name = "TitleHolder"
	_title_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_title_holder)

	_title_rect = TextureRect.new()
	_title_rect.name = "TitleSticker"
	_title_rect.texture = _title_tex
	_title_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_title_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_holder.add_child(_title_rect)

	# 4. 胶囊副标：喵吉托 | vX.Y.Z（动态读取 GameVersion.STRING）
	_pill_holder = Control.new()
	_pill_holder.name = "VersionPillHolder"
	_pill_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_pill_holder)

	_pill_bg = Control.new()
	_pill_bg.name = "VersionPillBg"
	_pill_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pill_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill_bg.draw.connect(_on_draw_pill)
	_pill_holder.add_child(_pill_bg)

	_pill_name_label = Label.new()
	_pill_name_label.name = "PillTitleLabel"
	_pill_name_label.text = "喵吉托"
	_pill_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pill_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill_name_label.add_theme_color_override("font_color", COLOR_BLACK)
	UiFont.apply_to_control(_pill_name_label, 25)
	_pill_holder.add_child(_pill_name_label)

	_pill_ver_label = Label.new()
	_pill_ver_label.name = "PillVersionLabel"
	_pill_ver_label.text = "v" + GameVersion.STRING
	_pill_ver_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pill_ver_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_ver_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill_ver_label.add_theme_color_override("font_color", COLOR_BLACK)
	UiFont.apply_to_control(_pill_ver_label, 20)
	_pill_holder.add_child(_pill_ver_label)

	# 5. 三个主按钮（无限模式 / 沙盒模式 / 设置）
	_btn_holders.clear()
	_btn_visuals.clear()
	_infinite_btn = _create_menu_button(0, "InfiniteModeButton", "无限模式", 40, func() -> void: start_infinite_requested.emit())
	_sandbox_btn = _create_menu_button(1, "SandboxModeButton", "沙盒模式", 38, func() -> void: start_sandbox_requested.emit())
	_settings_btn = _create_menu_button(2, "SettingsMenuButton", "设置", 30, func() -> void: open_settings_requested.emit())


func _create_menu_button(idx: int, node_name: String, label_text: String, font_size: int, on_press: Callable) -> Button:
	var holder := Control.new()
	holder.name = node_name + "Holder"
	holder.mouse_filter = Control.MOUSE_FILTER_PASS
	_stage.add_child(holder)
	_btn_holders.append(holder)

	var visual := Control.new()
	visual.name = node_name + "Visual"
	visual.set_anchors_preset(Control.PRESET_FULL_RECT)
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.draw.connect(func() -> void: _draw_menu_button(idx, visual))
	holder.add_child(visual)
	_btn_visuals.append(visual)

	var lbl := Label.new()
	lbl.name = node_name + "Label"
	lbl.text = label_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_color_override("font_color", COLOR_WHITE if idx == 0 else COLOR_BLACK)
	UiFont.apply_to_control(lbl, font_size)
	visual.add_child(lbl)
	visual.set_meta("label", lbl)

	var btn := Button.new()
	btn.name = node_name
	btn.text = ""
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	var empty_sb := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(st, empty_sb)
	btn.button_down.connect(func() -> void:
		_btn_pressed_down[idx] = true
		_btn_press_t[idx] = 1.0
	)
	btn.button_up.connect(func() -> void:
		_btn_pressed_down[idx] = false
	)
	btn.pressed.connect(func() -> void:
		_btn_press_t[idx] = 0.0
		_btn_rebound_vel[idx] = -0.35
		on_press.call()
	)
	holder.add_child(btn)
	return btn


func _layout_responsive() -> void:
	if _stage == null:
		return
	var safe := ViewportLayout.get_safe_rect(self)
	if safe.size.x <= 1.0 or safe.size.y <= 1.0:
		safe = Rect2(Vector2.ZERO, Vector2(DESIGN_W, DESIGN_H))
	_is_landscape = safe.size.y < safe.size.x * 1.05

	if not _is_landscape:
		# 竖屏：以 720x1280 参考坐标系等比缩放居中，像素级对齐 hero_c.png
		var s := minf(safe.size.x / DESIGN_W, safe.size.y / DESIGN_H)
		var stage_w := DESIGN_W * s
		var stage_h := DESIGN_H * s
		_stage.position = Vector2(
			roundf(safe.position.x + (safe.size.x - stage_w) * 0.5),
			roundf(safe.position.y + (safe.size.y - stage_h) * 0.5)
		)
		_stage.size = Vector2(DESIGN_W, DESIGN_H)
		_stage.scale = Vector2(s, s)
		_sparkle_origin_offset = Vector2.ZERO
		_sparkle_canvas.position = Vector2.ZERO
		_sparkle_canvas.size = Vector2(DESIGN_W, DESIGN_H)

		_set_box(_cat_holder, Vector2(354.0 - 163.0, 66.0), Vector2(326.0, 422.0))
		_set_box(_title_holder, Vector2(360.0 - 305.5, 510.0), Vector2(611.0, 171.0))
		_set_box(_pill_holder, Vector2(360.0 - 143.0, 701.0), Vector2(286.0, 48.0))
		_layout_pill_labels()

		_set_box(_btn_holders[0], Vector2(150.0, 804.0), Vector2(420.0, 108.0))
		_set_box(_btn_holders[1], Vector2(150.0, 936.0), Vector2(420.0, 98.0))
		_set_box(_btn_holders[2], Vector2(150.0, 1058.0), Vector2(420.0, 80.0))
	else:
		# 横屏：左半栏 Hero（猫+标题+胶囊），右半栏三按钮
		const LAND_W := 1280.0
		const LAND_H := 720.0
		var s := minf(safe.size.x / LAND_W, safe.size.y / LAND_H)
		var stage_w := LAND_W * s
		var stage_h := LAND_H * s
		_stage.position = Vector2(
			roundf(safe.position.x + (safe.size.x - stage_w) * 0.5),
			roundf(safe.position.y + (safe.size.y - stage_h) * 0.5)
		)
		_stage.size = Vector2(LAND_W, LAND_H)
		_stage.scale = Vector2(s, s)
		_sparkle_origin_offset = Vector2(0.0, -34.0)
		_sparkle_canvas.position = Vector2.ZERO
		_sparkle_canvas.size = Vector2(LAND_W, LAND_H)

		_set_box(_cat_holder, Vector2(354.0 - 140.0, 44.0), Vector2(280.0, 362.0))
		_set_box(_title_holder, Vector2(360.0 - 270.0, 422.0), Vector2(540.0, 151.0))
		_set_box(_pill_holder, Vector2(360.0 - 143.0, 594.0), Vector2(286.0, 48.0))
		_layout_pill_labels()

		var bx := 760.0
		_set_box(_btn_holders[0], Vector2(bx, 186.0), Vector2(420.0, 108.0))
		_set_box(_btn_holders[1], Vector2(bx, 318.0), Vector2(420.0, 98.0))
		_set_box(_btn_holders[2], Vector2(bx, 440.0), Vector2(420.0, 80.0))

	_layout_button_labels()
	if _sparkle_canvas != null:
		_sparkle_canvas.queue_redraw()
	if _pill_bg != null:
		_pill_bg.queue_redraw()
	for vis in _btn_visuals:
		vis.queue_redraw()


func _set_box(ctrl: Control, pos: Vector2, sz: Vector2) -> void:
	ctrl.position = pos
	ctrl.size = sz
	ctrl.pivot_offset = sz * 0.5


func _layout_pill_labels() -> void:
	var pw := _pill_holder.size.x
	var ph := _pill_holder.size.y
	_pill_name_label.position = Vector2(6.0, 0.0)
	_pill_name_label.size = Vector2(pw * 0.5 - 6.0, ph)
	_pill_ver_label.position = Vector2(pw * 0.5, 0.0)
	_pill_ver_label.size = Vector2(pw * 0.5 - 6.0, ph)


func _layout_button_labels() -> void:
	for i in range(_btn_visuals.size()):
		var vis := _btn_visuals[i]
		var lbl := vis.get_meta("label") as Label
		if lbl == null:
			continue
		var sz := _btn_holders[i].size
		if i < 2:
			lbl.position = Vector2(96.0, 0.0)
			lbl.size = Vector2(sz.x - 144.0, sz.y)
		else:
			lbl.position = Vector2(80.0, 0.0)
			lbl.size = Vector2(sz.x - 120.0, sz.y)


# ---------------------------------------------------------------- 公开控制接口
func show_menu(animate: bool = true) -> void:
	_menu_visible = true
	visible = true
	if _root != null:
		_root.visible = true
	set_process(true)
	if _pill_ver_label != null:
		_pill_ver_label.text = "v" + GameVersion.STRING
	_layout_responsive()
	if animate:
		play_entrance()
	else:
		_entrance_active = false
		_reset_element_transforms()


func hide_menu() -> void:
	_menu_visible = false
	visible = false
	if _root != null:
		_root.visible = false
	_entrance_active = false
	for i in range(_btn_pressed_down.size()):
		_btn_pressed_down[i] = false
		_btn_press_t[i] = 0.0
		_btn_rebound_vel[i] = 0.0
	set_process(false)


func is_menu_visible() -> bool:
	return _menu_visible and visible


func play_entrance() -> void:
	_entrance_active = true
	_entrance_time = 0.0
	_apply_entrance_frame(0.0)


func infinite_button() -> Button:
	return _infinite_btn


func sandbox_button() -> Button:
	return _sandbox_btn


func settings_button() -> Button:
	return _settings_btn


func version_text() -> String:
	return _pill_ver_label.text if _pill_ver_label != null else ""


# ---------------------------------------------------------------- 动效更新（零 Tween 泄漏）
func _process(delta: float) -> void:
	if not _menu_visible:
		return
	var dt := minf(maxf(delta, 0.0), MAX_ANIM_DELTA)
	_idle_time += dt

	if _entrance_active:
		_entrance_time += dt
		_apply_entrance_frame(_entrance_time)
		var total_end := ENTRANCE_DELAYS[5] + ENTRANCE_DURATIONS[5]
		if _entrance_time >= total_end:
			_entrance_active = false
			_reset_element_transforms()

	# 猫酒保轻微呼吸与轻晃（入场完成后叠加在 1.0 基线上）
	if not _entrance_active and _cat_holder != null:
		var breathe := sin(_idle_time * 2.4) * 0.015
		_cat_holder.scale = Vector2(1.0 - breathe * 0.5, 1.0 + breathe)
		_cat_holder.rotation = sin(_idle_time * 1.55) * deg_to_rad(1.5)

	# 按钮按压 & 弹性回弹
	for i in range(_btn_visuals.size()):
		var target := 1.0 if _btn_pressed_down[i] else 0.0
		_btn_press_t[i] = lerpf(_btn_press_t[i], target, minf(1.0, dt * 22.0))
		if not _btn_pressed_down[i] and absf(_btn_rebound_vel[i]) > 0.001:
			_btn_rebound_vel[i] = lerpf(_btn_rebound_vel[i], 0.0, minf(1.0, dt * 14.0))
		var vis := _btn_visuals[i]
		if not _entrance_active:
			var sc := 1.0 - _btn_press_t[i] * 0.035 - _btn_rebound_vel[i] * 0.08
			vis.pivot_offset = _btn_holders[i].size * 0.5
			vis.scale = Vector2(sc, sc)
			vis.position = Vector2(_btn_press_t[i] * 2.5, _btn_press_t[i] * 2.5)

	if _sparkle_canvas != null:
		_sparkle_canvas.queue_redraw()


func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


func _apply_entrance_frame(t: float) -> void:
	var targets: Array[Control] = [
		_cat_holder,
		_title_holder,
		_pill_holder,
		_btn_holders[0],
		_btn_holders[1],
		_btn_holders[2],
	]
	for i in range(targets.size()):
		var ctrl := targets[i]
		if ctrl == null:
			continue
		var local_t := (t - ENTRANCE_DELAYS[i]) / ENTRANCE_DURATIONS[i]
		if local_t <= 0.0:
			ctrl.modulate.a = 0.0
			ctrl.scale = Vector2(0.72, 0.72)
		elif local_t >= 1.0:
			ctrl.modulate.a = 1.0
			ctrl.scale = Vector2.ONE
		else:
			var e := _ease_out_back(local_t)
			var sc := lerpf(0.72, 1.0, e)
			ctrl.modulate.a = clampf(local_t * 2.6, 0.0, 1.0)
			ctrl.scale = Vector2(sc, sc)


func _reset_element_transforms() -> void:
	var targets: Array[Control] = [
		_cat_holder,
		_title_holder,
		_pill_holder,
		_btn_holders[0],
		_btn_holders[1],
		_btn_holders[2],
	]
	for ctrl in targets:
		if ctrl != null:
			ctrl.modulate.a = 1.0
			ctrl.scale = Vector2.ONE
			ctrl.rotation = 0.0


# ---------------------------------------------------------------- 精确矢量绘制（对齐 hero_c.png）
func _on_draw_sparkles() -> void:
	for sp in _sparkles:
		var center: Vector2 = (sp["pos"] as Vector2) + _sparkle_origin_offset
		var base_r: float = float(sp["r"])
		var pulse := 1.0 + sin(_idle_time * 3.1 + float(sp["phase"])) * 0.12
		var r := base_r * pulse
		var k := r * 0.28
		var pts := PackedVector2Array([
			Vector2(center.x, center.y - r),
			Vector2(center.x + k, center.y - k),
			Vector2(center.x + r * 0.78, center.y),
			Vector2(center.x + k, center.y + k),
			Vector2(center.x, center.y + r),
			Vector2(center.x - k, center.y + k),
			Vector2(center.x - r * 0.78, center.y),
			Vector2(center.x - k, center.y - k),
		])
		_sparkle_canvas.draw_colored_polygon(pts, sp["color"] as Color)
		var closed := PackedVector2Array(pts)
		closed.append(pts[0])
		_sparkle_canvas.draw_polyline(closed, COLOR_BLACK, float(sp["edge"]), true)


func _on_draw_pill() -> void:
	var sz := _pill_bg.size
	var r := sz.y * 0.5
	# 硬黑阴影 (+4, +4)
	_draw_rounded_box(_pill_bg, Rect2(Vector2(4.0, 4.0), sz), r, COLOR_BLACK, COLOR_BLACK, 0.0)
	# 白底 + 3px 黑描边
	_draw_rounded_box(_pill_bg, Rect2(Vector2.ZERO, sz), r, COLOR_WHITE, COLOR_BLACK, 3.0)
	# 右半薄荷青胶囊
	var mint_rect := Rect2(Vector2(sz.x * 0.5, 5.0), Vector2(sz.x * 0.5 - 5.0, sz.y - 10.0))
	_draw_rounded_box(_pill_bg, mint_rect, mint_rect.size.y * 0.5, COLOR_MINT, COLOR_MINT, 0.0)


func _draw_rounded_box(ci: Control, rect: Rect2, radius: float, fill: Color, border: Color, border_w: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(int(roundf(border_w)))
	sb.set_corner_radius_all(int(roundf(radius)))
	sb.anti_aliasing = true
	ci.draw_style_box(sb, rect)


func _draw_menu_button(idx: int, ci: Control) -> void:
	var sz := ci.size
	var full := Rect2(Vector2.ZERO, sz)
	var shadow_rect := Rect2(Vector2(4.0, 4.0), sz)

	if idx == 0:
		# 无限模式：纯黑主按钮 + 樱桃红硬影 + 左侧樱桃红摇酒壶徽章 + 白色像素 '>'
		ci.draw_rect(shadow_rect, COLOR_RED, true)
		ci.draw_rect(full, COLOR_BLACK, true)
		ci.draw_rect(Rect2(3.0, 3.0, 92.0, sz.y - 6.0), COLOR_RED, true)
		ci.draw_rect(Rect2(94.0, 3.0, 3.0, sz.y - 6.0), COLOR_BLACK, true)
		if _shaker_tex != null:
			_draw_texture_fit(ci, _shaker_tex, Vector2(49.0, sz.y * 0.5), Vector2(54.0, 76.0))
		_draw_pixel_chevron(ci, Vector2(sz.x - 39.0, sz.y * 0.5), COLOR_WHITE)
	elif idx == 1:
		# 沙盒模式：纯白黑框按钮 + 硬黑影 + 左侧薄荷青骰子徽章 + 黑色像素 '>'
		ci.draw_rect(shadow_rect, COLOR_BLACK, true)
		ci.draw_rect(full, COLOR_WHITE, true)
		_draw_rect_border(ci, full, COLOR_BLACK, 3.0)
		ci.draw_rect(Rect2(3.0, 3.0, 92.0, sz.y - 6.0), COLOR_MINT, true)
		ci.draw_rect(Rect2(94.0, 3.0, 3.0, sz.y - 6.0), COLOR_BLACK, true)
		if _dice_tex != null:
			_draw_texture_fit(ci, _dice_tex, Vector2(49.0, sz.y * 0.5), Vector2(65.0, 62.0))
		_draw_pixel_chevron(ci, Vector2(sz.x - 39.0, sz.y * 0.5), COLOR_BLACK)
	else:
		# 设置：纯白黑框按钮 + 硬黑影 + 左侧浅灰条 + 浅灰三滑块图标
		ci.draw_rect(shadow_rect, COLOR_BLACK, true)
		ci.draw_rect(full, COLOR_WHITE, true)
		_draw_rect_border(ci, full, COLOR_BLACK, 3.0)
		ci.draw_rect(Rect2(3.0, 3.0, 11.0, sz.y - 6.0), COLOR_MUTED, true)
		var sx := 49.0
		var sy := roundf(sz.y * 0.5)
		var sliders: Array[Vector2] = [Vector2(-13.0, -7.0), Vector2(0.0, 8.0), Vector2(13.0, -3.0)]
		for sl in sliders:
			var dy := sl.x
			var knob := sl.y
			ci.draw_rect(Rect2(sx - 19.0, sy + dy - 1.5, 38.0, 3.0), COLOR_MUTED, true)
			var krect := Rect2(sx + knob - 4.5, sy + dy - 6.0, 9.0, 12.0)
			ci.draw_rect(krect, COLOR_WHITE, true)
			_draw_rect_border(ci, krect, COLOR_MUTED, 2.5)


func _draw_rect_border(ci: Control, rect: Rect2, color: Color, width: float) -> void:
	ci.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, width), color, true)
	ci.draw_rect(Rect2(rect.position.x, rect.end.y - width, rect.size.x, width), color, true)
	ci.draw_rect(Rect2(rect.position.x, rect.position.y, width, rect.size.y), color, true)
	ci.draw_rect(Rect2(rect.end.x - width, rect.position.y, width, rect.size.y), color, true)


func _draw_texture_fit(ci: Control, tex: Texture2D, center: Vector2, max_sz: Vector2) -> void:
	var tsz := tex.get_size()
	if tsz.x <= 0.0 or tsz.y <= 0.0:
		return
	var s := minf(max_sz.x / tsz.x, max_sz.y / tsz.y)
	var dst_sz := tsz * s
	var dst := Rect2(center - dst_sz * 0.5, dst_sz)
	ci.draw_texture_rect(tex, dst, false)


func _draw_pixel_chevron(ci: Control, center: Vector2, color: Color) -> void:
	var ax := roundf(center.x)
	var ay := roundf(center.y)
	for j in range(5):
		var yy := ay - 16.0 + float(j) * 4.0
		var xx := ax + float(j) * 4.0
		ci.draw_rect(Rect2(xx, yy, 6.0, 4.0), color, true)
		ci.draw_rect(Rect2(xx, 2.0 * ay - yy - 4.0, 6.0, 4.0), color, true)
