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


func test_slam_wave_delayed_detonate_and_hook_pulse_kinds() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -140.0))
	run.if_runtime.set_cup_cards(["car_linear", "dmg_stun_quake"])
	run.if_engine.cast_now(false)
	_step(run, 14)
	assert_true(_has_fx_kind(run, "slam_wave"), "dmg_stun_quake emits slam_wave semantic kind")

	var run2 := _make_run()
	run2._player.global_position = Vector2.ZERO
	_spawn_enemy(run2, Vector2(0.0, -240.0))
	run2.if_runtime.set_cup_cards(["car_linear", "dmg_delayed_detonate"])
	run2.if_engine.cast_now(false)
	_step(run2, 10)
	var saw_dd := false
	for fx in run2.if_engine._fx_list:
		if str(fx.get("kind", "")) == "delayed_detonate" and float(fx.get("progress", 0.0)) > 0.0:
			saw_dd = true
	assert_true(saw_dd, "dmg_delayed_detonate emits delayed_detonate with advancing fuse progress")

	var run3 := _make_run()
	run3._player.global_position = Vector2.ZERO
	_spawn_enemy(run3, Vector2(0.0, -160.0))
	run3.if_runtime.set_cup_cards(["car_linear", "hook_spawn", "dmg_shockwave"])
	run3.if_engine.cast_now(false)
	_step(run3, 4)
	assert_true(_has_fx_kind(run3, "hook_pulse"), "hook_spawn emits hook_pulse semantic kind")


func test_overlay_splash_fx_batches_all_6_kinds_in_single_triangle_draw() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	# Inject all 6 semantic VFX kinds directly into engine fx list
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
		assert_eq(gm.last_draw_call_estimate, 1, "GroundFxMesh3D batches all ground semantic VFX into 1 draw call")
		assert_gt(gm.last_tri_count, 150, "GroundFxMesh3D generated batched 3D triangles for all ground kinds")
		assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "EngineFxOverlay batches aerial hook_pulse into 1 triangle-array draw call")
		assert_gt(int(ov_fx.get("last_tri_count")), 10, "EngineFxOverlay generated batched triangles for aerial hook_pulse")


func test_bullet_fx_batch_layer_single_triangle_draw() -> void:
	var layer := FxBatch.new()
	add_child_autofree(layer)
	layer.set_world_projector(func(wp: Vector2) -> Dictionary:
		return {"ok": true, "screen": wp, "scale": 1.0}
	)
	layer.spawn_hit_fx(Vector2(200.0, 200.0), FxBatch.FX_BOMB | FxBatch.FX_FIRE, Vector2.RIGHT, 1.0)
	layer._draw()
	assert_eq(layer.last_draw_call_estimate, 1, "BulletFxBatchLayer batches geometry into 1 triangle-array draw call")
	assert_gt(layer.last_tri_count, 20, "BulletFxBatchLayer generated batched triangles")


func test_zero_antialiased_true_in_modified_vfx_scripts() -> void:
	for p in [
		"res://scripts/combat/bullet_fx_batch_layer.gd",
		"res://scripts/infinite_firepower/if_combat_engine.gd",
	]:
		var f := FileAccess.open(p, FileAccess.READ)
		assert_not_null(f, "opened %s" % p)
		var txt := f.get_as_text()
		f.close()
		var bad_rx := RegEx.new()
		bad_rx.compile("draw_(line|polyline|arc)\\([^\\n]*,\\s*true\\s*\\)")
		assert_null(bad_rx.search(txt), "no antialiased=true in %s" % p)

func test_delayed_fuse_survives_fx_pressure_and_clears_on_detonation() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	var enemy := _spawn_enemy(run, Vector2(400.0, -160.0))
	var eng: Node = run.if_engine
	var cards: Array[String] = ["dmg_delayed_detonate"]
	var enemies: Array = [enemy]
	var center := Vector2(0.0, -160.0)
	var bomb: Dictionary = eng._spawn_carrier("car_static", center, -PI * 0.5, 0, [], cards, enemies)
	assert_false(bomb.is_empty())
	eng._attach_card_to_target({"type": "entity", "ref": bomb}, "dmg_delayed_detonate", 1.0, bomb, enemies, 0)
	bomb["pos"] = center
	bomb["vel"] = Vector2.ZERO
	bomb["bomb_timer"] = 1.7
	bomb["bomb_fuse_total"] = 1.7
	bomb["lifetime"] = 5.0
	eng._cast_timer = 999.0
	_step(run, 1)
	var fuse: Dictionary = bomb.get("delayed_detonate_fx", {})
	assert_false(fuse.is_empty(), "delayed bomb creates a ground fuse")
	assert_gte(float(fuse.get("radius", 0.0)), 140.0)
	for i in range(30):
		eng._add_fx("beam", center, center + Vector2(20, 0), 4.0, Color.WHITE, 0.1, 2.0)
	assert_true(eng._fx_list.has(fuse), "later effects must not evict an active fuse warning")
	_step(run, 60)
	assert_false(bool(bomb["bomb_exploded"]))
	assert_gt(float(fuse.get("progress", 0.0)), 0.5)
	assert_lt(float(fuse.get("progress", 0.0)), 0.75)
	_step(run, 45)
	assert_true(bool(bomb["bomb_exploded"]), "bomb detonates when fuse completes")
	assert_false(eng._fx_list.has(fuse), "fuse warning is removed at detonation")


