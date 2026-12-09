extends GutTest

var _design: DesignCatalog
var _bal: CombatBalance


func before_all() -> void:
	_design = DesignCatalog.new()
	assert_true(_design.reload())
	_bal = CombatBalance.load_defaults()


func _enemy(pos: Vector2, hp: float = 1000.0) -> Enemy:
	var e := Enemy.new()
	e.setup(_bal, null, pos)
	add_child_autofree(e)
	e.global_position = pos
	e.max_hp = hp
	e.hp = hp
	return e


func _bullet(ids: Array, pos: Vector2, dir: Vector2 = Vector2.RIGHT, speed: float = 600.0, dmg: float = 10.0) -> Bullet:
	var st := ShotState.merge(_design, ids)
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(pos, dir, speed, dmg, 5.0, 8.0, Color.WHITE)
	b.apply_shot_flags(st)
	return b


func _frames(n: int) -> void:
	for f in n:
		await get_tree().physics_frame


# ---- drop pool ----

func test_batch2_flags_live_in_drop_pool() -> void:
	for f in ["freeze", "poison", "bounce", "chain", "mark", "drill"]:
		assert_true(DesignCatalog.is_live_flag(f), "%s live" % f)
	for id in ["dry_ice", "nightshade", "rubber_bead", "thunder_fruit", "brand_ink", "corkscrew"]:
		assert_true(_design.ingredient_in_drop_pool(id), "%s in drop pool" % id)


func test_fear_confuse_still_not_live() -> void:
	assert_false(DesignCatalog.is_live_flag("fear"))
	assert_false(DesignCatalog.is_live_flag("confuse"))
	assert_false(DesignCatalog.is_live_flag("shock"))


# ---- params ----

func test_batch2_params_from_catalog_and_stack() -> void:
	assert_almost_eq(ShotState.merge(_design, ["dry_ice"]).freeze_duration(), 0.6, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["absolute_zero"]).freeze_duration(), 1.2, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["frost_bead"]).freeze_duration(), 0.35, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["dry_ice", "frost_bead"]).freeze_duration(), 0.95, 0.001)
	var p := ShotState.merge(_design, ["venom_melon"])
	assert_almost_eq(p.poison_dps(), 5.5, 0.001)
	assert_almost_eq(p.poison_duration(), 4.0, 0.001)
	assert_eq(ShotState.merge(_design, ["pingpong_candy"]).bounce_count(), 4)
	assert_eq(ShotState.merge(_design, ["rubber_bead", "jelly_orb"]).bounce_count(), 3)
	var c := ShotState.merge(_design, ["thunder_fruit"])
	assert_eq(c.chain_jumps(), 2)
	assert_almost_eq(c.chain_dmg_ratio(), 0.6, 0.001)
	assert_almost_eq(c.damage_multiplier(), 0.9, 0.001, "single_target_dmg_mul applied once in ShotState")
	var m := ShotState.merge(_design, ["blood_stamp"])
	assert_almost_eq(m.mark_duration(), 4.5, 0.001)
	assert_almost_eq(m.mark_vuln(), 0.3, 0.001)
	assert_eq(ShotState.merge(_design, ["auger_candy"]).drill_hits(), 3)
	assert_eq(ShotState.merge(_design, ["lemon"]).drill_hits(), 1)


func test_freeze_tradeoff_fire_rate() -> void:
	assert_almost_eq(ShotState.merge(_design, ["dry_ice"]).fire_rate_multiplier(), 0.9, 0.001)


# ---- freeze ----

func test_freeze_stops_movement_without_changing_slow_factor() -> void:
	var p := Node2D.new()
	add_child_autofree(p)
	p.global_position = Vector2(600, 300)
	var e := _enemy(Vector2(200, 300))
	e._player = p
	await _frames(3)
	var moving_from := e.global_position
	await _frames(5)
	assert_gt(e.global_position.distance_to(moving_from), 1.0, "enemy moves before freeze")
	e.apply_freeze(0.6)
	assert_true(e.is_frozen())
	assert_almost_eq(e._slow_factor, 1.0, 0.001, "freeze does not change slow factor")
	await get_tree().physics_frame
	var frozen_at := e.global_position
	await _frames(15)
	assert_almost_eq(e.global_position.distance_to(frozen_at), 0.0, 0.5, "frozen enemy stops")
	assert_almost_eq(e.velocity.length(), 0.0, 0.001)
	await _frames(30)
	assert_false(e.is_frozen(), "freeze expires")
	var after := e.global_position
	await _frames(5)
	assert_gt(e.global_position.distance_to(after), 1.0, "moves again after thaw")


