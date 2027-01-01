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



func test_hit_feedback_flash_directional_squash_jitter_blood_sparks_and_camera_kick() -> void:
	# Pure math checks: 0.08s solid white + 0.02s dark-red tail, directional squash (1.36, 0.66), 5~8px knockback/jitter.
	var p_vert := EnemyMotionFx.hit_feedback_pose(0.0, Vector2.DOWN, 50)
	assert_true(bool(p_vert["active"]))
	assert_almost_eq(float(p_vert["flash_amount"]), 1.0, 0.001, "solid pure white at hit frame")
	assert_eq(p_vert["flash_color"], Color.WHITE, "white flash during first 0.08s")
	assert_almost_eq(float(p_vert["sx"]), 1.36, 0.001, "vertical impact widens X to 1.36")
	assert_almost_eq(float(p_vert["sy"]), 0.66, 0.001, "vertical impact squashes Y to 0.66")
	var off0: Vector2 = p_vert["offset_px"]
	assert_between(off0.length(), 5.0, 8.0, "instant hit knockback/jitter is 5~8px")
	assert_gt(off0.normalized().dot(Vector2.DOWN), 0.95, "instant knockback aligns with hit_dir")

	var p_horiz := EnemyMotionFx.hit_feedback_pose(0.0, Vector2.RIGHT, 25)
	assert_almost_eq(float(p_horiz["sx"]), 0.66, 0.001, "horizontal impact compresses X to 0.66")
	assert_almost_eq(float(p_horiz["sy"]), 1.36, 0.001, "horizontal impact stretches Y to 1.36")

	var p_red := EnemyMotionFx.hit_feedback_pose(0.085, Vector2.DOWN, 50)
	assert_true(bool(p_red["active"]))
	assert_gt(float(p_red["flash_amount"]), 0.3, "1-frame dark red tail active right after 0.08s")
	assert_eq(p_red["flash_color"], EnemyMotionFx.HIT_FLASH_RED_COLOR, "dark red #8C1620 flash tail")

	var p_after_flash := EnemyMotionFx.hit_feedback_pose(0.11, Vector2.DOWN, 50)
	assert_almost_eq(float(p_after_flash["flash_amount"]), 0.0, 0.001, "flash clears by 0.10s")
	assert_true(bool(p_after_flash["active"]), "squash still recovering until 0.14s")

	var p_done := EnemyMotionFx.hit_feedback_pose(0.15, Vector2.DOWN, 50)
	assert_false(bool(p_done["active"]))
	assert_almost_eq(float(p_done["sx"]), 1.0, 0.001)
	assert_almost_eq(float(p_done["sy"]), 1.0, 0.001)

	# Stage integration: shader white->dark-red flash + 4~7 blood drops + subtle camera kick + armored sparks.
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
	assert_not_null(vis.flash_mat, "enemy sprite uses ShaderMaterial for solid white/red flash")
	assert_almost_eq(float(vis.flash_mat.get_shader_parameter("flash_amount")), 1.0, 0.001, "shader flash_amount hits 1.0")
	assert_eq(vis.flash_mat.get_shader_parameter("flash_color"), Color.WHITE, "shader starts pure white")
	assert_gt(vis.sprite.scale.x, base_scale_x * 1.20, "vertical hit strongly stretches sprite X")
	assert_between(stage.active_blood_count(), 4, 7, "normal hit emits 4~7 crimson blood droplets")
	assert_eq(stage.active_spark_count(), 0, "normal fleshy hit uses blood droplets rather than armor sparks")
	var kick := stage.current_camera_kick_px()
	assert_between(kick.length(), 1.0, EnemyMotionFx.CAMERA_KICK_MAX_PX + 0.01, "hit triggers subtle ~1.5px camera kick")
	assert_gt(kick.normalized().dot(Vector2.DOWN), 0.9, "camera kick pushes along hit_dir")

	# Step into the dark-red tail (~0.086s age: 0.016s + 0.070s -> evaluated on next sync)
	stage._sync_enemies(0.070)
	stage._sync_enemies(0.004)
	assert_eq(vis.flash_mat.get_shader_parameter("flash_color"), EnemyMotionFx.HIT_FLASH_RED_COLOR, "shader transitions to dark-red #8C1620 tail")
	assert_gt(float(vis.flash_mat.get_shader_parameter("flash_amount")), 0.3)

	# Step blood drops to ground and verify landing + eventual fade, plus camera kick decay
	var blood_landed := false
	for i in 45:
		stage._step_hitstop_and_shake(0.025)
		stage._sync_enemies(0.025)
		stage._step_death_fx(0.025)
		for bl in stage._blood_pool:
			if bl.active and bl.landed:
				blood_landed = true
	assert_true(blood_landed, "hit blood droplets land on the ground as small blood dots")
	assert_almost_eq(float(vis.flash_mat.get_shader_parameter("flash_amount")), 0.0, 0.001, "flash clears cleanly")
	assert_almost_eq(stage.current_camera_kick_px().length(), 0.0, 0.05, "camera kick springs back to zero")
	assert_eq(stage.active_blood_count(), 0, "hit blood dots fade out cleanly")

	# Armored enemy (Tin Beetle / Shell Demon / Pride) keeps silver/gold metallic sparks.
	var beetle := _spawn(entities, "day_tin_beetle", Vector2(80, 0))
	beetle.max_hp = 500.0
	beetle.hp = 500.0
	stage._process(0.016)
	beetle.receive_hit(10.0, true, Vector2.LEFT, 0.0)
	assert_between(stage.active_spark_count(), 3, 5, "armored hit emits 3~5 sparks")
	assert_eq(stage.active_blood_count(), 0, "armored hit emits metallic sparks instead of blood")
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
			var spray := EnemyMotionFx.blood_spray_count_for(tier, false, seed_v)
			if EnemyMotionFx.is_big_death(tier, false):
				assert_between(n, 28, 40, eid)
				assert_between(spray, 22, 32, eid)
			else:
				assert_between(n, 14, 20, eid)
				assert_between(spray, 10, 16, eid)
			var elite_n := EnemyMotionFx.shard_count_for(tier, true, seed_v)
			assert_between(elite_n, 28, 40)
			var rest := EnemyMotionFx.gib_rest_duration_for(seed_v)
			assert_between(rest, 1.2, 1.8)
			var dlife := EnemyMotionFx.decal_life_for(seed_v)
			assert_between(dlife, 2.0, 3.0)


