extends GutTest

const DT := 1.0 / 60.0
const FxBatch = preload("res://scripts/combat/bullet_fx_batch_layer.gd")


func _make_run() -> CombatRun:
	var run := CombatRun.new()
	add_child_autofree(run)
	run.enter_infinite_firepower(42)
	run.if_spawner.enabled = false
	run.if_engine.enabled = true
	run.if_runtime.animated_transitions = false
	run.if_engine.enemies_provider = func() -> Array:
		var out: Array = []
		if run._entities != null:
			for c in run._entities.get_children():
				if c is Enemy and (c as Enemy).is_alive():
					out.append(c)
		return out
	for c in run._entities.get_children():
		if c is Enemy:
			c.queue_free()
	return run


func _spawn_enemy(run: CombatRun, pos: Vector2, hp: float = 800.0) -> Enemy:
	var e := Enemy.new()
	e.global_position = pos
	e.hp = hp
	e.max_hp = hp
	e.radius = 18.0
	e.move_speed = 0.0
	e._base_speed = 0.0
	run._entities.add_child(e)
	return e


func _step(run: CombatRun, frames: int) -> void:
	for _i in range(frames):
		run.if_engine._physics_process(DT)
		for c in run._entities.get_children():
			if c is Enemy and is_instance_valid(c):
				(c as Enemy)._physics_process(DT)


func _has_fx_kind(run: CombatRun, kind: String) -> bool:
	for fx in run.if_engine._fx_list:
		if str(fx.get("kind", "")) == kind:
			return true
	return false


func test_semantic_force_fields_emit_distinct_kinds() -> void:
	for fid in ["force_attract", "force_repel", "force_vortex"]:
		var run := _make_run()
		run._player.global_position = Vector2.ZERO
		_spawn_enemy(run, Vector2(0.0, -180.0))
		run.if_runtime.set_cup_cards(["car_linear", fid])
		run.if_engine.cast_now(false)
		_step(run, 18)
		assert_true(_has_fx_kind(run, fid), "%s emits its own semantic kind instead of generic ring" % fid)


func test_grind_field_and_element_pools_emit_semantic_kinds() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -180.0))
	run.if_runtime.set_cup_cards(["car_linear", "dmg_grind_field"])
	run.if_engine.cast_now(false)
	_step(run, 16)
	assert_true(_has_fx_kind(run, "grind_field"), "dmg_grind_field emits grind_field semantic kind")

	for pair in [["elem_fire", "fire"], ["elem_ice", "ice"], ["elem_poison", "poison"]]:
		var run2 := _make_run()
		run2._player.global_position = Vector2.ZERO
		_spawn_enemy(run2, Vector2(0.0, -320.0))
		run2.if_runtime.set_cup_cards(["car_linear", "dmg_trail_paint", pair[0]])
		run2.if_engine.cast_now(false)
		_step(run2, 24)
		var saw_elem := false
		for fx in run2.if_engine._fx_list:
			if str(fx.get("kind", "")) == "element_pool" and str(fx.get("element", "")) == pair[1]:
				saw_elem = true
		assert_true(saw_elem, "dmg_trail_paint + %s emits element_pool(element=%s)" % [pair[0], pair[1]])


func test_slam_wave_hook_pulse_and_no_delayed_detonate_ground_ring() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -140.0))
	run.if_runtime.set_cup_cards(["car_linear", "dmg_stun_quake"])
	run.if_engine.cast_now(false)
	_step(run, 14)
	assert_gt(run.perspective_stage.shockwave_3d().total_spawned_count(), 0, "dmg_stun_quake routes to 3D procedural Shockwave3D")

	# delayed_detonate must NOT emit or draw any ground countdown circle/sector
	var run2 := _make_run()
	run2._player.global_position = Vector2.ZERO
	_spawn_enemy(run2, Vector2(0.0, -240.0))
	run2.if_runtime.set_cup_cards(["car_linear", "dmg_delayed_detonate"])
	run2.if_engine.cast_now(false)
	_step(run2, 10)
	assert_false(_has_fx_kind(run2, "delayed_detonate"), "dmg_delayed_detonate does NOT emit ground countdown circle")
	assert_false(GroundFxMesh3D.is_ground_fx_kind("delayed_detonate"), "GroundFxMesh3D excludes delayed_detonate")

	var run3 := _make_run()
	run3._player.global_position = Vector2.ZERO
	_spawn_enemy(run3, Vector2(0.0, -160.0))
	run3.if_runtime.set_cup_cards(["car_linear", "hook_spawn", "dmg_shockwave"])
	run3.if_engine.cast_now(false)
	_step(run3, 4)
	assert_true(_has_fx_kind(run3, "hook_pulse"), "hook_spawn emits hook_pulse semantic kind")


func test_delayed_detonate_still_detonates_cleanly_without_ground_circle() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var enemy := _spawn_enemy(run, Vector2(400.0, -160.0))
	var eng: Node = run.if_engine
	var cards: Array[String] = ["dmg_delayed_detonate"]
	var enemies: Array = [enemy]
	# Initial random enemies are only queued for deletion; keep this fuse test isolated from them.
	eng.enemies_provider = func() -> Array:
		return enemies
	var center := Vector2(0.0, -160.0)
	var bomb: Dictionary = eng._spawn_carrier("car_static", center, -PI * 0.5, 0, [], cards, enemies)
	assert_false(bomb.is_empty())
	eng._attach_card_to_target({"type": "entity", "ref": bomb}, "dmg_delayed_detonate", 1.0, bomb, enemies, 0)
	bomb["pos"] = center
	bomb["vel"] = Vector2.ZERO
	bomb["bomb_timer"] = 0.6
	bomb["bomb_fuse_total"] = 0.6
	bomb["lifetime"] = 5.0
	eng._cast_timer = 999.0
	_step(run, 10)
	assert_false(_has_fx_kind(run, "delayed_detonate"), "no ground countdown ring emitted while fuse ticks")
	assert_false(bool(bomb["bomb_exploded"]))
	_step(run, 60)
	assert_true(bool(bomb["bomb_exploded"]), "bomb detonates cleanly when fuse completes")


