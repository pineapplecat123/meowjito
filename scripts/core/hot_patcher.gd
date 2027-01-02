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
const PCK_DOWNLOAD_TIMEOUT_SEC := 180.0
const APK_DOWNLOAD_TIMEOUT_SEC := 180.0
## 字节停滞看门狗：下载中连续这么久没有新字节写入就中止本次尝试并续传重试。
const DOWNLOAD_STALL_SEC := 28.0
## 最多自动重试 3 次（共 4 次尝试），退避 1.0s / 2.0s / 3.5s。
const DOWNLOAD_MAX_RETRIES := 3
const DOWNLOAD_BACKOFF_SEC: Array[float] = [1.0, 2.0, 3.5]
const DOWNLOAD_MAX_REDIRECTS := 8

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
	for p in [apk_path(), apk_tmp_path(), apk_tmp_sidecar_path()]:
		if FileAccess.file_exists(p):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(p)) == OK:
				removed = true
	return removed


static func clear_patch_cache() -> bool:
	var removed := false
	for p in [patch_path(), tmp_path(), meta_path(), tmp_sidecar_path()]:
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
	if not _downloading:
		return
	_poll_download()
	if _downloading:
		_update_download_progress()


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
	if _downloading:
		# 下载进行中不接受迟到的清单响应，避免覆盖正在下载目标的 sha256/size。
		return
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
	var identity := {
		"sha256": str(_pending_info.get("sha256", "")).to_lower(),
		"url": pck_url,
		"size": int(_pending_info.get("size", 0)),
		"tag": str(_pending_info.get("commit", "")),
	}
	_begin_resumable_download(UPDATE_KIND_PCK, pck_url, identity, tmp_path(), tmp_sidecar_path(), PCK_DOWNLOAD_TIMEOUT_SEC)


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
	var identity := {
		"sha256": str(_pending_info.get("apk_sha256", "")).strip_edges().to_lower(),
		"url": apk_url,
		"size": int(_pending_info.get("apk_size", 0)),
		"tag": str(int(_pending_info.get("apk_version_code", 0))),
	}
	_begin_resumable_download(UPDATE_KIND_APK, apk_url, identity, apk_tmp_path(), apk_tmp_sidecar_path(), APK_DOWNLOAD_TIMEOUT_SEC)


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


## ---------------------------------------------------------------------------
## 断点续传下载引擎（.pck 与 .apk 共用）
##
## 实测 Godot 4.7：HTTPRequest.download_file 下载过程中会持续写入目标文件，但请求被
## 取消 / 超时 / 出错时该文件会被整个删除，无法保留已下载的部分。因此这里改用
## HTTPClient 流式读取，每收到一块就立刻追加写入 .tmp 并 flush，中途断开时磁盘上
## 已写入的字节全部保留，下次尝试发送 Range: bytes=<已有字节>- 续传。
## 另实测：服务端在响应体中途关闭连接后，HTTPClient 会一直停在 STATUS_BODY，
## 所以除单次尝试硬超时外，还用「字节停滞看门狗」发现这种半开连接。
## ---------------------------------------------------------------------------

const DL_PHASE_IDLE := "idle"
const DL_PHASE_CONNECT := "connect"
const DL_PHASE_REQUEST := "request"
const DL_PHASE_BODY := "body"
const DL_PHASE_BACKOFF := "backoff"

## 测试钩子（<0 表示使用默认值）
static var download_stall_sec_override: float = -1.0
static var download_backoff_scale_override: float = -1.0
static var download_timeout_sec_override: float = -1.0
static var skip_reload_override: bool = false
## 测试观测：每次发出的请求所携带的 Range 起始偏移（未带 Range 记为 -1）
static var debug_request_offsets: Array[int] = []
## 测试观测：最近一次下载结束原因
var last_download_failure: String = ""
var download_attempts_made: int = 0

