extends GutTest

const TEST_PCK := "user://test_apk_upd_patch.pck"
const TEST_TMP := "user://test_apk_upd_patch.pck.tmp"
const TEST_META := "user://test_apk_upd_meta.json"
const TEST_APK := "user://test_apk_upd_update.apk"
const TEST_APK_TMP := "user://test_apk_upd_update.apk.tmp"


class MockApkInstaller:
	extends RefCounted
	var version_code: int = 3
	var can_install: bool = true
	var install_result: bool = true
	var opened_settings_count: int = 0
	var installed_paths: Array[String] = []

	func getAppVersionCode() -> int:
		return version_code

	func canRequestPackageInstalls() -> bool:
		return can_install

	func openUnknownSourcesSettings() -> void:
		opened_settings_count += 1

	func installApk(abs_path: String) -> bool:
		installed_paths.append(abs_path)
		return install_result


func before_each() -> void:
	HotPatcher.patch_path_override = TEST_PCK
	HotPatcher.tmp_path_override = TEST_TMP
	HotPatcher.meta_path_override = TEST_META
	HotPatcher.apk_path_override = TEST_APK
	HotPatcher.apk_tmp_path_override = TEST_APK_TMP
	HotPatcher.local_apk_version_code_override = 3
	HotPatcher.android_platform_override = 1
	HotPatcher.web_platform_override = 0
	HotPatcher.apk_installer_override = null
	HotPatcher.shell_open_handler_override = Callable()
	HotPatcher.clear_patch_cache()


func after_each() -> void:
	HotPatcher.clear_patch_cache()
	HotPatcher.patch_path_override = ""
	HotPatcher.tmp_path_override = ""
	HotPatcher.meta_path_override = ""
	HotPatcher.apk_path_override = ""
	HotPatcher.apk_tmp_path_override = ""
	HotPatcher.local_apk_version_code_override = -1
	HotPatcher.android_platform_override = -1
	HotPatcher.web_platform_override = -1
	HotPatcher.apk_installer_override = null
	HotPatcher.shell_open_handler_override = Callable()


func test_update_priority_apk_over_pck_and_fallbacks() -> void:
	var local_meta := {"sha256": "aaaa", "commit": "old1111"}
	var remote_both := {
		"version": "0.0.31",
		"commit": "new2222",
		"sha256": "bbbb",
		"size": 1024,
		"pck_url": "https://example.com/patch.pck",
		"apk_version_code": 4,
		"apk_version_name": "0.0.31",
		"apk_url": "https://example.com/meowjito-v4.apk",
	}
	assert_true(HotPatcher.needs_apk_update(remote_both), "apk_version_code 4 > local 3 triggers APK update")
	assert_eq(
		HotPatcher.resolve_update_kind(remote_both, local_meta),
		HotPatcher.UPDATE_KIND_APK,
		"APK update takes priority over .pck update"
	)

	# Equal or lower versionCode falls back to .pck
	var remote_same_apk := remote_both.duplicate()
	remote_same_apk["apk_version_code"] = 3
	assert_false(HotPatcher.needs_apk_update(remote_same_apk), "apk_version_code == local does not trigger APK")
	assert_eq(
		HotPatcher.resolve_update_kind(remote_same_apk, local_meta),
		HotPatcher.UPDATE_KIND_PCK,
		"equal apk_version_code falls back to .pck hot-patch"
	)

	var remote_older_apk := remote_both.duplicate()
	remote_older_apk["apk_version_code"] = 2
	assert_eq(
		HotPatcher.resolve_update_kind(remote_older_apk, local_meta),
		HotPatcher.UPDATE_KIND_PCK,
		"older apk_version_code falls back to .pck hot-patch"
	)

	# Missing/empty apk_url falls back to .pck
	var remote_no_url := remote_both.duplicate()
	remote_no_url["apk_url"] = ""
	assert_false(HotPatcher.needs_apk_update(remote_no_url), "empty apk_url disables APK update")
	assert_eq(
		HotPatcher.resolve_update_kind(remote_no_url, local_meta),
		HotPatcher.UPDATE_KIND_PCK,
		"missing apk_url falls back to .pck hot-patch"
	)

	# Up-to-date .pck + up-to-date APK -> none
	var remote_uptodate := remote_same_apk.duplicate()
	remote_uptodate["sha256"] = "aaaa"
	assert_eq(
		HotPatcher.resolve_update_kind(remote_uptodate, local_meta),
		HotPatcher.UPDATE_KIND_NONE,
		"up-to-date APK and .pck returns none"
	)


