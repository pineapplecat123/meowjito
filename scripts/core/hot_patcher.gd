extends CanvasLayer
class_name HotPatcher

## Android / 移动端原生 .pck 热更引导器：
## - 启动前静态校验并挂载 user://hot_patch.pck（损坏自动清理回退内置版，永不砖机）
## - 运行时异步拉取 GitHub Pages 上的 patch/version.json（5s 超时，断网静默跳过）
## - 发现新版本后弹出 v5 纸墨风「发现新版本 · 一键更新」弹窗，下载 -> SHA256 校验 -> 原子替换 -> 挂载并重载主场景
## - Web 端自动跳过

signal status_changed(message: String)
signal update_available(info: Dictionary)

const V = preload("res://scripts/infinite_firepower/if_ui_visuals.gd")

const DEFAULT_PATCH_PATH := "user://hot_patch.pck"
const DEFAULT_TMP_PATH := "user://hot_patch.pck.tmp"
const DEFAULT_META_PATH := "user://hot_patch_meta.json"
const DEFAULT_VERSION_URL := "https://pineapplecat123.github.io/meowjito/patch/version.json"
const TIMEOUT_SEC := 5.0

const META_ACTIVE_SHA := "hot_patch_active_sha256"
const META_ACTIVE_COMMIT := "hot_patch_active_commit"
const META_ACTIVE_VERSION := "hot_patch_active_version"

## 测试覆写路径（不影响玩家正式缓存）
static var patch_path_override: String = ""
static var tmp_path_override: String = ""
static var meta_path_override: String = ""
static var version_url_override: String = ""

var _check_http: HTTPRequest
var _dl_http: HTTPRequest
var _pending_info: Dictionary = {}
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


static func version_url() -> String:
	return version_url_override if version_url_override != "" else DEFAULT_VERSION_URL


static func is_hot_patch_platform() -> bool:
	if OS.has_feature("web"):
		return false
	return OS.has_feature("android") or OS.has_feature("ios")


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
	var mp := meta_path()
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


static func clear_patch_cache() -> bool:
	var removed := false
	for p in [patch_path(), tmp_path(), meta_path()]:
		if FileAccess.file_exists(p):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(p)) == OK:
				removed = true
	for mk in [META_ACTIVE_SHA, META_ACTIVE_COMMIT, META_ACTIVE_VERSION]:
		if Engine.has_meta(mk):
			Engine.remove_meta(mk)
	return removed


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


func _ready() -> void:
	name = "HotPatcher"
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_check_http = HTTPRequest.new()
	_check_http.timeout = TIMEOUT_SEC
	_check_http.request_completed.connect(_on_version_checked)
	add_child(_check_http)

	_dl_http = HTTPRequest.new()
	_dl_http.timeout = 60.0
	_dl_http.request_completed.connect(_on_pck_downloaded)
	add_child(_dl_http)

	_build_modal()
	if is_hot_patch_platform():
		call_deferred("check_for_update", false)


func _process(_delta: float) -> void:
	if not _downloading or _dl_http == null or _progress_bar == null:
		return
	var total := _dl_http.get_body_size()
	if total <= 0:
		total = int(_pending_info.get("size", 0))
	var got := _dl_http.get_downloaded_bytes()
	if total > 0:
		var pct := clampf(float(got) / float(total) * 100.0, 0.0, 100.0)
		_progress_bar.value = pct
		if _status_label != null:
			_status_label.text = "下载中 %.1f / %.1f MB (%.0f%%)" % [
				float(got) / 1048576.0, float(total) / 1048576.0, pct
			]


func check_for_update(manual: bool = false) -> void:
	if OS.has_feature("web"):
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
	if not needs_update(info, read_local_meta()):
		if _manual_check:
			status_changed.emit("已是最新版本 (%s)" % get_active_patch_summary())
		return
	_pending_info = info
	update_available.emit(info)
	_show_update_modal(info)


func _layout_dialog() -> void:
	if _panel == null:
		return
	var safe := ViewportLayout.get_safe_rect(self)
	var rect := ViewportLayout.clamped_modal_rect(safe, Vector2(560.0, 370.0), Vector2(20.0, 20.0))
	ViewportLayout.apply_rect_offsets(_panel, rect)


func _show_update_modal(info: Dictionary) -> void:
	if _root == null:
		return
	var ver := str(info.get("version", GameVersion.STRING))
	var commit := str(info.get("commit", ""))
	var sz_mb := float(int(info.get("size", 0))) / 1048576.0
	_info_label.text = "检测到新版本 v%s (%s)\n补丁大小：%.2f MB\n下载完成后自动重载进入新版。" % [ver, commit, sz_mb]
	_progress_bar.visible = false
	_progress_bar.value = 0.0
	_status_label.text = ""
	_update_btn.disabled = false
	_update_btn.text = "一键更新"
	_later_btn.disabled = false
	_root.visible = true


func _start_download() -> void:
	if _downloading or _pending_info.is_empty():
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
	_dl_http.download_file = tp
	var sep := "&" if pck_url.contains("?") else "?"
	var url := "%s%st=%d" % [pck_url, sep, int(Time.get_unix_time_from_system())]
	var err := _dl_http.request(url)
	if err != OK:
		_downloading = false
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "启动下载失败，请稍后重试"


func _on_pck_downloaded(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_update_btn.disabled = false
		_later_btn.disabled = false
		_status_label.text = "下载中断（码 %d），可重试或稍后再说" % response_code
		return
	_status_label.text = "正在校验完整性…"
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
