extends GutTest
## Low-overhead liquid bullets: analytic elastic water-balloon skin, no SlimeBlobSim, FX cache,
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
	# Isolate from the player's saved 「高级液体效果」 setting.
	var prev_cfg := GameSettings.path_override
	GameSettings.path_override = "user://test_low_cost_default_tmp.cfg"
	if FileAccess.file_exists(GameSettings.path_override):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path_override))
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
	if FileAccess.file_exists(GameSettings.path_override):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path_override))
	GameSettings.path_override = prev_cfg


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


func _breath_peak_axis(t0: float, t1: float) -> float:
	var peak := 1.0
	var t := t0
	while t <= t1:
		var s := BulletLiquidField.lc_breath_scale(t)
		peak = maxf(peak, maxf(maxf(s.x, s.y), 1.0))
		t += 0.002
	return peak


func test_water_bullets_breathe_between_circle_and_long_ellipses() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	var a := _spawn(w["root"], Vector2(200, 200), Vector2.RIGHT * 520.0)
	var b := _spawn(w["root"], Vector2(200, 400), Vector2.UP * 520.0)
	# Spawn is a clean circle.
	var zero := BulletLiquidField.lc_breath_scale(0.0)
	assert_almost_eq(zero.x, 1.0, 0.0001, "t = 0 is a circle (x)")
	assert_almost_eq(zero.y, 1.0, 0.0001, "t = 0 is a circle (y)")
	# Envelope and frequency constants.
	assert_almost_eq(exp(BulletLiquidField.LC_BREATH_AMP_MUZZLE), 1.2712, 0.001, "v4 muzzle peak axis ~1.27x")
	assert_almost_eq(exp(BulletLiquidField.LC_BREATH_AMP_TAIL), 1.0672, 0.001, "v4 tail axis ~1.067x")
	assert_lt(exp(BulletLiquidField.LC_BREATH_AMP_MUZZLE), 1.38, "smaller than the previous 1.38x peak")
	# Live bullets: area conserved, clean circle variant, age-driven and synced from the muzzle.
	var elapsed := 0.0
	var saw_tall := false
	var saw_wide := false
	while elapsed < 1.6:
		field._sync_field(DT)
		elapsed += DT
		var sa: Dictionary = field._vis[a.get_instance_id()]
		var sb: Dictionary = field._vis[b.get_instance_id()]
		var shape: Dictionary = sa["shape"]
		var sx := float(shape["sx"])
		var sy := float(shape["sy"])
		assert_almost_eq(sx * sy, 1.0, 0.0001, "squash and stretch preserve area")
		assert_eq(int(shape["variant"]), 0, "in-flight bullet uses the clean circle variant")
		assert_almost_eq(sx, float(sb["shape"]["sx"]), 0.0001, "breathing follows flight age, not direction")
		var expect := BulletLiquidField.lc_breath_scale(float(sa["age"]))
		assert_almost_eq(sy, expect.y, 0.0001, "live shape matches the damped curve at its flight age")
		if elapsed < 0.3 and sy > 1.15:
			saw_tall = true
		if elapsed < 0.3 and sx > 1.10:
			saw_wide = true
	assert_true(saw_tall, "early flight squeezes left/right into a tall ellipse")
	assert_true(saw_wide, "early flight squeezes top/bottom into a wide ellipse")
	# Area conservation and circle at every phase zero-crossing.
	var t := 0.0
	while t <= 2.0:
		var s := BulletLiquidField.lc_breath_scale(t)
		assert_almost_eq(s.x * s.y, 1.0, 0.0001, "area conserved at t=%.3f" % t)
		t += 0.01
	# Amplitude: muzzle section clearly stronger than the later flight, and below 1.38x.
	var early_peak := _breath_peak_axis(0.0, 0.25)
	var late_peak := _breath_peak_axis(0.7, 1.5)
	assert_gt(early_peak, 1.15, "muzzle jitter is clearly visible")
	assert_lt(early_peak, 1.38, "muzzle peak stays below the previous 1.38x")
	assert_gt(early_peak - 1.0, (late_peak - 1.0) * 2.0, "early stretch is much larger than late stretch")
	assert_lt(late_peak, 1.12, "late flight is a gentle wobble")
	assert_lt(_breath_peak_axis(1.05, 1.8), 1.10, "after ~1 s the wobble has settled into a light tremor")
	var prev_amp := INF
	t = 0.0
	while t <= 2.0:
		var amp := BulletLiquidField.lc_breath_amp(t)
		assert_lt(amp, prev_amp, "amplitude envelope decreases over flight")
		prev_amp = amp
		t += 0.02
	# Frequency decreases monotonically; phase strictly increases (never runs backwards).
	var prev_w := INF
	var prev_p := -1.0
	t = 0.0
	while t <= 3.0:
		var om := BulletLiquidField.lc_breath_omega(t)
		var ph := BulletLiquidField.lc_breath_phase(t)
		assert_lt(om, prev_w, "instantaneous frequency decreases over flight")
		assert_gt(ph, prev_p, "phase is strictly increasing")
		prev_w = om
		prev_p = ph
		t += 0.02
	assert_almost_eq(BulletLiquidField.lc_breath_omega(0.0) / TAU, 5.0, 0.0001, "v4 muzzle frequency 5.0 Hz")
	assert_almost_eq(BulletLiquidField.lc_breath_omega(10.0) / TAU, 1.5, 0.001, "v4 tail frequency 1.5 Hz")
	# The analytic phase is the integral of omega (matches a fine numeric integral).
	var acc := 0.0
	var h := 0.0005
	t = 0.0
	while t < 1.5 - 1e-9:
		acc += 0.5 * (BulletLiquidField.lc_breath_omega(t) + BulletLiquidField.lc_breath_omega(t + h)) * h
		t += h
	assert_almost_eq(BulletLiquidField.lc_breath_phase(1.5), acc, 0.0005, "phase equals the integrated frequency")
	# Early on, a full left/right -> up/down cycle fits in roughly the first 0.3 s.
	assert_gt(BulletLiquidField.lc_breath_phase(0.3), TAU * 0.9, "about one full cycle within the first 0.3 s")

