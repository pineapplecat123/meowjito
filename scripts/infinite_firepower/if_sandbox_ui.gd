extends Control
class_name IFSandboxUI

## 新 95 卡无限火力沙盘 UI + 整套交互动效（竖屏底部抽屉 / 横屏右侧停靠双适配）。
## 视觉严格沿用纸感墨线 + 5 档单底色平顶小票 + 1-bit 像素图标；所有动效空闲时自动停用 _process，零性能泄漏。

signal exit_to_normal_requested()
signal return_to_main_menu_requested()
signal slot_add_requested(card_id: String, preferred_slot: int)
signal slot_remove_requested(slot_index: int)
signal slot_swap_requested(from_slot: int, to_slot: int)
signal clear_slots_requested()
signal lock_cup_toggled(locked: bool)
signal random_10_requested()
signal preset_requested(preset_id: String)
signal spawn_mode_requested(mode_id: String)
signal freeze_enemies_toggled(frozen: bool)
signal clear_enemies_requested()
signal reset_dps_requested()
signal drawer_toggled(opened: bool)

const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const RangeRingScript = preload("res://scripts/infinite_firepower/if_sandbox_range_ring.gd")

const SLOT_COUNT := 10
const MAX_FLY_TICKETS := 12
## 触屏拖动超过该距离视为「滑动」而非「点击」，避免滑动列表时误装卡 / 误切分类。
const SCROLL_DRAG_THRESHOLD := 14.0
const SCROLL_TOUCH_DEADZONE := 14

const WHITE := Color("#FFFFFF")
const PAPER := Color("#FCFFFF")
const INK := Color("#000000")
const MUTED := Color("#888888")
const MINT := Color("#90F9E4")
const LIME := Color("#A5FF75")
const CRIMSON := Color("#FF1A38")
const FPS_GREEN := Color("#16A34A")
const FPS_AMBER := Color("#D97706")

const CATEGORIES := [
	{"id": "all", "label": "全部95"},
	{"id": "carrier", "label": "载体"},
	{"id": "host", "label": "宿主"},
	{"id": "hook", "label": "钩子"},
	{"id": "force_kinematics", "label": "运动"},
	{"id": "geometry_expansion", "label": "几何"},
	{"id": "damage_field", "label": "伤害"},
	{"id": "element_status", "label": "元素"},
	{"id": "meta_chaos", "label": "元控"},
]

const DEFAULT_REWORK_23_IDS := [
	"car_lob", "car_sky_drop", "dmg_pull_slam", "geo_spiral", "kin_blink", "kin_wave",
	"host_bounce_target", "host_self_proj", "meta_random_host",
	"hook_spawn", "hook_timer", "hook_pulse", "hook_distance", "hook_hit",
	"hook_land", "hook_bounce", "hook_midpoint", "hook_kill", "hook_expire",
	"hook_reaction", "hook_echo", "hook_proximity", "hook_relay",
]

const RARITY_ZH := {
	"common": "普通",
	"uncommon": "精良",
	"rare": "稀有",
	"epic": "史诗",
	"legendary": "传说",
}

const RARITY_STYLE := {
	"common": {"bg": WHITE, "fg": INK, "border": MUTED, "sub": MUTED, "inv": false},
	"uncommon": {"bg": WHITE, "fg": INK, "border": INK, "sub": MUTED, "inv": false},
	"rare": {"bg": MINT, "fg": INK, "border": INK, "sub": Color("#1E4E46"), "inv": false},
	"epic": {"bg": INK, "fg": WHITE, "border": INK, "sub": Color("#CCCCCC"), "inv": true},
	"legendary": {"bg": CRIMSON, "fg": WHITE, "border": INK, "sub": Color("#FFE0E5"), "inv": true},
}

const SPAWN_BUTTON_DEFS := [
	{"id": "dummy", "label": "木桩", "kind": "mode"},
	{"id": "wave_10", "label": "10怪", "kind": "mode"},
	{"id": "wave_30", "label": "30怪", "kind": "mode"},
	{"id": "wave_80", "label": "80怪", "kind": "mode"},
	{"id": "freeze", "label": "定身", "kind": "toggle"},
	{"id": "clear_enemies", "label": "清怪", "kind": "action"},
	{"id": "reset_dps", "label": "清DPS", "kind": "action"},
]

const PRESET_DEFS := [
	{"id": "single_card", "label": "单卡隔离", "accent": false},
	{"id": "rework_23", "label": "23张重做专页", "accent": true},
	{"id": "stress_00", "label": "极限压力#00", "accent": false},
	{"id": "random_10", "label": "随机10卡", "accent": false},
]

# ---- 外部可读状态 ----
var catalog: InfiniteFirepowerCatalog = null
var slots: Array[String] = []
var cup_locked: bool = false
var enemies_frozen: bool = false
var active_spawn_mode: String = "dummy"
var drawer_open: bool = false
var selected_category: String = "all"
var rework_only: bool = false
var search_query: String = ""
var preferred_slot_index: int = -1
var range_ring: Control = null

var _rework_id_set: Dictionary = {}
var _safe_top: float = 0.0
var _safe_bottom: float = 0.0
var _safe_left: float = 0.0
var _safe_right: float = 0.0

# ---- UI 节点 ----
var _top_panel: PanelContainer
var _fps_label: Label
var _dps_label: Label
var _count_label: Label
var _exit_btn: Button
var _main_menu_btn: Button

var _shaker_panel: PanelContainer
var _slot_cells: Array[Control] = []
var _lock_btn: Button
var _logic_strip: Control
var _logic_label: Label

var _spawn_bar: VBoxContainer
var _spawn_buttons: Dictionary = {} ## id -> Button

var _bottom_actions: HBoxContainer
var _random_fab: Button
var _drawer_fab: Button

var _drawer_panel: PanelContainer
var _drawer_handle: ColorRect
var _drawer_title: Label
var _clear_slots_btn: Button
var _collapse_btn: Button
var _cat_scroll: ScrollContainer
var _cat_bar: Control
var _cat_hbox: HBoxContainer
var _cat_indicator: ColorRect
var _cat_buttons: Dictionary = {} ## cat_id -> Button
var _search_edit: LineEdit
var _search_clear_btn: Button
var _grid_scroll: ScrollContainer
var _card_grid: GridContainer
var _card_cells: Dictionary = {} ## card_id -> SandboxCardCell
var _card_order: Array[String] = []
var _preset_buttons: Dictionary = {} ## preset_id -> Button

var _motion_overlay: Control

# ---- 遥测缓存（避免无变化时重造字符串） ----
var _last_fps_int: int = -999
var _last_dps_bucket: int = -999
var _last_bullets: int = -999
var _last_enemies: int = -999

# ---- 动效状态（零泄漏，全部归零后自动 set_process(false)） ----
var _drawer_pos: float = 0.0
var _drawer_vel: float = 0.0
var _drawer_target: float = 0.0

var _cat_ind_x: float = 0.0
var _cat_ind_w: float = 64.0
var _cat_ind_vx: float = 0.0
var _cat_ind_vw: float = 0.0
var _cat_ind_target_x: float = 0.0
var _cat_ind_target_w: float = 64.0
var _cat_ind_ready: bool = false

var _slot_pulse_t: PackedFloat32Array = PackedFloat32Array()
var _slot_wave_t: PackedFloat32Array = PackedFloat32Array()
var _logic_flash_t: float = 0.0
var _btn_bounces: Dictionary = {} ## Control -> {"t": float, "down": bool}
var _fly_tickets: Array[Dictionary] = []
var _badge_pop_cells: Array[Control] = []

# ---- 触屏滑动 vs 点击判定 ----
var _drag_active: bool = false
var _drag_scroll: ScrollContainer = null
var _drag_start: Vector2 = Vector2.ZERO
var _drag_last: Vector2 = Vector2.ZERO
var _drag_moved: bool = false
## 本次松手属于滑动：紧随其后的 Button.pressed / 卡片点击都不触发（帧末清除）。
var _suppress_click: bool = false


