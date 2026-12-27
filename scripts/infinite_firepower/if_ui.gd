extends CanvasLayer
class_name InfiniteFirepowerUI

## 无限火力专属 UI：竖屏优先顶部产物 HUD、两段式换杯、无限背包与升级三选一。

signal level_up_picked(card_id: String)
signal backpack_toggled(open: bool)
signal sandbox_requested()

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
var _logic_rows: Array[Control] = []
var _logic_containers: Array[HBoxContainer] = []
var _logic_chips: Array = [[], []]
var _hook_holder: HBoxContainer
var _waiting_labels: Array[Label] = []
var _energy: Control
var _energy_lines: Array[Dictionary] = []
var _ding: Label
var _bag_btn: Button
var _sandbox_btn: Button
var _toast_label: Label
var _toast_timer: float = 0.0
var _bound_key: String = ""
var _shake_time: float = 0.0
var _hook_cooldown: float = 0.0
var _delayed: Array[Dictionary] = []
var _hud_motion: Node = null
var _standalone_paused: bool = false

var _level_up_overlay: Control
var _level_up_title_label: Label
var _level_up_cards_box: HBoxContainer
var _level_up_slots: Array[Dictionary] = []
var _level_up_detail_label: Label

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
	_build_all()
	runtime.cup_load_started.connect(_on_cup_load_started)
	runtime.ingredient_tossed.connect(_on_ingredient_tossed)
	runtime.cup_shake_started.connect(_on_cup_shake_started)
	runtime.cup_shaken.connect(_on_cup_shaken)
	runtime.shot_fired.connect(_on_shot_fired)
	runtime.hook_triggered.connect(_on_hook_triggered)
	_attach_external_motion()
	_refresh_cup_strip([])


# ---- Cylinder 动效组件使用的公开节点接口 ----
func get_slot_chips() -> Array:
	var out: Array = []
	for s in _cup_chips:
		out.append(s["panel"])
	return out

func get_slot_strip() -> HBoxContainer:
	return _cup_strip

func get_logic_row_nodes() -> Array:
	return [_logic_rows[0], _logic_rows[1]] if _logic_rows.size() == 2 else []

