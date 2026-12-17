extends Node2D
class_name BarZoneMarker

## 吧台区域占位圆：Cylinder 后续可换成完整营地场景。

var zone_radius: float = 160.0


func configure(p_radius: float) -> void:
	zone_radius = maxf(8.0, p_radius)
	queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, zone_radius, Color(0.35, 0.22, 0.12, 0.28))
	draw_arc(Vector2.ZERO, zone_radius, 0.0, TAU, 48, Color(0.95, 0.75, 0.4, 0.7), 3.0, true)
	draw_circle(Vector2.ZERO, 18.0, Color(0.7, 0.45, 0.2, 0.85))
