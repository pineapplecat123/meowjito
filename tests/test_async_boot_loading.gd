extends GutTest

## 两段式异步启动加载 + 主菜单衔接单测：
## 1. 入口场景/脚本零重型同步 preload 与零 CombatRun/HotPatcher/BootLoadingOverlay/MainMenuUI 编译期强依赖；
## 2. 异步启动期间 BootLoadingOverlay 持续推进滚动偏移与锁扣动画帧；
## 3. 最短展示时长（>= 1.0s）严格生效，满足就绪+时长后保留 BootLoadingOverlay 继续滚动并零缝叠入 MainMenuUI；
## 4. 点击「无限模式」后隐藏加载墙与主菜单，唤醒可玩 CombatRun + HotPatcher + GameSettings 状态。

const MAIN_SCENE_PATH := "res://scenes/main.tscn"
const MAIN_SCRIPT_PATH := "res://scripts/main.gd"


func before_each() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", false)
	main_script.set("min_showcase_seconds_override", -1.0)


func after_each() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", false)
	main_script.set("min_showcase_seconds_override", -1.0)
	HotPatcher.android_platform_override = -1
	HotPatcher.web_platform_override = -1
	HotPatcher.patch_path_override = ""
	HotPatcher.meta_path_override = ""
	HotPatcher.version_url_override = ""
	get_tree().paused = false


func test_entry_scene_and_main_script_have_no_heavy_sync_preloads() -> void:
	var tscn_text := FileAccess.get_file_as_string(MAIN_SCENE_PATH)
	assert_false(tscn_text.contains("combat_run"), "main.tscn 不应直接挂载或预加载 combat_run")
	assert_false(tscn_text.contains("perspective_stage_3d"), "main.tscn 不应直接引用 3D 舞台")
	assert_false(tscn_text.contains("NotoSansSC"), "main.tscn 不应直接预加载字体")

	var gd_text := FileAccess.get_file_as_string(MAIN_SCRIPT_PATH)
	assert_false(gd_text.contains("preload("), "main.gd 不应包含任何同步 preload()")
	assert_false(gd_text.contains("CombatRun."), "main.gd 不应有 CombatRun 编译期类名强引用")
	assert_false(gd_text.contains("HotPatcher."), "main.gd 不应有 HotPatcher 编译期类名强引用")
	assert_false(gd_text.contains("PerspectiveStage3D"), "main.gd 不应有 PerspectiveStage3D 编译期类名强引用")
	assert_true(gd_text.contains("load_threaded_request"), "main.gd 应使用 ResourceLoader.load_threaded_request 后台加载")
	assert_true(gd_text.contains("load_threaded_get_status"), "main.gd 应逐帧轮询 load_threaded_get_status")
	assert_false(gd_text.contains("BootLoadingOverlay."), "main.gd 不应有 BootLoadingOverlay 编译期类名强引用")
	assert_false(gd_text.contains(": BootLoadingOverlay"), "main.gd 不应将 boot_loader 硬类型为 BootLoadingOverlay")
	assert_false(gd_text.contains("MainMenuUI."), "main.gd 不应有 MainMenuUI 编译期类名强引用")
	assert_false(gd_text.contains(": MainMenuUI"), "main.gd 不应将 main_menu 硬类型为 MainMenuUI")
	assert_true(gd_text.contains("boot_loading_overlay.gd"), "main.gd 应动态加载 boot_loading_overlay.gd 以支持热更")
	assert_true(gd_text.contains("main_menu_ui.gd"), "main.gd 应动态加载 main_menu_ui.gd 以支持热更")


func test_boot_loading_overlay_delta_clamp_prevents_single_hitch_skipping_showcase() -> void:
	var overlay := BootLoadingOverlay.new()
	add_child_autofree(overlay)
	var before_elapsed := overlay.get_elapsed_time()
	var before_offset := overlay.get_scroll_offset(0)
	# 模拟单帧 800ms 卡顿尖峰，单帧推进应被钳制在 MAX_ANIM_DELTA (0.05s) 内
	overlay._process(0.8)
	var delta_elapsed := overlay.get_elapsed_time() - before_elapsed
	assert_almost_eq(delta_elapsed, BootLoadingOverlay.MAX_ANIM_DELTA, 0.001, "单帧大卡顿不应吃掉最短展示时长")
	assert_gt(absf(overlay.get_scroll_offset(0) - before_offset), 0.1, "滚动偏移应随帧推进")
	assert_gt(overlay.get_rendered_frames(), 0, "rendered_frames 应累加")


