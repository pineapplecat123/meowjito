extends RefCounted
class_name LiquidFxProfile

## Data-driven visual fusion resolver for the 95 Infinite Firepower cards x BulletLiquidField.
## Loads items_95_with_rarity.json (from res://data/infinite_firepower/ or injected dict)
## and composes any bullet's active card IDs or raw liquid_fx dict into a unified visual profile:
##   - priority-weighted liquid tint + core/rim accents (elements & ultimates never washed out)
##   - soft-body scale & deformation mode
##   - splash burst style, droplet multiplier & crown ring styling
##   - special 3D/2D overlay FX tags (vortex, tether, nova, ultimate, host_ring, trigger_flash)

const DEFAULT_JSON_PATH := "res://data/infinite_firepower/items_95_with_rarity.json"

const DEFAULT_TINT := Color(0.50, 0.85, 1.0, 1.0)

## 15-bit orthogonal multi-effect bitmask shared with Cylinder's BulletLiquidField & IFSlotWire/VFX renderer.
const FX_FIRE: int = 1 << 0       # Body/rim: fire flame rim
const FX_POISON: int = 1 << 1     # Body/rim: poison/acid bubble rim
const FX_OIL: int = 1 << 2        # Body/rim: dark oil sheen
const FX_HEAVY: int = 1 << 3      # Body/rim: heavy thick outline
const FX_ICE: int = 1 << 4        # Close deco: frost #7AA7FF + mini ice crystals
const FX_LIGHTNING: int = 1 << 5  # Close deco: 2-segment pixel lightning arcs
const FX_CHARM: int = 1 << 6      # Close deco: magenta mini hearts
const FX_FRAGILE: int = 1 << 7    # Close deco: cross pulse highlight
const FX_ATTRACT: int = 1 << 8    # Outer field: inward dashed gravity ring
const FX_REPEL: int = 1 << 9      # Outer field: outward pulse ring
const FX_VORTEX: int = 1 << 10    # Outer field: close spiral vortex arc
const FX_PIERCE: int = 1 << 11    # Geometry: pointed spear/drill tip
const FX_HOMING: int = 1 << 12    # Geometry: directional homing tip
const FX_PRESSURE: int = 1 << 13  # Geometry: grow/compress scale + bright core
const FX_BOMB: int = 1 << 14      # Geometry: timed bomb / nuke warning ring

const CARD_FX_FLAGS := {
	"elem_fire": FX_FIRE,
	"fin_meteor_storm": FX_FIRE,
	"elem_poison": FX_POISON,
	"elem_acid": FX_POISON,
	"dmg_corpse_spread": FX_POISON,
	"elem_oil": FX_OIL,
	"elem_heavy": FX_HEAVY,
	"dmg_stun_quake": FX_HEAVY,
	"elem_ice": FX_ICE,
	"elem_volt": FX_LIGHTNING,
	"dmg_chain_jump": FX_LIGHTNING,
	"elem_charm": FX_CHARM,
	"elem_fragile": FX_FRAGILE,
	"elem_catalyze": FX_FRAGILE,
	"force_attract": FX_ATTRACT,
	"dmg_pull_slam": FX_ATTRACT,
	"kin_devour": FX_ATTRACT,
	"force_repel": FX_REPEL,
	"force_vortex": FX_VORTEX,
	"dmg_grind_field": FX_VORTEX,
	"kin_pierce": FX_PIERCE,
	"dmg_drill": FX_PIERCE,
	"kin_homing": FX_HOMING,
	"geo_grow": FX_PRESSURE,
	"geo_compress": FX_PRESSURE,
	"geo_overload": FX_PRESSURE,
	"dmg_delayed_detonate": FX_BOMB,
	"fin_super_nuke": FX_BOMB,
	"car_static": FX_BOMB,
}

