extends SceneTree

## Round-3 P0 3-Tier Automated Stress Suite + OpenGL3 Draw-Call Breakdown
## Usage:
##   godot --headless --path . -s res://tools/perf_suite_3tier.gd
##   xvfb-run -a godot --rendering-driver opengl3 --path . -s res://tools/perf_suite_3tier.gd -- --render

const DT := 1.0 / 60.0

const TIER3_EXTREME_CUPS := [
	{
		"id": "E1_split_spiral_nuke",
		"cards": ["car_linear", "geo_ring", "geo_spiral", "geo_split", "kin_pinball", "hook_bounce", "hook_hit", "dmg_delayed_detonate", "fin_super_nuke", "meta_loop_2x"],
	},
	{
		"id": "E2_cross8_chain_meteor",
		"cards": ["car_linear", "geo_cross8", "geo_ring", "hook_pulse", "hook_hit", "dmg_chain_jump", "fin_meteor_storm", "elem_volt", "elem_fire", "meta_loop_2x"],
	},
	{
		"id": "E3_spawner_tether_orbit",
		"cards": ["car_static", "geo_cross8", "geo_spiral", "dmg_spawner", "dmg_tether_cut", "kin_orbit", "force_vortex", "hook_pulse", "elem_oil", "meta_copy_prev"],
	},
	{
		"id": "E4_omega_divide3_nuke",
		"cards": ["geo_cross8", "elem_catalyze", "fin_super_nuke", "fin_omega_beam", "ptr_omega", "geo_ring", "car_linear", "meta_loop_2x", "ptr_divide_3", "fin_meteor_storm"],
	},
	{
		"id": "E5_bounce_detonate_shock",
		"cards": ["car_linear", "kin_pinball", "kin_pierce", "geo_fan", "hook_bounce", "hook_expire", "dmg_delayed_detonate", "dmg_shockwave", "dmg_pull_slam", "meta_if_hit_or_kill"],
	},
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var render_mode := "--render" in args

	GameSettings.set_quality("standard")
	var run_script := load("res://scripts/combat/combat_run.gd") as Script
	var run: Node = run_script.new()
	root.add_child(run)
	await process_frame
	await process_frame

	if not run.infinite_firepower_mode:
		run.enter_infinite_firepower(42)
		await process_frame
		await process_frame

	run.if_engine.enabled = true
	if run.if_spawner != null:
		run.if_spawner.enabled = false
	run.if_engine.enemies_provider = func() -> Array:
		var out: Array = []
		if run._entities != null:
			for c in run._entities.get_children():
				if c is Enemy and (c as Enemy).is_alive():
					out.append(c)
		return out
	if run.perspective_stage != null:
		run.perspective_stage._ensure_shard_pool()

	if render_mode:
		await _run_render_tiers(run)
	else:
		await _run_headless_tiers(run)

	run.queue_free()
	await process_frame
	quit(0)


func _run_headless_tiers(run: Node) -> void:
	# ---- TIER 1: SMOKE ----
	var base_nodes := _count_nodes(run)
	var smoke := await _bench_cup(run, ["car_linear", "geo_fan", "elem_fire", "hook_hit", "dmg_shockwave"], 24, 180)
	var post_nodes := _count_nodes(run)
	print("=== TIER 1: SMOKE (24 enemies, 180 frames, standard) ===")
	print("eng_p95=%.2f ms | s3d_p95=%.2f ms | tot_p95=%.2f ms | tot_p99=%.2f ms | max=%.2f ms | max_bul=%d | max_fx=%d | node_delta=%d | churn=%d" % [
		smoke["eng_p95"], smoke["s3d_p95"], smoke["tot_p95"], smoke["tot_p99"], smoke["tot_max"],
		smoke["max_bullets"], smoke["max_fx"], post_nodes - base_nodes, smoke["node_churn"]
	])

	# ---- TIER 2: HIGH-LOAD (100 random 10-card cups, 80 enemies) ----
	var all_ids: Array[String] = []
	for item in run.if_catalog.items.values():
		all_ids.append(str(item.get("id", "")))
	all_ids.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20270102

	var t2_eng: Array[float] = []
	var t2_s3d: Array[float] = []
	var t2_tot: Array[float] = []
	var t2_p99: Array[float] = []
	var t2_max := 0.0
	var t2_max_bul := 0
	var t2_max_fx := 0
	var over_25 := 0
	var over_35_p99 := 0
	var over_60_max := 0
	var t2_rows: Array[Dictionary] = []

	for i in range(100):
		var cards: Array[String] = []
		var pool := all_ids.duplicate()
		for _s in range(10):
			if pool.is_empty():
				break
			var idx := rng.randi_range(0, pool.size() - 1)
			cards.append(pool[idx])
			pool.remove_at(idx)
		var r := await _bench_cup(run, cards, 80, 90)
		r["idx"] = i
		r["cards"] = cards
		t2_rows.append(r)
		t2_eng.append(r["eng_p95"])
		t2_s3d.append(r["s3d_p95"])
		t2_tot.append(r["tot_p95"])
		t2_p99.append(r["tot_p99"])
		t2_max = maxf(t2_max, float(r["tot_max"]))
		t2_max_bul = maxi(t2_max_bul, int(r["max_bullets"]))
		t2_max_fx = maxi(t2_max_fx, int(r["max_fx"]))
		if float(r["tot_p95"]) > 2.5:
			over_25 += 1
		if float(r["tot_p99"]) > 3.5:
			over_35_p99 += 1
		if float(r["tot_max"]) > 6.0:
			over_60_max += 1

	t2_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["tot_p95"]) > float(b["tot_p95"]))
	print("")
	print("=== TIER 2: HIGH-LOAD (100 random 10-card cups, 80 enemies, 90 frames, standard) ===")
	print("eng_p95: med=%.2f p95=%.2f max=%.2f ms" % [_pct(t2_eng, 0.50), _pct(t2_eng, 0.95), _pct(t2_eng, 1.00)])
	print("s3d_p95: med=%.2f p95=%.2f max=%.2f ms" % [_pct(t2_s3d, 0.50), _pct(t2_s3d, 0.95), _pct(t2_s3d, 1.00)])
	print("tot_p95: med=%.2f p95=%.2f max=%.2f ms (>2.5ms: %d/100)" % [_pct(t2_tot, 0.50), _pct(t2_tot, 0.95), _pct(t2_tot, 1.00), over_25])
	print("tot_p99: med=%.2f p95=%.2f max=%.2f ms (>3.5ms: %d/100)" % [_pct(t2_p99, 0.50), _pct(t2_p99, 0.95), _pct(t2_p99, 1.00), over_35_p99])
	print("worst_max=%.2f ms (>6.0ms: %d/100) | peak_bul=%d | peak_fx=%d" % [t2_max, over_60_max, t2_max_bul, t2_max_fx])
	for k in range(mini(5, t2_rows.size())):
		var rr: Dictionary = t2_rows[k]
		print("  slow#%02d tot_p95=%.2f p99=%.2f max=%.2f (eng=%.2f s3d=%.2f bul=%d fx=%d) cards=%s" % [
			int(rr["idx"]), rr["tot_p95"], rr["tot_p99"], rr["tot_max"], rr["eng_p95"], rr["s3d_p95"],
			rr["max_bullets"], rr["max_fx"], ",".join(rr["cards"])
		])

	# ---- TIER 3: EXTREME (5 nastiest 10-card cups, 120 enemies) ----
	print("")
	print("=== TIER 3: EXTREME (5 nastiest 10-card cups, 120 enemies, 120 frames, standard) ===")
	print("| Cup | eng_p95 | s3d_p95 | tot_p95 | tot_p99 | max | max_bul | max_fx | churn |")
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
	for cup in TIER3_EXTREME_CUPS:
		var r := await _bench_cup(run, cup["cards"], 120, 120)
		print("| %s | %.2f | %.2f | %.2f | %.2f | %.2f | %d | %d | %d |" % [
			cup["id"], r["eng_p95"], r["s3d_p95"], r["tot_p95"], r["tot_p99"], r["tot_max"],
			r["max_bullets"], r["max_fx"], r["node_churn"]
		])


