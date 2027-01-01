extends CanvasLayer
class_name InfiniteFirepowerUI

## 无限火力专属 UI：竖屏优先顶部产物 HUD、两段式换杯、无限背包与升级三选一。

signal level_up_picked(card_id: String)
signal backpack_toggled(open: bool)
signal sandbox_requested()
signal settings_requested()

const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")
const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const BackpackModal = preload("res://scripts/infinite_firepower/if_backpack_modal.gd")
const FILTER_TAGS := ["全部", "载体", "修饰", "钩子", "宿主", "爆发", "指针"]

var catalog: InfiniteFirepowerCatalog
var runtime: InfiniteFirepowerShakerRuntime

var level_up_open: bool = false
var backpack_open: bool = false
var current_choices: Array[String] = []
var active_filter_tag: String = "全部"

var _root: Control
var _hud: VBoxContainer
var _cup_panel: PanelContainer
var _xp_bar_fill: Control
var _hp_bar: Control
var _xp_label: Label
var _hp_label: Label
var _stats_label: Label
var _cup_strip: HBoxContainer
var _cup_chips: Array[Dictionary] = []
var _product_summary_label: Label
var _cocktail_label: Label
var _cup_index_label: Label
var _cup_progress_label: Label
var _shaker_icon: Control
var _ammo_bar: Control
var _wiring_lane: Control
var _wire_overlay: Control
var _main_slots: Array[int] = []
var _trigger_edges: Array[Dictionary] = []
var _logic_rows: Array[Control] = []
var _logic_chips: Array = [[], []]
var _energy: Control
var _energy_lines: Array[Dictionary] = []
var _ding: Label
var _bag_btn: Button
var _sandbox_btn: Button
var _settings_btn: Button
var _toast_label: Label
var _toast_timer: float = 0.0
var _bound_key: String = ""
var _shake_time: float = 0.0
var _hook_cooldown: float = 0.0
var _delayed: Array[Dictionary] = []
var _hud_motion: Node = null
var _motion_cat: Node = null
var _standalone_paused: bool = false
var _palette_cb: Callable = Callable()

var _level_up_overlay: Control
var _level_up_header: Control
var _level_up_header_inner: Control
var _level_up_detail_panel: PanelContainer
var _level_up_title_label: Label
var _level_up_cards_box: Control
var _level_up_slots: Array[Dictionary] = []
var _level_up_detail_label: Label
var _level_up_lv_label: Label
var _level_up_count_label: Label

var _bag_overlay: Control
var _bag_filter_box: HBoxContainer
var _bag_grid: GridContainer
var _bag_tooltip_panel: PanelContainer
var _bag_tooltip_label: Label


func setup(p_catalog: InfiniteFirepowerCatalog, p_runtime: InfiniteFirepowerShakerRuntime) -> void:
	catalog = p_catalog
	runtime = p_runtime
	layer = 25
	process_mode = Node.PROCESS_MODE_ALWAYS
	V.sync_palette()
	_build_all()
	runtime.cup_load_started.connect(_on_cup_load_started)
	runtime.ingredient_tossed.connect(_on_ingredient_tossed)
	runtime.cup_shake_started.connect(_on_cup_shake_started)
	runtime.cup_shaken.connect(_on_cup_shaken)
	runtime.shot_fired.connect(_on_shot_fired)
	runtime.hook_triggered.connect(_on_hook_triggered)
	_attach_external_motion()
	_refresh_cup_strip([])
	_palette_cb = _on_palette_changed
	ThemePalette.connect_changed(_palette_cb)
	V.note_palette_applied()


# ---- Cylinder 动效组件使用的公开节点接口 ----
func get_slot_chips() -> Array:
	var out: Array = []
	for s in _cup_chips:
		out.append(s["panel"])
	return out

func get_slot_strip() -> HBoxContainer:
	return _cup_strip

func get_wiring_lane() -> Control:
	return _wiring_lane

func get_wire_overlay() -> Control:
	return _wire_overlay

func get_slot_logic_graph() -> Dictionary:
	return {
		"main_slots": _main_slots.duplicate(),
		"trigger_edges": _trigger_edges.duplicate(true),
		"slot_count": _cup_chips.size(),
	}

func get_slot_anchor_xs() -> PackedFloat32Array:
	var xs := PackedFloat32Array()
	if _wiring_lane == null:
		return xs
	var lane_left := _wiring_lane.get_global_rect().position.x
	var lane_w := _wiring_lane.size.x
	for i in range(_cup_chips.size()):
		var holder := _cup_chips[i]["holder"] as Control
		if holder != null and holder.size.x > 1.0:
			xs.append(holder.get_global_rect().get_center().x - lane_left)
		elif lane_w > 1.0:
			xs.append((float(i) + 0.5) * lane_w / float(maxi(1, _cup_chips.size())))
		else:
			xs.append(float(i) * 64.0 + 32.0)
	return xs

func get_logic_row_nodes() -> Array:
	return []

func get_logic_row_chips(_row: int) -> Array:
	return []

func get_shaker_icon_node() -> Control:
	return _shaker_icon

func get_cocktail_name_label() -> Label:
	return _cocktail_label

func get_cup_index_label() -> Label:
	return _cup_index_label

func get_ammo_bar_node() -> Control:
	return _ammo_bar

func get_hud_root() -> Control:
	return _hud

func get_hud_motion() -> Node:
	return _hud_motion


func _attach_external_motion() -> void:
	var motion := IFHudMotion.new()
	_hud_motion = motion
	_hud_motion.name = "IFHudMotion"
	_hud_motion.process_mode = Node.PROCESS_MODE_PAUSABLE
	_root.add_child(_hud_motion)
	motion.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	motion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.move_child(_hud_motion, 1)
	motion.shake_duration = runtime.SHAKE_DURATION
	_rebind_external_motion()
	motion.connect_runtime(runtime, null)


func bind_combat_visuals(engine: Node, cat: Node) -> void:
	_motion_cat = cat
	if not _external_motion_active():
		return
	_rebind_external_motion()
	(_hud_motion as IFHudMotion).connect_runtime(runtime, engine)


func _rebind_external_motion() -> void:
	if not _external_motion_active():
		return
	var cat: Node = _motion_cat if _motion_cat != null and is_instance_valid(_motion_cat) else null
	var motion := _hud_motion as IFHudMotion
	motion.bind_controls(get_slot_chips(),
		[get_logic_row_chips(0), get_logic_row_chips(1)],
		_shaker_icon, _cocktail_label, _ammo_bar, cat)
	if _wiring_lane != null and is_instance_valid(_wiring_lane):
		var holders: Array = []
		for slot in _cup_chips:
			holders.append(slot["holder"])
		motion.set_slot_logic_graph(get_slot_logic_graph(), _wiring_lane, holders)


