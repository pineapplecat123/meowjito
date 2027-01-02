extends Node2D

## 两段式异步主入口 + 主菜单零缝衔接：
## 1) 零重型 preload / 零 CombatRun & HotPatcher & BootLoadingOverlay & MainMenuUI 编译期强引用；
## 2) 首帧挂载 9KB 图标墙 BootLoadingOverlay，后台分帧加载资源与挂起态 CombatRun + 3D 预热；
## 3) 满足最短顺滑展示时长（>= 1.1s）后保留 BootLoadingOverlay 继续平滑滚动，零缝叠入 MainMenuUI；
## 4) 主菜单支持「无限模式」「沙盒模式（自动展开 95 卡抽屉）」「设置（layer 37 浮于主菜单之上）」与「返回主菜单」完整闭环。

signal boot_stage_changed(stage: String)
signal boot_completed
signal _combat_run_rebuilt

const HOT_PATCHER_SCRIPT_PATH := "res://scripts/core/hot_patcher.gd"
const BOOT_OVERLAY_SCRIPT_PATH := "res://scripts/ui/boot_loading_overlay.gd"
const MAIN_MENU_SCRIPT_PATH := "res://scripts/ui/main_menu_ui.gd"
const COMBAT_RUN_SCRIPT_PATH := "res://scripts/combat/combat_run.gd"
const PRELOAD_RESOURCE_PATHS: PackedStringArray = [
	"res://assets/fonts/NotoSansSC-UI.ttf",
	"res://assets/ground/tile_wild_floor.png",
	"res://assets/characters/parts/shaker.png",
	"res://assets/icons/items/ink/meta_chaos_dice.png",
	"res://assets/ui/main_menu/cat_hero_sticker.png",
	"res://assets/ui/main_menu/title_meowjito_sticker.png",
	"res://shaders/floor_base.gdshader",
	"res://shaders/cloud_ground_tiles.gdshader",
	"res://shaders/enemy_sprite_flash.gdshader",
	"res://scripts/visuals/cloud_ground.gd",
	"res://scripts/combat/cat_visual.gd",
	"res://scripts/ui/settings_ui.gd",
	"res://scripts/ui/main_menu_ui.gd",
	"res://scripts/visuals/perspective_stage_3d.gd",
	"res://scripts/infinite_firepower/if_ui.gd",
	"res://scripts/combat/combat_run.gd",
]

const INTRO_SMOOTH_FRAMES := 3
const WARMUP_RENDER_FRAMES := 2
const MIN_SHOWCASE_SECONDS := 1.1

const SETTINGS_LAYER_IN_GAME := 30
const SETTINGS_LAYER_MAIN_MENU := 37

## 无头测试兼容：存量无头测试会在 add_child(main) 后立刻同步找 CombatRun；
## 异步启动与主菜单单测置为 true 即可完整走两段式异步加载 + 主菜单流程。
static var force_async_boot_in_headless: bool = false
## 测试可覆写最短展示时长（< 0 使用默认 MIN_SHOWCASE_SECONDS = 1.1s）
static var min_showcase_seconds_override: float = -1.0

var boot_ready: bool = false
var boot_stage: String = "init"
var boot_loader: CanvasLayer = null
var main_menu: CanvasLayer = null
var combat_run: Node = null
var hot_patcher: Node = null
var _preloaded_resources: Array[Resource] = []
var _patch_mounted: bool = false
var _on_main_menu: bool = false
var _rebuilding_combat_run: bool = false
var _settings_closed_cb: Callable = Callable()


func _ready() -> void:
	GameSettings.apply_frame_rate_cap()
	if not _should_use_async_boot():
		_boot_sync_headless()
		return
	_start_async_boot()


static func _is_headless_display() -> bool:
	return DisplayServer.get_name().to_lower().contains("headless")


func _should_use_async_boot() -> bool:
	if force_async_boot_in_headless:
		return true
	return not _is_headless_display()


func _effective_min_showcase_seconds() -> float:
	if min_showcase_seconds_override >= 0.0:
		return min_showcase_seconds_override
	return MIN_SHOWCASE_SECONDS