func _breath_extrema(t0: float, t1: float) -> Array:
	# Local extrema of the log stretch: [time, axis ratio max(sx, sy) / min(sx, sy), tall?].
	var out: Array = []
	var dt := 0.001
	var t := t0 + dt
	var prev2 := log(BulletLiquidField.lc_breath_scale(t - dt).y)
	var prev1 := log(BulletLiquidField.lc_breath_scale(t).y)
	while t + dt <= t1:
		var cur := log(BulletLiquidField.lc_breath_scale(t + dt).y)
		if (prev1 - prev2) * (cur - prev1) < 0.0 and absf(prev1) > 0.001:
			var axis := exp(absf(prev1))
			out.append([t, axis * axis, prev1 > 0.0])
		prev2 = prev1
		prev1 = cur
		t += dt
	return out


func test_water_bullet_jelly_wave_is_snappy_and_rebounds_stay_visible() -> void:
	# Jelly wave: exact 0 at the circle, exact +-1 at the extremes, odd symmetry.
	assert_almost_eq(BulletLiquidField.lc_breath_wave(0.0), 0.0, 0.000001, "wave is 0 at phase 0")
	assert_almost_eq(BulletLiquidField.lc_breath_wave(PI * 0.5), 1.0, 0.000001, "wave reaches +1 at the tall extreme")
	assert_almost_eq(BulletLiquidField.lc_breath_wave(PI * 1.5), -1.0, 0.000001, "wave reaches -1 at the wide extreme")
	for i in 40:
		var ph := TAU * float(i) / 40.0
		var wv := BulletLiquidField.lc_breath_wave(ph)
		assert_almost_eq(wv, -BulletLiquidField.lc_breath_wave(-ph), 0.000001, "wave is odd")
		assert_lte(absf(wv), 1.000001, "wave stays within +-1")
	# Near the circle the jelly wave is steeper than a plain sine (snappier pass-through).
	var d := 0.05
	assert_gt(BulletLiquidField.lc_breath_wave(d) / d, sin(d) / d * 1.3, "jelly wave crosses the circle faster than a sine")
	# Near an extreme it is flatter than a sine (soft jelly hold).
	var e := PI * 0.5 - 0.25
	assert_gt(BulletLiquidField.lc_breath_wave(e), sin(e), "jelly wave lingers near the squash extreme")
	# The first three rebounds (tall, wide, tall) are all clearly visible.
	var ext := _breath_extrema(0.0, 1.05)
	assert_gte(ext.size(), 4, "at least four squash extremes within the first second")
	for i in 3:
		var ratio := float(ext[i][1])
		assert_gt(ratio, 1.30, "rebound %d is clearly visible (ratio %.3f)" % [i + 1, ratio])
		assert_eq(bool(ext[i][2]), i % 2 == 0, "rebounds alternate tall / wide / tall")
	assert_lt(float(ext[2][0]), 0.45, "third rebound lands early, within ~0.45 s")
	# Successive rebounds shrink, and later ones are gentle.
	for i in range(1, ext.size()):
		assert_lt(float(ext[i][1]), float(ext[i - 1][1]), "rebound %d is smaller than the previous" % [i + 1])
	var late := _breath_extrema(1.1, 2.2)
	for item in late:
		assert_lt(float(item[1]), 1.18, "rebounds after ~1.1 s are gentle")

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
	# Velocity-aligned balloon orientation + cocktail tint per instance.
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
				assert_gt(nose_dir.dot(ob["nose"]), 0.98, "sprite instance rotated to balloon flight direction")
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