func _init() -> void:
	name = "IFSandboxUI"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slots.resize(SLOT_COUNT)
	for i in range(SLOT_COUNT):
		slots[i] = ""
	_slot_pulse_t.resize(SLOT_COUNT)
	_slot_wave_t.resize(SLOT_COUNT)
	for i in range(SLOT_COUNT):
		_slot_pulse_t[i] = 0.0
		_slot_wave_t[i] = -1.0
	for cid in DEFAULT_REWORK_23_IDS:
		_rework_id_set[cid] = true
	set_process(false)


func _ready() -> void:
	_build_ui()
	resized.connect(_on_resized)
	_layout_all()
	_snap_category_indicator()


func _build_ui() -> void:
	# 0. 最底层：380px 虚线索敌圈（不拦截触摸）
	range_ring = RangeRingScript.new()
	range_ring.name = "SandboxRangeRing"
	add_child(range_ring)

	# 1. 顶部实时数据条
	_top_panel = PanelContainer.new()
	_top_panel.name = "SandboxTopBar"
	_top_panel.add_theme_stylebox_override("panel", _ink_panel_style(PAPER, INK, 2, 10, 6))
	add_child(_top_panel)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	_top_panel.add_child(top_row)

	_fps_label = _make_label("FPS 120", 20, FPS_GREEN)
	_dps_label = _make_label("DPS 0", 20, CRIMSON)
	_count_label = _make_label("弹 0 · 怪 0", 18, INK)
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_fps_label)
	top_row.add_child(_dps_label)
	top_row.add_child(_count_label)

	_exit_btn = _make_button("回正式局", 18, INK, WHITE, INK)
	_exit_btn.name = "ExitSandboxButton"
	_exit_btn.custom_minimum_size = Vector2(108, 36)
	_exit_btn.pressed.connect(func() -> void:
		_trigger_btn_bounce(_exit_btn)
		exit_to_normal_requested.emit()
	)
	top_row.add_child(_exit_btn)

	_main_menu_btn = _make_button("返回主菜单", 18, WHITE, INK, INK)
	_main_menu_btn.name = "ReturnMainMenuButton"
	_main_menu_btn.custom_minimum_size = Vector2(118, 36)
	_main_menu_btn.pressed.connect(func() -> void:
		_trigger_btn_bounce(_main_menu_btn)
		return_to_main_menu_requested.emit()
	)
	top_row.add_child(_main_menu_btn)

	# 2. 10 槽调酒器 + 锁杯 + 白话逻辑流
	_shaker_panel = PanelContainer.new()
	_shaker_panel.name = "SandboxShakerBar"
	_shaker_panel.add_theme_stylebox_override("panel", _ink_panel_style(PAPER, INK, 2, 8, 8))
	add_child(_shaker_panel)

	var shaker_vbox := VBoxContainer.new()
	shaker_vbox.add_theme_constant_override("separation", 6)
	_shaker_panel.add_child(shaker_vbox)

	var slot_row := HBoxContainer.new()
	slot_row.name = "SlotRow"
	slot_row.add_theme_constant_override("separation", 4)
	shaker_vbox.add_child(slot_row)

	_slot_cells.clear()
	for i in range(SLOT_COUNT):
		var cell := SandboxSlotCell.new()
		cell.name = "SandboxSlot_%d" % i
		cell.slot_index = i
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.custom_minimum_size = Vector2(44, 52)
		cell.slot_clicked.connect(_on_slot_clicked)
		cell.slot_dropped.connect(_on_slot_dropped)
		slot_row.add_child(cell)
		_slot_cells.append(cell)

	_lock_btn = _make_button("锁杯", 18, WHITE, INK, INK)
	_lock_btn.name = "LockCupButton"
	_lock_btn.custom_minimum_size = Vector2(76, 52)
	_lock_btn.pressed.connect(_on_lock_pressed)
	slot_row.add_child(_lock_btn)

	_logic_strip = SandboxLogicStrip.new()
	_logic_strip.name = "LogicFlowStrip"
	_logic_strip.custom_minimum_size = Vector2(0, 28)
	shaker_vbox.add_child(_logic_strip)

	_logic_label = _make_label("点击「▲ 调杯」或空槽放入任意卡牌，实时编排开火", 16, INK)
	_logic_label.name = "LogicFlowLabel"
	_logic_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_logic_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_logic_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_logic_strip.add_child(_logic_label)

	# 3. 右侧单手竖排刷怪栏
	_spawn_bar = VBoxContainer.new()
	_spawn_bar.name = "SpawnControlBar"
	_spawn_bar.add_theme_constant_override("separation", 8)
	add_child(_spawn_bar)

	_spawn_buttons.clear()
	for def in SPAWN_BUTTON_DEFS:
		var bid := str(def["id"])
		var btn := _make_button(str(def["label"]), 18, WHITE, INK, INK)
		btn.name = "SpawnBtn_%s" % bid
		btn.custom_minimum_size = Vector2(90, 44)
		btn.button_down.connect(_on_btn_down.bind(btn))
		btn.pressed.connect(_on_spawn_btn_pressed.bind(bid, btn))
		_spawn_bar.add_child(btn)
		_spawn_buttons[bid] = btn
	_refresh_spawn_button_styles()

	# 4. 右下角主操作按钮（随机10卡 + ▲ 调杯）
	_bottom_actions = HBoxContainer.new()
	_bottom_actions.name = "BottomActions"
	_bottom_actions.add_theme_constant_override("separation", 10)
	add_child(_bottom_actions)

	_random_fab = _make_button("随机10卡", 20, WHITE, INK, INK)
	_random_fab.name = "Random10Fab"
	_random_fab.custom_minimum_size = Vector2(126, 52)
	_random_fab.button_down.connect(_on_btn_down.bind(_random_fab))
	_random_fab.pressed.connect(func() -> void:
		_trigger_btn_bounce(_random_fab)
		play_slots_wave_shuffle()
		random_10_requested.emit()
	)
	_bottom_actions.add_child(_random_fab)

	_drawer_fab = _make_button("▲ 调杯", 20, CRIMSON, WHITE, INK)
	_drawer_fab.name = "OpenDrawerFab"
	_drawer_fab.custom_minimum_size = Vector2(132, 52)
	_drawer_fab.button_down.connect(_on_btn_down.bind(_drawer_fab))
	_drawer_fab.pressed.connect(func() -> void:
		_trigger_btn_bounce(_drawer_fab)
		set_drawer_open(true)
	)
	_bottom_actions.add_child(_drawer_fab)

	# 5. 配杯抽屉（竖屏底部抽屉 / 横屏右侧停靠）
	_drawer_panel = PanelContainer.new()
	_drawer_panel.name = "SandboxDrawer"
	# 抽屉底板拦截触摸，避免抽屉区域的滑动 / 点击穿透到底层摇杆与战斗操作
	_drawer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer_panel.add_theme_stylebox_override("panel", _ink_panel_style(PAPER, INK, 3, 10, 8))
	_drawer_panel.visible = false
	add_child(_drawer_panel)

	var drawer_vbox := VBoxContainer.new()
	drawer_vbox.add_theme_constant_override("separation", 8)
	_drawer_panel.add_child(drawer_vbox)

	# 顶部拖拽条
	var handle_wrap := CenterContainer.new()
	handle_wrap.custom_minimum_size = Vector2(0, 8)
	drawer_vbox.add_child(handle_wrap)
	_drawer_handle = ColorRect.new()
	_drawer_handle.custom_minimum_size = Vector2(56, 5)
	_drawer_handle.color = MUTED
	handle_wrap.add_child(_drawer_handle)

	# 抽屉标题栏
	var d_head := HBoxContainer.new()
	d_head.add_theme_constant_override("separation", 8)
	drawer_vbox.add_child(d_head)

	_drawer_title = _make_label("95 卡调酒抽屉（点卡即装·实时生效）", 18, INK)
	_drawer_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	d_head.add_child(_drawer_title)

	_clear_slots_btn = _make_button("清空槽", 16, WHITE, INK, INK)
	_clear_slots_btn.name = "ClearSlotsButton"
	_clear_slots_btn.custom_minimum_size = Vector2(74, 34)
	_clear_slots_btn.pressed.connect(func() -> void:
		_trigger_btn_bounce(_clear_slots_btn)
		play_slots_wave_shuffle()
		clear_slots_requested.emit()
	)
	d_head.add_child(_clear_slots_btn)

	_collapse_btn = _make_button("收起", 16, INK, WHITE, INK)
	_collapse_btn.name = "CollapseDrawerButton"
	_collapse_btn.custom_minimum_size = Vector2(64, 34)
	_collapse_btn.pressed.connect(func() -> void:
		_trigger_btn_bounce(_collapse_btn)
		set_drawer_open(false)
	)
	d_head.add_child(_collapse_btn)

	# 分类胶囊条（带弹性滑块背景）
	_cat_scroll = ScrollContainer.new()
	_cat_scroll.name = "CategoryScroll"
	_cat_scroll.custom_minimum_size = Vector2(0, 38)
	_cat_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_cat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_cat_scroll.scroll_deadzone = SCROLL_TOUCH_DEADZONE
	drawer_vbox.add_child(_cat_scroll)

	_cat_bar = Control.new()
	_cat_bar.name = "CategoryBar"
	_cat_bar.custom_minimum_size = Vector2(0, 36)
	_cat_scroll.add_child(_cat_bar)

	_cat_indicator = ColorRect.new()
	_cat_indicator.name = "CategorySliderIndicator"
	_cat_indicator.color = INK
	_cat_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cat_indicator.position = Vector2(0, 2)
	_cat_indicator.size = Vector2(72, 32)
	_cat_bar.add_child(_cat_indicator)

	_cat_hbox = HBoxContainer.new()
	_cat_hbox.name = "CategoryPillRow"
	_cat_hbox.add_theme_constant_override("separation", 6)
	_cat_hbox.position = Vector2(0, 2)
	_cat_bar.add_child(_cat_hbox)

	_cat_buttons.clear()
	for cdef in CATEGORIES:
		var cid := str(cdef["id"])
		var cbtn := _make_pill_button(str(cdef["label"]), cid == selected_category)
		cbtn.name = "CatPill_%s" % cid
		cbtn.mouse_filter = Control.MOUSE_FILTER_PASS
		cbtn.pressed.connect(_on_category_pressed.bind(cid))
		_cat_hbox.add_child(cbtn)
		_cat_buttons[cid] = cbtn

	# 搜索框
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 6)
	drawer_vbox.add_child(search_row)

	_search_edit = LineEdit.new()
	_search_edit.name = "CardSearchInput"
	_search_edit.placeholder_text = "搜索卡名 / 效果关键词（如：高抛、螺旋、冰霜）"
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.custom_minimum_size = Vector2(0, 36)
	_search_edit.add_theme_stylebox_override("normal", _ink_panel_style(WHITE, MUTED, 2, 8, 4))
	_search_edit.add_theme_stylebox_override("focus", _ink_panel_style(WHITE, INK, 2, 8, 4))
	_search_edit.add_theme_color_override("font_color", INK)
	_search_edit.add_theme_color_override("font_placeholder_color", MUTED)
	UiFont.apply_to_control(_search_edit, 16)
	_search_edit.text_changed.connect(func(txt: String) -> void:
		search_query = txt.strip_edges()
		_search_clear_btn.visible = not search_query.is_empty()
		_apply_card_filters()
	)
	search_row.add_child(_search_edit)

	_search_clear_btn = _make_button("×", 18, WHITE, INK, INK)
	_search_clear_btn.name = "ClearSearchButton"
	_search_clear_btn.custom_minimum_size = Vector2(36, 36)
	_search_clear_btn.visible = false
	_search_clear_btn.pressed.connect(func() -> void:
		set_search_text("")
	)
	search_row.add_child(_search_clear_btn)

	# 95 卡小票网格（可滚动，节点一次性建池复用）
	_grid_scroll = ScrollContainer.new()
	_grid_scroll.name = "CardGridScroll"
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid_scroll.scroll_deadzone = SCROLL_TOUCH_DEADZONE
	_grid_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	drawer_vbox.add_child(_grid_scroll)

	_card_grid = GridContainer.new()
	_card_grid.name = "CardGrid"
	_card_grid.columns = 4
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 8)
	_card_grid.add_theme_constant_override("v_separation", 8)
	_grid_scroll.add_child(_card_grid)

	# 底部 4 个一键预设按钮
	var preset_row := HBoxContainer.new()
	preset_row.name = "PresetBar"
	preset_row.add_theme_constant_override("separation", 6)
	drawer_vbox.add_child(preset_row)

	_preset_buttons.clear()
	for pdef in PRESET_DEFS:
		var pid := str(pdef["id"])
		var is_acc := bool(pdef["accent"])
		var pbtn := _make_button(
			str(pdef["label"]),
			16,
			CRIMSON if is_acc else WHITE,
			WHITE if is_acc else INK,
			INK
		)
		pbtn.name = "PresetBtn_%s" % pid
		pbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pbtn.mouse_filter = Control.MOUSE_FILTER_PASS
		pbtn.custom_minimum_size = Vector2(0, 38)
		pbtn.button_down.connect(_on_btn_down.bind(pbtn))
		pbtn.pressed.connect(_on_preset_pressed.bind(pid, pbtn))
		preset_row.add_child(pbtn)
		_preset_buttons[pid] = pbtn

	# 6. 最顶层：飞卡动效绘制层（不拦截触摸）
	_motion_overlay = SandboxMotionOverlay.new()
	_motion_overlay.name = "SandboxMotionOverlay"
	_motion_overlay.owner_ui = self
	add_child(_motion_overlay)

	_refresh_lock_button_style()


