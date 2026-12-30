extends RefCounted
class_name ThemePalette

## 运行时色板（v5 MISSION BOARD 纸墨风）：16 个颜色槽 + 淡云透明度。
## 纯静态 API + 轻量监听列表，不需要 project.godot autoload，GUT headless 可直接使用。
## 持久化在 GameSettings 的 settings.cfg（user://settings.cfg，测试可用 GameSettings.path_override）的 [palette] 段。

const SECTION := "palette"
const KEY_CLOUD_OPACITY := "cloud_opacity"
const CLOUD_OPACITY_MIN := 0.0
const CLOUD_OPACITY_MAX := 1.0
const DEFAULT_CLOUD_OPACITY := 0.50

const COLOR_KEYS: Array[String] = [
	"paper", "surface", "ink", "muted",
	"accent_primary", "accent_secondary_1", "accent_secondary_2", "accent_secondary_2_light",
	"empty_line", "shadow", "joystick_knob",
	"ground_cross", "bullet_primary", "hit_ring", "enemy_tint", "xp_gem",
]

const DEFAULTS := {
	"paper": "#FFFFFF",
	"surface": "#FCFFFF",
	"ink": "#000000",
	"muted": "#888888",
	"accent_primary": "#FF1A38",
	"accent_secondary_1": "#888888",
	"accent_secondary_2": "#FF1A38",
	"accent_secondary_2_light": "#FFFFFF",
	"empty_line": "#888888",
	"shadow": "#888888",
	"joystick_knob": "#888888",
	"ground_cross": "#888888",
	"bullet_primary": "#90F9E4",
	"hit_ring": "#FF1A38",
	"enemy_tint": "#888888",
	"xp_gem": "#A5FF75",
}

const SLOT_NAMES := {
	"paper": "背景纸底主色",
	"surface": "卡片与面板底色",
	"ink": "主墨线与主文字",
	"muted": "次级文字与副刻度",
	"accent_primary": "主要强调色",
	"accent_secondary_1": "副强调色 1",
	"accent_secondary_2": "副强调色 2",
	"accent_secondary_2_light": "副强调色 2 浅端",
	"empty_line": "空槽虚线与占位点",
	"shadow": "1-bit 网点投影色",
	"joystick_knob": "虚拟摇杆中心色",
	"ground_cross": "地面坐标十字色",
	"bullet_primary": "默认水球主色",
	"hit_ring": "命中冲击波环色",
	"enemy_tint": "怪物阴影墨色",
	"xp_gem": "经验宝石色",
}

## 4 组：[组名, 颜色 key 列表, 是否附带淡云透明度滑条]
const GROUPS := [
	["基础色", ["paper", "surface", "ink", "muted"], false],
	["强调色", ["accent_primary", "accent_secondary_1", "accent_secondary_2", "accent_secondary_2_light"], false],
	["UI 细节", ["empty_line", "shadow", "joystick_knob"], false],
	["战斗画面", ["ground_cross", "bullet_primary", "hit_ring", "enemy_tint", "xp_gem"], true],
]

const PRESET_IDS: Array[String] = ["default", "warm_paper", "mono", "terminal"]
const PRESET_NAMES := {
	"default": "默认",
	"warm_paper": "暖纸复古",
	"mono": "复古纯黑白",
	"terminal": "深夜终端",
}

const PRESETS := {
	"default": {
		"paper": "#FFFFFF",
		"surface": "#FCFFFF",
		"ink": "#000000",
		"muted": "#888888",
		"accent_primary": "#FF1A38",
		"accent_secondary_1": "#888888",
		"accent_secondary_2": "#FF1A38",
		"accent_secondary_2_light": "#FFFFFF",
		"empty_line": "#888888",
		"shadow": "#888888",
		"joystick_knob": "#888888",
		"ground_cross": "#888888",
		"bullet_primary": "#90F9E4",
		"hit_ring": "#FF1A38",
		"enemy_tint": "#888888",
		"xp_gem": "#A5FF75",
		"cloud_opacity": 0.50,
	},
	"warm_paper": {
		"paper": "#F2EFE6", "surface": "#FCFFFF", "ink": "#2E2E2E", "muted": "#756C41",
		"accent_primary": "#D33A3D", "accent_secondary_1": "#1CA84C", "accent_secondary_2": "#CCB356", "accent_secondary_2_light": "#F1EBB1",
		"empty_line": "#BFB9A4", "shadow": "#2E2E2E", "joystick_knob": "#2E2E2E",
		"ground_cross": "#BFB9A4", "bullet_primary": "#D33A3D", "hit_ring": "#D33A3D", "enemy_tint": "#2E2E2E", "xp_gem": "#1CA84C",
		"cloud_opacity": 0.10,
	},
	"mono": {
		"paper": "#F4F3EE", "surface": "#FFFFFF", "ink": "#1A1A1A", "muted": "#666666",
		"accent_primary": "#1A1A1A", "accent_secondary_1": "#1A1A1A", "accent_secondary_2": "#1A1A1A", "accent_secondary_2_light": "#D8D6CE",
		"empty_line": "#666666", "shadow": "#1A1A1A", "joystick_knob": "#1A1A1A",
		"ground_cross": "#666666", "bullet_primary": "#333333", "hit_ring": "#333333", "enemy_tint": "#1A1A1A", "xp_gem": "#333333",
		"cloud_opacity": 0.08,
	},
	"terminal": {
		"paper": "#141917", "surface": "#1D2622", "ink": "#E6F2EA", "muted": "#A7C4B3",
		"accent_primary": "#FF5A5F", "accent_secondary_1": "#2FE076", "accent_secondary_2": "#E0C35A", "accent_secondary_2_light": "#4A4220",
		"empty_line": "#3E4F46", "shadow": "#080B09", "joystick_knob": "#E6F2EA",
		"ground_cross": "#3E4F46", "bullet_primary": "#FF5A5F", "hit_ring": "#FF5A5F", "enemy_tint": "#CFE6D8", "xp_gem": "#2FE076",
		"cloud_opacity": 0.06,
	},
}