func _external_motion_active() -> bool:
	return _hud_motion != null and is_instance_valid(_hud_motion)


func _process(delta: float) -> void:
	if _ding_timer > 0.0:
		_ding_timer = maxf(0.0, _ding_timer - delta)
		if _ding != null:
			if _ding_timer <= 0.0:
				_ding.visible = false
				_ding.modulate.a = 0.0
			elif _ding_timer < 0.25:
				_ding.modulate.a = _ding_timer / 0.25
	if _ammo_flash_timer > 0.0:
		_ammo_flash_timer = maxf(0.0, _ammo_flash_timer - delta)
		if _ammo_bar != null:
			var k := _ammo_flash_timer / 0.30
			_ammo_bar.modulate = Color.WHITE.lerp(Color(1.25, 1.1, 1.1, 1.0), k)
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false
	if runtime == null or level_up_open or backpack_open:
		return
	if is_inside_tree() and get_tree().paused:
		return
	_hook_cooldown = maxf(0.0, _hook_cooldown - delta)
	_refresh_cup_strip([])

	if not _delayed.is_empty():
		var keep: Array[Dictionary] = []
		for d in _delayed:
			d["time"] = float(d["time"]) - delta
			if float(d["time"]) <= 0.0:
				var target: Variant = d["node"]
				if is_instance_valid(target):
					V.animate(target as Control, bool(d.get("pop", false)))
			else:
				keep.append(d)
		_delayed = keep

	if runtime.presentation_phase == "shaking":
		_shake_time += delta
		if not _external_motion_active():
			_shaker_icon.rotation = deg_to_rad(24.0) * cos(_shake_time * TAU * 5.0)
	elif _shaker_icon != null and not _external_motion_active():
		_shaker_icon.rotation = 0.0


func show_toast(msg: String, duration: float = 2.4) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = duration
	_position_toast()
	call_deferred("_sync_wire_geometry")


var _hud_cache_level: int = -1
var _hud_cache_xp: int = -1
var _hud_cache_xp_next: int = -1
var _hud_cache_hp_i: int = -1
var _hud_cache_max_hp_i: int = -1
var _hud_cache_kills: int = -1
var _hud_cache_alive: int = -1
var _hud_cache_bag: int = -1
var _hud_cache_cup_idx: int = -1
var _hud_cache_prod_sum: String = ""
var _hud_cache_prog_shots: int = -1
var _hud_cache_prog_max: int = -1
var _hud_cache_prog_t10: int = -1

func refresh_hud(level: int, xp: int, xp_next: int, hp: float, max_hp: float, kills: int, alive_enemies: int, executed_slots: Array = []) -> void:
	var xp_n := maxi(1, xp_next)
	if level != _hud_cache_level or xp != _hud_cache_xp or xp_n != _hud_cache_xp_next:
		_hud_cache_level = level
		_hud_cache_xp = xp
		_hud_cache_xp_next = xp_n
		if _xp_label != null:
			_xp_label.text = "Lv.%d" % level
			_xp_label.tooltip_text = "经验 %d / %d" % [xp, xp_n]
		if _xp_bar_fill != null:
			_xp_bar_fill.set("value", clampf(float(xp) / float(xp_n), 0.0, 1.0))
	var hp_i := int(ceil(maxf(0.0, hp)))
	var max_hp_i := int(ceil(maxf(1.0, max_hp)))
	if hp_i != _hud_cache_hp_i or max_hp_i != _hud_cache_max_hp_i:
		_hud_cache_hp_i = hp_i
		_hud_cache_max_hp_i = max_hp_i
		if _hp_label != null:
			_hp_label.text = "%d" % hp_i
			_hp_label.tooltip_text = "生命 %d/%d" % [hp_i, max_hp_i]
		if _hp_bar != null:
			_hp_bar.set("value", clampf(hp / maxf(1.0, max_hp), 0.0, 1.0))
	if kills != _hud_cache_kills or alive_enemies != _hud_cache_alive:
		_hud_cache_kills = kills
		_hud_cache_alive = alive_enemies
		if _stats_label != null:
			_stats_label.text = "击杀 %d" % kills
			_stats_label.tooltip_text = "敌人 %d" % alive_enemies
	if _bag_btn != null and runtime != null:
		var bc := runtime.backpack_count()
		if bc != _hud_cache_bag:
			_hud_cache_bag = bc
			_bag_btn.text = "背包 %d" % bc
	_refresh_cup_strip(executed_slots)


func open_level_up_choices(level: int, choices: Array[String]) -> void:
	current_choices = choices.duplicate()
	level_up_open = true
	if _level_up_overlay != null:
		_level_up_overlay.visible = true
		_root.move_child(_level_up_overlay, -1)
	if _level_up_title_label != null:
		_level_up_title_label.text = "三选一组件"
	if _level_up_lv_label != null:
		_level_up_lv_label.text = "LV.%02d" % maxi(1, level)
	if _level_up_count_label != null:
		_level_up_count_label.text = "01 / %02d" % maxi(1, current_choices.size())
	if _level_up_detail_label != null:
		_level_up_detail_label.text = "点选卡片加入背包 · 长按查看完整效果"
	var total_c := maxi(1, current_choices.size())
	for idx in range(_level_up_slots.size()):
		var slot: Dictionary = _level_up_slots[idx]
		var card: IFLevelUpTicketCard = slot["card"]
		if idx >= current_choices.size():
			card.visible = false
			slot["cid"] = ""
			continue
		card.visible = true
		_bind_level_up_slot(slot, current_choices[idx], idx, total_c)
	_layout_level_up_modal()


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
	if open == backpack_open:
		return
	if open and level_up_open:
		return
	backpack_open = open
	if _bag_overlay != null:
		if open:
			_root.move_child(_bag_overlay, -1)
			_bag_overlay.call("show_modal")
		else:
			_bag_overlay.call("hide_modal")
	if _hud != null:
		_hud.visible = not open
	if is_inside_tree() and backpack_toggled.get_connections().is_empty():
		if open and not get_tree().paused:
			get_tree().paused = true
			_standalone_paused = true
		elif not open and _standalone_paused:
			get_tree().paused = false
			_standalone_paused = false
	backpack_toggled.emit(open)


func set_backpack_filter(tag: String) -> void:
	if tag not in FILTER_TAGS:
		return
	active_filter_tag = tag
	refresh_backpack_grid()