# ---- 公共数据与控制接口 ----

func set_catalog(p_catalog: InfiniteFirepowerCatalog) -> void:
	catalog = p_catalog
	_rebuild_card_pool()
	_apply_card_filters()
	_refresh_slot_visuals()


func set_rework_card_ids(ids: PackedStringArray) -> void:
	_rework_id_set.clear()
	for cid in ids:
		_rework_id_set[cid] = true
	if rework_only:
		_apply_card_filters()


func set_safe_area_insets(top: float, bottom: float, left: float, right: float) -> void:
	_safe_top = maxf(0.0, top)
	_safe_bottom = maxf(0.0, bottom)
	_safe_left = maxf(0.0, left)
	_safe_right = maxf(0.0, right)
	_layout_all()


func set_telemetry(fps: float, dps: float, bullet_count: int, enemy_count: int) -> void:
	var fps_i := maxi(0, int(round(fps)))
	if fps_i != _last_fps_int:
		_last_fps_int = fps_i
		if _fps_label != null:
			_fps_label.text = "FPS %d" % fps_i
			var col := FPS_GREEN if fps_i >= 55 else (FPS_AMBER if fps_i >= 30 else CRIMSON)
			_fps_label.add_theme_color_override("font_color", col)

	var dps_b := int(round(maxf(0.0, dps)))
	if dps_b != _last_dps_bucket:
		_last_dps_bucket = dps_b
		if _dps_label != null:
			_dps_label.text = "DPS %s" % _format_dps(dps)

	if bullet_count != _last_bullets or enemy_count != _last_enemies:
		_last_bullets = bullet_count
		_last_enemies = enemy_count
		if _count_label != null:
			_count_label.text = "弹 %d · 怪 %d" % [maxi(0, bullet_count), maxi(0, enemy_count)]