func test_balloon_variants_are_full_rounded_and_tailless() -> void:
	var unique := {}
	for v in LiquidLowCostRenderer.VARIANTS:
		var area := 0.0
		var samples := 180
		var contour := PackedVector2Array()
		for k in samples:
			var phi := TAU * float(k) / float(samples)
			var r := LiquidLowCostRenderer.balloon_radius(phi, v)
			assert_between(r, 0.84, 1.16, "variant %d: contour stays close to a circle" % v)
			if v == 0:
				assert_almost_eq(r, 1.0, 0.0001, "base variant is a perfect circle")
			area += 0.5 * r * r * TAU / float(samples)
			contour.append(Vector2.from_angle(phi) * r)
		assert_almost_eq(area / PI, 1.0, 0.025, "variant %d: baked wobble nearly preserves area" % v)
		var convex := true
		for k in samples:
			var p0 := contour[(k - 1 + samples) % samples]
			var p1 := contour[k]
			var p2 := contour[(k + 1) % samples]
			if (p1 - p0).cross(p2 - p1) <= 0.0:
				convex = false
		assert_true(convex, "variant %d: smooth convex outline without a pointed tail" % v)
		unique[snappedf(LiquidLowCostRenderer.balloon_radius(0.0, v), 0.0001)] = true
	assert_gte(unique.size(), 10, "atlas contains distinct wobble phases")


func test_all_baked_balloons_fit_atlas_cells_with_front_highlights() -> void:
	var renderer := LiquidLowCostRenderer.new()
	renderer.ensure_atlas()
	var img := renderer.atlas.get_image()
	assert_not_null(img)
	var cell := LiquidLowCostRenderer.CELL
	for v in LiquidLowCostRenderer.VARIANTS:
		var ox := (v % LiquidLowCostRenderer.ATLAS_COLS) * cell
		var oy := (v / LiquidLowCostRenderer.ATLAS_COLS) * cell
		var edge_clear := true
		var visible := 0
		var peak_light := 0.0
		var peak_x := 0.0
		for y in cell:
			for x in cell:
				var pixel := img.get_pixel(ox + x, oy + y)
				if x < 2 or y < 2 or x >= cell - 2 or y >= cell - 2:
					if pixel.a > 0.0:
						edge_clear = false
				if pixel.a > 0.0:
					visible += 1
				var lx := (float(x) + 0.5 - LiquidLowCostRenderer.CENTER.x) / LiquidLowCostRenderer.UNIT_PX
				if pixel.g * pixel.a > peak_light:
					peak_light = pixel.g * pixel.a
					peak_x = lx
		assert_true(edge_clear, "variant %d: two-pixel transparent border around atlas cell" % v)
		assert_gt(visible, 100, "variant %d: droplet was baked" % v)
		assert_gt(peak_light, 0.5, "variant %d: has a painted toon highlight" % v)
		assert_gt(peak_x, 0.0, "variant %d: brightest highlight is on the leading head" % v)