var _dl_client: HTTPClient = null
var _dl_phase: String = DL_PHASE_IDLE
var _dl_base_url: String = ""
var _dl_current_url: String = ""
var _dl_tmp: String = ""
var _dl_sidecar: String = ""
var _dl_identity: Dictionary = {}
var _dl_expected_sha: String = ""
var _dl_expected_size: int = 0
var _dl_file: FileAccess = null
var _dl_range_start: int = 0
var _dl_attempt_written: int = 0
var _dl_response_code: int = 0
var _dl_response_len: int = -1
var _dl_response_chunked: bool = false
var _dl_total: int = 0
var _dl_redirects: int = 0
var _dl_retries_used: int = 0
var _dl_attempt_start_msec: int = 0
var _dl_last_progress_msec: int = 0
var _dl_last_progress_bytes: int = 0
var _dl_backoff_until_msec: int = 0
var _dl_timeout_sec: float = PCK_DOWNLOAD_TIMEOUT_SEC
var _dl_restart_from_zero_pending: bool = false
var _dl_range_reset_used: bool = false
var _dl_retry_note: String = ""
var _dl_last_code: int = 0


static func tmp_sidecar_path() -> String:
	return tmp_path() + ".meta"


static func apk_tmp_sidecar_path() -> String:
	return apk_tmp_path() + ".meta"


static func _remove_if_exists(path: String) -> void:
	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func file_byte_size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := int(f.get_length())
	f.close()
	return n


static func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed as Dictionary
	return {}