func set_slots(slot_card_ids: Array, logic_summary: String = "", play_shuffle_fx: bool = false) -> void:
	var prev := slots.duplicate()
	for i in range(SLOT_COUNT):
		slots[i] = str(slot_card_ids[i]) if i < slot_card_ids.size() else ""

	# 检测新增的槽位，触发 Q 弹脉冲与 #1~#10 角标弹出
	var changed_any := false
	for i in range(SLOT_COUNT):
		if slots[i] != prev[i]:
			changed_any = true
			if not slots[i].is_empty() and not play_shuffle_fx:
				_slot_pulse_t[i] = 0.24
				_wake_motion()

	_refresh_slot_visuals()
	_refresh_card_badges(prev)

	if _logic_label != null:
		_logic_label.text = logic_summary if not logic_summary.is_empty() else _build_default_logic_summary()
	if play_shuffle_fx:
		play_slots_wave_shuffle()
	elif changed_any:
		_logic_flash_t = 0.36
		_wake_motion()


func set_cup_locked(locked: bool, play_fx: bool = false) -> void:
	cup_locked = locked
	_refresh_lock_button_style()
	if play_fx:
		play_slots_wave_shuffle()


func set_enemies_frozen(frozen: bool) -> void:
	enemies_frozen = frozen
	_refresh_spawn_button_styles()


func set_active_spawn_mode(mode_id: String) -> void:
	active_spawn_mode = mode_id
	_refresh_spawn_button_styles()


func set_drawer_open(opened: bool, immediate: bool = false) -> void:
	var changed := drawer_open != opened
	drawer_open = opened
	_drawer_target = 1.0 if opened else 0.0
	if _drawer_panel != null:
		_drawer_panel.visible = true
	if immediate:
		_drawer_pos = _drawer_target
		_drawer_vel = 0.0
		_apply_drawer_transform()
	else:
		_wake_motion()
	if opened:
		call_deferred("_snap_category_indicator")
	if changed:
		drawer_toggled.emit(opened)


func set_category(category_id: String, immediate: bool = false) -> void:
	if not _cat_buttons.has(category_id):
		category_id = "all"
	selected_category = category_id
	rework_only = false
	_refresh_category_pill_styles()
	_refresh_preset_styles()
	_apply_card_filters()
	_update_category_indicator_target(immediate)


func set_rework_only(enabled: bool) -> void:
	rework_only = enabled
	_refresh_category_pill_styles()
	_refresh_preset_styles()
	_apply_card_filters()


func set_search_text(query: String) -> void:
	search_query = query.strip_edges()
	if _search_edit != null and _search_edit.text != search_query:
		_search_edit.text = search_query
	if _search_clear_btn != null:
		_search_clear_btn.visible = not search_query.is_empty()
	_apply_card_filters()


func get_visible_card_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for cid in _card_order:
		var cell: Control = _card_cells.get(cid, null)
		if cell != null and cell.visible:
			out.append(cid)
	return out


func play_slots_wave_shuffle() -> void:
	for i in range(SLOT_COUNT):
		# 负值表示延迟起跳，形成从左到右的波浪翻转洗牌
		_slot_wave_t[i] = -float(i) * 0.028
	_logic_flash_t = 0.42
	_wake_motion()


func play_card_fly_to_slot(card_id: String, slot_index: int) -> void:
	if slot_index < 0 or slot_index >= SLOT_COUNT:
		return
	var cell: Control = _card_cells.get(card_id, null)
	var target_slot: Control = _slot_cells[slot_index] if slot_index < _slot_cells.size() else null
	if cell == null or target_slot == null:
		_slot_pulse_t[slot_index] = 0.24
		_wake_motion()
		return
	var from_rect := cell.get_global_rect()
	var to_rect := target_slot.get_global_rect()
	var rarity := "common"
	if catalog != null and catalog.items.has(card_id):
		rarity = str((catalog.items[card_id] as Dictionary).get("rarity", "common"))
	if _fly_tickets.size() >= MAX_FLY_TICKETS:
		_fly_tickets.remove_at(0)
	_fly_tickets.append({
		"card_id": card_id,
		"rarity": rarity,
		"slot": slot_index,
		"from": from_rect,
		"to": to_rect,
		"t": 0.0,
		"dur": 0.24,
	})
	_slot_pulse_t[slot_index] = 0.24
	_wake_motion()


func is_motion_idle() -> bool:
	if absf(_drawer_pos - _drawer_target) > 0.002 or absf(_drawer_vel) > 0.01:
		return false
	if absf(_cat_ind_x - _cat_ind_target_x) > 0.5 or absf(_cat_ind_w - _cat_ind_target_w) > 0.5:
		return false
	if absf(_cat_ind_vx) > 0.5 or absf(_cat_ind_vw) > 0.5:
		return false
	if _logic_flash_t > 0.0 or not _fly_tickets.is_empty() or not _btn_bounces.is_empty() or not _badge_pop_cells.is_empty():
		return false
	for i in range(SLOT_COUNT):
		if _slot_pulse_t[i] > 0.0 or _slot_wave_t[i] > -0.99:
			return false
	return true


# ---- 布局（竖屏底部抽屉 / 横屏右侧停靠双适配） ----

func is_landscape() -> bool:
	return size.x >= size.y and size.x > 0.0


func _on_resized() -> void:
	_layout_all()
	_snap_category_indicator()


func _layout_all() -> void:
	if _top_panel == null:
		return
	var w := size.x if size.x > 0.0 else 720.0
	var h := size.y if size.y > 0.0 else 1280.0
	var pad := 12.0
	var left := _safe_left + pad
	var right := w - _safe_right - pad
	var top := _safe_top + pad
	var bottom := h - _safe_bottom - pad
	var landscape := is_landscape()

	# 横屏打开抽屉时，顶部条和 10 槽退让到左半屏，避免被右侧抽屉遮挡
	var drawer_w := clampf(w * 0.46, 360.0, 560.0) if landscape else (right - left)
	var hud_right := (right - drawer_w - pad) if (landscape and _drawer_pos > 0.05) else right
	var hud_w := maxf(260.0, hud_right - left)

	var top_h := 50.0
	_top_panel.position = Vector2(left, top)
	_top_panel.size = Vector2(hud_w, top_h)

	var shaker_h := 96.0
	_shaker_panel.position = Vector2(left, top + top_h + 6.0)
	_shaker_panel.size = Vector2(hud_w, shaker_h)

	# 右侧单手刷怪栏
	var spawn_w := 92.0
	var spawn_h := float(SPAWN_BUTTON_DEFS.size()) * 52.0
	var spawn_y := top + top_h + shaker_h + 18.0
	_spawn_bar.position = Vector2(right - spawn_w, spawn_y)
	_spawn_bar.size = Vector2(spawn_w, spawn_h)

	# 右下角「随机10卡」「▲ 调杯」
	var fab_w := 268.0
	var fab_h := 52.0
	_bottom_actions.position = Vector2(right - fab_w, bottom - fab_h)
	_bottom_actions.size = Vector2(fab_w, fab_h)

	# 网格列数适配
	if _card_grid != null:
		_card_grid.columns = 3 if landscape else 4

	_apply_drawer_transform()


