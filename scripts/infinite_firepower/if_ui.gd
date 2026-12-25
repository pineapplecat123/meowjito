extends CanvasLayer
class_name InfiniteFirepowerUI

## 无限火力专属 UI（对齐 spec_infinite_firepower.md 第 4 节）：
## - 4.1 升级 3 选 1（屏幕中央横排 3 张卡，直白名称/角标/一句话/稀有度边框，悬停或长按看 full_desc，不可跳过，手机竖屏字号 >= 14）
## - 4.2 无限背包格子（可滚动网格、重复卡合并数量角标、稀有度边框、左上角 grid_tag、顶部类型筛选、点击/悬停 tooltip、打开时暂停）
## - 4.3 HUD（顶部经验条 + 当前等级 + 血量，无蓝条；当前杯 10 张卡抽到顺序，高亮本杯实际执行的卡；常驻背包按钮）

signal level_up_picked(card_id: String)
signal backpack_toggled(open: bool)
signal sandbox_requested()

const FILTER_TAGS := ["全部", "载体", "宿主", "触发", "力场", "黑洞", "形态", "伤害", "元素", "黑科技", "指针", "寿命", "终结"]

var catalog: InfiniteFirepowerCatalog
var runtime: InfiniteFirepowerShakerRuntime

var level_up_open: bool = false
var backpack_open: bool = false
var current_choices: Array[String] = []
var active_filter_tag: String = "全部"

var _root: Control
var _xp_bar_fill: ColorRect
var _xp_label: Label
var _hp_label: Label
var _stats_label: Label
var _cup_strip: HBoxContainer
var _cup_chips: Array[Dictionary] = []
var _product_summary_label: Label
var _cup_progress_label: Label
var _last_xp_text: String = ""
var _last_hp_text: String = ""
var _last_stats_text: String = ""
var _last_bag_text: String = ""
var _last_product_text: String = ""
var _last_progress_text: String = ""
var _bag_btn: Button
var _sandbox_btn: Button
var _toast_label: Label
var _toast_timer: float = 0.0

var _level_up_overlay: Control
var _level_up_title_label: Label
var _level_up_cards_box: HBoxContainer
var _level_up_slots: Array[Dictionary] = []
var _level_up_detail_label: Label

var _bag_overlay: Control
var _bag_filter_box: HFlowContainer
var _bag_grid: GridContainer
var _bag_tooltip_panel: PanelContainer
var _bag_tooltip_label: Label


func setup(p_catalog: InfiniteFirepowerCatalog, p_runtime: InfiniteFirepowerShakerRuntime) -> void:
	catalog = p_catalog
	runtime = p_runtime
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_all()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false
	if runtime != null and not level_up_open and not backpack_open:
		_refresh_cup_progress()


func show_toast(msg: String, duration: float = 2.4) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = duration


func refresh_hud(level: int, xp: int, xp_next: int, hp: float, max_hp: float, kills: int, alive_enemies: int, executed_slots: Array = []) -> void:
	if _xp_label != null:
		var xp_txt := "无限火力  Lv.%d   经验 %d / %d" % [level, xp, maxi(1, xp_next)]
		if xp_txt != _last_xp_text:
			_last_xp_text = xp_txt
			_xp_label.text = xp_txt
	if _xp_bar_fill != null:
		var ratio := clampf(float(xp) / float(maxi(1, xp_next)), 0.0, 1.0)
		if not is_equal_approx(_xp_bar_fill.anchor_right, ratio):
			_xp_bar_fill.anchor_right = ratio
	if _hp_label != null:
		var hp_txt := "生命 %d/%d" % [int(ceil(maxf(0.0, hp))), int(ceil(maxf(1.0, max_hp)))]
		if hp_txt != _last_hp_text:
			_last_hp_text = hp_txt
			_hp_label.text = hp_txt
	if _stats_label != null:
		var st_txt := "击杀 %d  ·  敌人 %d" % [kills, alive_enemies]
		if st_txt != _last_stats_text:
			_last_stats_text = st_txt
			_stats_label.text = st_txt
	if _bag_btn != null and runtime != null:
		var bag_txt := "背包 (%d)" % runtime.backpack_count()
		if bag_txt != _last_bag_text:
			_last_bag_text = bag_txt
			_bag_btn.text = bag_txt
	_refresh_cup_strip(executed_slots)