static var _colors: Dictionary = {}
static var _cloud_opacity: float = DEFAULT_CLOUD_OPACITY
static var _loaded: bool = false
static var _loaded_path: String = ""
static var _listeners: Array[Callable] = []
## 修订号存在 Engine meta 里：类名上的 ThemePalette.reload() 会命中 Script.reload()，
## 重新加载脚本并清空静态变量；meta 不受影响，配合 _session 标记仍能在重载后 +1。
const REVISION_META := "theme_palette_revision"
static var _session: RefCounted = null
## 上一次通知时的色板快照（key -> Color），供界面把旧色映射到新色。
static var _previous: Dictionary = {}
static var _previous_derived: Dictionary = {}


static func settings_path() -> String:
	return GameSettings.config_path()


static func ensure_loaded() -> void:
	var path := settings_path()
	if _loaded and _loaded_path == path:
		return
	_loaded = true
	_loaded_path = path
	_apply_values(PRESETS["default"])
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for key in COLOR_KEYS:
		if cfg.has_section_key(SECTION, key):
			var parsed: Variant = parse_hex(str(cfg.get_value(SECTION, key, "")))
			if parsed != null:
				_colors[key] = parsed
	if cfg.has_section_key(SECTION, KEY_CLOUD_OPACITY):
		_cloud_opacity = clampf(float(cfg.get_value(SECTION, KEY_CLOUD_OPACITY, DEFAULT_CLOUD_OPACITY)), CLOUD_OPACITY_MIN, CLOUD_OPACITY_MAX)


## 强制下次访问重新从磁盘读取（测试用）。
static func reload() -> void:
	_loaded = false
	ensure_loaded()
	_bump_revision()


static func _check_session() -> void:
	if _session != null:
		return
	_session = RefCounted.new()
	if Engine.has_meta(REVISION_META):
		# 静态变量被清空过（脚本被 Script.reload() 重新加载），视为一次 reload。
		Engine.set_meta(REVISION_META, int(Engine.get_meta(REVISION_META)) + 1)


static func _bump_revision() -> void:
	_check_session()
	Engine.set_meta(REVISION_META, int(Engine.get_meta(REVISION_META, 0)) + 1)


static func revision() -> int:
	return get_revision()


## 与 revision() 相同（Cylinder 运行时接线约定的接口名）。
static func get_revision() -> int:
	_check_session()
	return int(Engine.get_meta(REVISION_META, 0))


## 上一次变更前的颜色；没有记录时返回当前颜色。
static func get_previous_color(key: String) -> Color:
	ensure_loaded()
	if _previous.has(key):
		return _previous[key]
	return get_color(key)


static func get_previous_derived(key: String, fallback: Color) -> Color:
	if _previous_derived.has(key):
		return _previous_derived[key]
	return fallback


static func remember_derived(values: Dictionary) -> void:
	_previous_derived = values.duplicate()


static func _snapshot_colors() -> Dictionary:
	var out: Dictionary = {}
	for key in COLOR_KEYS:
		out[key] = _colors.get(key, Color.html(str(DEFAULTS[key])))
	return out


static func is_color_key(key: String) -> bool:
	return DEFAULTS.has(key)


