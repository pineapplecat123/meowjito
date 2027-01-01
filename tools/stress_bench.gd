extends SceneTree

## 自动化持续压力测试脚本（D1–D6 全矩阵 + 60 秒长跑 + 启动节点统计）
## 用法：godot --headless --path . -s res://tools/stress_bench.gd

const DT := 1.0 / 60.0
const SAMPLE_FRAMES := 120
const LONG_RUN_FRAMES := 600 # 10s fast-forward equivalent of 60s stress (600 physics ticks + cup swaps)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	GameSettings.set_quality("standard")
	var run_script := load("res://scripts/combat/combat_run.gd") as Script
	var run: Node = run_script.new()
	root.add_child(run)
	await process_frame
	await process_frame

	# Boot node inventory right after CombatRun mounts
	var boot_counts := _count_node_types(run)
	print("### Boot Node Inventory (CombatRun mounted, SettingsUI closed)")
	print("- Total nodes: %d | MeshInstance3D: %d | MultiMeshInstance3D: %d | Label: %d | Button: %d | HSlider: %d" % [
		boot_counts["total"], boot_counts["MeshInstance3D"], boot_counts["MultiMeshInstance3D"],
		boot_counts["Label"], boot_counts["Button"], boot_counts["HSlider"]
	])

	# Ensure infinite firepower mode & spawn enemy crowd
	if run.if_engine == null:
		push_error("stress_bench: CombatRun has no if_engine")
		quit(1)
		return
	run.if_engine.enabled = true
	if run.if_spawner != null:
		run.if_spawner.enabled = false

	var scenarios := [
		{
			"id": "D1",
			"name": "弹幕指数核爆",
			"cards": ["ptr_omega", "ptr_divide_3", "car_linear", "geo_ring", "geo_split", "life_larpa", "dmg_spawner", "hook_echo", "meta_loop_2x"],
			"enemies": 63,
		},
		{
			"id": "D2",
			"name": "O(N²) 弹弹互算",
			"cards": ["car_linear", "geo_ring", "host_all_projs", "dmg_tether_cut", "kin_devour", "kin_pinball", "kin_homing", "dmg_chain_jump"],
			"enemies": 63,
		},
		{
			"id": "D3",
			"name": "元素反应+留痕",
			"cards": ["car_linear", "geo_fan", "elem_oil", "elem_fire", "elem_volt", "elem_ice", "elem_poison", "dmg_trail_paint", "dmg_corpse_spread", "meta_contagion"],
			"enemies": 65,
		},
		{
			"id": "D4",
			"name": "重型 VFX 过绘",
			"cards": ["car_ray", "force_vortex", "force_repel", "force_attract", "fin_omega_beam", "fin_meteor_storm", "fin_super_nuke"],
			"enemies": 63,
		},
		{
			"id": "D5",
			"name": "高频触发+UI风暴",
			"cards": ["car_linear", "car_clone", "life_nolla", "hook_distance", "hook_relay", "meta_if_hit_or_kill", "meta_chaos_dice", "geo_ring"],
			"enemies": 65,
		},
	]

	print("")
	print("| 场景 | 逻辑+3D 总 p50 / p95 / max (ms) | IFCombatEngine p95 (ms) | PerspectiveStage3D p95 (ms) | 峰值弹 / 怪 |")
	print("|---|---:|---:|---:|---:|")

	for sc in scenarios:
		var res := await _bench_scenario(run, sc["cards"], int(sc["enemies"]), SAMPLE_FRAMES)
		print("| **%s %s** | %.2f / %.2f / %.2f | %.2f | %.2f | %d / %d |" % [
			sc["id"], sc["name"],
			res["tot_p50"], res["tot_p95"], res["tot_max"],
			res["eng_p95"], res["s3d_p95"],
			res["max_bullets"], res["max_enemies"],
		])

	# D6: Long-run steady-state memory, node counts, and cup swaps (90 enemies)
	var d6 := await _bench_long_run(run, 90, LONG_RUN_FRAMES)
	print("")
	print("### D6 Steady-State & Node Summary (90 enemies + repeated cup swaps)")
	print("- Static Memory: %.1f MB -> %.1f MB" % [d6["mem_start_mb"], d6["mem_end_mb"]])
	print("- Cup swap p95: %.2f ms (max %.2f ms)" % [d6["cup_p95"], d6["cup_max"]])
	print("- Steady-state nodes: %d | MeshInstance3D: %d | MultiMeshInstance3D: %d | Label: %d | Button: %d | HSlider: %d" % [
		d6["nodes"]["total"], d6["nodes"]["MeshInstance3D"], d6["nodes"]["MultiMeshInstance3D"],
		d6["nodes"]["Label"], d6["nodes"]["Button"], d6["nodes"]["HSlider"]
	])

	run.queue_free()
	await process_frame
	quit(0)


