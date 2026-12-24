extends GutTest

var _catalog: EnemyCatalog
var _bal: CombatBalance


func before_all() -> void:
	_catalog = EnemyCatalog.load_default()
	_bal = CombatBalance.load_defaults()


func after_each() -> void:
	get_tree().paused = false


func _make_player(pos: Vector2 = Vector2.ZERO) -> Player:
	var p := Player.new()
	var inv := Inventory.new()
	var design := DesignCatalog.new()
	design.reload()
	var deck := AmmoDeck.new()
	var bullets := Node2D.new()
	add_child_autofree(bullets)
	p.setup(inv, _bal, bullets, func() -> Array: return [], deck, design, "tin")
	p.combat_locked = true
	p.global_position = pos
	add_child_autofree(p)
	return p


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c
	return null


func test_catalog_loads_all_19_enemies_and_validates() -> void:
	assert_eq(_catalog.count(), 19, "must load all 19 enemies")
	var errs := _catalog.validate()
	assert_eq(errs.size(), 0, "catalog validation errors: %s" % str(errs))
	var expected := [
		"day_mud_slime", "day_tin_beetle", "day_fruit_mouse", "day_thorn_vine",
		"sin_day1_sloth", "sin_day2_greed", "sin_day3_gluttony", "sin_day4_envy",
		"sin_day5_lust", "sin_day6_wrath", "sin_day7_pride",
		"night_imp", "night_wine_imp", "night_shell_demon", "night_hopper_demon",
		"night_pyro_demon", "night_ooze_demon", "night_elite_shell_demon", "boss_day7_archdemon",
	]
	for eid in expected:
		assert_true(_catalog.has_enemy(eid), "missing enemy id: %s" % eid)


func test_spawner_pools_and_daily_bosses() -> void:
	# Day wild unlock progression
	var d1_day := _catalog.weighted_pool("day", 1)
	assert_eq(d1_day.size(), 2, "Day 1 wild pool: mud_slime + tin_beetle")
	var d3_day := _catalog.weighted_pool("day", 3)
	assert_eq(d3_day.size(), 4, "Day 3 wild pool: all 4 wild mobs")

	# Seven deadly sins daily mini-bosses Day 1..7
	var expected_sins := [
		"sin_day1_sloth", "sin_day2_greed", "sin_day3_gluttony", "sin_day4_envy",
		"sin_day5_lust", "sin_day6_wrath", "sin_day7_pride",
	]
	for d in range(1, 8):
		var sin_def := _catalog.sin_boss_for_day(d)
		assert_eq(str(sin_def.get("id", "")), expected_sins[d - 1], "Day %d sin boss" % d)

	# Night unlock progression & Day 7 Archdemon
	assert_eq(_catalog.weighted_pool("night", 1).size(), 2, "Night 1: imp + wine_imp")
	assert_eq(_catalog.weighted_pool("night", 3).size(), 4, "Night 3: + shell + hopper")
	assert_eq(_catalog.weighted_pool("night", 5).size(), 7, "Night 5: + pyro + ooze + elite_shell")
	assert_eq(int(_catalog.get_enemy("night_wine_imp").get("group_size", 0)), 3)
	assert_true(_catalog.night_boss_for_day(6).is_empty(), "No archdemon on Night 6")
	assert_eq(str(_catalog.night_boss_for_day(7).get("id", "")), "boss_day7_archdemon")