func test_bomb_v4_scale_smoke_debris_and_single_draw_call() -> void:
	var layer := FxBatch.new()
	add_child_autofree(layer)
	layer.spawn_hit_fx(Vector2(240.0, 260.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	var scorches: Array = layer.get("_scorch_marks")
	assert_eq(scorches.size(), 1, "bomb v4 spawns enlarged scorch crater")
	assert_gte(float((scorches[0] as Dictionary).get("radius", 0.0)), 44.0, "bomb v4 crater radius scaled ~1.8x")
	# Impact frame (age=0.02)
	layer.step_pools(0.02)
	layer._draw()
	assert_eq(layer.last_draw_call_estimate, 1, "bomb v4 impact frame stays 1 draw call")
	var impact_tris := layer.last_tri_count
	assert_gt(impact_tris, 80, "bomb v4 impact frame generates rich jagged geometry")
	# Mid-blast: blast clouds + billowing comic smoke puffs + flying parabolic debris (age=0.32)
	layer.step_pools(0.30)
	layer._draw()
	assert_eq(layer.last_draw_call_estimate, 1, "bomb v4 mid-blast smoke+debris stays 1 draw call")
	assert_gt(layer.last_tri_count, 160, "bomb v4 mid-blast batches smoke puffs + flying debris shards")
	# Late smoke billow & debris settle (age=0.72)
	layer.step_pools(0.40)
	layer._draw()
	assert_eq(layer.last_draw_call_estimate, 1, "bomb v4 late smoke settle stays 1 draw call")
	assert_gt(layer.last_tri_count, 80, "bomb v4 smoke & debris persist smoothly into late lifetime")


func test_bomb_v4_3d_2d_synced_shake_and_chain_cap() -> void:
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
	# Trigger bomb v4 shake: immediate frame-0 kick + 3D/2D projection lockstep
	stage.trigger_bomb_shake(1.0)
	assert_gte(stage.current_shake_px(), 30.0, "bomb v4 shake amplitude is punchy (>=30px)")
	assert_gt(stage.current_shake_offset_3d().length(), 0.05, "frame-0 3D shake offset applied immediately")
	var after_cam_pos: Vector3 = stage._camera_3d.global_position
	assert_gt(after_cam_pos.distance_to(before_cam_pos), 0.05, "3D camera immediately moved on frame 0")
	if bool(before_proj.get("ok", false)):
		var after_proj: Dictionary = field._project_world_fx_point(world_pt)
		assert_true(bool(after_proj.get("ok", false)), "2D overlay projection valid during shake")
		var scr_delta: float = (after_proj["screen"] as Vector2).distance_to(before_proj["screen"] as Vector2)
		assert_gt(scr_delta, 4.0, "2D world-to-screen projection shifts in exact lockstep with 3D camera shake")
	# 5-bomb rapid chain respects cooldown & anti-dizzy cap
	for _i in range(5):
		stage._step_hitstop_and_shake(0.06)
		stage.trigger_bomb_shake(1.0)
	assert_lte(stage.current_shake_px(), stage.BOMB_SHAKE_CHAIN_CAP_PX + 0.01, "5-bomb chain stays within anti-dizzy cap")
	# Clean crisp decay within 0.30s
	for _j in range(18):
		stage._step_hitstop_and_shake(0.02)
	assert_almost_eq(stage.current_shake_px(), 0.0, 0.05, "bomb v4 shake decays crisply to zero within 0.30s")
	assert_almost_eq(stage.current_shake_offset_3d().length(), 0.0, 0.001, "3D shake offset resets cleanly to zero")


func test_ground_vfx_and_scorch_marks_route_to_3d_ground_mesh_below_characters() -> void:
	var run := _make_run()
	run._player.global_position = Vector2.ZERO
	_spawn_enemy(run, Vector2(0.0, -160.0))
	_step(run, 2)
	var stage: PerspectiveStage3D = run.perspective_stage
	var gm: GroundFxMesh3D = stage.ground_fx_mesh()
	assert_not_null(gm, "PerspectiveStage3D exposes GroundFxMesh3D")
	assert_lte(gm.position.y, 0.05, "GroundFxMesh3D sits strictly on ground plane (y <= 0.05)")
	var gmat: StandardMaterial3D = gm.ground_material()
	assert_not_null(gmat, "GroundFxMesh3D has StandardMaterial3D")
	assert_eq(gmat.depth_draw_mode, BaseMaterial3D.DEPTH_DRAW_DISABLED, "GroundFxMesh3D disables depth write so characters never clip")
	assert_false(gmat.no_depth_test, "GroundFxMesh3D keeps depth test enabled against ground plane")
	assert_lt(gmat.render_priority, 0, "GroundFxMesh3D render_priority is strictly below cat/enemy Sprite3D (0)")
	assert_lt(gmat.render_priority, stage.player_sprite_3d().render_priority, "GroundFxMesh3D draws strictly before PlayerCat3D")

	var lf: BulletLiquidField = run.if_engine.liquid_field as BulletLiquidField
	var ov_fx: Node2D = lf.get("_ov_fx")
	var fx_batch: BulletFxBatchLayer = lf._ensure_fx_batch_overlay()

	# Inject ONLY ground-plane kinds + a bomb scorch crater (no aerial FX)
	run.if_engine._fx_list.clear()
	for k in ["lob_target", "slam_wave", "force_attract", "force_repel", "force_vortex", "grind_field", "element_pool", "delayed_detonate"]:
		var e: Dictionary = run.if_engine._add_fx(k, Vector2(0.0, -160.0), Vector2(0.0, -160.0), 80.0, Color.html("#FF1A38"), 1.0, 3.5)
		if not e.is_empty():
			e["age"] = 0.25
			if k == "element_pool":
				e["element"] = "fire"
			elif k == "delayed_detonate":
				e["progress"] = 0.55

	fx_batch.clear_entries()
	fx_batch.spawn_hit_fx(Vector2(0.0, -160.0), FxBatch.FX_BOMB, Vector2.RIGHT, 1.0)
	# Clear aerial hit burst so only the ground scorch mark remains in fx_batch
	(fx_batch.get("_hit_fx") as Array).clear()

	lf.sync_3d_ground_fx()
	ov_fx._draw()
	fx_batch._draw()

	assert_true(lf.ground_fx_routed_to_3d(), "ground FX routed to 3D stage when active")
	assert_true(fx_batch.scorch_marks_routed_to_3d, "scorch marks routed to 3D stage when active")
	assert_eq(gm.last_draw_call_estimate, 1, "3D ground mesh uses exactly 1 draw call")
	assert_eq(gm.last_fx_count, 8, "all 8 ground semantic kinds rendered in 3D ground mesh")
	assert_eq(gm.last_scorch_count, 1, "bomb scorch crater rendered in 3D ground mesh")
	assert_gt(gm.last_tri_count, 200, "3D ground mesh contains full semantic + crater geometry")
	assert_eq(int(ov_fx.get("last_draw_call_estimate")), 0, "layer 2 EngineFxOverlay skips ground kinds (0 dc, no double-draw)")
	assert_eq(int(ov_fx.get("last_tri_count")), 0, "layer 2 EngineFxOverlay emits 0 triangles for ground kinds")
	assert_eq(fx_batch.last_draw_call_estimate, 0, "layer 2 BulletFxBatchLayer skips scorch marks (0 dc when no aerial bursts)")
	assert_eq(fx_batch.last_tri_count, 0, "layer 2 BulletFxBatchLayer emits 0 triangles for scorch marks")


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

	lf.sync_3d_ground_fx()
	ov_fx._draw()
	fx_batch._draw()

	assert_eq(gm.last_fx_count, 0, "aerial hook_pulse is NOT routed to 3D ground mesh")
	assert_eq(gm.last_scorch_count, 1, "bomb crater IS routed to 3D ground mesh")
	assert_eq(int(ov_fx.get("last_draw_call_estimate")), 1, "aerial hook_pulse remains on layer 2 EngineFxOverlay")
	assert_gt(int(ov_fx.get("last_tri_count")), 10, "aerial hook_pulse emits triangles on layer 2")
	assert_eq(fx_batch.last_draw_call_estimate, 1, "aerial bomb blast/smoke/debris remains on layer 2 BulletFxBatchLayer")
	assert_gt(fx_batch.last_tri_count, 80, "aerial bomb v4 blast emits triangles on layer 2")
