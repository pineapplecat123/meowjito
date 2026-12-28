extends Node2D
class_name XpGem

## 无限火力经验宝石：
## - 每只怪死亡掉落 1 颗，价值 = xp_value（精英 ×4）
## - 吸附半径 140px，吸附速度 520px/s，拾取半径 26px，不过期

var xp_value: int = 1
var is_elite_gem: bool = false
var magnet_radius: float = 140.0
var magnet_speed: float = 520.0
var pickup_radius: float = 26.0
## Live palette colour: ordinary gems follow xp_gem, elite gems follow accent_secondary_2,
## so gems already on the field recolour immediately when the palette changes.
var gem_color: Color = Color(0.28, 0.92, 0.72, 1.0):
	get:
		if is_elite_gem:
			return IFUITheme.palette_color("accent_secondary_2", IFUITheme.GOLD)
		return IFUITheme.palette_color("xp_gem", IFUITheme.TERMINAL_GREEN)
	set(value):
		_legacy_gem_color = value
var _legacy_gem_color: Color = Color(0.28, 0.92, 0.72, 1.0)
var collected: bool = false

var _bob_t: float = 0.0
var _magnetized: bool = false


func setup(pos: Vector2, p_xp: int, p_elite: bool = false, p_magnet_r: float = 140.0, p_magnet_speed: float = 520.0, p_pickup_r: float = 26.0) -> void:
	global_position = pos
	xp_value = maxi(1, p_xp)
	is_elite_gem = p_elite
	magnet_radius = p_magnet_r
	magnet_speed = p_magnet_speed
	pickup_radius = p_pickup_r
	if is_elite_gem:
		gem_color = Color.html("#FFD24A")
	elif xp_value >= 8:
		gem_color = Color.html("#B15CFF")
	elif xp_value >= 4:
		gem_color = Color.html("#3E8BFF")
	else:
		gem_color = Color(0.28, 0.92, 0.72, 1.0)
	_bob_t = randf() * TAU
	z_index = 4
	queue_redraw()


## 返回 true 表示本帧被玩家拾取。
func step_toward_player(player_pos: Vector2, delta: float) -> bool:
	if collected:
		return false
	_bob_t += delta * 5.0
	var to_player := player_pos - global_position
	var dist := to_player.length()
	if dist <= pickup_radius:
		collected = true
		return true
	if dist <= magnet_radius or _magnetized:
		_magnetized = true
		if dist > 0.001:
			var step := minf(dist, magnet_speed * delta)
			global_position += (to_player / dist) * step
		if global_position.distance_to(player_pos) <= pickup_radius:
			collected = true
			return true
		queue_redraw()
	return false


func _draw() -> void:
	var r := 11.0 if is_elite_gem else (9.0 if xp_value >= 4 else 7.0)
	var bob := sin(_bob_t) * 2.5
	var center := Vector2(0.0, bob)
	var pts := PackedVector2Array([
		center + Vector2(0.0, -r * 1.25),
		center + Vector2(r * 0.9, 0.0),
		center + Vector2(0.0, r * 1.25),
		center + Vector2(-r * 0.9, 0.0),
	])
	var glow := gem_color
	glow.a = 0.28
	draw_circle(center, r * 1.55, glow)
	draw_colored_polygon(pts, gem_color)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(1, 1, 1, 0.85), 1.6, true)