func test_freeze_skips_contact_damage() -> void:
	var p := _FakePlayer.new()
	add_child_autofree(p)
	p.global_position = Vector2.ZERO
	var e := _enemy(Vector2(10, 0), 1000.0)
	e._player = p
	e.apply_freeze(1.0)
	await _frames(20)
	assert_almost_eq(p.hp, 100.0, 0.001, "frozen enemy deals no contact damage")


func test_bullet_freeze_hit_freezes_enemy() -> void:
	var e := _enemy(Vector2(300, 300))
	var b := _bullet(["absolute_zero"], Vector2(200, 300))
	await _frames(20)
	assert_true(e.is_frozen(), "freeze bullet freezes on hit")


# ---- poison ----

func test_poison_coexists_with_burn() -> void:
	var e := _enemy(Vector2.ZERO)
	e.apply_burn(4.0, 2.0)
	e.apply_poison(3.0, 3.0)
	assert_true(e.is_burning())
	assert_true(e.is_poisoned())
	var hp0 := e.hp
	await _frames(30)
	var lost := hp0 - e.hp
	assert_almost_eq(lost, 7.0 * 0.5, 0.6, "burn 4 + poison 3 dps over ~0.5s")


func test_bullet_poison_and_burn_both_applied() -> void:
	var e := _enemy(Vector2(300, 300))
	var b := _bullet(["nightshade", "chili"], Vector2(200, 300))
	await _frames(20)
	assert_true(e.is_poisoned())
	assert_true(e.is_burning())


# ---- bounce ----

func test_bounce_reflects_on_view_edge_and_counts() -> void:
	var b := _bullet(["rubber_bead"], Vector2.ZERO)
	var vr := b.view_rect()
	b.global_position = Vector2(vr.end.x - b.radius - 20.0, vr.get_center().y)
	b.velocity = Vector2(600.0, 0.0)
	assert_eq(b.bounces_left, 2)
	var bounced := false
	for f in 20:
		await get_tree().physics_frame
		if b.velocity.x < 0.0:
			bounced = true
			break
	assert_true(bounced, "reflects off right screen edge")
	assert_eq(b.bounces_left, 1, "edge bounce consumes one")
	assert_true(is_instance_valid(b) and not b._spent, "bullet stays alive while bounces remain")