func test_death_telegraph_swell_then_gibs_blood_spray_pool_rings_rays_shake_and_light_hitstop() -> void:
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
	e.last_hit_dir = Vector2.RIGHT
	stage._process(0.016)
	assert_eq(stage.active_shard_count(), 0)
	e.died.emit(e)
	# Immediately after death: telegraph is active, gibs have NOT burst yet!
	assert_eq(stage.active_telegraph_count(), 1, "death starts 0.07s swell telegraph")
	assert_eq(stage.active_shard_count(), 0, "gibs wait until telegraph completes")
	# Duplicate died signal must not spawn a second telegraph
	e.died.emit(e)
	assert_eq(stage.active_telegraph_count(), 1, "same death is not triggered twice")

	# Step partway through telegraph: still swelling, still 0 gibs
	stage._step_death_fx(0.03)
	assert_eq(stage.active_telegraph_count(), 1)
	assert_eq(stage.active_shard_count(), 0)

	# Finish telegraph -> snap gore explosion!
	stage._step_death_fx(0.05)
	assert_eq(stage.active_telegraph_count(), 0, "telegraph finishes and hides")
	var n := stage.active_shard_count()
	assert_between(n, 14, 20, "normal enemy bursts into 14-20 gibs + body shards")
	assert_between(stage.active_blood_count(), 10, 16, "normal kill sprays 10-16 directional blood droplets")
	assert_eq(stage.active_decal_count(), 1, "ground crimson blood pool spawns")
	assert_eq(stage.active_ring_count(), 1, "normal kill spawns 1 red-black shockwave ring")
	assert_between(stage.active_ray_count(), 5, 7, "normal kill spawns 5-7 radial burst rays")
	assert_gte(stage.current_shake_px(), EnemyMotionFx.SHAKE_NORMAL_PX - 0.1, "normal kill triggers ~3.5px shake")
	assert_true(stage.is_hitstop_active(), "normal kill triggers crisp 0.015s light hitstop")
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "light hitstop never mutates Engine.time_scale")

	# Verify ~75-80% meat gibs (pre-baked crimson/dark-red + 2px black outline) + body shards
	var gib_n := 0
	var body_n := 0
	var large_n := 0
	for s in stage._shard_pool:
		if s.active:
			if s.is_gib:
				gib_n += 1
			else:
				body_n += 1
			if s.is_large:
				large_n += 1
	assert_between(float(gib_n) / float(n), 0.70, 0.85, "75~80% of death chunks are meat gibs")
	assert_gt(body_n, 0, "retains ~20-25% original enemy body shards")
	assert_gt(large_n, 0, "burst includes large primary meat chunks")
	# Verify pre-baked gib texture actually contains bright red #D33A3D, dark red #8C1620, and black outline #1A1A1A
	var gib_img: Image = stage._tex_gib_variants[0].get_image()
	var has_red_hi := false
	var has_red_lo := false
	var has_ink := false
	for y in gib_img.get_height():
		for x in gib_img.get_width():
			var c := gib_img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if c.is_equal_approx(EnemyMotionFx.BLOOD_BRIGHT):
				has_red_hi = true
			elif c.is_equal_approx(EnemyMotionFx.BLOOD_DARK):
				has_red_lo = true
			elif c.is_equal_approx(EnemyMotionFx.OUTLINE_INK):
				has_ink = true
	assert_true(has_red_hi and has_red_lo and has_ink, "gib texture has #D33A3D, #8C1620 and #1A1A1A 2px outline")

	# Verify light hitstop clears in 0.02s and cooldown blocks immediate re-trigger
	stage._step_hitstop_and_shake(0.02)
	assert_false(stage.is_hitstop_active(), "normal 0.015s hitstop clears cleanly")
	var e2 := _spawn(entities, "day_mud_slime", Vector2(70, 20))
	e2.died.emit(e2)
	stage._step_death_fx(0.08)
	assert_false(stage.is_hitstop_active(), "normal hitstop cooldown (>=0.10s) prevents spam freezes")

	# Step gibs through flight, ground bounce, slide, and 1.2~1.8s ground rest
	var bounced := false
	var rested := false
	var blood_landed := false
	for i in 50:
		stage._step_death_fx(0.02)
		for s in stage._shard_pool:
			if s.active:
				if s.bounces >= 1:
					bounced = true
				if s.resting:
					rested = true
		for bl in stage._blood_pool:
			if bl.active and bl.landed:
				blood_landed = true
	assert_true(bounced, "meat gibs bounce on the ground at least once")
	assert_true(rested, "meat gibs slide to a stop and rest on the ground")
	assert_true(blood_landed, "directional blood spray lands on ground as splat dots")
	assert_gt(stage.active_shard_count(), 0, "resting gibs remain visible at ~1.0s")
	assert_gt(stage.active_decal_count(), 0, "blood pools persist past 1.0s (2.0~3.0s life)")

	# Drain remaining rest & blood pool lifetimes (~2.5s more)
	for i in 26:
		stage._step_death_fx(0.10)
	assert_eq(stage.active_shard_count(), 0, "all resting gibs dissolve after 1.2~1.8s rest")
	assert_eq(stage.active_blood_count(), 0, "all blood spray dots dissolve")
	assert_eq(stage.active_ring_count(), 0, "rings dissolve within 0.18s")
	assert_eq(stage.active_ray_count(), 0, "rays dissolve within 0.16s")
	assert_eq(stage.active_decal_count(), 0, "blood pools dissolve after 2.0~3.0s")