## Vivid, high-contrast cocktail colors (readable on both warm paper #F2EFE6 and dark #141917).
const CARD_FX_COLORS := {
	"elem_fire": "#FF5A26",
	"fin_meteor_storm": "#FF6A2A",
	"elem_ice": "#7AA7FF",
	"elem_poison": "#24E04E",
	"elem_acid": "#8EE026",
	"elem_volt": "#F5C818",
	"dmg_chain_jump": "#F5C818",
	"elem_oil": "#14151B",
	"elem_heavy": "#7A4FD8",
	"elem_charm": "#E84CA8",
	"elem_fragile": "#F29938",
	"elem_catalyze": "#FF8F33",
	"force_attract": "#6E3BC2",
	"force_repel": "#489CE8",
	"force_vortex": "#844AD4",
	"dmg_grind_field": "#C0356B",
	"fin_omega_beam": "#FF5CE0",
	"fin_super_nuke": "#FFBF26",
	"kin_homing": "#C84BFF",
	"dmg_delayed_detonate": "#16161C",
}


static func resolve_multi_vfx(card_ids: Array) -> Dictionary:
	var flags: int = 0
	var colors: Array[Color] = []
	var seen_hex: Dictionary = {}
	for raw_cid in card_ids:
		var cid := str(raw_cid)
		if CARD_FX_FLAGS.has(cid):
			flags |= int(CARD_FX_FLAGS[cid])
		if CARD_FX_COLORS.has(cid) and colors.size() < 4:
			var hex := str(CARD_FX_COLORS[cid])
			if not seen_hex.has(hex):
				seen_hex[hex] = true
				colors.append(Color.html(hex))
	var body_mask: int = flags & 0x0F
	var deco_mask: int = (flags >> 4) & 0x0F
	var field_mask: int = (flags >> 8) & 0x07
	var shape_mask: int = (flags >> 11) & 0x0F
	var primary_col: Color = colors[0] if not colors.is_empty() else Color(0, 0, 0, 0)
	var secondary_col: Color = colors[1] if colors.size() >= 2 else primary_col
	return {
		"fx_flags": flags,
		"fx_body_mask": body_mask,
		"fx_deco_mask": deco_mask,
		"fx_field_mask": field_mask,
		"fx_shape_mask": shape_mask,
		"fx_colors": colors,
		"fx_color_primary": primary_col,
		"fx_color_secondary": secondary_col,
		"bomb_urgency": 0.0,
	}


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
	return load_from_file(DEFAULT_JSON_PATH)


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
## Compiles an entire 10-slot cup's ordered card list into one unified cup_liquid_fx profile.
## Every shot fired from this cup shares this primary liquid color, surface style, and splash style;
## changing card order or drawing a new cup produces a visibly distinct cocktail profile.
static func compile_cup(cup_card_ids: Array, cup_id: int = 0, base_color: Color = DEFAULT_TINT) -> Dictionary:
	return shared().compile_cup_profile(cup_card_ids, cup_id, base_color)


static func resolve_bullet(bullet: Node, active_cup_fx: Dictionary = {}) -> Dictionary:
	var base_col := DEFAULT_TINT
	var bullet_fx := default_profile(base_col)
	var cup_raw: Dictionary = active_cup_fx
	if bullet != null:
		var c: Variant = bullet.get("color")
		if c is Color:
			base_col = c
			bullet_fx = default_profile(base_col)
		if bullet.has_meta("cup_liquid_fx"):
			var meta_cup: Variant = bullet.get_meta("cup_liquid_fx")
			if meta_cup is Dictionary and not (meta_cup as Dictionary).is_empty():
				cup_raw = meta_cup as Dictionary
		if bullet.has_meta("liquid_fx_cards"):
			var raw_cards: Variant = bullet.get_meta("liquid_fx_cards")
			if raw_cards is Array and not (raw_cards as Array).is_empty():
				bullet_fx = shared().resolve_cards(raw_cards as Array, base_col)
			elif raw_cards is PackedStringArray and not (raw_cards as PackedStringArray).is_empty():
				var arr: Array = []
				for s in (raw_cards as PackedStringArray):
					arr.append(s)
				bullet_fx = shared().resolve_cards(arr, base_col)
		elif bullet.has_meta("liquid_fx"):
			var raw_fx: Variant = bullet.get_meta("liquid_fx")
			if raw_fx is Dictionary and not (raw_fx as Dictionary).is_empty():
				bullet_fx = shared().resolve_fx_dict(raw_fx as Dictionary, base_col)
	if not cup_raw.is_empty():
		var cup_fx := shared().normalize_cup_fx(cup_raw, base_col)
		if bool(cup_fx.get("has_fx", false)):
			return merge_with_cup(bullet_fx, cup_fx)
	return bullet_fx