func test_frontal_damage_reduction_and_tin_beetle_recoil() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(200, 0))

	# 1. Tin beetle: first hit triggers recoil + 1.2s guard, second frontal hit takes 40% damage
	var beetle := Enemy.new()
	beetle.setup_from_catalog(_catalog.get_enemy("day_tin_beetle"), player, Vector2.ZERO, null, Vector2.ZERO, holder)
	beetle.facing_dir = Vector2.RIGHT
	holder.add_child(beetle)
	var x0 := beetle.global_position.x
	beetle.receive_hit(2.0, true, Vector2.LEFT) # hit moving left -> pushes beetle left
	assert_almost_eq(beetle.global_position.x, x0 - 42.0, 0.5, "tin beetle recoils 42px")
	assert_true(beetle.is_shell_guard_active(), "tin beetle guard active after hit")
	var hp_mid := beetle.hp
	beetle.receive_hit(5.0, true, Vector2.LEFT) # frontal hit while facing RIGHT
	assert_almost_eq(hp_mid - beetle.hp, 2.0, 0.05, "frontal hit takes 0.4x damage")
	var hp_rear := beetle.hp
	beetle.receive_hit(5.0, true, Vector2.RIGHT) # rear hit while facing RIGHT
	assert_almost_eq(hp_rear - beetle.hp, 5.0, 0.05, "rear hit takes full damage")

	# 2. Night shell demon (50% DR) and Pride (50% DR)
	var shell := Enemy.new()
	shell.setup_from_catalog(_catalog.get_enemy("night_shell_demon"), player, Vector2(0, 60), null, Vector2.ZERO, holder)
	shell.facing_dir = Vector2.RIGHT
	holder.add_child(shell)
	var s0 := shell.hp
	shell.receive_hit(10.0, true, Vector2.LEFT)
	assert_almost_eq(s0 - shell.hp, 5.0, 0.05, "shell demon frontal 50% DR")

	var pride := Enemy.new()
	pride.setup_from_catalog(_catalog.get_enemy("sin_day7_pride"), player, Vector2(0, 120), null, Vector2.ZERO, holder)
	pride.facing_dir = Vector2.RIGHT
	holder.add_child(pride)
	var p0 := pride.hp
	pride.receive_hit(10.0, true, Vector2.LEFT)
	assert_almost_eq(p0 - pride.hp, 5.0, 0.05, "pride frontal 50% DR")


func test_fruit_mouse_flees_and_burrows_without_death_signal() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(650, 0))
	var mouse := Enemy.new()
	mouse.setup_from_catalog(_catalog.get_enemy("day_fruit_mouse"), player, Vector2(760, 0), null, Vector2.ZERO, holder)
	holder.add_child(mouse)
	var died_flag := [false]
	var escaped_flag := [false]
	mouse.died.connect(func(_e: Enemy) -> void: died_flag[0] = true)
	mouse.escaped.connect(func(_e: Enemy) -> void: escaped_flag[0] = true)
	for _i in 90:
		if not mouse.is_alive():
			break
		mouse._physics_process(0.1)
	assert_true(mouse.burrowed, "fruit mouse should burrow after 8s and >=750px from bar")
	assert_true(escaped_flag[0], "escaped signal emitted")
	assert_false(died_flag[0], "burrowed mouse must not emit died")


func test_hazard_zones_thorn_vine_pyro_and_ooze() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(100, 0))

	# Thorn vine casts slow patch
	var vine := Enemy.new()
	vine.setup_from_catalog(_catalog.get_enemy("day_thorn_vine"), player, Vector2.ZERO, null, Vector2.ZERO, holder)
	holder.add_child(vine)
	vine._skill_timer = 0.0
	vine._physics_process(0.05)
	var slow_zones := 0
	for c in holder.get_children():
		if c is HazardZone and (c as HazardZone).kind == "slow_patch":
			slow_zones += 1
			(c as HazardZone)._physics_process(0.05)
	assert_gt(slow_zones, 0, "thorn vine spawns slow patch")
	assert_lt(player.external_slow_factor(), 0.7, "slow patch slows player")

	# Pyro demon casts fire pool that damages player
	var pyro := Enemy.new()
	pyro.setup_from_catalog(_catalog.get_enemy("night_pyro_demon"), player, Vector2(0, 80), null, Vector2.ZERO, holder)
	holder.add_child(pyro)
	pyro._skill_timer = 0.0
	pyro._physics_process(0.05)
	var hp_before := player.hp
	var fire_zones := 0
	for c in holder.get_children():
		if c is HazardZone and (c as HazardZone).kind == "fire_pool":
			fire_zones += 1
			(c as HazardZone)._physics_process(0.5)
	assert_gt(fire_zones, 0, "pyro demon spawns fire pool")
	assert_lt(player.hp, hp_before, "fire pool deals dps to player")

	# Ooze demon leaves slow puddle on death
	var ooze := Enemy.new()
	ooze.setup_from_catalog(_catalog.get_enemy("night_ooze_demon"), player, Vector2(260, 0), null, Vector2.ZERO, holder)
	holder.add_child(ooze)
	var before_count := holder.get_child_count()
	ooze.receive_hit(999.0)
	assert_gt(holder.get_child_count(), before_count, "ooze demon spawns death puddle")