func refresh_backpack_grid() -> void:
	if _bag_overlay != null and catalog != null and runtime != null:
		_bag_overlay.call("refresh", true)


func _build_all() -> void:
	_root = Control.new()
	_root.name = "InfiniteFirepowerRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_hud()
	_energy = Control.new()
	_energy.name = "EnergyFlow"
	_energy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_energy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_energy.draw.connect(_draw_energy)
	_root.add_child(_energy)
	_build_level_up_modal()
	_build_backpack_modal()
	_root.resized.connect(_on_viewport_resized)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()


func _build_hud() -> void:
	_hud = VBoxContainer.new()
	_hud.name = "TopHud"
	_hud.anchor_left = 0.0
	_hud.anchor_right = 1.0
	_hud.offset_left = 18
	_hud.offset_right = -18
	_hud.offset_top = 24
	_hud.offset_bottom = 360
	_hud.add_theme_constant_override("separation", 12)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hud)

	var status := PanelContainer.new()
	status.name = "StatusBar"
	status.custom_minimum_size.y = 72
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# v5：状态行直接落在暖米白纸面上，底部一条硬墨线分隔。
	var ss := V.ink_box(Color(V.PAPER, 0.0), Color.TRANSPARENT, 0, Vector2(4, 8))
	status.add_theme_stylebox_override("panel", ss)
	var status_rule := Control.new()
	status_rule.name = "StatusRule"
	status_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_rule.show_behind_parent = true
	status_rule.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status_rule.draw.connect(func() -> void:
		var w := status_rule.size.x
		var y := status_rule.size.y - 2.0
		status_rule.draw_rect(Rect2(0, y, w, 2.0), V.INK))
	status_rule.resized.connect(status_rule.queue_redraw)
	status.add_child(status_rule)
	_hud.add_child(status)

	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(info)

	var lv := PanelContainer.new()
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_theme_stylebox_override("panel", V.ink_box(V.INK, V.INK, 0, Vector2(10, 2)))
	_xp_label = V.label("Lv.1", 21, V.SURFACE, true)
	_xp_label.name = "XpLabel"
	lv.add_child(_xp_label)
	info.add_child(lv)

	var heart := V.Icon.new("heart")
	heart.custom_minimum_size = Vector2(25, 25)
	heart.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(heart)
	_hp_label = V.label("100", 21, V.INK, true)
	_hp_label.name = "HpLabel"
	info.add_child(_hp_label)
	_hp_bar = V.Bar.new(V.CRIMSON.to_html(false), V.CRIMSON.to_html(false))
	_hp_bar.custom_minimum_size = Vector2(96, 16)
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(_hp_bar)

	_stats_label = V.label("击杀 0", 20, V.INK, true)
	_stats_label.name = "KillsLabel"
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_stats_label)

	_bag_btn = V.button("背包 0", 20, false)
	_bag_btn.name = "InfiniteBagButton"
	_bag_btn.custom_minimum_size = Vector2(100, 46)
	_bag_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bag_btn.pressed.connect(toggle_backpack)
	info.add_child(_bag_btn)
	V.attach_dither_shadow(_bag_btn, V.INK, 5.0)

	_sandbox_btn = V.button("沙盘", 20)
	_sandbox_btn.name = "InfiniteSandboxButton"
	_sandbox_btn.custom_minimum_size = Vector2(70, 46)
	_sandbox_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sandbox_btn.pressed.connect(func() -> void: sandbox_requested.emit())
	info.add_child(_sandbox_btn)
	V.attach_dither_shadow(_sandbox_btn, V.INK, 5.0)

	# v5 顶栏「设置」入口：打开设置弹窗（常规｜配色）并暂停战斗。
	_settings_btn = V.button("设置", 20)
	_settings_btn.name = "InfiniteSettingsButton"
	_settings_btn.custom_minimum_size = Vector2(70, 46)
	_settings_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_settings_btn.pressed.connect(func() -> void: settings_requested.emit())
	info.add_child(_settings_btn)
	V.attach_dither_shadow(_settings_btn, V.INK, 5.0)

	_xp_bar_fill = V.Bar.new(V.INK.to_html(false), V.INK.to_html(false))
	_xp_bar_fill.set("framed", false)
	_xp_bar_fill.set("segments", 20)
	_xp_bar_fill.set("gap", 1.0)
	_xp_bar_fill.name = "XpBarFill"
	_xp_bar_fill.set("value", 0.0)
	var xp_overlay := Control.new()
	xp_overlay.name = "XpOverlay"
	xp_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(xp_overlay)
	xp_overlay.add_child(_xp_bar_fill)
	_xp_bar_fill.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_xp_bar_fill.offset_left = 4.0
	_xp_bar_fill.offset_right = -4.0
	_xp_bar_fill.offset_top = 1.0
	_xp_bar_fill.offset_bottom = 6.0

	_cup_panel = PanelContainer.new()
	_cup_panel.name = "CupStripPanel"
	_cup_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# v5：特调编译卡 = 亮白内底 + 2px 墨色硬墨线 + 6px 硬偏移 1-bit 方格网点投影。
	var cs := V.ink_box(V.SURFACE, V.INK, 2, Vector2(18, 16))
	_cup_panel.add_theme_stylebox_override("panel", cs)
	V.attach_dither_shadow(_cup_panel, V.INK, 6.0)
	_hud.add_child(_cup_panel)

	var cup := VBoxContainer.new()
	cup.add_theme_constant_override("separation", 14)
	cup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cup_panel.add_child(cup)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup.add_child(head)
	_shaker_icon = V.Icon.new("cocktail")
	_shaker_icon.name = "ShakerIcon"
	_shaker_icon.custom_minimum_size = Vector2(58, 58)
	_shaker_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_shaker_icon)

	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 9)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(mid)
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 8)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(title)

	_cocktail_label = V.label("", 25, V.INK, true)
	_cocktail_label.name = "CocktailNameLabel"
	_cocktail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cocktail_label.clip_text = true
	title.add_child(_cocktail_label)

	_cup_index_label = V.label("第 1 杯", 19, V.OLIVE, true)
	_cup_index_label.name = "CupIndexLabel"
	title.add_child(_cup_index_label)

	_cup_progress_label = V.label("剩余 8/8 发 · 6.0s", 19, V.INK_SMALL)
	_cup_progress_label.name = "CupProgressLabel"
	_cup_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title.add_child(_cup_progress_label)

	_ammo_bar = V.Bar.new(V.INK.to_html(false), V.INK.to_html(false))
	_ammo_bar.name = "AmmoBar"
	_ammo_bar.set("segments", 8)
	_ammo_bar.set("gap", 3.0)
	_ammo_bar.custom_minimum_size.y = 12
	mid.add_child(_ammo_bar)

	# 保留旧摘要节点，供已有调试与兼容代码读取。
	_product_summary_label = V.label("产物：直线弹", 16, V.OLIVE)
	_product_summary_label.name = "ProductSummaryLabel"
	_product_summary_label.visible = false
	cup.add_child(_product_summary_label)

	_wiring_lane = Control.new()
	_wiring_lane.name = "SlotWiringLane"
	_wiring_lane.custom_minimum_size = Vector2(0, 30)
	_wiring_lane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wiring_lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup.add_child(_wiring_lane)
	_mount_wire_overlay()
	_wiring_lane.resized.connect(_sync_wire_geometry)

	_cup_strip = HBoxContainer.new()
	_cup_strip.name = "CupStrip"
	_cup_strip.custom_minimum_size.y = 44
	_cup_strip.add_theme_constant_override("separation", 5)
	_cup_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cup_strip.resized.connect(_sync_wire_geometry)
	cup.add_child(_cup_strip)
	_cup_chips.clear()
	for i in range(10):
		var holder := Control.new()
		holder.name = "Slot%d" % i
		holder.custom_minimum_size = Vector2(0, 44)
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.size_flags_stretch_ratio = 1.0
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cup_strip.add_child(holder)
		var chip := V.make_chip({}, "empty")
		_mount_chip(holder, chip)
		_cup_chips.append({"panel": chip, "holder": holder, "last_cid": "", "bound": false})

	_ding = V.label("叮!", 23, V.CRIMSON, true)
	_ding.name = "DingLabel"
	_ding.add_theme_color_override("font_outline_color", V.SURFACE)
	_ding.add_theme_constant_override("outline_size", 5)
	_ding.visible = false
	_root.add_child(_ding)

	_toast_label = V.label("", 24, V.INK, true)
	_toast_label.name = "ToastLabel"
	_toast_label.anchor_left = .05
	_toast_label.anchor_right = .95
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_color_override("font_outline_color", V.PAPER)
	_toast_label.add_theme_constant_override("outline_size", 6)
	_toast_label.visible = false
	_root.add_child(_toast_label)


