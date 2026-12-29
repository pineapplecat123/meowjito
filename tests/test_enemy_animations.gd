extends GutTest

## Monster locomotion (hop + squash & stretch + sway + shadow) and death shards.


func _stage_with_entities() -> Array:
	var entities := Node2D.new()
	add_child_autofree(entities)
	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var cam := Camera2D.new()
	entities.add_child(cam)
	stage.setup(null, null, null, null, null, entities, entities, null, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)
	return [stage, entities]


func _spawn(entities: Node2D, eid: String, pos: Vector2) -> Enemy:
	var cat := EnemyCatalog.load_default()
	var e := Enemy.new()
	entities.add_child(e)
	e.setup_from_catalog(cat.get_enemy(eid), null, pos)
	return e


func test_archetypes_match_catalog_ids() -> void:
	var cat := EnemyCatalog.load_default()
	assert_eq(cat.all_ids().size(), 19)
	assert_eq(str(cat.get_enemy("night_wine_imp").get("name")), "偷酒飞小鬼")
	assert_eq(str(cat.get_enemy("sin_day4_envy").get("name")), "嫉妒化身")
	assert_eq(str(cat.get_enemy("sin_day7_pride").get("name")), "傲慢化身")
	assert_eq(str(cat.get_enemy("night_hopper_demon").get("name")), "跳角恶魔")
	for fid in ["night_wine_imp", "sin_day4_envy", "sin_day7_pride"]:
		assert_eq(EnemyMotionFx.archetype_for(fid, str(cat.get_enemy(fid).get("tier"))), EnemyMotionFx.Archetype.FLOAT, fid)
	assert_eq(EnemyMotionFx.archetype_for("night_hopper_demon", "normal"), EnemyMotionFx.Archetype.HOPPER)
	for hid in ["boss_day7_archdemon", "night_elite_shell_demon", "night_shell_demon", "sin_day1_sloth", "sin_day3_gluttony", "sin_day6_wrath"]:
		assert_eq(EnemyMotionFx.archetype_for(hid, str(cat.get_enemy(hid).get("tier"))), EnemyMotionFx.Archetype.HEAVY, hid)
	for sid in ["day_mud_slime", "day_fruit_mouse", "night_imp", "night_pyro_demon"]:
		assert_eq(EnemyMotionFx.archetype_for(sid, "normal"), EnemyMotionFx.Archetype.SMALL, sid)
	assert_eq(EnemyMotionFx.archetype_for("night_imp", "normal", true), EnemyMotionFx.Archetype.HEAVY, "elite variant moves heavily")


func test_locomotion_squash_stretch_and_shadow_per_archetype() -> void:
	var apex := PI * 0.5
	var small := EnemyMotionFx.locomotion_pose("night_imp", "normal", false, true, false, apex)
	var heavy := EnemyMotionFx.locomotion_pose("boss_day7_archdemon", "boss", false, true, false, apex)
	var hopper := EnemyMotionFx.locomotion_pose("night_hopper_demon", "normal", false, true, false, apex)
	for p in [small, heavy, hopper]:
		assert_gt(float(p["sy"]), 1.0, "airborne vertical stretch")
		assert_lt(float(p["sx"]), 1.0, "airborne horizontal squeeze")
		assert_lt(float(p["shadow_scale"]), 1.0, "shadow shrinks at apex")
		assert_lt(float(p["shadow_alpha"]), 1.0, "shadow fades at apex")
	var small_land := EnemyMotionFx.locomotion_pose("night_imp", "normal", false, true, false, 0.0)
	var heavy_land := EnemyMotionFx.locomotion_pose("boss_day7_archdemon", "boss", false, true, false, 0.0)
	for p in [small_land, heavy_land]:
		assert_gt(float(p["sx"]), 1.0, "touchdown horizontal squash")
		assert_lt(float(p["sy"]), 1.0, "touchdown vertical squash")
		assert_almost_eq(float(p["lift_px"]), 0.0, 0.001)
		assert_almost_eq(float(p["shadow_scale"]), 1.0, 0.001)
	assert_gt(float(heavy_land["sx"]), float(small_land["sx"]), "heavy landing squash is stronger")
	assert_gt(float(hopper["lift_px"]), float(small["lift_px"]) * 2.0, "hopper springs much higher")
	assert_gt(EnemyMotionFx.phase_speed("night_imp"), EnemyMotionFx.phase_speed("boss_day7_archdemon", "boss"), "small mobs hop faster")
	# Floaters never land: height stays above zero across the cycle and stretch is gentle.
	var min_h := 1.0
	for i in 40:
		var fp := EnemyMotionFx.locomotion_pose("night_wine_imp", "normal", false, true, false, float(i) / 40.0 * TAU)
		min_h = minf(min_h, float(fp["lift_px"]))
		assert_lt(absf(float(fp["sy"]) - 1.0), 0.1)
	assert_gt(min_h, 0.0, "floating enemy never touches down")
	# Sway exists while moving.
	var sway := EnemyMotionFx.locomotion_pose("night_imp", "normal", false, true, false, PI * 0.25)
	assert_gt(absf(float(sway["rot"])), 0.01)


