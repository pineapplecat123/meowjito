extends Node2D

## 两段式异步主入口：
## 1) 零重型 preload / 零 CombatRun & HotPatcher 编译期强引用，首帧仅挂 9KB 图标墙 BootLoadingOverlay；
## 2) 先稳跑数帧滚动动效，再在后台线程（Web 端分帧切片）加载热更脚本、字体、3D 场景与战斗场景；
## 3) 战斗场景按帧切片构建 + 背后预热首帧渲染，满足最短顺滑展示时长（>= 1.1s）后平滑淡出。

signal boot_stage_changed(stage: String)
signal boot_completed

const HOT_PATCHER_SCRIPT_PATH := "res://scripts/core/hot_patcher.gd"
const BOOT_OVERLAY_SCRIPT_PATH := "res://scripts/ui/boot_loading_overlay.gd"
const COMBAT_RUN_SCRIPT_PATH := "res://scripts/combat/combat_run.gd"
const PRELOAD_RESOURCE_PATHS: PackedStringArray = [
	"res://assets/fonts/NotoSansSC-UI.ttf",
	"res://assets/ground/tile_wild_floor.png",
	"res://assets/characters/parts/shaker.png",
	"res://shaders/floor_base.gdshader",
	"res://shaders/cloud_ground_tiles.gdshader",
	"res://shaders/enemy_sprite_flash.gdshader",
	"res://scripts/visuals/cloud_ground.gd",
	"res://scripts/combat/cat_visual.gd",
	"res://scripts/ui/settings_ui.gd",
	"res://scripts/visuals/perspective_stage_3d.gd",
	"res://scripts/infinite_firepower/if_ui.gd",
	"res://scripts/combat/combat_run.gd",
]

const INTRO_SMOOTH_FRAMES := 3
const WARMUP_RENDER_FRAMES := 2
const MIN_SHOWCASE_SECONDS := 1.1

## 无头测试兼容：存量 15 个无头测试会在 add_child(main) 后立刻同步找 CombatRun；
## 新异步启动单测与基准测试置为 true 即可完整走两段式异步加载流程。
static var force_async_boot_in_headless: bool = false
## 测试可覆写最短展示时长（< 0 使用默认 MIN_SHOWCASE_SECONDS = 1.1s）
static var min_showcase_seconds_override: float = -1.0

var boot_ready: bool = false
var boot_stage: String = "init"
var boot_loader: CanvasLayer = null
var combat_run: Node = null
var hot_patcher: Node = null
var _preloaded_resources: Array[Resource] = []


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


func _boot_sync_headless() -> void:
	_set_stage("sync_headless")
	var hp_script := ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH) as Script
	if hp_script != null and hp_script.call("is_hot_patch_platform"):
		hp_script.call("mount_local_patch_if_valid")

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
	# 阶段 0：先同步挂载本地有效热更包（仅数毫秒），确保 BootLoadingOverlay 及后续资源优先命中热更覆盖
	_set_stage("mount_patch")
	var hp_script := ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH) as Script
	var patch_mounted := false
	if hp_script != null and hp_script.call("is_hot_patch_platform"):
		patch_mounted = bool(hp_script.call("mount_local_patch_if_valid"))
		if patch_mounted:
			hp_script = ResourceLoader.load(HOT_PATCHER_SCRIPT_PATH, "", ResourceLoader.CACHE_MODE_REPLACE) as Script

	# 阶段 1：动态加载 BootLoadingOverlay（无编译期强引用，可吃热更）并秒出 -20° 95 图标滚动墙
	_set_stage("overlay_intro")
	var overlay_cache_mode := ResourceLoader.CACHE_MODE_REPLACE if patch_mounted else ResourceLoader.CACHE_MODE_REUSE
	var overlay_script := ResourceLoader.load(BOOT_OVERLAY_SCRIPT_PATH, "", overlay_cache_mode) as Script
	if overlay_script != null:
		boot_loader = overlay_script.new() as CanvasLayer
		add_child(boot_loader)
	for _i in range(INTRO_SMOOTH_FRAMES):
		await get_tree().process_frame
		if not _is_alive():
			return

	# 阶段 2B：后台线程（Web 端分帧切片）加载字体、3D 场景、UI 与战斗主脚本
	_set_stage("preload_resources")
	await _preload_resources_async(PRELOAD_RESOURCE_PATHS)
	if not _is_alive():
		return

	# 阶段 2C：分帧实例化 CombatRun + 挂载 HotPatcher，避免单帧卡顿
	_set_stage("instantiate_slices")
	var run_script := ResourceLoader.load(COMBAT_RUN_SCRIPT_PATH) as Script
	if run_script != null:
		combat_run = run_script.new()
		combat_run.name = "CombatRun"
		combat_run.set("defer_boot_slices", true)
		add_child(combat_run)
		await combat_run.call("run_deferred_boot_slices")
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

	# 恢复战斗逻辑并平滑淡出加载页
	_set_stage("reveal")
	if is_instance_valid(combat_run) and combat_run.has_method("finish_boot_reveal"):
		combat_run.call("finish_boot_reveal")
	_preloaded_resources.clear()
	boot_ready = true

	if is_instance_valid(boot_loader):
		var loader_ref := boot_loader
		loader_ref.call("dismiss")
		if loader_ref.is_inside_tree():
			await Signal(loader_ref, "dismissed")
			if not _is_alive():
				return

	_set_stage("completed")
	boot_completed.emit()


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
		await get_tree().process_frame
		if not _is_alive():
			return
