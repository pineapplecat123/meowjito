extends RefCounted
## 根据编译后的酒产物确定性地生成特调酒名。

const ELEMENTS := {
	"elem_fire": "烈焰", "elem_ice": "冰霜", "elem_poison": "毒雾",
	"elem_volt": "雷暴", "elem_oil": "燃油", "elem_acid": "酸雨",
	"elem_heavy": "重力", "elem_charm": "迷情", "elem_fragile": "碎星",
	"elem_catalyze": "催化",
}
const WORDS := {
	"car_linear": "直线", "car_lob": "抛物", "car_ray": "射线", "car_ground": "法阵",
	"car_static": "悬停", "car_satellite": "卫星", "car_sky_drop": "天降", "car_clone": "分身",
	"host_self_proj": "附弹", "host_hit_enemy": "附敌", "host_ground": "附地", "host_cat": "附身",
	"host_all_projs": "广播", "host_nearby_enemies": "群附", "host_corpse": "附尸", "host_bounce_target": "转移",
	"hook_spawn": "发射", "hook_timer": "延迟", "hook_pulse": "脉冲", "hook_distance": "里程",
	"hook_hit": "命中", "hook_land": "落地", "hook_bounce": "弹跳", "hook_midpoint": "中点",
	"hook_kill": "击杀", "hook_expire": "消失", "hook_reaction": "反应", "hook_echo": "回响",
	"hook_proximity": "感应", "hook_relay": "中继",
	"force_attract": "引力", "force_repel": "斥力", "force_vortex": "漩涡", "kin_pinball": "弹射",
	"kin_pierce": "穿透", "kin_homing": "追踪", "kin_boomerang": "回旋", "kin_wave": "波浪",
	"kin_orbit": "公转", "kin_blink": "闪现", "kin_time_freeze": "蓄力", "kin_devour": "吞噬",
	"life_nolla": "瞬爆", "life_larpa": "尾迹",
	"geo_grow": "膨胀", "geo_compress": "压缩", "geo_fan": "扇形", "geo_ring": "环形",
	"geo_cross8": "八方", "geo_spiral": "螺旋", "geo_split": "分裂", "geo_overload": "超载",
	"dmg_shockwave": "冲击", "dmg_grind_field": "绞杀", "dmg_trail_paint": "留痕",
	"dmg_chain_jump": "连锁", "dmg_tether_cut": "激光", "dmg_spawner": "弹巢",
	"dmg_drill": "钻击", "dmg_corpse_spread": "扩散", "dmg_reflect_shield": "反弹",
	"dmg_stun_quake": "眩晕", "dmg_pull_slam": "砸地", "dmg_delayed_detonate": "炸弹",
	"fin_meteor_storm": "陨石", "fin_omega_beam": "死光", "fin_super_nuke": "核弹",
	"elem_fire": "灼烧", "elem_ice": "霜冻", "elem_poison": "中毒", "elem_volt": "感电",
	"elem_oil": "浸油", "elem_acid": "腐化", "elem_heavy": "超重", "elem_charm": "魅惑",
	"elem_fragile": "脆弱", "elem_catalyze": "引爆",
	"meta_chaos_dice": "混沌", "meta_mutate": "变异", "meta_copy_prev": "复制",
	"meta_reverse": "反转", "meta_if_hit_or_kill": "连发", "meta_loop_2x": "双倍",
	"meta_random_host": "随机", "meta_contagion": "传染", "res_fast_shake": "快摇",
	"ptr_alpha": "首张", "ptr_gamma": "尾张", "ptr_mu": "复饰", "ptr_phi": "复载",
	"ptr_omega": "全杯", "ptr_divide_3": "三分", "ptr_refresh": "浓缩",
	"cond_near_enemy": "近敌", "cond_low_hp_boost": "逆境",
}

static func visual_type(item: Dictionary) -> String:
	var cid := str(item.get("id", item.get("card_id", "")))
	if cid.is_empty():
		return "empty"
	var cat := str(item.get("category", ""))
	match cat:
		"carrier": return "carrier"
		"host": return "host"
		"hook": return "hook"
		"meta_chaos": return "meta"
		"damage_field": return "burst"
	if cid.begins_with("fin_") or cid == "life_nolla":
		return "burst"
	return "modifier"

static func short_name(catalog: InfiniteFirepowerCatalog, cid: String) -> String:
	if WORDS.has(cid):
		return str(WORDS[cid])
	var nm := catalog.item_name(cid) if catalog != null else cid
	var out := ""
	for ch in nm:
		var code := ch.unicode_at(0)
		if code >= 0x4e00 and code <= 0x9fff:
			out += ch
			if out.length() == 2:
				break
	if out.length() < 2:
		out = (out + "配方").substr(0, 2)
	return out