## 解析 6 位 "#RRGGBB" 或 "RRGGBB"；非法返回 null。
static func parse_hex(hex_str: String) -> Variant:
	var s := hex_str.strip_edges()
	if s.begins_with("#"):
		s = s.substr(1)
	if s.length() != 6:
		return null
	for i in s.length():
		var ch := s.unicode_at(i)
		var ok := (ch >= 48 and ch <= 57) or (ch >= 65 and ch <= 70) or (ch >= 97 and ch <= 102)
		if not ok:
			return null
	return Color.html("#" + s)


static func to_hex(c: Color) -> String:
	return "#" + c.to_html(false).to_upper()


static func get_color(key: String, fallback: Color = Color.WHITE) -> Color:
	ensure_loaded()
	if _colors.has(key):
		return _colors[key]
	return fallback


static func get_hex(key: String) -> String:
	return to_hex(get_color(key))


static func get_float(key: String) -> float:
	ensure_loaded()
	if key == KEY_CLOUD_OPACITY:
		return _cloud_opacity
	return 0.0


static func get_cloud_opacity() -> float:
	return get_float(KEY_CLOUD_OPACITY)


static func default_color(key: String) -> Color:
	return Color.html(str(DEFAULTS.get(key, "#FF00FF")))


static func set_color(key: String, color: Color, save_now: bool = true) -> void:
	ensure_loaded()
	if not is_color_key(key):
		return
	var c := Color(color.r, color.g, color.b, 1.0)
	var before := _snapshot_colors()
	_colors[key] = c
	if save_now:
		save()
	_notify(before)


static func set_hex(key: String, hex_str: String, save_now: bool = true) -> bool:
	ensure_loaded()
	if not is_color_key(key):
		return false
	var parsed: Variant = parse_hex(hex_str)
	if parsed == null:
		return false
	set_color(key, parsed, save_now)
	return true


static func set_float(key: String, value: float, save_now: bool = true) -> void:
	ensure_loaded()
	if key != KEY_CLOUD_OPACITY:
		return
	var before := _snapshot_colors()
	_cloud_opacity = clampf(value, CLOUD_OPACITY_MIN, CLOUD_OPACITY_MAX)
	if save_now:
		save()
	_notify(before)


static func apply_preset(preset_id: String, save_now: bool = true) -> void:
	ensure_loaded()
	if not PRESETS.has(preset_id):
		return
	var before := _snapshot_colors()
	_apply_values(PRESETS[preset_id])
	if save_now:
		save()
	_notify(before)


static func reset_defaults(save_now: bool = true) -> void:
	apply_preset("default", save_now)


static func current_preset_id() -> String:
	ensure_loaded()
	for pid in PRESET_IDS:
		var p: Dictionary = PRESETS[pid]
		var same := absf(float(p["cloud_opacity"]) - _cloud_opacity) < 0.005
		for key in COLOR_KEYS:
			if same and to_hex(_colors[key]) != str(p[key]).to_upper():
				same = false
		if same:
			return pid
	return ""


static func _apply_values(values: Dictionary) -> void:
	for key in COLOR_KEYS:
		_colors[key] = Color.html(str(values.get(key, DEFAULTS[key])))
	_cloud_opacity = clampf(float(values.get(KEY_CLOUD_OPACITY, DEFAULT_CLOUD_OPACITY)), CLOUD_OPACITY_MIN, CLOUD_OPACITY_MAX)


static func save() -> Error:
	ensure_loaded()
	var path := settings_path()
	var cfg := ConfigFile.new()
	# 保留文件里其它设置项。
	cfg.load(path)
	for key in COLOR_KEYS:
		cfg.set_value(SECTION, key, to_hex(_colors[key]))
	cfg.set_value(SECTION, KEY_CLOUD_OPACITY, snappedf(_cloud_opacity, 0.001))
	return cfg.save(path)


static func snapshot() -> Dictionary:
	ensure_loaded()
	var out: Dictionary = {}
	for key in COLOR_KEYS:
		out[key] = to_hex(_colors[key])
	out[KEY_CLOUD_OPACITY] = snappedf(_cloud_opacity, 0.001)
	return out


static func export_palette_text() -> String:
	ensure_loaded()
	var lines: Array[String] = ["# meowjito 配色"]
	for group in GROUPS:
		lines.append("[%s]" % str(group[0]))
		for key in group[1]:
			lines.append("%s = %s  # %s" % [key, to_hex(_colors[key]), str(SLOT_NAMES[key])])
		if bool(group[2]):
			lines.append("%s = %.2f  # 淡云叠加透明度" % [KEY_CLOUD_OPACITY, _cloud_opacity])
	lines.append("")
	lines.append(JSON.stringify(snapshot(), "  "))
	return "\n".join(lines)