func test_balloon_orientation_in_2d_and_3d_overlay() -> void:
	var w := _stage_world(true)
	var field: BulletLiquidField = w["field"]
	var dirs := [Vector2.RIGHT, Vector2(1, -1), Vector2.UP, Vector2.LEFT, Vector2.DOWN, Vector2(0.6, 1)]
	var w2 := _world(true)
	var field2: BulletLiquidField = w2["field"]
	var bullets: Array[Bullet] = []
	for i in dirs.size():
		var d: Vector2 = (dirs[i] as Vector2).normalized()
		bullets.append(_spawn(w["root"], Vector2(500 + i * 45, 360), d * 1200.0))
		_spawn(w2["root"], Vector2(500 + i * 45, 360), d * 1200.0)
	for _f in 20:
		field._sync_field(DT)
		field2._sync_field(DT)
		field._update_perspective_overlay()
	var renderer: LiquidLowCostRenderer = field2._lc
	assert_eq(renderer.last_items_2d.size(), bullets.size())
	assert_eq(field._lc.last_items_ov.size(), bullets.size())
	var quad := renderer.mm_2d.multimesh.mesh as Mesh
	assert_not_null(quad)
	var arrays := quad.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in vertices.size():
		var local := (uvs[i] * float(LiquidLowCostRenderer.CELL) - LiquidLowCostRenderer.CENTER) / LiquidLowCostRenderer.UNIT_PX
		assert_almost_eq(vertices[i].x, local.x, 0.001,
			"atlas +X maps to the quad's leading +X")
		assert_almost_eq(vertices[i].y, local.y, 0.001,
			"atlas upper side maps to the upper side of the displayed droplet")
	for i in mini(bullets.size(), renderer.last_items_2d.size()):
		var b := bullets[i]
		var it: Dictionary = renderer.last_items_2d[i]
		assert_gt(Vector2.from_angle(float(it["angle"])).dot(b.velocity.normalized()), 0.999, "2D nose follows velocity")
		assert_gt(float(it["sx"]), 0.0)
		assert_gt(float(it["sy"]), 0.0)
		assert_between(int(it["variant"]), 0, LiquidLowCostRenderer.VARIANTS - 1, "balloon uses a baked wobble variant")
		var ratio := float(it["sx"]) / float(it["sy"])
		assert_between(ratio, 0.50, 2.05, "rendered bullet stays within the breathing ellipse range")
		var found_2d := false
		for id in field2._vis:
			var shape: Dictionary = field2._vis[id]["shape"]
			if absf(float(shape["sx"]) / float(shape["sy"]) - ratio) < 0.001:
				found_2d = true
				var base_r := sqrt(float(it["sx"]) * float(it["sy"]))
				assert_almost_eq(float(it["sx"]), base_r * float(shape["sx"]), 0.001, "rendered bullet preserves area")
				assert_true(bool(it.get("screen_axes", false)), "bullet squash is applied on the screen axes")
		assert_true(found_2d, "rendered deformation matches the balloon state")
	for ob in field.overlay_bullets:
		var wp: Vector2 = ob["world"]
		var b: Bullet = null
		for candidate in bullets:
			if candidate.get_instance_id() == int(ob["id"]):
				b = candidate
		assert_not_null(b)
		if b == null:
			continue
		var p0 := field.project_world_to_overlay(wp)
		var p1 := field.project_world_to_overlay(wp + b.velocity.normalized() * 2.0)
		var projected := ((p1["screen"] as Vector2) - (p0["screen"] as Vector2)).normalized()
		var found := false
		for it in field._lc.last_items_ov:
			if (it["pos"] as Vector2).distance_to(ob["screen"]) < 0.01:
				found = true
				assert_gt(Vector2.from_angle(float(it["angle"])).dot(projected), 0.99, "3D overlay nose follows projected velocity")
		assert_true(found, "overlay bullet has a sprite instance")