func test_sloth_greed_gluttony_envy_lust_wrath_pride_mechanics() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(90, 0))

	# 1. Sloth: sleeps until damaged, then slow aura + roll charge
	var sloth := Enemy.new()
	sloth.setup_from_catalog(_catalog.get_enemy("sin_day1_sloth"), player, Vector2.ZERO, null, Vector2.ZERO, holder)
	holder.add_child(sloth)
	assert_true(sloth.asleep, "sloth starts asleep")
	sloth._physics_process(0.1)
	assert_eq(sloth.velocity, Vector2.ZERO)
	sloth.receive_hit(1.0)
	assert_false(sloth.asleep, "sloth wakes up on damage")
	sloth._skill_timer = 0.0
	sloth._physics_process(0.05)
	assert_lt(player.external_slow_factor(), 0.7, "sloth slow aura affects player")
	sloth._physics_process(0.05)
	assert_gt(sloth.velocity.length(), 120.0, "sloth rolls at high speed")

	# 2. Gluttony: eats nearby GroundPickup, heals & grows
	var glut := Enemy.new()
	glut.setup_from_catalog(_catalog.get_enemy("sin_day3_gluttony"), player, Vector2(500, 0), null, Vector2.ZERO, holder)
	holder.add_child(glut)
	var pickup := GroundPickup.new()
	pickup.setup("lemon")
	pickup.global_position = Vector2(510, 0)
	holder.add_child(pickup)
	var r0 := glut.radius
	glut._physics_process(0.05)
	assert_eq(glut.devour_stacks, 1, "gluttony devours nearby pickup")
	assert_gt(glut.radius, r0, "gluttony grows on devour")
	assert_true(glut.devoured_props.has("lemon"))

	# 3. Envy: fires mimic projectile copying player flags
	player._current_load = ["lemon"]
	var envy := Enemy.new()
	envy.setup_from_catalog(_catalog.get_enemy("sin_day4_envy"), player, Vector2(300, 0), null, Vector2.ZERO, holder)
	holder.add_child(envy)
	envy._skill_timer = 0.0
	envy._physics_process(0.05)
	var mimic_found := false
	for c in holder.get_children():
		if c is EnemyProjectile and (c as EnemyProjectile).kind == "mimic":
			mimic_found = true
	assert_true(mimic_found, "envy fires mimic projectile")

	# 4. Lust: charm orb inverts player controls on hit
	var lust := Enemy.new()
	lust.setup_from_catalog(_catalog.get_enemy("sin_day5_lust"), player, Vector2(180, 0), null, Vector2.ZERO, holder)
	holder.add_child(lust)
	lust._skill_timer = 0.0
	lust._physics_process(0.05)
	for c in holder.get_children():
		if c is EnemyProjectile and (c as EnemyProjectile).kind == "charm_orb":
			(c as EnemyProjectile).global_position = player.global_position
			(c as EnemyProjectile)._physics_process(0.016)
	assert_true(player.is_control_inverted(), "lust charm orb inverts player controls")

	# 5. Wrath: low HP speedup + charge slams fire pool
	var wrath := Enemy.new()
	wrath.setup_from_catalog(_catalog.get_enemy("sin_day6_wrath"), player, Vector2(0, 220), null, Vector2.ZERO, holder)
	holder.add_child(wrath)
	var full_spd := wrath.effective_move_speed()
	wrath.hp = wrath.max_hp * 0.25
	assert_gt(wrath.effective_move_speed(), full_spd * 1.4, "wrath speeds up at low HP")
	wrath._skill_timer = 0.0
	wrath._physics_process(0.05) # enter windup
	wrath._physics_process(0.70) # finish windup -> charge
	wrath._physics_process(0.70) # finish charge -> slam fire pool
	var wrath_fires := 0
	for c in holder.get_children():
		if c is HazardZone and (c as HazardZone).kind == "fire_pool":
			wrath_fires += 1
	assert_gt(wrath_fires, 0, "wrath charge slams a fire pool")

	# 6. Pride: 8-way radial burst
	var pride := Enemy.new()
	pride.setup_from_catalog(_catalog.get_enemy("sin_day7_pride"), player, Vector2(-200, 0), null, Vector2.ZERO, holder)
	holder.add_child(pride)
	pride._skill_timer = 0.0
	pride._physics_process(0.05)
	var pride_orbs := 0
	for c in holder.get_children():
		if c is EnemyProjectile and (c as EnemyProjectile).kind == "pride_ring":
			pride_orbs += 1
	assert_eq(pride_orbs, 8, "pride fires 8-way radial burst")


