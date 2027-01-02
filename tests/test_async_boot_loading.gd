extends GutTest

## 两段式异步启动加载单测：
## 1. 入口场景/脚本零重型同步 preload 与零 CombatRun/HotPatcher 编译期强依赖；
## 2. 异步启动期间 BootLoadingOverlay 持续推进滚动偏移与锁扣动画帧；
## 3. 最短展示时长（>= 1.0s）严格生效，满足就绪+时长后平滑淡出并释放；
## 4. 完整进入可玩 CombatRun + HotPatcher + GameSettings 状态。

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
	assert_true(gd_text.contains("boot_loading_overlay.gd"), "main.gd 应动态加载 boot_loading_overlay.gd 以支持热更")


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
	# 使用默认 1.1s 最短展示时长验证快设备上不会一闪而过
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
	var max_frames_before_dismiss := 0
	var min_elapsed_at_dismiss := 0.0
	var saw_dismissing := false

	# 在 headless 下每帧推进，直到 boot_ready 完成（设置安全上限 600 帧）
	for _tick in range(600):
		await get_tree().process_frame
		if is_instance_valid(loader):
			offset_samples.append(loader.get_scroll_offset(0))
			if loader.is_dismissing() and not saw_dismissing:
				saw_dismissing = true
				min_elapsed_at_dismiss = loader.get_elapsed_time()
				max_frames_before_dismiss = loader.get_rendered_frames()
		if bool(main.get("boot_ready")) and main.get("boot_stage") == "completed":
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
	assert_true(seen_stages.has("reveal"), "应经历 reveal 阶段")

	assert_true(saw_dismissing, "加载层应走过平滑淡出流程")
	assert_gte(min_elapsed_at_dismiss, 1.05, "淡出前展示时长应满足默认 >= 1.1s 最短展示兜底")
	assert_gte(max_frames_before_dismiss, 20, "启动期间加载层应渲染出至少 20 帧流畅动画")
	assert_gt(offset_samples.size(), 10, "应采集到多帧滚动偏移样本")
	assert_gt(absf(offset_samples[offset_samples.size() - 1] - offset_samples[0]), 50.0, "95 图标墙应在加载期间持续滚动")

	# 淡出完成后加载层应彻底释放，避免任何输入遮挡
	await get_tree().process_frame
	assert_null(main.get_node_or_null("BootLoadingOverlay"), "淡出后 BootLoadingOverlay 应已释放")


func test_async_boot_completes_into_playable_combat_run_with_hot_patcher_and_settings() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", true)
	# 用较短展示时长快速验证完整可玩状态（最短时长已由上一用例验证）
	main_script.set("min_showcase_seconds_override", 0.15)

	var main: Node = (load(MAIN_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(main)

	for _tick in range(240):
		await get_tree().process_frame
		if str(main.get("boot_stage")) == "completed":
			break

	assert_true(bool(main.get("boot_ready")), "boot_ready 应为 true")
	var run := main.get_node_or_null("CombatRun") as CombatRun
	assert_not_null(run, "异步启动后应挂载 CombatRun")
	assert_true(run.boot_slices_completed, "CombatRun 分帧构建应全部完成")
	assert_true(run.is_physics_processing(), "淡出后 CombatRun 物理循环应已唤醒")
	assert_true(run.is_processing_unhandled_input(), "淡出后 CombatRun 输入处理应已唤醒")
	assert_not_null(run.perspective_stage, "3D 舞台应已创建并完成预热")

	var patcher := main.get_node_or_null("HotPatcher")
	assert_not_null(patcher, "HotPatcher 应正常挂载")
	assert_eq(Engine.max_fps, GameSettings.TARGET_MAX_FPS, "帧率上限应与 GameSettings.TARGET_MAX_FPS 一致")