func _set_stage(stage: String) -> void:
	boot_stage = stage
	boot_stage_changed.emit(stage)


static func _did_mount_local_patch(mount_result: Variant) -> bool:
	if mount_result is Dictionary:
		return bool((mount_result as Dictionary).get("mounted", false))
	if mount_result is bool:
		return mount_result
	return false


func _boot_sync_headless() -> void:
	_set_stage("sync_headless")
	var hp_script := ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH) as Script
	_patch_mounted = false
	if hp_script != null and bool(hp_script.call("is_hot_patch_platform")):
		_patch_mounted = _did_mount_local_patch(hp_script.call("mount_local_patch_if_valid"))
		if _patch_mounted:
			hp_script = ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH, "", ResourceLoader.CACHE_MODE_REPLACE) as Script

	var run_script := ResourceLoader.load(COMBAT_RUN_SCRIPT_PATH) as Script
	if run_script != null:
		combat_run = run_script.new()
		combat_run.name = "CombatRun"
		add_child(combat_run)

	if hp_script != null:
		hot_patcher = hp_script.new()
		add_child(hot_patcher)

	boot_ready = true
	_set_stage("completed")
	boot_completed.emit()


func _start_async_boot() -> void:
	# 阶段 0：先同步挂载本地有效热更包（仅数毫秒），确保 BootLoadingOverlay / MainMenuUI 及后续资源优先命中热更覆盖
	_set_stage("mount_patch")
	var hp_script := ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH) as Script
	_patch_mounted = false
	if hp_script != null and bool(hp_script.call("is_hot_patch_platform")):
		_patch_mounted = _did_mount_local_patch(hp_script.call("mount_local_patch_if_valid"))
		if _patch_mounted:
			hp_script = ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH, "", ResourceLoader.CACHE_MODE_REPLACE) as Script

	# 阶段 1：动态加载 BootLoadingOverlay（无编译期强引用，可吃热更）并秒出 -20° 95 图标滚动墙
	_set_stage("overlay_intro")
	var cache_mode := ResourceLoader.CACHE_MODE_REPLACE if _patch_mounted else ResourceLoader.CACHE_MODE_REUSE
	var overlay_script := ResourceLoader.load(BOOT_OVERLAY_SCRIPT_PATH, "", cache_mode) as Script
	if overlay_script != null:
		boot_loader = overlay_script.new() as CanvasLayer
		add_child(boot_loader)
	for _i in range(INTRO_SMOOTH_FRAMES):
		await get_tree().process_frame
		if not _is_alive():
			return

	# 阶段 2B：后台线程（Web 端分帧切片）加载字体、贴纸、3D 场景、UI 与战斗主脚本
	_set_stage("preload_resources")
	await _preload_resources_async(PRELOAD_RESOURCE_PATHS)
	if not _is_alive():
		return

	# 阶段 2C：分帧实例化挂起态 CombatRun + 挂载 HotPatcher，避免单帧卡顿
	_set_stage("instantiate_slices")
	await _spawn_suspended_combat_run_async()
	if not _is_alive():
		return

	if hp_script != null:
		hot_patcher = hp_script.new()
		add_child(hot_patcher)
		await get_tree().process_frame
		if not _is_alive():
			return

	# 阶段 2D：在加载页遮罩背后完成 3D 场景 / shader 首帧预热
	_set_stage("warmup_render")
	for _i in range(WARMUP_RENDER_FRAMES):
		await get_tree().process_frame
		if not _is_alive():
			return

	# 阶段 3：最短丝滑展示时长兜底，避免快设备一闪而过看不到滚动动效
	_set_stage("showcase_hold")
	var min_sec := _effective_min_showcase_seconds()
	while is_instance_valid(boot_loader) and float(boot_loader.call("get_elapsed_time")) < min_sec:
		await get_tree().process_frame
		if not _is_alive():
			return

	# 阶段 4：零缝衔接主菜单 —— 保留 BootLoadingOverlay 继续平滑滚动，叠入动态加载的 MainMenuUI
	_set_stage("main_menu")
	var menu_script := ResourceLoader.load(MAIN_MENU_SCRIPT_PATH, "", cache_mode) as Script
	if menu_script != null:
		main_menu = menu_script.new() as CanvasLayer
		main_menu.connect("start_infinite_requested", _on_start_infinite_requested)
		main_menu.connect("start_sandbox_requested", _on_start_sandbox_requested)
		main_menu.connect("open_settings_requested", _on_open_settings_requested)
		add_child(main_menu)
	_on_main_menu = true
	_preloaded_resources.clear()
	boot_ready = true
	_set_stage("completed")
	boot_completed.emit()