func test_wine_imp_steal_and_knockback_drop() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(300, 0))
	var dn := DayNightCycle.new()
	dn.bar_bottles = 3
	var imp := Enemy.new()
	imp.setup_from_catalog(_catalog.get_enemy("night_wine_imp"), player, Vector2(10, 0), dn, Vector2.ZERO, holder)
	holder.add_child(imp)
	var dropped := [false]
	imp.wine_dropped.connect(func(_e: Enemy, _p: Vector2) -> void: dropped[0] = true)
	imp._physics_process(0.05)
	assert_true(imp.carrying_bottle, "wine imp steals bottle near bar")
	assert_eq(dn.bar_bottles, 2)
	imp.apply_knockback(Vector2.RIGHT, 65.0)
	assert_false(imp.carrying_bottle, "knockback >= 60 drops wine bottle")
	assert_true(dropped[0], "wine_dropped signal emitted")


func test_archdemon_3phase_transitions_and_fire_ring_gap() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var player := _make_player(Vector2(200, 0))
	var dn := DayNightCycle.new()
	dn.bar_bottles = 3
	var boss := Enemy.new()
	boss.setup_from_catalog(_catalog.get_enemy("boss_day7_archdemon"), player, Vector2.ZERO, dn, Vector2(0, 400), holder)
	holder.add_child(boss)

	# Phase 1: summon 3 night_wine_imp
	var summoned := [0]
	boss.summon_requested.connect(func(_e: Enemy, sid: String, cnt: int) -> void:
		if sid == "night_wine_imp":
			summoned[0] += cnt
	)
	boss._skill_timer = 0.0
	boss._physics_process(0.05)
	assert_eq(boss.archdemon_phase, 1)
	assert_eq(summoned[0], 3, "Phase 1 summons 3 night_wine_imp")

	# Phase 2 (50-25% HP): fire ring with 55 deg safe gap
	boss.hp = boss.max_hp * 0.4
	boss._skill_timer = 0.0
	boss._physics_process(0.05)
	assert_eq(boss.archdemon_phase, 2)
	boss._skill_timer = 0.0
	boss._physics_process(0.05)
	var ring: HazardZone = null
	for c in holder.get_children():
		if c is HazardZone and (c as HazardZone).kind == "fire_ring":
			ring = c
	assert_not_null(ring, "Phase 2 casts fire_ring")
	var safe_pt := ring.global_position + Vector2.from_angle(ring.gap_angle_rad) * (ring.radius * 0.75)
	var burn_pt := ring.global_position + Vector2.from_angle(ring.gap_angle_rad + PI) * (ring.radius * 0.75)
	assert_false(ring.contains_point(safe_pt), "safe gap must not burn player")
	assert_true(ring.contains_point(burn_pt), "fire ring band must burn player")

	# Phase 3 (<=25% HP): steals all remaining wine bottles and flees at 118 speed
	boss.hp = boss.max_hp * 0.2
	boss._physics_process(0.05)
	assert_eq(boss.archdemon_phase, 3)
	assert_eq(dn.bar_bottles, 0, "Phase 3 steals all remaining bottles")
	assert_eq(boss.carried_bottles, 3)
	assert_true(boss.carrying_bottle)
	assert_almost_eq(boss.velocity.length(), 118.0, 1.0, "Phase 3 flees at speed 118")


func test_combat_run_catalog_drops_and_spawner_wiring() -> void:
	var run := _main_run()
	assert_not_null(run)
	await get_tree().process_frame
	run._player.combat_locked = true
	run._player.global_position = run.bar_zone_center() + Vector2(0, -600)

	# Day tin beetle guaranteed 1-2 cup materials
	var mats0 := run.camp.carried_cup_materials
	var beetle := run.phase_spawner.spawn_enemy_by_id("day_tin_beetle", run._player.global_position + Vector2(120, 0))
	assert_not_null(beetle)
	beetle.receive_hit(9999.0)
	await get_tree().process_frame
	assert_true(run.camp.carried_cup_materials >= mats0 + 1 and run.camp.carried_cup_materials <= mats0 + 2, "tin beetle drops 1-2 cup materials")

	# Night elite shell demon guaranteed 25-35 gold
	var gold0 := run.camp.gold
	var elite := run.phase_spawner.spawn_enemy_by_id("night_elite_shell_demon", run._player.global_position + Vector2(160, 0))
	assert_not_null(elite)
	elite.receive_hit(9999.0)
	await get_tree().process_frame
	var gained := run.camp.gold - gold0
	assert_true(gained >= 25 and gained <= 35, "elite shell demon drops 25-35 gold (got %d)" % gained)