func test_elite_and_boss_kill_giant_gibs_blood_pool_double_ring_strong_shake_and_safe_hitstop() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	var boss := _spawn(entities, "boss_day7_archdemon", Vector2(0, 0))
	boss.last_hit_dir = Vector2.LEFT
	stage._process(0.016)
	boss._alive = false
	stage._sync_enemies(0.016)
	assert_eq(stage.active_telegraph_count(), 1, "dead-state scan starts boss telegraph")
	stage._step_death_fx(0.08)
	assert_between(stage.active_shard_count(), 28, 40, "boss bursts into 28-40 meat gibs + body shards")
	assert_between(stage.active_blood_count(), 22, 32, "boss sprays 22-32 directional blood droplets")
	assert_eq(stage.active_decal_count(), 1, "boss spawns giant crimson blood pool")
	assert_eq(stage.active_ring_count(), 2, "boss kill spawns double concentric red-black shockwave rings")
	assert_between(stage.active_ray_count(), 8, 11, "boss kill spawns 8-11 radial rays")
	assert_between(stage.current_shake_px(), 8.0, 10.0, "boss kill triggers 8~10px strong screen shake")
	assert_true(stage.is_hitstop_active(), "boss kill triggers 0.055s visual hitstop")
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "hitstop never mutates Engine.time_scale")

	# Still active at 0.04s, ends cleanly after 0.06s, and cooldown (>=0.25s) prevents immediate re-trigger
	stage._step_hitstop_and_shake(0.04)
	assert_true(stage.is_hitstop_active(), "0.055s hitstop still active at 0.04s")
	stage._step_hitstop_and_shake(0.025)
	assert_false(stage.is_hitstop_active(), "hitstop ends cleanly within ~0.055s")
	var boss2 := _spawn(entities, "sin_day6_wrath", Vector2(50, 0))
	boss2.died.emit(boss2)
	stage._step_death_fx(0.08)
	assert_false(stage.is_hitstop_active(), "boss hitstop cooldown (>=0.25s) prevents back-to-back freezes")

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
	var prev_path := GameSettings.path_override
	var prev_quality := GameSettings.get_quality()
	GameSettings.path_override = "user://test_enemy_pool_quality.cfg"
	GameSettings.reload_quality()
	GameSettings.set_quality("high")
	_check_dense_kills_and_hits_strictly_respect_all_pool_caps()
	GameSettings.set_quality(prev_quality)
	GameSettings.path_override = prev_path
	GameSettings.reload_quality()