func test_baked_balloons_have_ink_outline_cel_shadow_and_toon_highlight() -> void:
	var renderer := LiquidLowCostRenderer.new()
	renderer.ensure_atlas()
	var img := renderer.atlas.get_image()
	var cell := LiquidLowCostRenderer.CELL
	assert_eq(img.get_size(), Vector2i(cell * 4, cell * 4))
	for v in LiquidLowCostRenderer.VARIANTS:
		var ox := (v % LiquidLowCostRenderer.ATLAS_COLS) * cell
		var oy := (v / LiquidLowCostRenderer.ATLAS_COLS) * cell
		var length := LiquidLowCostRenderer.balloon_radius(PI, v)
		var edge_count := 0
		var inked_edges := 0
		var interior_ink := 0
		var highlights := 0
		var front_highlights := 0
		var upper_highlights := 0
		var highlight_on_ink := 0
		var flat_lit := 0
		var lower_shadow := 0
		var upper_shadow := 0
		for y in cell:
			for x in cell:
				var pixel := img.get_pixel(ox + x, oy + y)
				if pixel.a <= 0.0:
					continue
				var lx := (float(x) + 0.5 - LiquidLowCostRenderer.CENTER.x) / LiquidLowCostRenderer.UNIT_PX
				var ly := (float(y) + 0.5 - LiquidLowCostRenderer.CENTER.y) / LiquidLowCostRenderer.UNIT_PX
				var nd := Vector2(lx, ly).length() / LiquidLowCostRenderer.balloon_radius(atan2(ly, lx), v)
				if pixel.a > 0.3 and nd >= 0.97:
					edge_count += 1
					if pixel.b > 0.8:
						inked_edges += 1
				if nd < 0.45 and pixel.b > 0.1:
					interior_ink += 1
				if pixel.g > 0.5:
					highlights += 1
					if lx > 0.0:
						front_highlights += 1
					if ly < 0.0:
						upper_highlights += 1
					if pixel.b > 0.5:
						highlight_on_ink += 1
				if pixel.a > 0.9 and pixel.b < 0.1:
					if pixel.r > 0.98:
						flat_lit += 1
					elif pixel.r < 0.85:
						if ly > 0.0:
							lower_shadow += 1
						else:
							upper_shadow += 1
		assert_gt(edge_count, 20, "variant %d: silhouette edge exists" % v)
		assert_gte(float(inked_edges), float(edge_count) * 0.9, "variant %d: dark ink follows the silhouette" % v)
		assert_eq(interior_ink, 0, "variant %d: ink stays on the outer contour" % v)
		var head_col := int(floor(LiquidLowCostRenderer.CENTER.x))
		var tail_col := int(floor(LiquidLowCostRenderer.CENTER.x - length * 0.80 * LiquidLowCostRenderer.UNIT_PX))
		var head_width := 0
		var tail_width := 0
		for y in cell:
			if img.get_pixel(ox + head_col, oy + y).a > 0.5:
				head_width += 1
			if img.get_pixel(ox + tail_col, oy + y).a > 0.5:
				tail_width += 1
		assert_gt(head_width, 24, "variant %d: baked head is broad" % v)
		assert_gt(tail_width, 8, "variant %d: baked rear end is broad and rounded" % v)
		var front_col := int(floor(LiquidLowCostRenderer.CENTER.x + LiquidLowCostRenderer.balloon_radius(0.0, v) * 0.80 * LiquidLowCostRenderer.UNIT_PX))
		var front_width := 0
		for y in cell:
			if img.get_pixel(ox + front_col, oy + y).a > 0.5:
				front_width += 1
		assert_gt(front_width, 8, "variant %d: baked front end is broad and rounded" % v)
		assert_gte(highlights, 12, "variant %d: chunky toon highlight is visible" % v)
		assert_gte(float(front_highlights), float(highlights) * 0.9, "variant %d: highlight is on the leading head" % v)
		assert_eq(upper_highlights, highlights, "variant %d: highlight is on the upper side" % v)
		assert_eq(highlight_on_ink, 0, "variant %d: highlight stays inside the ink outline" % v)
		assert_gt(flat_lit, 100, "variant %d: main body is a flat lit colour" % v)
		assert_gt(lower_shadow, 20, "variant %d: lower side has a cel shadow" % v)
		assert_gt(lower_shadow, upper_shadow * 3, "variant %d: cel shadow sits mainly below the body" % v)
	var shader := renderer.material.shader as Shader
	assert_eq(shader.code.count("texture("), 1, "sprite shader uses one texture tap")