static func _write_json_dict(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
		f.close()


## 断点文件是否属于同一个目标版本：优先比对 sha256，没有 sha 时比对 URL + 大小 + 版本标识。
static func partial_identity_matches(saved: Dictionary, target: Dictionary) -> bool:
	if saved.is_empty():
		return false
	var t_sha := str(target.get("sha256", "")).to_lower()
	if not t_sha.is_empty():
		return str(saved.get("sha256", "")).to_lower() == t_sha
	return (
		str(saved.get("url", "")) == str(target.get("url", ""))
		and int(saved.get("size", 0)) == int(target.get("size", 0))
		and str(saved.get("tag", "")) == str(target.get("tag", ""))
	)


## 准备断点：若 .tmp 属于旧版本（sha/URL 不同）或没有记录身份，则丢弃；返回可续传的已有字节数。
static func prepare_partial_download(tmp: String, sidecar: String, identity: Dictionary) -> int:
	var saved := _read_json_dict(sidecar)
	if not partial_identity_matches(saved, identity):
		_remove_if_exists(tmp)
		_write_json_dict(sidecar, identity)
		return 0
	var sz := file_byte_size(tmp)
	var expected := int(identity.get("size", 0))
	if expected > 0 and sz > expected:
		_remove_if_exists(tmp)
		return 0
	return sz


## 解析 Content-Range: bytes <start>-<end>/<total>，失败返回空字典。
static func parse_content_range(headers: PackedStringArray) -> Dictionary:
	for h in headers:
		var line := str(h).strip_edges()
		if not line.to_lower().begins_with("content-range:"):
			continue
		var value := line.substr(line.find(":") + 1).strip_edges()
		if not value.to_lower().begins_with("bytes"):
			return {}
		value = value.substr(5).strip_edges()
		var slash := value.find("/")
		if slash < 0:
			return {}
		var range_part := value.substr(0, slash).strip_edges()
		var total_part := value.substr(slash + 1).strip_edges()
		var total := int(total_part) if total_part.is_valid_int() else -1
		if range_part == "*":
			return {"start": -1, "end": -1, "total": total}
		var dash := range_part.find("-")
		if dash < 0:
			return {}
		var s := range_part.substr(0, dash).strip_edges()
		var e := range_part.substr(dash + 1).strip_edges()
		if not s.is_valid_int():
			return {}
		return {"start": int(s), "end": int(e) if e.is_valid_int() else -1, "total": total}
	return {}


static func _header_value(headers: PackedStringArray, key: String) -> String:
	var prefix := key.to_lower() + ":"
	for h in headers:
		var line := str(h).strip_edges()
		if line.to_lower().begins_with(prefix):
			return line.substr(prefix.length()).strip_edges()
	return ""


static func split_http_url(url: String) -> Dictionary:
	var https := url.begins_with("https://")
	var http := url.begins_with("http://")
	if not https and not http:
		return {}
	var rest := url.substr(8 if https else 7)
	var slash := rest.find("/")
	var host_port := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var port := 443 if https else 80
	var host := host_port
	var colon := host_port.rfind(":")
	if colon >= 0 and not host_port.contains("]"):
		var p := host_port.substr(colon + 1)
		if p.is_valid_int():
			port = int(p)
			host = host_port.substr(0, colon)
	if host.is_empty():
		return {}
	return {"https": https, "host": host, "port": port, "path": path}


static func resolve_redirect_url(current: String, location: String) -> String:
	var loc := location.strip_edges()
	if loc.begins_with("http://") or loc.begins_with("https://"):
		return loc
	var parts := split_http_url(current)
	if parts.is_empty():
		return ""
	var origin := "%s://%s:%d" % ["https" if bool(parts["https"]) else "http", str(parts["host"]), int(parts["port"])]
	if loc.begins_with("/"):
		return origin + loc
	var base_path := str(parts["path"])
	var q := base_path.find("?")
	if q >= 0:
		base_path = base_path.substr(0, q)
	var dir := base_path.substr(0, base_path.rfind("/") + 1)
	return origin + dir + loc


func _stall_limit_msec() -> int:
	var s := download_stall_sec_override if download_stall_sec_override >= 0.0 else DOWNLOAD_STALL_SEC
	return int(s * 1000.0)


func _backoff_msec(retry_index: int) -> int:
	var scale := download_backoff_scale_override if download_backoff_scale_override >= 0.0 else 1.0
	var idx := clampi(retry_index, 0, DOWNLOAD_BACKOFF_SEC.size() - 1)
	return int(float(DOWNLOAD_BACKOFF_SEC[idx]) * scale * 1000.0)


func _dl_close_file() -> void:
	if _dl_file != null:
		_dl_file.flush()
		_dl_file.close()
		_dl_file = null


func _dl_close_client() -> void:
	if _dl_client != null:
		_dl_client.close()
		_dl_client = null


func _dl_open_append() -> bool:
	_dl_close_file()
	if FileAccess.file_exists(_dl_tmp):
		_dl_file = FileAccess.open(_dl_tmp, FileAccess.READ_WRITE)
	else:
		_dl_file = FileAccess.open(_dl_tmp, FileAccess.WRITE)
	if _dl_file == null:
		return false
	_dl_file.seek_end()
	return true


func _dl_open_truncate() -> bool:
	_dl_close_file()
	_dl_file = FileAccess.open(_dl_tmp, FileAccess.WRITE)
	return _dl_file != null


func _dl_disk_bytes() -> int:
	if _dl_file != null:
		return int(_dl_file.get_length())
	return file_byte_size(_dl_tmp)


## 开始一次 .pck / .apk 下载（共用续传、重试与看门狗逻辑）。
func _begin_resumable_download(kind: String, url: String, identity: Dictionary, tmp: String, sidecar: String, timeout_sec: float) -> void:
	_pending_kind = kind
	_dl_base_url = url
	_dl_identity = identity
	_dl_tmp = tmp
	_dl_sidecar = sidecar
	_dl_expected_sha = str(identity.get("sha256", "")).to_lower()
	_dl_expected_size = int(identity.get("size", 0))
	_dl_total = _dl_expected_size
	_dl_timeout_sec = download_timeout_sec_override if download_timeout_sec_override >= 0.0 else timeout_sec
	_dl_retries_used = 0
	_dl_range_reset_used = false
	_dl_retry_note = ""
	last_download_failure = ""
	download_attempts_made = 0
	_downloading = true
	_update_btn.disabled = true
	_later_btn.disabled = true
	_progress_bar.visible = true
	var have := prepare_partial_download(tmp, sidecar, identity)
	_progress_bar.value = 0.0
	if have > 0 and _dl_expected_size > 0 and have == _dl_expected_size:
		# 上次已完整下载但尚未提交（例如下载完即被杀进程）：直接校验，不必再请求。
		if _dl_expected_sha.is_empty() or verify_file_sha256(tmp, _dl_expected_sha):
			_progress_bar.value = 100.0
			_finish_download_success()
			return
		_remove_if_exists(tmp)
		have = 0
	if have > 0:
		_status_label.text = "发现未完成的下载，从 %.1f MB 处继续…" % (float(have) / 1048576.0)
	else:
		_status_label.text = "正在连接下载…"
	_start_download_attempt()


func _start_download_attempt() -> void:
	_dl_close_file()
	_dl_close_client()
	download_attempts_made += 1
	_dl_redirects = 0
	_dl_restart_from_zero_pending = false
	var sep := "&" if _dl_base_url.contains("?") else "?"
	_dl_current_url = "%s%st=%d" % [_dl_base_url, sep, int(Time.get_unix_time_from_system())] if _pending_kind == UPDATE_KIND_PCK else _dl_base_url
	_dl_attempt_start_msec = Time.get_ticks_msec()
	_connect_download_client(_dl_current_url)


func _connect_download_client(url: String) -> void:
	_dl_close_client()
	var parts := split_http_url(url)
	if parts.is_empty():
		_fail_download_permanently("下载链接无效，请稍后重试", "bad_url")
		return
	_dl_current_url = url
	_dl_client = HTTPClient.new()
	var tls: TLSOptions = TLSOptions.client() if bool(parts["https"]) else null
	var err := _dl_client.connect_to_host(str(parts["host"]), int(parts["port"]), tls)
	if err != OK:
		_dl_close_client()
		_on_attempt_failed("连接失败", 0, true)
		return
	_dl_phase = DL_PHASE_CONNECT
	var now := Time.get_ticks_msec()
	_dl_last_progress_msec = now
	_dl_last_progress_bytes = file_byte_size(_dl_tmp)


func _send_download_request() -> void:
	var parts := split_http_url(_dl_current_url)
	_dl_range_start = file_byte_size(_dl_tmp)
	if _dl_restart_from_zero_pending:
		_dl_range_start = 0
	var headers := PackedStringArray(["Accept-Encoding: identity", "User-Agent: meowjito-hotpatcher"])
	if _dl_range_start > 0:
		headers.append("Range: bytes=%d-" % _dl_range_start)
		debug_request_offsets.append(_dl_range_start)
	else:
		debug_request_offsets.append(-1)
	var err := _dl_client.request(HTTPClient.METHOD_GET, str(parts["path"]), headers)
	if err != OK:
		_on_attempt_failed("连接失败", 0, true)
		return
	_dl_phase = DL_PHASE_REQUEST


func _poll_download() -> void:
	if _dl_phase == DL_PHASE_IDLE:
		return
	var now := Time.get_ticks_msec()
	if _dl_phase == DL_PHASE_BACKOFF:
		if now >= _dl_backoff_until_msec:
			_start_download_attempt()
		return
	if now - _dl_attempt_start_msec > int(_dl_timeout_sec * 1000.0):
		_on_attempt_failed("下载超时", _dl_response_code, true)
		return
	if now - _dl_last_progress_msec > _stall_limit_msec():
		_on_attempt_failed("下载停滞", _dl_response_code, true)
		return
	if _dl_client == null:
		_on_attempt_failed("连接丢失", 0, true)
		return
	_dl_client.poll()
	var st := _dl_client.get_status()
	match _dl_phase:
		DL_PHASE_CONNECT:
			if st == HTTPClient.STATUS_CONNECTED:
				_dl_last_progress_msec = now
				_send_download_request()
			elif st in [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR, HTTPClient.STATUS_DISCONNECTED]:
				_on_attempt_failed("连接失败", 0, true)
		DL_PHASE_REQUEST:
			if st == HTTPClient.STATUS_BODY or (st == HTTPClient.STATUS_CONNECTED and _dl_client.has_response()):
				_handle_response_headers()
			elif st in [HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_CANT_CONNECT]:
				_on_attempt_failed("连接中断", 0, true)
		DL_PHASE_BODY:
			_read_body_chunks()
			if _dl_phase != DL_PHASE_BODY:
				return
			st = _dl_client.get_status()
			if st != HTTPClient.STATUS_BODY:
				_on_body_finished(st)


func _handle_response_headers() -> void:
	var code := _dl_client.get_response_code()
	var headers := _dl_client.get_response_headers()
	_dl_response_code = code
	_dl_last_code = code
	_dl_response_len = _dl_client.get_response_body_length()
	_dl_response_chunked = _dl_client.is_response_chunked()
	_dl_attempt_written = 0
	_dl_last_progress_msec = Time.get_ticks_msec()
	if code in [301, 302, 303, 307, 308]:
		var loc := _header_value(headers, "location")
		_dl_redirects += 1
		if loc.is_empty() or _dl_redirects > DOWNLOAD_MAX_REDIRECTS:
			_on_attempt_failed("重定向异常", code, false)
			return
		var next_url := resolve_redirect_url(_dl_current_url, loc)
		_connect_download_client(next_url)
		return
	if code == 206:
		var cr := parse_content_range(headers)
		var start := int(cr.get("start", -1))
		if cr.is_empty() or start < 0:
			_on_attempt_failed("续传响应异常", code, true)
			return
		if int(cr.get("total", -1)) > 0:
			_dl_total = int(cr["total"])
		if start == _dl_range_start:
			if not _dl_open_append():
				_fail_download_permanently("无法写入下载文件，请检查存储空间", "open_failed")
				return
		elif start == 0:
			if not _dl_open_truncate():
				_fail_download_permanently("无法写入下载文件，请检查存储空间", "open_failed")
				return
			_dl_range_start = 0
		else:
			# 服务端返回的起点与请求不一致：丢弃断点，从头下载，避免拼接出错。
			_remove_if_exists(_dl_tmp)
			_on_attempt_failed("续传位置不一致", code, true)
			return
		_dl_phase = DL_PHASE_BODY
		return
	if code == 200:
		# 服务端忽略 Range（或本就从 0 开始）：安全地从第 0 字节重写 .tmp。
		if not _dl_open_truncate():
			_fail_download_permanently("无法写入下载文件，请检查存储空间", "open_failed")
			return
		_dl_range_start = 0
		if _dl_response_len > 0:
			_dl_total = _dl_response_len
		_dl_phase = DL_PHASE_BODY
		return
	if code == 416:
		_dl_close_file()
		var have := file_byte_size(_dl_tmp)
		var complete := false
		if have > 0:
			if not _dl_expected_sha.is_empty():
				complete = verify_file_sha256(_dl_tmp, _dl_expected_sha)
			elif _dl_expected_size > 0:
				complete = have == _dl_expected_size
		if complete:
			_finish_download_success()
			return
		_remove_if_exists(_dl_tmp)
		if _dl_range_reset_used:
			_fail_download_permanently("下载中断（码 416），可重试或稍后再说", "range_416")
			return
		_dl_range_reset_used = true
		_dl_restart_from_zero_pending = false
		_on_attempt_failed("续传范围无效，重新下载", code, true, true)
		return
	if code >= 500 or code == 408 or code == 429:
		_on_attempt_failed("服务器暂时不可用", code, true)
		return
	_fail_download_permanently("下载中断（码 %d），可重试或稍后再说" % code, "http_%d" % code)


func _read_body_chunks() -> void:
	if _dl_client == null or _dl_file == null:
		return
	var budget := 0
	while _dl_client.get_status() == HTTPClient.STATUS_BODY and budget < 64:
		var chunk := _dl_client.read_response_body_chunk()
		if chunk.is_empty():
			break
		_dl_file.store_buffer(chunk)
		_dl_attempt_written += chunk.size()
		budget += 1
	if budget > 0:
		_dl_file.flush()
		_dl_last_progress_msec = Time.get_ticks_msec()


func _on_body_finished(st: int) -> void:
	_read_body_chunks_final()
	var written := _dl_attempt_written
	_dl_close_file()
	if st in [HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR]:
		_on_attempt_failed("连接中断", _dl_response_code, true)
		return
	if _dl_response_len >= 0 and written < _dl_response_len:
		_on_attempt_failed("下载不完整", _dl_response_code, true)
		return
	var have := file_byte_size(_dl_tmp)
	if _dl_expected_size > 0 and have < _dl_expected_size:
		_on_attempt_failed("下载不完整", _dl_response_code, true)
		return
	if _dl_expected_size > 0 and have > _dl_expected_size:
		_remove_if_exists(_dl_tmp)
		_on_attempt_failed("下载大小异常", _dl_response_code, true)
		return
	_finish_download_success()


func _read_body_chunks_final() -> void:
	# 结束时把仍可读的尾块写完（状态已离开 BODY 时 read 返回空，循环自然结束）。
	if _dl_client == null or _dl_file == null:
		return
	while _dl_client.get_status() == HTTPClient.STATUS_BODY:
		var chunk := _dl_client.read_response_body_chunk()
		if chunk.is_empty():
			break
		_dl_file.store_buffer(chunk)
		_dl_attempt_written += chunk.size()
	_dl_file.flush()


## 单次尝试失败：保留 .tmp 中已写入的字节，按退避时间自动重试（最多 3 次重试）。
func _on_attempt_failed(reason: String, code: int, retryable: bool, immediate: bool = false) -> void:
	_dl_close_file()
	_dl_close_client()
	_dl_last_code = code
	if not retryable or _dl_retries_used >= DOWNLOAD_MAX_RETRIES:
		var have := file_byte_size(_dl_tmp)
		var suffix := "，已保留 %.1f MB，下次可继续下载" % (float(have) / 1048576.0) if have > 0 else ""
		_fail_download_permanently("下载中断（码 %d），可重试或稍后再说%s" % [code, suffix], reason)
		return
	_dl_retries_used += 1
	_dl_retry_note = reason
	_dl_phase = DL_PHASE_BACKOFF
	var wait := 0 if immediate else _backoff_msec(_dl_retries_used - 1)
	_dl_backoff_until_msec = Time.get_ticks_msec() + wait
	var have_mb := float(file_byte_size(_dl_tmp)) / 1048576.0
	_status_label.text = "%s，%.1f 秒后从 %.1f MB 处继续（第 %d/%d 次重试）" % [
		reason, float(wait) / 1000.0, have_mb, _dl_retries_used, DOWNLOAD_MAX_RETRIES
	]
	status_changed.emit(_status_label.text)
	if immediate:
		_start_download_attempt()


func _fail_download_permanently(message: String, reason: String) -> void:
	_dl_close_file()
	_dl_close_client()
	_dl_phase = DL_PHASE_IDLE
	_downloading = false
	last_download_failure = reason
	if _update_btn != null:
		_update_btn.disabled = false
	if _later_btn != null:
		_later_btn.disabled = false
	if _status_label != null:
		_status_label.text = message
	status_changed.emit(message)


func _finish_download_success() -> void:
	_dl_close_file()
	_dl_close_client()
	_dl_phase = DL_PHASE_IDLE
	_downloading = false
	_status_label.text = "正在校验完整性…"
	if _pending_kind == UPDATE_KIND_APK:
		var apk_res := commit_downloaded_apk(apk_tmp_path(), _pending_info)
		if not bool(apk_res.get("ok", false)):
			_remove_if_exists(_dl_sidecar)
			_update_btn.disabled = false
			_later_btn.disabled = false
			_status_label.text = "安装包校验未通过（%s），未影响本地版本" % str(apk_res.get("reason", "error"))
			return
		_remove_if_exists(_dl_sidecar)
		_downloaded_apk_path = str(apk_res.get("path", apk_path()))
		_progress_bar.value = 100.0
		_invoke_apk_install()
		return
	var res := commit_downloaded_patch(tmp_path(), _pending_info, skip_reload_override)
	if not bool(res.get("ok", false)):
		_remove_if_exists(_dl_sidecar)
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "校验未通过（%s），未影响本地版本" % str(res.get("reason", "error"))
		return
	_remove_if_exists(_dl_sidecar)
	_progress_bar.value = 100.0
	_status_label.text = "更新完成，正在重载…"
	_root.visible = false
	if skip_reload_override:
		return
	if is_inside_tree():
		get_tree().paused = false
		get_tree().reload_current_scene()


func _update_download_progress() -> void:
	if _progress_bar == null:
		return
	var got := _dl_disk_bytes()
	var total := _dl_total
	if total <= 0:
		total = int(_pending_info.get("apk_size" if _pending_kind == UPDATE_KIND_APK else "size", 0))
	if total > 0:
		var pct := clampf(float(got) / float(total) * 100.0, 0.0, 100.0)
		_progress_bar.value = pct
		if _status_label != null and _dl_phase != DL_PHASE_BACKOFF:
			var prefix := "续传中" if _dl_retries_used > 0 or _dl_range_start > 0 else "下载中"
			_status_label.text = "%s %.1f / %.1f MB (%.0f%%)" % [
				prefix, float(got) / 1048576.0, float(total) / 1048576.0, pct
			]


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
