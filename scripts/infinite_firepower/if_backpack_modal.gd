extends Control
## 无限背包：打开即暂停，4 列滚动网格 + 常驻详情卡。
const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")
const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const PAGE_SIZE := 24
const FADE_OUT := 0.12
const SWAP_GAP := 0.04
const FADE_IN := 0.16

var ui: CanvasLayer
var panel: PanelContainer
var grid: GridContainer
var filters: HBoxContainer
var scroll: ScrollContainer
var detail_panel: PanelContainer
var detail_content: VBoxContainer
var detail_description: Label
var resume_button: Button

var selected_id: String = ""
var displayed_id: String = ""
var transition_phase: String = "idle"
var _transition_time: float = 0.0
var _fade_start_alpha: float = 1.0
var _entries: Array[Dictionary] = []
var _loaded: int = 0
var _tiles: Dictionary = {}
var _filter_buttons: Dictionary = {}
var _subtitle: Label
var _cup_title: Label
var _cup_hint: Label
var _cup_strip: HBoxContainer
var _detail_chip_holder: CenterContainer
var _detail_name: Label
var _detail_tag: Label
var _detail_count: Label
var _detail_sub: Label
var _detail_synergy: Label
var _empty_label: Label
var _open_tween: Tween
var _drag_distance: float = 0.0
var _palette_cb: Callable = Callable()


func build(p_ui: CanvasLayer) -> void:
	ui = p_ui
	name = "InfiniteBackpackOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	var blur := ColorRect.new()
	blur.name = "BlurBackdrop"
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_STOP
	# v5：整页暖米白纸底，去掉深色模糊与过渡。
	blur.color = V.PAPER
	add_child(blur)

	panel = PanelContainer.new()
	panel.name = "BackpackPanel"
	var ps := V.ink_box(V.PAPER, Color.TRANSPARENT, 0, Vector2(18, 16))
	panel.add_theme_stylebox_override("panel", ps)
	add_child(panel)
	resized.connect(apply_responsive_layout)
	apply_responsive_layout()

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	col.add_child(hdr)
	var icon := V.Icon.new("bag")
	icon.custom_minimum_size = Vector2(54, 54)
	hdr.add_child(icon)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 0)
	hdr.add_child(titles)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	titles.add_child(title_row)
	title_row.add_child(V.label("无限背包", 28, V.INK, true))
	var pause_panel := PanelContainer.new()
	pause_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pause_panel.add_theme_stylebox_override("panel", V.ink_box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, Vector2(4, 1)))
	pause_panel.add_child(V.label("已暂停", 16, V.CRIMSON, true))
	title_row.add_child(pause_panel)
	_subtitle = V.label("", 18, V.OLIVE)
	titles.add_child(_subtitle)
	var close := V.button("×", 28)
	close.name = "CloseBackpackButton"
	close.custom_minimum_size = Vector2(52, 52)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func() -> void: ui.call("set_backpack_open", false))
	hdr.add_child(close)
	V.attach_dither_shadow(close, V.INK, 5.0)

	var preview := PanelContainer.new()
	preview.add_theme_stylebox_override("panel", V.ink_box(V.SURFACE, V.INK, 2, Vector2(10, 10)))
	V.attach_dither_shadow(preview, V.INK, 5.0)
	col.add_child(preview)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	preview.add_child(pv)
	var pr := HBoxContainer.new()
	pv.add_child(pr)
	_cup_title = V.label("", 19, V.INK, true)
	_cup_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cup_title.clip_text = true
	pr.add_child(_cup_title)
	_cup_hint = V.label("", 17, V.OLIVE)
	pr.add_child(_cup_hint)
	_cup_strip = HBoxContainer.new()
	_cup_strip.name = "BackpackCupStrip"
	_cup_strip.add_theme_constant_override("separation", 5)
	_cup_strip.custom_minimum_size.y = 40
	pv.add_child(_cup_strip)

	filters = HBoxContainer.new()
	filters.name = "BackpackFilters"
	filters.add_theme_constant_override("separation", 6)
	col.add_child(filters)
	for tag in V.FILTERS:
		var b := V.button(str(tag), 19)
		b.name = "Filter_%s" % str(tag)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 44)
		b.pressed.connect(func() -> void: ui.call("set_backpack_filter", str(tag)))
		filters.add_child(b)
		_filter_buttons[str(tag)] = b

	scroll = ScrollContainer.new()
	scroll.name = "BackpackScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = false
	col.add_child(scroll)
	var grid_holder := VBoxContainer.new()
	grid_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid_holder)
	grid = GridContainer.new()
	grid.name = "BackpackGrid"
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid_holder.add_child(grid)
	_empty_label = V.label("这一类暂时没有道具", 21, V.OLIVE)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.custom_minimum_size.y = 100
	grid_holder.add_child(_empty_label)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scroll)

	_build_detail(col)

	resume_button = Button.new()
	resume_button.name = "ContinueCombatButton"
	resume_button.text = "▶  继续战斗 // RESUME"
	resume_button.focus_mode = Control.FOCUS_NONE
	resume_button.custom_minimum_size = Vector2(0, 76)
	UiFont.apply_to_control(resume_button, 28)
	resume_button.add_theme_font_override("font", V.bold_font())
	# v5 主 CTA：红色实心 + 墨色硬墨线 + 6px 方格网点投影，反白字。
	var rs := V.ink_box(V.CRIMSON, V.INK, 2)
	var rp := V.ink_box(V.CRIMSON_PRESSED, V.INK, 2)
	resume_button.add_theme_stylebox_override("normal", rs)
	resume_button.add_theme_stylebox_override("hover", rs)
	resume_button.add_theme_stylebox_override("pressed", rp)
	resume_button.add_theme_stylebox_override("focus", rs)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		resume_button.add_theme_color_override(k, V.SURFACE)
	V.attach_dither_shadow(resume_button, V.INK, 6.0)
	resume_button.pressed.connect(func() -> void: ui.call("set_backpack_open", false))
	col.add_child(resume_button)
	_palette_cb = _on_palette_changed
	ThemePalette.connect_changed(_palette_cb)

	resized.connect(_layout)
	_layout()