func _apply_drawer_transform() -> void:
	if _drawer_panel == null:
		return
	var w := size.x if size.x > 0.0 else 720.0
	var h := size.y if size.y > 0.0 else 1280.0
	var pad := 12.0
	var left := _safe_left + pad
	var right := w - _safe_right - pad
	var top := _safe_top + pad
	var bottom := h - _safe_bottom - pad
	var landscape := is_landscape()

	if _drawer_pos <= 0.002 and _drawer_target <= 0.0:
		_drawer_panel.visible = false
	else:
		_drawer_panel.visible = true

	if landscape:
		var dw := clampf(w * 0.46, 360.0, 560.0)
		var dh := maxf(320.0, bottom - top)
		var closed_x := w + 16.0
		var open_x := right - dw
		_drawer_panel.position = Vector2(lerpf(closed_x, open_x, _drawer_pos), top)
		_drawer_panel.size = Vector2(dw, dh)
		if _drawer_handle != null:
			_drawer_handle.visible = false
	else:
		var dw := maxf(280.0, right - left)
		var dh := clampf((bottom - top) * 0.55, 360.0, 740.0)
		var closed_y := h + 16.0
		var open_y := bottom - dh
		_drawer_panel.position = Vector2(left, lerpf(closed_y, open_y, _drawer_pos))
		_drawer_panel.size = Vector2(dw, dh)
		if _drawer_handle != null:
			_drawer_handle.visible = true

	# 抽屉滑出时同步淡出右侧刷怪栏和右下角按钮，避免遮挡与误触
	var hud_alpha := clampf(1.0 - _drawer_pos * 1.6, 0.0, 1.0)
	if _spawn_bar != null:
		_spawn_bar.modulate.a = hud_alpha
		_spawn_bar.visible = hud_alpha > 0.02
	if _bottom_actions != null:
		_bottom_actions.modulate.a = hud_alpha
		_bottom_actions.visible = hud_alpha > 0.02


# ---- 动效步进（可被测试直接调用） ----

func _wake_motion() -> void:
	set_process(true)


func _process(delta: float) -> void:
	step_motion(delta)
	if is_motion_idle():
		set_process(false)


func step_motion(delta: float) -> void:
	var dt := minf(delta, 0.05)

	# 1. 抽屉弹簧滑出/收起
	if absf(_drawer_pos - _drawer_target) > 0.001 or absf(_drawer_vel) > 0.005:
		var force := (_drawer_target - _drawer_pos) * 290.0 - _drawer_vel * 24.0
		_drawer_vel += force * dt
		_drawer_pos += _drawer_vel * dt
		if absf(_drawer_pos - _drawer_target) < 0.002 and absf(_drawer_vel) < 0.01:
			_drawer_pos = _drawer_target
			_drawer_vel = 0.0
		_apply_drawer_transform()

	# 1b. 分类胶囊弹性滑块
	if _cat_ind_ready and (absf(_cat_ind_x - _cat_ind_target_x) > 0.4 or absf(_cat_ind_w - _cat_ind_target_w) > 0.4 or absf(_cat_ind_vx) > 0.4 or absf(_cat_ind_vw) > 0.4):
		_cat_ind_vx += ((_cat_ind_target_x - _cat_ind_x) * 340.0 - _cat_ind_vx * 22.0) * dt
		_cat_ind_x += _cat_ind_vx * dt
		_cat_ind_vw += ((_cat_ind_target_w - _cat_ind_w) * 340.0 - _cat_ind_vw * 22.0) * dt
		_cat_ind_w += _cat_ind_vw * dt
		if absf(_cat_ind_x - _cat_ind_target_x) < 0.5 and absf(_cat_ind_vx) < 0.5:
			_cat_ind_x = _cat_ind_target_x
			_cat_ind_vx = 0.0
		if absf(_cat_ind_w - _cat_ind_target_w) < 0.5 and absf(_cat_ind_vw) < 0.5:
			_cat_ind_w = _cat_ind_target_w
			_cat_ind_vw = 0.0
		if _cat_indicator != null:
			_cat_indicator.position.x = _cat_ind_x
			_cat_indicator.size.x = maxf(24.0, _cat_ind_w)

	# 2. 飞入小票 + 槽位 Q 弹脉冲 + #1~#10 角标弹出
	if not _fly_tickets.is_empty():
		var alive: Array[Dictionary] = []
		for f in _fly_tickets:
			f["t"] = float(f["t"]) + dt
			if float(f["t"]) < float(f["dur"]):
				alive.append(f)
			else:
				var sidx := int(f["slot"])
				if sidx >= 0 and sidx < SLOT_COUNT:
					_slot_pulse_t[sidx] = 0.22
		_fly_tickets = alive
		if _motion_overlay != null:
			_motion_overlay.queue_redraw()

	for i in range(SLOT_COUNT):
		var cell: Control = _slot_cells[i] if i < _slot_cells.size() else null
		var sx := 1.0
		var sy := 1.0
		var hop_y := 0.0
		var flash := 0.0

		if _slot_pulse_t[i] > 0.0:
			_slot_pulse_t[i] = maxf(0.0, _slot_pulse_t[i] - dt)
			var u := 1.0 - (_slot_pulse_t[i] / 0.24)
			var wave := sin(u * PI * 1.5) * exp(-u * 3.2)
			sx *= 1.0 + wave * 0.24
			sy *= 1.0 - wave * 0.14
			flash = maxf(flash, 1.0 - u)

		# 3. 10 槽波浪翻转洗牌
		if _slot_wave_t[i] > -0.99:
			_slot_wave_t[i] += dt
			var wt := _slot_wave_t[i]
			if wt >= 0.0:
				var dur := 0.28
				if wt >= dur:
					_slot_wave_t[i] = -1.0
				else:
					var p := wt / dur
					if p < 0.5:
						sx *= lerpf(1.0, 0.08, p * 2.0)
					else:
						var q := (p - 0.5) * 2.0
						sx *= lerpf(0.08, 1.0, q) + sin(q * PI) * 0.10
					hop_y = -sin(p * PI) * 7.0
					flash = maxf(flash, sin(p * PI) * 0.65)

		if cell != null:
			cell.pivot_offset = cell.size * 0.5
			cell.scale = Vector2(sx, sy)
			cell.set("anim_hop_y", hop_y)
			cell.set("anim_flash", flash)

	if not _badge_pop_cells.is_empty():
		var still_pop: Array[Control] = []
		for c in _badge_pop_cells:
			if is_instance_valid(c) and c.call("step_badge_pop", dt):
				still_pop.append(c)
		_badge_pop_cells = still_pop

	# 3b. 白话逻辑流高亮扫光
	if _logic_flash_t > 0.0:
		_logic_flash_t = maxf(0.0, _logic_flash_t - dt)
		if _logic_strip != null:
			_logic_strip.set("flash_progress", 1.0 - (_logic_flash_t / 0.42))

	# 4. 刷怪 / 预设按钮按压回弹
	if not _btn_bounces.is_empty():
		var done_btns: Array = []
		for b in _btn_bounces.keys():
			if not is_instance_valid(b):
				done_btns.append(b)
				continue
			var st: Dictionary = _btn_bounces[b]
			var ctrl: Control = b as Control
			ctrl.pivot_offset = ctrl.size * 0.5
			if bool(st["down"]):
				ctrl.scale = ctrl.scale.lerp(Vector2(0.92, 0.92), minf(1.0, dt * 26.0))
			else:
				st["t"] = float(st["t"]) + dt
				var u := float(st["t"]) / 0.22
				if u >= 1.0:
					ctrl.scale = Vector2.ONE
					done_btns.append(b)
				else:
					var s := 1.0 + sin(u * PI * 1.35) * 0.10 * (1.0 - u)
					ctrl.scale = Vector2(s, s)
		for b in done_btns:
			_btn_bounces.erase(b)


# ---- 内部构建与交互 ----

func _rebuild_card_pool() -> void:
	if _card_grid == null:
		return
	for ch in _card_grid.get_children():
		ch.queue_free()
	_card_cells.clear()
	_card_order.clear()
	if catalog == null:
		return
	for cid in catalog.item_order:
		var item_d: Dictionary = catalog.items.get(cid, {})
		if item_d.is_empty():
			continue
		var cell := SandboxCardCell.new()
		cell.name = "CardCell_%s" % cid
		cell.setup(item_d)
		cell.owner_ui = self
		cell.card_clicked.connect(_on_card_cell_clicked)
		_card_grid.add_child(cell)
		_card_cells[cid] = cell
		_card_order.append(cid)


