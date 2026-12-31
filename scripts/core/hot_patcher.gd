extends CanvasLayer
class_name HotPatcher

## Android / 移动端原生 .pck 热更 + 整包 APK 自动安装引导器：
## - 启动前静态校验并挂载 user://hot_patch.pck（损坏自动清理回退内置版，永不砖机）
## - 运行时异步拉取 GitHub Pages 上的 patch/version.json（5s 超时，断网静默跳过）
## - 优先检测整包更新（apk_version_code > 本地 versionCode 且 apk_url 非空）：
##   - 有原生 ApkInstaller 插件时：游戏内下载至 user://update.apk -> SHA256 校验 -> 权限检查 -> FileProvider 拉起系统安装器
##   - 无原生插件（旧版 APK）时：优雅降级调用 OS.shell_open(apk_url) 跳转浏览器下载覆盖安装
## - 无整包更新时照常走 .pck 热更流程
## - Web 端自动跳过

signal status_changed(message: String)
signal update_available(info: Dictionary)

const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")

const DEFAULT_PATCH_PATH := "user://hot_patch.pck"
const DEFAULT_TMP_PATH := "user://hot_patch.pck.tmp"
const DEFAULT_META_PATH := "user://hot_patch_meta.json"
const DEFAULT_APK_PATH := "user://update.apk"
const DEFAULT_APK_TMP_PATH := "user://update.apk.tmp"
const DEFAULT_VERSION_URL := "https://pineapplecat123.github.io/meowjito/patch/version.json"
const TIMEOUT_SEC := 5.0
const PCK_DOWNLOAD_TIMEOUT_SEC := 60.0
const APK_DOWNLOAD_TIMEOUT_SEC := 180.0

## 当原生插件未提供 PackageManager versionCode 时的兜底值（与当前发版 versionCode 对齐）
const DEFAULT_LOCAL_APK_VERSION_CODE := 3
const APK_INSTALLER_SINGLETON := "ApkInstaller"

const UPDATE_KIND_NONE := "none"
const UPDATE_KIND_PCK := "pck"
const UPDATE_KIND_APK := "apk"

const META_ACTIVE_SHA := "hot_patch_active_sha256"
const META_ACTIVE_COMMIT := "hot_patch_active_commit"
const META_ACTIVE_VERSION := "hot_patch_active_version"

## 测试覆写路径与平台/插件桩（不影响玩家正式缓存）
static var patch_path_override: String = ""
static var tmp_path_override: String = ""
static var meta_path_override: String = ""
static var apk_path_override: String = ""
static var apk_tmp_path_override: String = ""
static var version_url_override: String = ""
static var local_apk_version_code_override: int = -1
static var android_platform_override: int = -1
static var web_platform_override: int = -1
static var apk_installer_override: Object = null
static var shell_open_handler_override: Callable = Callable()

var _check_http: HTTPRequest
var _dl_http: HTTPRequest
var _pending_info: Dictionary = {}
var _pending_kind: String = UPDATE_KIND_NONE
var _downloaded_apk_path: String = ""
var _awaiting_install_permission: bool = false
var _downloading: bool = false
var _manual_check: bool = false

var _root: Control
var _dim: ColorRect
var _panel: PanelContainer
var _title_label: Label
var _info_label: Label
var _progress_bar: ProgressBar
var _status_label: Label
var _update_btn: Button
var _later_btn: Button


static func patch_path() -> String:
	return patch_path_override if patch_path_override != "" else DEFAULT_PATCH_PATH


static func tmp_path() -> String:
	return tmp_path_override if tmp_path_override != "" else DEFAULT_TMP_PATH


static func meta_path() -> String:
	return meta_path_override if meta_path_override != "" else DEFAULT_META_PATH


static func apk_path() -> String:
	return apk_path_override if apk_path_override != "" else DEFAULT_APK_PATH


static func apk_tmp_path() -> String:
	return apk_tmp_path_override if apk_tmp_path_override != "" else DEFAULT_APK_TMP_PATH


static func version_url() -> String:
	return version_url_override if version_url_override != "" else DEFAULT_VERSION_URL


static func is_web_platform() -> bool:
	if web_platform_override >= 0:
		return web_platform_override == 1
	return OS.has_feature("web")