func _build_detail(col: VBoxContainer) -> void:
	detail_panel = PanelContainer.new()
	detail_panel.name = "BackpackDetailPanel"
	detail_panel.custom_minimum_size.y = 238
	detail_panel.add_theme_stylebox_override("panel", V.ink_box(V.SURFACE, V.INK, 2, Vector2(18, 14)))
	V.attach_dither_shadow(detail_panel, V.INK, 6.0)
	col.add_child(detail_panel)

	detail_content = VBoxContainer.new()
	detail_content.name = "BackpackDetailContent"
	detail_content.add_theme_constant_override("separation", 7)
	detail_panel.add_child(detail_content)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	detail_content.add_child(head)
	_detail_chip_holder = CenterContainer.new()
	_detail_chip_holder.custom_minimum_size = Vector2(116, 54)
	head.add_child(_detail_chip_holder)
	var meta := VBoxContainer.new()
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_theme_constant_override("separation", 2)
	head.add_child(meta)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	meta.add_child(name_row)
	_detail_name = V.label("", 26, V.INK, true)
	_detail_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_name.clip_text = true
	name_row.add_child(_detail_name)
	_detail_tag = V.label("", 17, V.CRIMSON, true)
	name_row.add_child(_detail_tag)
	_detail_count = V.label("", 17, V.OLIVE)
	name_row.add_child(_detail_count)
	_detail_sub = V.label("", 18, V.OLIVE, true)
	_detail_sub.clip_text = true
	meta.add_child(_detail_sub)

	var desc_scroll := ScrollContainer.new()
	desc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	desc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_scroll.custom_minimum_size.y = 58
	detail_content.add_child(desc_scroll)
	detail_description = V.label("", 19, V.INK_SMALL)
	detail_description.name = "BackpackTooltip"
	detail_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_description.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc_scroll.add_child(detail_description)

	var syn := PanelContainer.new()
	syn.add_theme_stylebox_override("panel", V.ink_box(Color(0, 0, 0, 0), V.DASH, 0, Vector2(0, 4)))
	detail_content.add_child(syn)
	_detail_synergy = V.label("", 17, V.OLIVE)
	_detail_synergy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_synergy.custom_minimum_size.y = 44
	_detail_synergy.max_lines_visible = 2
	syn.add_child(_detail_synergy)