func open_level_up_choices(level: int, choices: Array[String]) -> void:
	current_choices = choices.duplicate()
	level_up_open = true
	if _level_up_overlay != null:
		_level_up_overlay.visible = true
	if _level_up_title_label != null:
		_level_up_title_label.text = "升级！Lv.%d（生命已回满）— 三选一" % level
	if _level_up_detail_label != null:
		_level_up_detail_label.text = "悬停或长按卡牌查看完整效果与冷却修正"
	# R3-3: 复用预分配的 3 张卡牌槽位，零 queue_free / 零重建，消除升级瞬间 ~215ms 卡顿
	for idx in range(_level_up_slots.size()):
		var slot: Dictionary = _level_up_slots[idx]
		var btn: Button = slot["btn"]
		if idx >= current_choices.size():
			btn.visible = false
			slot["cid"] = ""
			continue
		btn.visible = true
		_bind_level_up_slot(slot, current_choices[idx])


func close_level_up_choices() -> void:
	level_up_open = false
	current_choices.clear()
	if _level_up_overlay != null:
		_level_up_overlay.visible = false


func toggle_backpack() -> void:
	if level_up_open:
		return
	set_backpack_open(not backpack_open)


func set_backpack_open(open: bool) -> void:
	backpack_open = open
	if _bag_overlay != null:
		_bag_overlay.visible = open
	if open:
		refresh_backpack_grid()
	backpack_toggled.emit(open)


func refresh_backpack_grid() -> void:
	if _bag_grid == null or catalog == null or runtime == null:
		return
	for child in _bag_grid.get_children():
		child.queue_free()
	var grouped := runtime.backpack_grouped()
	for entry in grouped:
		var cid := str(entry["card_id"])
		var gtag := catalog.item_grid_tag(cid)
		if active_filter_tag != "全部" and gtag != active_filter_tag:
			continue
		_bag_grid.add_child(_make_backpack_cell(cid, int(entry["count"]), entry["charges_left"]))


func _build_all() -> void:
	_root = Control.new()
	_root.name = "InfiniteFirepowerRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_hud()
	_build_level_up_modal()
	_build_backpack_modal()