static func is_android_platform() -> bool:
	if is_web_platform():
		return false
	if android_platform_override >= 0:
		return android_platform_override == 1
	return OS.has_feature("android")


static func is_hot_patch_platform() -> bool:
	if is_web_platform():
		return false
	return is_android_platform() or OS.has_feature("ios")


static func get_apk_installer_singleton() -> Object:
	if apk_installer_override != null:
		return apk_installer_override
	if Engine.has_singleton(APK_INSTALLER_SINGLETON):
		return Engine.get_singleton(APK_INSTALLER_SINGLETON)
	return null


static func has_native_apk_installer() -> bool:
	return get_apk_installer_singleton() != null


static func get_local_apk_version_code() -> int:
	if local_apk_version_code_override >= 0:
		return local_apk_version_code_override
	var installer := get_apk_installer_singleton()
	if installer != null and installer.has_method("getAppVersionCode"):
		var code := int(installer.call("getAppVersionCode"))
		if code > 0:
			return code
	return DEFAULT_LOCAL_APK_VERSION_CODE


static func read_local_meta() -> Dictionary:
	var mp := meta_path()
	if not FileAccess.file_exists(mp):
		return {}
	var txt := FileAccess.get_file_as_string(mp)
	if txt.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed as Dictionary
	return {}


static func write_local_meta(meta: Dictionary) -> bool:
	var f := FileAccess.open(meta_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(meta))
	f.close()
	return true


static func verify_file_sha256(path: String, expected_sha256: String) -> bool:
	if expected_sha256.is_empty() or not FileAccess.file_exists(path):
		return false
	var actual := FileAccess.get_sha256(path).to_lower()
	return actual != "" and actual == expected_sha256.to_lower()


static func has_local_patch() -> bool:
	return FileAccess.file_exists(patch_path())


static func get_active_patch_summary() -> String:
	var commit := str(Engine.get_meta(META_ACTIVE_COMMIT, ""))
	var ver := str(Engine.get_meta(META_ACTIVE_VERSION, ""))
	if commit.is_empty():
		var meta := read_local_meta()
		commit = str(meta.get("commit", ""))
		ver = str(meta.get("version", ""))
	if commit.is_empty():
		return "内置版 v%s" % GameVersion.STRING
	return "热更版 v%s (%s)" % [ver if ver != "" else GameVersion.STRING, commit]


## 启动最早期调用：校验 user://hot_patch.pck 后挂载，损坏则自动删除并回退内置版。
static func mount_local_patch_if_valid(skip_engine_load: bool = false) -> Dictionary:
	var pp := patch_path()
	if not FileAccess.file_exists(pp):
		return {"mounted": false, "reason": "no_patch"}
	var meta := read_local_meta()
	var expected_sha := str(meta.get("sha256", ""))
	if not verify_file_sha256(pp, expected_sha):
		clear_patch_cache()
		return {"mounted": false, "reason": "sha256_mismatch_cleaned"}
	var ok := true
	if not skip_engine_load:
		ok = ProjectSettings.load_resource_pack(pp, true)
	if not ok:
		clear_patch_cache()
		return {"mounted": false, "reason": "load_pack_failed_cleaned"}
	Engine.set_meta(META_ACTIVE_SHA, expected_sha.to_lower())
	Engine.set_meta(META_ACTIVE_COMMIT, str(meta.get("commit", "")))
	Engine.set_meta(META_ACTIVE_VERSION, str(meta.get("version", GameVersion.STRING)))
	return {
		"mounted": true,
		"sha256": expected_sha.to_lower(),
		"commit": str(meta.get("commit", "")),
		"version": str(meta.get("version", GameVersion.STRING)),
	}


static func clear_apk_cache() -> bool:
	var removed := false
	for p in [apk_path(), apk_tmp_path()]:
		if FileAccess.file_exists(p):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(p)) == OK:
				removed = true
	return removed


static func clear_patch_cache() -> bool:
	var removed := false
	for p in [patch_path(), tmp_path(), meta_path()]:
		if FileAccess.file_exists(p):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(p)) == OK:
				removed = true
	if clear_apk_cache():
		removed = true
	for mk in [META_ACTIVE_SHA, META_ACTIVE_COMMIT, META_ACTIVE_VERSION]:
		if Engine.has_meta(mk):
			Engine.remove_meta(mk)
	return removed