func test_async_boot_renders_smooth_overlay_animation_and_respects_min_showcase() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	assert_gte(float(main_script.get("MIN_SHOWCASE_SECONDS")), 1.0, "默认最短展示时长应 >= 1.0 秒")

	main_script.set("force_async_boot_in_headless", true)
	main_script.set("min_showcase_seconds_override", -1.0)

	var main: Node = (load(MAIN_SCENE_PATH) as PackedScene).instantiate()
	var seen_stages: Array[String] = []
	main.connect("boot_stage_changed", func(st: String) -> void: seen_stages.append(st))
	add_child_autofree(main)

	# 第 0 帧：加载层立即就位，战斗主场景尚未同步阻塞创建
	var loader: BootLoadingOverlay = main.get("boot_loader") as BootLoadingOverlay
	assert_not_null(loader, "第 0 帧应立即挂载 BootLoadingOverlay")
	assert_null(main.get_node_or_null("CombatRun"), "第 0 帧不应同步创建 CombatRun")
	assert_false(bool(main.get("boot_ready")), "第 0 帧 boot_ready 应为 false")

	var offset_samples: Array[float] = []
	var elapsed_at_menu := 0.0
	var frames_at_menu := 0

	for _tick in range(600):
		await get_tree().process_frame
		if is_instance_valid(loader):
			offset_samples.append(loader.get_scroll_offset(0))
		if bool(main.get("boot_ready")) and str(main.get("boot_stage")) == "completed":
			elapsed_at_menu = loader.get_elapsed_time()
			frames_at_menu = loader.get_rendered_frames()
			break

	assert_true(bool(main.get("boot_ready")), "异步启动应在超时前完成")
	assert_eq(str(main.get("boot_stage")), "completed", "启动阶段应最终到达 completed")
	assert_true(seen_stages.has("overlay_intro"), "应经历 overlay_intro 阶段")
	assert_true(seen_stages.has("mount_patch"), "应经历 mount_patch 阶段")
	assert_lt(seen_stages.find("mount_patch"), seen_stages.find("overlay_intro"), "应先挂载本地热更包再动态实例化加载页")
	assert_true(seen_stages.has("preload_resources"), "应经历 preload_resources 阶段")
	assert_true(seen_stages.has("instantiate_slices"), "应经历 instantiate_slices 阶段")
	assert_true(seen_stages.has("warmup_render"), "应经历 warmup_render 阶段")
	assert_true(seen_stages.has("showcase_hold"), "应经历 showcase_hold 阶段")
	assert_true(seen_stages.has("main_menu"), "应经历 main_menu 阶段")

	assert_gte(elapsed_at_menu, 1.05, "进入主菜单前展示时长应满足默认 >= 1.1s 最短展示兜底")
	assert_gte(frames_at_menu, 20, "启动期间加载层应渲染出至少 20 帧流畅动画")
	assert_gt(offset_samples.size(), 10, "应采集到多帧滚动偏移样本")
	assert_gt(absf(offset_samples[offset_samples.size() - 1] - offset_samples[0]), 50.0, "95 图标墙应在加载期间持续滚动")

	# 零缝衔接：进入主菜单后 BootLoadingOverlay 保持存活并继续滚动，MainMenuUI 叠在其上
	assert_true(is_instance_valid(loader), "进入主菜单后 BootLoadingOverlay 应保持存活")
	assert_true(loader.is_overlay_visible(), "进入主菜单后 BootLoadingOverlay 应继续可见滚动")
	var menu := main.get("main_menu") as MainMenuUI
	assert_not_null(menu, "进入主菜单后应挂载 MainMenuUI")
	assert_true(menu.is_menu_visible(), "MainMenuUI 应可见")