func _build_hud() -> void:
	# 顶部经验条（全宽）
	var xp_bg := ColorRect.new()
	xp_bg.name = "XpBarBg"
	xp_bg.anchor_left = 0.0
	xp_bg.anchor_right = 1.0
	xp_bg.anchor_top = 0.0
	xp_bg.anchor_bottom = 0.0
	xp_bg.offset_top = 0
	xp_bg.offset_bottom = 34
	xp_bg.color = Color(0.08, 0.1, 0.16, 0.9)
	xp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(xp_bg)

	_xp_bar_fill = ColorRect.new()
	_xp_bar_fill.name = "XpBarFill"
	_xp_bar_fill.anchor_left = 0.0
	_xp_bar_fill.anchor_right = 0.0
	_xp_bar_fill.anchor_top = 0.0
	_xp_bar_fill.anchor_bottom = 1.0
	_xp_bar_fill.color = Color(0.24, 0.85, 0.62, 0.95)
	_xp_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	xp_bg.add_child(_xp_bar_fill)

	_xp_label = Label.new()
	_xp_label.name = "XpLabel"
	_xp_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_xp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(_xp_label, 20)
	xp_bg.add_child(_xp_label)

	# 第二行：血量、击杀与常驻背包按钮
	var info_row := HBoxContainer.new()
	info_row.anchor_left = 0.0
	info_row.anchor_right = 1.0
	info_row.offset_left = 18
	info_row.offset_right = -18
	info_row.offset_top = 42
	info_row.offset_bottom = 92
	info_row.add_theme_constant_override("separation", 16)
	info_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(info_row)

	_hp_label = Label.new()
	_hp_label.name = "HpLabel"
	UiFont.apply_to_control(_hp_label, 24)
	info_row.add_child(_hp_label)

	_stats_label = Label.new()
	_stats_label.name = "StatsLabel"
	_stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiFont.apply_to_control(_stats_label, 22)
	info_row.add_child(_stats_label)

	_bag_btn = Button.new()
	_bag_btn.name = "InfiniteBagButton"
	_bag_btn.text = "背包 (5)"
	_bag_btn.focus_mode = Control.FOCUS_NONE
	_bag_btn.custom_minimum_size = Vector2(168, 48)
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.14, 0.17, 0.25, 0.94)
	bsb.border_color = Color(0.65, 0.85, 1.0, 0.9)
	bsb.set_border_width_all(2)
	bsb.set_corner_radius_all(14)
	_bag_btn.add_theme_stylebox_override("normal", bsb)
	_bag_btn.add_theme_stylebox_override("hover", bsb)
	_bag_btn.add_theme_stylebox_override("pressed", bsb)
	UiFont.apply_to_control(_bag_btn, 22)
	_bag_btn.pressed.connect(toggle_backpack)
	info_row.add_child(_bag_btn)

	_sandbox_btn = Button.new()
	_sandbox_btn.name = "InfiniteSandboxButton"
	_sandbox_btn.text = "沙盘"
	_sandbox_btn.focus_mode = Control.FOCUS_NONE
	_sandbox_btn.custom_minimum_size = Vector2(92, 48)
	var sbsb := StyleBoxFlat.new()
	sbsb.bg_color = Color(0.14, 0.17, 0.25, 0.88)
	sbsb.border_color = Color(0.75, 0.78, 0.92, 0.75)
	sbsb.set_border_width_all(2)
	sbsb.set_corner_radius_all(14)
	_sandbox_btn.add_theme_stylebox_override("normal", sbsb)
	_sandbox_btn.add_theme_stylebox_override("hover", sbsb)
	_sandbox_btn.add_theme_stylebox_override("pressed", sbsb)
	UiFont.apply_to_control(_sandbox_btn, 20)
	_sandbox_btn.pressed.connect(func() -> void: sandbox_requested.emit())
	info_row.add_child(_sandbox_btn)

	# 第三行：整杯酒产物摘要 + 换杯进度 + 当前杯 10 张原料（无逐槽高亮）
	var cup_panel := PanelContainer.new()
	cup_panel.name = "CupStripPanel"
	cup_panel.anchor_left = 0.0
	cup_panel.anchor_right = 1.0
	cup_panel.offset_left = 14
	cup_panel.offset_right = -14
	cup_panel.offset_top = 96
	cup_panel.offset_bottom = 194
	cup_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.06, 0.07, 0.11, 0.78)
	csb.set_corner_radius_all(12)
	csb.content_margin_left = 10
	csb.content_margin_right = 10
	csb.content_margin_top = 6
	csb.content_margin_bottom = 6
	cup_panel.add_theme_stylebox_override("panel", csb)
	_root.add_child(cup_panel)

	var cup_vbox := VBoxContainer.new()
	cup_vbox.add_theme_constant_override("separation", 5)
	cup_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup_panel.add_child(cup_vbox)

	var prod_row := HBoxContainer.new()
	prod_row.add_theme_constant_override("separation", 10)
	prod_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup_vbox.add_child(prod_row)

	_product_summary_label = Label.new()
	_product_summary_label.name = "ProductSummaryLabel"
	_product_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_product_summary_label.clip_text = true
	_product_summary_label.text = "产物：直线弹"
	_product_summary_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_product_summary_label, 18)
	prod_row.add_child(_product_summary_label)

	_cup_progress_label = Label.new()
	_cup_progress_label.name = "CupProgressLabel"
	_cup_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cup_progress_label.text = "剩余 8/8 发 · 6.0s"
	_cup_progress_label.modulate = Color.html("#FFD24A")
	_cup_progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(_cup_progress_label, 18)
	prod_row.add_child(_cup_progress_label)

	_cup_strip = HBoxContainer.new()
	_cup_strip.name = "CupStrip"
	_cup_strip.add_theme_constant_override("separation", 6)
	_cup_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup_vbox.add_child(_cup_strip)
	_cup_chips.clear()
	for _i in range(10):
		var chip := PanelContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.visible = false
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.11, 0.16, 0.82)
		sb.border_color = Color(0.5, 0.55, 0.65, 0.9)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		chip.add_theme_stylebox_override("panel", sb)
		var lbl := Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.clip_text = true
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiFont.apply_to_control(lbl, 14)
		chip.add_child(lbl)
		_cup_strip.add_child(chip)
		_cup_chips.append({"panel": chip, "style": sb, "label": lbl, "last_cid": "", "last_exec": -1})

	# 提示条（如精英掉稀有+卡、大恶魔降临）
	_toast_label = Label.new()
	_toast_label.name = "ToastLabel"
	_toast_label.anchor_left = 0.1
	_toast_label.anchor_right = 0.9
	_toast_label.offset_top = 204
	_toast_label.offset_bottom = 246
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.modulate = Color.html("#FFD24A")
	_toast_label.visible = false
	UiFont.apply_to_control(_toast_label, 24)
	_root.add_child(_toast_label)


