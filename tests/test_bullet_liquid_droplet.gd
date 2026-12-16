extends GutTest

## Soft-ball rest (circle) + velocity-dragged springs + rear shed droplets.


const DT := 1.0 / 60.0
const CRUISE := 1120.0


func _world_with_field() -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	root.add_child(field)
	return {"root": root, "field": field}


func _spawn(root: Node2D, speed: float = CRUISE, life: float = 0.8) -> Bullet:
	var b := Bullet.new()
	root.add_child(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, speed, 1.0, life, 15.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	return b


func test_rest_point_is_circle_at_any_speed() -> void:
	var field := BulletLiquidField.new()
	add_child_autofree(field)
	for s in [0.0, 0.5, 1.0, 1.5]:
		for i in BulletLiquidField.RING:
			var p := field._rest_point(i, s)
			assert_almost_eq(p.length(), 1.0, 0.02, "rest node %d at speed_frac %.1f is unit circle" % [i, s])
		var nose := field._rest_point(6, s)
		var tail := field._rest_point(0, s)
		var side := field._rest_point(3, s)
		assert_almost_eq(nose.x, 1.0, 0.02, "nose on +x")
		assert_almost_eq(tail.x, -1.0, 0.02, "tail on -x")
		assert_almost_eq(absf(side.y), 1.0, 0.02, "equator on ±y")
		# No baked pinch: rear y of near-tail nodes stays plump vs old teardrop.
		var rear := field._rest_point(1, s)
		assert_gt(absf(rear.y), 0.45, "rest does not pinch the rear into a tip")


func test_flight_drag_elongates_soft_ball_not_pointed_teardrop() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 45:
		w["field"]._process(DT)
	var id := b.get_instance_id()
	assert_true(w["field"]._vis.has(id))
	var st: Dictionary = w["field"]._vis[id]
	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var skin: PackedFloat32Array = st["skin"]
	var nose_x := float(px[6])
	var tail_x := float(px[0])
	var side_span := absf(float(py[3]) - float(py[9]))
	var tail_span := absf(float(py[1]) - float(py[11]))
	var length := nose_x - tail_x
	gut.p("len=%.2f side=%.2f tail_span=%.2f skin nose=%.2f side=%.2f" % [
		length, side_span, tail_span, float(skin[8]), 0.5 * (float(skin[4]) + float(skin[12]))
	])
	# Soft drag: longer along flight than across, but rear not forced to a tip.
	assert_gt(length, side_span * 1.02, "motion elongates the soft ball along flight")
	assert_gt(tail_span, side_span * 0.45, "rear stays soft — not pinched to a needle tip")
	assert_lt(float(skin[8]), 2.6, "nose stretch stays bounded")
	assert_lt(tail_x, -0.75, "rear lags behind the center")


func test_slows_toward_round_when_drive_stops() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE, 3.0)
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 40:
		w["field"]._process(DT)
	var id := b.get_instance_id()
	var st_fast: Dictionary = w["field"]._vis[id]
	var len_fast := float(st_fast["px"][6]) - float(st_fast["px"][0])
	# Stop drive: springs should settle back toward the circle.
	b.set_meta("liquid_speed_override", 0.0)
	b.velocity = Vector2.ZERO
	for i in 90:
		w["field"]._process(DT)
	var st_slow: Dictionary = w["field"]._vis[id]
	var px: PackedFloat32Array = st_slow["px"]
	var py: PackedFloat32Array = st_slow["py"]
	var len_slow := float(px[6]) - float(px[0])
	var side_slow := absf(float(py[3]) - float(py[9]))
	gut.p("len_fast=%.2f len_slow=%.2f side_slow=%.2f" % [len_fast, len_slow, side_slow])
	assert_lt(len_slow, len_fast * 0.92, "length shortens when motion stops")
	assert_almost_eq(len_slow / maxf(side_slow, 0.01), 1.0, 0.35, "settles toward round aspect")


func test_squeezes_drops_that_shrink_and_despawn() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE)
	# Pin so it stays in view while springs + drip run at full speed.
	b.set_meta("liquid_pin", Vector2(200, 200))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 90:
		w["field"]._process(DT)
	assert_gt(w["field"].drop_count(), 0, "rear sheds droplets while flying")
	var seen: int = w["field"].drop_count()
	var r0: float = 0.0
	if seen > 0:
		r0 = float(w["field"]._drops[0]["radius"])
	b._begin_landing()
	var max_r: float = r0
	var min_r: float = r0
	for i in 90:
		w["field"]._process(DT)
		for d in w["field"]._drops:
			max_r = maxf(max_r, float(d["radius"]))
			min_r = minf(min_r, float(d["radius"]))
	assert_lte(w["field"].drop_count(), seen, "no new drops while landing")
	if w["field"].drop_count() > 0:
		assert_lt(min_r, r0 * 0.85, "surviving drops shrink over time")
	else:
		assert_eq(w["field"].drop_count(), 0, "drops despawn after shrinking")