func _layout() -> void:
	if panel == null:
		return
	var vp_sz := ViewportLayout.get_viewport_size(self)
	var safe := ViewportLayout.get_safe_rect(self)
	var portrait := safe.size.y >= safe.size.x
	var pad_y := 14.0 if portrait else 8.0
	var pad_x := 14.0 if portrait else 20.0
	var rect := ViewportLayout.clamped_modal_rect(
		safe,
		Vector2(ViewportLayout.MAX_MODAL_WIDTH, safe.size.y - pad_y * 2.0),
		Vector2(pad_x, pad_y)
	)
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = rect.position.x
	panel.offset_top = rect.position.y
	panel.offset_right = rect.end.x - vp_sz.x
	panel.offset_bottom = rect.end.y - vp_sz.y
	if detail_panel != null:
		detail_panel.custom_minimum_size.y = 238 if portrait else 170
	if resume_button != null:
		resume_button.custom_minimum_size.y = 76 if portrait else 52


func show_modal() -> void:
	visible = true
	_layout()
	refresh(true)
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	modulate.a = 0.0
	var top := panel.offset_top
	var bottom := panel.offset_bottom
	var distance := maxf(size.y, 600.0) * 0.65
	panel.offset_top = top + distance
	panel.offset_bottom = bottom + distance
	_open_tween = create_tween().set_parallel(true)
	_open_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_open_tween.tween_property(self, "modulate:a", 1.0, 0.20)
	_open_tween.tween_property(panel, "offset_top", top, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_open_tween.tween_property(panel, "offset_bottom", bottom, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_modal() -> void:
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	visible = false
	modulate.a = 1.0
	_layout()
	if transition_phase != "idle":
		_apply_detail(selected_id)
		_finish_transition()


func refresh(reset_scroll: bool = false) -> void:
	if ui == null:
		return
	var catalog: InfiniteFirepowerCatalog = ui.get("catalog")
	var runtime: InfiniteFirepowerShakerRuntime = ui.get("runtime")
	if catalog == null or runtime == null:
		return
	var grouped := runtime.backpack_grouped()
	_subtitle.text = "已收集 %d 张（%d 种） · 换杯随机抽最多 10 张" % [runtime.backpack_count(), grouped.size()]
	_cup_title.text = "%s · %s" % [Namer.cup_label(runtime.get_cup_index()), runtime.get_cocktail_name()]
	_cup_hint.text = "剩余 %d/%d 发 · %.1fs" % [runtime.cup_shots_remaining(), runtime.cup_shots_max, runtime.cup_time_remaining()]

	V.clear(_cup_strip)
	var active: Dictionary = {}
	for i in range(10):
		var cid := ""
		if i < runtime.current_cup.size():
			cid = str(runtime.current_cup[i].get("card_id", ""))
		if not cid.is_empty():
			active[cid] = true
		var chip := V.make_chip(V.item_data(catalog, cid, {"slot_index": i}), "slot")
		chip.custom_minimum_size = Vector2(0, 40)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.size_flags_stretch_ratio = 1.0
		V.ignore_mouse(chip)
		_cup_strip.add_child(chip)

	var filter := str(ui.get("active_filter_tag"))
	for tag in _filter_buttons:
		V.style_button(_filter_buttons[tag], str(tag) == filter)

	_entries.clear()
	for entry in grouped:
		var cid := str(entry["card_id"])
		var vt := Namer.visual_type(catalog.get_item(cid))
		if filter != "全部" and str(V.TYPE_ZH.get(vt, "")) != filter:
			continue
		var e: Dictionary = entry.duplicate()
		e["in_cup"] = active.has(cid)
		_entries.append(e)

	V.clear(grid)
	_tiles.clear()
	_loaded = 0
	if reset_scroll:
		scroll.scroll_vertical = 0
	_load_more()
	_empty_label.visible = _entries.is_empty()

	var found := false
	for e in _entries:
		if str(e["card_id"]) == selected_id:
			found = true
			break
	var target := selected_id if found else (str(_entries[0]["card_id"]) if not _entries.is_empty() else "")
	if reset_scroll and displayed_id.is_empty() and transition_phase == "idle":
		selected_id = target
		_apply_detail(target)
		_finish_transition()
	else:
		select_item(target, true)
	_update_selection()


func _load_more() -> void:
	var catalog: InfiniteFirepowerCatalog = ui.get("catalog")
	var end := mini(_entries.size(), _loaded + PAGE_SIZE)
	for i in range(_loaded, end):
		var e := _entries[i]
		var tile := _make_tile(catalog, e)
		grid.add_child(tile)
		_tiles[str(e["card_id"])] = tile
	_loaded = end
	_update_selection()


func load_all_items() -> void:
	while _loaded < _entries.size():
		_load_more()


func _on_scroll(value: float) -> void:
	if _loaded >= _entries.size():
		return
	var bar := scroll.get_v_scroll_bar()
	if value + bar.page >= bar.max_value - 180.0:
		_load_more()


func _make_tile(catalog: InfiniteFirepowerCatalog, e: Dictionary) -> Button:
	var cid := str(e["card_id"])
	var count := int(e["count"])
	var in_cup := bool(e["in_cup"])
	var b := Button.new()
	b.name = "BagCell_%s" % cid
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 150)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_stretch_ratio = 1.0
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.set_meta("card_id", cid)
	b.set_meta("count", count)
	b.set_meta("in_cup", in_cup)

	var chip := V.make_chip(V.item_data(catalog, cid, {"count": count, "in_cup": in_cup}), "backpack")
	chip.name = "Chip"
	chip.custom_minimum_size = Vector2.ZERO
	chip.anchor_left = 0.10
	chip.anchor_right = 0.90
	chip.anchor_top = 0.0
	chip.anchor_bottom = 0.0
	chip.offset_left = 0
	chip.offset_right = 0
	chip.offset_top = 43
	chip.offset_bottom = 94
	V.ignore_mouse(chip)
	b.add_child(chip)

	var nm := V.label(catalog.item_name(cid), 18, V.INK)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.anchor_right = 1.0
	nm.offset_left = 5
	nm.offset_right = -5
	nm.offset_top = 101
	nm.offset_bottom = 133
	nm.clip_text = true
	b.add_child(nm)
	nm.resized.connect(func() -> void: V.fit_label(nm, nm.size.x, 18, 12))

	if in_cup:
		var badge := _badge("本杯", true)
		badge.name = "InCupBadge"
		badge.position = Vector2(8, 7)
		b.add_child(badge)
	var stack := _badge("×%d" % count, false)
	stack.name = "StackBadge"
	b.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	stack.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var place_stack := func() -> void:
		stack.position = Vector2(b.size.x - stack.size.x - 8, 7)
	b.resized.connect(place_stack)
	stack.resized.connect(place_stack)
	stack.visible = count > 1

	# v5：稀有度改为底部 1–3 颗像素方块点（普通/优秀灰绿，稀有以上沙金），去掉彩色底条。
	var rar := catalog.item_rarity(cid)
	var light := Control.new()
	light.name = "RarityBar"
	light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	light.anchor_left = 0.20
	light.anchor_right = 0.80
	light.anchor_top = 1.0
	light.anchor_bottom = 1.0
	light.offset_top = -18
	light.offset_bottom = -6
	var pips := 1
	match rar:
		"uncommon", "rare":
			pips = 2
		"epic", "legendary":
			pips = 3
	light.set_meta("pips", pips)
	light.set_meta("pip_gold", rar in ["rare", "epic", "legendary"])
	light.draw.connect(func() -> void:
		var pip_col := V.GOLD if bool(light.get_meta("pip_gold", false)) else V.OLIVE
		var d := 4.0
		var gap := 5.0
		var total := float(pips) * d * 2.0 + float(pips - 1) * gap
		var cx := (light.size.x - total) * 0.5 + d
		var cy := light.size.y * 0.5
		for i in range(pips):
			var c := Vector2(cx + float(i) * (d * 2.0 + gap), cy)
			light.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -d), c + Vector2(d, 0), c + Vector2(0, d), c + Vector2(-d, 0)]), pip_col))
	light.resized.connect(light.queue_redraw)
	b.add_child(light)
	V.attach_dither_shadow(b, V.INK, 5.0)

	b.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenDrag:
			_drag_distance += absf((event as InputEventScreenDrag).relative.y)
			scroll.scroll_vertical -= int((event as InputEventScreenDrag).relative.y)
		elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
			_drag_distance = 0.0
	)
	b.pressed.connect(func() -> void:
		if _drag_distance > 18.0:
			_drag_distance = 0.0
			return
		select_item(cid)
	)
	return b