func _refresh_cup_progress() -> void:
	if _cup_progress_label == null or runtime == null:
		return
	var prog_txt := "剩余 %d/%d 发 · %.1fs" % [
		runtime.cup_shots_remaining(),
		runtime.cup_shots_max,
		runtime.cup_time_remaining()
	]
	if prog_txt != _last_progress_text:
		_last_progress_text = prog_txt
		_cup_progress_label.text = prog_txt


func _refresh_cup_strip(_executed_slots: Array) -> void:
	if _cup_strip == null or catalog == null or runtime == null:
		return
	var prod: Dictionary = runtime.current_product
	if _product_summary_label != null:
		var sum_txt := str(prod.get("summary", "产物：直线弹"))
		if sum_txt != _last_product_text:
			_last_product_text = sum_txt
			_product_summary_label.text = sum_txt
			var lfx: Dictionary = prod.get("cup_liquid_fx", {})
			var accent: Color = lfx.get("accent_color", Color.html("#8CE6FF"))
			_product_summary_label.modulate = accent
	_refresh_cup_progress()
	var cup := runtime.current_cup
	var cup_n := cup.size()
	for idx in range(_cup_chips.size()):
		var slot: Dictionary = _cup_chips[idx]
		var chip: PanelContainer = slot["panel"]
		if idx >= cup_n:
			if chip.visible:
				chip.visible = false
			continue
		if not chip.visible:
			chip.visible = true
		var s: Dictionary = cup[idx]
		var cid := str(s["card_id"])
		var cid_changed := cid != str(slot["last_cid"])
		if cid_changed:
			slot["last_cid"] = cid
			var lbl: Label = slot["label"]
			lbl.text = "%s\n%s" % [catalog.item_grid_tag(cid), catalog.item_name(cid)]
			var sb: StyleBoxFlat = slot["style"]
			var rar_col := catalog.rarity_color(catalog.item_rarity(cid))
			sb.bg_color = Color(0.11, 0.13, 0.20, 0.90)
			sb.border_color = rar_col
			sb.set_border_width_all(2)