func _mount_chip(holder: Control, chip: Control) -> void:
	chip.custom_minimum_size = Vector2.ZERO
	chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	V.ignore_mouse(chip)
	# v5: lift slot/logic chips above the shake motion layer (IFHudMotion z=20)
	# so the green connection arcs pass behind the chips instead of covering their text.
	holder.z_as_relative = false
	holder.z_index = 21
	holder.add_child(chip)


func _on_viewport_resized() -> void:
	_layout_hud()
	_layout_level_up_modal()
	if _bag_overlay != null and _bag_overlay.has_method("apply_responsive_layout"):
		_bag_overlay.call("apply_responsive_layout")
	call_deferred("_sync_wire_geometry")


func _layout_hud() -> void:
	if _hud == null or _root == null:
		return
	var safe := ViewportLayout.get_safe_rect(self)
	var band := ViewportLayout.centered_band_x(safe, ViewportLayout.MAX_HUD_WIDTH, 18.0)
	_hud.anchor_left = 0.0
	_hud.anchor_right = 0.0
	_hud.offset_left = band.x
	_hud.offset_right = band.y
	_hud.offset_top = safe.position.y + (16.0 if not ViewportLayout.is_landscape(self) else 8.0)
	_hud.offset_bottom = _hud.offset_top + _hud.get_combined_minimum_size().y
	_position_toast()


func _layout_level_up_modal() -> void:
	if _level_up_overlay == null:
		return
	var vp_sz := ViewportLayout.get_viewport_size(self)
	var safe := ViewportLayout.get_safe_rect(self)
	var safe_bottom := maxf(0.0, vp_sz.y - safe.end.y)
	var landscape := safe.size.y < 820.0
	var hud_h := maxf(_hud.size.y, _hud.get_combined_minimum_size().y) if _hud != null else 0.0
	var hud_bottom := (_hud.offset_top + hud_h + 8.0) if (_hud != null and hud_h > 40.0) else (safe.position.y + (304.0 if not landscape else 210.0))
	var overlay_top := clampf(hud_bottom, safe.position.y + 284.0, safe.position.y + safe.size.y * 0.35) if not landscape else clampf(hud_bottom, safe.position.y + 180.0, safe.position.y + 230.0)
	_level_up_overlay.offset_top = overlay_top
	_level_up_overlay.offset_bottom = 0.0

	var avail_h := maxf(240.0, vp_sz.y - overlay_top - safe_bottom)
	var hdr_scale := minf(1.0, minf(safe.size.x / 720.0, 0.66 if landscape else 1.0))
	var hdr_h := 172.0 * hdr_scale
	if _level_up_header != null:
		_level_up_header.offset_top = 0.0
		_level_up_header.offset_bottom = hdr_h
	if _level_up_header_inner != null:
		_level_up_header_inner.scale = Vector2(hdr_scale, hdr_scale)
		_level_up_header_inner.position = Vector2(safe.position.x + (safe.size.x - 720.0 * hdr_scale) * 0.5, 0.0)

	var footer_h := 56.0 if landscape else 62.0
	var footer_pad := 14.0 if landscape else 24.0
	if _level_up_detail_panel != null:
		var band := ViewportLayout.centered_band_x(safe, 720.0, 26.0)
		_level_up_detail_panel.anchor_left = 0.0
		_level_up_detail_panel.anchor_right = 0.0
		_level_up_detail_panel.anchor_top = 1.0
		_level_up_detail_panel.anchor_bottom = 1.0
		_level_up_detail_panel.offset_left = band.x
		_level_up_detail_panel.offset_right = band.y
		_level_up_detail_panel.offset_bottom = -(safe_bottom + footer_pad)
		_level_up_detail_panel.offset_top = _level_up_detail_panel.offset_bottom - footer_h

	var visible_slots: Array[Dictionary] = []
	for s_v in _level_up_slots:
		var s: Dictionary = s_v
		var c: IFLevelUpTicketCard = s["card"]
		if c != null and c.visible:
			visible_slots.append(s)
	var n := visible_slots.size()
	if n == 0:
		return

	var card_w := 214.0
	var card_h := 608.0
	var gap := 13.0
	var stage_top := hdr_h + (10.0 if landscape else 22.0)
	var stage_bottom := avail_h - footer_h - footer_pad - (10.0 if landscape else 18.0)
	var stage_h := maxf(160.0, stage_bottom - stage_top)
	var total_raw_w := float(n) * card_w + float(maxi(0, n - 1)) * gap
	var scale_w := (safe.size.x - 36.0) / maxf(1.0, total_raw_w)
	var scale_h := stage_h / (card_h + 44.0)
	var card_scale := clampf(minf(1.0, minf(scale_w, scale_h)), 0.38, 1.0)
	var scaled_w := card_w * card_scale
	var scaled_h := card_h * card_scale
	var scaled_gap := gap * card_scale
	var row_w := float(n) * scaled_w + float(maxi(0, n - 1)) * scaled_gap
	var start_x := safe.position.x + (safe.size.x - row_w) * 0.5
	var base_y := stage_top + maxf(0.0, (stage_h - scaled_h) * 0.5) + 16.0 * card_scale
	for i in range(n):
		var s: Dictionary = visible_slots[i]
		var c: IFLevelUpTicketCard = s["card"]
		var cid := str(s.get("cid", ""))
		var rar := catalog.item_rarity(cid) if (catalog != null and not cid.is_empty()) else "common"
		var lvl := int(IFLevelUpTicketCard.RARITY_LEVEL.get(rar, 1))
		var stagger_y := base_y - float(lvl - 1) * 11.0 * card_scale
		c.scale = Vector2(card_scale, card_scale)
		c.position = Vector2(start_x + float(i) * (scaled_w + scaled_gap), maxf(stage_top, stagger_y))