static func _ranked(cards: Array, predicate: Callable) -> Array[String]:
	var counts: Dictionary = {}
	var order: Array[String] = []
	for c in cards:
		var cid := str(c)
		if not predicate.call(cid):
			continue
		if not counts.has(cid):
			counts[cid] = 0
			order.append(cid)
		counts[cid] = int(counts[cid]) + 1
	# 稳定排序：同频时保留编译顺序
	var result: Array[String] = []
	while not order.is_empty():
		var best := 0
		for i in range(1, order.size()):
			if int(counts[order[i]]) > int(counts[order[best]]):
				best = i
		result.append(order[best])
		order.remove_at(best)
	return result

static func generate(catalog: InfiniteFirepowerCatalog, product: Dictionary) -> String:
	var cards: Array = product.get("expanded_cards", [])
	if cards.is_empty():
		cards = product.get("raw_slots", [])
	if cards.is_empty() or catalog == null:
		return "小猫清爽特调"
	var elements := _ranked(cards, func(c: String) -> bool: return ELEMENTS.has(c))
	var bursts := _ranked(cards, func(c: String) -> bool: return c.begins_with("fin_"))
	var damage := _ranked(cards, func(c: String) -> bool: return catalog.item_category(c) == "damage_field" and not c.begins_with("fin_"))
	bursts.append_array(damage)
	var mods := _ranked(cards, func(c: String) -> bool:
		return catalog.item_category(c) in ["force_kinematics", "geometry_expansion"])
	var carriers := _ranked(cards, func(c: String) -> bool: return catalog.item_category(c) == "carrier")
	var others := _ranked(cards, func(c: String) -> bool: return catalog.item_category(c) in ["meta_chaos", "host", "hook"])

	if elements.has("elem_fire") and elements.has("elem_ice") and elements[0] == "elem_ice":
		elements.erase("elem_fire")
		elements.push_front("elem_fire")

	var parts: Array[String] = []
	var add := func(w: String) -> void:
		if parts.size() < 2 and not w.is_empty() and not parts.has(w):
			parts.append(w)

	if not elements.is_empty():
		add.call(str(ELEMENTS[elements[0]]))
		if not bursts.is_empty():
			var b := bursts[0]
			if b == "dmg_shockwave":
				match elements[0]:
					"elem_fire":
						if elements.has("elem_ice"):
							add.call("冰爆")
						else:
							add.call("爆裂")
					"elem_ice": add.call("冰爆")
					_: add.call("冲击")
			else:
				add.call(short_name(catalog, b))
		elif elements.size() > 1:
			add.call(str(ELEMENTS[elements[1]]))
	else:
		if not bursts.is_empty() and mods.is_empty():
			if not carriers.is_empty():
				add.call(short_name(catalog, carriers[0]))
			add.call(short_name(catalog, bursts[0]))
		elif not bursts.is_empty():
			add.call(short_name(catalog, mods[0]))
			add.call(short_name(catalog, bursts[0]))
	for c in mods:
		add.call(short_name(catalog, c))
	for c in carriers:
		add.call(short_name(catalog, c))
	for c in others:
		add.call(short_name(catalog, c))
	if parts.is_empty():
		return "小猫清爽特调"
	return "".join(parts) + "特调"


const CARRIER_PHRASES := {
	"car_linear": "直线弹",
	"car_lob": "抛物弹",
	"car_ray": "射线",
	"car_ground": "地面法阵",
	"car_static": "悬停球",
	"car_satellite": "卫星弹",
	"car_sky_drop": "天降弹",
	"car_clone": "分身弹",
}

const HOOK_PHRASES := {
	"hook_spawn": "发射时",
	"hook_timer": "延迟后",
	"hook_pulse": "周期",
	"hook_distance": "飞行时",
	"hook_hit": "命中时",
	"hook_land": "落地时",
	"hook_bounce": "弹跳时",
	"hook_midpoint": "中点时",
	"hook_kill": "击杀时",
	"hook_expire": "消失时",
	"hook_reaction": "反应时",
	"hook_echo": "回响时",
	"hook_proximity": "近敌时",
	"hook_relay": "连锁",
}

