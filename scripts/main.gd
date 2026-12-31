extends Node2D

## 主入口：优先挂载已校验的本地热更包（仅移动端有效），再挂载战斗循环与热更检查器。


func _ready() -> void:
	GameSettings.apply_frame_rate_cap()
	if HotPatcher.is_hot_patch_platform():
		HotPatcher.mount_local_patch_if_valid()
	var run_script := load("res://scripts/combat/combat_run.gd") as Script
	var run: Node = run_script.new() if run_script != null else CombatRun.new()
	run.name = "CombatRun"
	add_child(run)
	var patcher := HotPatcher.new()
	add_child(patcher)