func _position_toast() -> void:
	if _toast_label != null and _hud != null:
		var bottom := _hud.position.y + maxf(_hud.size.y, _hud.get_combined_minimum_size().y)
		_toast_label.offset_top = bottom + 14
		_toast_label.offset_bottom = bottom + 80


func _refresh_cup_progress() -> void:
	if _cup_progress_label == null or runtime == null:
		return
	if runtime.is_presenting_cup():
		_cup_progress_label.text = "剩余 0/%d 发 · %.1fs" % [runtime.cup_shots_max, runtime.cup_duration]
		_ammo_bar.set("value", 0.0)
	else:
		var sr := runtime.cup_shots_remaining()
		var sm := runtime.cup_shots_max
		var t10 := int(round(runtime.cup_time_remaining() * 10.0))
		if sr != _hud_cache_prog_shots or sm != _hud_cache_prog_max or t10 != _hud_cache_prog_t10:
			_hud_cache_prog_shots = sr
			_hud_cache_prog_max = sm
			_hud_cache_prog_t10 = t10
			_cup_progress_label.text = "剩余 %d/%d 发 · %.1fs" % [sr, sm, float(t10) * 0.1]
			_ammo_bar.set("value", float(sr) / float(maxi(1, sm)))


func _refresh_cup_strip(_executed_slots: Array) -> void:
	if _cup_strip == null or catalog == null or runtime == null:
		return
	var prod: Dictionary = runtime.current_product
	var psum := str(prod.get("summary", "产物：直线弹"))
	if psum != _hud_cache_prod_sum:
		_hud_cache_prod_sum = psum
		_product_summary_label.text = psum
	_refresh_cup_progress()
	var cup_sig := str(prod.get("signature", ""))
	var fast_key := "%d|%d|%s|%d" % [runtime.total_cups_drawn, runtime.current_cup.size(), cup_sig, runtime.tossed_count if runtime.presentation_phase == "tossing" else -1]
	if fast_key != _bound_key:
		_bound_key = fast_key
		_build_logic(prod)
		for i in range(10):
			var show := i < runtime.current_cup.size()
			if runtime.presentation_phase == "tossing" and i >= runtime.tossed_count:
				show = false
			_set_slot(i, str(runtime.current_cup[i].get("card_id", "")) if show else "")
		if not runtime.is_presenting_cup():
			var nm := runtime.get_cocktail_logic_summary()
			if _cocktail_label.text != nm and not _title_transitioning:
				_set_cocktail_text(nm)
	var cidx := runtime.get_cup_index()
	if cidx != _hud_cache_cup_idx:
		_hud_cache_cup_idx = cidx
		_cup_index_label.text = Namer.cup_label(cidx)


var _title_transitioning: bool = false
var _title_tween: Tween
var _ding_timer: float = -1.0
var _ammo_flash_timer: float = 0.0

func _set_cocktail_text(text: String) -> void:
	_cocktail_label.text = text
	var width := _cocktail_label.size.x
	if width <= 0:
		width = 270.0
	V.fit_label(_cocktail_label, width, 21, 12)


func _set_slot(i: int, cid: String) -> void:
	if i < 0 or i >= _cup_chips.size():
		return
	var slot: Dictionary = _cup_chips[i]
	if bool(slot["bound"]) and str(slot["last_cid"]) == cid:
		return
	var chip: Control = slot["panel"]
	V.bind_chip(chip, V.item_data(catalog, cid, {"slot_index": i}), "slot" if not cid.is_empty() else "empty")
	chip.custom_minimum_size = Vector2.ZERO
	chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slot["last_cid"] = cid
	slot["bound"] = true


func _mount_wire_overlay() -> void:
	if _wiring_lane == null:
		return
	const OVERLAY_PATH := "res://scripts/ui/if_slot_wire_overlay.gd"
	if not ResourceLoader.exists(OVERLAY_PATH):
		return
	var script: Script = load(OVERLAY_PATH) as Script
	if script == null:
		return
	var overlay: Variant = script.new()
	if overlay is Control:
		_wire_overlay = overlay as Control
		_wire_overlay.name = "IFSlotWireOverlay"
		_wire_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_wire_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_wiring_lane.add_child(_wire_overlay)


func _sync_wire_geometry() -> void:
	if _wire_overlay == null or not is_instance_valid(_wire_overlay) or _wiring_lane == null:
		return
	if _wire_overlay.has_method("set_slot_geometry"):
		var bottom_y := maxf(24.0, _wiring_lane.size.y if _wiring_lane.size.y > 1.0 else _wiring_lane.custom_minimum_size.y)
		_wire_overlay.call("set_slot_geometry", get_slot_anchor_xs(), bottom_y)


func _find_slot_for_card(cid: String, used: Dictionary, min_idx: int = 0) -> int:
	if cid.is_empty() or runtime == null:
		return -1
	var cup := runtime.current_cup
	for i in range(maxi(0, min_idx), cup.size()):
		if not used.has(i) and str(cup[i].get("card_id", "")) == cid:
			return i
	for i in range(0, mini(maxi(0, min_idx), cup.size())):
		if not used.has(i) and str(cup[i].get("card_id", "")) == cid:
			return i
	for i in range(maxi(0, min_idx), cup.size()):
		if str(cup[i].get("card_id", "")) == cid:
			return i
	for i in range(0, mini(maxi(0, min_idx), cup.size())):
		if str(cup[i].get("card_id", "")) == cid:
			return i
	return -1


