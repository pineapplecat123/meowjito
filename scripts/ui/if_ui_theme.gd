extends RefCounted
class_name IFUITheme

## Single source of truth for Infinite Firepower chip and HUD motion visuals.
## Change DEFAULT styles here, or call apply_skin() to update existing controls.
## Skin format: {"styles": {kind: {...}}, "palettes": {name: [...]}, "motion": {name: Color}}.

const PALETTES := {
	"fire": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"green": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"gold": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"ice": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"blue": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"volt": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
	"poison": ["#fcffff", "#fcffff", "#fcffff", 46, 46, 46, 0.0, 0.0],
}


## v5 MISSION BOARD palette.
const PAPER := Color("#f2efe6")
const SURFACE := Color("#fcffff")
const INK := Color("#2e2e2e")
const INK_SMALL := Color("#1e1e1e")
const MUTED := Color("#756c41")
const CRIMSON := Color("#d33a3d")
const TERMINAL_GREEN := Color("#1ca84c")
const GOLD := Color("#ccb356")
const PALE_STAR := Color("#f1ebb1")
const EMPTY_LINE := Color("#bfb9a4")

const DEFAULT_STYLES := {
	"carrier": {
		"colors": [Color("#2e2e2e"), Color("#2e2e2e"), Color("#2e2e2e"), Color("#2e2e2e")],
		"accent": Color("#2e2e2e"), "text": Color("#fcffff"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#2e2e2e"), "border_width": 0.0, "radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"modifier": {
		"colors": [Color("#fcffff"), Color("#fcffff"), Color("#fcffff"), Color("#fcffff")],
		"accent": Color("#2e2e2e"), "text": Color("#2e2e2e"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#2e2e2e"), "border_width": 1.2, "radius": 0.0, "bag_radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"burst": {
		"colors": [Color("#d33a3d"), Color("#d33a3d"), Color("#d33a3d"), Color("#d33a3d")],
		"accent": Color("#d33a3d"), "text": Color("#fcffff"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#2e2e2e"), "border_width": 1.5, "radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.03
	},
	"hook": {
		"colors": [Color("#f1ebb1"), Color("#ccb356"), Color("#ccb356"), Color("#ccb356")],
		"accent": Color("#ccb356"), "text": Color("#1e1e1e"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#2e2e2e"), "border_width": 1.5, "radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"host": {
		"colors": [Color(0, 0, 0, 0)],
		"accent": Color("#2e2e2e"), "text": Color("#2e2e2e"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#2e2e2e"), "border_width": 1.8, "radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"pointer": {
		"colors": [Color(0, 0, 0, 0)],
		"accent": Color("#1ca84c"), "text": Color("#2e2e2e"), "shadow": Color(0, 0, 0, 0),
		"border": Color(0, 0, 0, 0), "border_width": 0.0, "radius": 0.0,
		"bracket": Color("#1ca84c"),
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"empty": {
		"colors": [Color(0, 0, 0, 0)],
		"accent": Color("#bfb9a4"), "text": Color("#bfb9a4"), "shadow": Color(0, 0, 0, 0),
		"border": Color("#bfb9a4"), "border_width": 1.5, "radius": 0.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	}
}

const DEFAULT_MOTION := {
	"gold": Color("#ccb356"),
	"cyan": Color("#1ca84c"),
	"red_gold": Color("#d33a3d"),
	"spark": Color("#2e2e2e"),
	"drop": Color("#2e2e2e"),
	"drop_gold": Color("#ccb356"),
	"pulse": Color(0.827, 0.227, 0.239, 1.0),
	"burst": Color("#d33a3d"),
	"ammo_start": Color("#d33a3d"),
	"ammo_end": Color("#d33a3d"),
	"ammo_shine": Color(0.988, 1.0, 1.0, 0.9),
	"badge": Color("#fcffff"),
	"badge_border": Color("#2e2e2e"),
	"badge_shadow": Color(0, 0, 0, 0),
	"badge_text": Color("#2e2e2e"),
	"ding_flash": Color(0.827, 0.227, 0.239, 0.08),
	"title_shine": Color(0.8, 0.702, 0.337, 0.30),
	"ding_outline": Color(0.988, 1.0, 1.0, 0.9),
	"ding_text": Color("#d33a3d"),
	"ding_star": Color("#d33a3d"),
	"pop_sweep": Color(0.988, 1.0, 1.0, 0.85),
	"hook_sweep": Color(0.988, 1.0, 1.0, 0.9)
}

static var _skin: Dictionary = {}
static var _shader: Shader
static var _listeners: Array[WeakRef] = []


static func style(kind: String) -> Dictionary:
	var result: Dictionary = DEFAULT_STYLES.get(kind, DEFAULT_STYLES["empty"])
	var overrides: Dictionary = _skin.get("styles", {})
	if overrides.has(kind):
		result = result.duplicate()
		result.merge(overrides[kind], true)
	return result


static func palette(name: String) -> Array:
	var overrides: Dictionary = _skin.get("palettes", {})
	return overrides.get(name, PALETTES.get(name, PALETTES["green"]))


static func motion(name: String) -> Color:
	var overrides: Dictionary = _skin.get("motion", {})
	var value: Variant = overrides.get(name, DEFAULT_MOTION.get(name, Color.WHITE))
	return _color(value)


static func _color(value: Variant) -> Color:
	if value is Color:
		return value
	return Color.html(str(value))


static func apply_skin(skin: Dictionary) -> void:
	_skin = skin.duplicate(true)
	_refresh()


static func reset_skin() -> void:
	apply_skin({})


static func watch(node: Control) -> void:
	_listeners = _listeners.filter(func(w: WeakRef) -> bool: return w.get_ref() != null)
	_listeners.append(weakref(node))


static func _refresh() -> void:
	var alive: Array[WeakRef] = []
	for w in _listeners:
		var n: Object = w.get_ref()
		if n != null:
			alive.append(w)
			n.call("refresh_skin")
	_listeners = alive


static func get_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	return _shader


static func apply_chip(mat: ShaderMaterial, kind: String, palette_name: String, bag: bool) -> void:
	var st := style(kind)
	var colors: Array = st.get("colors", [Color.WHITE])
	var glow: Color = _color(st["glow"])
	if kind == "modifier":
		var pal := palette(palette_name)
		colors = [pal[0], pal[1], pal[2], pal[2]]
		glow = Color8(int(pal[3]), int(pal[4]), int(pal[5]))
		glow.a = float(pal[7] if bag else pal[6])
	for i in 4:
		mat.set_shader_parameter("c%d" % i, _color(colors[mini(i, colors.size() - 1)]))
	var radius := float(st["glow_radius"])
	if bag:
		if float(st["bag_glow_alpha"]) >= 0.0:
			glow.a = float(st["bag_glow_alpha"])
		radius = float(st["bag_glow_radius"])
	var glow2: Color = _color(st.get("glow2", Color(0, 0, 0, 0)))
	var radius2 := float(st.get("glow2_radius", 1.0))
	if bag and st.has("glow2"):
		glow2.a = float(st.get("bag_glow2_alpha", glow2.a))
		radius2 = float(st.get("bag_glow2_radius", radius2))
	mat.set_shader_parameter("skin_border", _color(st["border"]))
	mat.set_shader_parameter("skin_border_width", float(st["border_width"]))
	mat.set_shader_parameter("skin_radius", float(st.get("bag_radius", st["radius"]) if bag else st["radius"]))
	mat.set_shader_parameter("skin_glow", glow)
	mat.set_shader_parameter("skin_glow_radius", radius)
	mat.set_shader_parameter("skin_glow2", glow2)
	mat.set_shader_parameter("skin_glow2_radius", radius2)
	mat.set_shader_parameter("skin_bracket", _color(st.get("bracket", st["border"])))


const SHADER_CODE := '''shader_type canvas_item;
render_mode unshaded;

// v5 MISSION BOARD print skin: flat ink fills, crisp edges, Bayer 4x4 pixel dither.
// No smooth gradients, no soft glow.

varying vec2 p;
uniform vec2 box = vec2(32.0, 23.0);
uniform float unit = 1.0;
uniform int kind = 6;
uniform int display_mode = 1;
uniform vec4 c0 : source_color;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform vec4 glow_color : source_color;
uniform vec4 skin_border : source_color;
uniform float skin_border_width = 0.0;
uniform float skin_radius = 5.0;
uniform vec4 skin_glow : source_color;
uniform float skin_glow_radius = 1.0;
uniform vec4 skin_glow2 : source_color;
uniform float skin_glow2_radius = 1.0;
uniform vec4 skin_bracket : source_color;
uniform float flash = 0.0;
uniform float pulse = 0.0;
uniform vec4 pulse_color : source_color = vec4(1.0, 0.92, 0.55, 1.0);
uniform float sweep = -1.0;
uniform vec4 sweep_color : source_color = vec4(1.0);

const vec3 INK = vec3(0.180392, 0.180392, 0.180392);
const vec3 PAPER_WHITE = vec3(0.988235, 1.0, 1.0);
const vec3 PALE_STAR = vec3(0.945098, 0.921569, 0.694118);
const vec3 GOLD = vec3(0.8, 0.701961, 0.337255);

void vertex() {
	p = VERTEX;
}

float bayer4(vec2 cell) {
	ivec2 c = ivec2(mod(floor(cell), 4.0));
	int idx = c.x + c.y * 4;
	int m[16] = int[16](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[idx]) + 0.5) / 16.0;
}

float seg(vec2 q, vec2 a, vec2 b) {
	vec2 pa = q - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.00001), 0.0, 1.0);
	return length(pa - ba * h);
}

float arrow(vec2 q) {
	float tip = display_mode == 0 ? 0.82 : 0.80;
	float notch = display_mode == 0 ? 0.10 : 0.12;
	vec2 v0 = vec2(0.0, 0.0);
	vec2 v1 = vec2(box.x * tip, 0.0);
	vec2 v2 = vec2(box.x, box.y * 0.5);
	vec2 v3 = vec2(box.x * tip, box.y);
	vec2 v4 = vec2(0.0, box.y);
	vec2 v5 = vec2(box.x * notch, box.y * 0.5);
	float d = seg(q, v0, v1);
	d = min(d, seg(q, v1, v2));
	d = min(d, seg(q, v2, v3));
	d = min(d, seg(q, v3, v4));
	d = min(d, seg(q, v4, v5));
	d = min(d, seg(q, v5, v0));
	float yy = abs(q.y / max(box.y, 0.001) * 2.0 - 1.0);
	float left = box.x * notch * (1.0 - yy);
	float right = box.x - box.x * (1.0 - tip) * yy;
	bool inside = q.y >= 0.0 && q.y <= box.y && q.x >= left && q.x <= right;
	return inside ? -d : d;
}

float shape(vec2 q) {
	if (kind == 3) return arrow(q);
	// All other cards are plain rectangles (modifier: no octagon cuts).
	vec2 d = abs(q - box * 0.5) - box * 0.5;
	return max(d.x, d.y);
}

vec4 over(vec4 dst, vec4 src) {
	float a = src.a + dst.a * (1.0 - src.a);
	vec3 rgb = (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / max(a, 0.00001);
	return vec4(rgb, a);
}

void fragment() {
	float d = shape(p);
	float aa = max(fwidth(d), 0.35);
	// Crisp print edge: narrow transition instead of a soft halo.
	float inside = 1.0 - smoothstep(-aa * 0.35, aa * 0.35, d);
	vec4 fill = vec4(0.0);
	float bw = skin_border_width;
	vec4 border = skin_border;

	if (kind == 0) {
		fill = vec4(c0.rgb, 1.0);
	} else if (kind == 1) {
		fill = vec4(c0.rgb, 1.0);
	} else if (kind == 2) {
		fill = vec4(c1.rgb, 1.0);
	} else if (kind == 3) {
		// Bayer 4x4 pixel dither gradient: pale star (left) -> sheriff gold (tip).
		float grain = (display_mode == 0 ? 2.5 : 3.0) * unit;
		float t = clamp(p.x / max(box.x, 0.001), 0.0, 1.0);
		float dens = smoothstep(0.18, 0.96, t);
		float gold = step(bayer4(p / grain), dens);
		fill = vec4(mix(PALE_STAR, GOLD, gold), 1.0);
	} else if (kind == 4) {
		fill = vec4(c0.rgb, 0.0);
	} else if (kind == 5) {
		fill = vec4(c0.rgb, 0.0);
	} else {
		fill = vec4(c0.rgb, 0.0);
	}

	if (bw > 0.0 && kind != 5) {
		float edge = smoothstep(-bw * unit - aa * 0.35, -bw * unit + aa * 0.35, d);
		if (kind == 4 || kind == 6) {
			vec2 q = p / unit;
			vec2 b = box / unit;
			float dl = q.x;
			float dr = b.x - q.x;
			float dt = q.y;
			float db = b.y - q.y;
			float along;
			float period = kind == 4 ? 6.0 : 5.0;
			if (min(dt, db) <= min(dl, dr)) along = q.x;
			else along = q.y;
			float phase = mod(along, period);
			edge *= 1.0 - step(period * 0.55, phase);
		}
		fill = over(fill, vec4(border.rgb, border.a * edge));
	}

	if (kind == 1) {
		// Four corner L-brackets, thickened (3.6 css px, 2.8 in small slots).
		vec2 q = p / unit;
		vec2 b = box / unit;
		vec2 e = min(q, b - q);
		float lw = display_mode == 0 ? 2.8 : 3.6;
		float arm = display_mode == 0 ? 6.0 : 8.0;
		bool hl = e.y >= -0.3 && e.y <= lw && e.x >= -0.3 && e.x <= arm;
		bool vl = e.x >= -0.3 && e.x <= lw && e.y >= -0.3 && e.y <= arm;
		if ((hl || vl) && d < aa) fill = vec4(INK, 1.0);
	}

	if (kind == 5) {
		vec2 q = p / unit;
		vec2 b = box / unit;
		vec2 e = min(q, b - q);
		float lw = 2.6;
		bool h = e.x >= -0.3 && e.x <= 6.5 && e.y >= -0.3 && e.y <= lw;
		bool v = e.y >= -0.3 && e.y <= 6.5 && e.x >= -0.3 && e.x <= lw;
		if (h || v) fill = vec4(skin_bracket.rgb, 1.0);
	}

	if (kind == 3) {
		// Left charcoal node dot.
		float notch = display_mode == 0 ? 0.10 : 0.12;
		vec2 c = vec2(box.x * notch + 4.2 * unit, box.y * 0.5);
		float dd = length(p - c) - 3.0 * unit;
		float dot_in = 1.0 - smoothstep(-aa * 0.35, aa * 0.35, dd);
		fill = over(fill, vec4(INK, dot_in));
	}

	if (kind == 6) {
		float dd = length(p - box * 0.5) - 2.5 * unit;
		float dot_in = 1.0 - smoothstep(-aa * 0.35, aa * 0.35, dd);
		fill = over(fill, vec4(0.749, 0.725, 0.643, dot_in));
	}

	if (flash > 0.0) fill = over(fill, vec4(PAPER_WHITE, flash * 0.6 * fill.a));
	if (pulse > 0.0) {
		fill = over(fill, vec4(pulse_color.rgb, pulse * 0.30 * max(fill.a, 0.6)));
	}
	if (sweep > 0.0 && sweep < 1.0) {
		float left = mix(-0.60, 1.20, sweep);
		float skew = (p.y - box.y * 0.5) * 0.176327 / max(box.x, 0.001);
		float sx = (p.x / max(box.x, 0.001) - skew - left) / 0.45;
		// Stepped pixel band instead of a smooth sweep.
		float band = step(abs(sx * 2.0 - 1.0), 0.55) * step(bayer4(p / (2.0 * unit)), 0.6);
		fill = over(fill, vec4(sweep_color.rgb, sweep_color.a * band * 0.8 * inside));
	}

	COLOR = vec4(fill.rgb, fill.a * inside);
}
'''

