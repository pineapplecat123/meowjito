extends GutTest

## Monster locomotion (hop + squash & stretch + sway + shadow),
## hit feedback (solid-white shader flash + directional squash/jitter + sparks),
## and death juice (0.07s swell telegraph + outlined bouncing shards + decals +
## shockwave rings + radial rays + screen shake + safe elite/boss hitstop).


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
	var min_h := 1.0
	for i in 40:
		var fp := EnemyMotionFx.locomotion_pose("night_wine_imp", "normal", false, true, false, float(i) / 40.0 * TAU)
		min_h = minf(min_h, float(fp["lift_px"]))
		assert_lt(absf(float(fp["sy"]) - 1.0), 0.1)
	assert_gt(min_h, 0.0, "floating enemy never touches down")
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


func test_hit_feedback_flash_directional_squash_jitter_and_sparks() -> void:
	# Pure math checks for solid-white flash (~0.07s), directional squash (1.28, 0.74), and 3~5px jitter.
	var p_vert := EnemyMotionFx.hit_feedback_pose(0.0, Vector2.DOWN, 50)
	assert_true(bool(p_vert["active"]))
	assert_almost_eq(float(p_vert["flash_amount"]), 1.0, 0.001, "solid pure white at hit frame")
	assert_almost_eq(float(p_vert["sx"]), 1.28, 0.001, "vertical impact widens X to 1.28")
	assert_almost_eq(float(p_vert["sy"]), 0.74, 0.001, "vertical impact squashes Y to 0.74")
	var off0: Vector2 = p_vert["offset_px"]
	assert_between(off0.length(), 3.0, 5.5, "hit micro-kick/jitter is 3~5px")

	var p_horiz := EnemyMotionFx.hit_feedback_pose(0.0, Vector2.RIGHT, 25)
	assert_almost_eq(float(p_horiz["sx"]), 0.74, 0.001, "horizontal impact compresses X to 0.74")
	assert_almost_eq(float(p_horiz["sy"]), 1.28, 0.001, "horizontal impact stretches Y to 1.28")

	var p_after_flash := EnemyMotionFx.hit_feedback_pose(0.075, Vector2.DOWN, 50)
	assert_almost_eq(float(p_after_flash["flash_amount"]), 0.0, 0.001, "solid white flash finishes by ~0.07s")
	assert_true(bool(p_after_flash["active"]), "squash still recovering until 0.12s")

	var p_done := EnemyMotionFx.hit_feedback_pose(0.13, Vector2.DOWN, 50)
	assert_false(bool(p_done["active"]))
	assert_almost_eq(float(p_done["sx"]), 1.0, 0.001)
	assert_almost_eq(float(p_done["sy"]), 1.0, 0.001)

	# Stage integration: solid-white ShaderMaterial + sparks (3~5) + armored silver/gold distinction.
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var slime := _spawn(entities, "day_mud_slime", Vector2(0, 0))
	slime.max_hp = 500.0
	slime.hp = 500.0
	stage._process(0.016)
	var base_scale_x: float = stage._enemy_pool[0].sprite.scale.x

	slime.receive_hit(10.0, true, Vector2.DOWN, 0.0)
	stage._sync_enemies(0.016)
	var vis = stage._enemy_pool[0]
	assert_not_null(vis.flash_mat, "enemy sprite uses ShaderMaterial for solid white flash")
	assert_almost_eq(float(vis.flash_mat.get_shader_parameter("flash_amount")), 1.0, 0.001, "shader flash_amount hits 1.0")
	assert_gt(vis.sprite.scale.x, base_scale_x * 1.15, "vertical hit stretches sprite X")
	assert_between(stage.active_spark_count(), 3, 5, "normal hit emits 3~5 sparks")
	var normal_armored := false
	for sp in stage._spark_pool:
		if sp.active and sp.armored:
			normal_armored = true
	assert_false(normal_armored, "regular enemy sparks use standard high-contrast palette")

	# Advance past 0.07s flash and 0.14s sparks
	for i in 12:
		stage._sync_enemies(0.016)
		stage._step_death_fx(0.016)
	assert_almost_eq(float(vis.flash_mat.get_shader_parameter("flash_amount")), 0.0, 0.001, "flash clears after 0.07s")
	assert_eq(stage.active_spark_count(), 0, "sparks fade out within ~0.14s")

	# Armored enemy (Tin Beetle / Shell Demon / Pride) gets silver/gold sparks.
	var beetle := _spawn(entities, "day_tin_beetle", Vector2(80, 0))
	beetle.max_hp = 500.0
	beetle.hp = 500.0
	stage._process(0.016)
	beetle.receive_hit(10.0, true, Vector2.LEFT, 0.0)
	assert_between(stage.active_spark_count(), 3, 5, "armored hit emits 3~5 sparks")
	var armored_sparks := 0
	for sp in stage._spark_pool:
		if sp.active and sp.armored:
			armored_sparks += 1
	assert_between(armored_sparks, 3, 5, "armored enemy sparks flagged for silver/gold tint")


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
			assert_between(life, 0.55, 0.75)