func _spawn_suspended_combat_run_async() -> void:
	_rebuilding_combat_run = true
	var run_script := ResourceLoader.load(COMBAT_RUN_SCRIPT_PATH) as Script
	if run_script != null:
		var run_node: Node = run_script.new()
		run_node.name = "CombatRun"
		run_node.set("defer_boot_slices", true)
		if run_node.has_signal("return_to_main_menu_requested"):
			run_node.connect("return_to_main_menu_requested", _on_return_to_main_menu_requested)
		combat_run = run_node
		add_child(run_node)
		await run_node.call("run_deferred_boot_slices")
		if not _is_alive():
			_rebuilding_combat_run = false
			return
		var sui: CanvasLayer = run_node.get("settings_ui") as CanvasLayer
		if sui != null and _on_main_menu:
			sui.call("set_floating_button_visible", false)
			sui.call("set_return_to_main_menu_visible", false)
	_rebuilding_combat_run = false
	_combat_run_rebuilt.emit()


func _ensure_combat_run_ready() -> bool:
	if _rebuilding_combat_run:
		await _combat_run_rebuilt
		if not _is_alive():
			return false
	if combat_run == null or not is_instance_valid(combat_run):
		await _spawn_suspended_combat_run_async()
		if not _is_alive():
			return false
	return combat_run != null and is_instance_valid(combat_run)


func _restore_in_game_settings_ui() -> void:
	if combat_run == null or not is_instance_valid(combat_run):
		return
	var sui: CanvasLayer = combat_run.get("settings_ui") as CanvasLayer
	if sui == null or not is_instance_valid(sui):
		return
	if _settings_closed_cb.is_valid() and sui.is_connected("closed", _settings_closed_cb):
		sui.disconnect("closed", _settings_closed_cb)
	sui.call("close_panel")
	sui.layer = SETTINGS_LAYER_IN_GAME
	var hide_floating := bool(combat_run.get("infinite_firepower_mode")) or bool(combat_run.get("sandbox_mode"))
	sui.call("set_floating_button_visible", not hide_floating)
	sui.call("set_return_to_main_menu_visible", true)


func _hide_menu_and_background() -> void:
	if main_menu != null and is_instance_valid(main_menu):
		main_menu.call("hide_menu")
	if boot_loader != null and is_instance_valid(boot_loader):
		boot_loader.call("hide_overlay")


func _on_start_infinite_requested() -> void:
	if not await _ensure_combat_run_ready():
		return
	_on_main_menu = false
	_restore_in_game_settings_ui()
	if combat_run.has_method("finish_boot_reveal"):
		combat_run.call("finish_boot_reveal")
	_hide_menu_and_background()


func _on_start_sandbox_requested() -> void:
	if not await _ensure_combat_run_ready():
		return
	_on_main_menu = false
	_restore_in_game_settings_ui()
	# 先 finish_boot_reveal() 恢复 CombatRun 可见/物理/输入，再进沙盒并自动展开 95 卡抽屉
	if combat_run.has_method("finish_boot_reveal"):
		combat_run.call("finish_boot_reveal")
	_hide_menu_and_background()
	if combat_run.has_method("enter_if_sandbox"):
		combat_run.call("enter_if_sandbox")
	var sb: Object = combat_run.get("if_sandbox")
	if sb != null:
		var sb_ui: Object = sb.get("ui")
		if sb_ui != null and sb_ui.has_method("set_drawer_open"):
			sb_ui.call("set_drawer_open", true, true)


