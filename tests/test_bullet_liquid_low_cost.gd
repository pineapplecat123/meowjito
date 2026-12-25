extends GutTest
## Low-overhead liquid bullets: analytic teardrop skin, no SlimeBlobSim, FX cache,
## batched pre-baked sprite rendering on the 2D field and the 3D perspective overlay.

const DT := 0.016


func _world(low: bool) -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var field := BulletLiquidField.new()
	root.add_child(field)
	field.low_cost_mode = low
	return {"root": root, "field": field}


func _spawn(root: Node, pos: Vector2, vel: Vector2, cards: Array = []) -> Bullet:
	var b := Bullet.new()
	b.setup(pos, vel.normalized(), vel.length(), 1.0, 30.0, 14.0, Color(0.5, 0.8, 1.0), "liquid", "tin")
	root.add_child(b)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", pos)
	b.set_meta("liquid_speed_override", vel.length())
	b.velocity = vel
	if not cards.is_empty():
		b.set_meta("liquid_fx_cards", cards)
	return b


func _stage_world(low: bool) -> Dictionary:
	var root := Node2D.new()
	add_child_autofree(root)
	var stage := PerspectiveStage3D.new()
	add_child_autofree(stage)
	var cam := Camera2D.new()
	root.add_child(cam)
	stage.setup(null, null, null, null, null, root, root, null, null, null, cam, true)
	stage.set_cloud_effect_enabled(false)
	var field := BulletLiquidField.new()
	root.add_child(field)
	field.low_cost_mode = low
	field.set_perspective_stage(stage)
	return {"root": root, "field": field, "stage": stage}


func test_gameplay_defaults_to_low_cost_and_is_toggleable() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var run: CombatRun = null
	for c in main.get_children():
		if c is CombatRun:
			run = c
	assert_not_null(run)
	var field := run._bullets.get_node("LiquidField") as BulletLiquidField
	assert_true(field.is_low_cost_mode(), "gameplay LiquidField runs the low-cost liquid bullets")
	field.set_low_cost_mode(false)
	assert_false(field.low_cost_mode, "full soft-body mode can be restored explicitly")
	field.set_low_cost_mode(true)
	assert_true(field.low_cost_mode)


func test_low_cost_allocates_zero_slime_blobs() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	var bs: Array = []
	for i in 40:
		bs.append(_spawn(w["root"], Vector2(100 + i * 30, 200), Vector2.RIGHT * 520.0))
	for _f in 20:
		field._sync_field(DT)
	assert_eq(field.soft_blob_count(), 0, "no SlimeBlobSim soft bodies in low-cost mode")
	var host := field.get_node_or_null("SoftBlobs")
	assert_not_null(host)
	assert_eq(host.get_child_count(), 0, "SoftBlobs host stays empty")
	for b in bs:
		var st: Dictionary = field._vis[b.get_instance_id()]
		assert_true(bool(st.get("analytic", false)), "analytic state per bullet")
		assert_eq(st["skin"].size(), BulletLiquidField.SKIN)
	# Switching back to full mode rebuilds soft bodies.
	field.low_cost_mode = false
	field._sync_field(DT)
	assert_eq(field.soft_blob_count(), 32, "full mode still seeds soft blobs (budget 32)")


func test_analytic_teardrop_is_streamlined_and_speed_elongated() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	var slow := _spawn(w["root"], Vector2(200, 200), Vector2.RIGHT * 160.0)
	var fast := _spawn(w["root"], Vector2(200, 400), Vector2.RIGHT * 900.0)
	for _f in 30:
		field._sync_field(DT)
	var ss: PackedFloat32Array = field._vis[slow.get_instance_id()]["skin"]
	var fs: PackedFloat32Array = field._vis[fast.get_instance_id()]["skin"]
	# skin[i] at angle i/16*TAU: index 0 = +X (nose), index 8 = -X (tail).
	assert_gt(fs[8], fs[0], "tail longer than nose (streamlined teardrop, nose along +velocity)")
	assert_gt(fs[8], ss[8] + 0.15, "faster bullets stretch a longer tail")
	var up := _spawn(w["root"], Vector2(500, 300), Vector2.UP * 700.0)
	for _f in 30:
		field._sync_field(DT)
	var us: PackedFloat32Array = field._vis[up.get_instance_id()]["skin"]
	# UP = angle -PI/2 -> index 12 is nose, index 4 is tail.
	assert_gt(us[4], us[12], "teardrop tail trails opposite the velocity for upward flight")


func test_fx_profile_cache_hits_and_invalidates_on_meta_change() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	var b := _spawn(w["root"], Vector2(300, 300), Vector2.RIGHT * 500.0, ["car_linear", "elem_fire"])
	field._sync_field(DT)
	var miss0 := field.fx_cache_misses
	var hit0 := field.fx_cache_hits
	for _f in 10:
		field._sync_field(DT)
		field._update_perspective_overlay()
	assert_eq(field.fx_cache_misses, miss0, "unchanged cards do not re-resolve")
	assert_gte(field.fx_cache_hits - hit0, 10, "cache hits on subsequent frames")
	var fire: Color = field._fx_cached(b)["tint"]
	b.set_meta("liquid_fx_cards", ["car_linear", "elem_ice"])
	field._sync_field(DT)
	assert_eq(field.fx_cache_misses, miss0 + 1, "card meta change invalidates the cache")
	var ice: Color = field._fx_cached(b)["tint"]
	assert_ne(fire, ice, "resolved FX follows the new cards")
	var bid := b.get_instance_id()
	b.free()
	field._sync_field(DT)
	assert_false(field._fx_cache.has(bid), "cache pruned for gone bullets")