func test_bounce_off_enemy_reflects_and_can_rehit_after_separation() -> void:
	var e := _enemy(Vector2(300, 300))
	var b := _bullet(["jelly_orb"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	assert_eq(b.bounces_left, 1)
	var frames := 0
	while b.velocity.x > 0.0 and frames < 30 and is_instance_valid(b):
		await get_tree().physics_frame
		frames += 1
	assert_lt(b.velocity.x, 0.0, "reflects off enemy")
	assert_eq(b.bounces_left, 0)
	assert_almost_eq(1000.0 - e.hp, 10.0, 0.01, "enemy hit once on bounce")
	assert_true(is_instance_valid(b) and not b.is_queued_for_deletion(), "bounce keeps bullet alive")
	# No bounces left. Put the bullet back on the left, heading toward the enemy again.
	for f in 10:
		await get_tree().physics_frame
	assert_true(b._hit_ids.is_empty(), "separated: enemy cleared from hit list")
	b.global_position = Vector2(200, 300)
	b.velocity = Vector2(600.0, 0.0)
	for f in 40:
		await get_tree().physics_frame
		if not is_instance_valid(b) or b.is_queued_for_deletion():
			break
	assert_almost_eq(1000.0 - e.hp, 20.0, 0.01, "same enemy hit again after separation")
	assert_true(not is_instance_valid(b) or b.is_queued_for_deletion(), "spent after bounces used up")


func test_chain_jumps_to_neighbors() -> void:
	var a := _enemy(Vector2(300, 300))
	var n1 := _enemy(Vector2(380, 300))
	var n2 := _enemy(Vector2(460, 300))
	var far := _enemy(Vector2(300, 1100))
	var b := _bullet(["thunder_fruit"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	for f in 30:
		await get_tree().physics_frame
		if a.hp < 1000.0:
			break
	await get_tree().physics_frame
	assert_almost_eq(1000.0 - a.hp, 10.0, 0.01, "direct hit")
	assert_almost_eq(1000.0 - n1.hp, 6.0, 0.01, "jump 1 = 0.6 x hit")
	assert_almost_eq(1000.0 - n2.hp, 6.0, 0.01, "jump 2 = 0.6 x hit")
	assert_almost_eq(far.hp, 1000.0, 0.01, "out of chain range")


func test_chain_does_not_apply_status_to_jumped_targets() -> void:
	var a := _enemy(Vector2(300, 300))
	var n1 := _enemy(Vector2(380, 300))
	var b := _bullet(["static_berry", "dry_ice"], Vector2(200, 300))
	for f in 30:
		await get_tree().physics_frame
		if a.hp < 1000.0:
			break
	await get_tree().physics_frame
	assert_true(a.is_frozen())
	assert_lt(n1.hp, 1000.0)
	assert_false(n1.is_frozen(), "chain jump carries no status")


# ---- mark ----

func test_mark_buffs_later_bullet_not_applying_hit() -> void:
	var e := _enemy(Vector2(300, 300))
	var b1 := _bullet(["brand_ink"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	for f in 30:
		await get_tree().physics_frame
		if e.hp < 1000.0:
			break
	assert_almost_eq(1000.0 - e.hp, 10.0, 0.01, "applying hit: no bonus")
	assert_true(e.is_marked())
	var hp1 := e.hp
	var b2 := _bullet(["lemon"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	for f in 30:
		await get_tree().physics_frame
		if e.hp < hp1:
			break
	assert_almost_eq(hp1 - e.hp, 12.0, 0.01, "later bullet: +20%")


func test_mark_reapply_keeps_stronger_vuln_and_refreshes_duration() -> void:
	var e := _enemy(Vector2.ZERO)
	e.apply_mark(4.5, 0.3, 1)
	e.apply_mark(2.0, 0.12, 2)
	assert_almost_eq(e.mark_vuln(), 0.3, 0.001, "weaker reapply keeps stronger")
	assert_almost_eq(e._mark_timer, 4.5, 0.001)
	e._mark_timer = 0.5
	e.apply_mark(3.0, 0.2, 3)
	assert_almost_eq(e._mark_timer, 3.0, 0.001, "duration refreshed")


# ---- drill ----

func test_drill_multi_hits_same_enemy_but_does_not_pierce() -> void:
	var a := _enemy(Vector2(300, 300))
	var behind := _enemy(Vector2(420, 300))
	var b := _bullet(["auger_candy"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	assert_eq(b.drill_hits, 3)
	await _frames(40)
	assert_almost_eq(1000.0 - a.hp, 30.0, 0.01, "3 judgements on the same enemy")
	assert_almost_eq(behind.hp, 1000.0, 0.01, "drill does not pass to next enemy")
	assert_true(not is_instance_valid(b) or b.is_queued_for_deletion(), "bullet spent after drill")


func test_drill_with_pierce_still_passes_to_next_enemy() -> void:
	var a := _enemy(Vector2(300, 300))
	var behind := _enemy(Vector2(420, 300))
	var b := _bullet(["corkscrew", "lemon"], Vector2(200, 300), Vector2.RIGHT, 600.0, 10.0)
	await _frames(40)
	assert_almost_eq(1000.0 - a.hp, 20.0, 0.01, "drill 2 on first enemy")
	assert_almost_eq(1000.0 - behind.hp, 20.0, 0.01, "pierce carries on, drill 2 on next enemy")


class _FakePlayer extends CharacterBody2D:
	var hp: float = 100.0

	func _ready() -> void:
		collision_layer = 1
		collision_mask = 0
		var cs := CollisionShape2D.new()
		var sh := CircleShape2D.new()
		sh.radius = 30.0
		cs.shape = sh
		add_child(cs)

	func is_alive() -> bool:
		return hp > 0.0

	func receive_hit(amount: float) -> void:
		hp -= amount
