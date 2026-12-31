extends GutTest

## 验证 GameSettings 三档画质持久化/联动字典 + HotPatcher 校验/防砖机回退/版本比对。

const TEST_CFG := "user://test_quality_settings.cfg"
const TEST_PCK := "user://test_hot_patch.pck"
const TEST_TMP := "user://test_hot_patch.pck.tmp"
const TEST_META := "user://test_hot_patch_meta.json"


func before_each() -> void:
	GameSettings.path_override = TEST_CFG
	HotPatcher.patch_path_override = TEST_PCK
	HotPatcher.tmp_path_override = TEST_TMP
	HotPatcher.meta_path_override = TEST_META
	for p in [TEST_CFG, TEST_PCK, TEST_TMP, TEST_META]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	GameSettings.reload_quality()
	HotPatcher.clear_patch_cache()


func after_each() -> void:
	HotPatcher.clear_patch_cache()
	for p in [TEST_CFG, TEST_PCK, TEST_TMP, TEST_META]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	GameSettings.path_override = ""
	HotPatcher.patch_path_override = ""
	HotPatcher.tmp_path_override = ""
	HotPatcher.meta_path_override = ""
	GameSettings.reload_quality()


func test_quality_presets_persist_and_expose_full_profile() -> void:
	GameSettings.set_quality("smooth")
	assert_eq(GameSettings.get_quality(), "smooth")
	var prof := GameSettings.get_quality_profile()
	assert_eq(float(prof["dpr_cap"]), 1.0)
	assert_almost_eq(float(prof["scale_3d"]), 0.65, 0.001)
	assert_eq(int(prof["lod1_bullets"]), 18)
	assert_eq(int(prof["max_scorch_marks"]), 12)
	assert_eq(float(prof["wire_idle_hz"]), 0.0)

	# Reload from disk to confirm persistence
	GameSettings.reload_quality()
	assert_eq(GameSettings.get_quality(), "smooth", "quality persists in settings.cfg")

	var notified := [false]
	var cb := func(p: Dictionary) -> void:
		if str(p.get("id", "")) == "standard":
			notified[0] = true
	GameSettings.connect_quality_changed(cb)
	GameSettings.set_quality("standard")
	GameSettings.disconnect_quality_changed(cb)
	assert_true(notified[0], "quality changed listener receives new profile")


func test_hot_patcher_verifies_sha256_and_cleans_corrupt_patch() -> void:
	var f := FileAccess.open(TEST_TMP, FileAccess.WRITE)
	f.store_string("dummy-pck-payload-v1")
	f.close()
	var sha := FileAccess.get_sha256(TEST_TMP)
	assert_false(sha.is_empty(), "sha256 computed")

	var info := {
		"version": "0.0.32",
		"commit": "abc1234",
		"sha256": sha,
		"size": 20,
		"pck_url": "https://pineapplecat123.github.io/meowjito/patch/meowjito_patch.pck",
	}
	var res := HotPatcher.commit_downloaded_patch(TEST_TMP, info, true)
	assert_true(bool(res.get("ok", false)), "valid sha256 commits cleanly")
	assert_true(FileAccess.file_exists(TEST_PCK), "patch file atomically moved")
	assert_false(HotPatcher.needs_update(info, HotPatcher.read_local_meta()), "same sha256 needs no update")

	var newer := info.duplicate()
	newer["sha256"] = "0000000000000000000000000000000000000000000000000000000000000001"
	assert_true(HotPatcher.needs_update(newer, HotPatcher.read_local_meta()), "different sha256 triggers update")

	# Corrupt the patch file and confirm boot-time mount cleans it up safely (no brick)
	var cf := FileAccess.open(TEST_PCK, FileAccess.WRITE)
	cf.store_string("corrupted-bytes")
	cf.close()
	var mount_res := HotPatcher.mount_local_patch_if_valid(true)
	assert_false(bool(mount_res.get("mounted", true)), "corrupt patch is rejected")
	assert_false(FileAccess.file_exists(TEST_PCK), "corrupt patch is auto-removed")


func test_max_fps_cap_is_120() -> void:
	assert_eq(int(ProjectSettings.get_setting("application/run/max_fps", 0)), 120, "project.godot max_fps 应为 120")
	for qid in GameSettings.QUALITY_IDS:
		var prof := GameSettings.get_quality_profile(qid)
		assert_eq(int(prof.get("max_fps", 0)), 120, "画质档 %s 不锁 60fps" % qid)
	GameSettings.apply_frame_rate_cap()
	if not OS.has_feature("web"):
		assert_eq(Engine.max_fps, 120, "原生端 Engine.max_fps 应为 120")
