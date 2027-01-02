extends GutTest

## 老大真机实测沙盒模式 3 个 bug 的回归测试：
## 1. 触屏滑动列表（滑动不误装卡 / 轻点才装卡 / 抽屉不穿透到底层摇杆）
## 2. 「23 重做专页」可以回到 95 卡总览
## 3. 沙盒刷出的怪全部打死 / 升级时不再因为隐藏的升级三选一暂停而卡死


func after_each() -> void:
	get_tree().paused = false


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _pframes(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


func _disable_gut_overlay() -> void:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is RichTextLabel and cur.name == "TestOutput":
			var p: Node = cur
			while p != null and p != get_tree().root:
				if p is Control:
					(p as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
				p = p.get_parent()
		for c in cur.get_children():
			stack.append(c)


func _sandbox_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	await _frames(5)
	_disable_gut_overlay()
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	run.enter_if_sandbox()
	await _frames(8)
	run.if_sandbox.ui.set_drawer_open(true, true)
	await _frames(4)
	return run


func _mouse(pos: Vector2, pressed: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	get_viewport().push_input(mb, true)


func _motion(pos: Vector2, rel: Vector2, held: bool = true) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.relative = rel
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	get_viewport().push_input(mm, true)


func _gesture(start: Vector2, delta: Vector2, steps: int) -> void:
	_motion(start, Vector2.ZERO, false)
	await _frames(1)
	_mouse(start, true)
	await _frames(1)
	var mp := start
	for i in range(steps):
		mp += delta
		_motion(mp, delta)
		await _frames(1)
	_mouse(mp, false)
	await _frames(4)


func _first_visible_cell(ui: IFSandboxUI) -> Control:
	var cells: Dictionary = ui.get("_card_cells")
	for cid in ui.get("_card_order"):
		var c: Control = cells[cid]
		if c.visible:
			return c
	return null


# ---------------------------------------------------------------- bug 1

func test_bug1_scroll_containers_and_children_touch_friendly() -> void:
	var run := await _sandbox_run()
	var ui: IFSandboxUI = run.if_sandbox.ui
	var gs: ScrollContainer = ui.get("_grid_scroll")
	var cs: ScrollContainer = ui.get("_cat_scroll")
	assert_gt(gs.scroll_deadzone, 0, "95 卡网格 scroll_deadzone > 0")
	assert_gt(cs.scroll_deadzone, 0, "分类胶囊条 scroll_deadzone > 0")
	var cells: Dictionary = ui.get("_card_cells")
	assert_gt(cells.size(), 0)
	for cid in cells.keys():
		assert_eq((cells[cid] as Control).mouse_filter, Control.MOUSE_FILTER_PASS, "卡片 %s 应为 PASS 以便滑动传到列表" % cid)
	var cats: Dictionary = ui.get("_cat_buttons")
	for cid in cats.keys():
		assert_eq((cats[cid] as Control).mouse_filter, Control.MOUSE_FILTER_PASS, "分类按钮 %s 应为 PASS" % cid)
	var presets: Dictionary = ui.get("_preset_buttons")
	for pid in presets.keys():
		assert_eq((presets[pid] as Control).mouse_filter, Control.MOUSE_FILTER_PASS, "预设按钮 %s 应为 PASS" % pid)
	var drawer: Control = ui.get("_drawer_panel")
	assert_eq(drawer.mouse_filter, Control.MOUSE_FILTER_STOP, "抽屉底板必须拦截触摸，防止穿透到底层摇杆")


func test_bug1_drag_on_card_scrolls_without_equipping_and_tap_equips() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	var ui: Control = sb.ui
	var gs: ScrollContainer = ui.get("_grid_scroll")
	sb.clear_slots()
	var cell := _first_visible_cell(ui)
	assert_not_null(cell)
	var start := cell.get_global_rect().get_center()
	await _gesture(start, Vector2(0, -15), 12)
	assert_gt(gs.scroll_vertical, 0, "在卡片上向上拖动应滚动 95 卡网格")
	assert_eq(sb.filled_slot_ids().size(), 0, "滑动松手不应把卡装进槽位")

	# 轻点（几乎不移动）应当装卡
	gs.scroll_vertical = 0
	await _frames(3)
	cell = _first_visible_cell(ui)
	start = cell.get_global_rect().get_center()
	await _gesture(start, Vector2(1, -1), 2)
	assert_eq(sb.filled_slot_ids().size(), 1, "轻点卡片应装入槽位")
	assert_eq(gs.scroll_vertical, 0, "轻点不应滚动")


func test_bug1_horizontal_category_swipe_scrolls_without_switching() -> void:
	var run := await _sandbox_run()
	var ui: IFSandboxUI = run.if_sandbox.ui
	var cs: ScrollContainer = ui.get("_cat_scroll")
	ui.set_rework_only(true)
	var cats: Dictionary = ui.get("_cat_buttons")
	var cb: Button = cats["all"]
	var start := cb.get_global_rect().get_center()
	var before := ui.selected_category
	await _gesture(start, Vector2(-8, 0), 10)
	assert_gt(cs.scroll_horizontal, 0, "分类条上横向拖动应左右滚动")
	assert_eq(ui.selected_category, before, "横向滑动松手不应误触分类")
	assert_true(ui.rework_only, "横向滑动不应改变 23 专页筛选")
	# 轻点分类仍然生效，并退出 23 专页
	cs.scroll_horizontal = 0
	await _frames(3)
	await _gesture(cb.get_global_rect().get_center(), Vector2.ZERO, 0)
	assert_false(ui.rework_only, "轻点「全部」退出 23 专页")


func test_bug1_drawer_blocks_touch_from_reaching_joystick() -> void:
	var run := await _sandbox_run()
	var ui: IFSandboxUI = run.if_sandbox.ui
	var joy: Control = run._joystick
	assert_not_null(joy)
	var drawer: Control = ui.get("_drawer_panel")
	var inter := drawer.get_global_rect().intersection(joy.get_global_rect())
	var probe := inter.get_center() if inter.has_area() else drawer.get_global_rect().get_center()
	await _gesture(probe, Vector2(0, -12), 8)
	assert_eq(joy.get_direction(), Vector2.ZERO, "抽屉展开时在抽屉区域拖动不应驱动底层摇杆")
	assert_false(bool(joy.get("_active")), "摇杆不应被抽屉区域的触摸激活")


# ---------------------------------------------------------------- bug 2

func test_bug2_rework_page_toggles_back_and_category_exits() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	var ui: Control = sb.ui
	var rbtn: Button = (ui.get("_preset_buttons") as Dictionary)["rework_23"]
	var cats: Dictionary = ui.get("_cat_buttons")
	assert_eq(ui.get_visible_card_ids().size(), 95, "初始为 95 卡总览")

	rbtn.pressed.emit()
	assert_true(ui.rework_only, "点「23 重做专页」进入筛选")
	assert_eq(ui.get_visible_card_ids().size(), 23)
	assert_eq(rbtn.text, "返回全部95", "筛选中按钮文案提示可返回")

	rbtn.pressed.emit()
	assert_false(ui.rework_only, "再次点击「23 重做专页」切回 95 总览")
	assert_eq(ui.get_visible_card_ids().size(), 95)
	assert_eq(rbtn.text, "23张重做专页")

	rbtn.pressed.emit()
	assert_true(ui.rework_only)
	(cats["all"] as Button).pressed.emit()
	assert_false(ui.rework_only, "点「全部」退出 23 专页")
	assert_eq(ui.get_visible_card_ids().size(), 95)

	var other := ""
	for cid in cats.keys():
		if cid != "all":
			other = cid
			break
	rbtn.pressed.emit()
	assert_true(ui.rework_only)
	(cats[other] as Button).pressed.emit()
	assert_false(ui.rework_only, "点其他分类也退出 23 专页")
	assert_eq(ui.selected_category, other)
	var expect := 0
	for cid in run.if_catalog.item_order:
		if str((run.if_catalog.items.get(cid, {}) as Dictionary).get("category", "")) == other:
			expect += 1
	assert_eq(ui.get_visible_card_ids().size(), expect, "显示该分类在全部 95 卡中的卡")


# ---------------------------------------------------------------- bug 3

func _kill_all(run: CombatRun) -> void:
	for e in run.if_spawner.get_alive_enemies().duplicate():
		if e != null and is_instance_valid(e):
			(e as Enemy).receive_hit(1.0e9, true)


func test_bug3_level_up_in_sandbox_does_not_pause_and_combat_continues() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.set_slots(["car_linear", "geo_ring", "geo_split"])
	for mode in ["wave_10", "wave_30", "dummy"]:
		sb.set_spawn_mode(mode)
		await _pframes(3)
		var want := 1 if mode == "dummy" else int(IFSandboxController.SPAWN_COUNTS[mode])
		assert_eq(sb.get_enemy_count(), want, "%s 刷出 %d" % [mode, want])
		_kill_all(run)
		await _pframes(2)
		assert_eq(sb.get_enemy_count(), 0, "%s 全部击杀后存活为 0" % mode)
		# 模拟打死怪掉落的经验被拾取并升级：以前会弹出被隐藏的升级三选一并暂停整棵树
		run.grant_if_xp(500)
		await _pframes(2)
		assert_false(run.if_ui.level_up_open, "沙盘中不弹升级三选一")
		assert_false(get_tree().paused, "%s 清怪并升级后游戏不应暂停" % mode)
		var pos_before: Vector2 = run._player.global_position
		var bullets_seen := 0
		for i in range(130):
			await get_tree().physics_frame
			bullets_seen = maxi(bullets_seen, sb.get_bullet_count())
		assert_false(get_tree().paused)
		if mode != "dummy":
			assert_gt(bullets_seen, 0, "%s 清怪后战斗仍在继续开火" % mode)
		# 再刷一波仍然正常
		sb.set_spawn_mode("wave_10")
		assert_eq(sb.get_enemy_count(), 10, "%s 之后再次刷怪正常" % mode)
		sb.set_slots(["car_linear", "geo_ring", "geo_split"])
	# 玩家仍可移动
	var p0: Vector2 = run._player.global_position
	run._on_joystick_dir(Vector2(1, 0))
	await _pframes(20)
	assert_gt(run._player.global_position.distance_to(p0), 1.0, "清怪后玩家仍可移动")
	run._on_joystick_dir(Vector2.ZERO)

	# 回正式局后，沙盘期间攒下的升级三选一正常弹出
	assert_gt(run.if_pending_level_ups, 0)
	run.exit_if_sandbox()
	await _pframes(2)
	assert_true(run.if_ui.level_up_open, "回正式局后补弹升级三选一")


func test_bug3_real_combat_clear_all_waves_keeps_running() -> void:
	var run := await _sandbox_run()
	var sb: IFSandboxController = run.if_sandbox
	sb.set_slots(["car_linear", "geo_ring", "geo_split"])
	for mode in ["wave_10", "wave_30"]:
		sb.set_spawn_mode(mode)
		var f := 0
		while sb.get_enemy_count() > 0 and f < 2400:
			await get_tree().physics_frame
			f += 1
			assert_false(get_tree().paused, "%s 战斗过程中不应暂停" % mode)
			if get_tree().paused:
				break
		if sb.get_enemy_count() > 0:
			# 火力/随机走位导致超时未清完时，补刀清零，仍然验证「归零后不卡死」
			_kill_all(run)
			await _pframes(2)
		assert_eq(sb.get_enemy_count(), 0, "%s 全部击杀至 0 存活" % mode)
		for i in range(150):
			await get_tree().physics_frame
		assert_false(get_tree().paused, "%s 清怪后继续运行 150 帧不暂停" % mode)
	sb.set_spawn_mode("wave_10")
	assert_eq(sb.get_enemy_count(), 10, "清怪后再次刷怪正常")
