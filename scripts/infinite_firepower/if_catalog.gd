extends RefCounted
class_name InfiniteFirepowerCatalog

## 无限火力权威配置读取：
## - res://data/infinite_firepower/items_95_with_rarity.json（95 张 v3.5 元组件）
## - res://data/infinite_firepower/infinite_firepower_config.json（调酒器/经验/升级/19 怪/精英/Boss）

const ITEMS_PATH := "res://data/infinite_firepower/items_95_with_rarity.json"
const CONFIG_PATH := "res://data/infinite_firepower/infinite_firepower_config.json"

var items_version: String = ""
var config_version: String = ""
var items: Dictionary = {} ## id -> Dictionary
var item_order: Array[String] = []
var items_by_rarity: Dictionary = {} ## rarity -> Array[Dictionary]
var items_by_category: Dictionary = {} ## category -> Array[Dictionary]
var items_by_grid_tag: Dictionary = {} ## grid_tag -> Array[Dictionary]
var rarity_colors: Dictionary = {} ## rarity -> Color
var rarity_tiers: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]
var starter_backpack_def: Array = []

var config: Dictionary = {}
var shaker_cfg: Dictionary = {}
var guardrails_cfg: Dictionary = {}
var xp_cfg: Dictionary = {}
var level_up_cfg: Dictionary = {}
var enemy_scaling_cfg: Dictionary = {}
var enemy_roster: Array = []
var enemy_roster_by_id: Dictionary = {}
var density_curve: Array = []
var elite_cfg: Dictionary = {}
var boss_events: Array = []

var _xp_curve_by_level: Dictionary = {}
var _density_by_level: Dictionary = {}
var _elite_chance_by_level: Dictionary = {}


func reload(items_path: String = ITEMS_PATH, config_path: String = CONFIG_PATH) -> bool:
	var ok_items := _load_items(items_path)
	var ok_cfg := _load_config(config_path)
	return ok_items and ok_cfg


