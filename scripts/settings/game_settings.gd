extends RefCounted
class_name GameSettings

## 玩家设置：单独的 ConfigFile（user://settings.cfg），不改游戏存档。
## 配色（ThemePalette）保存在同一文件的 [palette] 段；画质保存在 [video] 段。

const DEFAULT_PATH := "user://settings.cfg"
const VIDEO_SECTION := "video"
const KEY_QUALITY := "quality"
const QUALITY_REV_META := "game_settings_quality_revision"
const TARGET_MAX_FPS := 120

const QUALITY_IDS: Array[String] = ["high", "standard", "smooth"]
const QUALITY_NAMES := {
	"high": "高",
	"standard": "标准",
	"smooth": "流畅",
}
const QUALITY_HINTS := {
	"high": "原生清晰度 · 全特效与贴花预算",
	"standard": "均衡清晰与帧率（Web / 手机推荐）",
	"smooth": "优先高帧流畅 · 保留全部核心特效",
}

const QUALITY_PROFILES := {
	"high": {
		"id": "high",
		"label": "高",
		"dpr_cap": 2.0,
		"scale_3d": 1.0,
		"lod1_bullets": 40,
		"lod2_bullets": 80,
		"max_scorch_marks": 36,
		"max_blood_decals": 48,
		"max_hit_fx": 36,
		"cloud_detail": 2,
		"wire_idle_hz": 30.0,
		"max_engine_fx": 24,
		"max_vfx_draw_calls": 300,
		"max_3d_long_edge": 1280,
		"max_fps": TARGET_MAX_FPS,
	},
	"standard": {
		"id": "standard",
		"label": "标准",
		"dpr_cap": 1.5,
		"scale_3d": 0.80,
		"lod1_bullets": 28,
		"lod2_bullets": 52,
		"max_scorch_marks": 22,
		"max_blood_decals": 28,
		"max_hit_fx": 24,
		"cloud_detail": 1,
		"wire_idle_hz": 12.0,
		"max_engine_fx": 14,
		"max_vfx_draw_calls": 220,
		"max_3d_long_edge": 960,
		"max_fps": TARGET_MAX_FPS,
	},
	"smooth": {
		"id": "smooth",
		"label": "流畅",
		"dpr_cap": 1.0,
		"scale_3d": 0.65,
		"lod1_bullets": 18,
		"lod2_bullets": 32,
		"max_scorch_marks": 12,
		"max_blood_decals": 14,
		"max_hit_fx": 14,
		"cloud_detail": 0,
		"wire_idle_hz": 0.0,
		"max_engine_fx": 8,
		"max_vfx_draw_calls": 140,
		"max_3d_long_edge": 720,
		"max_fps": TARGET_MAX_FPS,
	},
}

## 测试用：换成测试路径，不碰玩家的设置。
static var path_override: String = ""
static var _quality: String = ""
static var _quality_loaded: bool = false
static var _quality_loaded_path: String = ""
static var _quality_listeners: Array[Callable] = []


static func config_path() -> String:
	return path_override if path_override != "" else DEFAULT_PATH


static func default_quality() -> String:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return "standard"
	return "high"


static func ensure_quality_loaded() -> void:
	var path := config_path()
	if _quality_loaded and _quality_loaded_path == path:
		return
	_quality_loaded = true
	_quality_loaded_path = path
	_quality = default_quality()
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK and cfg.has_section_key(VIDEO_SECTION, KEY_QUALITY):
		var saved := str(cfg.get_value(VIDEO_SECTION, KEY_QUALITY, _quality))
		if QUALITY_PROFILES.has(saved):
			_quality = saved
	_sync_web_dpr_cap()


static func reload_quality() -> void:
	_quality_loaded = false
	ensure_quality_loaded()


static func get_quality() -> String:
	ensure_quality_loaded()
	return _quality


static func get_quality_profile(id: String = "") -> Dictionary:
	ensure_quality_loaded()
	var key := id if QUALITY_PROFILES.has(id) else _quality
	return (QUALITY_PROFILES[key] as Dictionary).duplicate()


static func set_quality(id: String) -> void:
	if not QUALITY_PROFILES.has(id):
		return
	ensure_quality_loaded()
	if _quality == id:
		return
	_quality = id
	_save_quality()
	_sync_web_dpr_cap()
	_bump_quality_revision()
	_notify_quality_changed()


static func get_quality_revision() -> int:
	return int(Engine.get_meta(QUALITY_REV_META, 0))


static func connect_quality_changed(cb: Callable) -> void:
	if not _quality_listeners.has(cb):
		_quality_listeners.append(cb)


static func disconnect_quality_changed(cb: Callable) -> void:
	_quality_listeners.erase(cb)


static func _save_quality() -> void:
	var path := config_path()
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value(VIDEO_SECTION, KEY_QUALITY, _quality)
	cfg.save(path)


static func _bump_quality_revision() -> void:
	Engine.set_meta(QUALITY_REV_META, int(Engine.get_meta(QUALITY_REV_META, 0)) + 1)


static func _notify_quality_changed() -> void:
	var profile := get_quality_profile()
	var snapshot := _quality_listeners.duplicate()
	var kept: Array[Callable] = []
	for cb in snapshot:
		if cb.is_valid():
			cb.call(profile)
			kept.append(cb)
	_quality_listeners = kept


static func _sync_web_dpr_cap() -> void:
	if not OS.has_feature("web"):
		return
	var cap := float((QUALITY_PROFILES[_quality] as Dictionary).get("dpr_cap", 1.5))
	if Engine.has_singleton("JavaScriptBridge"):
		JavaScriptBridge.eval("if(window.__meowApplyDprCap){window.__meowApplyDprCap(%s);}" % str(cap), false)


static func apply_frame_rate_cap() -> void:
	# Web 端交由浏览器 requestAnimationFrame 自然跟随屏幕刷新率（60/90/120Hz）；
	# 原生端（Android/iOS/PC）统一上限 120fps，释放高刷屏流畅度。
	if OS.has_feature("web"):
		Engine.max_fps = 0
	else:
		Engine.max_fps = TARGET_MAX_FPS