func _run_render_tiers(run: Node) -> void:
	print("=== OPENGL3 RENDERING METRICS (standard) ===")
	# Tier 1 Smoke
	var s1 := await _bench_render_cup(run, ["car_linear", "geo_fan", "elem_fire", "hook_hit", "dmg_shockwave"], 24, 45)
	print("Tier 1 Smoke (24 enemies): peak draw_calls=%d, objects=%d, primitives=%d, tot_p95=%.2f ms" % [
		s1["dc"], s1["obj"], s1["prim"], s1["tot_p95"]
	])
	# Tier 2 High-Load representative heavy cup
	var s2 := await _bench_render_cup(run, TIER3_EXTREME_CUPS[0]["cards"], 80, 45)
	print("Tier 2 High-Load (80 enemies): peak draw_calls=%d, objects=%d, primitives=%d, tot_p95=%.2f ms" % [
		s2["dc"], s2["obj"], s2["prim"], s2["tot_p95"]
	])
	# Tier 3 Extreme (120 enemies)
	var s3 := await _bench_render_cup(run, TIER3_EXTREME_CUPS[3]["cards"], 120, 45)
	print("Tier 3 Extreme E4 (120 enemies): peak draw_calls=%d, objects=%d, primitives=%d, tot_p95=%.2f ms" % [
		s3["dc"], s3["obj"], s3["prim"], s3["tot_p95"]
	])

	# Layer-by-layer OpenGL3 Draw Call Breakdown (frozen simulation frame, 120 enemies, active E4 burst)
	print("")
	print("=== OPENGL3 DRAW-CALL BREAKDOWN (frozen frame, 120 enemies, active E4 burst) ===")
	if run.if_engine != null: run.if_engine.set_physics_process(false)
	if run.if_spawner != null: run.if_spawner.set_physics_process(false)
	run.set_physics_process(false)
	var lf: Node = run._bullets.get_node_or_null("LiquidField") if run._bullets != null else null
	var p3d: Node = run.perspective_stage
	var ui: Node = run.if_ui

	var snap_all := await _snap_render_info()
	print("1. Full scene (all layers on):        dc=%d  obj=%d  prim=%d" % [snap_all["dc"], snap_all["obj"], snap_all["prim"]])

	if ui != null:
		ui.visible = false
	var snap_no_ui := await _snap_render_info()
	print("2. Minus IF_UI (HUD off):             dc=%d  obj=%d  prim=%d  (UI delta: dc=%+d obj=%+d)" % [
		snap_no_ui["dc"], snap_no_ui["obj"], snap_no_ui["prim"],
		snap_no_ui["dc"] - snap_all["dc"], snap_no_ui["obj"] - snap_all["obj"]
	])

	if lf != null:
		lf.visible = false
	var snap_no_lf := await _snap_render_info()
	print("3. Minus BulletLiquidField:           dc=%d  obj=%d  prim=%d  (LiquidField delta: dc=%+d obj=%+d)" % [
		snap_no_lf["dc"], snap_no_lf["obj"], snap_no_lf["prim"],
		snap_no_lf["dc"] - snap_no_ui["dc"], snap_no_lf["obj"] - snap_no_ui["obj"]
	])

	if p3d != null and p3d.get("_viewport") != null:
		(p3d.get("_viewport") as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	var snap_no_3d := await _snap_render_info()
	print("4. Minus PerspectiveStage3D SubVP:    dc=%d  obj=%d  prim=%d  (Stage3D delta: dc=%+d obj=%+d)" % [
		snap_no_3d["dc"], snap_no_3d["obj"], snap_no_3d["prim"],
		snap_no_3d["dc"] - snap_no_lf["dc"], snap_no_3d["obj"] - snap_no_lf["obj"]
	])

	if run._entities != null:
		run._entities.visible = false
	var snap_no_2d_ent := await _snap_render_info()
	print("5. Minus 2D _entities (Enemy 2D):     dc=%d  obj=%d  prim=%d  (2D Enemy delta: dc=%+d obj=%+d)" % [
		snap_no_2d_ent["dc"], snap_no_2d_ent["obj"], snap_no_2d_ent["prim"],
		snap_no_2d_ent["dc"] - snap_no_3d["dc"], snap_no_2d_ent["obj"] - snap_no_3d["obj"]
	])

	if run._bullets != null:
		run._bullets.visible = false
	var snap_no_bul := await _snap_render_info()
	print("6. Minus 2D _bullets container:       dc=%d  obj=%d  prim=%d  (2D Bullets delta: dc=%+d obj=%+d)" % [
		snap_no_bul["dc"], snap_no_bul["obj"], snap_no_bul["prim"],
		snap_no_bul["dc"] - snap_no_2d_ent["dc"], snap_no_bul["obj"] - snap_no_2d_ent["obj"]
	])

	if run.if_engine != null:
		run.if_engine.visible = false
	var snap_no_fx := await _snap_render_info()
	print("7. Minus IFCombatEngine 2D FX:        dc=%d  obj=%d  prim=%d  (IFCombatEngine FX delta: dc=%+d obj=%+d)" % [
		snap_no_fx["dc"], snap_no_fx["obj"], snap_no_fx["prim"],
		snap_no_fx["dc"] - snap_no_bul["dc"], snap_no_fx["obj"] - snap_no_bul["obj"]
	])

	# Restore
	if ui != null: ui.visible = true
	if lf != null: lf.visible = true
	if p3d != null and p3d.get("_viewport") != null:
		(p3d.get("_viewport") as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if run._entities != null: run._entities.visible = true
	if run._bullets != null: run._bullets.visible = true
	if run.if_engine != null:
		run.if_engine.visible = true
		run.if_engine.set_physics_process(true)
	if run.if_spawner != null: run.if_spawner.set_physics_process(true)
	run.set_physics_process(true)


func _snap_render_info() -> Dictionary:
	await process_frame
	await process_frame
	return {
		"dc": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
		"obj": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)),
		"prim": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
	}