func _on_open_settings_requested() -> void:
	if not await _ensure_combat_run_ready():
		return
	var sui: CanvasLayer = combat_run.get("settings_ui") as CanvasLayer
	if sui == null or not is_instance_valid(sui):
		return
	sui.layer = SETTINGS_LAYER_MAIN_MENU
	sui.call("set_floating_button_visible", false)
	sui.call("set_return_to_main_menu_visible", false)
	if not _settings_closed_cb.is_valid():
		_settings_closed_cb = _on_menu_settings_closed
	if not sui.is_connected("closed", _settings_closed_cb):
		sui.connect("closed", _settings_closed_cb)
	sui.call("open_panel")


func _on_menu_settings_closed() -> void:
	if not _on_main_menu:
		return
	if combat_run != null and is_instance_valid(combat_run):
		var sui: CanvasLayer = combat_run.get("settings_ui") as CanvasLayer
		if sui != null and is_instance_valid(sui):
			sui.call("set_floating_button_visible", false)
			sui.call("set_return_to_main_menu_visible", false)


func _on_return_to_main_menu_requested() -> void:
	_on_main_menu = true
	if boot_loader != null and is_instance_valid(boot_loader):
		boot_loader.call("show_overlay")
	if main_menu != null and is_instance_valid(main_menu):
		main_menu.call("show_menu", true)
	get_tree().paused = false

	if combat_run != null and is_instance_valid(combat_run):
		var old_run := combat_run
		combat_run = null
		if old_run.has_method("prepare_for_main_menu_teardown"):
			old_run.call("prepare_for_main_menu_teardown")
		if old_run.get_parent() == self:
			remove_child(old_run)
		old_run.queue_free()

	# 后台异步重建全新挂起态 CombatRun，保持 HotPatcher 存活
	_spawn_suspended_combat_run_async()


func is_on_main_menu() -> bool:
	return _on_main_menu


func _is_alive() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()


func _load_resource_async(path: String) -> Resource:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	if OS.has_feature("web"):
		var web_res := ResourceLoader.load(path)
		if web_res != null:
			_preloaded_resources.append(web_res)
		await get_tree().process_frame
		return web_res

	var err := ResourceLoader.load_threaded_request(path, "", false)
	if err != OK:
		var fallback := ResourceLoader.load(path)
		if fallback != null:
			_preloaded_resources.append(fallback)
		await get_tree().process_frame
		return fallback

	while true:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var loaded := ResourceLoader.load_threaded_get(path)
			if loaded != null:
				_preloaded_resources.append(loaded)
			await get_tree().process_frame
			return loaded
		if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var fb := ResourceLoader.load(path)
			if fb != null:
				_preloaded_resources.append(fb)
			await get_tree().process_frame
			return fb
		await get_tree().process_frame
		if not _is_alive():
			return null
	return null


func _preload_resources_async(paths: PackedStringArray) -> void:
	if OS.has_feature("web"):
		for path in paths:
			if not ResourceLoader.exists(path):
				continue
			var res := ResourceLoader.load(path)
			if res != null:
				_preloaded_resources.append(res)
			await get_tree().process_frame
			if not _is_alive():
				return
		return

	var pending: Array[String] = []
	for path in paths:
		if not ResourceLoader.exists(path):
			continue
		var err := ResourceLoader.load_threaded_request(path, "", false)
		if err == OK:
			pending.append(path)
		else:
			var fb := ResourceLoader.load(path)
			if fb != null:
				_preloaded_resources.append(fb)

	while not pending.is_empty():
		var still_pending: Array[String] = []
		for path in pending:
			var status := ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_LOADED:
				var loaded := ResourceLoader.load_threaded_get(path)
				if loaded != null:
					_preloaded_resources.append(loaded)
			elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				var fb := ResourceLoader.load(path)
				if fb != null:
					_preloaded_resources.append(fb)
			else:
				still_pending.append(path)
		pending = still_pending