func _build_logic(prod: Dictionary) -> void:
	_main_slots.clear()
	_trigger_edges.clear()
	var used: Dictionary = {}
	for seg in prod.get("segments", []):
		var carrier := str(seg.get("carrier", ""))
		var c_slot := _find_slot_for_card(carrier, used, 0)
		if c_slot >= 0:
			used[c_slot] = true
			if not _main_slots.has(c_slot):
				_main_slots.append(c_slot)
		for m in seg.get("modifiers", []):
			var m_slot := _find_slot_for_card(str(m), used, 0)
			if m_slot >= 0:
				used[m_slot] = true
				if not _main_slots.has(m_slot):
					_main_slots.append(m_slot)
		for h in seg.get("hooks", []):
			var hid := str(h.get("hook_id", ""))
			var kind := str(h.get("event", "on_hit"))
			var from_slot := _find_slot_for_card(hid, used, 0)
			if from_slot >= 0:
				used[from_slot] = true
			var to_slots: Array[int] = []
			var host := str(h.get("host_selector", ""))
			if not host.is_empty():
				var hs := _find_slot_for_card(host, used, from_slot + 1 if from_slot >= 0 else 0)
				if hs >= 0:
					used[hs] = true
					if not to_slots.has(hs):
						to_slots.append(hs)
			for p_item in h.get("payload", []):
				var ps := _find_slot_for_card(str(p_item), used, from_slot + 1 if from_slot >= 0 else 0)
				if ps >= 0:
					used[ps] = true
					if not to_slots.has(ps):
						to_slots.append(ps)
			to_slots.sort()
			if from_slot >= 0:
				_trigger_edges.append({
					"from_slot": from_slot,
					"to_slots": to_slots,
					"kind": kind,
					"trigger_id": hid,
				})
	_main_slots.sort()
	if _wire_overlay != null and is_instance_valid(_wire_overlay):
		if _wire_overlay.has_method("set_logic_graph"):
			_wire_overlay.call("set_logic_graph", _main_slots.duplicate(), _trigger_edges.duplicate(true))
		_sync_wire_geometry()
	_rebind_external_motion()


func _on_cup_load_started(_cup_index: int) -> void:
	_delayed.clear()
	_energy_lines.clear()
	if _energy != null:
		_energy.queue_redraw()
	if _wire_overlay != null and is_instance_valid(_wire_overlay):
		_sync_wire_geometry()
	_bound_key = ""
	_shake_time = 0.0
	if _title_tween != null and _title_tween.is_valid():
		_title_tween.kill()
	_title_transitioning = false
	_cocktail_label.modulate = Color.WHITE
	for slot in _cup_chips:
		slot["bound"] = false
	_ding.visible = false
	_refresh_cup_strip([])
	if runtime.is_presenting_cup():
		_set_cocktail_text("装填原料中…")
		_cocktail_label.modulate = V.OLIVE


func _on_ingredient_tossed(slot_idx: int, item_id: String) -> void:
	if slot_idx < 0 or slot_idx >= 10:
		return
	_set_slot(slot_idx, item_id)
	if runtime.animated_transitions and not _external_motion_active():
		V.animate(_cup_chips[slot_idx]["panel"], true)


func _on_cup_shake_started(_cup_index: int) -> void:
	if not runtime.animated_transitions:
		return
	_shake_time = 0.0
	_set_cocktail_text("摇一摇!")
	_cocktail_label.modulate = V.CRIMSON


func _on_cup_shaken(product: Dictionary, cocktail_name: String, cup_index: int) -> void:
	var display_logic := str(product.get("logic_summary", ""))
	if display_logic.is_empty():
		display_logic = runtime.get_cocktail_logic_summary() if runtime != null else cocktail_name
	_cup_index_label.text = Namer.cup_label(cup_index)
	for i in range(10):
		_set_slot(i, str(runtime.current_cup[i].get("card_id", "")) if i < runtime.current_cup.size() else "")
	_energy_lines.clear()
	if _energy != null:
		_energy.queue_redraw()
	_shaker_icon.rotation = 0.0
	_refresh_cup_progress()
	if not runtime.animated_transitions:
		_set_cocktail_text(display_logic)
		_cocktail_label.modulate = Color.WHITE
		return

	# 标题严格串行：旧文字淡出后，才替换并淡入新酒名。
	_title_transitioning = true
	if _title_tween != null and _title_tween.is_valid():
		_title_tween.kill()
	_title_tween = create_tween()
	_title_tween.tween_property(_cocktail_label, "modulate:a", 0.0, .08)
	_title_tween.tween_callback(func() -> void:
		_set_cocktail_text(display_logic)
		_cocktail_label.modulate = Color(V.CRIMSON, 0.0)
	)
	_title_tween.tween_interval(.02)
	_title_tween.tween_property(_cocktail_label, "modulate:a", 1.0, .14)
	_title_tween.tween_property(_cocktail_label, "modulate", Color.WHITE, .25)
	_title_tween.tween_callback(func() -> void: _title_transitioning = false)

	if not _external_motion_active():
		if _wire_overlay != null and is_instance_valid(_wire_overlay) and _wire_overlay.has_method("play_shake_energize"):
			_wire_overlay.call("play_shake_energize")
		_ding.position = _shaker_icon.global_position - _root.global_position + Vector2(8, -30)
		_ding.visible = true
		_ding.modulate.a = 1.0
		_ding_timer = 0.50
		_ammo_bar.modulate = Color(1.25, 1.1, 1.1, 1)
		_ammo_flash_timer = 0.30


func _queue_pulse(node: Control, delay: float) -> void:
	if delay <= 0.0:
		V.animate(node, false)
	else:
		_delayed.append({"node": node, "time": delay, "pop": false})


func _on_shot_fired(slot_indices: Array) -> void:
	if runtime.is_presenting_cup():
		return
	if _wire_overlay != null and is_instance_valid(_wire_overlay) and _wire_overlay.has_method("pulse_main_fire"):
		_wire_overlay.call("pulse_main_fire")
	if _external_motion_active():
		return
	for i in range(slot_indices.size()):
		var idx := int(slot_indices[i])
		if idx >= 0 and idx < _cup_chips.size():
			_queue_pulse(_cup_chips[idx]["panel"], float(i) * .05)