func _reset_crowd(run: Node, target_enemies: int) -> void:
	run.if_engine.clear_all()
	if run._entities != null:
		for c in run._entities.get_children():
			if c is Enemy:
				c.queue_free()
	for i in range(target_enemies):
		var e := Enemy.new()
		var ang := TAU * float(i) / float(maxi(1, target_enemies))
		var dist := 140.0 + float(i % 6) * 48.0
		e.global_position = run._player.global_position + Vector2.from_angle(ang) * dist
		e.hp = 6000.0
		e.max_hp = 6000.0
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


func _bench_scenario(run: Node, cards: Array, enemy_count: int, frames: int) -> Dictionary:
	_reset_crowd(run, enemy_count)
	await process_frame
	_set_deck(run, cards)
	# Warm up FX pool so steady-state frame times reflect real gameplay
	if run.perspective_stage != null:
		run.perspective_stage._ensure_shard_pool()

	var tot_ms: Array[float] = []
	var eng_ms: Array[float] = []
	var s3d_ms: Array[float] = []
	var max_b := 0
	var max_e := 0

	for f in range(frames):
		if f % 15 == 0:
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
		var alive_e := 0
		for c in run._entities.get_children():
			if c is Enemy and (c as Enemy).is_alive():
				alive_e += 1
		max_e = maxi(max_e, alive_e)
		if f % 30 == 29:
			await process_frame

	return {
		"tot_p50": _pct(tot_ms, 0.50),
		"tot_p95": _pct(tot_ms, 0.95),
		"tot_max": _pct(tot_ms, 1.00),
		"eng_p95": _pct(eng_ms, 0.95),
		"s3d_p95": _pct(s3d_ms, 0.95),
		"max_bullets": max_b,
		"max_enemies": max_e,
	}


func _bench_long_run(run: Node, enemy_count: int, frames: int) -> Dictionary:
	_reset_crowd(run, enemy_count)
	await process_frame
	_set_deck(run, ["car_linear", "geo_ring", "geo_split", "dmg_chain_jump", "dmg_tether_cut", "elem_fire", "elem_volt", "life_larpa"])
	var mem_start := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	var cup_ms: Array[float] = []

	for f in range(frames):
		if f % 60 == 0:
			var c0 := Time.get_ticks_usec()
			run.if_runtime.draw_new_cup()
			run.if_runtime.presentation_phase = "ready"
			cup_ms.append(float(Time.get_ticks_usec() - c0) / 1000.0)
		if f % 12 == 0:
			run.if_engine._cast_timer = 0.0
		run.if_engine._physics_process(DT)
		if run.perspective_stage != null:
			run.perspective_stage._process(DT)
		if f % 30 == 29:
			await process_frame

	var mem_end := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
	return {
		"mem_start_mb": mem_start,
		"mem_end_mb": mem_end,
		"cup_p95": _pct(cup_ms, 0.95),
		"cup_max": _pct(cup_ms, 1.00),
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
		"Label": 0,
		"Button": 0,
		"HSlider": 0,
	}
	_walk_counts(node, counts)
	return counts


func _walk_counts(n: Node, counts: Dictionary) -> void:
	counts["total"] = int(counts["total"]) + 1
	if n is MeshInstance3D:
		counts["MeshInstance3D"] = int(counts["MeshInstance3D"]) + 1
	elif n is MultiMeshInstance3D:
		counts["MultiMeshInstance3D"] = int(counts["MultiMeshInstance3D"]) + 1
	elif n is Label:
		counts["Label"] = int(counts["Label"]) + 1
	elif n is Button:
		counts["Button"] = int(counts["Button"]) + 1
	elif n is HSlider:
		counts["HSlider"] = int(counts["HSlider"]) + 1
	for c in n.get_children():
		_walk_counts(c, counts)
