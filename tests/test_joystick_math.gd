extends GutTest


func test_deadzone_returns_zero() -> void:
	var v := JoystickMath.vector_from_offset(Vector2(5, 0), 100.0, 0.12)
	assert_eq(v, Vector2.ZERO)


func test_full_deflection_is_unit() -> void:
	var v := JoystickMath.vector_from_offset(Vector2(100, 0), 100.0, 0.12)
	assert_almost_eq(v.x, 1.0, 0.001)
	assert_almost_eq(v.y, 0.0, 0.001)


func test_clamps_beyond_radius() -> void:
	var v := JoystickMath.vector_from_offset(Vector2(300, 0), 100.0, 0.0)
	assert_almost_eq(v.length(), 1.0, 0.001)


func test_move_intent_scales_speed() -> void:
	var intent := JoystickMath.move_intent(Vector2(0, 1), 220.0)
	assert_almost_eq(intent.y, 220.0, 0.001)
	assert_eq(JoystickMath.move_intent(Vector2.ZERO, 220.0), Vector2.ZERO)