func test_lob_target_draws_growing_ground_oval_shadow_only() -> void:
	var gm := GroundFxMesh3D.new()
	add_child_autofree(gm)
	var early_fx := [{"kind": "lob_target", "pos": Vector2.ZERO, "radius": 80.0, "age": 0.10, "life": 1.0, "color": Color.RED}]
	gm.rebuild(early_fx, 1.0, 16, 0.0, [], [], Vector2.ZERO, 0)
	assert_eq(gm.last_draw_call_estimate, 1, "lob_target oval shadow draws in 1 DC")
	assert_eq(gm.last_tri_count, 100, "lob_target renders seamless 3-ring 20-seg radial gradient oval shadow (no brackets/crosshair/ring)")
	# Vanishes cleanly on impact (t >= 0.99)
	var done_fx := [{"kind": "lob_target", "pos": Vector2.ZERO, "radius": 80.0, "age": 0.995, "life": 1.0, "color": Color.RED}]
	gm.rebuild(done_fx, 1.0, 16, 0.0, [], [], Vector2.ZERO, 0)
	assert_eq(gm.last_tri_count, 0, "lob_target shadow vanishes cleanly at impact")


func test_overlay_splash_fx_and_crack_decal_batching() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	run.if_engine._fx_list.clear()
	for k in ["lob_target", "slam_wave", "force_attract", "force_repel", "force_vortex", "grind_field", "element_pool", "delayed_detonate", "hook_pulse"]:
		var e: Dictionary = run.if_engine._add_fx(k, Vector2(0.0, -160.0), Vector2(0.0, -160.0), 80.0, Color.html("#FF1A38"), 1.0, 3.5)
		if not e.is_empty():
			e["age"] = 0.25
			if k == "element_pool":
				e["element"] = "fire"
			elif k == "delayed_detonate":
				e["progress"] = 0.55

	var lf: Node = run.if_engine.liquid_field
	assert_not_null(lf, "liquid field exists")
	var ov_fx: Node2D = lf.get("_ov_fx")
	assert_not_null(ov_fx, "EngineFxOverlay (_ov_fx) exists")
	if lf.perspective_overlay_active():
		lf.sync_3d_ground_fx()
		ov_fx._draw()
		var gm: GroundFxMesh3D = run.perspective_stage.ground_fx_mesh()
		assert_not_null(gm, "3D ground FX mesh exists")
		assert_eq(gm.last_draw_call_estimate, 1, "GroundFxMesh3D batches procedural ground VFX into 1 DC")
		assert_null(gm.get_node_or_null("GroundCrackDecalMesh3D"), "GroundCrackDecalMesh3D removed (no crack decal)")
		assert_gt(gm.last_tri_count, 0, "slam_wave draws airy ink-wash ripples in the 1-DC ground mesh")
		assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "EngineFxOverlay batches aerial hook_pulse into 1 DC")