func _on_hook_triggered(hook_kind: String, payload_slots: Array) -> void:
	if runtime.is_presenting_cup() or _hook_cooldown > 0.0:
		return
	# 多弹丸同一帧命中时合并视觉脉冲。
	_hook_cooldown = .12
	if _wire_overlay != null and is_instance_valid(_wire_overlay) and _wire_overlay.has_method("pulse_trigger"):
		var norm_kind := hook_kind.trim_prefix("on_")
		for edge in _trigger_edges:
			if str(edge.get("kind", "")).trim_prefix("on_") == norm_kind:
				_wire_overlay.call("pulse_trigger", int(edge.get("from_slot", -1)))
	if _external_motion_active():
		return
	var slots: Array = payload_slots.duplicate()
	for i in range(runtime.current_cup.size()):
		var cid := str(runtime.current_cup[i].get("card_id", ""))
		if catalog.item_category(cid) == "hook":
			var ev := str(catalog.get_item(cid).get("params", {}).get("event", ""))
			if ev.trim_prefix("on_") == hook_kind and not slots.has(i):
				slots.append(i)
	slots.sort()
	for i in range(slots.size()):
		var idx := int(slots[i])
		if idx >= 0 and idx < _cup_chips.size():
			_queue_pulse(_cup_chips[idx]["panel"], float(i) * .035)


func _update_energy(p: float) -> void:
	_energy_lines.clear()
	for row in range(2):
		for chip in _logic_chips[row]:
			var c := chip as Control
			var idx := int(c.get_meta("slot_index", -1))
			if idx < 0 or idx >= _cup_chips.size():
				continue
			var src: Control = _cup_chips[idx]["panel"]
			var a := src.get_global_rect().get_center() - _root.global_position
			var b := c.get_global_rect().get_center() - _root.global_position
			var local := clampf((p - float(idx) * .025 - float(row) * .15) / .55, 0.0, 1.0)
			if local > 0.0 and local < 1.0:
				_energy_lines.append({"a": a, "b": b, "t": local, "row": row})
	_energy.queue_redraw()


func _draw_energy() -> void:
	for line in _energy_lines:
		var a: Vector2 = line["a"]
		var b: Vector2 = line["b"]
		var t: float = line["t"]
		var col := V.INK if int(line["row"]) == 0 else V.CRIMSON
		var pts := PackedVector2Array()
		for j in range(13):
			var u := t * float(j) / 12.0
			var c1 := a + Vector2(0, -65)
			var c2 := b + Vector2(0, 65)
			pts.append(a.bezier_interpolate(c1, c2, b, u))
		var alpha := sin(t * PI)
		_energy.draw_polyline(pts, Color(col.r, col.g, col.b, .9 * alpha), 2.0, false)
		var head := pts[pts.size()-1]
		_energy.draw_rect(Rect2(head - Vector2(3, 3), Vector2(6, 6)), Color(col.r, col.g, col.b, alpha))


func _build_backpack_modal() -> void:
	var modal := BackpackModal.new()
	modal.z_index = 30
	_root.add_child(modal)
	modal.build(self)
	_bag_overlay = modal
	_bag_filter_box = modal.filters
	_bag_grid = modal.grid
	_bag_tooltip_panel = modal.detail_panel
	_bag_tooltip_label = modal.detail_description


func hide_all() -> void:
	if backpack_open:
		set_backpack_open(false)
	level_up_open = false
	backpack_open = false
	if _level_up_overlay != null:
		_level_up_overlay.visible = false
	if _bag_overlay != null:
		_bag_overlay.visible = false
	visible = false