func _build_level_up_modal() -> void:
	_level_up_overlay = Control.new()
	_level_up_overlay.name = "LevelUpOverlay"
	_level_up_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_level_up_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_level_up_overlay.visible = false
	_root.add_child(_level_up_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.04, 0.08, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_level_up_overlay.add_child(dim)

	var outer := VBoxContainer.new()
	outer.anchor_left = 0.04
	outer.anchor_right = 0.96
	outer.anchor_top = 0.18
	outer.anchor_bottom = 0.84
	outer.alignment = BoxContainer.ALIGNMENT_CENTER
	outer.add_theme_constant_override("separation", 20)
	_level_up_overlay.add_child(outer)

	_level_up_title_label = Label.new()
	_level_up_title_label.name = "LevelUpTitle"
	_level_up_title_label.text = "升级！三选一"
	_level_up_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(_level_up_title_label, 34)
	outer.add_child(_level_up_title_label)

	_level_up_cards_box = HBoxContainer.new()
	_level_up_cards_box.name = "LevelUpCards"
	_level_up_cards_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_level_up_cards_box.add_theme_constant_override("separation", 14)
	_level_up_cards_box.custom_minimum_size = Vector2(0, 340)
	outer.add_child(_level_up_cards_box)
	_level_up_slots.clear()
	for _si in range(3):
		var slot := _create_level_up_slot()
		_level_up_slots.append(slot)
		_level_up_cards_box.add_child(slot["btn"])

	var detail_panel := PanelContainer.new()
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.1, 0.12, 0.18, 0.95)
	dsb.border_color = Color(0.5, 0.65, 0.9, 0.6)
	dsb.set_border_width_all(2)
	dsb.set_corner_radius_all(12)
	dsb.content_margin_left = 16
	dsb.content_margin_right = 16
	dsb.content_margin_top = 12
	dsb.content_margin_bottom = 12
	detail_panel.add_theme_stylebox_override("panel", dsb)
	outer.add_child(detail_panel)

	_level_up_detail_label = Label.new()
	_level_up_detail_label.name = "LevelUpDetail"
	_level_up_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_level_up_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(_level_up_detail_label, 18)
	detail_panel.add_child(_level_up_detail_label)


func _create_level_up_slot() -> Dictionary:
	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(180, 320)
	btn.focus_mode = Control.FOCUS_NONE
	btn.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.14, 0.2, 0.97)
	sb.border_color = Color(0.6, 0.7, 0.85, 1.0)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = Color(0.19, 0.22, 0.31, 0.99)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 12
	col.offset_right = -12
	col.offset_top = 12
	col.offset_bottom = -12
	col.add_theme_constant_override("separation", 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top_row)

	var tag_l := Label.new()
	tag_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(tag_l, 16)
	top_row.add_child(tag_l)

	var rar_l := Label.new()
	rar_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rar_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rar_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(rar_l, 16)
	top_row.add_child(rar_l)

	var name_l := Label.new()
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(name_l, 24)
	col.add_child(name_l)

	var short_l := Label.new()
	short_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	short_l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	short_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(short_l, 16)
	col.add_child(short_l)

	var meta_l := Label.new()
	meta_l.modulate = Color(0.75, 0.82, 0.95, 1.0)
	meta_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(meta_l, 14)
	col.add_child(meta_l)

	var slot := {
		"btn": btn,
		"sb": sb,
		"sb_h": sb_h,
		"tag_l": tag_l,
		"rar_l": rar_l,
		"name_l": name_l,
		"short_l": short_l,
		"meta_l": meta_l,
		"cid": "",
	}
	var show_detail := func() -> void:
		var cid := str(slot["cid"])
		if _level_up_detail_label != null and not cid.is_empty() and catalog != null:
			var item := catalog.get_item(cid)
			var rar := catalog.item_rarity(cid)
			_level_up_detail_label.text = "%s（%s · %s）\n%s\n%s" % [
				catalog.item_name(cid),
				str(item.get("category_zh", "")),
				catalog.rarity_name_zh(rar),
				catalog.item_full_desc(cid),
				_format_card_meta(item),
			]

	btn.mouse_entered.connect(show_detail)
	btn.button_down.connect(show_detail)
	btn.pressed.connect(func() -> void:
		var cid := str(slot["cid"])
		if cid.is_empty():
			return
		close_level_up_choices()
		level_up_picked.emit(cid)
	)
	return slot


