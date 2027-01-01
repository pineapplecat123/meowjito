extends SceneTree

## 100-Combo Random + Adversarial 10-Card Stress Fuzzer + 95-Card Coverage Scan
## Usage:
##   godot --headless --path . -s res://tools/fuzz_10card_perf.gd
##   xvfb-run -a godot --rendering-driver opengl3 --path . -s res://tools/fuzz_10card_perf.gd -- --render-check

const DT := 1.0 / 60.0
const FUZZ_COMBOS := 100
const FUZZ_FRAMES := 120
const ADV_FRAMES := 180
const ENEMY_COUNT := 80

const ADVERSARIAL_CUPS := [
	{
		"id": "#02",
		"cards": ["meta_if_hit_or_kill", "kin_homing", "host_all_projs", "host_bounce_target", "host_nearby_enemies", "dmg_spawner", "dmg_tether_cut", "geo_spiral", "elem_oil", "elem_heavy"],
	},
	{
		"id": "#01",
		"cards": ["car_static", "geo_cross8", "geo_spiral", "dmg_reflect_shield", "dmg_delayed_detonate", "kin_orbit", "force_repel", "elem_fire", "hook_pulse", "meta_loop_2x"],
	},
	{
		"id": "#00",
		"cards": ["dmg_spawner", "geo_ring", "force_vortex", "fin_super_nuke", "meta_copy_prev", "dmg_drill", "dmg_trail_paint", "car_linear", "elem_volt", "hook_hit"],
	},
	{
		"id": "#14",
		"cards": ["geo_cross8", "elem_catalyze", "fin_super_nuke", "fin_omega_beam", "ptr_omega", "geo_ring", "car_linear", "meta_loop_2x", "ptr_divide_3", "fin_meteor_storm"],
	},
]


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	var args := OS.get_cmdline_user_args()
	var render_check := "--render-check" in args
	var scan_95 := "--scan-95" in args

	GameSettings.set_quality("standard")
	var run_script := load("res://scripts/combat/combat_run.gd") as Script
	var run: Node = run_script.new()
	root.add_child(run)
	await process_frame
	await process_frame

	if run.if_engine == null:
		push_error("fuzz_10card_perf: CombatRun has no if_engine")
		quit(1)
		return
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

	if render_check:
		await _run_render_check(run)
		run.queue_free()
		await process_frame
		quit(0)
		return

	if scan_95:
		await _run_95_card_scan(run)
		run.queue_free()
		await process_frame
		quit(0)
		return

	# 1. Adversarial 4 worst cups
	print("=== ADVERSARIAL 10-CARD CUPS (80 enemies, %d frames, standard) ===" % ADV_FRAMES)
	print("| Cup | eng_p95 | s3d_p95 | tot_p95 | worst | max_bul | max_fx | nodes | Mesh3D | Sprite3D | Label |")
	print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
	for cup in ADVERSARIAL_CUPS:
		var r := await _bench_cup(run, cup["cards"], ENEMY_COUNT, ADV_FRAMES)
		print("| %s | %.2f | %.2f | %.2f | %.2f | %d | %d | %d | %d | %d | %d |" % [
			cup["id"], r["eng_p95"], r["s3d_p95"], r["tot_p95"], r["tot_max"],
			r["max_bullets"], r["max_fx"], r["nodes"]["total"], r["nodes"]["MeshInstance3D"],
			r["nodes"]["Sprite3D"], r["nodes"]["Label"]
		])

	# 2. 100 Random 10-card full cups
	var all_ids: Array[String] = []
	for item in run.if_catalog.items.values():
		all_ids.append(str(item.get("id", "")))
	all_ids.sort()

	var rng := RandomNumberGenerator.new()
	rng.seed = 20270102

	var results: Array[Dictionary] = []
	var eng_p95_list: Array[float] = []
	var s3d_p95_list: Array[float] = []
	var tot_p95_list: Array[float] = []
	var max_worst := 0.0
	var max_bul_all := 0
	var max_fx_all := 0
	var over_eng_18 := 0
	var over_s3d_07 := 0
	var over_tot_40 := 0
	var over_worst_80 := 0
	var total_added_nodes := 0

	for i in range(FUZZ_COMBOS):
		var cards: Array[String] = []
		var pool := all_ids.duplicate()
		for _s in range(10):
			if pool.is_empty():
				break
			var idx := rng.randi_range(0, pool.size() - 1)
			cards.append(pool[idx])
			pool.remove_at(idx)
		var r := await _bench_cup(run, cards, ENEMY_COUNT, FUZZ_FRAMES)
		r["idx"] = i
		r["cards"] = cards
		results.append(r)
		eng_p95_list.append(r["eng_p95"])
		s3d_p95_list.append(r["s3d_p95"])
		tot_p95_list.append(r["tot_p95"])
		max_worst = maxf(max_worst, r["tot_max"])
		max_bul_all = maxi(max_bul_all, r["max_bullets"])
		max_fx_all = maxi(max_fx_all, r["max_fx"])
		total_added_nodes += int(r["node_churn"])
		if r["eng_p95"] >= 1.8:
			over_eng_18 += 1
		if r["s3d_p95"] >= 0.7:
			over_s3d_07 += 1
		if r["tot_p95"] >= 4.0:
			over_tot_40 += 1
		if r["tot_max"] >= 8.0:
			over_worst_80 += 1

	results.sort_custom(func(a, b): return float(a["tot_p95"]) > float(b["tot_p95"]))
	print("")
	print("=== 100 RANDOM 10-CARD FULL CUPS SUMMARY (80 enemies, %d frames each) ===" % FUZZ_FRAMES)
	print("- eng_p95: median=%.2f ms, p95=%.2f ms, max=%.2f ms | >=1.8ms: %d/100" % [
		_pct(eng_p95_list, 0.50), _pct(eng_p95_list, 0.95), _pct(eng_p95_list, 1.00), over_eng_18
	])
	print("- s3d_p95: median=%.2f ms, p95=%.2f ms, max=%.2f ms | >=0.7ms: %d/100" % [
		_pct(s3d_p95_list, 0.50), _pct(s3d_p95_list, 0.95), _pct(s3d_p95_list, 1.00), over_s3d_07
	])
	print("- tot_p95: median=%.2f ms, p95=%.2f ms, max=%.2f ms | >=4.0ms: %d/100" % [
		_pct(tot_p95_list, 0.50), _pct(tot_p95_list, 0.95), _pct(tot_p95_list, 1.00), over_tot_40
	])
	print("- worst frame across all 100 combos: %.2f ms | >=8.0ms: %d/100" % [max_worst, over_worst_80])
	print("- peak bullets=%d, peak _fx_list=%d, avg node churn/combo=%d (%.0f/sec)" % [
		max_bul_all, max_fx_all, total_added_nodes / maxi(1, FUZZ_COMBOS),
		float(total_added_nodes) / float(FUZZ_COMBOS * FUZZ_FRAMES) * 60.0
	])
	print("")
	print("=== TOP 8 SLOWEST RANDOM 10-CARD CUPS ===")
	for k in range(mini(8, results.size())):
		var r: Dictionary = results[k]
		print("#%02d tot_p95=%.2f (eng=%.2f s3d=%.2f worst=%.2f bul=%d fx=%d churn=%d) cards=%s" % [
			int(r["idx"]), r["tot_p95"], r["eng_p95"], r["s3d_p95"], r["tot_max"],
			r["max_bullets"], r["max_fx"], r["node_churn"], ",".join(r["cards"])
		])

	run.queue_free()
	await process_frame
	quit(0)


