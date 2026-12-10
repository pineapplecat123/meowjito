extends GutTest

## Teardrop rest shape + shed droplets into the shared metaball field.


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


func test_rest_point_pinches_tail_when_moving() -> void:
	var field := BulletLiquidField.new()
	add_child_autofree(field)
	var nose_still := field._rest_point(6, 0.0)
	var tail_still := field._rest_point(0, 0.0)
	assert_almost_eq(nose_still.length(), 1.0, 0.08, "still nose ~ unit circle")
	assert_almost_eq(tail_still.length(), 1.0, 0.08, "still tail ~ unit circle")
	var nose_fast := field._rest_point(6, 1.5)
	var tail_fast := field._rest_point(0, 1.5)
	var side_fast := field._rest_point(3, 1.5)  # -90 deg
	var rear_fast := field._rest_point(1, 1.5)  # -150 deg
	assert_gt(nose_fast.x, 0.9, "nose stays forward / round")
	assert_lt(absf(tail_fast.y), 0.05, "tail rest sits on the axis")
	assert_lt(absf(rear_fast.y), absf(side_fast.y) * 0.55, "rear rest pinches vs equator")
	assert_gt(absf(side_fast.y), 0.7, "equator rest stays plump")


func test_flight_skin_is_teardrop_not_long_capsule() -> void:
	var w := _world_with_field()
	var b := _spawn(w["root"], CRUISE)
	# Drive springs at cruise for a short settle.
	for i in 45:
		w["field"]._process(DT)
		b._physics_process(DT)
	var id := b.get_instance_id()
	assert_true(w["field"]._vis.has(id))
	var st: Dictionary = w["field"]._vis[id]
	var px: PackedFloat32Array = st["px"]
	var py: PackedFloat32Array = st["py"]
	var skin: PackedFloat32Array = st["skin"]
	var nose_r := float(skin[8])
	var side_r := 0.5 * (float(skin[4]) + float(skin[12]))
	var tail_span := absf(float(py[1]) - float(py[11]))
	var mid_span := absf(float(py[3]) - float(py[9]))
	var nose_span := absf(float(py[5]) - float(py[7]))
	gut.p("spans tail=%.2f mid=%.2f nose=%.2f | skin nose=%.2f side=%.2f | tip_x=%.2f" % [
		tail_span, mid_span, nose_span, nose_r, side_r, float(px[0])
	])
	assert_lt(tail_span, mid_span * 0.55, "tail nodes pinched vs equator (pointed rear)")
	assert_gt(mid_span, nose_span * 0.85, "equator stays plump vs nose shoulders")
	assert_gt(side_r, nose_r * 0.55, "polar shoulders stay plump — not a stretched capsule")
	assert_lt(nose_r, 2.4, "nose stretch stays bounded at 2x speed")
	assert_lt(float(px[0]), -0.9, "tail tip trails behind the center")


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
	assert_gt(w["field"].drop_count(), 0, "tail sheds droplets while flying")
	var seen: int = w["field"].drop_count()
	var r0: float = 0.0
	if seen > 0:
		r0 = float(w["field"]._drops[0]["radius"])
	# Let them age without new emission: mark landing so squeeze stops.
	# (Use a short life bullet that we force-land.)
	b._begin_landing()
	var max_r: float = r0
	var min_r: float = r0
	for i in 90:
		w["field"]._process(DT)
		for d in w["field"]._drops:
			max_r = maxf(max_r, float(d["radius"]))
			min_r = minf(min_r, float(d["radius"]))
	assert_lte(w["field"].drop_count(), seen, "no new drops while landing")
	# Either gone or clearly smaller.
	if w["field"].drop_count() > 0:
		assert_lt(min_r, r0 * 0.85, "surviving drops shrink over time")
	else:
		assert_eq(w["field"].drop_count(), 0, "drops despawn after shrinking")


func test_real_bullets_take_shader_slots_before_drops() -> void:
	var w := _world_with_field()
	# Fill with many short-lived drops by simulating a fast bullet, then
	# spawn enough real bullets to claim every slot.
	var seed_b := _spawn(w["root"], CRUISE)
	seed_b.set_meta("liquid_pin", Vector2(50, 50))
	seed_b.set_meta("liquid_speed_override", CRUISE)
	seed_b.set_physics_process(false)
	seed_b.velocity = Vector2.RIGHT * CRUISE
	for i in 120:
		w["field"]._process(DT)
	# Inject extras so drops alone would overflow MAX_BULLETS.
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
	# First `real.size()` slots must be the real bullets (larger radius ~15).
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


func test_teardrop_outline_stays_stable_through_whole_flight() -> void:
	## Real speed profile (muzzle-fast -> slow). Sample the rendered skin every
	## frame of the flight: the rear must stay tapered (pointed tail) and the
	## nose round, without periodic swings back to a round blob.
	var w := _world_with_field()
	var b := _flight_bullet(w["root"])
	var min_rear_ratio := INF
	var max_rear_ratio := 0.0
	var min_nose := INF
	var frames := 0
	for i in 120:
		b._physics_process(DT)
		w["field"]._sync_field(DT)
		if not is_instance_valid(b) or b.is_queued_for_deletion() or b.is_landing():
			break
		var id := b.get_instance_id()
		if not w["field"]._vis.has(id):
			continue
		var skin: PackedFloat32Array = w["field"]._vis[id]["skin"]
		var eq := 0.5 * (float(skin[4]) + float(skin[12]))
		# Rear-quarter polar samples (+-135 deg): small vs equator = tapered tail.
		var rear := 0.5 * (float(skin[2]) + float(skin[14]))
		var ratio := rear / maxf(eq, 0.001)
		min_rear_ratio = minf(min_rear_ratio, ratio)
		max_rear_ratio = maxf(max_rear_ratio, ratio)
		min_nose = minf(min_nose, float(skin[8]) / maxf(eq, 0.001))
		frames += 1
	gut.p("frames=%d rear/eq %.2f..%.2f  min nose/eq %.2f" % [frames, min_rear_ratio, max_rear_ratio, min_nose])
	assert_gt(frames, 30, "sampled the flight")
	assert_lt(max_rear_ratio, 0.86, "rear stays tapered (pointed tail) every frame")
	assert_gt(min_nose, 1.05, "nose stays the full round head every frame")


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
	assert_lt(born_lag, 1.0, "drop is born on the tail tip (merged)")
	# 0.1s later it has slipped back, but only a little: still near the tip.
	assert_gt(lag_after, born_lag, "drop slips backward relative to the tip")
	assert_lt(lag_after, 12.0, "slip is slow at first so a neck is visible")