static func needs_apk_update(remote_info: Dictionary, local_version_code: int = -1) -> bool:
	if is_web_platform() or not is_android_platform():
		return false
	var r_code := int(remote_info.get("apk_version_code", 0))
	var r_url := str(remote_info.get("apk_url", "")).strip_edges()
	if r_code <= 0 or r_url.is_empty():
		return false
	var l_code := local_version_code if local_version_code >= 0 else get_local_apk_version_code()
	return r_code > l_code


static func needs_update(remote_info: Dictionary, local_meta: Dictionary = {}) -> bool:
	var r_sha := str(remote_info.get("sha256", "")).to_lower()
	var r_url := str(remote_info.get("pck_url", ""))
	if r_sha.is_empty() or r_url.is_empty():
		return false
	var l_sha := str(local_meta.get("sha256", "")).to_lower()
	if l_sha.is_empty():
		l_sha = str(Engine.get_meta(META_ACTIVE_SHA, "")).to_lower()
	if not l_sha.is_empty():
		return r_sha != l_sha
	var r_commit := str(remote_info.get("commit", ""))
	var l_commit := str(local_meta.get("commit", ""))
	if not r_commit.is_empty() and r_commit == l_commit:
		return false
	return true


## 统一更新决策：Web 直接跳过；Android 上整包 APK 版本号更高时优先提示整包更新，否则走 .pck 热更。
static func resolve_update_kind(remote_info: Dictionary, local_meta: Dictionary = {}, local_version_code: int = -1) -> String:
	if is_web_platform():
		return UPDATE_KIND_NONE
	if needs_apk_update(remote_info, local_version_code):
		return UPDATE_KIND_APK
	if needs_update(remote_info, local_meta):
		return UPDATE_KIND_PCK
	return UPDATE_KIND_NONE


static func commit_downloaded_patch(tmp_file: String, remote_info: Dictionary, skip_engine_load: bool = false) -> Dictionary:
	var expected_sha := str(remote_info.get("sha256", "")).to_lower()
	if not verify_file_sha256(tmp_file, expected_sha):
		if FileAccess.file_exists(tmp_file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_file))
		return {"ok": false, "reason": "sha256_mismatch"}
	var dst := patch_path()
	var abs_tmp := ProjectSettings.globalize_path(tmp_file)
	var abs_dst := ProjectSettings.globalize_path(dst)
	if FileAccess.file_exists(dst):
		DirAccess.remove_absolute(abs_dst)
	var ren_err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	if ren_err != OK:
		return {"ok": false, "reason": "rename_failed_%d" % ren_err}
	var meta := {
		"version": str(remote_info.get("version", GameVersion.STRING)),
		"commit": str(remote_info.get("commit", "")),
		"sha256": expected_sha,
		"size": int(remote_info.get("size", 0)),
		"pck_url": str(remote_info.get("pck_url", "")),
	}
	write_local_meta(meta)
	var mounted := true
	if not skip_engine_load:
		mounted = ProjectSettings.load_resource_pack(dst, true)
	if not mounted:
		clear_patch_cache()
		return {"ok": false, "reason": "mount_failed"}
	Engine.set_meta(META_ACTIVE_SHA, expected_sha)
	Engine.set_meta(META_ACTIVE_COMMIT, str(meta["commit"]))
	Engine.set_meta(META_ACTIVE_VERSION, str(meta["version"]))
	return {"ok": true, "meta": meta}


static func commit_downloaded_apk(tmp_file: String, remote_info: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(tmp_file):
		return {"ok": false, "reason": "missing_file"}
	var expected_sha := str(remote_info.get("apk_sha256", "")).strip_edges().to_lower()
	if not expected_sha.is_empty() and not verify_file_sha256(tmp_file, expected_sha):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_file))
		return {"ok": false, "reason": "sha256_mismatch"}
	var expected_size := int(remote_info.get("apk_size", 0))
	if expected_size > 0:
		var fa := FileAccess.open(tmp_file, FileAccess.READ)
		var actual_size := fa.get_length() if fa != null else -1
		if fa != null:
			fa.close()
		if actual_size != expected_size:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_file))
			return {"ok": false, "reason": "size_mismatch"}
	var dst := apk_path()
	var abs_tmp := ProjectSettings.globalize_path(tmp_file)
	var abs_dst := ProjectSettings.globalize_path(dst)
	if FileAccess.file_exists(dst):
		DirAccess.remove_absolute(abs_dst)
	var ren_err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	if ren_err != OK:
		return {"ok": false, "reason": "rename_failed_%d" % ren_err}
	return {
		"ok": true,
		"path": dst,
		"abs_path": abs_dst,
		"version_code": int(remote_info.get("apk_version_code", 0)),
		"version_name": str(remote_info.get("apk_version_name", GameVersion.STRING)),
	}


