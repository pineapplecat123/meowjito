extends Node2D
## 演示录制用的地面格子，方便看出走路位移。

func _draw() -> void:
	var step := 90.0
	var extent := 3200.0
	var col := Color(0.28, 0.32, 0.42, 1.0)
	var x := -extent
	while x <= extent:
		draw_line(Vector2(x, -extent), Vector2(x, extent), col, 3.0)
		x += step
	var y := -extent
	while y <= extent:
		draw_line(Vector2(-extent, y), Vector2(extent, y), col, 3.0)
		y += step