func _badge(text: String, gold: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 「本杯」= 墨色实心反白；数量 = 亮白底 + 灰绿细墨线。
	if gold:
		p.add_theme_stylebox_override("panel", V.ink_box(V.INK, V.INK, 1, Vector2(6, 0)))
	else:
		p.add_theme_stylebox_override("panel", V.ink_box(V.SURFACE, V.OLIVE, 1, Vector2(6, 0)))
	p.add_child(V.label(text, 15, V.SURFACE if gold else V.INK, true))
	return p


func _update_selection() -> void:
	for cid in _tiles:
		var b: Button = _tiles[cid]
		var selected: bool = str(cid) == selected_id
		# v5 选中态：红色硬描边 + 红色方格网点投影。
		var s := V.ink_box(V.SURFACE, V.CRIMSON, 3) if selected else V.ink_box(V.SURFACE, V.INK, 2)
		for state in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(state, s)
		V.set_shadow_color(b, V.CRIMSON if selected else V.INK)
		var shadow := b.get_node_or_null("DitherShadow") as Control
		if shadow != null:
			shadow.visible = selected


func select_item(cid: String, force: bool = false) -> void:
	if cid == selected_id and not force:
		return
	if force and cid == selected_id and cid == displayed_id and transition_phase == "idle":
		# 同一道具刷新数量：仍走完整的淡出淡入，避免任何重叠。
		pass
	selected_id = cid
	_update_selection()
	if transition_phase == "fade_out" or transition_phase == "swap":
		return
	_fade_start_alpha = detail_content.modulate.a
	transition_phase = "fade_out"
	_transition_time = 0.0


func _process(delta: float) -> void:
	if visible:
		advance_detail_transition(delta)


func advance_detail_transition(delta: float) -> void:
	if transition_phase == "idle":
		return
	var remaining := maxf(0.0, delta)
	while remaining > 0.0 and transition_phase != "idle":
		match transition_phase:
			"fade_out":
				var step := minf(remaining, FADE_OUT - _transition_time)
				_transition_time += step
				remaining -= step
				detail_content.modulate.a = lerpf(_fade_start_alpha, 0.0, clampf(_transition_time / FADE_OUT, 0.0, 1.0))
				if _transition_time >= FADE_OUT - 0.000001:
					detail_content.modulate.a = 0.0
					detail_content.visible = false
					_apply_detail(selected_id)
					transition_phase = "swap"
					_transition_time = 0.0
			"swap":
				var step := minf(remaining, SWAP_GAP - _transition_time)
				_transition_time += step
				remaining -= step
				if _transition_time >= SWAP_GAP - 0.000001:
					if displayed_id != selected_id:
						_apply_detail(selected_id)
					detail_content.visible = true
					detail_content.modulate.a = 0.0
					transition_phase = "fade_in"
					_transition_time = 0.0
			"fade_in":
				var step := minf(remaining, FADE_IN - _transition_time)
				_transition_time += step
				remaining -= step
				detail_content.modulate.a = clampf(_transition_time / FADE_IN, 0.0, 1.0)
				if _transition_time >= FADE_IN - 0.000001:
					_finish_transition()
			_:
				return


func _finish_transition() -> void:
	transition_phase = "idle"
	_transition_time = 0.0
	detail_content.visible = true
	detail_content.modulate.a = 1.0


func _apply_detail(cid: String) -> void:
	var catalog: InfiniteFirepowerCatalog = ui.get("catalog")
	var runtime: InfiniteFirepowerShakerRuntime = ui.get("runtime")
	displayed_id = cid
	V.clear(_detail_chip_holder)
	if cid.is_empty() or catalog == null or not catalog.has_item(cid):
		_detail_name.text = "暂无道具"
		_detail_tag.text = ""
		_detail_count.text = ""
		_detail_sub.text = ""
		detail_description.text = "切换筛选或升级获得新的调酒原料。"
		_detail_synergy.text = "每次换杯会从背包中随机抽取最多 10 张原料。"
		return
	var count := 0
	var charges: Variant = null
	for e in runtime.backpack_grouped():
		if str(e["card_id"]) == cid:
			count = int(e["count"])
			charges = e["charges_left"]
			break
	var item := catalog.get_item(cid)
	var data := V.item_data(catalog, cid, {"count": count})
	var chip := V.make_chip(data, "backpack")
	chip.custom_minimum_size = Vector2(112, 50)
	V.ignore_mouse(chip)
	_detail_chip_holder.add_child(chip)
	_detail_name.text = catalog.item_name(cid)
	V.fit_label(_detail_name, maxf(120.0, _detail_name.size.x), 26, 17)
	var rar := catalog.item_rarity(cid)
	_detail_tag.text = "%s · %s" % [str(data["type_zh"]), catalog.rarity_name_zh(rar)]

	_detail_tag.add_theme_color_override("font_color", V.CRIMSON if rar in ["rare", "epic", "legendary"] or str(data["visual_type"]) == "burst" else V.OLIVE)
	_detail_count.text = "持有 ×%d" % count
	_detail_sub.text = catalog.item_short_desc(cid)
	var desc := catalog.item_full_desc(cid)
	if charges != null:
		desc += "（剩余次数：%d）" % int(charges)
	detail_description.text = desc

	var vt := str(data["visual_type"])
	var synergy := ""
	match vt:
		"carrier":
			synergy = "搭配：把修饰卡放在载体前，或在载体后接钩子，串联出触发效果。"
		"modifier":
			synergy = "搭配：与直线、抛物等载体组合，强化这一段的射击效果。"
		"hook":
			synergy = "搭配：钩子后接宿主或爆发卡，触发时释放右侧的全部效果。"
		"host":
			synergy = "搭配：放在钩子之后，决定触发效果附着在哪里。"
		"burst":
			synergy = "搭配：放在「命中」「击杀」或「落地」之后，触发强力爆发。"
		"meta":
			synergy = "搭配：调整本杯原料的复制、顺序或触发条件，调制特殊组合。"
	var meta_text := str(ui.call("_format_card_meta", item))
	if meta_text != "无额外冷却修正 · 无次数限制":
		synergy += "\n" + meta_text
	_detail_synergy.text = synergy


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)


func _on_palette_changed() -> void:
	V.sync_palette()
	V.refresh_palette_tree(self)


func apply_responsive_layout() -> void:
	_layout()