static func trigger_apk_install(apk_file_path: String, fallback_url: String = "") -> Dictionary:
	var installer := get_apk_installer_singleton()
	if installer != null:
		if installer.has_method("canRequestPackageInstalls"):
			var allowed := bool(installer.call("canRequestPackageInstalls"))
			if not allowed:
				if installer.has_method("openUnknownSourcesSettings"):
					installer.call("openUnknownSourcesSettings")
				return {
					"ok": false,
					"mode": "native",
					"needs_permission": true,
					"reason": "unknown_sources_permission_required",
				}
		var abs_path := ProjectSettings.globalize_path(apk_file_path) if not apk_file_path.is_empty() else ""
		if not abs_path.is_empty() and installer.has_method("installApk"):
			var launched := bool(installer.call("installApk", abs_path))
			if launched:
				return {"ok": true, "mode": "native", "abs_path": abs_path}
			return {
				"ok": false,
				"mode": "native",
				"reason": "native_install_failed",
				"abs_path": abs_path,
			}
	var url := fallback_url.strip_edges()
	if not url.is_empty():
		if shell_open_handler_override.is_valid():
			shell_open_handler_override.call(url)
		else:
			OS.shell_open(url)
		return {"ok": true, "mode": "browser_fallback", "url": url}
	return {"ok": false, "mode": "none", "reason": "no_installer_or_url"}