func test_async_boot_completes_into_playable_combat_run_with_hot_patcher_and_settings() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", true)
	main_script.set("min_showcase_seconds_override", 0.15)

	var main: Node = (load(MAIN_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(main)

	for _tick in range(240):
		await get_tree().process_frame
		if str(main.get("boot_stage")) == "completed":
			break

	assert_true(bool(main.get("boot_ready")), "boot_ready 应为 true")
	var run := main.get_node_or_null("CombatRun") as CombatRun
	assert_not_null(run, "异步启动后应挂载挂起态 CombatRun")
	assert_true(run.boot_slices_completed, "CombatRun 分帧构建应全部完成")
	assert_false(run.is_physics_processing(), "停留在主菜单期间 CombatRun 物理循环应保持挂起")
	assert_not_null(run.perspective_stage, "3D 舞台应已创建并完成预热")

	# 点击主菜单「无限模式」后隐藏加载墙与主菜单并唤醒 CombatRun
	var menu := main.get("main_menu") as MainMenuUI
	assert_not_null(menu, "MainMenuUI 应已就位")
	menu.infinite_button().pressed.emit()
	await get_tree().process_frame

	assert_true(run.is_physics_processing(), "进入无限模式后 CombatRun 物理循环应已唤醒")
	assert_true(run.is_processing_unhandled_input(), "进入无限模式后 CombatRun 输入处理应已唤醒")
	assert_false(menu.is_menu_visible(), "进入无限模式后主菜单应隐藏")
	var loader: BootLoadingOverlay = main.get("boot_loader") as BootLoadingOverlay
	assert_true(is_instance_valid(loader), "进入无限模式后 BootLoadingOverlay 保留不销毁")
	assert_false(loader.is_overlay_visible(), "进入无限模式后 BootLoadingOverlay 应隐藏")
	assert_false(loader.is_processing(), "隐藏期间 BootLoadingOverlay 应暂停 _process（0 CPU）")

	var patcher := main.get_node_or_null("HotPatcher")
	assert_not_null(patcher, "HotPatcher 应正常挂载")
	assert_eq(Engine.max_fps, GameSettings.TARGET_MAX_FPS, "帧率上限应与 GameSettings.TARGET_MAX_FPS 一致")


func test_did_mount_local_patch_parses_dictionary_without_bool_cast_crash() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	assert_false(bool(main_script.call("_did_mount_local_patch", {"mounted": false, "reason": "no_patch"})), "mounted=false 的 Dictionary 应解析为 false")
	assert_true(bool(main_script.call("_did_mount_local_patch", {"mounted": true, "commit": "d32ca3a"})), "mounted=true 的 Dictionary 应解析为 true")
	assert_false(bool(main_script.call("_did_mount_local_patch", {})), "空 Dictionary 应解析为 false")
	assert_false(bool(main_script.call("_did_mount_local_patch", null)), "null 应解析为 false")
	assert_false(bool(main_script.call("_did_mount_local_patch", false)), "bool false 应解析为 false")
	assert_true(bool(main_script.call("_did_mount_local_patch", true)), "bool true 应解析为 true")


func test_android_first_boot_with_no_local_patch_reaches_main_menu_without_white_screen() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", true)
	main_script.set("min_showcase_seconds_override", 0.05)

	# 模拟 Android 真机首启（无本地 hot_patch.pck，is_hot_patch_platform() == true）
	HotPatcher.android_platform_override = 1
	HotPatcher.web_platform_override = 0
	HotPatcher.patch_path_override = "user://__test_absent_patch__.pck"
	HotPatcher.meta_path_override = "user://__test_absent_meta__.json"
	HotPatcher.version_url_override = "http://127.0.0.1:9/disabled_for_test.json"

	var main: Node = (load(MAIN_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(main)

	# 第 0 帧：mount_patch 不得因 bool(Dictionary) 崩溃，BootLoadingOverlay 必须已挂载
	assert_not_null(main.get("boot_loader"), "Android 首启第 0 帧必须成功挂载 BootLoadingOverlay（防纯白屏回归）")
	assert_false(bool(main.get("_patch_mounted")), "无本地补丁时 _patch_mounted 必须为 false")

	for _tick in range(240):
		await get_tree().process_frame
		if str(main.get("boot_stage")) == "completed":
			break

	assert_true(bool(main.get("boot_ready")), "Android 首启必须顺利完成到 boot_ready=true")
	assert_eq(str(main.get("boot_stage")), "completed", "Android 首启必须到达 completed 阶段")
	assert_not_null(main.get("main_menu"), "Android 首启完成后必须挂载 MainMenuUI")
	assert_not_null(main.get_node_or_null("CombatRun"), "Android 首启完成后必须挂载 CombatRun")
	assert_not_null(main.get_node_or_null("HotPatcher"), "Android 首启完成后必须挂载 HotPatcher")
