extends SceneTree
## v0.0.5 演示：进入战斗 → 待机几秒 → 跑步向右 → 跑步向左（来回）→ 停下回待机。
## 全程牌库清空，不触发装弹，只看待机/跑步。
## 只在录制时暂停自动装填，不改玩法数据。

var _player: Player
var _visual: CatVisual
var _run: Node
var _grid: Node2D
var _log_path := "/tmp/meow-demo/anim_log.txt"
var _paused_weapon := true
const DEMO_ZOOM := 3.0


func _initialize() -> void:
	node_added.connect(_on_node_added)
	call_deferred("_run_demo")


func _on_node_added(n: Node) -> void:
	# 在第一帧物理之前停掉玩家武器循环，避免开场就装弹
	if n is Player:
		n.set_physics_process(false)
	# 摄像机一出现就拉近，避免开头几帧是默认缩放的小画面
	if n is Camera2D:
		var cam := n as Camera2D
		cam.zoom = Vector2(DEMO_ZOOM, DEMO_ZOOM)
		cam.position_smoothing_enabled = false


func _run_demo() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/meow-demo")
	var logf := FileAccess.open(_log_path, FileAccess.WRITE)
	if logf:
		logf.store_line("start")
		logf.close()

	var win := root
	win.size = Vector2i(720, 1280)
	DisplayServer.window_set_size(Vector2i(720, 1280))

	var err := change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		_note("ERROR change_scene %s" % err)
		quit(1)
		return

	for _i in 8:
		await process_frame
	_player = _find_typed(current_scene, "Player") as Player
	_visual = _find_typed(current_scene, "CatVisual") as CatVisual
	_run = _find_typed(current_scene, "CombatRun")
	if _player == null or _visual == null:
		_note("ERROR missing player/visual p=%s v=%s" % [_player, _visual])
		quit(1)
		return

	_stop_spawner()
	_clear_ammo_and_reset_weapon()
	_add_floor_grid()
	_zoom_camera(3.0)
	_refresh_hud()

	# 待机
	_visual.end_weapon_anim(false)
	_note("segment=idle anim=%s" % _anim_name())
	await _wait_seconds(4.5, false)

	# 跑步向右
	_player.set_physics_process(true)
	_player.set_move_intent(Vector2.RIGHT)
	_note("segment=run_right anim=%s" % _anim_name())
	await _wait_seconds(3.0, true)

	# 跑步向左
	_player.set_move_intent(Vector2.LEFT)
	_note("segment=run_left anim=%s" % _anim_name())
	await _wait_seconds(3.0, true)

	# 停下 → 待机
	_player.set_move_intent(Vector2.ZERO)
	_note("segment=stop anim=%s" % _anim_name())
	await _wait_seconds(1.5, false)
	quit(0)


func _wait_seconds(seconds: float, keep_walk: bool) -> void:
	var t := 0.0
	var last_note := -1.0
	while t < seconds:
		await process_frame
		t += root.get_process_delta_time()
		if _paused_weapon:
			_keep_empty_deck()
		if keep_walk and _visual:
			# 走路动画由玩家物理根据移动意图设置；若被武器动画盖住则不强制
			pass
		if t - last_note >= 0.5:
			last_note = t
			_note("t=%.2f anim=%s phase=%s pos=%s" % [
				t, _anim_name(), _player.get_phase_name(), str(_player.global_position)
			])


func _keep_empty_deck() -> void:
	if _player == null:
		return
	if _player.deck and _player.deck.total_count() > 0:
		_player.deck.clear()
	if not _player.current_load_ids().is_empty():
		_player._current_load.clear()
	_player.set("_phase", Player.Phase.IDLE)


func _clear_ammo_and_reset_weapon() -> void:
	_player.set_physics_process(false)
	_player.set_move_intent(Vector2.ZERO)
	if _player.deck:
		_player.deck.clear()
	_player._current_load.clear()
	_player.set("_phase", Player.Phase.IDLE)
	if _visual:
		_visual.end_weapon_anim(false)


func _stop_spawner() -> void:
	if _run == null:
		return
	var sp = _run.get("_spawner")
	if sp != null and sp.has_method("stop"):
		sp.stop()


func _zoom_camera(z: float) -> void:
	for c in _player.get_children():
		if c is Camera2D:
			var cam := c as Camera2D
			cam.zoom = Vector2(z, z)
			cam.position_smoothing_enabled = false


func _add_floor_grid() -> void:
	# 录制专用地面格子，用来看出走路位移；不写入场景
	var world := _run.get_node_or_null("World") if _run else null
	if world == null:
		world = _player.get_parent()
	_grid = Node2D.new()
	_grid.name = "DemoGrid"
	_grid.z_index = 0
	_grid.set_script(load("res://tools/meow_demo_grid.gd"))
	world.add_child(_grid)
	world.move_child(_grid, 1)


func _refresh_hud() -> void:
	if _run and _run.has_method("_refresh_hud"):
		_run.call("_refresh_hud")


func _anim_name() -> String:
	if _visual == null:
		return "?"
	match _visual.anim:
		CatVisual.Anim.IDLE:
			return "IDLE"
		CatVisual.Anim.WALK:
			return "WALK"
		CatVisual.Anim.SHOW_AMMO:
			return "SHOW_AMMO"
		CatVisual.Anim.SHAKE:
			return "SHAKE"
		CatVisual.Anim.FIRE:
			return "FIRE"
	return str(_visual.anim)


func _find_typed(n: Node, cls: String) -> Node:
	if n == null:
		return null
	if n.get_class() == cls or (n.get_script() and str(n.get_script().get_global_name()) == cls):
		return n
	for c in n.get_children():
		var f := _find_typed(c, cls)
		if f:
			return f
	return null


func _count_bullets() -> int:
	var n := 0
	if current_scene == null:
		return 0
	var stack: Array = [current_scene]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Bullet:
			n += 1
		for c in node.get_children():
			stack.append(c)
	return n


func _note(msg: String) -> void:
	print(msg)
	var f := FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(_log_path, FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(msg)