func _ready() -> void:
	name = "HotPatcher"
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_check_http = HTTPRequest.new()
	_check_http.timeout = TIMEOUT_SEC
	_check_http.request_completed.connect(_on_version_checked)
	add_child(_check_http)

	_dl_http = HTTPRequest.new()
	_dl_http.timeout = PCK_DOWNLOAD_TIMEOUT_SEC
	_dl_http.request_completed.connect(_on_download_completed)
	add_child(_dl_http)

	_build_modal()
	if is_hot_patch_platform():
		call_deferred("check_for_update", false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if _awaiting_install_permission and _pending_kind == UPDATE_KIND_APK and not _downloaded_apk_path.is_empty():
			if FileAccess.file_exists(_downloaded_apk_path):
				var installer := get_apk_installer_singleton()
				if installer != null and installer.has_method("canRequestPackageInstalls"):
					if bool(installer.call("canRequestPackageInstalls")):
						_invoke_apk_install()


func _process(_delta: float) -> void:
	if not _downloading or _dl_http == null or _progress_bar == null:
		return
	var total := _dl_http.get_body_size()
	if total <= 0:
		total = int(_pending_info.get("apk_size" if _pending_kind == UPDATE_KIND_APK else "size", 0))
	var got := _dl_http.get_downloaded_bytes()
	if total > 0:
		var pct := clampf(float(got) / float(total) * 100.0, 0.0, 100.0)
		_progress_bar.value = pct
		if _status_label != null:
			_status_label.text = "下载中 %.1f / %.1f MB (%.0f%%)" % [
				float(got) / 1048576.0, float(total) / 1048576.0, pct
			]


func check_for_update(manual: bool = false) -> void:
	if is_web_platform():
		if manual:
			status_changed.emit("网页版刷新页面即可获取最新")
		return
	if _downloading:
		return
	_manual_check = manual
	var sep := "&" if version_url().contains("?") else "?"
	var url := "%s%st=%d" % [version_url(), sep, int(Time.get_unix_time_from_system())]
	var err := _check_http.request(url)
	if err != OK:
		if manual:
			status_changed.emit("检查更新失败，请稍后重试")


func _on_version_checked(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		if _manual_check:
			status_changed.emit("暂无法连接更新服务，已继续使用本地版")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		if _manual_check:
			status_changed.emit("更新清单格式异常")
		return
	var info := parsed as Dictionary
	var kind := resolve_update_kind(info, read_local_meta())
	if kind == UPDATE_KIND_NONE:
		if _manual_check:
			status_changed.emit("已是最新版本 (%s)" % get_active_patch_summary())
		return
	_pending_kind = kind
	_pending_info = info
	_downloaded_apk_path = ""
	_awaiting_install_permission = false
	update_available.emit(info)
	_show_update_modal(info, kind)


func _layout_dialog() -> void:
	if _panel == null:
		return
	var safe := ViewportLayout.get_safe_rect(self)
	var rect := ViewportLayout.clamped_modal_rect(safe, Vector2(560.0, 410.0), Vector2(20.0, 20.0))
	ViewportLayout.apply_rect_offsets(_panel, rect)


func _show_update_modal(info: Dictionary, kind: String = UPDATE_KIND_PCK) -> void:
	if _root == null:
		return
	if kind == UPDATE_KIND_APK:
		var ver_name := str(info.get("apk_version_name", info.get("version", GameVersion.STRING)))
		var ver_code := int(info.get("apk_version_code", 0))
		var apk_sz := int(info.get("apk_size", 0))
		var notes := str(info.get("apk_notes", "")).strip_edges()
		_title_label.text = "发现新版客户端"
		var lines: PackedStringArray = PackedStringArray()
		lines.append("发现新版客户端（含新图标/系统更新）")
		lines.append("目标版本：v%s (build %d)" % [ver_name, ver_code])
		if apk_sz > 0:
			lines.append("安装包大小：%.2f MB" % (float(apk_sz) / 1048576.0))
		if not notes.is_empty():
			lines.append(notes)
		if has_native_apk_installer():
			lines.append("下载完成后自动拉起系统安装，覆盖安装不丢存档。")
			_update_btn.text = "下载并安装"
		else:
			lines.append("点击后将打开浏览器下载新版安装包，覆盖安装不丢存档。")
			_update_btn.text = "打开浏览器下载"
		_info_label.text = "\n".join(lines)
	else:
		var ver := str(info.get("version", GameVersion.STRING))
		var commit := str(info.get("commit", ""))
		var sz_mb := float(int(info.get("size", 0))) / 1048576.0
		_title_label.text = "发现新版本"
		_info_label.text = "检测到新版本 v%s (%s)\n补丁大小：%.2f MB\n下载完成后自动重载进入新版。" % [ver, commit, sz_mb]
		_update_btn.text = "一键更新"
	_progress_bar.visible = false
	_progress_bar.value = 0.0
	_status_label.text = ""
	_update_btn.disabled = false
	_later_btn.disabled = false
	_root.visible = true


func _start_download() -> void:
	if _downloading or _pending_info.is_empty():
		return
	if _pending_kind == UPDATE_KIND_APK:
		_start_apk_update()
		return
	var pck_url := str(_pending_info.get("pck_url", ""))
	if pck_url.is_empty():
		return
	_downloading = true
	_update_btn.disabled = true
	_later_btn.disabled = true
	_progress_bar.visible = true
	_progress_bar.value = 0.0
	_status_label.text = "正在连接下载…"
	var tp := tmp_path()
	if FileAccess.file_exists(tp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tp))
	_dl_http.timeout = PCK_DOWNLOAD_TIMEOUT_SEC
	_dl_http.download_file = tp
	var sep := "&" if pck_url.contains("?") else "?"
	var url := "%s%st=%d" % [pck_url, sep, int(Time.get_unix_time_from_system())]
	var err := _dl_http.request(url)
	if err != OK:
		_downloading = false
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "启动下载失败，请稍后重试"


func _start_apk_update() -> void:
	var apk_url := str(_pending_info.get("apk_url", "")).strip_edges()
	if apk_url.is_empty():
		return
	if _awaiting_install_permission and not _downloaded_apk_path.is_empty() and FileAccess.file_exists(_downloaded_apk_path):
		_invoke_apk_install()
		return
	if not has_native_apk_installer():
		var fb := trigger_apk_install("", apk_url)
		if bool(fb.get("ok", false)):
			_status_label.text = "已打开浏览器下载新版安装包"
			status_changed.emit("已打开浏览器下载新版安装包")
		else:
			_status_label.text = "启动下载失败，请稍后重试"
		return
	_downloading = true
	_update_btn.disabled = true
	_later_btn.disabled = true
	_progress_bar.visible = true
	_progress_bar.value = 0.0
	_status_label.text = "正在连接下载…"
	var tp := apk_tmp_path()
	if FileAccess.file_exists(tp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tp))
	_dl_http.timeout = APK_DOWNLOAD_TIMEOUT_SEC
	_dl_http.download_file = tp
	var err := _dl_http.request(apk_url)
	if err != OK:
		_downloading = false
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "启动下载失败，请稍后重试"


