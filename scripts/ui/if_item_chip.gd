extends Control
class_name IFItemChip

## Unified Infinite Firepower item visual (UI_SPEC_V1).
## CSS reference width is 390 px; the game viewport is 720 px wide.

const UI_SCALE := 720.0 / 390.0
const KINDS := ["carrier", "modifier", "burst", "hook", "host", "pointer", "empty"]
const POP_DURATION := 0.30
const PULSE_DURATION := 0.26
const ACTIVATE_FLASH_RED_END := 0.065
const ACTIVATE_FLASH_BLACK_END := 0.140
const ACTIVATE_TOTAL := 0.260
const SWEEP_DURATION := 0.38

const SHORT_NAMES := {
	"car_linear": "直线", "car_lob": "抛物", "car_ray": "射线", "car_ground": "法阵", "car_static": "悬停",
	"car_satellite": "卫星", "car_sky_drop": "天降", "car_clone": "分身", "host_self_proj": "附弹", "host_hit_enemy": "附敌",
	"host_ground": "附地", "host_cat": "附己", "host_all_projs": "广播", "host_nearby_enemies": "群附", "host_corpse": "附尸",
	"host_bounce_target": "转移", "hook_spawn": "发射", "hook_timer": "延迟", "hook_pulse": "脉冲", "hook_distance": "距离",
	"hook_hit": "命中", "hook_land": "落地", "hook_bounce": "弹跳", "hook_midpoint": "中点", "hook_kill": "击杀",
	"hook_expire": "消失", "hook_reaction": "反应", "hook_echo": "重演", "hook_proximity": "感应", "hook_relay": "中继",
	"force_attract": "引力", "force_vortex": "漩涡", "force_repel": "斥力", "kin_pinball": "加速", "kin_pierce": "穿刺",
	"kin_homing": "追踪", "kin_boomerang": "回旋", "kin_wave": "波浪", "kin_orbit": "公转", "kin_blink": "闪现",
	"kin_time_freeze": "蓄力", "kin_devour": "融合", "geo_grow": "膨胀", "geo_compress": "压缩", "geo_fan": "扇形",
	"geo_ring": "环形", "geo_cross8": "米字", "geo_spiral": "螺旋", "geo_split": "分裂", "geo_overload": "翻倍",
	"dmg_shockwave": "冲击", "dmg_trail_paint": "留痕", "dmg_chain_jump": "跳链", "dmg_tether_cut": "连线", "dmg_spawner": "弹巢",
	"dmg_drill": "钻击", "dmg_corpse_spread": "扩散", "dmg_reflect_shield": "护盾", "dmg_stun_quake": "眩晕", "dmg_pull_slam": "砸地",
	"dmg_delayed_detonate": "炸弹", "dmg_grind_field": "绞杀", "elem_fire": "灼烧", "elem_ice": "霜冻", "elem_poison": "叠毒",
	"elem_volt": "感电", "elem_oil": "浸油", "elem_acid": "破甲", "elem_heavy": "超重", "elem_charm": "魅惑",
	"elem_fragile": "脆弱", "elem_catalyze": "引爆", "meta_chaos_dice": "随机", "meta_mutate": "变异", "meta_copy_prev": "复段",
	"meta_reverse": "反转", "meta_if_hit_or_kill": "连发", "meta_loop_2x": "双倍", "meta_random_host": "随附", "meta_contagion": "传染",
	"res_fast_shake": "快摇", "cond_near_enemy": "近敌", "cond_low_hp_boost": "残血", "fin_meteor_storm": "陨石", "fin_omega_beam": "死光",
	"fin_super_nuke": "核弹", "ptr_alpha": "首张", "ptr_gamma": "尾张", "ptr_mu": "复饰", "ptr_phi": "复载",
	"ptr_omega": "整杯", "ptr_divide_3": "三份", "ptr_refresh": "浓缩", "life_nolla": "瞬爆", "life_larpa": "尾迹",
}

