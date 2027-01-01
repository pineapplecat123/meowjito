extends GutTest

const FxBatch = preload("res://scripts/combat/bullet_fx_batch_layer.gd")
const IFVis = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")


func test_fx_batch_world_projector_reprojects_when_camera_moves() -> void:
	var layer := FxBatch.new()
	add_child_autofree(layer)

	var cam := {"off": Vector2(100.0, 50.0)}
	layer.set_world_projector(func(wp: Vector2) -> Dictionary:
		return {"ok": true, "screen": wp - (cam["off"] as Vector2), "scale": 1.0}
	)
	assert_true(layer.uses_world_space(), "overlay batch layer reports world-space projection active")

	var world_hit := Vector2(320.0, 240.0)
	layer.spawn_hit_fx(world_hit, FxBatch.FX_BOMB | FxBatch.FX_FIRE, Vector2.RIGHT, 1.0)
	var hits: Array = layer.get("_hit_fx")
	var scorches: Array = layer.get("_scorch_marks")
	assert_eq(hits.size(), 1, "bomb+fire spawns hit fx")
	assert_eq(scorches.size(), 1, "bomb spawns scorch mark")
	assert_eq(hits[0]["pos"], world_hit, "hit fx stores world_pos, not frozen screen pos")
	assert_eq(scorches[0]["pos"], world_hit, "scorch mark stores world_pos, not frozen screen pos")

	var p1: Dictionary = layer._resolve_draw_point(scorches[0]["pos"], 1.0, false, Rect2())
	assert_true(bool(p1["ok"]))
	assert_eq(p1["pos"], Vector2(220.0, 190.0), "projected screen pos matches initial camera")

	# Simulate player/camera moving 150px right and 80px down
	cam["off"] = Vector2(250.0, 130.0)
	var p2: Dictionary = layer._resolve_draw_point(scorches[0]["pos"], 1.0, false, Rect2())
	assert_true(bool(p2["ok"]))
	assert_eq(p2["pos"], Vector2(70.0, 110.0), "scorch mark moves on screen with camera (pinned to map)")


func test_fx_batch_world_projector_culls_offscreen() -> void:
	var layer := FxBatch.new()
	add_child_autofree(layer)
	layer.set_world_projector(func(wp: Vector2) -> Dictionary:
		return {"ok": true, "screen": wp, "scale": 1.0}
	)
	var cull_rect := Rect2(0.0, 0.0, 720.0, 1280.0).grow(80.0)
	var visible_res: Dictionary = layer._resolve_draw_point(Vector2(360.0, 640.0), 1.0, true, cull_rect)
	var culled_res: Dictionary = layer._resolve_draw_point(Vector2(2400.0, 640.0), 1.0, true, cull_rect)
	assert_true(bool(visible_res["ok"]), "in-viewport world FX passes culling")
	assert_false(bool(culled_res["ok"]), "off-screen world FX is culled")


func test_dither_shadow_uses_cached_checker_texture() -> void:
	var t1: ImageTexture = IFVis.DitherShadow._get_checker_tex(3)
	var t2: ImageTexture = IFVis.DitherShadow._get_checker_tex(3)
	assert_not_null(t1, "checker texture created")
	assert_same(t1, t2, "checker texture cached across shadows (1 draw call per shadow)")
	assert_eq(t1.get_size(), Vector2(6, 6), "2x2 cell pattern at cell=3 is 6x6 px")