func _invoke_apk_install() -> void:
	var apk_url := str(_pending_info.get("apk_url", "")).strip_edges()
	var res := trigger_apk_install(_downloaded_apk_path, apk_url)
	_update_btn.disabled = false
	_later_btn.disabled = false
	if bool(res.get("needs_permission", false)):
		_awaiting_install_permission = true
		_update_btn.text = "继续安装"
		_status_label.text = "请在系统设置中允许安装未知应用，返回后点击继续安装"
		status_changed.emit(_status_label.text)
		return
	_awaiting_install_permission = false
	if bool(res.get("ok", false)):
		if str(res.get("mode", "")) == "native":
			_status_label.text = "正在拉起系统安装器…"
		else:
			_status_label.text = "已打开浏览器下载新版安装包"
		status_changed.emit(_status_label.text)
	else:
		_status_label.text = "拉起安装失败，请稍后重试"
		status_changed.emit(_status_label.text)


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "下载中断（码 %d），可重试或稍后再说" % response_code
		return
	_status_label.text = "正在校验完整性…"
	if _pending_kind == UPDATE_KIND_APK:
		var apk_res := commit_downloaded_apk(apk_tmp_path(), _pending_info)
		if not bool(apk_res.get("ok", false)):
			_update_btn.disabled = false
			_later_btn.disabled = false
			_status_label.text = "安装包校验未通过（%s），未影响本地版本" % str(apk_res.get("reason", "error"))
			return
		_downloaded_apk_path = str(apk_res.get("path", apk_path()))
		_progress_bar.value = 100.0
		_invoke_apk_install()
		return
	var res := commit_downloaded_patch(tmp_path(), _pending_info, false)
	if not bool(res.get("ok", false)):
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "校验未通过（%s），未影响本地版本" % str(res.get("reason", "error"))
		return
	_progress_bar.value = 100.0
	_status_label.text = "更新完成，正在重载…"
	_root.visible = false
	if is_inside_tree():
		get_tree().paused = false
		get_tree().reload_current_scene()


func _build_modal() -> void:
	_root = Control.new()
	_root.name = "HotPatchRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.0, 0.0, 0.0, 0.55)
	_root.add_child(_dim)

	_panel = PanelContainer.new()
	_panel.name = "HotPatchDialogPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.get_color("paper")
	sb.border_color = ThemePalette.get_color("ink")
	sb.set_border_width_all(3)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	_panel.add_theme_stylebox_override("panel", sb)
	_root.add_child(_panel)
	_root.resized.connect(_layout_dialog)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_layout_dialog):
		vp.size_changed.connect(_layout_dialog)
	_layout_dialog()

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = "发现新版本"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 30)
	_title_label.add_theme_color_override("font_color", ThemePalette.get_color("ink"))
	vbox.add_child(_title_label)

	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.add_theme_font_size_override("font_size", 20)
	_info_label.add_theme_color_override("font_color", ThemePalette.get_color("ink"))
	vbox.add_child(_info_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.custom_minimum_size = Vector2(0, 24)
	_progress_bar.visible = false
	vbox.add_child(_progress_bar)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", ThemePalette.get_color("muted"))
	vbox.add_child(_status_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)

	_later_btn = Button.new()
	_later_btn.text = "稍后再说"
	_later_btn.custom_minimum_size = Vector2(0, 56)
	_later_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_later_btn.add_theme_font_size_override("font_size", 22)
	_later_btn.pressed.connect(func() -> void: _root.visible = false)
	row.add_child(_later_btn)

	_update_btn = Button.new()
	_update_btn.text = "一键更新"
	_update_btn.custom_minimum_size = Vector2(0, 56)
	_update_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_btn.add_theme_font_size_override("font_size", 22)
	_update_btn.pressed.connect(_start_download)
	row.add_child(_update_btn)
