extends GutTest


class FakeTarget extends Node2D:
	var alive := true

	func is_alive() -> bool:
		return alive


func test_find_nearest_picks_closest_in_range() -> void:
	var a := FakeTarget.new()
	var b := FakeTarget.new()
	add_child_autoqfree(a)
	add_child_autoqfree(b)
	a.global_position = Vector2(100, 0)
	b.global_position = Vector2(50, 0)
	var nearest := Targeting.find_nearest(Vector2.ZERO, [a, b], 1000.0)
	assert_eq(nearest, b)


func test_find_nearest_respects_range() -> void:
	var a := FakeTarget.new()
	add_child_autoqfree(a)
	a.global_position = Vector2(300, 0)
	var nearest := Targeting.find_nearest(Vector2.ZERO, [a], 100.0)
	assert_null(nearest)


func test_find_nearest_skips_dead() -> void:
	var dead := FakeTarget.new()
	var live := FakeTarget.new()
	add_child_autoqfree(dead)
	add_child_autoqfree(live)
	dead.alive = false
	dead.global_position = Vector2(10, 0)
	live.global_position = Vector2(80, 0)
	var nearest := Targeting.find_nearest(Vector2.ZERO, [dead, live], 1000.0)
	assert_eq(nearest, live)


func test_direction_toward_normalizes() -> void:
	var d := Targeting.direction_toward(Vector2.ZERO, Vector2(3, 4))
	assert_almost_eq(d.length(), 1.0, 0.0001)
	assert_almost_eq(d.x, 0.6, 0.0001)
	assert_almost_eq(d.y, 0.8, 0.0001)
