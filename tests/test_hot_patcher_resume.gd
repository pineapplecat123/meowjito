extends GutTest

## HotPatcher 断点续传 / 自动重试 / 停滞看门狗：通过本地回环 HTTP 服务做确定性验证。
## .pck 与 .apk 共用同一套下载引擎。

const TEST_PCK := "user://test_resume_patch.pck"
const TEST_TMP := "user://test_resume_patch.pck.tmp"
const TEST_META := "user://test_resume_meta.json"
const TEST_APK := "user://test_resume_update.apk"
const TEST_APK_TMP := "user://test_resume_update.apk.tmp"
const PORT := 18791
const PAYLOAD_SIZE := 1500000

var _server_pid: int = -1
var _payload: PackedByteArray
var _sha: String = ""


func _base() -> String:
	return "http://127.0.0.1:%d" % PORT


func before_all() -> void:
	_payload.resize(PAYLOAD_SIZE)
	for i in range(PAYLOAD_SIZE):
		_payload[i] = (i * 7 + 3) % 256
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(_payload)
	_sha = ctx.finish().hex_encode()
	_server_pid = OS.create_process("python3", ["/workspace/hotpatch_probe/test_server.py", str(PORT)])
	var tries := 0
	while tries < 50 and not _server_up():
		await get_tree().create_timer(0.1).timeout
		tries += 1


func after_all() -> void:
	if _server_pid > 0:
		OS.kill(_server_pid)
		_server_pid = -1


func _server_up() -> bool:
	var http := HTTPClient.new()
	if http.connect_to_host("127.0.0.1", PORT) != OK:
		return false
	var deadline := Time.get_ticks_msec() + 500
	while http.get_status() != HTTPClient.STATUS_CONNECTED and Time.get_ticks_msec() < deadline:
		http.poll()
		OS.delay_msec(5)
	var ok := http.get_status() == HTTPClient.STATUS_CONNECTED
	http.close()
	return ok


func _fetch_text(path: String) -> String:
	var http := HTTPClient.new()
	http.connect_to_host("127.0.0.1", PORT)
	var deadline := Time.get_ticks_msec() + 3000
	while http.get_status() != HTTPClient.STATUS_CONNECTED and Time.get_ticks_msec() < deadline:
		http.poll()
		OS.delay_msec(2)
	http.request(HTTPClient.METHOD_GET, path, PackedStringArray())
	while http.get_status() == HTTPClient.STATUS_REQUESTING and Time.get_ticks_msec() < deadline:
		http.poll()
		OS.delay_msec(2)
	var out := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() < deadline:
		http.poll()
		var c := http.read_response_body_chunk()
		if c.size() > 0:
			out.append_array(c)
		else:
			OS.delay_msec(1)
	http.close()
	return out.get_string_from_utf8()


func _server_log() -> Array:
	var parsed: Variant = JSON.parse_string(_fetch_text("/log"))
	return parsed if typeof(parsed) == TYPE_ARRAY else []


func _ranges_for(path: String) -> Array:
	var out: Array = []
	for e_v in _server_log():
		var e: Dictionary = e_v
		if str(e.get("path", "")) == path:
			out.append(e.get("range", null))
	return out


func before_each() -> void:
	HotPatcher.patch_path_override = TEST_PCK
	HotPatcher.tmp_path_override = TEST_TMP
	HotPatcher.meta_path_override = TEST_META
	HotPatcher.apk_path_override = TEST_APK
	HotPatcher.apk_tmp_path_override = TEST_APK_TMP
	HotPatcher.android_platform_override = 1
	HotPatcher.web_platform_override = 0
	HotPatcher.skip_reload_override = true
	HotPatcher.version_url_override = _base() + "/no_manifest"
	HotPatcher.download_backoff_scale_override = 0.1
	HotPatcher.download_stall_sec_override = -1.0
	HotPatcher.download_timeout_sec_override = -1.0
	HotPatcher.debug_request_offsets.clear()
	HotPatcher.clear_patch_cache()
	_fetch_text("/reset")