const EFFECT_PHRASES := {
	"elem_fire": "火焰",
	"elem_ice": "冰霜",
	"elem_poison": "毒液",
	"elem_volt": "雷击",
	"elem_oil": "燃油",
	"elem_acid": "酸蚀",
	"elem_heavy": "超重",
	"elem_charm": "魅惑",
	"elem_fragile": "脆弱",
	"elem_catalyze": "催化引爆",
	"force_attract": "引力",
	"force_repel": "斥力",
	"force_vortex": "漩涡",
	"kin_pinball": "弹射",
	"kin_pierce": "穿透",
	"kin_homing": "追踪",
	"kin_boomerang": "回旋",
	"kin_wave": "波浪",
	"kin_orbit": "公转",
	"kin_blink": "闪现",
	"kin_time_freeze": "蓄力",
	"kin_devour": "吞噬",
	"geo_grow": "膨胀",
	"geo_compress": "压缩",
	"geo_fan": "扇形",
	"geo_ring": "环形",
	"geo_cross8": "八方",
	"geo_spiral": "螺旋",
	"geo_split": "分裂",
	"geo_overload": "超载",
	"dmg_shockwave": "冲击波",
	"dmg_grind_field": "绞杀场",
	"dmg_trail_paint": "留痕",
	"dmg_chain_jump": "连锁电弧",
	"dmg_tether_cut": "切割射线",
	"dmg_spawner": "弹巢",
	"dmg_drill": "钻击",
	"dmg_corpse_spread": "尸爆扩散",
	"dmg_reflect_shield": "反弹护盾",
	"dmg_stun_quake": "眩晕震击",
	"dmg_pull_slam": "引力砸地",
	"dmg_delayed_detonate": "定时炸弹",
	"fin_meteor_storm": "陨石雨",
	"fin_omega_beam": "终极死光",
	"fin_super_nuke": "超级核弹",
	"life_nolla": "瞬爆",
	"life_larpa": "尾迹",
}

const DETONATE_IDS := ["fin_super_nuke", "dmg_delayed_detonate", "elem_catalyze", "life_nolla"]


static func _effect_phrase(catalog: InfiniteFirepowerCatalog, cid: String) -> String:
	if EFFECT_PHRASES.has(cid):
		return str(EFFECT_PHRASES[cid])
	if CARRIER_PHRASES.has(cid):
		return str(CARRIER_PHRASES[cid])
	return short_name(catalog, cid)


static func describe_logic(catalog: InfiniteFirepowerCatalog, product: Dictionary) -> String:
	var cards: Array = product.get("expanded_cards", [])
	if cards.is_empty():
		cards = product.get("raw_slots", [])
	if cards.is_empty() or catalog == null:
		return "基础直线弹"

	var carriers: Array[String] = []
	var arrays: Array[String] = []
	var direct_mods: Array[String] = []
	var hooks: Array[Dictionary] = []

	var idx := 0
	while idx < cards.size():
		var cid := str(cards[idx])
		var cat := catalog.item_category(cid)
		if cat == "carrier":
			var cname := str(CARRIER_PHRASES.get(cid, short_name(catalog, cid)))
			if not carriers.has(cname):
				carriers.append(cname)
			idx += 1
		elif cid in ["geo_fan", "geo_ring", "geo_cross8"]:
			var aname := _effect_phrase(catalog, cid)
			if not arrays.has(aname):
				arrays.append(aname)
			idx += 1
		elif cat == "hook":
			var h_phrase := str(HOOK_PHRASES.get(cid, short_name(catalog, cid) + "时"))
			var payload: Array[String] = []
			var has_detonate := false
			var nxt := idx + 1
			while nxt < cards.size() and catalog.item_category(str(cards[nxt])) != "hook":
				var pcid := str(cards[nxt])
				var pcat := catalog.item_category(pcid)
				if pcat != "host" and pcat != "meta_chaos" and not pcid.begins_with("ptr_") and not pcid.begins_with("res_") and not pcid.begins_with("cond_"):
					if DETONATE_IDS.has(pcid):
						has_detonate = true
					var pname := _effect_phrase(catalog, pcid)
					if not payload.has(pname):
						payload.append(pname)
				nxt += 1
			hooks.append({"when": h_phrase, "payload": payload, "detonate": has_detonate})
			idx = nxt
		elif cat == "host" or cat == "meta_chaos" or cid.begins_with("ptr_") or cid.begins_with("res_") or cid.begins_with("cond_"):
			idx += 1
		else:
			var mname := _effect_phrase(catalog, cid)
			if not direct_mods.has(mname):
				direct_mods.append(mname)
			idx += 1

	if carriers.is_empty():
		carriers.append("直线弹")
	var head := "+".join(carriers.slice(0, mini(2, carriers.size())))
	if not arrays.is_empty():
		head = arrays[0] + head

	if not direct_mods.is_empty():
		var mod_cap := 2 if not hooks.is_empty() else 3
		var picked := direct_mods.slice(0, mini(mod_cap, direct_mods.size()))
		head += " · " + "与".join(picked)

	if hooks.is_empty():
		return head

	var segs: Array[String] = []
	for h in hooks:
		if segs.size() >= 2:
			break
		var pl: Array = h["payload"]
		if pl.is_empty():
			continue
		var verb := "引爆" if bool(h["detonate"]) else "触发"
		var top_pl := pl.slice(0, mini(2, pl.size()))
		segs.append("%s%s%s" % [str(h["when"]), verb, "与".join(top_pl)])

	if segs.is_empty():
		return head
	return head + " → " + "，".join(segs)

static func cup_label(cup_index: int) -> String:
	return "第 %d 杯" % maxi(1, cup_index)
