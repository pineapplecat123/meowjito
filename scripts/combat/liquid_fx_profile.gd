extends RefCounted
class_name LiquidFxProfile

## Data-driven visual fusion resolver for the 95 Infinite Firepower cards x BulletLiquidField.
## Loads items_95_with_rarity.json (from res://data/design/ or fallback path, or injected dict)
## and composes any bullet's active card IDs or raw liquid_fx dict into a unified visual profile:
##   - priority-weighted liquid tint + core/rim accents (elements & ultimates never washed out)
##   - soft-body scale & deformation mode
##   - splash burst style, droplet multiplier & crown ring styling
##   - special 3D/2D overlay FX tags (vortex, tether, nova, ultimate, host_ring, trigger_flash)

const DEFAULT_JSON_PATH := "res://data/design/items_95_with_rarity.json"
const FALLBACK_JSON_PATH := "/workspace/noita-demos-v3/infinite-firepower/items_95_with_rarity.json"

const DEFAULT_TINT := Color(0.50, 0.85, 1.0, 1.0)

const RARITY_ORDER := {
	"common": 0,
	"uncommon": 1,
	"rare": 2,
	"epic": 3,
	"legendary": 4,
}

const RARITY_COLORS := {
	"common": Color(0.725, 0.753, 0.784, 1.0),    # #B9C0C8
	"uncommon": Color(0.298, 0.769, 0.416, 1.0),  # #4CC46A
	"rare": Color(0.243, 0.545, 1.0, 1.0),        # #3E8BFF
	"epic": Color(0.694, 0.361, 1.0, 1.0),        # #B15CFF
	"legendary": Color(1.0, 0.690, 0.180, 1.0),   # #FFB02E
}

const STYLE_PRIORITY := {
	"glossy": 0,
	"oil": 1,
	"frosted": 2,
	"toxic": 3,
	"acid": 4,
	"boiling": 5,
	"radiant": 6,
	"plasma": 7,
	"void": 8,
}

const SPLASH_PRIORITY := {
	"none": 0,
	"droplet_splash": 1,
	"ghost_trail": 2,
	"spark_splash": 3,
	"heavy_thud": 3,
	"heart_puff": 3,
	"crack_shards": 3,
	"slick_pool": 4,
	"bubble_splash": 4,
	"fizz_splash": 4,
	"crystal_shards": 4,
	"ember_splash": 5,
	"burst_splash": 5,
	"blade_sparks": 5,
	"arc_sparks": 6,
	"laser_sparks": 6,
	"instant_flash": 6,
	"inward_suction": 7,
	"spiral_suction": 7,
	"beam_scorch": 8,
	"meteor_crater": 9,
	"mushroom_ring": 10,
}

static var _shared: LiquidFxProfile = null

var _cards: Dictionary = {} ## card_id -> Dictionary
var _loaded_path: String = ""


static func shared() -> LiquidFxProfile:
	if _shared == null:
		_shared = LiquidFxProfile.new()
		_shared.load_default()
	return _shared


static func reset_shared() -> void:
	_shared = null


func load_default() -> bool:
	if load_from_file(DEFAULT_JSON_PATH):
		return true
	if load_from_file(FALLBACK_JSON_PATH):
		return true
	return false


