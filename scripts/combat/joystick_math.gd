extends RefCounted
class_name JoystickMath

## 虚拟摇杆向量计算（与 UI 解耦，可单测）。


static func vector_from_offset(offset: Vector2, radius: float, deadzone: float) -> Vector2:
	if radius <= 0.0:
		return Vector2.ZERO
	var clamped := offset
	if clamped.length() > radius:
		clamped = clamped.normalized() * radius
	var raw := clamped / radius
	var mag := raw.length()
	if mag < deadzone:
		return Vector2.ZERO
	# 死区外重新映射到 0..1，手感更跟手
	var remapped := (mag - deadzone) / (1.0 - deadzone)
	return raw.normalized() * clampf(remapped, 0.0, 1.0)


static func move_intent(direction: Vector2, move_speed: float) -> Vector2:
	if direction.length_squared() < 0.0001:
		return Vector2.ZERO
	return direction.normalized() * move_speed