func normalize_cup_fx(cup_raw: Dictionary, base_color: Color = DEFAULT_TINT) -> Dictionary:
	if cup_raw.is_empty():
		return default_profile(base_color)
	if bool(cup_raw.get("is_cup_profile", false)) and cup_raw.has("tint") and (cup_raw["tint"] is Color):
		return cup_raw
	var raw_cards: Variant = cup_raw.get("cup_card_ids", cup_raw.get("card_ids", []))
	if raw_cards is Array and not (raw_cards as Array).is_empty():
		return compile_cup_profile(raw_cards as Array, int(cup_raw.get("cup_id", 0)), base_color)
	var prof := resolve_fx_dict(cup_raw, base_color)
	prof["is_cup_profile"] = true
	prof["cup_id"] = int(cup_raw.get("cup_id", 0))
	prof["cup_signature"] = str(cup_raw.get("cup_signature", prof["tint"].to_html(false) + ":" + str(prof["surface_style"]) + ":" + str(prof["splash_style"])))
	prof["tint_hex"] = "#" + (prof["tint"] as Color).to_html(false)
	return prof


func compile_cup_profile(cup_card_ids: Array, cup_id: int = 0, base_color: Color = DEFAULT_TINT) -> Dictionary:
	if cup_card_ids.is_empty():
		var empty_p := default_profile(base_color)
		empty_p["is_cup_profile"] = true
		empty_p["cup_id"] = cup_id
		empty_p["cup_signature"] = ""
		empty_p["cup_card_ids"] = []
		empty_p["tint_hex"] = "#" + base_color.to_html(false)
		empty_p["accent_color"] = base_color.lightened(0.35)
		return empty_p

	var resolved_entries: Array = []
	var resolved_ids: Array = []
	for item in cup_card_ids:
		var cid := str(item)
		if cid.is_empty():
			continue
		var card: Dictionary = _cards.get(cid, {})
		if card.is_empty():
			continue
		resolved_ids.append(cid)
		resolved_entries.append({"id": cid, "card": card})

	if resolved_entries.is_empty():
		var fallback_p := default_profile(base_color)
		fallback_p["is_cup_profile"] = true
		fallback_p["cup_id"] = cup_id
		fallback_p["cup_signature"] = ""
		fallback_p["cup_card_ids"] = []
		fallback_p["tint_hex"] = "#" + base_color.to_html(false)
		fallback_p["accent_color"] = base_color.lightened(0.35)
		return fallback_p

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
	var scale_log_sum := 0.0
	var scale_w_sum := 0.0
	var special: Array = []
	var dom_color := base_color
	var dom_weight := -1.0
	var weighted_colors: Array = []

	var n := resolved_entries.size()
	for idx in n:
		var entry: Dictionary = resolved_entries[idx]
		var card: Dictionary = entry["card"]
		var fx: Dictionary = card.get("liquid_fx", {})
		var cat := str(card.get("category", ""))
		var rarity := str(card.get("rarity", "common"))
		var style := str(fx.get("surface_style", "glossy"))
		var splash := str(fx.get("splash_style", "droplet_splash"))
		var mscale := clampf(float(fx.get("metaball_scale", 1.0)), 0.65, 2.35)
		var tint := _parse_hex(str(fx.get("tint_hex", "")), base_color)

		# Slot order matters: later finishing slots carry slightly higher flavor weight.
		var t_pos := float(idx) / maxf(1.0, float(n - 1)) if n > 1 else 0.5
		var order_w := lerpf(0.75, 1.35, t_pos)
		var w := _color_weight(cat, style, rarity) * order_w
		r_sum += tint.r * w
		g_sum += tint.g * w
		b_sum += tint.b * w
		w_sum += w
		weighted_colors.append({"col": tint, "w": w})
		if w > dom_weight:
			dom_weight = w
			dom_color = tint

		var s_pri := int(STYLE_PRIORITY.get(style, 0))
		if s_pri > best_style_pri or (s_pri == best_style_pri and idx == n - 1):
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

		scale_log_sum += log(maxf(mscale, 0.2)) * order_w
		scale_w_sum += order_w
		_append_derived_special_fx(special, style, splash, cat, rarity)

	var final_tint := Color(r_sum / w_sum, g_sum / w_sum, b_sum / w_sum, 1.0) if w_sum > 0.0001 else base_color
	# Keep mixed cocktails vibrant rather than muddy grey-brown when opposite hues mix.
	if final_tint.s < 0.36 and dom_color.s >= 0.42:
		final_tint = final_tint.lerp(dom_color, 0.38)

	# Pick secondary accent color from the strongest ingredient with a distinct hue.
	var accent_col := final_tint.lightened(0.45)
	var best_accent_score := -1.0
	for wc in weighted_colors:
		var c2: Color = wc["col"]
		var w2: float = float(wc["w"])
		var dh := absf(c2.h - final_tint.h)
		if dh > 0.5:
			dh = 1.0 - dh
		var score := w2 * (0.25 + dh * 2.5) * (0.3 + c2.s)
		if dh >= 0.06 and score > best_accent_score:
			best_accent_score = score
			accent_col = c2

	var cup_scale := clampf(exp(scale_log_sum / maxf(scale_w_sum, 0.001)), 0.85, 1.65)
	var prof := _finalize_profile(final_tint, best_style, cup_scale, best_splash, best_rarity, special, resolved_ids)
	prof["rim_color"] = (prof["rim_color"] as Color).lerp(accent_col.lightened(0.25), 0.45)
	prof["accent_color"] = accent_col
	prof["is_cup_profile"] = true
	prof["cup_id"] = cup_id
	var sig_parts := PackedStringArray()
	for cid in resolved_ids:
		sig_parts.append(str(cid))
	prof["cup_signature"] = ",".join(sig_parts)
	prof["cup_card_ids"] = resolved_ids
	prof["tint_hex"] = "#" + final_tint.to_html(false)
	return prof


