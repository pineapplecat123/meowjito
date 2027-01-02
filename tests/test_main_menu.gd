extends GutTest

## Meowjito 主菜单（方案 C · 极简无框贴纸风）全链路单测：
## 1. 异步启动零缝衔接主菜单（BootLoadingOverlay 保留滚动 + MainMenuUI layer 36 + 动态版本号）；
## 2. 「无限模式」隐藏背景与菜单、唤醒 CombatRun、跳过旧开局弹窗；
## 3. 「沙盒模式」先 reveal 再进沙盒并自动展开 95 卡抽屉（drawer_open == true）；
## 4. 「设置」在主菜单抬升 layer=37、隐藏浮动按钮与「返回主菜单」，关闭后留主菜单且战斗仍冻结，进局后恢复 layer=30；
## 5. 局内设置 / 死亡结算 / 沙盒顶栏 三处「返回主菜单」闭环：恢复主菜单+图标墙、清空 sandbox_damage_hook、paused=false、HotPatcher 存活、后台重建全新 CombatRun。

const MAIN_SCENE_PATH := "res://scenes/main.tscn"
const MAIN_SCRIPT_PATH := "res://scripts/main.gd"


func before_each() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", true)
	main_script.set("min_showcase_seconds_override", 0.05)


func after_each() -> void:
	var main_script := load(MAIN_SCRIPT_PATH) as Script
	main_script.set("force_async_boot_in_headless", false)
	main_script.set("min_showcase_seconds_override", -1.0)
	Enemy.sandbox_damage_hook = Callable()
	get_tree().paused = false