## 从粘贴的文本导入配色。支持 export_palette_text() 的两种格式：
## 1) 文本中任意位置的 JSON 对象 {"paper": "#F2EFE6", ..., "cloud_opacity": 0.15}
## 2) 逐行 key = #RRGGBB / key: #RRGGBB / cloud_opacity = 0.15（忽略空行、注释、分组标题）
## 只更新文本里出现且合法的项；至少有一项合法才应用，并只通知一次。
## 返回 { "ok": bool, "applied_colors": int, "applied_cloud": bool, "error": String }。
static func import_palette_text(text: String, save_now: bool = true) -> Dictionary:
	ensure_loaded()
	var colors: Dictionary = {}
	var cloud_found := false
	var cloud_value := _cloud_opacity

	# 逐行格式
	for raw_line in text.split("\n"):
		var line := str(raw_line).strip_edges().trim_suffix("\r").strip_edges()
		if line == "" or line.begins_with("#") or line.begins_with("//") or line.begins_with("[") or line.begins_with("{") or line.begins_with("}"):
			continue
		var sep := -1
		var eq := line.find("=")
		var colon := line.find(":")
		if eq >= 0 and (colon < 0 or eq < colon):
			sep = eq
		elif colon >= 0:
			sep = colon
		if sep <= 0:
			continue
		var key := line.substr(0, sep).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_suffix(",").strip_edges().to_lower()
		var value := line.substr(sep + 1).strip_edges().trim_suffix(",").strip_edges()
		# 去掉行尾注释（颜色值本身以 # 开头，所以只认空白后的 #）。
		var hash_at := value.find(" #")
		if hash_at < 0:
			hash_at = value.find("\t#")
		if hash_at >= 0:
			value = value.substr(0, hash_at).strip_edges()
		value = value.trim_prefix("\"").trim_suffix("\"").strip_edges()
		if key == KEY_CLOUD_OPACITY:
			if value.is_valid_float():
				cloud_found = true
				cloud_value = clampf(value.to_float(), CLOUD_OPACITY_MIN, CLOUD_OPACITY_MAX)
			continue
		if is_color_key(key):
			var parsed: Variant = parse_hex(value)
			if parsed != null:
				colors[key] = parsed

	# JSON 对象（可能被其它文字包围）
	var open_at := text.find("{")
	var close_at := text.rfind("}")
	if open_at >= 0 and close_at > open_at:
		var parsed_json: Variant = JSON.parse_string(text.substr(open_at, close_at - open_at + 1))
		if parsed_json is Dictionary:
			var obj: Dictionary = parsed_json
			for k in obj:
				var key := str(k).strip_edges().to_lower()
				var v: Variant = obj[k]
				if key == KEY_CLOUD_OPACITY:
					if (v is float or v is int) or (v is String and str(v).strip_edges().is_valid_float()):
						cloud_found = true
						cloud_value = clampf(float(str(v)) if v is String else float(v), CLOUD_OPACITY_MIN, CLOUD_OPACITY_MAX)
					continue
				if is_color_key(key) and v is String:
					var parsed: Variant = parse_hex(str(v))
					if parsed != null:
						colors[key] = parsed

	if colors.is_empty() and not cloud_found:
		return {"ok": false, "applied_colors": 0, "applied_cloud": false, "error": "没有找到可用的配色：请粘贴「复制色板」导出的文本"}

	var before := _snapshot_colors()
	for key in colors:
		var c: Color = colors[key]
		_colors[key] = Color(c.r, c.g, c.b, 1.0)
	if cloud_found:
		_cloud_opacity = cloud_value
	if save_now:
		save()
	_notify(before)
	return {"ok": true, "applied_colors": colors.size(), "applied_cloud": cloud_found, "error": ""}


static func connect_changed(cb: Callable) -> void:
	subscribe(cb)


static func disconnect_changed(cb: Callable) -> void:
	unsubscribe(cb)


static func subscribe(cb: Callable) -> void:
	_prune()
	if cb.is_valid() and not _listeners.has(cb):
		_listeners.append(cb)


static func unsubscribe(cb: Callable) -> void:
	_listeners.erase(cb)
	_prune()


## 持久化的信号载体：每次色板变更都会发出 palette_changed。
class PaletteEvents extends RefCounted:
	signal palette_changed


static var _events: PaletteEvents = null


static func events() -> RefCounted:
	if _events == null:
		_events = PaletteEvents.new()
	return _events


static func listener_count() -> int:
	_prune()
	return _listeners.size()


static func _prune() -> void:
	var keep: Array[Callable] = []
	for cb in _listeners:
		if cb.is_valid():
			keep.append(cb)
	_listeners = keep


static func _notify(before: Dictionary = {}) -> void:
	if not before.is_empty():
		_previous = before
	_bump_revision()
	_prune()
	for cb in _listeners.duplicate():
		if cb.is_valid():
			cb.call()
	if _events != null:
		_events.palette_changed.emit()