const LOGIC_NAMES := {
	"elem_fire": "火·灼烧",
	"elem_ice": "冰·霜冻",
	"elem_poison": "毒·叠层",
	"elem_volt": "雷·感电",
	"elem_oil": "油·浸湿",
	"elem_acid": "酸·破甲",
	"elem_charm": "魅惑",
}

static var _default_items: Dictionary = {}
static var _bold_font: FontVariation

var item: Dictionary = {}
var item_id: String = ""
var kind: String = "empty"
var display_mode: String = "slot"
var display_text: String = ""
var short_name: String = ""
var full_name: String = ""
var palette: String = "green"
var accent_color: Color = Color(1.0, 0.92, 0.55, 1.0)
## Multiplier from CSS pixels to Godot units. Set before setup() to customize.
var css_scale: float = UI_SCALE

var _bg: Control
var _mat: ShaderMaterial
var _pop_t: float = -1.0
var _pulse_t: float = -1.0
var _pulse_duration: float = PULSE_DURATION
var _sweep_t: float = -1.0
var _sweep_duration: float = SWEEP_DURATION
var _sweep_color: Color = Color.WHITE
var _pulse_tint: Color = Color(1.0, 0.92, 0.55, 1.0)
var _flash: float = 0.0
var _pulse: float = 0.0


static func create(item_or_id: Variant, mode: String = "slot", catalog: InfiniteFirepowerCatalog = null) -> IFItemChip:
	var chip := IFItemChip.new()
	chip.setup(item_or_id, mode, catalog)
	return chip


static func _defaults() -> Dictionary:
	if _default_items.is_empty() and FileAccess.file_exists(InfiniteFirepowerCatalog.ITEMS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(InfiniteFirepowerCatalog.ITEMS_PATH))
		if parsed is Dictionary:
			for entry in parsed.get("items", []):
				if entry is Dictionary:
					_default_items[str(entry.get("id", ""))] = entry
	return _default_items


static func _id_of(d: Dictionary) -> String:
	for key in ["id", "card_id", "item_id"]:
		var v: Variant = d.get(key, null)
		if v != null and not str(v).is_empty():
			return str(v)
	return ""


static func classify_item(item: Dictionary) -> String:
	if item.is_empty():
		return "empty"
	var cid := _id_of(item).to_lower()
	var cat := str(item.get("category", "")).to_lower()
	if cat.is_empty() and not cid.is_empty():
		var known: Dictionary = _defaults().get(cid, {})
		cat = str(known.get("category", "")).to_lower()
	if cat.is_empty():
		cat = str(item.get("type", item.get("kind", ""))).to_lower()

	if cid.begins_with("fin_"):
		return "burst"
	if cid.begins_with("ptr_") or cid.begins_with("meta_"):
		return "pointer"
	match cat:
		"carrier", "carriers", "载体":
			return "carrier"
		"burst", "finisher", "finishers", "ultimate", "damage_field", "damage", "爆发", "大招", "终结":
			return "burst"
		"hook", "hooks", "trigger", "triggers", "钩子", "触发":
			return "hook"
		"host", "hosts", "attach", "attachment", "宿主":
			return "host"
		"pointer", "pointers", "meta", "meta_chaos", "meta_control", "condition", "指针":
			return "pointer"
		"modifier", "modifiers", "element", "element_status", "elemental", "trajectory", "stat", "force_kinematics", "geometry_expansion", "修饰":
			return "modifier"
		"empty":
			return "empty"

	if cid.begins_with("car_"):
		return "carrier"
	if cid.begins_with("dmg_") or cid.begins_with("burst_") or cid.begins_with("ult_"):
		return "burst"
	if cid.begins_with("hook_") or cid.begins_with("trigger_"):
		return "hook"
	if cid.begins_with("host_") or cid.begins_with("attach_"):
		return "host"
	for prefix in ["elem_", "kin_", "geo_", "force_", "life_", "mod_"]:
		if cid.begins_with(prefix):
			return "modifier"
	return "empty"