func test_low_cost_overlay_uses_sprite_batch_not_fullscreen_shader() -> void:
	var w := _stage_world(true)
	var field: BulletLiquidField = w["field"]
	assert_true(field.perspective_overlay_active())
	var combos := [["car_linear", "elem_fire"], ["car_linear", "elem_ice"], ["car_linear", "elem_volt"], ["car_linear", "elem_poison"]]
	var bs: Array = []
	for i in 64:
		var ang := TAU * float(i) / 64.0
		bs.append(_spawn(w["root"], Vector2(640, 360) + Vector2.from_angle(ang) * (80.0 + float(i % 8) * 20.0), Vector2.from_angle(ang) * 600.0, combos[i % 4]))
	for _f in 4:
		field._sync_field(DT)
		field._update_perspective_overlay()
	assert_eq(field.overlay_bullets.size(), 64, "all 64 bullets listed in overlay data")
	var mm: MultiMeshInstance2D = field._lc.mm_ov
	assert_not_null(mm, "overlay sprite batch exists")
	assert_true(mm.visible)
	assert_gte(mm.multimesh.visible_instance_count, 64, "every bullet drawn as a sprite instance")
	assert_eq(int(mm.material.get_shader_parameter("bullet_count")) if mm.material is ShaderMaterial and mm.material.get_shader_parameter("bullet_count") != null else 0, 0)
	assert_eq(mm.material.shader.resource_path, "res://shaders/bullet_liquid_sprite.gdshader")
	assert_false(field._ov_rect.visible, "fullscreen metaball rect hidden in low-cost mode")
	assert_eq(field.soft_blob_count(), 0)
	# Velocity-aligned teardrop orientation + cocktail tint per instance.
	var tints := {}
	for ob in field.overlay_bullets:
		var b: Bullet = instance_from_id(int(ob["id"]))
		var wp: Vector2 = ob["world"]
		var j: Transform2D = field.overlay_jacobian(wp)
		var expect: Vector2 = field._screen_dir(j, b.velocity.normalized())
		var nose: Vector2 = ob["nose"]
		assert_gt(nose.dot(expect), 0.98, "overlay nose follows projected velocity")
		tints[(ob["fx"]["tint"] as Color).to_rgba32()] = true
	assert_gte(tints.size(), 3, "different card combos keep distinct cocktail tints")
	var cols := {}
	var drawn_items: Array = field._lc.last_items_ov
	assert_gte(drawn_items.size(), 64, "sprite batch holds every bullet")
	for i in drawn_items.size():
		var c: Color = drawn_items[i]["tint"]
		cols[Color(c.r, c.g, c.b).to_rgba32()] = true
		var it: Dictionary = drawn_items[i]
		var nose_dir := Vector2.from_angle(float(it["angle"]))
		var matched := false
		for ob in field.overlay_bullets:
			var s: Vector2 = ob["screen"]
			if s.distance_to(it["pos"]) < 0.5:
				matched = true
				assert_gt(nose_dir.dot(ob["nose"]), 0.98, "sprite instance rotated to teardrop nose")
		assert_true(matched, "sprite instance sits on a projected bullet")
	assert_gte(cols.size(), 3, "sprite instances carry distinct cocktail colours")


func test_low_cost_2d_path_draws_sprites_and_hides_metaball_rect() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	for i in 12:
		_spawn(w["root"], Vector2(100 + i * 40, 300), Vector2.RIGHT.rotated(float(i) * 0.5) * 500.0)
	field._sync_field(DT)
	var mm: MultiMeshInstance2D = field._lc.mm_2d
	assert_not_null(mm)
	assert_eq(mm.multimesh.visible_instance_count, 12)
	assert_false(field._rect.visible, "2D metaball rect hidden")
	for c in field.get_children():
		if c is BackBufferCopy:
			assert_eq((c as BackBufferCopy).copy_mode, BackBufferCopy.COPY_MODE_DISABLED, "no viewport copy in low-cost mode")


func test_low_cost_splashes_and_burst_beads_spawn_and_clean_up() -> void:
	var w := _stage_world(true)
	var field: BulletLiquidField = w["field"]
	var b := _spawn(w["root"], Vector2(600, 360), Vector2.RIGHT * 600.0, ["car_linear", "elem_fire"])
	field._sync_field(DT)
	field.spawn_enemy_splash(Vector2(620, 360), Vector2.RIGHT, 900.0, 16.0, Color(0.9, 0.4, 0.2), Vector2(640, 360), 18.0)
	field._sync_field(DT)
	field._update_perspective_overlay()
	assert_gt(field.splash_drop_count(), 0, "splash droplets spawned")
	assert_gt(field.overlay_splash_count, 0, "splash droplets projected to overlay")
	assert_gt(field._lc.mm_ov.multimesh.visible_instance_count, 1, "splashes drawn in the sprite batch")
	b.queue_free()
	await get_tree().process_frame
	field._sync_field(DT)
	assert_gt(field.burst_drop_count(), 0, "burst beads spawn when a bullet vanishes")
	for _f in 120:
		field._sync_field(DT)
		field._update_perspective_overlay()
	assert_eq(field.splash_drop_count(), 0, "splashes clean up")
	assert_eq(field.burst_drop_count(), 0, "burst beads clean up")
	assert_eq(field._lc.mm_ov.multimesh.visible_instance_count, 0, "sprite batch empties")
	assert_false(field._lc.mm_ov.visible)


func test_low_cost_wall_impact_still_splashes() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	field.add_plane(Vector2.LEFT, Vector2(500, 0))
	var b := _spawn(w["root"], Vector2(500 - 14.0 * 1.25, 300), Vector2.RIGHT * 600.0)
	for _f in 3:
		field._sync_field(DT)
	assert_gt(field.splash_wall_events, 0, "wall impact splash fires without a soft ring")
	assert_true(b.is_in_flight())