func _bench_render_cup(run: Node, cards: Array, enemy_count: int, frames: int) -> Dictionary:
	_reset_crowd(run, enemy_count)
	await process_frame
	_set_deck(run, cards)
	var max_dc := 0
	var max_obj := 0
	var max_prim := 0
	var tot_ms: Array[float] = []
	for f in range(frames):
		if f % 10 == 0:
			run.if_engine._cast_timer = 0.0
		var t0 := Time.get_ticks_usec()
		run.if_engine._physics_process(DT)
		if run.perspective_stage != null:
			run.perspective_stage._process(DT)
		var t1 := Time.get_ticks_usec()
		tot_ms.append(float(t1 - t0) / 1000.0)
		await process_frame
		max_dc = maxi(max_dc, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		max_obj = maxi(max_obj, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)))
		max_prim = maxi(max_prim, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
	return {"dc": max_dc, "obj": max_obj, "prim": max_prim, "tot_p95": _pct(tot_ms, 0.95)}


func _reset_crowd(run: Node, target_enemies: int) -> void:
	run.if_engine.clear_all()
	if run._player != null:
		run._player.max_hp = 999999.0
		run._player.hp = 999999.0
	if run._entities != null:
		for c in run._entities.get_children():
			if c is Enemy:
				c.queue_free()
	for i in range(target_enemies):
		var e := Enemy.new()
		var ang := TAU * float(i) / float(maxi(1, target_enemies))
		var dist := 110.0 + float(i % 6) * 42.0
		e.global_position = run._player.global_position + Vector2.from_angle(ang) * dist
		e.hp = 12000.0
		e.max_hp = 12000.0
		e.radius = 16.0
		run._entities.add_child(e)


func _set_deck(run: Node, cards: Array) -> void:
	var rt: InfiniteFirepowerShakerRuntime = run.if_runtime
	rt.backpack_entries.clear()
	rt.deck.clear()
	rt.discard.clear()
	for cid in cards:
		if run.if_catalog.has_item(str(cid)):
			rt.add_card_to_backpack(str(cid))
	rt.draw_new_cup()
	rt.presentation_phase = "ready"


func _bench_cup(run: Node, cards: Array, enemy_count: int, frames: int) -> Dictionary:
	_reset_crowd(run, enemy_count)
	await process_frame
	_set_deck(run, cards)
	var eng_ms: Array[float] = []
	var s3d_ms: Array[float] = []
	var tot_ms: Array[float] = []
	var max_b := 0
	var max_fx := 0
	var node_churn := 0
	var on_node_added := func(_n: Node): node_churn += 1
	self.node_added.connect(on_node_added)

	for f in range(frames):
		if f % 12 == 0:
			run.if_engine._cast_timer = 0.0
		var t0 := Time.get_ticks_usec()
		run.if_engine._physics_process(DT)
		var t1 := Time.get_ticks_usec()
		if run.perspective_stage != null:
			run.perspective_stage._process(DT)
		var t2 := Time.get_ticks_usec()
		var em := float(t1 - t0) / 1000.0
		var sm := float(t2 - t1) / 1000.0
		eng_ms.append(em)
		s3d_ms.append(sm)
		tot_ms.append(em + sm)
		max_b = maxi(max_b, run.if_engine.active_projectile_count())
		max_fx = maxi(max_fx, run.if_engine._fx_list.size())
		if f % 30 == 29:
			await process_frame

	self.node_added.disconnect(on_node_added)
	return {
		"eng_p95": _pct(eng_ms, 0.95),
		"s3d_p95": _pct(s3d_ms, 0.95),
		"tot_p95": _pct(tot_ms, 0.95),
		"tot_p99": _pct(tot_ms, 0.99),
		"tot_max": _pct(tot_ms, 1.00),
		"max_bullets": max_b,
		"max_fx": max_fx,
		"node_churn": node_churn,
	}


func _count_nodes(node: Node) -> int:
	var n := 1
	for c in node.get_children():
		n += _count_nodes(c)
	return n


func _pct(vals: Array[float], q: float) -> float:
	if vals.is_empty():
		return 0.0
	var s := vals.duplicate()
	s.sort()
	var idx := clampi(int(ceil(float(s.size()) * q)) - 1, 0, s.size() - 1)
	return s[idx]