func test_bomb_watercolor_4variant_atlas_timing_and_low_draw_calls() -> void:
	assert_not_null(FxBatch.BOMB_ATLAS_TEX, "bomb_4variants_atlas.png atlas preloaded")
	assert_eq(FxBatch.BOMB_ATLAS_TEX.resource_path, "res://assets/vfx/bomb_4variants_atlas.png", "bomb uses the owner watercolor atlas")
	assert_eq(FxBatch.BOMB_ATLAS_TEX.get_width(), 2048, "atlas width is 2048px (8x256)")
	assert_eq(FxBatch.BOMB_ATLAS_TEX.get_height(), 2048, "atlas height is 2048px (8x256)")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.0), 0, "starts on frame 1")
	assert_lte(FxBatch.bomb_flipbook_frame_index(0.21), 3, "first 4 punchy frames within first ~22% of lifetime")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.23), 4, "watercolor smoke chew-out begins after the punchy frames")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.99), 15, "ends on frame 16")
	# Quadrant layout: v0 TL, v1 TR, v2 BL, v3 BR; frame 0 and frame 15 of each variant
	assert_eq(FxBatch.bomb_atlas_src_rect(0, 0), Rect2(0.0, 0.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(1, 0), Rect2(1024.0, 0.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(2, 0), Rect2(0.0, 1024.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(3, 0), Rect2(1024.0, 1024.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(0, 15), Rect2(768.0, 768.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(1, 15), Rect2(1792.0, 768.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(2, 15), Rect2(768.0, 1792.0, 256.0, 256.0))
	assert_eq(FxBatch.bomb_atlas_src_rect(3, 15), Rect2(1792.0, 1792.0, 256.0, 256.0))
	for v in 4:
		assert_eq(FxBatch.bomb_atlas_variant(v), v, "variant = seed & 3")
		assert_eq(FxBatch.bomb_atlas_variant(v + 4), v, "variant wraps every 4 seeds")

	var layer := FxBatch.new()
	add_child_autofree(layer)
	layer.set_world_projector(func(wp: Vector2) -> Dictionary:
		return {"ok": true, "screen": wp, "scale": 1.0}
	)
	layer.scorch_marks_routed_to_3d = true
	layer.spawn_hit_fx(Vector2(240.0, 260.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	layer.step_pools(0.10)
	layer._draw()
	assert_eq(layer.last_flipbook_count, 1, "Bomb renders 1 atlas quad from the single watercolor atlas")
	assert_gt(layer.last_tri_count, 0, "Bomb renders light bouncing sparks in the triangle batch")
	assert_lte(layer.last_draw_call_estimate, 2, "Bomb uses <=2 DCs total (1 atlas + 1 debris tri array)")
	var hit: Dictionary = layer._hit_fx[0]
	assert_almost_eq(float(hit["life"]), 0.78, 0.001, "bomb watercolor explosion lifetime ~0.78s")
	hit["age"] = float(hit["life"]) * 0.30
	var fi := FxBatch.bomb_flipbook_frame_index(0.30)
	var seen: Dictionary = {}
	var saw_mirror := false
	var saw_normal := false
	for test_seed in 8:
		hit["seed"] = test_seed
		layer._draw()
		var q: Dictionary = layer._bomb_flipbook_quads[0]
		var src: Rect2 = q["src"]
		var dst: Rect2 = q["dst"]
		assert_eq(src, FxBatch.bomb_atlas_src_rect(test_seed & 3, fi), "seed %d samples its variant quadrant cell" % test_seed)
		assert_gt(src.size.x, 0.0, "atlas source widths stay positive (mirrored flip never uses negative source width)")
		seen[test_seed & 3] = true
		if dst.size.x < 0.0:
			saw_mirror = true
		else:
			saw_normal = true
		# Mirrored quads: Godot draws negative-width rects leftwards from position, so position shifts by width.
		var left := dst.position.x
		assert_almost_eq(left, 240.0 - absf(dst.size.x) * 0.5, 0.01, "bomb stays centered on the explosion (seed %d)" % test_seed)
		assert_almost_eq(dst.position.y, 260.0 - dst.size.y * 0.5, 0.01, "watercolor quad is centered vertically on impact")
		assert_gt(absf(dst.size.x), 126.0 * 2.55 * 1.5, "blast scale stays big (~1.8x)")
	assert_eq(seen.size(), 4, "all 4 watercolor variants are reachable")
	assert_true(saw_mirror and saw_normal, "both mirrored and normal flips occur")


func test_zero_antialiased_true_in_modified_vfx_scripts() -> void:
	for p in [
		"res://scripts/combat/bullet_fx_batch_layer.gd",
		"res://scripts/infinite_firepower/if_combat_engine.gd",
		"res://scripts/visuals/ground_fx_mesh_3d.gd",
	]:
		var f := FileAccess.open(p, FileAccess.READ)
		assert_not_null(f, "opened %s" % p)
		var txt := f.get_as_text()
		f.close()
		var bad_rx := RegEx.new()
		bad_rx.compile("draw_(line|polyline|arc)\\([^\\n]*,\\s*true\\s*\\)")
		assert_null(bad_rx.search(txt), "no antialiased=true in %s" % p)


func test_bomb_v5_3d_2d_synced_shake_and_chain_cap() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	assert_not_null(stage, "perspective stage exists")
	var field: BulletLiquidField = run._bullets.get_node_or_null("LiquidField") as BulletLiquidField
	assert_not_null(field, "liquid field exists")
	var world_pt := Vector2(120.0, -40.0)
	var before_proj: Dictionary = field._project_world_fx_point(world_pt)
	var before_cam_pos: Vector3 = stage._camera_3d.global_position
	stage.trigger_bomb_shake(1.0)
	assert_gte(stage.current_shake_px(), 30.0, "bomb shake amplitude is punchy (>=30px)")
	assert_gt(stage.current_shake_offset_3d().length(), 0.05, "frame-0 3D shake offset applied immediately")
	var after_cam_pos: Vector3 = stage._camera_3d.global_position
	assert_gt(after_cam_pos.distance_to(before_cam_pos), 0.05, "3D camera immediately moved on frame 0")
	if bool(before_proj.get("ok", false)):
		var after_proj: Dictionary = field._project_world_fx_point(world_pt)
		assert_true(bool(after_proj.get("ok", false)), "2D overlay projection valid during shake")
		var scr_delta: float = (after_proj["screen"] as Vector2).distance_to(before_proj["screen"] as Vector2)
		assert_gt(scr_delta, 4.0, "2D world-to-screen projection shifts in exact lockstep with 3D camera shake")
	for _i in range(5):
		stage._step_hitstop_and_shake(0.06)
		stage.trigger_bomb_shake(1.0)
	assert_lte(stage.current_shake_px(), stage.BOMB_SHAKE_CHAIN_CAP_PX + 0.01, "5-bomb chain stays within anti-dizzy cap")
	for _j in range(18):
		stage._step_hitstop_and_shake(0.02)
	assert_almost_eq(stage.current_shake_px(), 0.0, 0.05, "bomb shake decays crisply to zero within 0.30s")
	assert_almost_eq(stage.current_shake_offset_3d().length(), 0.0, 0.001, "3D shake offset resets cleanly to zero")


func test_ground_vfx_and_crack_decals_route_to_3d_ground_below_characters() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -160.0))
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	var gm: GroundFxMesh3D = stage.ground_fx_mesh()
	assert_not_null(gm, "PerspectiveStage3D exposes GroundFxMesh3D")
	assert_lte(gm.position.y, 0.05, "GroundFxMesh3D sits strictly on ground plane (y <= 0.05)")
	var gmat: StandardMaterial3D = gm.ground_material()
	assert_eq(gmat.depth_draw_mode, BaseMaterial3D.DEPTH_DRAW_DISABLED)
	assert_false(gmat.no_depth_test)
	assert_lt(gmat.render_priority, stage.player_sprite_3d().render_priority)

	assert_null(gm.get_node_or_null("GroundCrackDecalMesh3D"), "GroundCrackDecalMesh3D removed entirely")
	assert_false(ResourceLoader.exists("res://assets/vfx/ground_crack_decal.png"), "ground_crack_decal.png removed from repo")

	var lf: BulletLiquidField = run.if_engine.liquid_field as BulletLiquidField
	var ov_fx: Node2D = lf.get("_ov_fx")
	var fx_batch: BulletFxBatchLayer = lf._ensure_fx_batch_overlay()

	run.if_engine._fx_list.clear()
	for k in ["lob_target", "slam_wave", "force_attract", "force_repel", "force_vortex", "grind_field", "element_pool", "delayed_detonate"]:
		var e: Dictionary = run.if_engine._add_fx(k, Vector2(0.0, -160.0), Vector2(0.0, -160.0), 80.0, Color.html("#FF1A38"), 1.0, 3.5)
		if not e.is_empty():
			e["age"] = 0.25
			if k == "element_pool":
				e["element"] = "fire"

	fx_batch.clear_entries()
	fx_batch.spawn_hit_fx(Vector2(0.0, -160.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	(fx_batch.get("_hit_fx") as Array).clear()

	lf.sync_3d_ground_fx()
	ov_fx._draw()
	fx_batch._draw()

	assert_eq(gm.last_fx_count, 7, "7 active ground FX routed to 3D ground (delayed_detonate skipped)")
	assert_eq(gm.last_scorch_count, 1, "bomb scorch routed to 3D ground scorch decal mesh")
	assert_eq(gm.last_scorch_decal_count, 1, "bomb scorch renders 1 bomb_scorch_decal.png soot quad")
	assert_eq(gm.last_scorch_draw_call_estimate, 1, "bomb soot scorches batched into 1 DC")
	assert_eq(int(ov_fx.get("last_draw_call_estimate")), 0, "layer 2 EngineFxOverlay skips ground kinds")
	assert_eq(fx_batch.last_draw_call_estimate, 0, "layer 2 BulletFxBatchLayer skips scorch marks")


func test_aerial_fx_stay_on_layer2_above_characters() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	var gm: GroundFxMesh3D = stage.ground_fx_mesh()
	var lf: BulletLiquidField = run.if_engine.liquid_field as BulletLiquidField
	var ov_fx: Node2D = lf.get("_ov_fx")
	var fx_batch: BulletFxBatchLayer = lf._ensure_fx_batch_overlay()

	run.if_engine._fx_list.clear()
	var hp: Dictionary = run.if_engine._add_fx("hook_pulse", Vector2(0.0, -160.0), Vector2(0.0, -160.0), 48.0, Color.html("#90F9E4"), 0.5, 3.0)
	hp["age"] = 0.1
	fx_batch.clear_entries()
	fx_batch.spawn_hit_fx(Vector2(0.0, -160.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	fx_batch.step_pools(0.08)

	lf.sync_3d_ground_fx()
	ov_fx._draw()
	fx_batch._draw()

	assert_eq(gm.last_fx_count, 0, "aerial hook_pulse is NOT routed to 3D ground mesh")
	assert_eq(gm.last_scorch_count, 1, "bomb scorch IS routed to 3D ground scorch decal mesh")
	assert_eq(gm.last_scorch_decal_count, 1, "bomb scorch renders 1 soot decal quad on 3D ground")
	assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "aerial hook_pulse remains on layer 2 EngineFxOverlay")
	assert_true(fx_batch.bombs_routed_to_3d, "3D stage routes bomb explosions to BombExplosion3D")
	assert_eq(fx_batch.last_flipbook_count, 0, "layer 2 flipbook is skipped when BombExplosion3D is active")
	assert_eq(fx_batch.last_tri_count, 0, "layer 2 skips redundant 2D bomb debris when BombExplosion3D owns 3D debris")
	fx_batch.bombs_routed_to_3d = false
	fx_batch._draw()
	assert_gt(fx_batch.last_tri_count, 8, "2D fallback still renders bouncing pixel sparks when 3D stage is inactive")


func test_bomb_scorch_uses_soft_soot_decal_and_no_crack_decal() -> void:
	assert_true(ResourceLoader.exists("res://assets/vfx/bomb_scorch_decal.png"), "bomb_scorch_decal.png exists")
	var img := (load("res://assets/vfx/bomb_scorch_decal.png") as Texture2D).get_image()
	assert_eq(img.get_width(), 128, "pixel-dither soot decal is 128px wide")
	assert_eq(img.get_height(), 128, "pixel-dither soot decal is 128px tall")
	assert_lt(img.get_pixel(2, 2).a, 0.02, "soot decal corners are fully transparent (no hard border)")
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	var gm: GroundFxMesh3D = stage.ground_fx_mesh()
	var smat: StandardMaterial3D = gm.scorch_decal_material()
	assert_not_null(smat, "GroundScorchDecalMesh3D has StandardMaterial3D")
	assert_eq(gm.scorch_decal_mesh().name, "GroundScorchDecalMesh3D")
	assert_eq(smat.albedo_texture.resource_path, "res://assets/vfx/bomb_scorch_decal.png", "bomb scorch binds pixel-dither charred soot decal")
	assert_eq(smat.texture_filter, BaseMaterial3D.TEXTURE_FILTER_NEAREST, "soot decal uses Nearest filter matching cat shadow")
	assert_eq(smat.render_priority, -2, "soot scorch render_priority -2 (under characters)")
	assert_null(gm.get_node_or_null("GroundCrackDecalMesh3D"), "no GroundCrackDecalMesh3D child remains")
	assert_eq(smat.depth_draw_mode, BaseMaterial3D.DEPTH_DRAW_DISABLED)
	assert_false(smat.no_depth_test)
	assert_lt(smat.render_priority, stage.player_sprite_3d().render_priority)
	assert_lte(gm.position.y, 0.05, "ground decals sit on the ground plane")


func _bomb_hits(layer: Node) -> Array:
	var out: Array = []
	if layer == null:
		return out
	for h in (layer.get("_hit_fx") as Array):
		if (int(h["flags"]) & FxBatch.FX_BOMB) != 0:
			out.append(h)
	return out


func test_meteor_impact_spawns_scaled_watercolor_blast_and_small_scorch() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -180.0), 5000.0)
	run.if_engine._cast_timer = 999.0
	_step(run, 2)
	var lf: Node = run.if_engine.liquid_field
	var ov: Node = lf.get_fx_batch_layer_overlay()
	if ov == null:
		ov = lf.call("get_fx_batch_layer_2d") if lf.has_method("get_fx_batch_layer_2d") else null
	run.if_runtime.set_cup_cards(["car_linear", "fin_meteor_storm"])
	run.if_engine.cast_now(false)
	var saw_meteor := false
	for _i in range(90):
		_step(run, 1)
		for layer in [lf.get_fx_batch_layer_overlay(), lf.call("get_fx_batch_layer_2d") if lf.has_method("get_fx_batch_layer_2d") else null]:
			for h in _bomb_hits(layer):
				saw_meteor = true
				assert_almost_eq(float(h["scale"]), 0.58, 0.001, "meteor watercolor blast is scaled to ~0.58x")
		if saw_meteor:
			break
	assert_true(saw_meteor, "fin_meteor_storm impact spawns the 4-variant watercolor bomb FX")
	var scorch_found := false
	for layer in [lf.get_fx_batch_layer_overlay(), lf.call("get_fx_batch_layer_2d") if lf.has_method("get_fx_batch_layer_2d") else null]:
		if layer == null:
			continue
		for sm in (layer.get("_scorch_marks") as Array):
			scorch_found = true
			assert_lt(float(sm["radius"]), 40.0, "meteor leaves a small proportional soft scorch")
	assert_true(scorch_found, "meteor impact leaves a small soft charred scorch mark")


func test_pull_slam_and_sky_drop_emit_no_crack_or_slam_wave() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -180.0), 5000.0)
	run.if_engine._cast_timer = 999.0
	_step(run, 2)
	run.if_runtime.set_cup_cards(["car_linear", "dmg_pull_slam"])
	run.if_engine.cast_now(false)
	var saw_slam_wave := false
	for _i in range(60):
		_step(run, 1)
		if _has_fx_kind(run, "slam_wave"):
			saw_slam_wave = true
	assert_false(saw_slam_wave, "dmg_pull_slam relies on lift + shadow + slam, no slam_wave/crack")

	var run2 := _make_run()
	run2._player.global_position = Vector2.ZERO
	_spawn_enemy(run2, Vector2(0.0, -180.0), 5000.0)
	run2.if_engine._cast_timer = 999.0
	_step(run2, 2)
	run2.if_runtime.set_cup_cards(["car_sky_drop"])
	run2.if_engine.cast_now(false)
	var saw2 := false
	for _i in range(120):
		_step(run2, 1)
		if _has_fx_kind(run2, "slam_wave"):
			saw2 = true
	assert_false(saw2, "car_sky_drop uses growing shadow + plunge only, no slam_wave/crack")


func test_stun_quake_emits_slam_wave_ripples_and_ground_mesh_is_visible() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -180.0), 5000.0)
	run.if_engine._cast_timer = 999.0
	_step(run, 2)
	run.if_runtime.set_cup_cards(["car_linear", "dmg_stun_quake"])
	run.if_engine.cast_now(false)
	var sw3d: Shockwave3D = run.perspective_stage.shockwave_3d()
	var saw := false
	for _i in range(40):
		_step(run, 1)
		if sw3d.active_count() > 0 or sw3d.total_spawned_count() > 0:
			saw = true
			break
	assert_true(saw, "dmg_stun_quake emits 3D procedural Shockwave3D")
	var gm := GroundFxMesh3D.new()
	add_child_autofree(gm)
	gm.rebuild([{"kind": "slam_wave", "pos": Vector2.ZERO, "radius": 160.0, "age": 0.1, "life": 0.38, "color": Color.RED}], 1.0, 16, 0.0, [], [], Vector2.ZERO, 0)
	assert_true(gm.visible, "ground mesh parent visible when ripples are drawn")
	assert_gt(gm.last_tri_count, 0, "quake ripples produce ground triangles")
	var lf: Node = run.if_engine.liquid_field
	lf.spawn_enemy_hit_fx(Vector2(0.0, -100.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	lf.sync_3d_ground_fx()
	var gm3: GroundFxMesh3D = run.perspective_stage.ground_fx_mesh()
	assert_true(gm3.visible, "ground mesh parent visible so soot scorch child renders")
	assert_true(gm3.scorch_decal_mesh().visible, "soot scorch decal mesh visible")


func test_bomb_explosion_3d_procedural_pixel_multimesh_and_meteor_reuse() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	var b3d: BombExplosion3D = stage.bomb_explosion_3d()
	assert_not_null(b3d, "PerspectiveStage3D owns BombExplosion3D")
	assert_true(b3d is MultiMeshInstance3D, "BombExplosion3D is a MultiMeshInstance3D (1 DC)")
	assert_not_null(b3d.multimesh, "BombExplosion3D has a MultiMesh")
	assert_true(b3d.multimesh.use_custom_data, "MultiMesh enables INSTANCE_CUSTOM for per-bomb seed/progress")
	assert_gte(b3d.multimesh.instance_count, 32, "MultiMesh supports >= 32 simultaneous explosions")
	var smat := b3d.material_override as ShaderMaterial
	assert_not_null(smat, "BombExplosion3D uses ShaderMaterial")
	assert_not_null(smat.shader, "procedural pixel bomb shader loaded cleanly")
	assert_eq(smat.shader.resource_path, "res://shaders/bomb_procedural_pixel.gdshader")
	assert_eq(smat.render_priority, 0, "BombExplosion3D shares character render_priority 0 for real 3D depth occlusion")

	var lf: BulletLiquidField = run.if_engine.liquid_field as BulletLiquidField
	assert_true(lf.bombs_routed_to_3d(), "BulletLiquidField routes FX_BOMB to 3D stage")
	b3d.clear_all()
	lf.spawn_enemy_hit_fx(Vector2(60.0, -40.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	lf.spawn_enemy_hit_fx(Vector2(-60.0, 40.0), FxBatch.FX_BOMB, Vector2.LEFT, 1.0)
	lf.spawn_enemy_hit_fx(Vector2(120.0, 0.0), FxBatch.FX_BOMB, Vector2.UP, 0.58)
	assert_eq(b3d.active_count(), 3, "3 simultaneous explosions batched into BombExplosion3D")
	assert_lte(b3d.last_draw_call_estimate(), 4, "all active explosions + 3D debris/shadow/puff layers draw in <= 4 batched Draw Calls")
	var entries := b3d.active_entries()
	assert_ne(int(entries[0]["seed_i"]), int(entries[1]["seed_i"]), "consecutive bombs get unique procedural seeds")
	assert_almost_eq(float(entries[2]["scale"]), 0.58, 0.001, "fin_meteor_storm reuses BombExplosion3D at 0.58x scale")

	var ov: BulletFxBatchLayer = lf.get_fx_batch_layer_overlay()
	ov._draw()
	assert_eq(ov.last_flipbook_count, 0, "layer 2 flipbook stays 0 when BombExplosion3D is active")

	# Verify clean lifecycle completion (aftermath smoke lives up to ~1.55s)
	for _si in range(18):
		b3d.step(0.1)
	assert_eq(b3d.active_count(), 0, "explosions expire cleanly after lifetime")
	assert_eq(b3d.active_debris_count(), 0, "3D debris & sparks expire cleanly")
	assert_eq(b3d.active_puff_count(), 0, "3D dust ring & aftermath smoke expire cleanly")
	assert_false(b3d.visible, "BombExplosion3D hides itself when 0 active")


func test_bomb_explosion_3d_layered_debris_bounces_dust_ring_and_aftermath_smoke() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_step(run, 2)
	var b3d: BombExplosion3D = run.perspective_stage.bomb_explosion_3d()
	assert_not_null(b3d.debris_multimesh(), "BombExplosion3D owns batched BombDebris3D MultiMesh")
	assert_not_null(b3d.shadow_multimesh(), "BombExplosion3D owns batched BombDebrisShadows3D MultiMesh")
	assert_not_null(b3d.puff_multimesh(), "BombExplosion3D owns batched BombPuffs3D MultiMesh")
	assert_eq((b3d.debris_multimesh().material_override as ShaderMaterial).render_priority, 0)
	assert_eq((b3d.shadow_multimesh().material_override as ShaderMaterial).render_priority, -1)
	assert_eq((b3d.puff_multimesh().material_override as ShaderMaterial).render_priority, 0)

	# 1. Full-scale 1.0x explosion spawns 10-14 debris chunks + 6-8 sparks, 5-7 dust puffs, 3-5 aftermath smoke puffs
	b3d.clear_all()
	b3d.spawn_explosion(Vector2(0.0, -40.0), 1.0, 12345)
	var chunks := 0
	var sparks := 0
	for d in b3d.active_debris_entries():
		if bool(d["is_spark"]):
			sparks += 1
		else:
			chunks += 1
	assert_true(chunks >= 10 and chunks <= 14, "1.0x bomb spawns 10-14 3D pixel debris chunks")
	assert_true(sparks >= 6 and sparks <= 8, "1.0x bomb spawns 6-8 warm yellow-orange sparks")

	var dust_n := 0
	var smoke_n := 0
	for pf in b3d.active_puff_entries():
		if bool(pf["is_smoke"]):
			smoke_n += 1
		else:
			dust_n += 1
	assert_true(dust_n >= 5 and dust_n <= 7, "1.0x bomb spawns 5-7 ground dust ring puffs")
	assert_true(smoke_n >= 3 and smoke_n <= 5, "1.0x bomb spawns 3-5 delayed slow-rising aftermath smoke puffs")
	assert_true(b3d.shadow_multimesh().visible, "airborne debris chunks project ground pixel shadows")

	# Step to t=0.14s: ground dust ring is active, debris airborne
	for _i in range(7):
		b3d.step(0.02)
	assert_true(b3d.puff_multimesh().visible, "ground dust puff ring visible at t=0.14s")
	assert_gt(b3d.puff_multimesh().multimesh.visible_instance_count, 0)

	# Step through t=0.80s: verify real 2-bounce physics and slow-rising aftermath smoke (+y)
	var saw_bounce := false
	var max_bounces := 0
	var smoke_start_y := {}
	var smoke_rose := false
	for _j in range(38):
		b3d.step(0.02)
		for d in b3d.active_debris_entries():
			var b := int(d["bounces"])
			if b >= 1:
				saw_bounce = true
			if b > max_bounces:
				max_bounces = b
		for pf in b3d.active_puff_entries():
			if bool(pf["is_smoke"]) and float(pf["delay"]) <= 0.0:
				var k := float(pf["seed_f"])
				if not smoke_start_y.has(k):
					smoke_start_y[k] = float(pf["y"])
				elif float(pf["y"]) > float(smoke_start_y[k]) + 0.12:
					smoke_rose = true
	assert_true(saw_bounce, "3D debris chunks execute real ground bounces")
	assert_lte(max_bounces, 2, "3D debris bounces capped at 2")
	assert_true(smoke_rose, "delayed aftermath smoke puffs rise slowly upward (+y)")

	# 2. fin_meteor_storm (0.58x) scales particle counts & sizes proportionally
	b3d.clear_all()
	b3d.spawn_explosion(Vector2(40.0, 20.0), 0.58, 54321)
	var m_chunks := 0
	var m_sparks := 0
	for d in b3d.active_debris_entries():
		if bool(d["is_spark"]):
			m_sparks += 1
		else:
			m_chunks += 1
	var m_dust := 0
	var m_smoke := 0
	for pf in b3d.active_puff_entries():
		if bool(pf["is_smoke"]):
			m_smoke += 1
		else:
			m_dust += 1
	assert_lt(m_chunks, 10, "0.58x meteor storm scales down debris chunk count")
	assert_lt(m_sparks, 6, "0.58x meteor storm scales down spark count")
	assert_lt(m_dust, 5, "0.58x meteor storm scales down dust puff count")
	assert_lte(m_smoke, 3, "0.58x meteor storm scales down aftermath smoke count")

	# 3. Verify zero red (#FF1A38 / crimson) in all 4 bomb shaders
	for sh_path in [
		"res://shaders/bomb_procedural_pixel.gdshader",
		"res://shaders/bomb_pixel_debris.gdshader",
		"res://shaders/bomb_pixel_shadow.gdshader",
		"res://shaders/bomb_pixel_puff.gdshader",
	]:
		var sh: Shader = load(sh_path)
		assert_not_null(sh, "shader loads cleanly: %s" % sh_path)
		assert_false(sh.code.contains("FF1A38"), "no red hex in %s" % sh_path)
		assert_false(sh.code.contains("return;"), "no bare return in fragment shader %s" % sh_path)

	# 4. Verify BulletFxBatchLayer skips redundant 2D bomb debris when bombs_routed_to_3d is true
	var lf: BulletLiquidField = run.if_engine.liquid_field as BulletLiquidField
	var ov: BulletFxBatchLayer = lf._ensure_fx_batch_overlay()
	ov.clear_entries()
	lf.sync_3d_ground_fx()
	ov.spawn_hit_fx(Vector2(10.0, 10.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	ov.step_pools(0.08)
	ov._draw()
	assert_eq(ov.last_tri_count, 0, "layer 2 skips redundant 2D bomb debris when 3D bomb routing is active")



func test_procedural_3d_pixel_shockwave() -> void:
	var run := _make_run()
	var stage: PerspectiveStage3D = run.perspective_stage as PerspectiveStage3D
	assert_not_null(stage, "PerspectiveStage3D exists")
	var sw3d: Shockwave3D = stage.shockwave_3d()
	assert_not_null(sw3d, "Shockwave3D is mounted inside PerspectiveStage3D._world_root")
	assert_true(sw3d is MultiMeshInstance3D, "Shockwave3D extends MultiMeshInstance3D")
	assert_not_null(sw3d.multimesh, "Shockwave3D has MultiMesh")
	assert_true(sw3d.multimesh.use_custom_data, "Shockwave3D enables INSTANCE_CUSTOM")
	assert_gte(sw3d.multimesh.instance_count, 32, "Shockwave3D capacity >= 32")

	var sh: Shader = load("res://shaders/shockwave_procedural.gdshader")
	assert_not_null(sh, "shockwave_procedural.gdshader loads cleanly")
	assert_false(sh.code.contains("return;"), "no bare return in fragment shader")

	# 1. dmg_shockwave routes to Shockwave3D (style=0) and NEVER spawns old black "ring" on layer 2
	sw3d.clear_all()
	run.if_engine._fx_list.clear()
	var dummy_ent := {
		"pos": Vector2(24.0, -48.0),
		"vel": Vector2.ZERO,
		"components": [],
		"_comp_set": {},
		"elements": [],
		"source_slots": [],
		"depth": 0,
		"alive": true,
		"lifetime": 1.0,
		"age": 0.0,
		"bomb_exploded": false,
		"liquid_fx": {},
		"color": Color.WHITE,
	}
	run.if_engine._aoe_calls_this_frame = 0
	run.if_engine._attach_card_to_target({"type": "entity", "ref": dummy_ent}, "dmg_shockwave", 1.0, dummy_ent, [], 0)
	assert_eq(sw3d.active_count(), 1, "dmg_shockwave spawns 1 Shockwave3D instance")
	assert_gte(sw3d.active_puff_count(), 6, "dmg_shockwave spawns 6-8 ground-hugging dust puffs")
	assert_lte(sw3d.draw_call_estimate(), 2, "Shockwave3D uses <= 2 Draw Calls")
	var snap1: Array[Dictionary] = sw3d.get_active_snapshot()
	assert_eq(int(snap1[0]["style"]), Shockwave3D.STYLE_SHOCKWAVE, "dmg_shockwave uses style 0 (mint-cyan)")
	for fx in run.if_engine._fx_list:
		assert_ne(str(fx.get("kind", "")), "ring", "dmg_shockwave must NOT spawn legacy black ring on layer 2")

	# 2. dmg_stun_quake routes to Shockwave3D (style=1) with distinct seed
	var dummy_ent2 := dummy_ent.duplicate(true)
	dummy_ent2["pos"] = Vector2(-64.0, -90.0)
	run.if_engine._aoe_calls_this_frame = 0
	run.if_engine._attach_card_to_target({"type": "entity", "ref": dummy_ent2}, "dmg_stun_quake", 1.0, dummy_ent2, [], 0)
	assert_eq(sw3d.active_count(), 2, "dmg_stun_quake spawns a second Shockwave3D instance")
	var snap2: Array[Dictionary] = sw3d.get_active_snapshot()
	assert_eq(int(snap2[1]["style"]), Shockwave3D.STYLE_STUN_QUAKE, "dmg_stun_quake uses style 1 (crimson)")
	assert_ne(int(snap2[0]["seed_i"]), int(snap2[1]["seed_i"]), "consecutive shockwaves get distinct procedural seeds")

	# 3. 12 simultaneous shockwaves stay batched in <= 2 Draw Calls and clean up completely after lifetime
	sw3d.clear_all()
	var seen_seeds := {}
	for k in range(12):
		var p := Vector2(float(k % 4) * 70.0 - 105.0, float(k / 4) * 70.0 - 105.0)
		var s := stage.spawn_shockwave_3d(p, 150.0, k % 2)
		seen_seeds[s] = true
	assert_eq(sw3d.active_count(), 12, "12 simultaneous shockwaves active")
	assert_eq(seen_seeds.size(), 12, "all 12 simultaneous shockwaves have unique seeds")
	sw3d.step(0.08)
	assert_lte(sw3d.draw_call_estimate(), 2, "12 simultaneous shockwaves still batch into <= 2 Draw Calls")
	for _step in range(30):
		sw3d.step(0.05)
	assert_eq(sw3d.active_count(), 0, "all shockwaves expire cleanly with zero leftovers")
	assert_eq(sw3d.active_puff_count(), 0, "all dust puffs expire cleanly with zero leftovers")
	assert_false(sw3d.visible, "Shockwave3D hides cleanly when idle")


func test_procedural_ground_shadows_zero_bayer_and_height_coupling() -> void:
	# 1. Both procedural shadow shaders load cleanly with zero Bayer checkerboard & zero bare returns
	for sh_path in [
		"res://shaders/procedural_ground_shadow.gdshader",
		"res://shaders/bomb_pixel_shadow.gdshader",
	]:
		var sh: Shader = load(sh_path)
		assert_not_null(sh, "procedural shadow shader loads: %s" % sh_path)
		assert_false(sh.code.contains("bayer4"), "zero Bayer checkerboard in %s" % sh_path)
		assert_false(sh.code.contains("sampler2D"), "zero texture samplers in %s" % sh_path)
		assert_false(sh.code.contains("return;"), "no bare return in %s" % sh_path)

	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var e := _spawn_enemy(run, Vector2(0.0, -140.0), 5000.0)
	_step(run, 2)

	var stage: PerspectiveStage3D = run.perspective_stage as PerspectiveStage3D
	assert_not_null(stage, "PerspectiveStage3D exists")
	stage._process(0.016)

	# 2. Cat shadow uses zero-texture procedural_ground_shadow.gdshader at render_priority = -1
	var psh: MeshInstance3D = stage.player_shadow_3d()
	assert_not_null(psh, "cat ground shadow exists")
	assert_true(psh.material_override is ShaderMaterial, "cat shadow uses ShaderMaterial")
	var pmat: ShaderMaterial = psh.material_override as ShaderMaterial
	assert_eq(pmat.shader.resource_path, "res://shaders/procedural_ground_shadow.gdshader", "cat shadow uses procedural_ground_shadow.gdshader")
	assert_eq(pmat.render_priority, -1, "cat shadow sits at render_priority = -1 below characters")

	# 3. Enemy shadow batch uses MultiMeshInstance3D + procedural_ground_shadow.gdshader (INSTANCE_CUSTOM, zero texture)
	var emm: MultiMeshInstance3D = stage.enemy_shadow_multimesh()
	assert_not_null(emm, "enemy shadow MultiMeshInstance3D exists")
	assert_true(emm.multimesh.use_custom_data, "enemy shadow MultiMesh enables INSTANCE_CUSTOM")
	assert_true(emm.material_override is ShaderMaterial, "enemy shadow batch uses ShaderMaterial")
	var emat: ShaderMaterial = emm.material_override as ShaderMaterial
	assert_eq(emat.shader.resource_path, "res://shaders/procedural_ground_shadow.gdshader", "enemy shadow batch uses procedural_ground_shadow.gdshader")
	assert_eq(emat.render_priority, -1, "enemy shadow batch sits at render_priority = -1")

	# 4. Dynamic height coupling responds cleanly when enemy is lifted high (dmg_pull_slam visual_lift_px)
	e.global_position = Vector2(0.0, -20.0)
	stage._sync_enemies(0.016)
	var pool: Array = stage.get("_enemy_pool")
	assert_gt(pool.size(), 0, "enemy visual pool populated")
	var h_grounded: float = float(pool[0].shadow.height_norm)
	for c in run._entities.get_children():
		if c is Enemy:
			c.set_meta("visual_lift_px", 140.0)
	stage._sync_enemies(0.016)
	var h_airborne: float = float(pool[0].shadow.height_norm)
	assert_gt(h_airborne, h_grounded + 0.35, "airborne enemy lift increases shadow height_norm cleanly")
	for c in run._entities.get_children():
		if c is Enemy and c.has_meta("visual_lift_px"):
			c.remove_meta("visual_lift_px")


func test_aoe_damage_routes_to_shockwave_3d_with_zero_legacy_ring() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var e := _spawn_enemy(run, Vector2(0.0, -120.0), 5000.0)
	_step(run, 2)

	var stage: PerspectiveStage3D = run.perspective_stage as PerspectiveStage3D
	var sw3d: Shockwave3D = stage.shockwave_3d()
	sw3d.clear_all()
	run.if_engine._fx_list.clear()
	run.if_engine._aoe_calls_this_frame = 0

	run.if_engine._trigger_aoe_damage(Vector2(0.0, -120.0), 130.0, 25.0, 240.0, Color.html("#73D7FF"), {}, [e], true)
	assert_eq(sw3d.active_count(), 1, "_trigger_aoe_damage(..., true) routes to Shockwave3D on 3D stage")
	for fx in run.if_engine._fx_list:
		assert_ne(str(fx.get("kind", "")), "ring", "_trigger_aoe_damage must NOT emit legacy black ring when 3D Shockwave3D is active")
