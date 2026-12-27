extends RefCounted
class_name IFUITheme

## Single source of truth for Infinite Firepower chip and HUD motion visuals.
## Change DEFAULT styles here, or call apply_skin() to update existing controls.
## Skin format: {"styles": {kind: {...}}, "palettes": {name: [...]}, "motion": {name: Color}}.

const PALETTES := {
	"fire": ["#ff8f52", "#e84e24", "#a82812", 255, 104, 54, 0.45, 0.42],
	"green": ["#3ee09e", "#159e6a", "#0c6948", 56, 218, 152, 0.42, 0.40],
	"gold": ["#f5c342", "#d48817", "#99580b", 244, 186, 56, 0.42, 0.40],
	"ice": ["#74bfff", "#367de0", "#204ea6", 108, 182, 255, 0.45, 0.42],
	"blue": ["#74bfff", "#367de0", "#204ea6", 108, 182, 255, 0.45, 0.42],
	"volt": ["#ffe066", "#d99b08", "#8f5c00", 255, 216, 72, 0.42, 0.42],
	"poison": ["#98ec58", "#44a820", "#23690c", 126, 224, 72, 0.40, 0.40],
}


const DEFAULT_STYLES := {
	"carrier": {
		"colors": [Color("#62cfff"), Color("#2588eb"), Color("#1562c4"), Color("#1562c4")],
		"accent": Color("#62cfff"), "text": Color.WHITE, "shadow": Color8(6, 28, 68, 184),
		"border": Color("#ddf5ff"), "border_width": 1.5, "radius": 5.0,
		"glow": Color(72.0 / 255.0, 190.0 / 255.0, 1.0, 0.52), "glow_radius": 8.0,
		"bag_glow_alpha": 0.48, "bag_glow_radius": 8.0, "scale": 1.0
	},
	"modifier": {
		"accent": Color("#3ee09e"), "text": Color.WHITE, "shadow": Color8(10, 12, 20, 184),
		"border": Color(0, 0, 0, 0), "border_width": 0.0, "radius": 5.0, "bag_radius": 6.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 3.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 3.0, "scale": 1.0
	},
	"burst": {
		"colors": [Color("#ffbd4a"), Color("#ff3366"), Color("#c90c4c"), Color("#6d0430")],
		"accent": Color("#ff5a7a"), "text": Color("#fffef5"), "shadow": Color8(82, 0, 24, 235),
		"border": Color("#ffe799"), "border_width": 2.0, "radius": 4.0,
		"glow": Color(1.0, 48.0 / 255.0, 108.0 / 255.0, 0.92), "glow_radius": 12.0,
		"bag_glow_alpha": 0.85, "bag_glow_radius": 11.0,
		"glow2": Color(1.0, 224.0 / 255.0, 118.0 / 255.0, 0.85), "glow2_radius": 5.0,
		"bag_glow2_alpha": 0.80, "bag_glow2_radius": 4.0, "scale": 1.07
	},
	"hook": {
		"colors": [Color(1.0, 196.0 / 255.0, 62.0 / 255.0, 0.25), Color(1.0, 174.0 / 255.0, 38.0 / 255.0, 0.94), Color("#ffe699"), Color("#ffe699")],
		"accent": Color("#ffc43e"), "text": Color("#2b1600"), "shadow": Color(0, 0, 0, 0),
		"border": Color(0, 0, 0, 0), "border_width": 0.0, "radius": 0.0,
		"glow": Color(1.0, 196.0 / 255.0, 68.0 / 255.0, 0.65), "glow_radius": 4.0,
		"bag_glow_alpha": 0.62, "bag_glow_radius": 4.0, "scale": 1.0
	},
	"host": {
		"colors": [Color(186.0 / 255.0, 122.0 / 255.0, 1.0, 0.07)],
		"accent": Color("#c58cff"), "text": Color("#e8c8ff"), "shadow": Color(0, 0, 0, 0),
		"border": Color(216.0 / 255.0, 162.0 / 255.0, 1.0, 0.92), "border_width": 1.5, "radius": 5.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"pointer": {
		"colors": [Color(76.0 / 255.0, 232.0 / 255.0, 248.0 / 255.0, 0.05)],
		"accent": Color("#74f6ff"), "text": Color("#9bf7ff"), "shadow": Color(0, 0, 0, 0),
		"border": Color(102.0 / 255.0, 238.0 / 255.0, 1.0, 0.42), "border_width": 1.0, "radius": 3.0,
		"bracket": Color("#74f6ff"),
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	},
	"empty": {
		"colors": [Color(1, 1, 1, 0.02)],
		"accent": Color(1, 1, 1, 0.20), "text": Color(1, 1, 1, 0.20), "shadow": Color(0, 0, 0, 0),
		"border": Color(1, 1, 1, 0.14), "border_width": 1.0, "radius": 5.0,
		"glow": Color(0, 0, 0, 0), "glow_radius": 1.0,
		"bag_glow_alpha": -1.0, "bag_glow_radius": 1.0, "scale": 1.0
	}
}

const DEFAULT_MOTION := {
	"gold": Color("#ffd45c"),
	"cyan": Color("#65efff"),
	"red_gold": Color("#ff6a5c"),
	"spark": Color("#fff6cc"),
	"drop": Color("#8ff5ff"),
	"drop_gold": Color("#ffe078"),
	"pulse": Color(1.0, 0.92, 0.55, 1.0),
	"burst": Color("#ff5a7a"),
	"ammo_start": Color("#ff8f5c"),
	"ammo_end": Color("#ffd166"),
	"ammo_shine": Color(1, 248.0 / 255.0, 214.0 / 255.0, 0.95),
	"badge": Color("#ffcc64"),
	"badge_border": Color("#fff6d6"),
	"badge_shadow": Color(1, 190.0 / 255.0, 70.0 / 255.0, 0.55),
	"badge_text": Color("#3a1d00"),
	"ding_flash": Color(1.0, 0.82, 0.40, 0.075),
	"title_shine": Color(1, 225.0 / 255.0, 130.0 / 255.0, 0.30),
	"ding_outline": Color(1, 0.65, 0.16, 0.55),
	"ding_text": Color("#fff7d0"),
	"ding_star": Color("#fff3ad"),
	"pop_sweep": Color(1, 1, 1, 0.85),
	"hook_sweep": Color(1.0, 252.0 / 255.0, 226.0 / 255.0, 0.98)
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

void vertex() {
	p = VERTEX;
}

float rr(vec2 q, vec2 b, float r) {
	vec2 d = abs(q) - b + vec2(r);
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r;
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
	if (kind == 1) {
		float c = skin_radius * unit;
		c = min(c, min(box.x, box.y) * 0.3);
		vec2 d = abs(q - box * 0.5) - box * 0.5;
		float rect = max(d.x, d.y);
		float cut = (d.x + d.y + c) * 0.70710678;
		return max(rect, cut);
	}
	if (kind == 3) return arrow(q);
	float r = skin_radius;
	r = min(r * unit, min(box.x, box.y) * 0.5);
	return rr(q - box * 0.5, box * 0.5, r);
}

vec4 over(vec4 dst, vec4 src) {
	float a = src.a + dst.a * (1.0 - src.a);
	vec3 rgb = (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / max(a, 0.00001);
	return vec4(rgb, a);
}

vec4 mixc(vec4 a, vec4 b, float t) {
	float al = mix(a.a, b.a, t);
	vec3 rgb = mix(a.rgb * a.a, b.rgb * b.a, t) / max(al, 0.00001);
	return vec4(rgb, al);
}

float lin(float angle) {
	float a = radians(angle);
	vec2 dir = vec2(sin(a), -cos(a));
	float len = abs(box.x * dir.x) + abs(box.y * dir.y);
	return clamp(dot(p - box * 0.5, dir) / max(len, 0.001) + 0.5, 0.0, 1.0);
}

vec4 stops(float t, float s1, float s2) {
	if (t < s1) return mixc(c0, c1, t / s1);
	return mixc(c1, c2, clamp((t - s1) / (s2 - s1), 0.0, 1.0));
}

float halo(float d, float blur) {
	float x = max(d, 0.0) / max(blur * unit, 0.001);
	return exp(-4.0 * x * x);
}

void fragment() {
	float d = shape(p);
	float aa = max(fwidth(d), 0.35);
	float inside = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
	vec4 col = vec4(0.0);
	vec4 fill = c0;
	vec4 border = vec4(0.0);
	float bw = 0.0;
	bool bag = display_mode == 2;
	border = skin_border;
	bw = skin_border_width;
	col = vec4(skin_glow.rgb, skin_glow.a * halo(d, skin_glow_radius));
	col = over(col, vec4(skin_glow2.rgb, skin_glow2.a * halo(d, skin_glow2_radius)));

	if (kind == 0) {
		fill = stops(lin(180.0), 0.58, 1.0);
	} else if (kind == 1) {
		fill = stops(lin(155.0), 0.55, 1.0);
		if (p.y < box.y * 0.45) {
			float h = mix(0.34, 0.05, clamp(p.y / (box.y * 0.45), 0.0, 1.0));
			fill = over(fill, vec4(1.0, 1.0, 1.0, h));
		}
	} else if (kind == 2) {
		float t = lin(135.0);
		if (t < 0.42) fill = mixc(c0, c1, t / 0.42);
		else if (t < 0.78) fill = mixc(c1, c2, (t - 0.42) / 0.36);
		else fill = mixc(c2, c3, (t - 0.78) / 0.22);
		vec2 center = box * vec2(0.24, 0.20);
		float far = length(box - center);
		float rt = length(p - center) / max(far * 0.52, 0.001);
		vec4 hi = mixc(vec4(1.0, 248.0 / 255.0, 186.0 / 255.0, 0.78), vec4(1.0, 142.0 / 255.0, 82.0 / 255.0, 0.0), clamp(rt, 0.0, 1.0));
		fill = over(fill, hi);
	} else if (kind == 3) {
		fill = stops(lin(90.0), 0.84, 1.0);
	} else if (kind == 4) {
		fill = c0;
	} else if (kind == 5) {
		fill = c0;
	} else {
		fill = c0;
	}

	if (kind == 0 || kind == 2) {
		float top = bw * unit;
		float inset = 1.0 - smoothstep(top, top + (kind == 2 ? 2.0 : 1.0) * unit, p.y);
		fill = over(fill, vec4(1.0, 1.0, 1.0, inset * (kind == 0 ? 0.65 : 0.85) * step(top - aa, p.y)));
	}

	if (bw > 0.0) {
		float edge = smoothstep(-bw * unit - aa * 0.5, -bw * unit + aa * 0.5, d);
		if (kind == 4 || kind == 6) {
			vec2 q = p / unit;
			vec2 b = box / unit;
			float dl = q.x;
			float dr = b.x - q.x;
			float dt = q.y;
			float db = b.y - q.y;
			float along;
			float period = kind == 4 ? 7.0 : 5.0;
			if (min(dt, db) <= min(dl, dr)) along = q.x;
			else along = q.y;
			float phase = mod(along, period);
			edge *= 1.0 - smoothstep(period * 0.58, period * 0.58 + 0.6, phase);
		}
		fill = over(fill, vec4(border.rgb, border.a * edge));
	}

	if (kind == 5) {
		vec2 q = p / unit;
		vec2 b = box / unit;
		vec2 e = min(q, b - q);
		bool h = e.x >= -0.2 && e.x <= 6.0 && e.y >= -0.2 && e.y <= 2.0;
		bool v = e.y >= -0.2 && e.y <= 6.0 && e.x >= -0.2 && e.x <= 2.0;
		if (h || v) fill = skin_bracket;
	}

	if (flash > 0.0) fill = over(fill, vec4(1.0, 0.98, 0.88, flash * 0.72));
	if (pulse > 0.0) {
		fill = over(fill, vec4(pulse_color.rgb, pulse * 0.38));
		col = over(col, vec4(pulse_color.rgb, pulse * 0.9 * halo(d, 7.0)));
	}
	if (sweep > 0.0 && sweep < 1.0) {
		// Diagonal band, 45% wide, travelling from left -60% to 120%.
		float left = mix(-0.60, 1.20, sweep);
		float skew = (p.y - box.y * 0.5) * 0.176327 / max(box.x, 0.001);
		float sx = (p.x / max(box.x, 0.001) - skew - left) / 0.45;
		float band = clamp(1.0 - abs(sx * 2.0 - 1.0), 0.0, 1.0);
		fill = over(fill, vec4(sweep_color.rgb, sweep_color.a * band));
	}

	col = over(col, vec4(fill.rgb, fill.a * inside));
	COLOR = col;
}
'''