func _build_level_up_modal() -> void:
	_level_up_overlay = Control.new()
	_level_up_overlay.name = "LevelUpOverlay"
	_level_up_overlay.anchor_left = 0.0
	_level_up_overlay.anchor_right = 1.0
	_level_up_overlay.anchor_top = 0.0
	_level_up_overlay.anchor_bottom = 1.0
	_level_up_overlay.offset_top = 304.0
	_level_up_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_level_up_overlay.visible = false
	_level_up_overlay.z_index = 30
	_root.add_child(_level_up_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(1.0, 1.0, 1.0, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_level_up_overlay.add_child(dim)

	# Top poster header band (keeps top 10-slot HUD visible above)
	var header := Control.new()
	header.name = "LevelUpPosterHeader"
	header.anchor_left = 0.0
	header.anchor_right = 1.0
	header.offset_top = 0.0
	header.offset_bottom = 172.0
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_level_up_overlay.add_child(header)
	_level_up_header = header

	var hdr_bg := ColorRect.new()
	hdr_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr_bg.color = Color.WHITE
	hdr_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(hdr_bg)

	var top_rule := ColorRect.new()
	top_rule.anchor_left = 0.0
	top_rule.anchor_right = 1.0
	top_rule.offset_top = 0.0
	top_rule.offset_bottom = 2.0
	top_rule.color = Color.BLACK
	top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(top_rule)

	var bot_rule := ColorRect.new()
	bot_rule.anchor_left = 0.0
	bot_rule.anchor_right = 1.0
	bot_rule.anchor_top = 1.0
	bot_rule.anchor_bottom = 1.0
	bot_rule.offset_top = -2.0
	bot_rule.offset_bottom = 0.0
	bot_rule.color = Color.BLACK
	bot_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(bot_rule)

	var header_inner := Control.new()
	header_inner.name = "LevelUpPosterHeaderInner"
	header_inner.size = Vector2(720, 172)
	header_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_inner)
	_level_up_header_inner = header_inner

	# Left "+1" crimson block + bold black "LV"
	var plus_box := ColorRect.new()
	plus_box.position = Vector2(26, 20)
	plus_box.size = Vector2(146, 92)
	plus_box.color = Color("#FF1A38")
	plus_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(plus_box)

	var plus_lbl := Label.new()
	plus_lbl.text = "+1"
	plus_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	plus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(plus_lbl, 66)
	plus_lbl.add_theme_color_override("font_color", Color.WHITE)
	plus_lbl.add_theme_font_override("font", V.bold_font())
	plus_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plus_box.add_child(plus_lbl)

	var lv_big := Label.new()
	lv_big.text = "LV"
	lv_big.position = Vector2(182, 20)
	lv_big.size = Vector2(150, 92)
	lv_big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(lv_big, 66)
	lv_big.add_theme_color_override("font_color", Color.BLACK)
	lv_big.add_theme_font_override("font", V.bold_font())
	lv_big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(lv_big)

	# Right black plaque: "三选一组件" / "LV.xx" / "01 / 03"
	var plaque := ColorRect.new()
	plaque.position = Vector2(510, 20)
	plaque.size = Vector2(184, 92)
	plaque.color = Color.BLACK
	plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(plaque)

	_level_up_title_label = Label.new()
	_level_up_title_label.name = "LevelUpTitle"
	_level_up_title_label.text = "三选一组件"
	_level_up_title_label.position = Vector2(0, 10)
	_level_up_title_label.size = Vector2(184, 38)
	_level_up_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(_level_up_title_label, 25)
	_level_up_title_label.add_theme_color_override("font_color", Color.WHITE)
	_level_up_title_label.add_theme_font_override("font", V.bold_font())
	_level_up_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(_level_up_title_label)

	var p_rule := ColorRect.new()
	p_rule.position = Vector2(12, 52)
	p_rule.size = Vector2(160, 1)
	p_rule.color = Color(1.0, 1.0, 1.0, 0.45)
	p_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(p_rule)

	_level_up_lv_label = Label.new()
	_level_up_lv_label.text = "LV.01"
	_level_up_lv_label.position = Vector2(14, 58)
	_level_up_lv_label.size = Vector2(80, 26)
	UiFont.apply_to_control(_level_up_lv_label, 16)
	_level_up_lv_label.add_theme_color_override("font_color", Color.WHITE)
	_level_up_lv_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(_level_up_lv_label)

	_level_up_count_label = Label.new()
	_level_up_count_label.text = "01 / 03"
	_level_up_count_label.position = Vector2(96, 58)
	_level_up_count_label.size = Vector2(74, 26)
	_level_up_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UiFont.apply_to_control(_level_up_count_label, 14)
	_level_up_count_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	_level_up_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_child(_level_up_count_label)

	# Sub-row: left prompt + right green square "生命已回满"
	var sub_l := Label.new()
	sub_l.text = "选择 1 件组件加入背包"
	sub_l.position = Vector2(26, 130)
	sub_l.size = Vector2(360, 28)
	UiFont.apply_to_control(sub_l, 17)
	sub_l.add_theme_color_override("font_color", Color.BLACK)
	sub_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(sub_l)

	var heal_sq := Panel.new()
	heal_sq.position = Vector2(594, 138)
	heal_sq.size = Vector2(12, 12)
	heal_sq.add_theme_stylebox_override("panel", V.ink_box(Color("#A5FF75"), Color.BLACK, 1, Vector2.ZERO))
	heal_sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(heal_sq)

	var heal_l := Label.new()
	heal_l.text = "生命已回满"
	heal_l.position = Vector2(612, 130)
	heal_l.size = Vector2(96, 28)
	UiFont.apply_to_control(heal_l, 16)
	heal_l.add_theme_color_override("font_color", Color.BLACK)
	heal_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_inner.add_child(heal_l)

	# Staggered 3-ticket card stage
	_level_up_cards_box = Control.new()
	_level_up_cards_box.name = "LevelUpCards"
	_level_up_cards_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_level_up_cards_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_level_up_overlay.add_child(_level_up_cards_box)

	_level_up_slots.clear()
	for _si in range(3):
		var slot := _create_level_up_slot()
		_level_up_slots.append(slot)
		_level_up_cards_box.add_child(slot["card"])

	# Bottom footer detail bar
	var detail_panel := PanelContainer.new()
	detail_panel.anchor_left = 0.0
	detail_panel.anchor_right = 1.0
	detail_panel.anchor_top = 1.0
	detail_panel.anchor_bottom = 1.0
	detail_panel.offset_left = 26.0
	detail_panel.offset_right = -26.0
	detail_panel.offset_top = -90.0
	detail_panel.offset_bottom = -28.0
	var dsb := V.ink_box(Color.WHITE, Color.BLACK, 2, Vector2(14, 10))
	detail_panel.add_theme_stylebox_override("panel", dsb)
	_level_up_overlay.add_child(detail_panel)
	_level_up_detail_panel = detail_panel

	_level_up_detail_label = Label.new()
	_level_up_detail_label.name = "LevelUpDetail"
	_level_up_detail_label.text = "点选卡片加入背包 · 长按查看完整效果"
	_level_up_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_level_up_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_level_up_detail_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(_level_up_detail_label, 17)
	_level_up_detail_label.add_theme_color_override("font_color", Color.BLACK)
	detail_panel.add_child(_level_up_detail_label)


func _create_level_up_slot() -> Dictionary:
	var card := IFLevelUpTicketCard.new()
	card.visible = false
	var slot := {
		"card": card,
		"btn": card.get_hit_button(),
		"icon_rect": card.get_icon_rect(),
		"cid": "",
	}
	card.card_inspected.connect(func(cid: String) -> void:
		if _level_up_detail_label != null and not cid.is_empty() and catalog != null:
			var item := catalog.get_item(cid)
			var rar := catalog.item_rarity(cid)
			_level_up_detail_label.text = "%s（%s · %s） %s" % [
				catalog.item_name(cid),
				str(item.get("category_zh", "")),
				catalog.rarity_name_zh(rar),
				catalog.item_full_desc(cid),
			]
	)
	card.card_pressed.connect(func(cid: String) -> void:
		if cid.is_empty():
			return
		close_level_up_choices()
		level_up_picked.emit(cid)
	)
	return slot


func _level_up_meta_entries(item: Dictionary) -> Array:
	var entries: Array = []
	var cd := float(item.get("cast_delay", 0.0))
	var rt := float(item.get("recharge_time", 0.0))
	if absf(cd) > 0.001:
		entries.append(["施法延迟", "%+.2fs" % cd])
	if absf(rt) > 0.001:
		entries.append(["装填时间", "%+.2fs" % rt])
	var ch: Variant = item.get("charges", null)
	if ch != null:
		entries.append(["次数限制", "%d 次" % int(ch)])
	return entries


func _bind_level_up_slot(slot: Dictionary, cid: String, idx: int = 0, total: int = 3) -> void:
	slot["cid"] = cid
	var item := catalog.get_item(cid)
	var rar := catalog.item_rarity(cid)
	var card: IFLevelUpTicketCard = slot["card"]
	card.bind_item(
		cid,
		rar,
		catalog.item_grid_tag(cid),
		catalog.item_name(cid),
		catalog.item_short_desc(cid),
		_level_up_meta_entries(item),
		idx,
		total
	)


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


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


func _on_palette_changed() -> void:
	## 配色变更：同步静态色并刷新已生成的 HUD / 弹窗样式。
	V.sync_palette()
	if _root != null:
		V.refresh_palette_tree(_root)



func settings_button() -> Button:
	return _settings_btn
