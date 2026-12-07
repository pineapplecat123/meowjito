extends RefCounted
class_name Targeting

## 自动瞄准：在候选中找距离原点最近且在射程内的目标。纯逻辑，便于单测。


static func find_nearest(
	origin: Vector2,
	candidates: Array,
	max_range: float = INF
) -> Node2D:
	var best: Node2D = null
	var best_d2 := max_range * max_range
	for c in candidates:
		if c == null or not (c is Node2D):
			continue
		var node: Node2D = c
		if not is_instance_valid(node):
			continue
		if node.has_method("is_alive") and not node.is_alive():
			continue
		var d2 := origin.distance_squared_to(node.global_position)
		if d2 <= best_d2:
			best_d2 = d2
			best = node
	return best


static func direction_toward(from: Vector2, to: Vector2) -> Vector2:
	var delta := to - from
	if delta.length_squared() < 0.0001:
		return Vector2.ZERO
	return delta.normalized()