func _boot_to_main_menu() -> Node:
	var main: Node = (load(MAIN_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(main)
	for _tick in range(240):
		await get_tree().process_frame
		if str(main.get("boot_stage")) == "completed":
			break
	return main


func _wait_for_rebuilt_combat_run(main: Node, old_run_id: int) -> CombatRun:
	for _tick in range(240):
		await get_tree().process_frame
		var cur := main.get("combat_run") as CombatRun
		if cur != null and is_instance_valid(cur) and cur.get_instance_id() != old_run_id and cur.boot_slices_completed:
			return cur
	return main.get("combat_run") as CombatRun


func test_main_menu_seamless_boot_layer_and_live_version() -> void:
	var main := await _boot_to_main_menu()
	var loader := main.get("boot_loader") as BootLoadingOverlay
	var menu := main.get("main_menu") as MainMenuUI
	var run := main.get("combat_run") as CombatRun

	assert_not_null(loader, "BootLoadingOverlay 存活")
	assert_not_null(menu, "MainMenuUI 挂载")
	assert_not_null(run, "CombatRun 预热完成")
	assert_eq(loader.layer, 35, "BootLoadingOverlay 在 layer 35")
	assert_eq(menu.layer, 36, "MainMenuUI 在 layer 36")
	assert_true(loader.is_overlay_visible(), "95 图标滚动墙保持可见")
	assert_true(loader.is_processing(), "95 图标滚动墙持续滚动")
	assert_true(menu.is_menu_visible(), "MainMenuUI 可见")
	assert_eq(menu.version_text(), "v" + GameVersion.STRING, "副标版本号应动态读取 GameVersion.STRING")
	assert_false(run.is_physics_processing(), "停留在主菜单期间 CombatRun 保持冻结")
	assert_false(run.settings_ui.settings_button().visible, "主菜单期间浮动「设置」按钮不可见")


func test_infinite_mode_entry_reveals_combat_and_hides_menu() -> void:
	var main := await _boot_to_main_menu()
	var loader := main.get("boot_loader") as BootLoadingOverlay
	var menu := main.get("main_menu") as MainMenuUI
	var run := main.get("combat_run") as CombatRun

	menu.infinite_button().pressed.emit()
	await get_tree().process_frame

	assert_false(menu.is_menu_visible(), "进入无限模式后隐藏主菜单")
	assert_false(menu.is_processing(), "主菜单隐藏后停止 _process")
	assert_false(loader.is_overlay_visible(), "进入无限模式后隐藏图标墙")
	assert_false(loader.is_processing(), "图标墙隐藏后停止 _process")
	assert_true(run.is_physics_processing(), "CombatRun 物理恢复")
	assert_true(run.is_processing_unhandled_input(), "CombatRun 输入恢复")
	assert_false(run.awaiting_start_pick, "跳过任何旧版开局选卡弹窗")
	assert_eq(run.settings_ui.layer, 30, "局内 SettingsUI 保持 layer 30")
	assert_false(run.settings_ui.settings_button().visible, "无限模式右上角已有设置按钮，旧版浮动「设置」按钮保持隐藏")
	assert_true(run.settings_ui.return_to_main_menu_button().visible, "局内设置面板应显示「返回主菜单」")


func test_sandbox_mode_entry_reveals_and_auto_opens_drawer() -> void:
	var main := await _boot_to_main_menu()
	var menu := main.get("main_menu") as MainMenuUI
	var run := main.get("combat_run") as CombatRun

	menu.sandbox_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_false(menu.is_menu_visible(), "进入沙盒模式后隐藏主菜单")
	assert_true(run.is_physics_processing(), "沙盒模式已先调用 finish_boot_reveal()")
	assert_not_null(run.if_sandbox, "已创建 IFSandboxController")
	assert_true(run.if_sandbox.active, "已激活沙盒模式")
	assert_not_null(run.if_sandbox.ui, "已创建 IFSandboxUI")
	assert_true(bool(run.if_sandbox.ui.get("drawer_open")), "进入沙盒后应立刻展开 95 卡抽屉")
	assert_false(run.settings_ui.settings_button().visible, "沙盒模式下旧版浮动「设置」按钮保持隐藏")


func test_settings_on_main_menu_raises_layer_and_keeps_combat_frozen() -> void:
	var main := await _boot_to_main_menu()
	var menu := main.get("main_menu") as MainMenuUI
	var run := main.get("combat_run") as CombatRun

	menu.settings_button().pressed.emit()
	await get_tree().process_frame

	assert_true(run.settings_ui.is_open(), "主菜单点击设置应直接打开 SettingsUI")
	assert_eq(run.settings_ui.layer, 37, "主菜单打开设置时 layer 临时抬升至 37（高于主菜单 36）")
	assert_false(run.settings_ui.settings_button().visible, "主菜单打开设置时浮动按钮保持隐藏")
	assert_false(run.settings_ui.return_to_main_menu_button().visible, "主菜单打开设置时隐藏「返回主菜单」")

	run.settings_ui.close_panel()
	await get_tree().process_frame

	assert_false(run.settings_ui.is_open(), "关闭后 SettingsUI 收起")
	assert_true(menu.is_menu_visible(), "关闭设置后仍留在主菜单")
	assert_false(run.is_physics_processing(), "关闭设置后战斗仍保持冻结")
	assert_false(run.settings_ui.settings_button().visible, "回到主菜单后浮动按钮仍隐藏")

	# 随后进入游戏应恢复 layer = 30
	menu.infinite_button().pressed.emit()
	await get_tree().process_frame
	assert_eq(run.settings_ui.layer, 30, "进入游戏后恢复 SettingsUI.layer = 30")
	assert_false(run.settings_ui.settings_button().visible, "进入无限模式后旧版浮动设置按钮保持隐藏")


func test_return_to_main_menu_from_in_game_settings() -> void:
	var main := await _boot_to_main_menu()
	var menu := main.get("main_menu") as MainMenuUI
	var loader := main.get("boot_loader") as BootLoadingOverlay
	var patcher: Node = main.get("hot_patcher") as Node
	var first_run := main.get("combat_run") as CombatRun
	var first_id := first_run.get_instance_id()

	menu.infinite_button().pressed.emit()
	await get_tree().process_frame

	first_run.settings_ui.open_panel()
	await get_tree().process_frame
	assert_true(get_tree().paused, "局内打开设置时游戏暂停")

	first_run.settings_ui.return_to_main_menu_button().pressed.emit()
	var second_run := await _wait_for_rebuilt_combat_run(main, first_id)

	assert_true(menu.is_menu_visible(), "返回主菜单后主菜单立刻显示")
	assert_true(loader.is_overlay_visible(), "返回主菜单后图标墙立刻恢复滚动")
	assert_false(get_tree().paused, "返回主菜单后 get_tree().paused 必须重置为 false")
	assert_true(is_instance_valid(patcher), "返回主菜单后 HotPatcher 保持存活")
	assert_not_null(second_run, "后台应重建全新挂起态 CombatRun")
	assert_ne(second_run.get_instance_id(), first_id, "新 CombatRun 必须是全新实例")
	assert_false(second_run.is_physics_processing(), "新 CombatRun 在主菜单期间保持挂起")


func test_return_to_main_menu_from_death_overlay() -> void:
	var main := await _boot_to_main_menu()
	var menu := main.get("main_menu") as MainMenuUI
	var first_run := main.get("combat_run") as CombatRun
	var first_id := first_run.get_instance_id()

	menu.infinite_button().pressed.emit()
	await get_tree().process_frame

	# 触发死亡结算遮罩
	first_run.call("_on_player_died")
	await get_tree().process_frame
	var death_btn := first_run.get("_overlay_menu_btn") as Button
	assert_not_null(death_btn, "死亡结算遮罩应包含「返回主菜单」按钮")
	assert_true(death_btn.visible, "死亡后「返回主菜单」按钮应可见")

	# 点击死亡界面的「返回主菜单」
	death_btn.pressed.emit()
	var second_run := await _wait_for_rebuilt_combat_run(main, first_id)

	assert_true(menu.is_menu_visible(), "从死亡结算返回主菜单成功")
	assert_false(get_tree().paused, "暂停状态干净")
	assert_ne(second_run.get_instance_id(), first_id, "已重建全新 CombatRun")


func test_return_to_main_menu_from_sandbox_clears_damage_hook() -> void:
	var main := await _boot_to_main_menu()
	var menu := main.get("main_menu") as MainMenuUI
	var first_run := main.get("combat_run") as CombatRun
	var first_id := first_run.get_instance_id()

	menu.sandbox_button().pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(Enemy.sandbox_damage_hook.is_valid(), "进入沙盒后 Enemy.sandbox_damage_hook 应有效")

	var sb_btn := first_run.if_sandbox.ui.get("_main_menu_btn") as Button
	assert_not_null(sb_btn, "沙盒顶栏应有「返回主菜单」按钮")
	sb_btn.pressed.emit()
	var second_run := await _wait_for_rebuilt_combat_run(main, first_id)

	assert_false(Enemy.sandbox_damage_hook.is_valid(), "从沙盒返回主菜单必须清空 Enemy.sandbox_damage_hook")
	assert_true(menu.is_menu_visible(), "返回主菜单后主菜单显示")
	assert_false(get_tree().paused, "paused 已重置为 false")
	assert_ne(second_run.get_instance_id(), first_id, "已重建全新 CombatRun")

	# 再次进入无限模式，确认全新一局完全可玩
	menu.infinite_button().pressed.emit()
	await get_tree().process_frame
	assert_true(second_run.is_physics_processing(), "再次进入无限模式可正常开玩")