func _check_dense_kills_and_hits_strictly_respect_all_pool_caps() -> void:
	var pair := _stage_with_entities()
	var stage: PerspectiveStage3D = pair[0]
	var entities: Node2D = pair[1]
	stage._process(0.016)
	var peak_shards := 0
	var peak_decals := 0
	for wave in 8:
		for i in 25:
			var e := _spawn(entities, "boss_day7_archdemon" if i % 5 == 0 else "night_imp", Vector2(i * 10, wave * 10))
			e.receive_hit(5.0, true, Vector2.RIGHT, 0.0)
			e.died.emit(e)
			e.queue_free()
		stage._step_death_fx(0.08)
		peak_shards = maxi(peak_shards, stage.active_shard_count())
		peak_decals = maxi(peak_decals, stage.active_decal_count())
		assert_lte(stage.active_shard_count(), EnemyMotionFx.SHARD_POOL_CAP)
		assert_lte(stage.active_blood_count(), EnemyMotionFx.BLOOD_POOL_CAP)
		assert_lte(stage.active_spark_count(), EnemyMotionFx.HIT_SPARK_POOL_CAP)
		assert_lte(stage.active_telegraph_count(), EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP)
		assert_lte(stage.active_ring_count(), EnemyMotionFx.RING_POOL_CAP)
		assert_lte(stage.active_ray_count(), EnemyMotionFx.RAY_POOL_CAP)
		assert_lte(stage.active_decal_count(), EnemyMotionFx.DECAL_POOL_CAP)
		assert_lte(stage.current_shake_px(), EnemyMotionFx.SHAKE_MAX_PX)
	assert_eq(EnemyMotionFx.SHARD_POOL_CAP, 480)
	assert_eq(EnemyMotionFx.BLOOD_POOL_CAP, 160)
	assert_eq(EnemyMotionFx.DECAL_POOL_CAP, 96)
	assert_eq(EnemyMotionFx.RING_POOL_CAP, 48)
	assert_eq(EnemyMotionFx.RAY_POOL_CAP, 144)
	assert_eq(EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP, 32)
	assert_lte(peak_shards, EnemyMotionFx.SHARD_POOL_CAP)
	assert_eq(peak_decals, EnemyMotionFx.DECAL_POOL_CAP, "200 kills fill 96-slot blood pool ring buffer cleanly")
	assert_eq(stage._shard_pool.size(), EnemyMotionFx.SHARD_POOL_CAP, "shard/gib pool is fixed 480")
	assert_eq(stage._blood_pool.size(), EnemyMotionFx.BLOOD_POOL_CAP, "blood pool is fixed 160")
	assert_eq(stage._spark_pool.size(), EnemyMotionFx.HIT_SPARK_POOL_CAP, "spark pool is fixed 96")
	assert_eq(stage._telegraph_pool.size(), EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP, "telegraph pool is fixed 32")
	assert_eq(stage._ring_pool.size(), EnemyMotionFx.RING_POOL_CAP, "ring pool is fixed 48")
	assert_eq(stage._ray_pool.size(), EnemyMotionFx.RAY_POOL_CAP, "ray pool is fixed 144")
	assert_eq(stage._decal_pool.size(), EnemyMotionFx.DECAL_POOL_CAP, "decal pool is fixed 96")
	# Drain all active FX (up to 3.0s blood pool life + resting gibs)
	for step in 40:
		stage._step_death_fx(0.10)
	assert_eq(stage.active_shard_count(), 0)
	assert_eq(stage.active_blood_count(), 0)
	assert_eq(stage.active_spark_count(), 0)
	assert_eq(stage.active_telegraph_count(), 0)
	assert_eq(stage.active_ring_count(), 0)
	assert_eq(stage.active_ray_count(), 0)
	assert_eq(stage.active_decal_count(), 0)