func test_death_telegraph_swell_then_layered_bouncing_shards_decal_ring_rays_shake() -> void:
	# Pure telegraph pose verification
	var t0 := EnemyMotionFx.death_telegraph_pose(0.0)
	assert_almost_eq(float(t0["scale"]), 1.0, 0.001)
	assert_almost_eq(float(t0["invert_amount"]), 1.0, 0.001, "frame-1 B&W invert flash")
	var t_mid := EnemyMotionFx.death_telegraph_pose(0.04)
	assert_gt(float(t_mid["scale"]), 1.15, "swells toward 1.25x")
	assert_almost_eq(float(t_mid["flash_amount"]), 1.0, 0.001, "solid pure white during telegraph")
	var t_end := EnemyMotionFx.death_telegraph_pose(EnemyMotionFx.DEATH_TELEGRAPH_LIFE)
	assert_almost_eq(float(t_end["scale"]), 1.25, 0.001, "peaks at 1.25x")
	assert_true(bool(t_end["done"]))

	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var e := _spawn(entities, "day_mud_slime", Vector2(40, 20))
	stage._process(0.016)
	assert_eq(stage.active_shard_count(), 0)
	e.died.emit(e)
	# Immediately after death: telegraph is active, shards have NOT burst yet!
	assert_eq(stage.active_telegraph_count(), 1, "death starts 0.07s swell telegraph")
	assert_eq(stage.active_shard_count(), 0, "shards wait until telegraph completes")
	# Duplicate died signal must not spawn a second telegraph
	e.died.emit(e)
	assert_eq(stage.active_telegraph_count(), 1, "same death is not triggered twice")

	# Step partway through telegraph: still swelling, still 0 shards
	stage._step_death_fx(0.03)
	assert_eq(stage.active_telegraph_count(), 1)
	assert_eq(stage.active_shard_count(), 0)

	# Finish telegraph -> snap burst!
	stage._step_death_fx(0.05)
	assert_eq(stage.active_telegraph_count(), 0, "telegraph finishes and hides")
	var n := stage.active_shard_count()
	assert_between(n, 8, 12, "normal enemy bursts into 8-12 shards")
	assert_eq(stage.active_decal_count(), 1, "ground ink splatter decal spawns")
	assert_eq(stage.active_ring_count(), 1, "normal kill spawns 1 shockwave ring")
	assert_between(stage.active_ray_count(), 4, 6, "normal kill spawns 4-6 radial burst rays")
	assert_gt(stage.current_shake_px(), 0.5, "normal kill triggers subtle screen shake")
	assert_false(stage.is_hitstop_active(), "normal kill does not trigger hitstop")

	# Check layered shard sizes (both large primary chunks and smaller debris)
	var large_n := 0
	var small_n := 0
	for s in stage._shard_pool:
		if s.active:
			if s.is_large:
				large_n += 1
			else:
				small_n += 1
	assert_gt(large_n, 0, "burst includes large primary shards")
	assert_gt(small_n, 0, "burst includes medium/small debris")

	# Step shards through flight & ground bounce
	var bounced := false
	for i in 35:
		stage._step_death_fx(0.02)
		for s in stage._shard_pool:
			if s.active and s.bounces >= 1:
				bounced = true
	assert_true(bounced, "shards bounce on the ground at least once")
	# Shards dissolve by ~0.75s, decals dissolve by ~0.80s
	stage._step_death_fx(0.30)
	assert_eq(stage.active_shard_count(), 0, "shards dissolve within 0.75s")
	assert_eq(stage.active_ring_count(), 0, "rings dissolve within 0.16s")
	assert_eq(stage.active_ray_count(), 0, "rays dissolve within 0.15s")
	assert_eq(stage.active_decal_count(), 0, "decals dissolve within 0.80s")