func test_retro_atlas_has_binary_edges_print_ink_and_dither() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	var renderer: LiquidLowCostRenderer = field._lc_renderer()
	renderer.ensure_2d()
	var img := renderer.atlas.get_image()
	var cell := LiquidLowCostRenderer.CELL
	var soft_pixels := 0
	var uninked_boundary := 0
	for v in LiquidLowCostRenderer.VARIANTS:
		var ox := (v % 4) * cell
		var oy := (v / 4) * cell
		var length := LiquidLowCostRenderer.balloon_radius(PI, v)
		var dither_dots := 0
		for y in range(1, cell - 1):
			for x in range(1, cell - 1):
				var p := img.get_pixel(ox + x, oy + y)
				if p.a != 0.0 and p.a != 1.0:
					soft_pixels += 1
				if p.a == 0.0:
					continue
				for channel in [p.g, p.b]:
					if channel != 0.0 and channel != 1.0:
						soft_pixels += 1
				if not (is_equal_approx(p.r, 1.0) or absf(p.r - 0.78) < 0.005):
					soft_pixels += 1
				var boundary := false
				for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					if img.get_pixel(ox + x + d.x, oy + y + d.y).a == 0.0:
						boundary = true
				if boundary and p.b != 1.0:
					uninked_boundary += 1
				var lx := (float(x) + 0.5 - LiquidLowCostRenderer.CENTER.x) / LiquidLowCostRenderer.UNIT_PX
				var ly := (float(y) + 0.5 - LiquidLowCostRenderer.CENTER.y) / LiquidLowCostRenderer.UNIT_PX
				var shifted := LiquidLowCostRenderer._inside_distance(lx - 0.10, ly + 0.38, v)
				if p.b == 0.0 and p.r < 0.9 and shifted >= 0.0:
					dither_dots += 1
		assert_gt(dither_dots, 3, "variant %d: hard dither dots border the cel shadow" % v)
	assert_eq(soft_pixels, 0, "retro atlas contains no soft or translucent edge pixels")
	assert_eq(uninked_boundary, 0, "every outer silhouette pixel is inked")
	assert_eq(renderer.mm_2d.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	var code := (renderer.material.shader as Shader).code
	assert_true(code.contains("vec3 ink = vec3(22.0 / 255.0);"), "outline is exact print ink #161616")
	assert_true(code.contains("if (t.a < 0.5)"), "filtered coverage cannot create a soft outer halo")
	assert_false(code.contains("COLOR = vec4(col, 1.0);"), "water beads are no longer forced fully opaque")


func _shader_const(code: String, name: String) -> float:
	var re := RegEx.new()
	re.compile("const float " + name + " = ([0-9.]+);")
	var m := re.search(code)
	return float(m.get_string(1)) if m != null else -1.0


func test_water_beads_are_translucent_with_clear_centre_and_thicker_rim() -> void:
	var renderer := LiquidLowCostRenderer.new()
	renderer.ensure_atlas()
	var code := (renderer.material.shader as Shader).code
	var centre := _shader_const(code, "CENTER_ALPHA")
	var rim := _shader_const(code, "RIM_ALPHA")
	var outline := _shader_const(code, "OUTLINE_ALPHA")
	var highlight := _shader_const(code, "HIGHLIGHT_ALPHA")
	assert_between(centre, 0.40, 0.52, "centre of the bead is clearly see-through")
	assert_between(rim, 0.78, 0.88, "inner rim thickens like a glass water bead")
	assert_lt(centre, rim, "centre is more transparent than the rim")
	assert_between(outline, 0.85, 0.92, "ink outline keeps print readability but is slightly translucent")
	assert_almost_eq(highlight, 0.95, 0.011, "upper-left highlight stays crisp and bright")
	assert_true(code.contains("caustic"), "lower-right caustic crescent is drawn")
	assert_true(code.contains("COLOR = vec4(col, out_a * body_col.a);"), "bead opacity is written to the output alpha")
	assert_true(code.contains("mix(body_col.rgb, ink, 0.10)"), "cel shadow is lightened for a see-through bead")
	assert_eq(code.count("texture("), 1, "translucent bead still uses one texture tap")


func test_ground_shadow_follows_bullet_squash_and_is_lighter() -> void:
	var w := _stage_world(true)
	var field: BulletLiquidField = w["field"]
	var stage: Node = w["stage"]
	var b := _spawn(w["root"], Vector2(200, 200), Vector2.RIGHT * 300.0)
	var pool: Array = stage.get("_bullet_pool")
	var saw_tall := false
	var saw_wide := false
	var elapsed := 0.0
	while elapsed < 1.2:
		field._sync_field(DT)
		elapsed += DT
		await get_tree().process_frame
		field._hide_stage_bullet_sprites()
		if pool.is_empty():
			continue
		var shadow: MeshInstance3D = pool[0].shadow
		var shape: Dictionary = field._vis[b.get_instance_id()]["shape"]
		var sx := float(shape["sx"])
		var sy := float(shape["sy"])
		var base := maxf(6.0, b.radius) * 1.8 * float(stage.get("WORLD_SCALE"))
		assert_almost_eq(shadow.scale.x / base, sx, 0.001, "shadow width follows bullet sx")
		assert_almost_eq(shadow.scale.z / base, sy, 0.001, "shadow depth follows bullet sy")
		if sy > 1.12:
			saw_tall = true
		if sx > 1.12:
			saw_wide = true
		var mat := shadow.material_override as StandardMaterial3D
		assert_almost_eq(mat.albedo_color.a, BulletLiquidField.LC_BULLET_SHADOW_ALPHA, 0.001, "bullet shadow is lightened")
	assert_true(saw_tall, "shadow narrows when the bullet is squeezed into a tall ellipse")
	assert_true(saw_wide, "shadow widens when the bullet is squeezed into a wide ellipse")
	assert_lt(BulletLiquidField.LC_BULLET_SHADOW_ALPHA, 0.55, "bullet shadow is lighter than the old 0.55")


func test_runtime_colours_map_to_distinct_retro_inks() -> void:
	var prof := LiquidFxProfile.shared()
	var cases := [
		[["car_linear", "elem_fire"], "E64A26"],
		[["car_linear", "elem_ice"], "76A6B8"],
		[["car_linear", "elem_volt"], "CCB356"],
		[["car_linear", "elem_poison"], "5E8547"],
		[["car_linear", "force_attract"], "6E4C8A"],
		[["car_linear"], "3E8E9E"],
	]
	var distinct := {}
	for c in cases:
		var source: Color = prof.resolve_cards(c[0])["tint"]
		var mapped := LiquidLowCostRenderer.retro_ink(source)
		assert_eq(mapped.to_html(false).to_upper(), str(c[1]))
		distinct[mapped.to_html(false)] = true
	var milk := LiquidLowCostRenderer.retro_ink(Color.WHITE)
	var pink := LiquidLowCostRenderer.retro_ink(Color("ED73A0"))
	assert_eq(milk.to_html(false).to_upper(), "F2EDE2")
	assert_eq(pink.to_html(false).to_upper(), "C77C91")
	distinct[milk.to_html(false)] = true
	distinct[pink.to_html(false)] = true
	assert_eq(distinct.size(), 8, "eight ingredient colours remain distinguishable")
	for source in [Color.GREEN, Color("61459e"), Color.CYAN, Color("ED73A0"), Color.YELLOW]:
		assert_lt(LiquidLowCostRenderer.retro_ink(source).s, source.s, "candy colours lose saturation")
	for anchor in ["E64A26", "3E8E9E", "CCB356", "F2EDE2", "6E4C8A", "5E8547", "C77C91"]:
		assert_eq(LiquidLowCostRenderer.retro_ink(Color(anchor)).to_html(false).to_upper(), str(anchor),
			"palette anchor remains stable")


func test_retro_impact_stars_share_2d_and_3d_sprite_batches() -> void:
	for stage in [false, true]:
		var w := _stage_world(true) if stage else _world(true)
		var field: BulletLiquidField = w["field"]
		field.spawn_enemy_splash(Vector2(620, 360), Vector2.RIGHT, 900.0, 16.0, Color(0.9, 0.4, 0.2), Vector2(640, 360), 18.0)
		field._sync_field(DT)
		field._update_perspective_overlay()
		var renderer: LiquidLowCostRenderer = field._lc
		assert_not_null(renderer)
		if renderer == null:
			continue
		var items: Array = renderer.last_items_ov if stage else renderer.last_items_2d
		var stars := 0
		var drops := 0
		for it in items:
			if int(it["variant"]) == LiquidLowCostRenderer.STAR_VARIANT:
				stars += 1
				assert_almost_eq(float(it["sx"]), float(it["sy"]), 0.01)
			else:
				drops += 1
		assert_eq(stars, 1, "impact produces one restrained four-point flash")
		assert_gt(drops, 0, "impact retains liquid splash droplets")
		var flattened_cores := 0
		for it in items:
			if int(it["variant"]) != LiquidLowCostRenderer.STAR_VARIANT:
				var ratio := float(it["sx"]) / float(it["sy"])
				if ratio > 1.75:
					flattened_cores += 1
					assert_lte(ratio, 2.25, "only the brief impact core is flattened")
				else:
					assert_between(ratio, 0.57, 1.75, "splash beads remain plump rounded balloons")
		assert_lte(flattened_cores, 1, "at most one flattened core per impact")
		var batch: MultiMeshInstance2D = renderer.mm_ov if stage else renderer.mm_2d
		assert_eq(batch.multimesh.visible_instance_count, items.size(), "stars and droplets share one batch")


func _natural_test_spawn(field: BulletLiquidField, kind: int) -> void:
	var col := Color("3E8E9E")
	match kind:
		0:
			field.spawn_enemy_splash(Vector2(300, 300), Vector2.UP, 700.0, 16.0, col, Vector2(300, 276), 18.0)
		1:
			field.spawn_wall_splash(Vector2(300, 300), Vector2.LEFT, -300.0, 700.0, 16.0, col)
		2:
			field.spawn_fx_splash(Vector2(300, 300), Vector2.UP, 700.0, 16.0, {"tint": col})


func test_natural_splashes_have_directional_varied_droplets() -> void:
	for kind in 3:
		var w := _world(true)
		var field: BulletLiquidField = w["field"]
		field._splash_rng.seed = 2468 + kind
		_natural_test_spawn(field, kind)
		var large := 0
		var smaller := 0
		var directional := 0
		var lives: Array = []
		var speeds: Array = []
		var min_r := INF
		var max_r := 0.0
		var axis := Vector2.LEFT if kind == 1 else Vector2.UP
		for d in field._splashes:
			var r := float(d["r0"])
			var v: Vector2 = d["vel"]
			min_r = minf(min_r, r)
			max_r = maxf(max_r, r)
			if int(d.get("tier", -1)) == 0:
				large += 1
				assert_gte(r, 16.0 * 0.40)
			else:
				smaller += 1
				assert_lt(r, 16.0 * 0.40)
			if v.normalized().dot(axis) > 0.0:
				directional += 1
			if not lives.has(float(d["life"])):
				lives.append(float(d["life"]))
			if not speeds.has(v.length()):
				speeds.append(v.length())
			assert_false(bool(d.get("retro_star", false)), "flying splash particles are liquid droplets")
		assert_between(large, 2, 3, "each burst has two or three main droplets")
		assert_gt(smaller, large, "main droplets are accompanied by smaller droplets")
		assert_gt(max_r / min_r, 2.0, "droplet sizes vary substantially")
		assert_eq(lives.size(), field._splashes.size(), "droplets have individual lifetimes")
		assert_eq(speeds.size(), field._splashes.size(), "droplets have individual initial speeds")
		assert_gte(directional, field._splashes.size() - 2, "spray follows the impact direction or wall normal")
		lives.sort()
		assert_gt(float(lives[-1]) - float(lives[0]), 0.25, "lifetimes are staggered")


func test_natural_splash_drag_rounding_and_staggered_fade() -> void:
	var w := _world(true)
	var field: BulletLiquidField = w["field"]
	field._splash_rng.seed = 1357
	_natural_test_spawn(field, 0)
	var initial: Array = []
	for d in field._splashes:
		initial.append({"drop": d, "speed": (d["vel"] as Vector2).length(), "radius": float(d["radius"])})
	var initial_items := field._lc_splash_items_world()
	var stretched := 0
	for it in initial_items:
		if not bool(it.get("core", false)) and not bool(it.get("star", false)) and float(it["stretch"]) > 1.08:
			stretched += 1
	assert_gt(stretched, 0, "burst droplets initially stretch along their velocity")

	for _i in 15:
		field._step_splashes(0.01)
	for entry in initial:
		var d: Dictionary = entry["drop"]
		assert_lt((d["vel"] as Vector2).length(), float(entry["speed"]) * 0.55, "air drag quickly slows each droplet")
	for it in field._lc_splash_items_world():
		if not bool(it.get("core", false)) and not bool(it.get("star", false)):
			assert_between(float(it["stretch"]), 0.88, 1.12, "slowed droplets rebound toward round beads")

	var counts: Array = [field._splashes.size()]
	var saw_dither := false
	for _i in 55:
		field._step_splashes(0.01)
		var n: int = field._splashes.size()
		if counts[-1] != n:
			counts.append(n)
		for it in field._lc_splash_items_world():
			if not bool(it.get("core", false)) and not bool(it.get("star", false)) and float(it["alpha"]) < 0.8:
				saw_dither = true
	assert_true(saw_dither, "late droplets fade through Bayer dithering")
	assert_gt(counts.size(), 4, "droplets disappear gradually rather than together")
	assert_eq(field._splashes.size(), 0, "all splash droplets expire")
	assert_eq(field._splash_cores.size(), 0, "impact core expires")
	for entry in initial:
		var d: Dictionary = entry["drop"]
		assert_lt(float(d["radius"]), float(entry["radius"]), "droplets shrink before disappearing")


func test_natural_impact_flash_and_core_are_brief_in_2d_and_3d() -> void:
	for stage in [false, true]:
		for kind in 3:
			var w := _stage_world(true) if stage else _world(true)
			var field: BulletLiquidField = w["field"]
			field._splash_rng.seed = 8642 + kind
			_natural_test_spawn(field, kind)
			var core: Dictionary = field._splash_cores[0]
			assert_between(float(core["flash_life"]), 0.08, 0.14)
			var first := field._lc_splash_items_world()
			var first_star := 0.0
			var first_core := 0.0
			for it in first:
				if bool(it.get("star", false)):
					first_star = float(it["radius"])
					assert_lt(first_star, float(core["r0"]) * 0.7, "flash is smaller than the liquid core")
				elif bool(it.get("core", false)):
					first_core = float(it["radius"])
					assert_gt(float(it["stretch"]), 1.3, "impact core starts flattened")
			assert_gt(first_star, 0.0)
			assert_gt(first_core, 0.0)
			for _i in 4:
				field._step_splashes(0.02)
			for it in field._lc_splash_items_world():
				if bool(it.get("star", false)):
					assert_lt(float(it["radius"]), first_star, "flash shrinks quickly")
				elif bool(it.get("core", false)):
					assert_lt(float(it["radius"]), first_core, "core collapses into flying droplets")
			for _i in 4:
				field._step_splashes(0.02)
			field._sync_field(0.001)
			field._update_perspective_overlay()
			var renderer: LiquidLowCostRenderer = field._lc
			var items: Array = renderer.last_items_ov if stage else renderer.last_items_2d
			assert_gt(items.size(), 0, "liquid droplets remain after the flash")
			for it in items:
				assert_ne(int(it["variant"]), LiquidLowCostRenderer.STAR_VARIANT, "no lingering stars after 0.14 seconds")
			for it in field._lc_splash_items_world():
				assert_false(bool(it.get("core", false)), "core has handed over to droplets")
				assert_false(bool(it.get("star", false)), "remaining splash consists of water droplets")
			var batch: MultiMeshInstance2D = renderer.mm_ov if stage else renderer.mm_2d
			assert_eq(batch.multimesh.visible_instance_count, items.size(), "remaining droplets use the same single batch")