func get_logic_row_chips(row: int) -> Array:
	if row < 0 or row >= _logic_chips.size():
		return []
	return (_logic_chips[row] as Array).duplicate()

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
	var motion_path := ""
	for candidate in [V.MOTION_PATH, "res://scripts/ui/if_hud_motion.gd"]:
		if ResourceLoader.exists(str(candidate)):
			motion_path = str(candidate)
			break
	if motion_path.is_empty():
		return
	var scr: Variant = load(motion_path)
	if not (scr is Script) or not (scr as Script).can_instantiate():
		return
	var obj: Variant = (scr as Script).new()
	if not (obj is Node):
		return
	_hud_motion = obj
	_hud_motion.name = "IFHudMotion"
	_root.add_child(_hud_motion)
	if _hud_motion is Control:
		(_hud_motion as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		(_hud_motion as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.move_child(_hud_motion, 1)

	var bound := false
	if _hud_motion.has_method("bind_controls"):
		_rebind_external_motion()
		for sig in ["ingredient_tossed", "cup_shake_started", "cup_shaken", "shot_fired", "hook_triggered"]:
			runtime.connect(str(sig), _forward_external_motion.bind(str(sig)))
		return

	for m in (scr as Script).get_script_method_list():
		var method := str(m.get("name", ""))
		if method not in ["bind", "bind_ui", "setup", "attach", "bind_hud"]:
			continue
		var args: Array = m.get("args", [])
		var required := args.size() - (m.get("default_args", []) as Array).size()
		if args.size() >= 1 and required <= 1:
			var first := str((args[0] as Dictionary).get("name", ""))
			if first in ["slots", "slot_chips", "slot_strip", "slots_control", "slot_nodes"]:
				continue
			_hud_motion.call(method, self)
			bound = true
			break
		elif args.size() == 2:
			_hud_motion.call(method, _cup_strip, get_logic_row_nodes())
			bound = true
			break
		elif args.size() == 3:
			_hud_motion.call(method, _cup_strip, _logic_rows[0], _logic_rows[1])
			bound = true
			break
	if not bound:
		push_warning("IFHudMotion: 未找到可用的绑定方法，请实现 bind(ui)")

	var mapping := {
		"cup_load_started": ["on_cup_load_started", "_on_cup_load_started"],
		"ingredient_tossed": ["on_ingredient_tossed", "_on_ingredient_tossed"],
		"cup_shake_started": ["on_cup_shake_started", "_on_cup_shake_started"],
		"cup_shaken": ["on_cup_shaken", "_on_cup_shaken"],
		"shot_fired": ["on_shot_fired", "_on_shot_fired"],
		"hook_triggered": ["on_hook_triggered", "_on_hook_triggered"],
	}
	for sig in mapping:
		for method in mapping[sig]:
			if _hud_motion.has_method(str(method)):
				var cb := Callable(_hud_motion, str(method))
				if not runtime.is_connected(str(sig), cb):
					runtime.connect(str(sig), cb)
				break


func _rebind_external_motion() -> void:
	if not _external_motion_active():
		return
	_hud_motion.call("bind_controls", get_slot_chips(),
		[get_logic_row_chips(0), get_logic_row_chips(1)],
		_shaker_icon, _cocktail_label, _ammo_bar, null)


func _forward_external_motion(...args: Array) -> void:
	if not _external_motion_active() or args.is_empty():
		return
	var sig := str(args.pop_back())
	_rebind_external_motion()
	if sig == "cup_shake_started":
		if _hud_motion.has_method("play_shake_flow"):
			_hud_motion.set("shake_duration", runtime.SHAKE_DURATION)
			_hud_motion.call("play_shake_flow", get_slot_chips(),
				[get_logic_row_chips(0), get_logic_row_chips(1)],
				_shaker_icon, null, _ammo_bar)
		return
	if sig == "cup_shaken":
		# 摇晃光流已在开始摇杯时播放；完成时只同步酒名。
		return
	var method := "_on_" + sig
	if _hud_motion.has_method(method):
		_hud_motion.callv(method, args)


func _external_motion_active() -> bool:
	return _hud_motion != null and is_instance_valid(_hud_motion)


func _process(delta: float) -> void:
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
		if _external_motion_active():
			var ext_p := clampf((runtime._presentation_time - runtime.get_shake_start_time()) / runtime.SHAKE_DURATION, 0.0, 1.0)
			_set_logic_visibility(ext_p >= 0.25, ext_p >= 0.55)
		else:
			_shaker_icon.rotation = deg_to_rad(24.0) * cos(_shake_time * TAU * 5.0)
			var total := runtime.get_shake_start_time()
			var elapsed := runtime._presentation_time - total
			var p := clampf(elapsed / runtime.SHAKE_DURATION, 0.0, 1.0)
			_logic_rows[0].modulate.a = lerpf(0.35, 1.0, clampf((p - 0.25) / 0.30, 0.0, 1.0))
			_logic_rows[1].modulate.a = lerpf(0.35, 1.0, clampf((p - 0.55) / 0.30, 0.0, 1.0))
			_set_logic_visibility(p >= 0.25, p >= 0.55)
			_update_energy(p)
	elif _shaker_icon != null and not _external_motion_active():
		_shaker_icon.rotation = 0.0


func show_toast(msg: String, duration: float = 2.4) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = duration
	_position_toast()


func refresh_hud(level: int, xp: int, xp_next: int, hp: float, max_hp: float, kills: int, alive_enemies: int, executed_slots: Array = []) -> void:
	if _xp_label != null:
		_xp_label.text = "Lv.%d" % level
		_xp_label.tooltip_text = "经验 %d / %d" % [xp, maxi(1, xp_next)]
	if _xp_bar_fill != null:
		_xp_bar_fill.set("value", clampf(float(xp) / float(maxi(1, xp_next)), 0.0, 1.0))
	if _hp_label != null:
		_hp_label.text = "%d" % int(ceil(maxf(0.0, hp)))
		_hp_label.tooltip_text = "生命 %d/%d" % [int(ceil(maxf(0.0, hp))), int(ceil(maxf(1.0, max_hp)))]
	if _hp_bar != null:
		_hp_bar.set("value", clampf(hp / maxf(1.0, max_hp), 0.0, 1.0))
	if _stats_label != null:
		_stats_label.text = "击杀 %d" % kills
		_stats_label.tooltip_text = "敌人 %d" % alive_enemies
	if _bag_btn != null and runtime != null:
		_bag_btn.text = "背包 %d" % runtime.backpack_count()
	_refresh_cup_strip(executed_slots)


func open_level_up_choices(level: int, choices: Array[String]) -> void:
	current_choices = choices.duplicate()
	level_up_open = true
	if _level_up_overlay != null:
		_level_up_overlay.visible = true
		_root.move_child(_level_up_overlay, -1)
	if _level_up_title_label != null:
		_level_up_title_label.text = "升级！Lv.%d（生命已回满）— 三选一" % level
	if _level_up_detail_label != null:
		_level_up_detail_label.text = "悬停或长按卡牌查看完整效果与冷却修正"
	# 复用预分配的 3 张卡牌槽位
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
	_root.resized.connect(_layout_hud)
	_layout_hud()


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
	var ss := V.box(Color(.071, .086, .133, .86), Color(1,1,1,.15), 1, 22, Vector2(16, 10))
	ss.shadow_color = Color(.04,.055,.094,.28)
	ss.shadow_size = 10
	status.add_theme_stylebox_override("panel", ss)
	_hud.add_child(status)

	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(info)

	var lv := PanelContainer.new()
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_theme_stylebox_override("panel", V.box(Color.html("#ffc454"), Color.TRANSPARENT, 0, 18, Vector2(12, 2)))
	_xp_label = V.label("Lv.1", 21, Color.html("#241608"), true)
	_xp_label.name = "XpLabel"
	lv.add_child(_xp_label)
	info.add_child(lv)

	var heart := V.Icon.new("heart")
	heart.custom_minimum_size = Vector2(25, 25)
	heart.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(heart)
	_hp_label = V.label("100", 21, Color.html("#f6eaea"), true)
	_hp_label.name = "HpLabel"
	info.add_child(_hp_label)
	_hp_bar = V.Bar.new("#ff5d73", "#ff8b6a")
	_hp_bar.custom_minimum_size = Vector2(54, 12)
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(_hp_bar)

	_stats_label = V.label("击杀 0", 20, Color.html("#d6e2f5"), true)
	_stats_label.name = "KillsLabel"
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_stats_label)

	_bag_btn = V.button("背包 0", 20, true)
	_bag_btn.name = "InfiniteBagButton"
	_bag_btn.custom_minimum_size = Vector2(100, 46)
	_bag_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bag_btn.pressed.connect(toggle_backpack)
	info.add_child(_bag_btn)

	_sandbox_btn = V.button("沙盘", 20)
	_sandbox_btn.name = "InfiniteSandboxButton"
	_sandbox_btn.custom_minimum_size = Vector2(70, 46)
	_sandbox_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sandbox_btn.pressed.connect(func() -> void: sandbox_requested.emit())
	info.add_child(_sandbox_btn)

	_xp_bar_fill = V.Bar.new("#56d6ff", "#7c8cff")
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
	var cs := V.box(Color(.082, .102, .157, .93), Color(1, .84, .58, .36), 2, 28, Vector2(18, 16))
	cs.shadow_color = Color(.04,.055,.094,.40)
	cs.shadow_size = 16
	_cup_panel.add_theme_stylebox_override("panel", cs)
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

	_cocktail_label = V.label("", 25, Color.html("#fff6e5"), true)
	_cocktail_label.name = "CocktailNameLabel"
	_cocktail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cocktail_label.clip_text = true
	title.add_child(_cocktail_label)

	_cup_index_label = V.label("第 1 杯", 19, Color.html("#ffd479"), true)
	_cup_index_label.name = "CupIndexLabel"
	title.add_child(_cup_index_label)

	_cup_progress_label = V.label("剩余 8/8 发 · 6.0s", 19, Color.html("#e4e8f2"))
	_cup_progress_label.name = "CupProgressLabel"
	_cup_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title.add_child(_cup_progress_label)

	_ammo_bar = V.Bar.new("#ff8f5c", "#ffd166")
	_ammo_bar.name = "AmmoBar"
	_ammo_bar.custom_minimum_size.y = 10
	mid.add_child(_ammo_bar)

	# 保留旧摘要节点，供已有调试与兼容代码读取。
	_product_summary_label = V.label("产物：直线弹", 16)
	_product_summary_label.name = "ProductSummaryLabel"
	_product_summary_label.visible = false
	cup.add_child(_product_summary_label)

	var flow := VBoxContainer.new()
	flow.name = "LogicFlow"
	flow.add_theme_constant_override("separation", 10)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup.add_child(flow)

	for row in range(2):
		var line := HBoxContainer.new()
		line.name = "LogicRow%d" % (row + 1)
		line.custom_minimum_size.y = 62
		line.add_theme_constant_override("separation", 6)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flow.add_child(line)
		_logic_rows.append(line)
		if row == 1:
			_hook_holder = HBoxContainer.new()
			_hook_holder.name = "HookHolder"
			_hook_holder.alignment = BoxContainer.ALIGNMENT_CENTER
			_hook_holder.add_theme_constant_override("separation", 3)
			_hook_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line.add_child(_hook_holder)
		var seg := PanelContainer.new()
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := V.box(Color(.306,.682,1,.10), Color(.447,.776,1,.34), 1, 17, Vector2(10,9))
		if row == 1:
			sb = V.box(Color(1,.298,.518,.10), Color(1,.533,.690,.36), 1, 17, Vector2(10,9))
		seg.add_theme_stylebox_override("panel", sb)
		line.add_child(seg)
		var stack := Control.new()
		stack.custom_minimum_size.y = 42
		stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg.add_child(stack)
		var chips := HBoxContainer.new()
		chips.name = "Chips"
		chips.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		chips.add_theme_constant_override("separation", 8)
		chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(chips)
		_logic_containers.append(chips)
		chips.resized.connect(_layout_logic_row.bind(row))
		var wait := V.label("等待原料入杯…" if row == 0 else "等待串联触发效果…", 19, Color.html("#9aa8c4"))
		wait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wait.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wait.visible = false
		stack.add_child(wait)
		_waiting_labels.append(wait)

	_cup_strip = HBoxContainer.new()
	_cup_strip.name = "CupStrip"
	_cup_strip.custom_minimum_size.y = 44
	_cup_strip.add_theme_constant_override("separation", 5)
	_cup_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

	_ding = V.label("叮!", 23, Color.html("#ffe799"), true)
	_ding.name = "DingLabel"
	_ding.add_theme_color_override("font_outline_color", Color.html("#2b1600"))
	_ding.add_theme_constant_override("outline_size", 5)
	_ding.visible = false
	_root.add_child(_ding)

	_toast_label = V.label("", 24, Color.html("#FFD24A"), true)
	_toast_label.name = "ToastLabel"
	_toast_label.anchor_left = .05
	_toast_label.anchor_right = .95
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_color_override("font_outline_color", Color(.04,.05,.09,.95))
	_toast_label.add_theme_constant_override("outline_size", 6)
	_toast_label.visible = false
	_root.add_child(_toast_label)


func _mount_chip(holder: Control, chip: Control) -> void:
	chip.custom_minimum_size = Vector2.ZERO
	chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	V.ignore_mouse(chip)
	holder.add_child(chip)


func _layout_hud() -> void:
	if _hud == null or _root == null:
		return
	var sz := _root.size
	var side := 18.0
	if sz.x > sz.y:
		side = maxf(18.0, (sz.x - minf(sz.x - 36.0, 1000.0)) * .5)
	_hud.offset_left = side
	_hud.offset_right = -side
	_hud.offset_top = 24.0 if sz.y >= sz.x else 10.0
	_hud.offset_bottom = _hud.offset_top + _hud.get_combined_minimum_size().y
	_position_toast()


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
		_cup_progress_label.text = "剩余 %d/%d 发 · %.1fs" % [
			runtime.cup_shots_remaining(), runtime.cup_shots_max, runtime.cup_time_remaining()]
		_ammo_bar.set("value", float(runtime.cup_shots_remaining()) / float(maxi(1, runtime.cup_shots_max)))


func _refresh_cup_strip(_executed_slots: Array) -> void:
	if _cup_strip == null or catalog == null or runtime == null:
		return
	var prod: Dictionary = runtime.current_product
	_product_summary_label.text = str(prod.get("summary", "产物：直线弹"))
	_refresh_cup_progress()
	var ids: Array[String] = []
	for s in runtime.current_cup:
		ids.append(str(s.get("card_id", "")))
	var key := "%d|%s|%s" % [runtime.total_cups_drawn, ",".join(ids), str(prod.get("signature", ""))]
	if key != _bound_key:
		_bound_key = key
		_build_logic(prod)
		for i in range(10):
			var show := i < runtime.current_cup.size()
			if runtime.presentation_phase == "tossing" and i >= runtime.tossed_count:
				show = false
			_set_slot(i, ids[i] if show else "")
	if not runtime.is_presenting_cup():
		var nm := runtime.get_cocktail_name()
		if _cocktail_label.text != nm and not _title_transitioning:
			_set_cocktail_text(nm)
	_cup_index_label.text = Namer.cup_label(runtime.get_cup_index())


var _title_transitioning: bool = false
var _title_tween: Tween

func _set_cocktail_text(text: String) -> void:
	_cocktail_label.text = text
	var width := _cocktail_label.size.x
	if width <= 0:
		width = 270.0
	V.fit_label(_cocktail_label, width, 25, 16)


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


func _build_logic(prod: Dictionary) -> void:
	for ctn in _logic_containers:
		V.clear(ctn)
	V.clear(_hook_holder)
	_logic_chips = [[], []]
	var primary: Array[String] = []
	var hooks: Array[Dictionary] = []
	for seg in prod.get("segments", []):
		var carrier := str(seg.get("carrier", ""))
		if not carrier.is_empty() and not primary.has(carrier):
			primary.append(carrier)
		for m in seg.get("modifiers", []):
			if not primary.has(str(m)):
				primary.append(str(m))
		for h in seg.get("hooks", []):
			hooks.append(h)

	_add_logic_cards(0, primary, 8)
	var secondary: Array[String] = []
	if not hooks.is_empty():
		var branch := V.Icon.new("branch")
		branch.custom_minimum_size = Vector2(24, 32)
		branch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hook_holder.add_child(branch)
		var first: Dictionary = hooks[0]
		var hid := str(first.get("hook_id", ""))
		var hook_slots := runtime.slots_for_cards([hid])
		var hd := V.item_data(catalog, hid, {"slot_index": int(hook_slots[0]) if not hook_slots.is_empty() else -1})
		var hook_name := catalog.item_name(hid)
		if hid in ["hook_hit", "hook_kill", "hook_land"]:
			hd["display_text"] = Namer.short_name(catalog, hid) + "时"
		else:
			hd["display_text"] = Namer.short_name(catalog, hid)
		hd["full_name"] = hook_name
		var hc := V.make_chip(hd, "logic")
		hc.custom_minimum_size = Vector2(100, 44)
		hc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		V.ignore_mouse(hc)
		_hook_holder.add_child(hc)
		(_logic_chips[1] as Array).append(hc)

		for hi in range(hooks.size()):
			var h: Dictionary = hooks[hi]
			if hi > 0 and not secondary.has(str(h.get("hook_id", ""))):
				secondary.append(str(h.get("hook_id", "")))
			var host := str(h.get("host_selector", ""))
			if not host.is_empty() and not secondary.has(host):
				secondary.append(host)
			for p in h.get("payload", []):
				if not secondary.has(str(p)):
					secondary.append(str(p))
	_hook_holder.visible = not hooks.is_empty()
	_add_logic_cards(1, secondary, 6 if not hooks.is_empty() else 8)
	if hooks.is_empty():
		var none := V.label("无触发效果 · 全部原料参与主射击", 18, Color.html("#9aa8c4"))
		none.name = "NoHookLabel"
		_logic_containers[1].add_child(none)
	elif secondary.is_empty():
		var none2 := V.label("无附加效果", 18, Color.html("#9aa8c4"))
		none2.name = "NoHookLabel"
		_logic_containers[1].add_child(none2)

	if runtime.is_presenting_cup():
		_set_logic_visibility(false, false)
	else:
		_set_logic_visibility(true, true)


func _add_logic_cards(row: int, cards: Array[String], limit: int) -> void:
	var shown := cards.size()
	var overflow := 0
	if shown > limit:
		shown = limit - 1
		overflow = cards.size() - shown
	var container := _logic_containers[row]
	for i in range(shown):
		var cid := cards[i]
		var slots := runtime.slots_for_cards([cid])
		var d := V.item_data(catalog, cid, {"slot_index": int(slots[0]) if not slots.is_empty() else -1})
		if d.is_empty():
			continue
		if cards.size() <= 4:
			match cid:
				"car_linear": d["display_text"] = "直线弹"
				"elem_fire": d["display_text"] = "火·灼烧"
				"elem_ice": d["display_text"] = "冰·霜冻"
				"dmg_shockwave": d["display_text"] = "冲击波"
				"host_hit_enemy": d["display_text"] = "附着敌"
		var chip := V.make_chip(d, "logic")
		var external_width := 0.0
		if not (chip is V.FallbackChip):
			external_width = chip.custom_minimum_size.x
		var txt := str(d.get("display_text", d.get("short_name", "")))
		var desired := maxf(76.0, V.bold_font().get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 28.0)
		if str(d.get("visual_type", "")) == "hook":
			desired += 16.0
		desired = maxf(desired, external_width)
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(desired, 42)
		holder.size_flags_horizontal = Control.SIZE_FILL
		holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.set_meta("desired_width", desired)
		container.add_child(holder)
		_mount_chip(holder, chip)
		(_logic_chips[row] as Array).append(chip)
	if overflow > 0:
		var more := V.label("+%d" % overflow, 20, Color.html("#d6e2f5"), true)
		more.custom_minimum_size.x = 42
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var rest: Array[String] = []
		for i in range(shown, cards.size()):
			rest.append(catalog.item_name(cards[i]))
		more.tooltip_text = "、".join(rest)
		_logic_containers[row].add_child(more)
	_layout_logic_row(row)


func _layout_logic_row(row: int) -> void:
	var container := _logic_containers[row]
	var holders: Array[Control] = []
	var total := 0.0
	var extra := 0.0
	var count := 0
	for ch in container.get_children():
		count += 1
		if ch.has_meta("desired_width"):
			holders.append(ch as Control)
			total += float(ch.get_meta("desired_width"))
		else:
			extra += (ch as Control).get_combined_minimum_size().x
	if holders.is_empty():
		return
	var available := container.size.x - extra - float(maxi(0, count - 1)) * 8.0
	if container.size.x <= 0.0:
		available = (500.0 if row == 1 else 620.0) - extra - float(maxi(0, count - 1)) * 8.0
	var ratio := minf(1.0, maxf(1.0, available) / maxf(1.0, total))
	for h in holders:
		var w := floorf(float(h.get_meta("desired_width")) * ratio)
		if not is_equal_approx(h.custom_minimum_size.x, w):
			h.custom_minimum_size.x = w


func _set_logic_visibility(first: bool, second: bool) -> void:
	var vals := [first, second]
	for row in range(2):
		_logic_containers[row].visible = vals[row]
		if row == 1:
			_hook_holder.modulate.a = 1.0 if second else 0.0
			_hook_holder.visible = second and _hook_holder.get_child_count() > 0
		_waiting_labels[row].visible = not vals[row]


func _on_cup_load_started(_cup_index: int) -> void:
	_delayed.clear()
	_energy_lines.clear()
	if _energy != null:
		_energy.queue_redraw()
	_bound_key = ""
	_shake_time = 0.0
	if _title_tween != null and _title_tween.is_valid():
		_title_tween.kill()
	_title_transitioning = false
	_cocktail_label.modulate = Color.WHITE
	for slot in _cup_chips:
		slot["bound"] = false
	for row in _logic_rows:
		row.modulate.a = 1.0
	_ding.visible = false
	_refresh_cup_strip([])
	if runtime.is_presenting_cup():
		_set_cocktail_text("装填原料中…")
		_cocktail_label.modulate = Color(.75,.80,.90,1)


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
	_cocktail_label.modulate = Color(1, .88, .55, 1)


func _on_cup_shaken(_product: Dictionary, cocktail_name: String, cup_index: int) -> void:
	_cup_index_label.text = Namer.cup_label(cup_index)
	for i in range(10):
		_set_slot(i, str(runtime.current_cup[i].get("card_id", "")) if i < runtime.current_cup.size() else "")
	_set_logic_visibility(true, true)
	for row in _logic_rows:
		row.modulate.a = 1.0
	_energy_lines.clear()
	if _energy != null:
		_energy.queue_redraw()
	_shaker_icon.rotation = 0.0
	_refresh_cup_progress()
	if not runtime.animated_transitions:
		_set_cocktail_text(cocktail_name)
		_cocktail_label.modulate = Color.WHITE
		return

	# 标题严格串行：旧文字淡出后，才替换并淡入新酒名。
	_title_transitioning = true
	if _title_tween != null and _title_tween.is_valid():
		_title_tween.kill()
	_title_tween = create_tween()
	_title_tween.tween_property(_cocktail_label, "modulate:a", 0.0, .08)
	_title_tween.tween_callback(func() -> void:
		_set_cocktail_text(cocktail_name)
		_cocktail_label.modulate = Color(1.0, .88, .52, 0.0)
	)
	_title_tween.tween_interval(.02)
	_title_tween.tween_property(_cocktail_label, "modulate:a", 1.0, .14)
	_title_tween.tween_property(_cocktail_label, "modulate", Color.WHITE, .25)
	_title_tween.tween_callback(func() -> void: _title_transitioning = false)

	if not _external_motion_active():
		_ding.position = _shaker_icon.global_position - _root.global_position + Vector2(8, -30)
		_ding.visible = true
		_ding.modulate.a = 1.0
		var dt := create_tween()
		dt.tween_interval(.25)
		dt.tween_property(_ding, "modulate:a", 0.0, .25)
		dt.tween_callback(func() -> void: _ding.visible = false)
		_ammo_bar.modulate = Color(1.6, 1.4, .9, 1)
		var at := create_tween()
		at.tween_property(_ammo_bar, "modulate", Color.WHITE, .30)


func _queue_pulse(node: Control, delay: float) -> void:
	if delay <= 0.0:
		V.animate(node, false)
	else:
		_delayed.append({"node": node, "time": delay, "pop": false})


func _on_shot_fired(slot_indices: Array) -> void:
	if runtime.is_presenting_cup() or _external_motion_active():
		return
	var row: Array = _logic_chips[0]
	for i in range(row.size()):
		_queue_pulse(row[i], float(i) * .055)
	for i in range(slot_indices.size()):
		var idx := int(slot_indices[i])
		if idx >= 0 and idx < _cup_chips.size():
			_queue_pulse(_cup_chips[idx]["panel"], float(i) * .05)


func _on_hook_triggered(hook_kind: String, payload_slots: Array) -> void:
	if runtime.is_presenting_cup() or _external_motion_active() or _hook_cooldown > 0.0:
		return
	# 多弹丸同一帧命中时合并视觉脉冲。
	_hook_cooldown = .12
	var row: Array = _logic_chips[1]
	for i in range(row.size()):
		_queue_pulse(row[i], float(i) * .035)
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
		var col := Color.html("#65efff") if int(line["row"]) == 0 else Color.html("#ffd45c")
		var pts := PackedVector2Array()
		for j in range(13):
			var u := t * float(j) / 12.0
			var c1 := a + Vector2(0, -65)
			var c2 := b + Vector2(0, 65)
			pts.append(a.bezier_interpolate(c1, c2, b, u))
		var alpha := sin(t * PI)
		_energy.draw_polyline(pts, Color(col.r, col.g, col.b, .25 * alpha), 8.0, true)
		_energy.draw_polyline(pts, Color(col.r, col.g, col.b, .9 * alpha), 2.5, true)
		_energy.draw_circle(pts[pts.size()-1], 4.0, Color(1,1,1,alpha))


func _build_backpack_modal() -> void:
	var modal := BackpackModal.new()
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
