extends SceneTree

## 新 95 卡沙盘实机交互动效演示录制（OpenGL3，30fps）。
## 用法：xvfb-run -a godot --rendering-driver opengl3 --path . -s res://tools/record_new_sandbox_demo.gd

const FPS := 30
const OUT_DIR := "/workspace/card_rework_videos/new_sandbox_frames"
const OUT_MP4 := "/workspace/card_rework_videos/new_sandbox_demo.mp4"

var run: Node = null
var sb: Node = null
var ui: Control = null
var frame_idx: int = 0
var timeline: Array = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var d := DirAccess.open(OUT_DIR)
	if d != null:
		for f in d.get_files():
			if f.ends_with(".png"):
				d.remove(f)
	call_deferred("_run")


func _find_run(n: Node) -> Node:
	var scr: Variant = n.get_script()
	if scr != null and str((scr as Script).resource_path).ends_with("combat_run.gd"):
		return n
	for c in n.get_children():
		var f := _find_run(c)
		if f != null:
			return f
	return null


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png("%s/f_%04d.png" % [OUT_DIR, frame_idx])
		frame_idx += 1


func _mark(label: String) -> void:
	timeline.append("%s @ frame %d (%.2fs)" % [label, frame_idx, float(frame_idx) / FPS])
	print("[demo] ", timeline[-1])


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for _w in range(240):
		run = _find_run(main)
		if run != null and run.get("if_engine") != null:
			break
		await _frames(1)
	if run == null:
		push_error("CombatRun not found")
		quit(2)
		return
	await _frames(3)
	# 1. 进入新沙盘：真猫 + 380px 虚线索敌圈 + 实时数据条
	_mark("enter sandbox")
	run.call("enter_if_sandbox")
	sb = run.get("if_sandbox")
	ui = sb.get("ui")
	await _frames(24)
	# 2. 刷怪：木桩 -> 30 怪
	_mark("dummy")
	sb.call("set_spawn_mode", "dummy")
	await _frames(18)
	_mark("wave 30")
	sb.call("set_spawn_mode", "wave_30")
	await _frames(30)
	# 3. 打开抽屉（弹簧滑出）
	_mark("open drawer")
	ui.call("set_drawer_open", true, false)
	await _frames(18)
	# 分类胶囊弹性切换
	_mark("category carrier")
	ui.call("set_category", "carrier", false)
	await _frames(12)
	ui.call("set_category", "geometry_expansion", false)
	await _frames(12)
	ui.call("set_category", "all", false)
	await _frames(8)
	# 点卡装槽：微型小票飞入 + 槽位 Q 弹 + 角标
	_mark("tap cards")
	sb.call("clear_slots")
	await _frames(3)
	for cid in ["car_linear", "geo_spiral", "hook_hit", "car_linear", "elem_fire"]:
		_tap_card(cid)
		await _frames(10)
	# 4. 随机 10 卡 / 预设：10 槽波浪翻转洗牌 + 上半屏实时开火
	_mark("random 10")
	sb.call("randomize_cup")
	await _frames(26)
	_mark("stress 00 preset")
	sb.call("apply_preset", "stress_00")
	await _frames(28)
	# 5. 锁杯 + 收起抽屉看全屏战斗
	_mark("toggle lock")
	ui.call("_on_lock_pressed")
	await _frames(10)
	ui.call("_on_lock_pressed")
	await _frames(10)
	_mark("close drawer")
	ui.call("set_drawer_open", false, false)
	await _frames(50)
	_mark("end")

	var args := ["-y", "-framerate", str(FPS), "-i", OUT_DIR + "/f_%04d.png", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart", OUT_MP4]
	var out: Array = []
	var code := OS.execute("ffmpeg", args, out, true)
	print("[demo] ffmpeg exit=", code, " frames=", frame_idx)
	quit(0 if code == 0 else 1)


func _tap_card(cid: String) -> void:
	var slot: int = sb.call("add_card", cid, -1)
	if slot >= 0:
		ui.call("play_card_fly_to_slot", cid, slot)