func after_each() -> void:
	HotPatcher.clear_patch_cache()
	for p in [TEST_PCK, TEST_TMP, TEST_TMP + ".meta", TEST_META, TEST_APK, TEST_APK_TMP, TEST_APK_TMP + ".meta"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	HotPatcher.patch_path_override = ""
	HotPatcher.tmp_path_override = ""
	HotPatcher.meta_path_override = ""
	HotPatcher.apk_path_override = ""
	HotPatcher.apk_tmp_path_override = ""
	HotPatcher.android_platform_override = -1
	HotPatcher.web_platform_override = -1
	HotPatcher.apk_installer_override = null
	HotPatcher.skip_reload_override = false
	HotPatcher.version_url_override = ""
	HotPatcher.download_backoff_scale_override = -1.0
	HotPatcher.download_stall_sec_override = -1.0
	HotPatcher.download_timeout_sec_override = -1.0


func _new_patcher() -> HotPatcher:
	var p := HotPatcher.new()
	add_child_autofree(p)
	return p


func _pck_info(path: String, sha: String = "") -> Dictionary:
	return {
		"version": "0.0.31",
		"commit": "resume01",
		"sha256": sha if sha != "" else _sha,
		"size": PAYLOAD_SIZE,
		"pck_url": _base() + path,
	}


func _write_bytes(path: String, data: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()


func _same_as_payload(path: String) -> bool:
	return FileAccess.file_exists(path) and FileAccess.get_sha256(path) == _sha


func _seed_partial(tmp: String, sidecar: String, count: int, identity: Dictionary) -> void:
	_write_bytes(tmp, _payload.slice(0, count))
	var f := FileAccess.open(sidecar, FileAccess.WRITE)
	f.store_string(JSON.stringify(identity))
	f.close()


func _wait_done(p: HotPatcher, timeout_sec: float = 30.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while p._downloading and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return not p._downloading


func _start_pck(p: HotPatcher, info: Dictionary) -> void:
	p._pending_kind = HotPatcher.UPDATE_KIND_PCK
	p._pending_info = info
	p._start_download()


func test_constants_timeouts_and_retry_budget() -> void:
	assert_eq(HotPatcher.PCK_DOWNLOAD_TIMEOUT_SEC, 180.0, "pck single-attempt timeout raised to 180s")
	assert_eq(HotPatcher.APK_DOWNLOAD_TIMEOUT_SEC, 180.0, "apk timeout stays 180s")
	assert_eq(HotPatcher.DOWNLOAD_MAX_RETRIES, 3, "up to 3 retries")
	assert_between(HotPatcher.DOWNLOAD_STALL_SEC, 25.0, 30.0, "stall watchdog ~25-30s")


func test_206_resume_from_existing_tmp_completes_and_sha_passes() -> void:
	var info := _pck_info("/range")
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", 500000, {"sha256": _sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "resume01"})
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	assert_true(await _wait_done(p), "download finished")
	assert_eq(_ranges_for("/range"), ["bytes=500000-"], "resume request carries Range from existing offset")
	assert_true(FileAccess.file_exists(TEST_PCK), "patch committed")
	assert_eq(_same_as_payload(TEST_PCK), true, "resumed file equals full payload")
	assert_eq(FileAccess.get_sha256(TEST_PCK), _sha, "sha256 passes")
	assert_false(FileAccess.file_exists(TEST_TMP + ".meta"), "sidecar removed after commit")


func test_mid_download_drop_salvages_partial_and_retries_with_range() -> void:
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, _pck_info("/drop"))
	assert_true(await _wait_done(p), "download finished after retry")
	var ranges := _ranges_for("/drop")
	assert_eq(ranges.size(), 2, "one drop + one resumed retry")
	assert_eq(ranges[0], null, "first attempt starts from 0")
	assert_true(ranges.size() > 1 and str(ranges[1]).begins_with("bytes="), "retry sends Range")
	var off := int(str(ranges[1]).trim_prefix("bytes=").trim_suffix("-")) if ranges.size() > 1 else 0
	assert_gt(off, 0, "salvaged partial bytes > 0")
	assert_lt(off, PAYLOAD_SIZE, "partial is not the whole file")
	assert_eq(p.download_attempts_made, 2, "exactly one retry used")
	assert_eq(_same_as_payload(TEST_PCK), true, "final file equals full payload")


func test_progress_does_not_jump_back_to_zero_on_resume() -> void:
	var info := _pck_info("/range")
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", 750000, {"sha256": _sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "resume01"})
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	var min_seen := 100.0
	var saw_mid := false
	var deadline := Time.get_ticks_msec() + 30000
	while p._downloading and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if p._progress_bar.value > 0.0:
			saw_mid = true
		if saw_mid:
			min_seen = minf(min_seen, p._progress_bar.value)
	assert_false(p._downloading, "finished")
	assert_true(min_seen >= 49.0, "progress stayed at or above resumed 50%% (min %.1f)" % min_seen)


func test_server_ignoring_range_returns_200_replaces_tmp_from_zero() -> void:
	var info := _pck_info("/norange")
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", 500000, {"sha256": _sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "resume01"})
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	assert_true(await _wait_done(p), "finished")
	assert_eq(_ranges_for("/norange"), ["bytes=500000-"], "client did send Range")
	assert_eq(HotPatcher.file_byte_size(TEST_PCK), PAYLOAD_SIZE, "no doubled data")
	assert_eq(_same_as_payload(TEST_PCK), true, "200 response replaced tmp from byte 0")


func test_416_with_complete_tmp_proceeds_to_verification() -> void:
	var info := _pck_info("/always416")
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", PAYLOAD_SIZE, {"sha256": _sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "resume01"})
	# 大小相同但 sidecar 记录一致；prepare 保留完整 .tmp，随后请求 Range 得到 416。
	var p := _new_patcher()
	await get_tree().process_frame
	# 完整且 sha 正确的断点会直接校验提交，不会发请求；为覆盖 416 分支，改用大小未知的清单。
	info["size"] = 0
	_start_pck(p, info)
	assert_true(await _wait_done(p), "finished")
	assert_true(FileAccess.file_exists(TEST_PCK), "complete tmp accepted after 416")
	assert_eq(_same_as_payload(TEST_PCK), true, "content intact")


func test_416_with_incomplete_tmp_resets_and_redownloads() -> void:
	var info := _pck_info("/range")
	# 断点比服务端文件还长但清单 size 未知：服务端回 416，应丢弃并从头下载。
	var big := _payload.duplicate()
	big.append_array(_payload.slice(0, 10))
	_write_bytes(TEST_TMP, big)
	var f := FileAccess.open(TEST_TMP + ".meta", FileAccess.WRITE)
	f.store_string(JSON.stringify({"sha256": _sha, "url": info["pck_url"], "size": 0, "tag": "resume01"}))
	f.close()
	info["size"] = 0
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	assert_true(await _wait_done(p), "finished")
	var ranges := _ranges_for("/range")
	assert_eq(ranges.size(), 2, "416 then fresh download")
	if ranges.size() == 2:
		assert_eq(ranges[1], null, "restart has no Range")
	assert_eq(_same_as_payload(TEST_PCK), true, "redownloaded cleanly")


func test_stale_tmp_from_older_sha_is_discarded() -> void:
	var info := _pck_info("/range")
	var old_sha := "0".repeat(64)
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", 500000, {"sha256": old_sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "old"})
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	assert_true(await _wait_done(p), "finished")
	assert_eq(_ranges_for("/range"), [null], "stale partial discarded, download starts from byte 0")
	assert_eq(_same_as_payload(TEST_PCK), true, "new version downloaded intact")


func test_retry_budget_exhausted_fails_cleanly_and_keeps_tmp() -> void:
	HotPatcher.download_stall_sec_override = 2.0
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, _pck_info("/alwaysdrop"))
	assert_true(await _wait_done(p, 60.0), "gives up")
	assert_eq(p.download_attempts_made, 4, "1 initial attempt + 3 retries")
	assert_eq(_ranges_for("/alwaysdrop").size(), 4, "server saw 4 requests")
	assert_false(FileAccess.file_exists(TEST_PCK), "no patch committed")
	assert_gt(HotPatcher.file_byte_size(TEST_TMP), 0, "partial .tmp kept for next launch")
	assert_true(FileAccess.file_exists(TEST_TMP + ".meta"), "sidecar kept")
	assert_false(p._update_btn.disabled, "retry button re-enabled")
	assert_true(p._status_label.text.contains("下载中断"), "user-facing failure text")
	var kept: PackedByteArray = FileAccess.get_file_as_bytes(TEST_TMP) if FileAccess.file_exists(TEST_TMP) else PackedByteArray()
	assert_true(kept.size() > 0 and kept == _payload.slice(0, kept.size()), "kept partial is a correct prefix")


func test_transient_5xx_is_retried_then_succeeds() -> void:
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, _pck_info("/flaky500"))
	assert_true(await _wait_done(p), "finished")
	assert_eq(p.download_attempts_made, 3, "two 503s retried")
	assert_eq(_same_as_payload(TEST_PCK), true, "payload ok")