func test_elite_and_boss_kill_double_ring_strong_shake_and_safe_hitstop() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var boss := _spawn(entities, "boss_day7_archdemon", Vector2(0, 0))
	stage._process(0.016)
	boss._alive = false
	stage._sync_enemies(0.016)
	assert_eq(stage.active_telegraph_count(), 1, "dead-state scan starts boss telegraph")
	stage._step_death_fx(0.08)
	assert_between(stage.active_shard_count(), 16, 24, "boss bursts into 16-24 shards")
	assert_eq(stage.active_ring_count(), 2, "boss kill spawns double concentric shockwave rings")
	assert_between(stage.active_ray_count(), 6, 8, "boss kill spawns 6-8 radial rays")
	assert_gte(stage.current_shake_px(), EnemyMotionFx.SHAKE_BIG_PX - 0.1, "boss kill triggers stronger screen shake")
	assert_true(stage.is_hitstop_active(), "boss kill triggers brief visual hitstop")
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "hitstop never mutates Engine.time_scale")

	# Step past hitstop (~0.04s) and verify cooldown prevents immediate re-trigger
	stage._process(0.05)
	assert_false(stage.is_hitstop_active(), "hitstop ends cleanly within ~0.04s")
	var boss2 := _spawn(entities, "sin_day6_wrath", Vector2(50, 0))
	boss2.died.emit(boss2)
	stage._step_death_fx(0.08)
	assert_false(stage.is_hitstop_active(), "hitstop cooldown (>=0.25s) prevents back-to-back freezes")

	# Burrow escape must still not trigger death burst
	var pair2 := _stage_with_entities()
	var stage2: PerspectiveStage3D = pair2[0]
	var mouse := _spawn(pair2[1], "day_fruit_mouse", Vector2(0, 0))
	mouse._alive = false
	mouse.burrowed = true
	stage2._sync_enemies(0.016)
	assert_eq(stage2.active_telegraph_count(), 0, "burrow escape does not start death telegraph")
	assert_eq(stage2.active_shard_count(), 0, "burrow escape is not a death burst")


func test_dense_kills_and_hits_strictly_respect_all_pool_caps() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	stage._process(0.016)
	var peak_shards := 0
	for wave in 8:
		for i in 25:
			var e := _spawn(entities, "boss_day7_archdemon" if i % 5 == 0 else "night_imp", Vector2(i * 10, wave * 10))
			e.receive_hit(5.0, true, Vector2.RIGHT, 0.0)
			e.died.emit(e)
			e.queue_free()
		stage._step_death_fx(0.08)
		peak_shards = maxi(peak_shards, stage.active_shard_count())
		assert_lte(stage.active_shard_count(), EnemyMotionFx.SHARD_POOL_CAP)
		assert_lte(stage.active_spark_count(), EnemyMotionFx.HIT_SPARK_POOL_CAP)
		assert_lte(stage.active_telegraph_count(), EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP)
		assert_lte(stage.active_ring_count(), EnemyMotionFx.RING_POOL_CAP)
		assert_lte(stage.active_ray_count(), EnemyMotionFx.RAY_POOL_CAP)
		assert_lte(stage.active_decal_count(), EnemyMotionFx.DECAL_POOL_CAP)
		assert_lte(stage.current_shake_px(), EnemyMotionFx.SHAKE_MAX_PX)
	assert_eq(EnemyMotionFx.SHARD_POOL_CAP, 360)
	assert_lte(peak_shards, EnemyMotionFx.SHARD_POOL_CAP)
	assert_eq(stage._shard_pool.size(), EnemyMotionFx.SHARD_POOL_CAP, "shard pool is fixed 360")
	assert_eq(stage._spark_pool.size(), EnemyMotionFx.HIT_SPARK_POOL_CAP, "spark pool is fixed")
	assert_eq(stage._telegraph_pool.size(), EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP, "telegraph pool is fixed")
	assert_eq(stage._ring_pool.size(), EnemyMotionFx.RING_POOL_CAP, "ring pool is fixed")
	assert_eq(stage._ray_pool.size(), EnemyMotionFx.RAY_POOL_CAP, "ray pool is fixed")
	assert_eq(stage._decal_pool.size(), EnemyMotionFx.DECAL_POOL_CAP, "decal pool is fixed")
	# Drain all active FX
	for step in 20:
		stage._step_death_fx(0.05)
	assert_eq(stage.active_shard_count(), 0)
	assert_eq(stage.active_spark_count(), 0)
	assert_eq(stage.active_telegraph_count(), 0)
	assert_eq(stage.active_ring_count(), 0)
	assert_eq(stage.active_ray_count(), 0)
	assert_eq(stage.active_decal_count(), 0)