func _apply_card_filters() -> void:
	var q := search_query.to_lower()
	for cid in _card_order:
		var cell: Control = _card_cells.get(cid, null)
		if cell == null:
			continue
		var d: Dictionary = catalog.items.get(cid, {}) if catalog != null else {}
		var ok := true
		if rework_only:
			ok = _rework_id_set.has(cid)
		elif selected_category != "all":
			ok = str(d.get("category", "")) == selected_category
		if ok and not q.is_empty():
			var hay := "%s %s %s %s %s %s" % [
				cid,
				str(d.get("name", "")),
				str(d.get("short_desc", "")),
				str(d.get("full_desc", "")),
				str(d.get("grid_tag", "")),
				str(d.get("category_zh", "")),
			]
			ok = hay.to_lower().find(q) != -1
		cell.visible = ok


func _refresh_slot_visuals() -> void:
	for i in range(SLOT_COUNT):
		if i >= _slot_cells.size():
			break
		var cid := slots[i]
		var d: Dictionary = catalog.items.get(cid, {}) if (catalog != null and not cid.is_empty()) else {}
		_slot_cells[i].call("set_card", cid, d, i == preferred_slot_index)


func _refresh_card_badges(prev_slots: Array[String]) -> void:
	var by_card: Dictionary = {} ## card_id -> Array[int] (1-based)
	for i in range(SLOT_COUNT):
		var cid := slots[i]
		if cid.is_empty():
			continue
		if not by_card.has(cid):
			by_card[cid] = []
		(by_card[cid] as Array).append(i + 1)

	var prev_counts: Dictionary = {}
	for cid in prev_slots:
		if not cid.is_empty():
			prev_counts[cid] = int(prev_counts.get(cid, 0)) + 1

	for cid in _card_order:
		var cell: Control = _card_cells.get(cid, null)
		if cell == null:
			continue
		var nums: Array = by_card.get(cid, [])
		var popped := nums.size() > int(prev_counts.get(cid, 0))
		cell.call("set_slot_numbers", nums, popped)
		if popped and not _badge_pop_cells.has(cell):
			_badge_pop_cells.append(cell)
			_wake_motion()


func _build_default_logic_summary() -> String:
	var names: Array[String] = []
	for cid in slots:
		if cid.is_empty():
			continue
		if catalog != null and catalog.items.has(cid):
			names.append(str((catalog.items[cid] as Dictionary).get("name", cid)))
		else:
			names.append(cid)
	if names.is_empty():
		return "空杯（点击「▲ 调杯」或空槽放入任意卡牌）"
	return " → ".join(names)


func _predict_next_slot() -> int:
	if preferred_slot_index >= 0 and preferred_slot_index < SLOT_COUNT:
		return preferred_slot_index
	for i in range(SLOT_COUNT):
		if slots[i].is_empty():
			return i
	return SLOT_COUNT - 1


func _on_card_cell_clicked(card_id: String) -> void:
	var target := _predict_next_slot()
	play_card_fly_to_slot(card_id, target)
	var pref := preferred_slot_index
	preferred_slot_index = -1
	slot_add_requested.emit(card_id, pref)


