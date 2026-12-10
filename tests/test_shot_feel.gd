extends GutTest

const DT := 1.0 / 60.0


const CRUISE := 1120.0 ## bullet.speed, doubled on owner request (was 560)
const LIFE := 0.8 ## halved so range = cruise * lifetime stays 896


func _bullet(speed: float = CRUISE, life: float = LIFE) -> Bullet:
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, speed, 1.0, life, 15.0, Color.WHITE, "liquid", "tin")
	return b


func test_defaults_from_combat_defaults() -> void:
	var bal := CombatBalance.load_defaults()
	assert_almost_eq(bal.get_float("bullet", "aim_spread_deg", -1.0), 5.0, 0.001)
	assert_almost_eq(bal.get_float("bullet", "muzzle_speed_mul", -1.0), 1.45, 0.001)
	assert_almost_eq(bal.get_float("bullet", "end_speed_mul", -1.0), 0.75, 0.001)
	assert_almost_eq(bal.get_float("bullet", "landing_seconds", -1.0), 0.42, 0.001)
	assert_almost_eq(bal.get_float("shaker", "fire_interval_jitter", -1.0), 0.15, 0.001)
	assert_almost_eq(bal.get_float("bullet", "speed", -1.0), 1120.0, 0.001)
	assert_almost_eq(bal.get_float("bullet", "lifetime", -1.0), 0.8, 0.001)


func test_muzzle_exit_faster_then_slows_down() -> void:
	var b := _bullet()
	assert_almost_eq(b.velocity.length(), CRUISE * 1.45, 0.01, "exit speed = cruise * muzzle mul")
	var prev := b.velocity.length()
	var mid := 0.0
	for i in 600:
		if b.is_landing():
			break
		b._physics_process(DT)
		if b.is_landing():
			break
		var cur := b.velocity.length()
		assert_lte(cur, prev + 0.01, "speed never increases in flight")
		prev = cur
		if mid == 0.0 and b.traveled >= b.max_travel * 0.5:
			mid = cur
	assert_gt(mid, CRUISE * 0.75)
	assert_lt(mid, CRUISE * 1.45)
	# The last sampled in-flight speed is taken at the start of its frame, up to ~2 frames of
	# travel before the limit; at 2x speed that is a larger slice of the profile, so allow 3%.
	assert_almost_eq(prev, CRUISE * 0.75, CRUISE * 0.03, "near range limit speed ~ cruise * end mul")
	assert_almost_eq(b.speed_profile_mul(1.0), 0.75, 0.0001, "profile reaches end mul at the limit")


func test_range_limit_is_old_distance_and_lands_there() -> void:
	var b := _bullet()
	var expect_range := 896.0
	assert_almost_eq(b.max_travel, expect_range, 0.01)
	var t := 0.0
	for i in 600:
		b._physics_process(DT)
		t += DT
		if b.is_landing():
			break
	assert_true(b.is_landing(), "bullet lands at range limit instead of vanishing")
	assert_almost_eq(b.global_position.x, expect_range, 0.5, "lands exactly at range limit")
	assert_true(is_instance_valid(b) and not b.is_queued_for_deletion())
	# Faster overall: flight time shorter than old constant-speed 1.6s.
	assert_lt(t, 1.6)
	gut.p("flight time to range limit: %.3fs (previous 1.507s, doubled speed)" % t)
	assert_almost_eq(t, 0.7534, 2.0 * DT, "time to range halved by doubling speed")


func test_landing_animation_then_free() -> void:
	var b := _bullet(CRUISE, 0.1)
	for i in 600:
		b._physics_process(DT)
		if b.is_landing():
			break
	assert_true(b.is_landing())
	var r0 := b.liquid_visual_radius()
	var peak := r0
	var steps := 0
	while is_instance_valid(b) and not b.is_queued_for_deletion() and steps < 200:
		b._physics_process(DT)
		steps += 1
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			peak = maxf(peak, b.liquid_visual_radius())
	assert_gt(peak, r0 * 1.3, "splat spreads out during landing")
	var dur := steps * DT
	assert_almost_eq(dur, 0.42, 2.5 * DT, "landing lasts ~0.42s")
	assert_true(b.is_queued_for_deletion(), "freed after landing animation")


func test_landing_puddle_stays_put_and_does_not_hit() -> void:
	var b := _bullet(CRUISE, 0.1)
	for i in 600:
		b._physics_process(DT)
		if b.is_landing():
			break
	var pos := b.global_position
	b._physics_process(DT)
	b._physics_process(DT)
	assert_eq(b.global_position, pos)
	assert_almost_eq(b.velocity.length(), 0.0, 0.001)


func test_inflight_visual_unchanged() -> void:
	var b := _bullet()
	assert_almost_eq(b.liquid_visual_radius(), b.radius, 0.001)
	assert_almost_eq(b.liquid_opacity(), 1.0, 0.001)


func test_aim_spread_within_bounds_and_varies() -> void:
	var p := Player.new()
	add_child_autofree(p)
	p.balance = CombatBalance.load_defaults()
	p._shot_rng.seed = 1234
	var seen_pos := false
	var seen_neg := false
	for i in 300:
		var d := p._apply_aim_spread(Vector2.RIGHT)
		var ang := rad_to_deg(d.angle())
		assert_lte(absf(ang), 5.0 + 0.001)
		if ang > 1.0:
			seen_pos = true
		if ang < -1.0:
			seen_neg = true
	assert_true(seen_pos and seen_neg, "deviation goes both ways")


func test_fired_bullets_get_deviation() -> void:
	var p := Player.new()
	add_child_autofree(p)
	p.balance = CombatBalance.load_defaults()
	p._aim_dir = Vector2.RIGHT
	p._shot_rng.seed = 99
	var offs: Array[float] = []
	for i in 40:
		p._fire_one_shot()
	for c in p.get_children():
		if c is Bullet:
			offs.append(rad_to_deg((c as Bullet).velocity.angle()))
	assert_gt(offs.size(), 10)
	var nonzero := 0
	for a in offs:
		assert_lte(absf(a), 5.0 + 0.001)
		if absf(a) > 0.05:
			nonzero += 1
	assert_gt(nonzero, offs.size() / 2, "most shots deviate from the aim line")


func test_fire_interval_jitter_bounds_and_mean() -> void:
	var p := Player.new()
	add_child_autofree(p)
	p.balance = CombatBalance.load_defaults()
	p._shot_rng.seed = 7
	p._shot_interval = 0.085
	var total := 0.0
	var n := 2000
	var lo := INF
	var hi := -INF
	for i in n:
		var v := p._next_shot_interval()
		total += v
		lo = minf(lo, v)
		hi = maxf(hi, v)
	assert_gte(lo, 0.085 * 0.85 - 0.0001)
	assert_lte(hi, 0.085 * 1.15 + 0.0001)
	assert_lt(lo, 0.085 * 0.87)
	assert_gt(hi, 0.085 * 1.13)
	assert_almost_eq(total / float(n), 0.085, 0.085 * 0.02, "average cadence unchanged")