func _bind_level_up_slot(slot: Dictionary, cid: String) -> void:
	slot["cid"] = cid
	var item := catalog.get_item(cid)
	var rar := catalog.item_rarity(cid)
	var rar_col := catalog.rarity_color(rar)
	var btn: Button = slot["btn"]
	btn.name = "PickCard_%s" % cid
	var sb: StyleBoxFlat = slot["sb"]
	var sb_h: StyleBoxFlat = slot["sb_h"]
	sb.border_color = rar_col
	sb_h.border_color = rar_col
	var tag_l: Label = slot["tag_l"]
	tag_l.text = "[%s]" % catalog.item_grid_tag(cid)
	tag_l.modulate = rar_col
	var rar_l: Label = slot["rar_l"]
	rar_l.text = catalog.rarity_name_zh(rar)
	rar_l.modulate = rar_col
	var name_l: Label = slot["name_l"]
	name_l.text = catalog.item_name(cid)
	var short_l: Label = slot["short_l"]
	short_l.text = catalog.item_short_desc(cid)
	var meta_l: Label = slot["meta_l"]
	meta_l.text = _format_card_meta(item)


func _build_backpack_modal() -> void:
	_bag_overlay = Control.new()
	_bag_overlay.name = "InfiniteBackpackOverlay"
	_bag_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bag_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_bag_overlay.visible = false
	_root.add_child(_bag_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.04, 0.08, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_bag_overlay.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.04
	panel.anchor_right = 0.96
	panel.anchor_top = 0.06
	panel.anchor_bottom = 0.94
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.09, 0.11, 0.17, 0.98)
	psb.border_color = Color(0.55, 0.72, 0.95, 0.85)
	psb.set_border_width_all(3)
	psb.set_corner_radius_all(18)
	psb.content_margin_left = 16
	psb.content_margin_right = 16
	psb.content_margin_top = 14
	psb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", psb)
	_bag_overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	# 顶部标题与关闭按钮
	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)
	var title := Label.new()
	title.text = "无限背包（每次装填随机抽最多 10 张）"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiFont.apply_to_control(title, 26)
	hdr.add_child(title)

	var close_btn := Button.new()
	close_btn.name = "CloseBackpackButton"
	close_btn.text = "关闭"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(96, 44)
	UiFont.apply_to_control(close_btn, 22)
	close_btn.pressed.connect(func() -> void: set_backpack_open(false))
	hdr.add_child(close_btn)

	# 顶部类型筛选栏
	_bag_filter_box = HFlowContainer.new()
	_bag_filter_box.name = "BackpackFilters"
	_bag_filter_box.add_theme_constant_override("h_separation", 8)
	_bag_filter_box.add_theme_constant_override("v_separation", 6)
	vbox.add_child(_bag_filter_box)
	for tag in FILTER_TAGS:
		var fbtn := Button.new()
		fbtn.text = tag
		fbtn.focus_mode = Control.FOCUS_NONE
		UiFont.apply_to_control(fbtn, 16)
		fbtn.pressed.connect(func() -> void:
			active_filter_tag = tag
			refresh_backpack_grid()
		)
		_bag_filter_box.add_child(fbtn)

	# 可滚动网格
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_bag_grid = GridContainer.new()
	_bag_grid.name = "BackpackGrid"
	_bag_grid.columns = 4
	_bag_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_grid.add_theme_constant_override("h_separation", 10)
	_bag_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_bag_grid)

	# 底部 Tooltip 详情区
	_bag_tooltip_panel = PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.13, 0.16, 0.24, 0.98)
	tsb.border_color = Color(0.65, 0.8, 1.0, 0.7)
	tsb.set_border_width_all(2)
	tsb.set_corner_radius_all(12)
	tsb.content_margin_left = 14
	tsb.content_margin_right = 14
	tsb.content_margin_top = 10
	tsb.content_margin_bottom = 10
	_bag_tooltip_panel.add_theme_stylebox_override("panel", tsb)
	vbox.add_child(_bag_tooltip_panel)

	_bag_tooltip_label = Label.new()
	_bag_tooltip_label.name = "BackpackTooltip"
	_bag_tooltip_label.text = "点击或悬停任意格子查看完整效果、类型与冷却修正"
	_bag_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply_to_control(_bag_tooltip_label, 17)
	_bag_tooltip_panel.add_child(_bag_tooltip_label)


