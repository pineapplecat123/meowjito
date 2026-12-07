extends Node2D

## 骨架主场景：占位色块 + 道具背包演示。

@onready var _label: Label = $CanvasLayer/Root/InfoLabel
@onready var _player: ColorRect = $World/Player

var _inventory: Inventory
var _demo_ids: Array[String] = ["fang_blade", "rapid_coil", "spark_tip"]


func _ready() -> void:
	_inventory = Inventory.new(ItemCatalog)
	for id in _demo_ids:
		_inventory.add_item(id)
	_refresh_label()
	_pulse_player()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		# 空格/回车：循环切换下一件示例道具
		var next := _next_demo_item()
		if not next.is_empty():
			_inventory.add_item(next)
			_refresh_label()


func _next_demo_item() -> String:
	var owned := _inventory.owned_ids()
	for id in ["fang_blade", "rapid_coil", "spark_tip", "wide_lens", "echo_charm"]:
		if id not in owned:
			return id
	return ""


func _refresh_label() -> void:
	var stats := _inventory.get_stats()
	var hit := _inventory.resolve_hit_damage()
	var lines: PackedStringArray = PackedStringArray([
		"meowjito v%s" % GameVersion.STRING,
		"道具：%s" % ", ".join(_inventory.owned_ids()),
		"伤害 %.1f | 射速 %.2f | 射程 %.1f" % [
			float(stats.get(StatIds.DAMAGE, 0.0)),
			float(stats.get(StatIds.FIRE_RATE, 0.0)),
			float(stats.get(StatIds.RANGE, 0.0)),
		],
		"命中结算（含钩子）：%.1f" % hit,
		"按空格/回车拾取下一件示例道具",
	])
	_label.text = "\n".join(lines)


func _pulse_player() -> void:
	var tw := create_tween().set_loops()
	tw.tween_property(_player, "scale", Vector2(1.15, 1.15), 0.35).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_player, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_SINE)
