extends GutTest


func test_point_outside_view_is_far_enough() -> void:
	var player := Vector2(0, 0)
	var view := Rect2(-360, -640, 720, 1280)
	var pos := SpawnMath.point_outside_view(player, view, 420.0, 80.0, 0.0)
	assert_gt(player.distance_to(pos), 400.0)
	assert_true(SpawnMath.is_outside_or_near_edge(pos, view, 0.0) or player.distance_to(pos) >= 420.0)


func test_enemy_seek_direction_points_to_player() -> void:
	## 敌人靠近玩家：方向应指向玩家。
	var enemy_pos := Vector2(100, 0)
	var player_pos := Vector2(0, 0)
	var dir := Targeting.direction_toward(enemy_pos, player_pos)
	assert_lt(dir.x, 0.0)
	assert_almost_eq(dir.length(), 1.0, 0.0001)