func test_web_platform_skips_apk_and_pck_updates() -> void:
	HotPatcher.web_platform_override = 1
	HotPatcher.android_platform_override = 1
	var remote := {
		"version": "0.0.31",
		"commit": "new2222",
		"sha256": "bbbb",
		"pck_url": "https://example.com/patch.pck",
		"apk_version_code": 99,
		"apk_url": "https://example.com/meowjito.apk",
	}
	assert_false(HotPatcher.is_hot_patch_platform(), "web is not hot-patch platform")
	assert_false(HotPatcher.needs_apk_update(remote), "web never triggers APK update")
	assert_eq(
		HotPatcher.resolve_update_kind(remote, {}),
		HotPatcher.UPDATE_KIND_NONE,
		"web skips both APK and .pck updates"
	)


func test_commit_downloaded_apk_sha256_and_size_verification() -> void:
	var payload := "fake-apk-binary-bytes-v4"
	var f := FileAccess.open(TEST_APK_TMP, FileAccess.WRITE)
	f.store_string(payload)
	f.close()
	var sha := FileAccess.get_sha256(TEST_APK_TMP)
	var sz := payload.to_utf8_buffer().size()

	# Wrong sha256 fails and deletes tmp file
	var bad_res := HotPatcher.commit_downloaded_apk(TEST_APK_TMP, {
		"apk_version_code": 4,
		"apk_sha256": "0000000000000000000000000000000000000000000000000000000000000000",
		"apk_size": sz,
	})
	assert_false(bool(bad_res.get("ok", true)), "wrong sha256 rejects APK")
	assert_eq(str(bad_res.get("reason", "")), "sha256_mismatch")
	assert_false(FileAccess.file_exists(TEST_APK_TMP), "corrupt tmp APK is cleaned up")
	assert_false(FileAccess.file_exists(TEST_APK), "corrupt APK is not committed")

	# Valid sha256 + size commits cleanly
	f = FileAccess.open(TEST_APK_TMP, FileAccess.WRITE)
	f.store_string(payload)
	f.close()
	var ok_res := HotPatcher.commit_downloaded_apk(TEST_APK_TMP, {
		"apk_version_code": 4,
		"apk_version_name": "0.0.31",
		"apk_sha256": sha,
		"apk_size": sz,
	})
	assert_true(bool(ok_res.get("ok", false)), "valid sha256 and size commits APK")
	assert_true(FileAccess.file_exists(TEST_APK), "APK atomically moved to user://update.apk")
	assert_eq(str(ok_res.get("path", "")), TEST_APK)
	assert_eq(int(ok_res.get("version_code", 0)), 4)


func test_native_apk_installer_permission_and_install_flow() -> void:
	var mock := MockApkInstaller.new()
	mock.version_code = 5
	mock.can_install = false
	HotPatcher.local_apk_version_code_override = -1
	HotPatcher.apk_installer_override = mock

	assert_true(HotPatcher.has_native_apk_installer(), "native installer detected")
	assert_eq(HotPatcher.get_local_apk_version_code(), 5, "reads versionCode from native singleton")

	# Write dummy APK file
	var f := FileAccess.open(TEST_APK, FileAccess.WRITE)
	f.store_string("apk-data")
	f.close()

	# Step 1: unknown-sources permission not granted -> opens settings & returns needs_permission
	var perm_res := HotPatcher.trigger_apk_install(TEST_APK, "https://example.com/v6.apk")
	assert_false(bool(perm_res.get("ok", true)), "install waits for unknown-sources permission")
	assert_true(bool(perm_res.get("needs_permission", false)), "reports needs_permission")
	assert_eq(mock.opened_settings_count, 1, "opens Android unknown-sources settings once")
	assert_eq(mock.installed_paths.size(), 0, "does not invoke installApk before permission granted")

	# Step 2: user grants permission -> installApk called with globalized path
	mock.can_install = true
	var inst_res := HotPatcher.trigger_apk_install(TEST_APK, "https://example.com/v6.apk")
	assert_true(bool(inst_res.get("ok", false)), "native install succeeds once permitted")
	assert_eq(str(inst_res.get("mode", "")), "native")
	assert_eq(mock.installed_paths.size(), 1, "installApk invoked once")
	assert_eq(mock.installed_paths[0], ProjectSettings.globalize_path(TEST_APK))


