extends RefCounted
class_name SpawnMath

## 在相机可视矩形外、相对玩家的环形带上取刷怪点。


static func point_outside_view(
	player_pos: Vector2,
	view_rect: Rect2,
	min_distance: float,
	padding: float,
	angle: float
) -> Vector2:
	## view_rect 为世界坐标下的可视区域。
	var expanded := view_rect.grow(padding)
	var radius := maxf(min_distance, _min_radius_outside_rect(player_pos, expanded) + 8.0)
	return player_pos + Vector2(cos(angle), sin(angle)) * radius


static func _min_radius_outside_rect(center: Vector2, rect: Rect2) -> float:
	## 到 expanded rect 外接圆的近似：取中心到四角的最大距离。
	var corners := [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	var best := 0.0
	for c in corners:
		best = maxf(best, center.distance_to(c))
	return best


static func is_outside_or_near_edge(pos: Vector2, view_rect: Rect2, padding: float) -> bool:
	var expanded := view_rect.grow(padding)
	return not expanded.has_point(pos)
