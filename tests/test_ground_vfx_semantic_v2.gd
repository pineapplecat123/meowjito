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
	assert_true(_has_fx_kind(run, "slam_wave"), "dmg_stun_quake emits slam_wave semantic kind")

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
	assert_eq(gm.last_tri_count, 36, "lob_target renders clean 2-layer 18-seg oval shadow (no brackets/crosshair/ring)")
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
		assert_eq(gm.last_crack_draw_call_estimate, 1, "GroundCrackDecalMesh3D batches crack decals into 1 DC")
		assert_eq(gm.last_crack_decal_count, 1, "slam_wave stamps 1 real ground_crack_decal.png quad")
		assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "EngineFxOverlay batches aerial hook_pulse into 1 DC")


func test_bomb_v5_flipbook_timing_2bounce_debris_and_low_draw_calls() -> void:
	assert_not_null(FxBatch.BOMB_V5_FLIPBOOK_TEX, "bomb_v5_flipbook.png atlas preloaded")
	assert_eq(FxBatch.BOMB_V5_FLIPBOOK_TEX.get_width(), 1024, "flipbook width is 1024px (4x256)")
	assert_eq(FxBatch.BOMB_V5_FLIPBOOK_TEX.get_height(), 1024, "flipbook height is 1024px (4x256)")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.01), 0, "F1 dark anticipation frame")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.06), 1, "F2 blinding flash snap frame")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.11), 2, "F3 flash + shockwave crown frame")
	assert_gte(FxBatch.bomb_flipbook_frame_index(0.35), 7, "F8+ chew-out erosion starts ~34% lifetime (~66% duration)")
	assert_eq(FxBatch.bomb_flipbook_frame_index(0.99), 15, "F16 clean dry-out frame")

	var layer := FxBatch.new()
	add_child_autofree(layer)
	layer.set_world_projector(func(wp: Vector2) -> Dictionary:
		return {"ok": true, "screen": wp, "scale": 1.0}
	)
	layer.scorch_marks_routed_to_3d = true
	layer.spawn_hit_fx(Vector2(240.0, 260.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	layer.step_pools(0.10)
	layer._draw()
	assert_eq(layer.last_flipbook_count, 1, "Bomb v5 renders 1 flipbook quad from single atlas")
	assert_gt(layer.last_tri_count, 20, "Bomb v5 renders 2-bounce physics debris shards in triangle batch")
	assert_lte(layer.last_draw_call_estimate, 2, "Bomb v5 uses <=2 DCs total (1 atlas + 1 debris tri array)")
	var hit: Dictionary = layer._hit_fx[0]
	hit["age"] = float(hit["life"]) * 0.145
	for test_seed in [0, 1]:
		hit["seed"] = test_seed
		layer._draw()
		var q: Dictionary = layer._bomb_flipbook_quads[0]
		var src: Rect2 = q["src"]
		var dst: Rect2 = q["dst"]
		assert_eq(src, Rect2(768.0, 0.0, 256.0, 256.0), "Both normal and mirrored bombs sample the correct atlas cell")
		assert_almost_eq(dst.position.x, 240.0 - absf(dst.size.x) * 0.5, 0.01, "Mirrored bomb stays centered on the explosion")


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

	var cmat: StandardMaterial3D = gm.crack_decal_material()
	assert_not_null(cmat, "GroundCrackDecalMesh3D has StandardMaterial3D")
	assert_not_null(cmat.albedo_texture, "GroundCrackDecalMesh3D binds real ground_crack_decal.png texture")
	assert_eq(cmat.depth_draw_mode, BaseMaterial3D.DEPTH_DRAW_DISABLED)
	assert_false(cmat.no_depth_test)
	assert_eq(cmat.render_priority, -2, "GroundCrackDecalMesh3D render_priority is -2 (strictly below characters)")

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
	assert_eq(gm.last_scorch_count, 1, "bomb crater routed to 3D crack decal mesh")
	assert_eq(gm.last_crack_decal_count, 2, "slam_wave + bomb crater = 2 textured quads in 1 DC")
	assert_eq(gm.last_crack_draw_call_estimate, 1, "all crack decals batched into 1 DC")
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
	assert_eq(gm.last_scorch_count, 1, "bomb crater IS routed to 3D ground crack decal mesh")
	assert_eq(gm.last_crack_decal_count, 1, "bomb crater renders 1 crack decal quad on 3D ground")
	assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "aerial hook_pulse remains on layer 2 EngineFxOverlay")
	assert_eq(fx_batch.last_flipbook_count, 1, "aerial bomb v5 flipbook renders on layer 2")
	assert_gt(fx_batch.last_tri_count, 20, "aerial bomb v5 2-bounce debris renders on layer 2")
