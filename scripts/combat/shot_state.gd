extends RefCounted
class_name ShotState

## 摇杯后锁定的射击状态：merge(flags)，同 flag +1 tier；无命名协同。

var tiers: Dictionary = {} ## flag_id -> int tier (>=1)
var load_ids: Array[String] = []
var base_color: Color = Color(0.85, 0.9, 0.95, 1.0)


static func merge(design: DesignCatalog, p_load: Array) -> ShotState:
	var state := ShotState.new()
	for id in p_load:
		var iid := str(id)
		state.load_ids.append(iid)
		if design == null:
			continue
		var flag := design.ingredient_flag(iid)
		if flag.is_empty():
			continue
		state.tiers[flag] = int(state.tiers.get(flag, 0)) + 1
	return state


func tier(flag: String) -> int:
	return int(tiers.get(flag, 0))


func has_flag(flag: String) -> bool:
	return tier(flag) > 0


func flag_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in tiers.keys():
		ids.append(str(k))
	ids.sort()
	return ids


## 一 flag 一色层叠上去，不平均成泥色。
func layered_color(design: DesignCatalog) -> Color:
	var out := base_color
	if design == null or tiers.is_empty():
		return out
	# 按 flag 名字排序保证稳定；每层按档位加重，向该 flag 色靠拢但不互相平均冲淡。
	var ids := flag_ids()
	for fid in ids:
		var t := tier(fid)
		var fc := design.flag_color(fid)
		var w := clampf(0.28 + 0.12 * float(t - 1), 0.2, 0.55)
		# 保留饱和：用线性插值叠一层
		out = Color(
			lerpf(out.r, fc.r, w),
			lerpf(out.g, fc.g, w),
			lerpf(out.b, fc.b, w),
			1.0
		)
	return out


func damage_multiplier(player_hp_ratio: float = 1.0) -> float:
	var mult := 1.0
	# rage：低血增伤（原 blacksugar <30%）
	var rage_t := tier("rage")
	if rage_t > 0 and player_hp_ratio < 0.3:
		mult *= 1.0 + 0.5 * float(rage_t)
	# heavy/light 对立净值（若未来有，本版只读净值；未实装效果也先数值化）
	var heavy := tier("heavy")
	var light := tier("light")
	var net_mass := heavy - light
	if net_mass > 0:
		mult *= 1.0 + 0.15 * float(net_mass)
	elif net_mass < 0:
		mult *= maxf(0.5, 1.0 + 0.08 * float(net_mass))
	return mult


func speed_multiplier() -> float:
	var mult := 1.0
	var haste_t := tier("haste")
	if haste_t > 0:
		mult *= 1.0 + 0.18 * float(haste_t)
	# aoe 代价：弹速↓
	var aoe_t := tier("aoe")
	if aoe_t > 0:
		mult *= maxf(0.45, 1.0 - 0.12 * float(aoe_t))
	# sticky 偏重
	var sticky_t := tier("sticky")
	if sticky_t > 0:
		mult *= maxf(0.55, 1.0 - 0.08 * float(sticky_t))
	var heavy := tier("heavy")
	var light := tier("light")
	var net := heavy - light
	if net > 0:
		mult *= maxf(0.4, 1.0 - 0.12 * float(net))
	elif net < 0:
		mult *= 1.0 - 0.1 * float(net) # net 负 → 加速
	return mult


func scale_multiplier() -> float:
	var mult := 1.0
	var aoe_t := tier("aoe")
	if aoe_t > 0:
		mult *= 1.0 + 0.12 * float(aoe_t)
	var heavy := tier("heavy")
	var light := tier("light")
	var net := heavy - light
	if net > 0:
		mult *= 1.0 + 0.15 * float(net)
	elif net < 0:
		mult *= maxf(0.5, 1.0 + 0.1 * float(net))
	return mult


func lifetime_multiplier() -> float:
	# burn 代价：射程↓ → 寿命缩短
	var burn_t := tier("burn")
	if burn_t <= 0:
		return 1.0
	return maxf(0.5, 1.0 - 0.1 * float(burn_t))


func homing_strength() -> float:
	var haste_t := tier("haste")
	if haste_t <= 0:
		return 0.0
	return 0.9 * float(haste_t)


func curve_strength() -> float:
	var t := tier("curve")
	if t <= 0:
		return 0.0
	return 1.6 * float(t)


func pierce_count() -> int:
	return tier("pierce")


func split_count() -> int:
	## 命中分裂出的子弹数：tier1→2，之后每档+1
	var t := tier("split")
	if t <= 0:
		return 0
	return 1 + t


func aoe_radius() -> float:
	var t := tier("aoe")
	if t <= 0:
		return 0.0
	return 36.0 + 14.0 * float(t - 1)


func aoe_damage_ratio() -> float:
	var t := tier("aoe")
	if t <= 0:
		return 0.0
	return 0.55 + 0.1 * float(t - 1)


func burn_dps() -> float:
	var t := tier("burn")
	if t <= 0:
		return 0.0
	return 3.0 + 2.0 * float(t - 1)


func burn_duration() -> float:
	var t := tier("burn")
	if t <= 0:
		return 0.0
	return 1.6 + 0.4 * float(t - 1)


func slow_factor() -> float:
	## 乘在移速上；越小越慢
	var slow_t := tier("slow")
	var sticky_t := tier("sticky")
	if slow_t <= 0 and sticky_t <= 0:
		return 1.0
	var f := 1.0
	if slow_t > 0:
		f *= maxf(0.35, 1.0 - 0.22 * float(slow_t))
	if sticky_t > 0:
		f *= maxf(0.25, 1.0 - 0.28 * float(sticky_t))
	return f


func slow_duration() -> float:
	var slow_t := tier("slow")
	var sticky_t := tier("sticky")
	var d := 0.0
	if slow_t > 0:
		d = maxf(d, 1.2 + 0.35 * float(slow_t - 1))
	if sticky_t > 0:
		d = maxf(d, 1.8 + 0.45 * float(sticky_t - 1))
	return d


func harvest_bonus_chance() -> float:
	var t := tier("harvest")
	if t <= 0:
		return 0.0
	return clampf(0.2 + 0.15 * float(t - 1), 0.0, 0.85)
