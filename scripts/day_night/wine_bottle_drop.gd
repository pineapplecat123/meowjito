extends Node2D
class_name WineBottleDrop

## 恶魔被打掉后掉落的酒瓶，玩家捡起后可 return_bottle。

const BOB_AMP := 3.5
const BOB_HZ := 1.6

var radius: float = 20.0
var _t: float = 0.0
var taken: bool = false


func setup(pos: Vector2) -> void:
	global_position = pos
	name = "WineBottleDrop"
	queue_redraw()


func take() -> bool:
	if taken:
		return false
	taken = true
	queue_free()
	return true


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var bob := sin(_t * TAU * BOB_HZ) * BOB_AMP
	var p := Vector2(0, bob)
	draw_circle(p + Vector2(0, 8), 9.0, Color(0.25, 0.08, 0.12, 0.9))
	draw_rect(Rect2(p + Vector2(-7, -16), Vector2(14, 26)), Color(0.55, 0.12, 0.22, 1.0), true)
	draw_rect(Rect2(p + Vector2(-4, -26), Vector2(8, 12)), Color(0.8, 0.88, 0.95, 0.9), true)
	draw_circle(p + Vector2(0, -28), 4.5, Color(0.95, 0.8, 0.35, 1.0))
	draw_arc(p, radius, 0.0, TAU, 24, Color(1.0, 0.85, 0.4, 0.25), 2.0)
