extends Node2D

## 主入口：设置 120fps 上限，原生端先挂载 -20° 95 图标滚动过渡层，再校验挂载热更包并启动战斗循环。


func _ready() -> void:
	GameSettings.apply_frame_rate_cap()
	var loader: BootLoadingOverlay = null
	if not OS.has_feature("web") and not DisplayServer.get_name().to_lower().contains("headless"):
		loader = BootLoadingOverlay.new()
		add_child(loader)
		await get_tree().process_frame

	if HotPatcher.is_hot_patch_platform():
		HotPatcher.mount_local_patch_if_valid()

	var run_script := load("res://scripts/combat/combat_run.gd") as Script
	var run: Node = run_script.new() if run_script != null else CombatRun.new()
	run.name = "CombatRun"
	add_child(run)

	var patcher := HotPatcher.new()
	add_child(patcher)

	if loader != null and is_instance_valid(loader):
		await get_tree().process_frame
		loader.dismiss()