func load_from_file(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY and typeof(parsed) != TYPE_ARRAY:
		return false
	_loaded_path = path
	if typeof(parsed) == TYPE_DICTIONARY:
		return load_from_dict(parsed as Dictionary)
	return load_from_cards(parsed as Array)


func load_from_dict(data: Dictionary) -> bool:
	var list: Variant = data.get("items", data.get("cards", []))
	if typeof(list) != TYPE_ARRAY:
		return false
	return load_from_cards(list as Array)


func load_from_cards(list: Array) -> bool:
	_cards.clear()
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var cid := str(d.get("id", ""))
		if cid.is_empty():
			continue
		_cards[cid] = d
	return _cards.size() > 0


func card_count() -> int:
	return _cards.size()


func loaded_path() -> String:
	return _loaded_path


func has_card(card_id: String) -> bool:
	return _cards.has(card_id)


func get_card(card_id: String) -> Dictionary:
	return _cards.get(card_id, {})


func all_card_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for k in _cards.keys():
		out.append(str(k))
	out.sort()
	return out


## Duck-typed 1-line integration for bullets:
##   bullet.set_meta("liquid_fx_cards", ["car_linear", "elem_fire", "ult_meteor"])
## or:
##   bullet.set_meta("liquid_fx", {"tint_hex": "#FF6A2A", "surface_style": "boiling", ...})
static func resolve_bullet(bullet: Node) -> Dictionary:
	var base_col := DEFAULT_TINT
	if bullet != null:
		var c: Variant = bullet.get("color")
		if c is Color:
			base_col = c
		if bullet.has_meta("liquid_fx_cards"):
			var raw_cards: Variant = bullet.get_meta("liquid_fx_cards")
			if raw_cards is Array and not (raw_cards as Array).is_empty():
				return shared().resolve_cards(raw_cards as Array, base_col)
			if raw_cards is PackedStringArray and not (raw_cards as PackedStringArray).is_empty():
				var arr: Array = []
				for s in (raw_cards as PackedStringArray):
					arr.append(s)
				return shared().resolve_cards(arr, base_col)
		if bullet.has_meta("liquid_fx"):
			var raw_fx: Variant = bullet.get_meta("liquid_fx")
			if raw_fx is Dictionary and not (raw_fx as Dictionary).is_empty():
				return shared().resolve_fx_dict(raw_fx as Dictionary, base_col)
	return default_profile(base_col)


static func default_profile(base_color: Color = DEFAULT_TINT) -> Dictionary:
	return {
		"has_fx": false,
		"tint": base_color,
		"core_color": base_color.lightened(0.32),
		"rim_color": base_color.lightened(0.55),
		"surface_style": "glossy",
		"metaball_scale": 1.0,
		"splash_style": "droplet_splash",
		"opacity_mul": 1.0,
		"deform_mode": "normal",
		"special_fx": [],
		"rarity_max": "common",
		"rarity_color": RARITY_COLORS["common"],
		"splash_droplet_mul": 1.0,
		"crown_scale": 1.0,
		"crown_color": base_color,
		"card_ids": [],
	}


func resolve_fx_dict(fx: Dictionary, base_color: Color = DEFAULT_TINT) -> Dictionary:
	var tint := _parse_hex(str(fx.get("tint_hex", "")), base_color)
	var style := str(fx.get("surface_style", "glossy"))
	var mscale := clampf(float(fx.get("metaball_scale", 1.0)), 0.65, 2.35)
	var splash := str(fx.get("splash_style", "droplet_splash"))
	var rarity := str(fx.get("rarity", "common"))
	if not RARITY_COLORS.has(rarity):
		rarity = "common"
	var special: Array = []
	var raw_special: Variant = fx.get("special_fx", [])
	if raw_special is Array:
		for tag in (raw_special as Array):
			var st := str(tag)
			if not st.is_empty() and not special.has(st):
				special.append(st)
	_append_derived_special_fx(special, style, splash, str(fx.get("category", "")), rarity)
	return _finalize_profile(tint, style, mscale, splash, rarity, special, [])


func resolve_cards(card_ids: Array, base_color: Color = DEFAULT_TINT) -> Dictionary:
	if card_ids.is_empty():
		return default_profile(base_color)

	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var w_sum := 0.0

	var best_style := "glossy"
	var best_style_pri := -1
	var best_splash := "droplet_splash"
	var best_splash_pri := 0
	var best_rarity := "common"
	var best_rarity_ord := 0
	var scale_prod := 1.0
	var special: Array = []
	var resolved_ids: Array = []

	for item in card_ids:
		var cid := str(item)
		if cid.is_empty():
			continue
		var card: Dictionary = _cards.get(cid, {})
		if card.is_empty():
			continue
		resolved_ids.append(cid)
		var fx: Dictionary = card.get("liquid_fx", {})
		var cat := str(card.get("category", ""))
		var rarity := str(card.get("rarity", "common"))
		var style := str(fx.get("surface_style", "glossy"))
		var splash := str(fx.get("splash_style", "droplet_splash"))
		var mscale := float(fx.get("metaball_scale", 1.0))
		var tint := _parse_hex(str(fx.get("tint_hex", "")), base_color)

		var w := _color_weight(cat, style, rarity)
		r_sum += tint.r * w
		g_sum += tint.g * w
		b_sum += tint.b * w
		w_sum += w

		var s_pri := int(STYLE_PRIORITY.get(style, 0))
		if s_pri > best_style_pri:
			best_style_pri = s_pri
			best_style = style

		var sp_pri := int(SPLASH_PRIORITY.get(splash, 1))
		if sp_pri > best_splash_pri:
			best_splash_pri = sp_pri
			best_splash = splash

		var r_ord := int(RARITY_ORDER.get(rarity, 0))
		if r_ord > best_rarity_ord:
			best_rarity_ord = r_ord
			best_rarity = rarity

		# Compound metaball_scale softly so stacking multiple size cards feels big without blowing up.
		if absf(mscale - 1.0) > 0.001:
			if mscale > 1.0:
				scale_prod *= 1.0 + (mscale - 1.0) * 0.85
			else:
				scale_prod *= mscale

		_append_derived_special_fx(special, style, splash, cat, rarity)

	if resolved_ids.is_empty():
		return default_profile(base_color)

	var final_tint := base_color
	if w_sum > 0.0001:
		final_tint = Color(r_sum / w_sum, g_sum / w_sum, b_sum / w_sum, 1.0)

	var final_scale := clampf(scale_prod, 0.65, 2.35)
	return _finalize_profile(final_tint, best_style, final_scale, best_splash, best_rarity, special, resolved_ids)


static func _color_weight(category: String, style: String, rarity: String) -> float:
	# Highest priority: ultimates & void/blackholes, then elements, so carriers never wash out elements.
	if category == "ultimate" or rarity == "legendary":
		return 4.5
	if style == "void":
		return 4.0
	if category == "element_status" or category == "element":
		return 3.4
	if category == "damage_field" or category == "damage_modifier" or category == "damage":
		return 1.6
	if category == "meta_chaos" or category == "pointer_control" or category == "hook" or category == "lifetime_clone":
		return 1.2
	if category == "host":
		return 0.45
	return 0.75


static func _append_derived_special_fx(
	special: Array,
	style: String,
	splash: String,
	category: String,
	rarity: String
) -> void:
	if style == "void" or splash == "inward_suction" or splash == "spiral_suction":
		if not special.has("vortex"):
			special.append("vortex")
	if splash == "laser_sparks" or splash == "arc_sparks" or splash == "beam_scorch" or (style == "plasma" and (category == "damage_field" or category == "damage_modifier" or category == "element_status" or category == "ultimate")):
		if not special.has("tether"):
			special.append("tether")
	if splash == "burst_splash" or splash == "meteor_crater" or splash == "mushroom_ring" or splash == "instant_flash" or style == "radiant":
		if not special.has("nova"):
			special.append("nova")
	if rarity == "legendary" or category == "ultimate" or splash == "meteor_crater" or splash == "mushroom_ring":
		if not special.has("ultimate"):
			special.append("ultimate")
	if category == "host":
		if not special.has("host_ring"):
			special.append("host_ring")
	if category == "hook":
		if not special.has("trigger_flash"):
			special.append("trigger_flash")


static func _finalize_profile(
	tint: Color,
	style: String,
	mscale: float,
	splash: String,
	rarity: String,
	special: Array,
	card_ids: Array
) -> Dictionary:
	var core := tint.lightened(0.35)
	var rim := tint.lightened(0.55)
	var deform := "normal"

	match style:
		"void":
			core = tint.darkened(0.62)
			rim = Color(0.76, 0.46, 1.0, 1.0)
			deform = "vortex"
		"boiling":
			core = Color(1.0, 0.90, 0.45, 1.0)
			rim = tint.lightened(0.25)
			deform = "wobble"
		"frosted":
			core = Color(0.95, 0.99, 1.0, 1.0)
			rim = Color(0.62, 0.90, 1.0, 1.0)
			deform = "crystal"
		"plasma":
			core = Color(1.0, 1.0, 0.96, 1.0)
			rim = tint.lightened(0.35)
			deform = "elongated"
		"toxic", "acid":
			core = tint.lightened(0.45)
			rim = tint.darkened(0.25)
			deform = "wobble"
		"oil":
			core = tint.darkened(0.45)
			rim = Color(0.72, 0.66, 0.85, 1.0)
			deform = "normal"
		"radiant":
			core = Color(1.0, 0.98, 0.85, 1.0)
			rim = tint.lightened(0.45)
			deform = "normal"
		_:
			core = tint.lightened(0.32)
			rim = tint.lightened(0.52)
			deform = "normal"

	var opacity_mul := 0.60 if splash == "ghost_trail" else 1.0
	var droplet_mul := 1.0
	var crown_scale := 1.0
	var crown_color := tint

	match splash:
		"meteor_crater":
			droplet_mul = 1.65
			crown_scale = 2.0
			crown_color = Color(1.0, 0.52, 0.18, 1.0)
		"mushroom_ring":
			droplet_mul = 1.85
			crown_scale = 2.35
			crown_color = Color(1.0, 0.88, 0.36, 1.0)
		"beam_scorch":
			droplet_mul = 1.35
			crown_scale = 1.65
			crown_color = Color(1.0, 0.42, 0.90, 1.0)
		"burst_splash":
			droplet_mul = 1.40
			crown_scale = 1.50
		"ember_splash":
			droplet_mul = 1.25
			crown_scale = 1.25
			crown_color = Color(1.0, 0.48, 0.16, 1.0)
		"crystal_shards", "crack_shards":
			droplet_mul = 1.20
			crown_scale = 1.20
			crown_color = Color(0.84, 0.96, 1.0, 1.0)
		"arc_sparks", "laser_sparks", "spark_splash":
			droplet_mul = 1.15
			crown_scale = 1.30
		"inward_suction", "spiral_suction":
			droplet_mul = 1.10
			crown_scale = 1.45
			crown_color = Color(0.55, 0.28, 0.88, 1.0)
		"slick_pool":
			droplet_mul = 0.85
			crown_scale = 1.35
		"bubble_splash", "fizz_splash":
			droplet_mul = 1.20
			crown_scale = 1.15
		"instant_flash":
			droplet_mul = 0.70
			crown_scale = 1.60
			crown_color = Color(1.0, 1.0, 0.88, 1.0)
		"ghost_trail":
			droplet_mul = 0.65
			crown_scale = 0.90
		"none":
			droplet_mul = 0.80
			crown_scale = 0.95

	return {
		"has_fx": true,
		"tint": tint,
		"core_color": core,
		"rim_color": rim,
		"surface_style": style,
		"metaball_scale": mscale,
		"splash_style": splash,
		"opacity_mul": opacity_mul,
		"deform_mode": deform,
		"special_fx": special,
		"rarity_max": rarity,
		"rarity_color": RARITY_COLORS.get(rarity, RARITY_COLORS["common"]),
		"splash_droplet_mul": droplet_mul,
		"crown_scale": crown_scale,
		"crown_color": crown_color,
		"card_ids": card_ids,
	}


static func _parse_hex(hex_str: String, fallback: Color) -> Color:
	if hex_str.is_empty():
		return fallback
	if Color.html_is_valid(hex_str):
		return Color.html(hex_str)
	return fallback