static func _font() -> Font:
	if _bold_font == null:
		var base := UiFont.get_font()
		if base == null:
			return ThemeDB.fallback_font
		_bold_font = FontVariation.new()
		_bold_font.base_font = base
		_bold_font.variation_embolden = 0.65
	return _bold_font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_mat = ShaderMaterial.new()
	_mat.shader = IFUITheme.get_shader()
	IFUITheme.watch(self)
	_bg = Control.new()
	_bg.name = "ChipBackground"
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.focus_mode = Control.FOCUS_NONE
	_bg.show_behind_parent = true
	_bg.material = _mat
	add_child(_bg, false, Node.INTERNAL_MODE_FRONT)
	_bg.draw.connect(_draw_background)
	resized.connect(_on_resized)
	set_process(false)


func setup(item_or_id: Variant, mode: String = "slot", catalog: InfiniteFirepowerCatalog = null) -> void:
	_reset_animation()
	display_mode = mode if mode in ["logic", "slot", "backpack", "empty"] else "slot"
	item = {}
	var cid := ""
	if item_or_id is String or item_or_id is StringName:
		cid = str(item_or_id)
	elif item_or_id is Dictionary:
		cid = _id_of(item_or_id)

	if not cid.is_empty():
		var base: Dictionary = {}
		if catalog != null and catalog.has_item(cid):
			base = catalog.get_item(cid)
		else:
			base = _defaults().get(cid, {})
		item = base.duplicate(true)
	if item_or_id is Dictionary:
		item.merge(item_or_id, true)
	item_id = cid
	kind = "empty" if display_mode == "empty" else classify_item(item)
	# Keep the rendered type consistent with the HUD and backpack filters.
	if kind != "empty" and item_or_id is Dictionary and item_or_id.has("visual_type"):
		var supplied := str(item_or_id["visual_type"])
		if supplied == "meta":
			supplied = "pointer"
		if supplied in KINDS and supplied != "empty":
			kind = supplied
	if kind == "empty":
		item_id = ""
		item = {}

	full_name = ""
	short_name = ""
	if kind != "empty":
		full_name = str(item.get("name", item.get("display_name", cid))).strip_edges()
		if full_name.is_empty():
			full_name = cid
		if LOGIC_NAMES.has(cid):
			full_name = str(LOGIC_NAMES[cid])
		full_name = full_name.replace(" ", "")
		var explicit_short := str(item.get("short_name", ""))
		if SHORT_NAMES.has(cid):
			short_name = str(SHORT_NAMES[cid])
		elif explicit_short.length() == 2:
			short_name = explicit_short
		else:
			var clean := full_name.replace("·", "")
			short_name = clean.substr(0, 2)
			if short_name.length() < 2:
				short_name += "卡" if short_name.length() == 1 else ""
			if short_name.is_empty():
				short_name = "道具"
		display_text = full_name if display_mode == "logic" else short_name
		if display_mode == "logic" and item_or_id is Dictionary:
			var custom := str(item_or_id.get("display_text", "")).strip_edges()
			if not custom.is_empty():
				display_text = custom
	else:
		display_text = "空" if display_mode in ["slot", "empty"] else ""

	palette = _palette_for(item)
	accent_color = _theme_accent()

	tooltip_text = full_name
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := _css_height()
	var w := 28.0
	match display_mode:
		"logic":
			var fs := _css_font()
			var tw := _font().get_string_size(display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0 * fs
			var pad := 16.0
			if kind == "hook":
				pad = 19.0
			elif kind in ["host", "pointer", "empty"]:
				pad = 14.0
			w = maxf(22.0, tw + pad + 2.0)
			size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		"backpack":
			w = 66.0 if kind == "hook" else 64.0
			size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_:
			w = 28.0
			size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	custom_minimum_size = Vector2(ceilf(w * css_scale), ceilf(h * css_scale))
	if size.x <= 0.0 or size.y <= 0.0 or not is_inside_tree():
		size = custom_minimum_size
	_apply_visual_state()
	_sync_material()


func _palette_for(d: Dictionary) -> String:
	var el := str(d.get("element", "")).to_lower()
	var params: Variant = d.get("params", {})
	if el.is_empty() and params is Dictionary:
		el = str(params.get("element", "")).to_lower()
	match el:
		"fire", "burn", "burning":
			return "fire"
		"ice", "frost", "water":
			return "ice"
		"blue":
			return "blue"
		"volt", "elec", "electric", "lightning", "thunder":
			return "volt"
		"poison", "acid", "toxic":
			return "poison"
		"green", "kinetic":
			return "green"
		"gold", "oil":
			return "gold"
	var cat := str(d.get("category", ""))
	if cat == "geometry_expansion":
		return "gold"
	if cat == "element_status":
		return "ice"
	return "green"


func _css_height() -> float:
	match display_mode:
		"logic":
			return 23.0 if kind == "hook" else 22.0
		"backpack":
			return 27.0
		_:
			return 23.0


func _css_font() -> float:
	match display_mode:
		"logic":
			if kind in ["carrier", "burst"]:
				return 11.5
			if kind in ["modifier", "host"]:
				return 10.5
			return 11.0
		"backpack":
			return 12.0
		_:
			return 10.5


func base_scale() -> float:
	return float(IFUITheme.style(kind).get("scale", 1.0))


func _theme_accent() -> Color:
	if kind == "modifier":
		return Color.html(str(IFUITheme.palette(palette)[0]))
	var value: Variant = IFUITheme.style(kind)["accent"]
	return value if value is Color else Color.html(str(value))


func refresh_skin() -> void:
	accent_color = _theme_accent()
	_apply_visual_state()
	_sync_material()
	queue_redraw()


func is_animating() -> bool:
	return _pop_t >= 0.0 or _pulse_t >= 0.0 or _sweep_t >= 0.0


func play_pop_flash() -> void:
	_pop_t = 0.0
	_start_sweep(0.28, IFUITheme.motion("pop_sweep"))
	_wake()


func play_pulse(tint: Color = Color(1.0, 0.92, 0.55, 1.0)) -> void:
	_pulse_t = 0.0
	_pulse_duration = PULSE_DURATION
	_pulse_tint = tint
	_wake()


func play_hook_sweep() -> void:
	_start_sweep(SWEEP_DURATION, IFUITheme.motion("hook_sweep"))
	_pulse_t = 0.0
	_pulse_duration = 0.46
	_pulse_tint = IFUITheme.motion("gold")
	_wake()


func _start_sweep(duration: float, color: Color) -> void:
	_sweep_t = 0.0
	_sweep_duration = duration
	_sweep_color = color


func _wake() -> void:
	set_process(true)
	_apply_visual_state()


func _reset_animation() -> void:
	_pop_t = -1.0
	_pulse_t = -1.0
	_sweep_t = -1.0
	_flash = 0.0
	_pulse = 0.0


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	if _pop_t >= 0.0:
		_pop_t += dt
		if _pop_t >= POP_DURATION:
			_pop_t = -1.0
	if _pulse_t >= 0.0:
		_pulse_t += dt
		if _pulse_t >= _pulse_duration:
			_pulse_t = -1.0
	if _sweep_t >= 0.0:
		_sweep_t += dt
		if _sweep_t >= _sweep_duration:
			_sweep_t = -1.0
	_apply_visual_state()
	if not is_animating():
		set_process(false)


static func _pop_scale(d: float) -> float:
	if d < 0.10:
		var x := clampf(d / 0.10, 0.0, 1.0)
		return lerpf(0.3, 1.22, 1.0 - pow(1.0 - x, 3.0))
	if d < 0.22:
		return lerpf(1.22, 0.96, smoothstep(0.0, 1.0, (d - 0.10) / 0.12))
	if d < 0.30:
		return lerpf(0.96, 1.0, smoothstep(0.0, 1.0, (d - 0.22) / 0.08))
	return 1.0


func _apply_visual_state() -> void:
	var s := 1.0
	_flash = 0.0
	_pulse = 0.0
	if _pop_t >= 0.0:
		s = _pop_scale(_pop_t)
		_flash = 1.0 - clampf(_pop_t / POP_DURATION, 0.0, 1.0)
	if _pulse_t >= 0.0:
		if _pulse_duration > 0.30:
			if _pulse_t < 0.06:
				var x := _pulse_t / 0.06
				_pulse = 1.0 - pow(1.0 - x, 3.0)
			else:
				_pulse = 1.0 - smoothstep(0.0, 1.0, (_pulse_t - 0.06) / 0.40)
		else:
			_pulse = sin(PI * clampf(_pulse_t / _pulse_duration, 0.0, 1.0))
		var amp := 0.14 if display_mode == "logic" else 0.10
		s *= 1.0 + amp * _pulse * (0.25 if display_mode == "logic" else 0.35)
	pivot_offset = size * 0.5
	scale = Vector2.ONE * base_scale() * s
	z_index = 4 if (_pop_t >= 0.0 or _pulse_t >= 0.0) else (2 if kind == "burst" else 0)
	if _mat != null:
		_mat.set_shader_parameter("flash", _flash)
		_mat.set_shader_parameter("pulse", 0.0 if _uses_lockon_activate() else _pulse)
		_mat.set_shader_parameter("pulse_color", _pulse_tint)
		_mat.set_shader_parameter("sweep", _sweep_t / _sweep_duration if _sweep_t >= 0.0 else -1.0)
		_mat.set_shader_parameter("sweep_color", _sweep_color)
	queue_redraw()
	if _bg:
		_bg.queue_redraw()


func _unit() -> float:
	if size.y <= 0.0:
		return css_scale
	return size.y / _css_height()


func _on_resized() -> void:
	pivot_offset = size * 0.5
	_sync_material()
	queue_redraw()
	if _bg:
		_bg.queue_redraw()


func _sync_material() -> void:
	if _mat == null:
		return
	IFUITheme.apply_chip(_mat, kind, palette, display_mode == "backpack")
	_mat.set_shader_parameter("box", Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0)))
	_mat.set_shader_parameter("unit", maxf(_unit(), 0.01))
	_mat.set_shader_parameter("kind", KINDS.find(kind))
	_mat.set_shader_parameter("display_mode", 0 if display_mode == "logic" else (2 if display_mode == "backpack" else 1))
	_mat.set_shader_parameter("flash", _flash)
	_mat.set_shader_parameter("pulse", 0.0 if _uses_lockon_activate() else _pulse)
	_mat.set_shader_parameter("pulse_color", _pulse_tint)
	_mat.set_shader_parameter("sweep", _sweep_t / _sweep_duration if _sweep_t >= 0.0 else -1.0)
	_mat.set_shader_parameter("sweep_color", _sweep_color)


