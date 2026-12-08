extends SceneTree
## 武器动画演示：强制装弹展示 → 摇杯 → 射击姿态 → 退出。
## godot --path . -s tools/meow_weapon_anim_demo.gd

var _player: Player
var _visual: CatVisual
var _run: Node
var _log_path := "/tmp/meow-demo/weapon_anim_log.txt"
const DEMO_ZOOM := 3.0


func _initialize() -> void:
	node_added.connect(_on_node_added)
	call_deferred("_run_demo")


func _on_node_added(n: Node) -> void:
	if n is Player:
		n.set_physics_process(false)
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
		_note("ERROR missing player/visual")
		quit(1)
		return

	_stop_spawner()
	_zoom_camera(DEMO_ZOOM)
	_player.set_physics_process(false)
	_player.set_move_intent(Vector2.ZERO)
	if _player.deck:
		_player.deck.clear()
		_player.deck.add_to_backpack("orange_slice", 3)
	_player._current_load.clear()
	_player.set("_phase", Player.Phase.IDLE)
	_visual.end_weapon_anim(false)
	_note("ready")

	# 手动驱动三段，便于录制看清
	_visual.begin_show_ammo("orange_slice")
	for i in 20:
		_visual.show_progress = float(i) / 19.0
		_note("show t=%.2f" % _visual.show_progress)
		await _wait(0.04)
	_visual.begin_show_ammo("orange_slice")
	for i in 16:
		_visual.show_progress = float(i) / 15.0
		await _wait(0.035)
	_visual.begin_show_ammo("orange_slice")
	for i in 16:
		_visual.show_progress = float(i) / 15.0
		await _wait(0.035)

	_visual.begin_shake()
	_note("shake")
	await _wait(0.55)

	_visual.begin_fire()
	for i in 14:
		_visual.fire_progress = float(i) / 13.0
		_note("fire t=%.2f" % _visual.fire_progress)
		await _wait(0.025)

	_visual.end_weapon_anim(false)
	_note("done anim=%s" % _anim_name())
	await _wait(0.4)
	quit(0)


func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await process_frame
		t += root.get_process_delta_time()


func _stop_spawner() -> void:
	if _run == null:
		return
	var sp = _run.get("_spawner")
	if sp != null and sp.has_method("stop"):
		sp.stop()


func _zoom_camera(z: float) -> void:
	for c in _player.get_children():
		if c is Camera2D:
			(c as Camera2D).zoom = Vector2(z, z)


func _anim_name() -> String:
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


func _note(msg: String) -> void:
	var f := FileAccess.open(_log_path, FileAccess.READ_WRITE)
	if f:
		f.seek_end()
		f.store_line(msg)
		f.close()
	print(msg)
