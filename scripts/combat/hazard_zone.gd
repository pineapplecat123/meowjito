extends Node2D
class_name HazardZone

## 怪物地面效果区：减速黏藤/陷阱/黏液滩、火滩、大恶魔留缺口火圈。

var kind: String = "slow_patch" ## slow_patch / fire_pool / fire_ring
var radius: float = 64.0
var inner_radius: float = 0.0 ## fire_ring 内径
var duration: float = 3.0
var time_left: float = 3.0
var dps: float = 0.0
var slow_mul: float = 1.0
var gap_deg: float = 0.0
var gap_angle_rad: float = 0.0
var tint: Color = Color(0.45, 0.72, 0.35, 0.45)

var _player: Node2D
var _pulse: float = 0.0


func setup_slow_patch(
	pos: Vector2,
	p_radius: float,
	p_duration: float,
	p_slow_mul: float,
	p_player: Node2D,
	p_tint: Color = Color(0.42, 0.65, 0.36, 0.45)
) -> void:
	global_position = pos
	kind = "slow_patch"
	radius = maxf(8.0, p_radius)
	inner_radius = 0.0
	duration = maxf(0.1, p_duration)
	time_left = duration
	dps = 0.0
	slow_mul = clampf(p_slow_mul, 0.15, 1.0)
	gap_deg = 0.0
	tint = p_tint
	_player = p_player
	z_index = -2
	queue_redraw()


func setup_fire_pool(
	pos: Vector2,
	p_radius: float,
	p_dps: float,
	p_duration: float,
	p_player: Node2D,
	p_tint: Color = Color(0.95, 0.36, 0.14, 0.50)
) -> void:
	global_position = pos
	kind = "fire_pool"
	radius = maxf(8.0, p_radius)
	inner_radius = 0.0
	duration = maxf(0.1, p_duration)
	time_left = duration
	dps = maxf(0.0, p_dps)
	slow_mul = 1.0
	gap_deg = 0.0
	tint = p_tint
	_player = p_player
	z_index = -2
	queue_redraw()


func setup_fire_ring(
	pos: Vector2,
	p_radius: float,
	p_gap_deg: float,
	p_gap_angle_rad: float,
	p_dps: float,
	p_duration: float,
	p_player: Node2D,
	p_tint: Color = Color(0.96, 0.24, 0.12, 0.58)
) -> void:
	global_position = pos
	kind = "fire_ring"
	radius = maxf(24.0, p_radius)
	inner_radius = radius * 0.48
	duration = maxf(0.1, p_duration)
	time_left = duration
	dps = maxf(0.0, p_dps)
	slow_mul = 1.0
	gap_deg = clampf(p_gap_deg, 0.0, 180.0)
	gap_angle_rad = p_gap_angle_rad
	tint = p_tint
	_player = p_player
	z_index = -2
	queue_redraw()


func _ready() -> void:
	add_to_group("hazard_zones")


func contains_point(world_pos: Vector2) -> bool:
	var offset := world_pos - global_position
	var dist := offset.length()
	if dist > radius:
		return false
	if kind == "fire_ring":
		if dist < inner_radius:
			return false
		if gap_deg > 0.0 and dist > 0.001:
			var ang := offset.angle()
			var diff := absf(wrapf(ang - gap_angle_rad, -PI, PI))
			if diff <= deg_to_rad(gap_deg * 0.5):
				return false
	return true


func _physics_process(delta: float) -> void:
	time_left -= delta
	_pulse += delta * 4.0
	if time_left <= 0.0:
		queue_free()
		return
	_apply_to_player(delta)
	queue_redraw()


func _apply_to_player(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method("is_alive") and not _player.is_alive():
		return
	if not contains_point(_player.global_position):
		return
	if slow_mul < 0.999 and _player.has_method("apply_external_slow"):
		_player.apply_external_slow(slow_mul, 0.25)
	if dps > 0.0 and _player.has_method("receive_hit"):
		_player.receive_hit(dps * delta)


func _draw() -> void:
	var fade := clampf(time_left / minf(0.5, duration), 0.0, 1.0)
	var pulse := 1.0 + sin(_pulse) * 0.04
	if kind == "fire_ring":
		var half_gap := deg_to_rad(gap_deg * 0.5)
		var start_a := gap_angle_rad + half_gap
		var end_a := gap_angle_rad + TAU - half_gap
		var mid_r := (inner_radius + radius) * 0.5
		var band_w := maxf(6.0, radius - inner_radius)
		var c := Color(tint.r, tint.g, tint.b, tint.a * fade)
		draw_arc(Vector2.ZERO, mid_r, start_a, end_a, 44, c, band_w, false)
		var edge := Color(1.0, 0.65, 0.2, 0.85 * fade)
		draw_arc(Vector2.ZERO, radius, start_a, end_a, 44, edge, 3.0, false)
		draw_arc(Vector2.ZERO, inner_radius, start_a, end_a, 36, edge, 2.5, false)
		# 安全缺口辅助虚线提示
		var gap_dir := Vector2.from_angle(gap_angle_rad)
		draw_line(gap_dir * inner_radius, gap_dir * radius, Color(0.4, 0.95, 0.6, 0.45 * fade), 2.0)
		return

	var c := Color(tint.r, tint.g, tint.b, tint.a * fade)
	draw_circle(Vector2.ZERO, radius * pulse, c)
	var border := Color(tint.r, tint.g, tint.b, minf(0.95, (tint.a + 0.35) * fade))
	draw_arc(Vector2.ZERO, radius * pulse, 0.0, TAU, 36, border, 2.5, false)
	if kind == "fire_pool":
		draw_circle(Vector2.ZERO, radius * 0.58 * pulse, Color(1.0, 0.72, 0.2, 0.35 * fade))
	else:
		draw_arc(Vector2.ZERO, radius * 0.62, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.18 * fade), 1.5, true)