func _run_render_check(run: Node) -> void:
	print("=== REAL OPENGL3 RENDERINGSERVER STATS (80 enemies, standard) ===")
	for cup in ADVERSARIAL_CUPS:
		_reset_crowd(run, ENEMY_COUNT)
		await process_frame
		_set_deck(run, cup["cards"])
		var max_dc := 0
		var max_prim := 0
		var max_obj := 0
		for f in range(60):
			if f % 10 == 0:
				run.if_engine._cast_timer = 0.0
			run.if_engine._physics_process(DT)
			if run.perspective_stage != null:
				run.perspective_stage._process(DT)
			await process_frame
			var dc := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			var pr := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
			var ob := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
			max_dc = maxi(max_dc, dc)
			max_prim = maxi(max_prim, pr)
			max_obj = maxi(max_obj, ob)
		var nodes := _count_node_types(run)
		print("Cup %s: peak draw_calls=%d, primitives=%d, objects=%d | nodes=%d (Mesh3D=%d Sprite3D=%d Label=%d)" % [
			cup["id"], max_dc, max_prim, max_obj, nodes["total"], nodes["MeshInstance3D"], nodes["Sprite3D"], nodes["Label"]
		])


func _run_95_card_scan(run: Node) -> void:
	print("=== 95-CARD SINGLE-CARD COVERAGE SCAN ===")
	var all_items: Array = run.if_catalog.items.values()
	# Baseline: car_linear only
	var base := await _bench_cup(run, ["car_linear"], 16, 90)
	var no_delta: Array[String] = []
	var high_cpu: Array[String] = []
	for item in all_items:
		var cid := str(item.get("id", ""))
		var cards := [cid] if cid.begins_with("car_") else ["car_linear", cid]
		var r := await _bench_cup(run, cards, 16, 60)
		var dmg_delta: float = absf(float(r["total_dmg"]) - float(base["total_dmg"]))
		var bul_delta: int = absi(int(r["max_bullets"]) - int(base["max_bullets"]))
		var fx_delta: int = absi(int(r["max_fx"]) - int(base["max_fx"]))
		if cid != "car_linear" and dmg_delta < 0.01 and bul_delta == 0 and fx_delta == 0 and int(r["shots_fired"]) <= int(base["shots_fired"]):
			no_delta.append("%s (%s)" % [cid, str(item.get("category", ""))])
		if float(r["eng_p95"]) >= 1.2:
			high_cpu.append("%s (eng_p95=%.2fms, bul=%d, fx=%d)" % [cid, r["eng_p95"], r["max_bullets"], r["max_fx"]])
	print("Scanned %d cards. Baseline car_linear: eng_p95=%.2fms, max_bul=%d, dmg=%.1f" % [
		all_items.size(), base["eng_p95"], base["max_bullets"], base["total_dmg"]
	])
	print("Cards with zero measurable single-card runtime delta (%d): %s" % [no_delta.size(), ", ".join(no_delta)])
	print("Cards with elevated single-card eng_p95 >= 1.2ms (%d): %s" % [high_cpu.size(), ", ".join(high_cpu)])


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
		var dist := 130.0 + float(i % 6) * 44.0
		e.global_position = run._player.global_position + Vector2.from_angle(ang) * dist
		e.hp = 8000.0
		e.max_hp = 8000.0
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
	var shots := 0
	var node_churn := 0

	var on_node_added := func(_n: Node): node_churn += 1
	self.node_added.connect(on_node_added)

	var start_hp := 0.0
	for c in run._entities.get_children():
		if c is Enemy:
			start_hp += (c as Enemy).hp

	for f in range(frames):
		if f % 12 == 0:
			run.if_engine._cast_timer = 0.0
			shots += 1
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

	var end_hp := 0.0
	for c in run._entities.get_children():
		if c is Enemy:
			end_hp += maxf(0.0, (c as Enemy).hp)

	return {
		"eng_p95": _pct(eng_ms, 0.95),
		"s3d_p95": _pct(s3d_ms, 0.95),
		"tot_p95": _pct(tot_ms, 0.95),
		"tot_max": _pct(tot_ms, 1.00),
		"max_bullets": max_b,
		"max_fx": max_fx,
		"node_churn": node_churn,
		"total_dmg": maxf(0.0, start_hp - end_hp),
		"shots_fired": shots,
		"nodes": _count_node_types(run),
	}


func _pct(vals: Array[float], q: float) -> float:
	if vals.is_empty():
		return 0.0
	var s := vals.duplicate()
	s.sort()
	var idx := clampi(int(floor(float(s.size() - 1) * q)), 0, s.size() - 1)
	return float(s[idx])


func _count_node_types(node: Node) -> Dictionary:
	var counts := {
		"total": 0,
		"MeshInstance3D": 0,
		"MultiMeshInstance3D": 0,
		"Sprite3D": 0,
		"Label": 0,
	}
	_walk_counts(node, counts)
	return counts


func _walk_counts(n: Node, counts: Dictionary) -> void:
	counts["total"] = int(counts["total"]) + 1
	if n is MeshInstance3D:
		counts["MeshInstance3D"] = int(counts["MeshInstance3D"]) + 1
	elif n is MultiMeshInstance3D:
		counts["MultiMeshInstance3D"] = int(counts["MultiMeshInstance3D"]) + 1
	elif n is Sprite3D:
		counts["Sprite3D"] = int(counts["Sprite3D"]) + 1
	elif n is Label:
		counts["Label"] = int(counts["Label"]) + 1
	for c in n.get_children():
		_walk_counts(c, counts)
