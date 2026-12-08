extends GutTest

var _design: DesignCatalog
var _bal: CombatBalance


func before_all() -> void:
	_design = DesignCatalog.new()
	assert_true(_design.reload())
	_bal = CombatBalance.load_defaults()


func _enemy(pos: Vector2, player: Node2D = null) -> Enemy:
	var e := Enemy.new()
	e.setup(_bal, player, pos)
	add_child_autofree(e)
	e.global_position = pos
	return e


func test_charm_is_live_and_distinct_from_fear_confuse() -> void:
	assert_true(DesignCatalog.is_live_flag("charm"))
	assert_false(DesignCatalog.is_live_flag("fear"))
	assert_false(DesignCatalog.is_live_flag("confuse"))
	var st := ShotState.merge(_design, ["cupid_sugar"])
	assert_true(st.has_flag("charm"))
	assert_false(st.has_flag("fear"))
	assert_false(st.has_flag("confuse"))


func test_charm_duration_from_catalog_params_and_stacks() -> void:
	assert_almost_eq(ShotState.merge(_design, ["cupid_sugar"]).charm_duration(), 0.5, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["rose_syrup"]).charm_duration(), 0.9, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["charm_nectar"]).charm_duration(), 1.4, 0.001)
	# 同 flag 多件：params 相加
	assert_almost_eq(ShotState.merge(_design, ["cupid_sugar", "rose_syrup"]).charm_duration(), 1.4, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["lemon"]).charm_duration(), 0.0, 0.001)


func test_charm_tradeoff_reduces_damage() -> void:
	assert_almost_eq(ShotState.merge(_design, ["rose_syrup"]).damage_multiplier(), 0.92, 0.001)
	assert_almost_eq(ShotState.merge(_design, ["charm_nectar"]).damage_multiplier(), 0.88, 0.001)


func test_bullet_carries_charm_from_shot_state() -> void:
	var st := ShotState.merge(_design, ["charm_nectar"])
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2.ZERO, Vector2.RIGHT, 100.0, 1.0, 1.0, 8.0, Color.WHITE)
	b.apply_shot_flags(st)
	assert_almost_eq(b.charm_duration, 1.4, 0.001)


func test_bullet_hit_charms_enemy_then_expires() -> void:
	var st := ShotState.merge(_design, ["rose_syrup"])
	var e := _enemy(Vector2(200, 0))
	await get_tree().physics_frame
	var b := Bullet.new()
	add_child_autofree(b)
	b.setup(Vector2(120, 0), Vector2.RIGHT, 600.0, 0.1, 2.0, 8.0, Color.WHITE)
	b.apply_shot_flags(st)
	var frames := 0
	while not e.is_charmed() and frames < 30:
		await get_tree().physics_frame
		frames += 1
	assert_true(e.is_charmed(), "bullet with charm should charm on hit")
	assert_lte(e.charm_time_left(), 0.9 + 0.001)
	for f in 70:
		await get_tree().physics_frame
	assert_false(e.is_charmed(), "charm expires after duration")


func test_charmed_enemy_does_not_chase_or_hurt_player() -> void:
	var p := _FakePlayer.new()
	add_child_autofree(p)
	p.global_position = Vector2.ZERO
	var e := _enemy(Vector2(60, 0), p)
	e.apply_charm(2.0)
	await get_tree().physics_frame
	var start := e.global_position
	for f in 20:
		await get_tree().physics_frame
	# 没有其他敌人：原地等，不靠近玩家
	assert_almost_eq(e.global_position.distance_to(start), 0.0, 1.0)
	assert_almost_eq(p.hp, 100.0, 0.001, "charmed enemy must not damage player")


func test_charmed_enemy_attacks_other_enemy() -> void:
	var p := _FakePlayer.new()
	add_child_autofree(p)
	p.global_position = Vector2(-400, 0)
	var ally := _enemy(Vector2(0, 0), p)
	var foe := _enemy(Vector2(140, 0), p)
	ally.apply_charm(3.0)
	var foe_hp := foe.hp
	await get_tree().physics_frame
	var d0 := ally.global_position.distance_to(foe.global_position)
	for f in 10:
		await get_tree().physics_frame
	assert_lt(ally.global_position.distance_to(foe.global_position), d0, "charmed moves toward other enemy")
	for f in 120:
		await get_tree().physics_frame
		if not is_instance_valid(foe) or not foe.is_alive() or foe.hp < foe_hp:
			break
	var foe_alive := is_instance_valid(foe) and foe.is_alive()
	assert_true(not foe_alive or foe.hp < foe_hp, "charmed enemy damages other enemy on contact")
	assert_almost_eq(p.hp, 100.0, 0.001)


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