func _make_backpack_cell(cid: String, count: int, charges_left: Variant) -> Button:
	var item := catalog.get_item(cid)
	var rar := catalog.item_rarity(cid)
	var rar_col := catalog.rarity_color(rar)

	var btn := Button.new()
	btn.name = "BagCell_%s" % cid
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(140, 124)
	btn.focus_mode = Control.FOCUS_NONE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.22, 0.95)
	sb.border_color = rar_col
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 8
	col.offset_right = -8
	col.offset_top = 6
	col.offset_bottom = -6
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)

	var tag_l := Label.new()
	tag_l.text = catalog.item_grid_tag(cid)
	tag_l.modulate = rar_col
	tag_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(tag_l, 14)
	top.add_child(tag_l)

	var cnt_l := Label.new()
	cnt_l.text = "×%d" % count
	cnt_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cnt_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cnt_l.modulate = Color(1.0, 0.92, 0.55, 1.0)
	cnt_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(cnt_l, 15)
	top.add_child(cnt_l)

	var name_l := Label.new()
	name_l.text = catalog.item_name(cid)
	name_l.clip_text = true
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(name_l, 18)
	col.add_child(name_l)

	var desc_l := Label.new()
	desc_l.text = catalog.item_short_desc(cid)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_l.clip_text = true
	desc_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(desc_l, 14)
	col.add_child(desc_l)

	var show_tip := func() -> void:
		if _bag_tooltip_label != null:
			var charge_txt := ""
			if charges_left != null:
				charge_txt = "  |  剩余次数: %d" % int(charges_left)
			_bag_tooltip_label.text = "%s ×%d  [%s · %s]%s\n%s\n完整：%s\n%s" % [
				catalog.item_name(cid),
				count,
				str(item.get("category_zh", "")),
				catalog.rarity_name_zh(rar),
				charge_txt,
				catalog.item_short_desc(cid),
				catalog.item_full_desc(cid),
				_format_card_meta(item),
			]

	btn.mouse_entered.connect(show_tip)
	btn.pressed.connect(show_tip)
	return btn


func _format_card_meta(item: Dictionary) -> String:
	var parts: Array[String] = []
	var cd := float(item.get("cast_delay", 0.0))
	var rt := float(item.get("recharge_time", 0.0))
	if absf(cd) > 0.001:
		parts.append("施法延迟 %+.2fs" % cd)
	if absf(rt) > 0.001:
		parts.append("装填时间 %+.2fs" % rt)
	var ch: Variant = item.get("charges", null)
	if ch != null:
		parts.append("次数限制 %d 次" % int(ch))
	if parts.is_empty():
		return "无额外冷却修正 · 无次数限制"
	return " · ".join(parts)


func hide_all() -> void:
	level_up_open = false
	backpack_open = false
	if _level_up_overlay != null:
		_level_up_overlay.visible = false
	if _bag_overlay != null:
		_bag_overlay.visible = false
	visible = false