func _draw_background() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var margin := 20.0 * _unit()
	_bg.draw_rect(Rect2(Vector2(-margin, -margin), size + Vector2.ONE * margin * 2.0), Color.WHITE)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var u := _unit()
	var act_t := _activation_elapsed()
	var act_phase := get_activation_phase()
	if act_phase == "red" or act_phase == "black":
		_draw_activation_flash_fill(act_phase, u)
	if act_t >= 0.0:
		_draw_lockon_brackets(act_t, u)
		_draw_rect_ripple(act_t, u)
	if kind == "burst":
		_draw_burst_stars(u)
	if kind == "empty":
		return
	var icon_tex := get_icon_texture()
	if icon_tex != null:
		var pad := 0.12 if display_mode == "backpack" else 0.14
		var dst := ItemIconLibrary.icon_rect_in(_icon_bounds(u), icon_tex, pad)
		if dst.size.x > 0.0 and dst.size.y > 0.0:
			draw_texture_rect(icon_tex, dst, false)
		return
	if display_text.is_empty():
		return

	var font := _font()
	var fs := maxi(1, int(round(_css_font() * u)))
	var avail := size.x - 4.0 * u
	var offset_x := 0.0
	if kind == "hook":
		avail = size.x - size.x * 0.34
		offset_x = 2.5 * u
		if display_mode == "backpack":
			offset_x = 2.0 * u
	var text_w := font.get_string_size(display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while text_w > avail and fs > 6:
		fs -= 1
		text_w = font.get_string_size(display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x

	var st := IFUITheme.style(kind)
	var color: Color = IFUITheme._color(st["text"])
	var shadow: Color = IFUITheme._color(st["shadow"])

	var baseline := size.y * 0.5 + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	var pos := Vector2((size.x - text_w) * 0.5 + offset_x, baseline)
	if shadow.a > 0.0:
		draw_string(font, pos + Vector2(0, u), display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, shadow)
	draw_string(font, pos, display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)




func _star_points(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var waist := r * 0.26
	for i in 8:
		var a := -PI * 0.5 + float(i) * PI * 0.25
		var rr := r if i % 2 == 0 else waist
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	return pts


## Burst card: white Y2K four-point star on the left, small charcoal star
## spilling past the top-right corner.
func _draw_burst_stars(u: float) -> void:
	var big := (4.6 if display_mode != "slot" else 3.4) * u
	var left := Vector2(big + 2.0 * u, size.y * 0.5)
	if size.x > big * 7.0:
		draw_colored_polygon(_star_points(left, big), IFUITheme.palette_color("surface", IFUITheme.SURFACE))
	var small := big * 0.62
	draw_colored_polygon(_star_points(Vector2(size.x - small * 0.4, small * 0.2), small), IFUITheme.palette_color("ink", IFUITheme.INK))

func _shows_item_icon() -> bool:
	return kind != "empty" and not item_id.is_empty() and display_mode in ["slot", "backpack"]


func _uses_lockon_activate() -> bool:
	return kind != "empty" and display_mode in ["slot", "backpack"]


func _activation_elapsed() -> float:
	if _pulse_t < 0.0 or not _uses_lockon_activate():
		return -1.0
	var dur := maxf(_pulse_duration, 0.001)
	return clampf((_pulse_t / dur) * ACTIVATE_TOTAL, 0.0, ACTIVATE_TOTAL)


func get_activation_phase() -> String:
	var t := _activation_elapsed()
	if t < 0.0:
		return ""
	if t < ACTIVATE_FLASH_RED_END:
		return "red"
	if t < ACTIVATE_FLASH_BLACK_END:
		return "black"
	return "recover"


func _draw_activation_flash_fill(phase: String, u: float) -> void:
	var ink := IFUITheme.palette_color("ink", IFUITheme.INK)
	var fill := IFUITheme.palette_color("accent_primary", IFUITheme.CRIMSON) if phase == "red" else ink
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, fill, true)
	var bw := maxf(1.5, round(1.5 * u))
	draw_rect(rect, ink, false, bw, false)


func _draw_lockon_brackets(t: float, u: float) -> void:
	if t >= ACTIVATE_FLASH_BLACK_END:
		return
	var ink := IFUITheme.palette_color("ink", IFUITheme.INK)
	var red := IFUITheme.palette_color("accent_primary", IFUITheme.CRIMSON)
	var col := ink
	var gap := 1.2 * u
	if t < ACTIVATE_FLASH_RED_END:
		var snap := clampf(t / ACTIVATE_FLASH_RED_END, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - snap, 3.0)
		gap = lerpf(5.5 * u, 1.2 * u, eased)
	else:
		var fade := 1.0 - smoothstep(0.115, ACTIVATE_FLASH_BLACK_END, t) * 0.35
		col = Color(red.r, red.g, red.b, fade)
	var thick := maxf(2.0, round(1.8 * u))
	var arm := maxf(6.0, round(minf(size.x, size.y) * 0.24))
	var x0 := -gap - thick
	var y0 := -gap - thick
	var x1 := size.x + gap
	var y1 := size.y + gap
	# Top-left ⌜
	draw_rect(Rect2(Vector2(x0, y0), Vector2(arm, thick)), col, true)
	draw_rect(Rect2(Vector2(x0, y0), Vector2(thick, arm)), col, true)
	# Top-right ⌝
	draw_rect(Rect2(Vector2(x1 + thick - arm, y0), Vector2(arm, thick)), col, true)
	draw_rect(Rect2(Vector2(x1, y0), Vector2(thick, arm)), col, true)
	# Bottom-left ⌞
	draw_rect(Rect2(Vector2(x0, y1), Vector2(arm, thick)), col, true)
	draw_rect(Rect2(Vector2(x0, y1 + thick - arm), Vector2(thick, arm)), col, true)
	# Bottom-right ⌟
	draw_rect(Rect2(Vector2(x1 + thick - arm, y1), Vector2(arm, thick)), col, true)
	draw_rect(Rect2(Vector2(x1, y1 + thick - arm), Vector2(thick, arm)), col, true)


func _draw_rect_ripple(t: float, u: float) -> void:
	if t < 0.045:
		return
	var p := clampf((t - 0.045) / (ACTIVATE_TOTAL - 0.045), 0.0, 1.0)
	var expand := lerpf(1.2 * u, 9.0 * u, 1.0 - pow(1.0 - p, 2.0))
	var alpha := (1.0 - smoothstep(0.25, 1.0, p)) * 0.92
	if alpha <= 0.01:
		return
	var red := IFUITheme.palette_color("accent_primary", IFUITheme.CRIMSON)
	var col := Color(red.r, red.g, red.b, alpha)
	var rw := maxf(1.2, round(1.2 * u))
	draw_rect(Rect2(Vector2(-expand, -expand), size + Vector2.ONE * expand * 2.0), col, false, rw, false)


func _icon_bg_color() -> Color:
	var act_phase := get_activation_phase()
	if act_phase == "red":
		return IFUITheme.palette_color("accent_primary", IFUITheme.CRIMSON)
	if act_phase == "black":
		return IFUITheme.palette_color("ink", IFUITheme.INK)
	var st := IFUITheme.style(kind)
	var colors: Array = st.get("colors", [])
	if not colors.is_empty():
		var c0 := IFUITheme._color(colors[0])
		if c0.a > 0.05:
			if kind == "hook" and colors.size() > 1:
				return c0.lerp(IFUITheme._color(colors[1]), 0.5)
			return c0
	return IFUITheme.palette_color("surface", IFUITheme.SURFACE)


func get_icon_texture() -> Texture2D:
	if not _shows_item_icon():
		return null
	return ItemIconLibrary.get_icon_for_bg(item_id, _icon_bg_color())


func _icon_bounds(u: float) -> Rect2:
	if kind == "hook":
		var inset_l := size.x * 0.14
		var inset_r := size.x * 0.18
		return Rect2(Vector2(inset_l, 0.0), Vector2(maxf(size.x - inset_l - inset_r, 1.0), size.y))
	if kind == "burst" and display_mode != "slot":
		var inset_x := 3.0 * u
		return Rect2(Vector2(inset_x, 0.0), Vector2(maxf(size.x - inset_x * 2.0, 1.0), size.y))
	return Rect2(Vector2.ZERO, size)

