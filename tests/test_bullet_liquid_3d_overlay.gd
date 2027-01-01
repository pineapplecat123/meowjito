extends GutTest
## Liquid bullets projected onto the PerspectiveStage3D view (3D overlay on layer 2).


func after_each() -> void:
	get_tree().paused = false


func _main_run() -> CombatRun:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child_autofree(main)
	for c in main.get_children():
		if c is CombatRun:
			return c as CombatRun
	return null


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().process_frame


func _pinned(run: CombatRun, pos: Vector2, vel: Vector2, radius := 15.0) -> Bullet:
	var b := Bullet.new()
	b.setup(pos, vel.normalized(), vel.length(), 1.0, 6.0, radius, Color(0.38, 0.76, 1.0), "liquid", "tin")
	run._bullets.add_child(b)
	b.set_physics_process(false)
	b.set_meta("liquid_pin", pos)
	b.set_meta("liquid_speed_override", vel.length())
	b.velocity = vel
	return b


func _field(run: CombatRun) -> BulletLiquidField:
	return run._bullets.get_node("LiquidField") as BulletLiquidField


func test_overlay_mounted_above_stage_and_below_hud() -> void:
	var run := _main_run()
	await _frames(6)
	var field := _field(run)
	assert_true(field.perspective_overlay_active(), "liquid field is attached to the perspective stage")
	var layer := field.get_node_or_null("LiquidPerspectiveOverlay") as CanvasLayer
	assert_not_null(layer, "overlay CanvasLayer exists")
	assert_eq(layer.layer, 2, "overlay sits on layer 2")
	assert_gt(layer.layer, run.perspective_stage.layer, "overlay above the 3D stage")
	assert_lt(layer.layer, 5, "overlay below the HUD")


func test_overlay_projects_bullets_through_camera3d() -> void:
	var run := _main_run()
	await _frames(6)
	var field := _field(run)
	var p := run._player.global_position + Vector2(60.0, 40.0)
	var b := _pinned(run, p, Vector2(400.0, -200.0))
	await _frames(4)
	var cam := run.perspective_stage.camera_3d()
	var expect := cam.unproject_position(Vector3(b.global_position.x * 0.01, 0.28, b.global_position.y * 0.01))
	# Camera3D returns SubViewport pixels; the overlay stores full-screen coordinates.
	var sub_vp := run.perspective_stage.get("_viewport") as SubViewport
	var container := run.perspective_stage.get("_container") as Control
	expect = container.global_position + expect * container.size / Vector2(sub_vp.size)
	var found := false
	for ob in field.overlay_bullets:
		if int(ob["id"]) == b.get_instance_id():
			found = true
			var s: Vector2 = ob["screen"]
			gut.p("screen=%s expect=%s" % [s, expect])
			assert_lt(s.distance_to(expect), 1.5, "projected bullet matches Camera3D.unproject_position")
	assert_true(found, "bullet appears in the overlay")


func test_overlay_near_bullets_larger_than_far_bullets() -> void:
	var run := _main_run()
	await _frames(6)
	var field := _field(run)
	var c := run._player.global_position
	var near_b := _pinned(run, c + Vector2(-80.0, 260.0), Vector2(300.0, 0.0))
	var far_b := _pinned(run, c + Vector2(80.0, -520.0), Vector2(300.0, 0.0))
	await _frames(4)
	var rn := -1.0
	var rf := -1.0
	for ob in field.overlay_bullets:
		if int(ob["id"]) == near_b.get_instance_id():
			rn = float(ob["radius"])
		if int(ob["id"]) == far_b.get_instance_id():
			rf = float(ob["radius"])
	gut.p("near radius=%f far radius=%f" % [rn, rf])
	assert_gt(rn, 0.0)
	assert_gt(rf, 0.0)
	assert_gt(rn, rf * 1.2, "near bullet projects larger than far bullet")


func test_overlay_nose_follows_projected_flight_direction() -> void:
	var run := _main_run()
	await _frames(6)
	var field := _field(run)
	var p := run._player.global_position + Vector2(0.0, 60.0)
	var dir := Vector2(0.3, -1.0).normalized()
	var b := _pinned(run, p, dir * 500.0)
	await _frames(6)
	var cam := run.perspective_stage.camera_3d()
	var a := cam.unproject_position(Vector3(p.x * 0.01, 0.28, p.y * 0.01))
	var q := p + dir * 20.0
	var bb := cam.unproject_position(Vector3(q.x * 0.01, 0.28, q.y * 0.01))
	var expect := (bb - a).normalized()
	var found := false
	for ob in field.overlay_bullets:
		if int(ob["id"]) == b.get_instance_id():
			found = true
			var nose: Vector2 = ob["nose"]
			gut.p("nose=%s expect=%s" % [nose, expect])
			assert_gt(nose.dot(expect), 0.98, "teardrop nose points along projected flight path")
	assert_true(found)


func test_overlay_projects_splash_droplets_and_rings() -> void:
	var run := _main_run()
	await _frames(6)
	var field := _field(run)
	var p := run._player.global_position + Vector2(40.0, 20.0)
	field.spawn_enemy_splash(p, Vector2.RIGHT, 1300.0, 26.0, Color(0.38, 0.76, 1.0), p + Vector2(30.0, 0.0), 18.0)
	await _frames(2)
	assert_gt(field.splash_drop_count(), 0, "2D splash simulation spawned droplets")
	assert_gt(field.overlay_splash_count, 0, "splash droplets projected into overlay")
	assert_gt(field.overlay_ring_count, 0, "crown ring projected into overlay")
	var layer := field.get_node("LiquidPerspectiveOverlay")
	var splash_rect: ColorRect = null
	for c in layer.get_node("OverlayRoot").get_children():
		if c is ColorRect:
			splash_rect = c
	assert_not_null(splash_rect)
	assert_true(splash_rect.visible, "overlay splash rect visible")


func test_stage_static_bullet_sprites_hidden_shadows_kept() -> void:
	var run := _main_run()
	await _frames(6)
	var p := run._player.global_position + Vector2(30.0, 30.0)
	_pinned(run, p, Vector2(400.0, 0.0))
	await _frames(4)
	await get_tree().process_frame
	await get_tree().process_frame
	var pool: Array = run.perspective_stage.get("_bullet_pool")
	var seen := 0
	for bv in pool:
		if bv.shadow.visible:
			seen += 1
			assert_false(bv.sprite.visible, "static bullet billboard hidden while liquid overlay active")
	assert_gt(seen, 0, "bullet ground shadow still drawn")
	assert_eq(run.perspective_stage.get_script().resource_path, "res://scripts/visuals/perspective_stage_3d.gd")