func test_stall_watchdog_aborts_and_resumes() -> void:
	HotPatcher.download_stall_sec_override = 1.0
	var p := _new_patcher()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_start_pck(p, _pck_info("/stallonce"))
	assert_true(await _wait_done(p, 30.0), "finished")
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	assert_lt(elapsed, 15.0, "stall detected by watchdog, not by 180s hard timeout")
	var ranges := _ranges_for("/stallonce")
	assert_eq(ranges.size(), 2, "stalled attempt + resumed retry")
	if ranges.size() == 2:
		assert_true(str(ranges[1]).begins_with("bytes="), "retry resumes with Range")
	assert_eq(_same_as_payload(TEST_PCK), true, "payload ok")


func test_slow_but_progressing_download_is_not_killed_by_stall_watchdog() -> void:
	HotPatcher.download_stall_sec_override = 1.0
	var p := _new_patcher()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_start_pck(p, _pck_info("/slow"))
	assert_true(await _wait_done(p, 40.0), "finished")
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	assert_gt(elapsed, 3.0, "slow transfer lasted longer than several stall windows")
	assert_eq(p.download_attempts_made, 1, "no spurious retry")
	assert_eq(_same_as_payload(TEST_PCK), true, "payload ok")


func test_redirect_is_followed_and_keeps_range() -> void:
	var info := _pck_info("/redir")
	_seed_partial(TEST_TMP, TEST_TMP + ".meta", 250000, {"sha256": _sha, "url": info["pck_url"], "size": PAYLOAD_SIZE, "tag": "resume01"})
	var p := _new_patcher()
	await get_tree().process_frame
	_start_pck(p, info)
	assert_true(await _wait_done(p), "finished")
	assert_eq(_ranges_for("/range"), ["bytes=250000-"], "Range preserved across redirect")
	assert_eq(_same_as_payload(TEST_PCK), true, "payload ok")