## Unifies a bullet's per-segment profile into the active cup's cocktail identity.
## Same cup -> unified liquid color, surface style, and splash style across every shot.
static func merge_with_cup(bullet_fx: Dictionary, cup_fx: Dictionary) -> Dictionary:
	if cup_fx.is_empty() or not bool(cup_fx.get("has_fx", false)):
		return bullet_fx
	var cup_tint: Color = cup_fx.get("tint", DEFAULT_TINT)
	var b_has := bool(bullet_fx.get("has_fx", false))
	var b_tint: Color = bullet_fx.get("tint", cup_tint)
	var unified_tint := cup_tint.lerp(b_tint, 0.14) if b_has else cup_tint
	var unified_style := str(cup_fx.get("surface_style", "glossy"))
	var unified_splash := str(cup_fx.get("splash_style", "droplet_splash"))
	var b_scale := float(bullet_fx.get("metaball_scale", 1.0))
	var c_scale := float(cup_fx.get("metaball_scale", 1.0))
	var unified_scale := clampf(b_scale * lerpf(1.0, c_scale, 0.35), 0.65, 2.35)

	var b_rar := str(bullet_fx.get("rarity_max", "common"))
	var c_rar := str(cup_fx.get("rarity_max", "common"))
	var unified_rar := c_rar if int(RARITY_ORDER.get(c_rar, 0)) >= int(RARITY_ORDER.get(b_rar, 0)) else b_rar

	var special: Array = []
	for src_arr in [cup_fx.get("special_fx", []), bullet_fx.get("special_fx", [])]:
		if src_arr is Array:
			for tag in (src_arr as Array):
				var st := str(tag)
				if not st.is_empty() and not special.has(st):
					special.append(st)

	var card_ids: Array = bullet_fx.get("card_ids", []) if b_has else cup_fx.get("cup_card_ids", cup_fx.get("card_ids", []))
	var out := _finalize_profile(unified_tint, unified_style, unified_scale, unified_splash, unified_rar, special, card_ids)
	if cup_fx.has("accent_color") and (cup_fx["accent_color"] is Color):
		var acc: Color = cup_fx["accent_color"]
		out["accent_color"] = acc
		out["rim_color"] = (out["rim_color"] as Color).lerp(acc.lightened(0.25), 0.45)
	out["is_cup_profile"] = true
	out["cup_id"] = int(cup_fx.get("cup_id", 0))
	out["cup_signature"] = str(cup_fx.get("cup_signature", ""))
	out["cup_card_ids"] = cup_fx.get("cup_card_ids", [])
	out["tint_hex"] = "#" + unified_tint.to_html(false)
	return out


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
