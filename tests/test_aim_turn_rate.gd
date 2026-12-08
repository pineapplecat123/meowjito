extends GutTest


class FakeEnemy extends Node2D:
	var alive := true
	func is_alive() -> bool:
		return alive


func test_aim_turn_rate_default_450() -> void:
	var p := Player.new()
	add_child_autofree(p)
	assert_almost_eq(p._aim_turn_rate_rad(), deg_to_rad(450.0), 0.0001)


func test_update_aim_respects_rate_cap() -> void:
	var p := Player.new()
	add_child_autofree(p)
	p._aim_dir = Vector2.RIGHT
	p.move_intent = Vector2.ZERO
	# Desired LEFT via fake enemy far left
	var e := FakeEnemy.new()
	e.global_position = Vector2(-200, 0)
	add_child_autofree(e)
	p._enemies_provider = func() -> Array:
		return [e]
	p.global_position = Vector2.ZERO
	# 0.1s at 450 deg/s => 45 deg max
	p._update_aim(0.1)
	var ang := rad_to_deg(p._aim_dir.angle())
	assert_lt(absf(ang), 46.0)
	assert_gt(absf(ang), 40.0)


func test_fire_uses_current_muzzle_not_snap() -> void:
	var p := Player.new()
	add_child_autofree(p)
	p._aim_dir = Vector2.RIGHT
	var e := FakeEnemy.new()
	e.global_position = Vector2(0, -200)
	add_child_autofree(e)
	p._enemies_provider = func() -> Array:
		return [e]
	p.global_position = Vector2.ZERO
	# Without updating aim, fire direction stays muzzle
	var aim := p._aim_direction()
	assert_almost_eq(aim.x, 1.0, 0.001)
	assert_almost_eq(aim.y, 0.0, 0.001)