func test_apk_download_shares_resumable_retry_logic() -> void:
	var mock := MockInstaller.new()
	HotPatcher.apk_installer_override = mock
	var info := {
		"version": "0.0.31",
		"commit": "resume01",
		"sha256": "unused",
		"pck_url": _base() + "/range",
		"apk_version_code": 9,
		"apk_version_name": "0.0.31",
		"apk_url": _base() + "/apkdrop",
		"apk_sha256": _sha,
		"apk_size": PAYLOAD_SIZE,
	}
	_seed_partial(TEST_APK_TMP, TEST_APK_TMP + ".meta", 300000, {"sha256": _sha, "url": info["apk_url"], "size": PAYLOAD_SIZE, "tag": "9"})
	var p := _new_patcher()
	await get_tree().process_frame
	p._pending_kind = HotPatcher.UPDATE_KIND_APK
	p._pending_info = info
	p._start_download()
	assert_true(await _wait_done(p, 40.0), "apk download finished")
	var ranges := _ranges_for("/apkdrop")
	assert_eq(ranges.size(), 2, "apk: drop then resumed retry")
	if ranges.size() >= 1:
		assert_eq(ranges[0], "bytes=300000-", "apk resume starts from existing .tmp offset")
	if ranges.size() == 2:
		assert_true(str(ranges[1]).begins_with("bytes="), "apk retry resumes with Range")
		assert_gt(int(str(ranges[1]).trim_prefix("bytes=").trim_suffix("-")), 300000, "apk salvaged bytes from dropped attempt")
	assert_true(FileAccess.file_exists(TEST_APK), "apk committed")
	assert_eq(_same_as_payload(TEST_APK), true, "apk equals full payload")
	assert_eq(mock.installed_paths.size(), 1, "installer launched after verified download")


func test_apk_stale_partial_without_sha_uses_url_and_version() -> void:
	var target := {"sha256": "", "url": _base() + "/a.apk", "size": 100, "tag": "9"}
	var saved := {"sha256": "", "url": _base() + "/a.apk", "size": 100, "tag": "8"}
	assert_false(HotPatcher.partial_identity_matches(saved, target), "different apk version code invalidates partial")
	saved["tag"] = "9"
	assert_true(HotPatcher.partial_identity_matches(saved, target), "same url/size/version keeps partial")
	assert_false(HotPatcher.partial_identity_matches({}, target), "missing sidecar invalidates partial")


func test_content_range_parser() -> void:
	var a := HotPatcher.parse_content_range(PackedStringArray(["Content-Range: bytes 500000-1499999/1500000"]))
	assert_eq(int(a.get("start", -9)), 500000)
	assert_eq(int(a.get("total", -9)), 1500000)
	var b := HotPatcher.parse_content_range(PackedStringArray(["content-range: bytes */1500000"]))
	assert_eq(int(b.get("start", -9)), -1)
	assert_eq(int(b.get("total", -9)), 1500000)
	assert_true(HotPatcher.parse_content_range(PackedStringArray(["Content-Length: 5"])).is_empty())


class MockInstaller:
	extends RefCounted
	var installed_paths: Array[String] = []
	func getAppVersionCode() -> int:
		return 3
	func canRequestPackageInstalls() -> bool:
		return true
	func openUnknownSourcesSettings() -> void:
		pass
	func installApk(abs_path: String) -> bool:
		installed_paths.append(abs_path)
		return true
