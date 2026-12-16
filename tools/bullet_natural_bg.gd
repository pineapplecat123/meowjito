extends Node2D
## Demo-only high-contrast backdrop so liquid outline refraction is readable.

func _draw() -> void:
	var extent := 4000.0
	var band := 70.0
	var y := -extent
	var flip := false
	while y < extent:
		var col := Color(0.16, 0.22, 0.30, 1.0) if flip else Color(0.07, 0.08, 0.11, 1.0)
		draw_rect(Rect2(Vector2(-extent, y), Vector2(extent * 2.0, band)), col, true)
		var tick := Color(0.55, 0.72, 0.90, 0.55)
		draw_line(Vector2(-extent, y + band * 0.5), Vector2(extent, y + band * 0.5), tick, 2.0)
		y += band
		flip = not flip
	var step := 110.0
	var x := -extent
	var bright := Color(0.75, 0.55, 0.35, 0.45)
	while x <= extent:
		draw_line(Vector2(x, -extent), Vector2(x, extent), bright, 2.5)
		x += step
