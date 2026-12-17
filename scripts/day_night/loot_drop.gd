extends Node2D
class_name LootDrop

## 死亡掉落资源袋：随身杯材 + 未存仓库的道具。走近可捡回。

var cup_materials: int = 0
var props: Array[String] = []
var radius: float = 40.0
var _bob: float = 0.0


func setup(p_materials: int, p_props: Array, p_radius: float = 40.0) -> void:
	cup_materials = maxi(0, p_materials)
	props.clear()
	for id in p_props:
		props.append(str(id))
	radius = p_radius


func is_empty() -> bool:
	return cup_materials <= 0 and props.is_empty()


func take_all() -> Dictionary:
	var out := {"cup_materials": cup_materials, "props": props.duplicate()}
	cup_materials = 0
	props.clear()
	return out


func _process(delta: float) -> void:
	_bob += delta * 3.0
	queue_redraw()


func _draw() -> void:
	var y := sin(_bob) * 3.0
	draw_circle(Vector2(0, y), radius * 0.55, Color(0.55, 0.38, 0.18, 0.92))
	draw_arc(Vector2(0, y), radius * 0.55, 0.0, TAU, 24, Color(0.95, 0.8, 0.45, 0.95), 3.0, true)
	draw_circle(Vector2(0, y - radius * 0.15), radius * 0.18, Color(1.0, 0.92, 0.55, 0.9))