func test_sleeping_or_still_enemies_do_not_hop() -> void:
	for asleep in [true, false]:
		var p := EnemyMotionFx.locomotion_pose("sin_day1_sloth", "miniboss", false, false, asleep, 1.3, 0.4)
		assert_almost_eq(float(p["lift_px"]), 0.0, 0.001)
		assert_almost_eq(float(p["rot"]), 0.0, 0.001)
		assert_lt(absf(float(p["sy"]) - 1.0), 0.05, "only calm breathing")
	var moving_asleep := EnemyMotionFx.locomotion_pose("night_imp", "normal", false, true, true, PI * 0.5)
	assert_almost_eq(float(moving_asleep["lift_px"]), 0.0, 0.001, "sleep overrides movement")


func test_stage_applies_hop_and_shadow_scaling() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var e := _spawn(entities, "night_imp", Vector2(0, 0))
	e.velocity = Vector2(90, 0)
	var peak := 0.0
	var min_shadow := 99.0
	for i in 30:
		stage._sync_enemies(1.0 / 60.0)
		var vis = stage._enemy_pool[0]
		peak = maxf(peak, vis.sprite.global_position.y)
		min_shadow = minf(min_shadow, vis.shadow.scale.x)
	assert_gt(peak, 0.02, "moving enemy lifts off the ground")
	var base_shadow := (maxf(10.0, e.radius) * 2.1) * PerspectiveStage3D.WORLD_SCALE
	assert_lt(min_shadow, base_shadow * 0.95, "shadow shrinks while airborne")

	e.velocity = Vector2.ZERO
	for i in 3:
		stage._sync_enemies(1.0 / 60.0)
	var vis2 = stage._enemy_pool[0]
	assert_almost_eq(vis2.sprite.global_position.y, 0.0, 0.001, "standing enemy stays grounded")


func test_shard_palettes_sampled_for_all_19_and_counts() -> void:
	EnemyMotionFx.clear_palette_cache()
	var cat := EnemyCatalog.load_default()
	for eid in cat.all_ids():
		var pal := EnemyMotionFx.shard_palette(eid)
		assert_gt(pal.size(), 1, "palette sampled from %s art" % eid)
		var has_ink := false
		for c in pal:
			if c.r * 0.299 + c.g * 0.587 + c.b * 0.114 <= 0.25:
				has_ink = true
		assert_true(has_ink, "palette of %s includes ink outline" % eid)
		var tier := str(cat.get_enemy(eid).get("tier"))
		for seed_v in 30:
			var n := EnemyMotionFx.shard_count_for(tier, false, seed_v)
			if EnemyMotionFx.is_big_death(tier, false):
				assert_between(n, 16, 24, eid)
			else:
				assert_between(n, 8, 12, eid)
			var elite_n := EnemyMotionFx.shard_count_for(tier, true, seed_v)
			assert_between(elite_n, 16, 24)
			var life := EnemyMotionFx.shard_life_for(seed_v)
			assert_between(life, 0.35, 0.55)


func test_death_signal_bursts_shards_with_gravity_and_dissolves() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var e := _spawn(entities, "day_mud_slime", Vector2(40, 20))
	stage._process(0.016)
	assert_eq(stage.active_shard_count(), 0)
	e.died.emit(e)
	var n := stage.active_shard_count()
	assert_between(n, 8, 12, "normal enemy bursts into 8-12 shards")
	e.died.emit(e)
	assert_eq(stage.active_shard_count(), n, "same death is not burst twice")
	var flashes := 0
	for f in stage._flash_pool:
		if f.active:
			flashes += 1
	assert_eq(flashes, 1, "short white burst flash")
	var s0 = null
	for s in stage._shard_pool:
		if s.active:
			s0 = s
			break
	var vy0: float = s0.vel.y
	stage._step_death_fx(0.05)
	assert_lt(s0.vel.y, vy0, "gravity pulls shards down")
	stage._step_death_fx(0.10)
	assert_gt(stage.active_shard_count(), 0)
	stage._step_death_fx(0.45)
	assert_eq(stage.active_shard_count(), 0, "shards dissolve within 0.55s")


func test_dead_enemy_still_in_tree_bursts_without_signal_and_escape_does_not() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var boss := _spawn(entities, "boss_day7_archdemon", Vector2(0, 0))
	boss._alive = false
	stage._sync_enemies(0.016)
	assert_between(stage.active_shard_count(), 16, 24, "boss bursts into 16-24 shards via dead-state scan")
	stage._step_death_fx(0.016)
	assert_between(stage.active_shard_count(), 16, 24, "scan does not repeat the burst")

	var pair2 := _stage_with_entities()
	var stage2: PerspectiveStage3D = pair2[0]
	var mouse := _spawn(pair2[1], "day_fruit_mouse", Vector2(0, 0))
	mouse._alive = false
	mouse.burrowed = true
	stage2._sync_enemies(0.016)
	assert_eq(stage2.active_shard_count(), 0, "burrow escape is not a death burst")


func test_dense_kills_never_exceed_shard_pool_cap() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	stage._process(0.016)
	var peak := 0
	for wave in 6:
		for i in 25:
			var e := _spawn(entities, "boss_day7_archdemon" if i % 5 == 0 else "night_imp", Vector2(i * 10, wave * 10))
			e.died.emit(e)
			e.queue_free()
		peak = maxi(peak, stage.active_shard_count())
		assert_lte(stage.active_shard_count(), EnemyMotionFx.SHARD_POOL_CAP)
		stage._step_death_fx(0.05)
	assert_lte(peak, EnemyMotionFx.SHARD_POOL_CAP)
	assert_eq(stage._shard_pool.size(), EnemyMotionFx.SHARD_POOL_CAP, "pool is fixed size, no unbounded allocation")
	stage._step_death_fx(0.6)
	assert_eq(stage.active_shard_count(), 0)