func _load_items(path: String) -> bool:
	items.clear()
	item_order.clear()
	items_by_rarity.clear()
	items_by_category.clear()
	items_by_grid_tag.clear()
	rarity_colors.clear()
	starter_backpack_def.clear()

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("InfiniteFirepowerCatalog: 无法读取 %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("InfiniteFirepowerCatalog: %s 不是 JSON 对象" % path)
		return false
	var root: Dictionary = parsed
	items_version = str(root.get("version", ""))

	var colors_raw: Variant = root.get("rarity_colors_hex", {})
	if typeof(colors_raw) == TYPE_DICTIONARY:
		for k in colors_raw.keys():
			rarity_colors[str(k)] = Color.html(str(colors_raw[k]))
	if rarity_colors.is_empty():
		rarity_colors = {
			"common": Color.html("#B9C0C8"),
			"uncommon": Color.html("#4CC46A"),
			"rare": Color.html("#3E8BFF"),
			"epic": Color.html("#B15CFF"),
			"legendary": Color.html("#FFB02E"),
		}

	var starter_raw: Variant = root.get("starter_backpack", [])
	if typeof(starter_raw) == TYPE_ARRAY:
		starter_backpack_def = (starter_raw as Array).duplicate(true)

	for r in rarity_tiers:
		items_by_rarity[r] = []

	var arr: Variant = root.get("items", [])
	if typeof(arr) != TYPE_ARRAY:
		return false
	for entry in arr:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = entry
		var cid := str(d.get("id", ""))
		if cid.is_empty():
			continue
		items[cid] = d
		item_order.append(cid)
		var rar := str(d.get("rarity", "common"))
		if not items_by_rarity.has(rar):
			items_by_rarity[rar] = []
		(items_by_rarity[rar] as Array).append(d)
		var cat := str(d.get("category", ""))
		if not items_by_category.has(cat):
			items_by_category[cat] = []
		(items_by_category[cat] as Array).append(d)
		var gtag := str(d.get("grid_tag", ""))
		if not items_by_grid_tag.has(gtag):
			items_by_grid_tag[gtag] = []
		(items_by_grid_tag[gtag] as Array).append(d)
	return items.size() > 0


func _load_config(path: String) -> bool:
	config.clear()
	_xp_curve_by_level.clear()
	_density_by_level.clear()
	_elite_chance_by_level.clear()
	enemy_roster.clear()
	enemy_roster_by_id.clear()
	density_curve.clear()
	boss_events.clear()

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("InfiniteFirepowerCatalog: 无法读取 %s" % path)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("InfiniteFirepowerCatalog: %s 不是 JSON 对象" % path)
		return false
	config = parsed
	config_version = str(config.get("version", ""))
	shaker_cfg = config.get("shaker", {}) if typeof(config.get("shaker", {})) == TYPE_DICTIONARY else {}
	guardrails_cfg = config.get("guardrails", {}) if typeof(config.get("guardrails", {})) == TYPE_DICTIONARY else {}
	xp_cfg = config.get("xp", {}) if typeof(config.get("xp", {})) == TYPE_DICTIONARY else {}
	level_up_cfg = config.get("level_up", {}) if typeof(config.get("level_up", {})) == TYPE_DICTIONARY else {}
	enemy_scaling_cfg = config.get("enemy_scaling", {}) if typeof(config.get("enemy_scaling", {})) == TYPE_DICTIONARY else {}
	elite_cfg = config.get("elite", {}) if typeof(config.get("elite", {})) == TYPE_DICTIONARY else {}

	var curve_raw: Variant = xp_cfg.get("curve", [])
	if typeof(curve_raw) == TYPE_ARRAY:
		for row in curve_raw:
			if typeof(row) == TYPE_DICTIONARY:
				_xp_curve_by_level[int(row.get("level", 1))] = int(row.get("xp_to_next", 12))

	var roster_raw: Variant = config.get("enemy_roster", [])
	if typeof(roster_raw) == TYPE_ARRAY:
		for row in roster_raw:
			if typeof(row) == TYPE_DICTIONARY:
				var rd: Dictionary = row
				enemy_roster.append(rd)
				enemy_roster_by_id[str(rd.get("id", ""))] = rd

	var dens_raw: Variant = config.get("density_curve", [])
	if typeof(dens_raw) == TYPE_ARRAY:
		for row in dens_raw:
			if typeof(row) == TYPE_DICTIONARY:
				var dd: Dictionary = row
				density_curve.append(dd)
				_density_by_level[int(dd.get("level", 1))] = dd

	var elite_curve_raw: Variant = elite_cfg.get("chance_curve", [])
	if typeof(elite_curve_raw) == TYPE_ARRAY:
		for row in elite_curve_raw:
			if typeof(row) == TYPE_DICTIONARY:
				_elite_chance_by_level[int(row.get("level", 1))] = float(row.get("elite_chance", 0.0))

	var boss_raw: Variant = config.get("boss_events", [])
	if typeof(boss_raw) == TYPE_ARRAY:
		boss_events = (boss_raw as Array).duplicate(true)

	return true


func item_count() -> int:
	return items.size()


func has_item(cid: String) -> bool:
	return items.has(cid)


func get_item(cid: String) -> Dictionary:
	return items.get(cid, {})


func item_name(cid: String) -> String:
	return str(get_item(cid).get("name", cid))


func item_category(cid: String) -> String:
	return str(get_item(cid).get("category", ""))


func item_rarity(cid: String) -> String:
	return str(get_item(cid).get("rarity", "common"))


func item_grid_tag(cid: String) -> String:
	return str(get_item(cid).get("grid_tag", ""))


func item_short_desc(cid: String) -> String:
	return str(get_item(cid).get("short_desc", ""))


func item_full_desc(cid: String) -> String:
	return str(get_item(cid).get("full_desc", ""))


func item_liquid_fx(cid: String) -> Dictionary:
	var raw: Variant = get_item(cid).get("liquid_fx", {})
	return raw if typeof(raw) == TYPE_DICTIONARY else {}


func item_tint(cid: String) -> Color:
	var fx := item_liquid_fx(cid)
	var hex := str(fx.get("tint_hex", ""))
	if not hex.is_empty():
		return Color.html(hex)
	return rarity_color(item_rarity(cid))


func rarity_color(rarity: String) -> Color:
	return rarity_colors.get(rarity, Color.html("#B9C0C8"))


func rarity_name_zh(rarity: String) -> String:
	match rarity:
		"common":
			return "普通"
		"uncommon":
			return "优秀"
		"rare":
			return "稀有"
		"epic":
			return "史诗"
		"legendary":
			return "传说"
		_:
			return rarity


func starter_backpack_ids() -> Array[String]:
	var out: Array[String] = []
	for entry in starter_backpack_def:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var cid := str(entry.get("id", ""))
		var cnt := maxi(0, int(entry.get("count", 1)))
		for _i in range(cnt):
			if has_item(cid):
				out.append(cid)
	if out.is_empty() and has_item("car_linear"):
		out = ["car_linear", "car_linear", "car_linear"]
	return out


func shaker_load_max() -> int:
	return int(shaker_cfg.get("shaker_load_max", 10))


func base_cast_delay() -> float:
	return float(shaker_cfg.get("base_cast_delay", 0.22))


func base_recharge_time() -> float:
	return float(shaker_cfg.get("base_recharge_time", 0.45))


func max_level() -> int:
	return int(level_up_cfg.get("max_level", 50))


func full_heal_on_level_up() -> bool:
	return bool(level_up_cfg.get("full_heal_on_level_up", true))


func xp_to_next(level: int) -> int:
	var lv := clampi(level, 1, max_level())
	if _xp_curve_by_level.has(lv):
		return int(_xp_curve_by_level[lv])
	return int(round(12.0 + 5.0 * float(lv - 1) + 0.34 * float(lv - 1) * float(lv - 1)))


func xp_magnet_radius() -> float:
	return float(xp_cfg.get("magnet_radius_px", 140.0))


func xp_magnet_speed() -> float:
	return float(xp_cfg.get("magnet_speed_px_s", 520.0))


func xp_pickup_radius() -> float:
	return float(xp_cfg.get("pickup_radius_px", 26.0))


func density_for_level(level: int) -> Dictionary:
	var lv := clampi(level, 1, max_level())
	if _density_by_level.has(lv):
		return _density_by_level[lv]
	return {"level": lv, "spawn_interval_s": 1.1, "max_alive": 10, "burst_size": 1}


func elite_chance_for_level(level: int) -> float:
	var lv := clampi(level, 1, max_level())
	if _elite_chance_by_level.has(lv):
		return float(_elite_chance_by_level[lv])
	return 0.0


func enemy_hp_mult() -> float:
	return float(enemy_scaling_cfg.get("hp_mult", 3.0))


func contact_damage_scale_per_level() -> float:
	return float(enemy_scaling_cfg.get("contact_damage_scale_per_level", 0.04))


func rarity_probs_for_level(level: int) -> Dictionary:
	var table: Dictionary = level_up_cfg.get("rarity_probability_by_level", {})
	var band := "lv13_plus"
	if level <= 3:
		band = "lv1_3"
	elif level <= 7:
		band = "lv4_7"
	elif level <= 12:
		band = "lv8_12"
	var probs: Variant = table.get(band, {})
	if typeof(probs) == TYPE_DICTIONARY and not (probs as Dictionary).is_empty():
		return probs
	return {"common": 0.45, "uncommon": 0.35, "rare": 0.15, "epic": 0.045, "legendary": 0.005}


func is_rare_or_higher(rarity: String) -> bool:
	return rarity == "rare" or rarity == "epic" or rarity == "legendary"


func roll_rare_plus_card(rng: RandomNumberGenerator, exclude: Dictionary = {}) -> String:
	var pool: Array[Dictionary] = []
	for rar in ["rare", "epic", "legendary"]:
		for entry in items_by_rarity.get(rar, []):
			var cid := str(entry.get("id", ""))
			if not exclude.has(cid):
				pool.append(entry)
	return _weighted_pick_from_list(pool, rng)


## 升级 3 选 1 抽取：
## - 按等级段稀有度概率 + 内部 drop_weight 加权
## - 同一组 3 选 1 不重复
## - 保底：连续 4 次升级没出现稀有及以上时，至少 1 张稀有+
## - 载体保底：前 3 级若背包载体少于 2 张，至少给 1 张普通/优秀载体
func roll_level_up_choices(
	level: int,
	backpack_ids: Array[String],
	levels_without_rare_plus: int,
	rng: RandomNumberGenerator
) -> Dictionary:
	var count := int(level_up_cfg.get("choices_per_level", 3))
	var chosen: Array[String] = []
	var used: Dictionary = {}

	var pity_cfg: Dictionary = level_up_cfg.get("pity", {})
	var pity_threshold := int(pity_cfg.get("after_levels_without_rare_plus", 4))
	var need_rare_pity := levels_without_rare_plus >= pity_threshold

	var car_cfg: Dictionary = level_up_cfg.get("carrier_guarantee", {})
	var car_until := int(car_cfg.get("until_level", 3))
	var car_min := int(car_cfg.get("min_carriers_in_pick_if_backpack_carriers_lt", 2))
	var backpack_carriers := 0
	for cid in backpack_ids:
		if item_category(cid) == "carrier":
			backpack_carriers += 1
	var need_carrier_guarantee := level <= car_until and backpack_carriers < car_min

	if need_carrier_guarantee and chosen.size() < count:
		var c_pool: Array[Dictionary] = []
		for entry in items_by_category.get("carrier", []):
			var rar := str(entry.get("rarity", "common"))
			if rar == "common" or rar == "uncommon":
				c_pool.append(entry)
		var pick := _weighted_pick_from_list(c_pool, rng)
		if not pick.is_empty():
			chosen.append(pick)
			used[pick] = true

	if need_rare_pity and chosen.size() < count:
		var rpick := roll_rare_plus_card(rng, used)
		if not rpick.is_empty():
			chosen.append(rpick)
			used[rpick] = true

	var probs := rarity_probs_for_level(level)
	var safety := 0
	while chosen.size() < count and safety < 64:
		safety += 1
		var rar := _roll_rarity(probs, rng)
		var pool: Array[Dictionary] = []
		for entry in items_by_rarity.get(rar, []):
			var cid := str(entry.get("id", ""))
			if not used.has(cid):
				pool.append(entry)
		if pool.is_empty():
			for cid in item_order:
				if not used.has(cid):
					pool.append(items[cid])
		var pick := _weighted_pick_from_list(pool, rng)
		if pick.is_empty():
			break
		chosen.append(pick)
		used[pick] = true

	# Shuffle chosen order so guaranteed cards aren't always slot 0
	for i in range(chosen.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := chosen[i]
		chosen[i] = chosen[j]
		chosen[j] = tmp

	var had_rare_plus := false
	for cid in chosen:
		if is_rare_or_higher(item_rarity(cid)):
			had_rare_plus = true
			break
	return {"choices": chosen, "had_rare_plus": had_rare_plus}


func _roll_rarity(probs: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for r in rarity_tiers:
		total += maxf(0.0, float(probs.get(r, 0.0)))
	if total <= 0.0:
		return "common"
	var roll := rng.randf() * total
	var acc := 0.0
	for r in rarity_tiers:
		acc += maxf(0.0, float(probs.get(r, 0.0)))
		if roll <= acc:
			return r
	return "common"


func _weighted_pick_from_list(pool: Array[Dictionary], rng: RandomNumberGenerator) -> String:
	if pool.is_empty():
		return ""
	var total := 0.0
	for entry in pool:
		total += maxf(1.0, float(entry.get("drop_weight", 10.0)))
	var roll := rng.randf() * total
	var acc := 0.0
	for entry in pool:
		acc += maxf(1.0, float(entry.get("drop_weight", 10.0)))
		if roll <= acc:
			return str(entry.get("id", ""))
	return str(pool[pool.size() - 1].get("id", ""))
