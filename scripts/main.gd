extends Node2D

## 主入口：挂载幸存者基础战斗循环。


func _ready() -> void:
	var run := CombatRun.new()
	run.name = "CombatRun"
	add_child(run)