func test_real_bullets_take_shader_slots_before_drops() -> void:
	var w := _world_with_field()
	var seed_b := _spawn(w["root"], CRUISE)
	seed_b.set_meta("liquid_pin", Vector2(50, 50))
	seed_b.set_meta("liquid_speed_override", CRUISE)
	seed_b.set_physics_process(false)
	seed_b.velocity = Vector2.RIGHT * CRUISE
	for i in 120:
		w["field"]._process(DT)
	var skin := PackedFloat32Array()
	skin.resize(BulletLiquidField.SKIN)
	for i in BulletLiquidField.SKIN:
		skin[i] = 1.0
	for i in 40:
		w["field"]._drops.append({
			"pos": Vector2(10 + i, 10),
			"vel": Vector2.ZERO,
			"radius": 2.0 + float(i) * 0.01,
			"r0": 3.0,
			"life": 2.0,
			"age": 0.0,
			"color": Color.WHITE,
			"dir": Vector2.RIGHT,
			"skin": skin,
			"opacity": 1.0,
		})
	assert_gt(w["field"].drop_count(), BulletLiquidField.MAX_BULLETS)

	var real: Array = [seed_b]
	for i in 7:
		var b := _spawn(w["root"], 200.0, 2.0)
		b.set_meta("liquid_pin", Vector2(80 + i * 30, 120))
		b.set_meta("liquid_speed_override", 200.0)
		b.set_physics_process(false)
		b.velocity = Vector2.RIGHT * 200.0
		real.append(b)

	w["field"]._process(DT)
	var count: int = int(w["field"]._mat.get_shader_parameter("bullet_count"))
	assert_eq(count, BulletLiquidField.MAX_BULLETS, "shader packed full")
	var pos_r: PackedVector4Array = w["field"]._mat.get_shader_parameter("bullet_pos_r")
	for i in real.size():
		assert_gt(pos_r[i].z, 10.0, "slot %d reserved for a real bullet" % i)


func test_drops_do_not_create_bullet_nodes() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE)
	b.set_meta("liquid_pin", Vector2(100, 100))
	b.set_meta("liquid_speed_override", CRUISE)
	b.set_physics_process(false)
	b.velocity = Vector2.RIGHT * CRUISE
	for i in 60:
		w["field"]._process(DT)
	var bullet_nodes: int = 0
	for c in w["root"].get_children():
		if c is Bullet:
			bullet_nodes += 1
	assert_eq(bullet_nodes, 1, "shed drops are field data only — no extra Bullet nodes")
	assert_gt(w["field"].drop_count(), 0)


func _flight_bullet(root: Node2D) -> Bullet:
	var bal := CombatBalance.load_defaults()
	var b := Bullet.new()
	b.muzzle_speed_mul = bal.get_float("bullet", "muzzle_speed_mul", b.muzzle_speed_mul)
	b.end_speed_mul = bal.get_float("bullet", "end_speed_mul", b.end_speed_mul)
	b.landing_seconds = bal.get_float("bullet", "landing_seconds", b.landing_seconds)
	b.setup(Vector2.ZERO, Vector2.RIGHT, CRUISE, 1.0, 0.8, 15.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	root.add_child(b)
	return b


func test_soft_ball_deforms_with_speed_profile_not_locked_teardrop() -> void:
	## Real speed profile (muzzle-fast -> slow). Soft ball should elongate
	## while fast and not keep a forced pointed-tail ratio every frame.
	var w := _world_with_field()
	var b := _flight_bullet(w["root"])
	var min_aspect := INF
	var max_aspect := 0.0
	var max_rear_ratio := 0.0
	var frames := 0
	for i in 120:
		b._physics_process(DT)
		w["field"]._sync_field(DT)
		if not is_instance_valid(b) or b.is_queued_for_deletion() or b.is_landing():
			break
		var id := b.get_instance_id()
		if not w["field"]._vis.has(id):
			continue
		var st: Dictionary = w["field"]._vis[id]
		var px: PackedFloat32Array = st["px"]
		var py: PackedFloat32Array = st["py"]
		var skin: PackedFloat32Array = st["skin"]
		var length := float(px[6]) - float(px[0])
		var side := absf(float(py[3]) - float(py[9]))
		var aspect := length / maxf(side, 0.001)
		min_aspect = minf(min_aspect, aspect)
		max_aspect = maxf(max_aspect, aspect)
		var eq := 0.5 * (float(skin[4]) + float(skin[12]))
		var rear := 0.5 * (float(skin[2]) + float(skin[14]))
		max_rear_ratio = maxf(max_rear_ratio, rear / maxf(eq, 0.001))
		frames += 1
	gut.p("frames=%d aspect %.2f..%.2f max rear/eq %.2f" % [frames, min_aspect, max_aspect, max_rear_ratio])
	assert_gt(frames, 30, "sampled the flight")
	assert_gt(max_aspect, 1.04, "motion visibly elongates the soft ball at some point")
	# Soft ball must not stay locked as a pointed teardrop (old threshold was <0.86).
	assert_gt(max_rear_ratio, 0.78, "rear polar samples stay soft, not needle-tapered all flight")


func test_drop_is_born_on_tail_tip_and_slips_back_slowly() -> void:
	var w := _world_with_field()
	var b := _flight_bullet(w["root"])
	var field: BulletLiquidField = w["field"]
	var born_lag := -1.0
	var born_age_frame := -1
	var lag_after := -1.0
	for i in 60:
		b._physics_process(DT)
		field._sync_field(DT)
		if b.is_landing():
			break
		if born_age_frame < 0 and field.drop_count() > 0:
			born_age_frame = i
			born_lag = float(field._drops[0]["lag"])
		elif born_age_frame >= 0 and i == born_age_frame + 6 and field.drop_count() > 0:
			lag_after = float(field._drops[0]["lag"])
	assert_gte(born_age_frame, 0, "a drop was squeezed out")
	assert_lt(born_lag, 1.0, "drop is born on the rear surface (merged)")
	assert_gt(lag_after, born_lag, "drop slips backward relative to the rear")
	assert_lt(lag_after, 12.0, "slip is slow at first so a neck is visible")