func _on_slot_clicked(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= SLOT_COUNT:
		return
	if slots[slot_idx].is_empty():
		preferred_slot_index = slot_idx
		_refresh_slot_visuals()
		set_drawer_open(true)
	else:
		_slot_pulse_t[slot_idx] = 0.20
		_wake_motion()
		slot_remove_requested.emit(slot_idx)


func _on_slot_dropped(from_idx: int, to_idx: int) -> void:
	if from_idx == to_idx or from_idx < 0 or to_idx < 0 or from_idx >= SLOT_COUNT or to_idx >= SLOT_COUNT:
		return
	_slot_pulse_t[from_idx] = 0.22
	_slot_pulse_t[to_idx] = 0.22
	_wake_motion()
	slot_swap_requested.emit(from_idx, to_idx)


func _on_lock_pressed() -> void:
	_trigger_btn_bounce(_lock_btn)
	cup_locked = not cup_locked
	_refresh_lock_button_style()
	play_slots_wave_shuffle()
	lock_cup_toggled.emit(cup_locked)


func _on_spawn_btn_pressed(bid: String, btn: Button) -> void:
	_trigger_btn_bounce(btn)
	match bid:
		"dummy", "wave_10", "wave_30", "wave_80":
			active_spawn_mode = bid
			_refresh_spawn_button_styles()
			spawn_mode_requested.emit(bid)
		"freeze":
			enemies_frozen = not enemies_frozen
			_refresh_spawn_button_styles()
			freeze_enemies_toggled.emit(enemies_frozen)
		"clear_enemies":
			clear_enemies_requested.emit()
		"reset_dps":
			reset_dps_requested.emit()


func _on_category_pressed(cat_id: String) -> void:
	if _suppress_click:
		return
	# 点任意分类（含「全部」95 总览）都会退出 23 重做专页筛选
	set_category(cat_id, false)


func _on_preset_pressed(preset_id: String, btn: Button) -> void:
	if _suppress_click:
		return
	_trigger_btn_bounce(btn)
	if preset_id == "rework_23":
		# 筛选切换由控制器统一处理（再次点击切回 95 总览），避免 UI 与控制器各翻一次互相抵消
		if not drawer_open:
			set_drawer_open(true)
	else:
		play_slots_wave_shuffle()
	preset_requested.emit(preset_id)


# ---- 触屏滑动处理 ----

func is_scroll_dragging() -> bool:
	return _drag_active and _drag_moved


func should_suppress_click() -> bool:
	return _suppress_click or is_scroll_dragging()


func _scroll_under(pos: Vector2) -> ScrollContainer:
	if not drawer_open or _drawer_panel == null or not _drawer_panel.visible:
		return null
	if _grid_scroll != null and _grid_scroll.is_visible_in_tree() and _grid_scroll.get_global_rect().has_point(pos):
		return _grid_scroll
	if _cat_scroll != null and _cat_scroll.is_visible_in_tree() and _cat_scroll.get_global_rect().has_point(pos):
		return _cat_scroll
	return null


func _begin_drag(pos: Vector2) -> void:
	_drag_scroll = _scroll_under(pos)
	_drag_active = _drag_scroll != null
	_drag_start = pos
	_drag_last = pos
	_drag_moved = false
	_suppress_click = false


func _update_drag(pos: Vector2) -> void:
	if not _drag_active or _drag_scroll == null or not is_instance_valid(_drag_scroll):
		return
	var delta := pos - _drag_last
	_drag_last = pos
	if not _drag_moved and _drag_start.distance_to(pos) > SCROLL_DRAG_THRESHOLD:
		_drag_moved = true
	if not _drag_moved:
		return
	# 已判定为滑动：拦下后续拖动事件，避免引擎 ScrollContainer 自身的触屏拖动再滚一遍（双重滚动），
	# 也避免底层控件继续响应。
	get_viewport().set_input_as_handled()
	if _drag_scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		_drag_scroll.scroll_vertical -= int(round(delta.y))
	if _drag_scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		_drag_scroll.scroll_horizontal -= int(round(delta.x))


func _end_drag() -> void:
	if _drag_active and _drag_moved:
		_suppress_click = true
		# Button.pressed / 卡片松手点击在本次事件的 GUI 阶段触发，帧末再清除这个标记
		_clear_suppress_deferred()
	_drag_active = false
	_drag_scroll = null
	_drag_moved = false


func _clear_suppress_deferred() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_suppress_click = false


func _input(event: InputEvent) -> void:
	# 只处理鼠标事件流：Android 默认 emulate_mouse_from_touch=true，触屏会同时产生鼠标事件；
	# 若关闭了模拟，则改用原生触屏事件，避免同一次滑动被处理两遍。
	var use_touch := not Input.emulate_mouse_from_touch
	if not use_touch:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_begin_drag(mb.position)
			else:
				_end_drag()
		elif event is InputEventMouseMotion and _drag_active:
			var mm := event as InputEventMouseMotion
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
				_update_drag(mm.position)
	else:
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			if st.index != 0:
				return
			if st.pressed:
				_begin_drag(st.position)
			else:
				_end_drag()
		elif event is InputEventScreenDrag and _drag_active:
			var sd := event as InputEventScreenDrag
			if sd.index == 0:
				_update_drag(sd.position)


func _on_btn_down(btn: Button) -> void:
	_btn_bounces[btn] = {"t": 0.0, "down": true}
	_wake_motion()


func _trigger_btn_bounce(btn: Button) -> void:
	_btn_bounces[btn] = {"t": 0.0, "down": false}
	_wake_motion()


func _snap_category_indicator() -> void:
	_update_category_indicator_target(true)


func _update_category_indicator_target(immediate: bool) -> void:
	var btn: Button = _cat_buttons.get(selected_category, null)
	if btn == null or _cat_indicator == null:
		return
	var tx := btn.position.x
	var tw := maxf(48.0, btn.size.x)
	_cat_ind_target_x = tx
	_cat_ind_target_w = tw
	if immediate or not _cat_ind_ready:
		_cat_ind_x = tx
		_cat_ind_w = tw
		_cat_ind_vx = 0.0
		_cat_ind_vw = 0.0
		_cat_indicator.position.x = tx
		_cat_indicator.size.x = tw
		_cat_ind_ready = true
	else:
		_wake_motion()
	if _cat_bar != null and _cat_hbox != null:
		_cat_bar.custom_minimum_size.x = maxf(320.0, _cat_hbox.get_combined_minimum_size().x + 8.0)


func _refresh_lock_button_style() -> void:
	if _lock_btn == null:
		return
	_lock_btn.text = "已锁杯" if cup_locked else "锁杯"
	var bg := CRIMSON if cup_locked else WHITE
	var fg := WHITE if cup_locked else INK
	_style_button(_lock_btn, bg, fg, INK)


func _refresh_spawn_button_styles() -> void:
	for def in SPAWN_BUTTON_DEFS:
		var bid := str(def["id"])
		var btn: Button = _spawn_buttons.get(bid, null)
		if btn == null:
			continue
		var active := false
		if str(def["kind"]) == "mode":
			active = (bid == active_spawn_mode)
		elif bid == "freeze":
			active = enemies_frozen
		_style_button(btn, INK if active else WHITE, WHITE if active else INK, INK)


func _refresh_category_pill_styles() -> void:
	for cid in _cat_buttons.keys():
		var btn: Button = _cat_buttons[cid]
		var active: bool = (cid == selected_category) and not rework_only
		btn.add_theme_color_override("font_color", WHITE if active else INK)
		btn.add_theme_color_override("font_hover_color", WHITE if active else INK)
		btn.add_theme_color_override("font_pressed_color", WHITE if active else INK)


func _refresh_preset_styles() -> void:
	var rbtn: Button = _preset_buttons.get("rework_23", null)
	if rbtn != null:
		_style_button(rbtn, INK if rework_only else CRIMSON, WHITE, INK)
		rbtn.text = "返回全部95" if rework_only else "23张重做专页"


# ---- 样式工具 ----

static func _format_dps(dps: float) -> String:
	var v := maxf(0.0, dps)
	if v >= 1000000.0:
		return "%.1fM" % (v / 1000000.0)
	if v >= 1000.0:
		return "%.1fk" % (v / 1000.0)
	return str(int(round(v)))


static func _ink_panel_style(bg: Color, border: Color, bw: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(0)
	s.anti_aliasing = false
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


static func _make_label(txt: String, font_size: int, col: Color) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.add_theme_color_override("font_color", col)
	UiFont.apply_to_control(lb, font_size)
	return lb


static func _style_button(btn: Button, bg: Color, fg: Color, border: Color) -> void:
	var n := _ink_panel_style(bg, border, 2, 8, 4)
	var h := _ink_panel_style(bg.lerp(INK, 0.08) if bg.get_luminance() > 0.5 else bg.lightened(0.12), border, 2, 8, 4)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_stylebox_override("focus", n)
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)


static func _make_button(txt: String, font_size: int, bg: Color, fg: Color, border: Color) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.focus_mode = Control.FOCUS_NONE
	_style_button(btn, bg, fg, border)
	UiFont.apply_to_control(btn, font_size)
	return btn


static func _make_pill_button(txt: String, active: bool) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(58, 32)
	var empty := _ink_panel_style(Color(0, 0, 0, 0), INK, 2, 10, 2)
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	btn.add_theme_stylebox_override("focus", empty)
	btn.add_theme_color_override("font_color", WHITE if active else INK)
	btn.add_theme_color_override("font_hover_color", WHITE if active else INK)
	btn.add_theme_color_override("font_pressed_color", WHITE if active else INK)
	UiFont.apply_to_control(btn, 16)
	return btn


# ---- 内部轻量子控件 ----

class SandboxSlotCell extends Control:
	signal slot_clicked(slot_idx: int)
	signal slot_dropped(from_idx: int, to_idx: int)

	var slot_index: int = 0
	var card_id: String = ""
	var rarity: String = "common"
	var icon_tex: Texture2D = null
	var highlighted: bool = false
	var anim_hop_y: float = 0.0:
		set(v):
			if not is_equal_approx(anim_hop_y, v):
				anim_hop_y = v
				queue_redraw()
	var anim_flash: float = 0.0:
		set(v):
			if not is_equal_approx(anim_flash, v):
				anim_flash = v
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func set_card(cid: String, item_d: Dictionary, is_highlighted: bool) -> void:
		card_id = cid
		highlighted = is_highlighted
		if cid.is_empty():
			rarity = "common"
			icon_tex = null
		else:
			rarity = str(item_d.get("rarity", "common"))
			var st: Dictionary = IFSandboxUI.RARITY_STYLE.get(rarity, IFSandboxUI.RARITY_STYLE["common"])
			icon_tex = ItemIconLibrary.get_icon(cid, bool(st["inv"]))
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			slot_clicked.emit(slot_index)

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if card_id.is_empty():
			return null
		var preview := ColorRect.new()
		preview.color = IFSandboxUI.CRIMSON
		preview.custom_minimum_size = Vector2(36, 36)
		set_drag_preview(preview)
		return {"type": "sandbox_slot", "from": slot_index}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return typeof(data) == TYPE_DICTIONARY and str(data.get("type", "")) == "sandbox_slot"

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		if typeof(data) == TYPE_DICTIONARY:
			slot_dropped.emit(int(data.get("from", -1)), slot_index)

	func _draw() -> void:
		var r := Rect2(Vector2(0.0, anim_hop_y), size)
		if card_id.is_empty():
			var bg := Color("#FFF4F5") if highlighted else IFSandboxUI.WHITE
			var bc := IFSandboxUI.CRIMSON if highlighted else IFSandboxUI.MUTED
			draw_rect(r, bg, true)
			draw_rect(r, bc, false, 2.0, false)
			var c := r.get_center()
			draw_line(c + Vector2(-6, 0), c + Vector2(6, 0), bc, 2.0, false)
			draw_line(c + Vector2(0, -6), c + Vector2(0, 6), bc, 2.0, false)
			return

		var st: Dictionary = IFSandboxUI.RARITY_STYLE.get(rarity, IFSandboxUI.RARITY_STYLE["common"])
		var bg_col: Color = st["bg"]
		var border_col: Color = IFSandboxUI.CRIMSON if anim_flash > 0.2 else st["border"]
		draw_rect(r, bg_col, true)
		draw_rect(r, border_col, false, 2.0, false)
		if rarity == "legendary":
			draw_rect(r.grow(-2.5), IFSandboxUI.WHITE, false, 1.5, false)
		if icon_tex != null:
			var ir := ItemIconLibrary.icon_rect_in(r, icon_tex, 0.16)
			draw_texture_rect(icon_tex, ir, false)
		if anim_flash > 0.02:
			draw_rect(r, Color(1.0, 0.102, 0.22, anim_flash * 0.35), true)


class SandboxCardCell extends Control:
	signal card_clicked(cid: String)

	var card_id: String = ""
	var card_name: String = ""
	var rarity: String = "common"
	var rarity_label: String = "普通"
	var icon_tex: Texture2D = null
	var slot_badge_text: String = ""
	var _badge_pop_t: float = 0.0
	var _pressed: bool = false

	## 所属沙盘 UI（用于查询本次触摸是否为滑动）
	var owner_ui: Control = null
	var _press_pos: Vector2 = Vector2.ZERO
	var _press_inside: bool = false
	var _drag_dist: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(124, 126)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# PASS：不挡住抽屉底板；滑动由 IFSandboxUI 统一处理
		mouse_filter = Control.MOUSE_FILTER_PASS
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func setup(item_d: Dictionary) -> void:
		card_id = str(item_d.get("id", ""))
		card_name = str(item_d.get("name", card_id))
		rarity = str(item_d.get("rarity", "common"))
		rarity_label = str(IFSandboxUI.RARITY_ZH.get(rarity, "普通"))
		var st: Dictionary = IFSandboxUI.RARITY_STYLE.get(rarity, IFSandboxUI.RARITY_STYLE["common"])
		icon_tex = ItemIconLibrary.get_icon(card_id, bool(st["inv"]))
		queue_redraw()

	func set_slot_numbers(nums: Array, trigger_pop: bool) -> void:
		if nums.is_empty():
			slot_badge_text = ""
		elif nums.size() <= 2:
			var parts: Array[String] = []
			for n in nums:
				parts.append("#%d" % int(n))
			slot_badge_text = ",".join(parts)
		else:
			slot_badge_text = "#%d×%d" % [int(nums[0]), nums.size()]
		if trigger_pop and not slot_badge_text.is_empty():
			_badge_pop_t = 0.24
		queue_redraw()

	func step_badge_pop(dt: float) -> bool:
		if _badge_pop_t <= 0.0:
			return false
		_badge_pop_t = maxf(0.0, _badge_pop_t - dt)
		queue_redraw()
		return _badge_pop_t > 0.0

	func _gui_input(event: InputEvent) -> void:
		# 改为「松手且几乎没移动」才算点击：手指按在卡上滑动列表时不再误装卡。
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_pressed = true
				_press_inside = true
				_press_pos = mb.position
				_drag_dist = 0.0
				queue_redraw()
			else:
				var was_pressed := _press_inside
				_pressed = false
				_press_inside = false
				queue_redraw()
				if not was_pressed:
					return
				if _drag_dist > IFSandboxUI.SCROLL_DRAG_THRESHOLD:
					return
				if not Rect2(Vector2.ZERO, size).grow(IFSandboxUI.SCROLL_TOUCH_DEADZONE).has_point(mb.position):
					return
				if owner_ui != null and is_instance_valid(owner_ui) and owner_ui.has_method("should_suppress_click") and bool(owner_ui.call("should_suppress_click")):
					return
				card_clicked.emit(card_id)
		elif event is InputEventMouseMotion and _press_inside:
			var mm := event as InputEventMouseMotion
			_drag_dist = maxf(_drag_dist, _press_pos.distance_to(mm.position))
		elif event is InputEventScreenDrag and _press_inside:
			var sd := event as InputEventScreenDrag
			_drag_dist = maxf(_drag_dist, _press_pos.distance_to(sd.position))

	func _draw() -> void:
		var st: Dictionary = IFSandboxUI.RARITY_STYLE.get(rarity, IFSandboxUI.RARITY_STYLE["common"])
		var r := Rect2(Vector2(0, 2 if _pressed else 0), size - Vector2(3, 3))
		# 2px 硬墨线底影
		draw_rect(Rect2(r.position + Vector2(3, 3), r.size), IFSandboxUI.INK, true)
		draw_rect(r, st["bg"], true)
		draw_rect(r, st["border"], false, 2.0, false)
		if rarity == "legendary":
			draw_rect(r.grow(-3.0), IFSandboxUI.WHITE, false, 1.5, false)

		# 1-bit 像素图标
		var icon_area := Rect2(r.position.x + 8.0, r.position.y + 8.0, r.size.x - 16.0, r.size.y * 0.52)
		if icon_tex != null:
			var ir := ItemIconLibrary.icon_rect_in(icon_area, icon_tex, 0.08)
			draw_texture_rect(icon_tex, ir, false)

		# 卡名 + 稀有度
		var font := ThemeDB.fallback_font
		var fg: Color = st["fg"]
		var sub: Color = st["sub"]
		draw_string(font, Vector2(r.position.x + 4.0, r.position.y + r.size.y - 26.0), card_name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8.0, 16, fg)
		draw_string(font, Vector2(r.position.x + 4.0, r.position.y + r.size.y - 8.0), rarity_label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8.0, 13, sub)

		# 右上角 #1~#10 荧光绿角标（带弹出缩放）
		if not slot_badge_text.is_empty():
			var s := 1.0
			if _badge_pop_t > 0.0:
				var u := 1.0 - (_badge_pop_t / 0.24)
				s = clampf(sin(u * PI * 0.85) * 1.28, 0.2, 1.28) if u < 0.65 else lerpf(1.22, 1.0, (u - 0.65) / 0.35)
			var bw := maxf(32.0, float(slot_badge_text.length()) * 11.0 + 10.0) * s
			var bh := 22.0 * s
			var br := Rect2(r.end.x - bw - 3.0, r.position.y - 3.0, bw, bh)
			draw_rect(br, IFSandboxUI.LIME, true)
			draw_rect(br, IFSandboxUI.INK, false, 2.0, false)
			draw_string(font, Vector2(br.position.x, br.end.y - 5.0), slot_badge_text, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 14, IFSandboxUI.INK)


class SandboxLogicStrip extends Control:
	var flash_progress: float = 1.0:
		set(v):
			flash_progress = clampf(v, 0.0, 1.0)
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if flash_progress >= 0.99:
			return
		var sweep_x := size.x * flash_progress
		var w := maxf(48.0, size.x * 0.28)
		var alpha := sin(flash_progress * PI) * 0.35
		draw_rect(Rect2(sweep_x - w * 0.5, 0.0, w, size.y), Color(0.647, 1.0, 0.459, alpha), true)


class SandboxMotionOverlay extends Control:
	var owner_ui: IFSandboxUI = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 40
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		if owner_ui == null or owner_ui._fly_tickets.is_empty():
			return
		var inv_xform := get_global_transform().affine_inverse()
		for f in owner_ui._fly_tickets:
			var u := clampf(float(f["t"]) / maxf(0.001, float(f["dur"])), 0.0, 1.0)
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			var fr: Rect2 = f["from"]
			var tr: Rect2 = f["to"]
			var p0 := inv_xform * fr.get_center()
			var p2 := inv_xform * tr.get_center()
			var p1 := (p0 + p2) * 0.5 + Vector2(0.0, -72.0)
			var pos := p0.lerp(p1, ease_u).lerp(p1.lerp(p2, ease_u), ease_u)
			var sz := fr.size.lerp(tr.size, ease_u) * (1.0 + sin(u * PI) * 0.14)
			var rect := Rect2(pos - sz * 0.5, sz)
			var rar := str(f.get("rarity", "common"))
			var st: Dictionary = IFSandboxUI.RARITY_STYLE.get(rar, IFSandboxUI.RARITY_STYLE["common"])
			draw_rect(rect, st["bg"], true)
			draw_rect(rect, IFSandboxUI.INK, false, 2.0, false)
			var tex := ItemIconLibrary.get_icon(str(f.get("card_id", "")), bool(st["inv"]))
			if tex != null:
				draw_texture_rect(tex, ItemIconLibrary.icon_rect_in(rect, tex, 0.16), false)