func test_apk_installer_falls_back_to_browser_when_plugin_absent() -> void:
	HotPatcher.apk_installer_override = null
	var opened_urls: Array[String] = []
	HotPatcher.shell_open_handler_override = func(url: String) -> void:
		opened_urls.append(url)

	var url := "https://github.com/pineapplecat123/meowjito/releases/download/v0.0.31-next/meowjito.apk"
	var res := HotPatcher.trigger_apk_install(TEST_APK, url)
	assert_true(bool(res.get("ok", false)), "browser fallback succeeds when native plugin absent")
	assert_eq(str(res.get("mode", "")), "browser_fallback")
	assert_eq(opened_urls.size(), 1)
	assert_eq(opened_urls[0], url)


func test_modal_ui_and_browser_fallback_click() -> void:
	var patcher := HotPatcher.new()
	add_child_autofree(patcher)
	await get_tree().process_frame

	var opened_urls: Array[String] = []
	HotPatcher.shell_open_handler_override = func(url: String) -> void:
		opened_urls.append(url)

	var info := {
		"version": "0.0.31",
		"commit": "abc1234",
		"sha256": "bbbb",
		"pck_url": "https://example.com/patch.pck",
		"apk_version_code": 4,
		"apk_version_name": "0.0.31",
		"apk_url": "https://example.com/meowjito-v4.apk",
		"apk_size": 36238786,
		"apk_notes": "更新桌面图标与全面屏适配",
	}
	var payload := JSON.stringify(info).to_utf8_buffer()
	patcher._on_version_checked(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), payload)
	assert_true(patcher._root.visible, "APK update modal opens")
	assert_eq(patcher._title_label.text, "发现新版客户端")
	assert_true(patcher._info_label.text.contains("发现新版客户端（含新图标/系统更新）"), "shows client update prompt")
	assert_eq(patcher._update_btn.text, "打开浏览器下载", "without native plugin button offers browser download")

	patcher._start_download()
	assert_eq(opened_urls.size(), 1, "clicking update without native plugin opens browser URL")
	assert_eq(opened_urls[0], "https://example.com/meowjito-v4.apk")

func test_android_v2_plugin_and_cloud_build_wiring() -> void:
	assert_true(FileAccess.file_exists("res://addons/apk_installer/plugin.cfg"), "addons/apk_installer/plugin.cfg exists")
	assert_true(FileAccess.file_exists("res://addons/apk_installer/plugin.gd"), "addons/apk_installer/plugin.gd exists")
	assert_true(FileAccess.file_exists("res://addons/apk_installer/export_plugin.gd"), "addons/apk_installer/export_plugin.gd exists")
	assert_true(FileAccess.file_exists("res://native/android_apk_installer/build.gradle"), "native build.gradle exists")
	assert_true(FileAccess.file_exists("res://native/android_apk_installer/settings.gradle"), "native settings.gradle exists")
	assert_true(FileAccess.file_exists("res://.github/workflows/build-apk.yml"), "build-apk.yml exists")
	var gradle_txt := FileAccess.get_file_as_string("res://native/android_apk_installer/build.gradle")
	assert_true(gradle_txt.contains("compileSdk 36"), "native plugin targets Godot 4.7.2 compileSdk 36")
	assert_true(gradle_txt.contains("godot-lib.template_release.aar"), "native plugin links local godot-lib AAR")
	var export_plugin_script := load("res://addons/apk_installer/export_plugin.gd")
	assert_not_null(export_plugin_script, "export_plugin.gd loads cleanly in headless runtime")
