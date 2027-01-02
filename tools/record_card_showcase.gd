extends SceneTree

## Deterministic Real-Game Card Showcase Video Recorder (Before / After)
## Usage:
##   xvfb-run -a godot --rendering-driver opengl3 --path . -s res://tools/record_card_showcase.gd -- \
##     --phase=before --out-dir=/workspace/card_rework_videos/before --cards=all

const DT := 1.0 / 60.0
const STEPS_PER_FRAME := 2 # 30 fps output
const TOTAL_FRAMES := 75   # 2.5 seconds per card

const ALL_23_CARDS := [
	"car_lob",
	"car_sky_drop",
	"geo_spiral",
	"kin_blink",
	"kin_wave",
	"dmg_pull_slam",
	"host_self_proj",
	"host_bounce_target",
	"meta_random_host",
	"hook_spawn",
	"hook_timer",
	"hook_pulse",
	"hook_distance",
	"hook_hit",
	"hook_land",
	"hook_bounce",
	"hook_midpoint",
	"hook_kill",
	"hook_expire",
	"hook_reaction",
	"hook_echo",
	"hook_proximity",
	"hook_relay",
]

const FORMATION_OFFSETS := [
	Vector2(-88.0, -185.0),
	Vector2(0.0, -195.0),
	Vector2(88.0, -185.0),
	Vector2(-145.0, -295.0),
	Vector2(0.0, -310.0),
	Vector2(145.0, -295.0),
	Vector2(-98.0, -405.0),
	Vector2(0.0, -420.0),
	Vector2(98.0, -405.0),
]

const SHOWCASE_ENEMY_IDS := [
	"day_mud_slime",
	"day_tin_beetle",
	"day_fruit_mouse",
	"night_imp",
	"night_wine_imp",
	"night_shell_demon",
	"day_thorn_vine",
	"night_pyro_demon",
	"night_ooze_demon",
]


func _initialize() -> void:
	call_deferred("_run")


func _parse_arg(args: PackedStringArray, prefix: String, fallback: String) -> String:
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var phase := _parse_arg(args, "--phase=", "before")
	var out_dir := _parse_arg(args, "--out-dir=", "/workspace/card_rework_videos/" + phase)
	var cards_arg := _parse_arg(args, "--cards=", "all")

	var cards: Array[String] = []
	if cards_arg == "all" or cards_arg.is_empty():
		for cid in ALL_23_CARDS:
			cards.append(cid)
	else:
		for part in cards_arg.split(","):
			var trimmed := part.strip_edges()
			if not trimmed.is_empty():
				cards.append(trimmed)

	DirAccess.make_dir_recursive_absolute(out_dir)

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

	if run.if_spawner != null:
		run.if_spawner.enabled = false
	if run.if_engine != null:
		run.if_engine.enabled = true
	if run.perspective_stage != null:
		run.perspective_stage._ensure_shard_pool()

	# Hide modal/HUD clutter so the real cat, enemies, bullets and FX are unobstructed
	if run.if_ui != null:
		run.if_ui.visible = false
	if run.get("_joystick") != null:
		(run.get("_joystick") as CanvasItem).visible = false
	if run.settings_ui != null:
		run.settings_ui.visible = false

	# Clean minimal overlay badge
	var overlay_layer := CanvasLayer.new()
	overlay_layer.layer = 100
	var badge_bg := ColorRect.new()
	badge_bg.color = Color(0.05, 0.06, 0.10, 0.72)
	badge_bg.position = Vector2(12, 12)
	badge_bg.size = Vector2(516, 62)
	overlay_layer.add_child(badge_bg)

	var badge_label := Label.new()
	badge_label.position = Vector2(22, 18)
	badge_label.size = Vector2(496, 52)
	badge_label.add_theme_font_size_override("font_size", 18)
	badge_label.add_theme_color_override("font_color", Color(0.98, 0.96, 0.90))
	overlay_layer.add_child(badge_label)
	root.add_child(overlay_layer)

	var tmp_root := "/tmp/card_frames_" + phase
	DirAccess.make_dir_recursive_absolute(tmp_root)

	var ok_count := 0
	for cid in cards:
		var deck: Array[String] = []
		if cid == "car_lob" or cid == "car_sky_drop":
			deck = [cid]
		else:
			deck = ["car_linear", cid]

		var item_def: Dictionary = run.if_catalog.items.get(cid, {})
		var cname := str(item_def.get("name", cid))
		badge_label.text = "[%s] %s (%s)\nDeck: %s" % [phase.to_upper(), cid, cname, " + ".join(deck)]

		_setup_scene_for_card(run, cid, deck)
		await process_frame
		await process_frame

		var frame_dir := tmp_root + "/" + cid
		DirAccess.make_dir_recursive_absolute(frame_dir)

		for f in range(TOTAL_FRAMES):
			for _s in range(STEPS_PER_FRAME):
				if run._player != null:
					run._player.global_position = Vector2(0.0, 120.0)
					run._player.velocity = Vector2.ZERO
					run._player.hp = run._player.max_hp
				run.if_engine._physics_process(DT)
				if run._entities != null:
					for c in run._entities.get_children():
						if c is Enemy and is_instance_valid(c):
							c._physics_process(DT)
			if run.perspective_stage != null:
				run.perspective_stage._process(DT * float(STEPS_PER_FRAME))
			await process_frame
			var img := root.get_texture().get_image()
			if img != null:
				img.save_png("%s/frame_%04d.png" % [frame_dir, f])

		var mp4_path := "%s/%s.mp4" % [out_dir, cid]
		var ff_out: Array = []
		var ff_rc := OS.execute("ffmpeg", [
			"-y",
			"-framerate", "30",
			"-i", frame_dir + "/frame_%04d.png",
			"-c:v", "libx264",
			"-pix_fmt", "yuv420p",
			"-crf", "22",
			"-movflags", "+faststart",
			mp4_path,
		], ff_out, true)
		if ff_rc == 0:
			ok_count += 1
			print("[OK] %s -> %s" % [cid, mp4_path])
		else:
			push_error("ffmpeg failed for %s (rc=%d): %s" % [cid, ff_rc, str(ff_out)])

		OS.execute("rm", ["-rf", frame_dir])

	print("=== RECORDING COMPLETE: %d/%d videos in %s ===" % [ok_count, cards.size(), out_dir])
	overlay_layer.queue_free()
	run.queue_free()
	await process_frame
	quit(0 if ok_count == cards.size() else 1)


func _setup_scene_for_card(run: Node, cid: String, deck: Array[String]) -> void:
	run.if_engine.clear_all()
	var player_pos := Vector2(0.0, 120.0)
	if run._player != null:
		run._player.global_position = player_pos
		run._player.velocity = Vector2.ZERO
		run._player.hp = run._player.max_hp
		var cam := run._player.get_node_or_null("Camera2D") as Camera2D
		if cam != null:
			cam.position = Vector2(0.0, -140.0)
			cam.reset_smoothing()

	if run._entities != null:
		for c in run._entities.get_children():
			if c is Enemy:
				c.queue_free()

	var available_ids: PackedStringArray = run._if_enemy_catalog.all_ids() if run._if_enemy_catalog != null else PackedStringArray()
	var enemy_hp := 36.0 if cid == "hook_kill" else 520.0

	for i in range(FORMATION_OFFSETS.size()):
		var wanted_id: String = SHOWCASE_ENEMY_IDS[i % SHOWCASE_ENEMY_IDS.size()]
		var eid := wanted_id
		if not available_ids.is_empty() and not run._if_enemy_catalog.has_enemy(eid):
			eid = available_ids[i % available_ids.size()]
		var e: Enemy = null
		if run.if_spawner != null and not eid.is_empty():
			e = run.if_spawner.spawn_one_for_level(1, eid, 0)
		if e == null:
			e = Enemy.new()
			e.radius = 18.0
			run._entities.add_child(e)
		e.global_position = player_pos + FORMATION_OFFSETS[i]
		e.hp = enemy_hp
		e.max_hp = enemy_hp
		e.move_speed = 10.0
		e._base_speed = 10.0

	var rt: InfiniteFirepowerShakerRuntime = run.if_runtime
	rt.backpack_entries.clear()
	rt.deck.clear()
	rt.discard.clear()
	for card_id in deck:
		if run.if_catalog.has_item(card_id):
			rt.add_card_to_backpack(card_id)
	rt.draw_new_cup()
	rt.presentation_phase = "ready"
	run.if_engine._cast_timer = 0.02
