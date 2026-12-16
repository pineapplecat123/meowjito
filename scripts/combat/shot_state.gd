extends RefCounted
class_name ShotState

## 摇杯后锁定的射击状态：merge(flags)，同 flag +1 tier；无命名协同。

var tiers: Dictionary = {} ## flag_id -> int 档位（各件素材 tier 相加，>=1）
var load_ids: Array[String] = []
var base_color: Color = Color(0.85, 0.9, 0.95, 1.0)
## v0.0.3 结构化字段合并结果
var params_add: Dictionary = {} ## 加法类 params：key -> 各件相加
var params_mul: Dictionary = {} ## 乘数类 params（*_mul）：key -> 各件相乘
var tradeoffs: Dictionary = {} ## 相对增量 tradeoffs：key -> 各件相加
var condition_hp_below: float = -1.0 ## rage 等条件阈值（取装入件里最宽松的）
var _copies: Dictionary = {} ## flag_id -> 装入件数
## extra_layout is a string param, so it is kept separately from numeric params.
var extra_layout: String = ""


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
		state.tiers[flag] = int(state.tiers.get(flag, 0)) + design.ingredient_tier(iid)
		state._copies[flag] = int(state._copies.get(flag, 0)) + 1
		# 巨柚的体型、伤害、速度、射速属于以后再换的正式效果。占位阶段仍打现在的液体弹。
		if flag != "giant":
			state._absorb_params(design.ingredient_params(iid))
		state._absorb_tradeoffs(design.ingredient_tradeoffs(iid))
		var layout := str(design.ingredient_params(iid).get("extra_layout", ""))
		if layout == "fan":
			state.extra_layout = "fan"
		elif layout == "parallel" and state.extra_layout != "fan":
			state.extra_layout = "parallel"
	return state


func _absorb_params(p: Dictionary) -> void:
	for k in p.keys():
		var key := str(k)
		var v: Variant = p[k]
		if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
			continue
		var f := float(v)
		if key.ends_with("_mul"):
			params_mul[key] = float(params_mul.get(key, 1.0)) * f
		elif key == "rage_hp_threshold":
			# 阈值取装入件里最宽松的（最大）
			params_add[key] = maxf(float(params_add.get(key, 0.0)), f)
		else:
			params_add[key] = float(params_add.get(key, 0.0)) + f


func _absorb_tradeoffs(t: Dictionary) -> void:
	for k in t.keys():
		var key := str(k)
		var v: Variant = t[k]
		if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
			continue
		var f := float(v)
		if key == "condition_hp_below":
			condition_hp_below = maxf(condition_hp_below, f)
			continue
		if key == "drop_weight":
			continue  # 只影响掉落池，由 DesignCatalog 读取
		if key.ends_with("_mul"):
			# 乘数型代价（如 single_target_dmg_mul 0.9）按件相乘
			tradeoffs[key] = float(tradeoffs.get(key, 1.0)) * f
			continue
		tradeoffs[key] = float(tradeoffs.get(key, 0.0)) + f


func copies(flag: String) -> int:
	return int(_copies.get(flag, 0))


func param_add(key: String, fallback: float = 0.0) -> float:
	return float(params_add.get(key, fallback))


func param_mul(key: String, fallback: float = 1.0) -> float:
	return float(params_mul.get(key, fallback))


func tradeoff(key: String, fallback: float = 0.0) -> float:
	return float(tradeoffs.get(key, fallback))


## 相对增量 → 乘数，且不低于下限。
static func _rel(delta: float, floor_mul: float = 0.25) -> float:
	return maxf(floor_mul, 1.0 + delta)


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
	# rage：低血增伤；阈值与倍率读 params（rage_hp_threshold / rage_dmg_mul）
	if has_flag("rage"):
		var threshold := param_add("rage_hp_threshold", 0.3)
		if condition_hp_below > 0.0:
			threshold = maxf(threshold, condition_hp_below)
		if player_hp_ratio < threshold:
			mult *= param_mul("rage_dmg_mul", 1.0 + 0.5 * float(copies("rage")))
	# heavy：params.dmg_mul；未装入时为 1
	mult *= param_mul("dmg_mul", 1.0)
	# tradeoffs.dmg：相对单发伤害增量
	mult *= _rel(tradeoff("dmg"))
	# tradeoffs.single_target_dmg_mul：对主目标伤害乘数（chain 代价，已是乘数）
	if tradeoffs.has("single_target_dmg_mul"):
		mult *= maxf(0.25, tradeoff("single_target_dmg_mul"))
	return mult


func speed_multiplier() -> float:
	var mult := param_mul("bullet_speed_mul", 1.0)  # haste
	mult *= _rel(tradeoff("bullet_speed"), 0.3)
	return mult


func scale_multiplier() -> float:
	var mult := param_mul("bullet_scale_mul", 1.0)  # heavy / light
	mult *= _rel(tradeoff("bullet_scale"), 0.3)
	var aoe_t := copies("aoe")
	if aoe_t > 0:
		mult *= 1.0 + 0.12 * float(aoe_t)
	return mult


func lifetime_multiplier() -> float:
	# tradeoffs.range：相对射程增量 → 寿命
	return _rel(tradeoff("range"), 0.3)


func fire_rate_multiplier() -> float:
	return param_mul("fire_rate_mul", 1.0) * _rel(tradeoff("fire_rate"), 0.3)


## Extra shots fired together with the main shot. 双生樱桃 +1, 葡萄串 +2.
func extra_shot_count() -> int:
	return maxi(0, int(round(param_add("extra_shots", 0.0))))


func release_delay() -> float:
	return maxf(0.0, tradeoff("release_delay"))


func homing_strength() -> float:
	## 追踪是独立 flag homing（v0.0.3 从 haste 拆出）
	if not has_flag("homing"):
		return 0.0
	return param_add("homing_turn_rate", 1.2 * float(copies("homing")))


func homing_range() -> float:
	if not has_flag("homing"):
		return 0.0
	return param_add("homing_range", 180.0)


func curve_strength() -> float:
	if not has_flag("curve"):
		return 0.0
	# params.curve_radians 为弧度；旧实现 tier1 ≈ 1.6 rad/s
	return param_add("curve_radians", 0.35) * 4.5


func pierce_count() -> int:
	if not has_flag("pierce"):
		return 0
	return int(round(param_add("pierce_count", float(copies("pierce")))))


func split_count() -> int:
	## 命中分裂出的子弹数：读 params.split_count（blueberry 2 / kiwi 3 / pomegranate 5）
	if not has_flag("split"):
		return 0
	return int(round(param_add("split_count", 1.0 + float(copies("split")))))


func split_damage_ratio() -> float:
	if not has_flag("split"):
		return 0.45
	var n := copies("split")
	var total := param_add("split_dmg_ratio", 0.45 * float(n))
	return clampf(total / float(maxi(1, n)), 0.1, 1.0)


func aoe_radius() -> float:
	if not has_flag("aoe"):
		return 0.0
	return param_add("aoe_radius", 36.0 + 14.0 * float(copies("aoe") - 1))


func aoe_damage_ratio() -> float:
	if not has_flag("aoe"):
		return 0.0
	return param_add("aoe_dmg_ratio", 0.55 + 0.1 * float(copies("aoe") - 1))


func burn_dps() -> float:
	if not has_flag("burn"):
		return 0.0
	return param_add("burn_dps", 3.0 + 2.0 * float(copies("burn") - 1))


func burn_duration() -> float:
	if not has_flag("burn"):
		return 0.0
	return param_add("burn_duration", 1.6 + 0.4 * float(copies("burn") - 1))


func slow_factor() -> float:
	## 乘在移速上；越小越慢。slow 读 params.move_speed_mul（相乘）。
	var f := 1.0
	if has_flag("slow"):
		f *= param_mul("move_speed_mul", 1.0)
	# sticky：v0.0.3 只给黏着时长，没有移速字段；沿用旧的按件数减速
	var sticky_n := copies("sticky")
	if sticky_n > 0:
		f *= maxf(0.25, 1.0 - 0.28 * float(sticky_n))
	return f


func slow_duration() -> float:
	var d := 0.0
	if has_flag("slow"):
		d = maxf(d, param_add("slow_duration", 1.2))
	var sticky_n := copies("sticky")
	if sticky_n > 0:
		d = maxf(d, param_add("stick_duration", 1.8 + 0.45 * float(sticky_n - 1)))
	return d


func harvest_bonus_chance() -> float:
	if not has_flag("harvest"):
		return 0.0
	return clampf(param_add("drop_bonus", 0.2 + 0.15 * float(copies("harvest") - 1)), 0.0, 0.85)


func charm_duration() -> float:
	## charm 魅惑（策反）：命中敌人转而攻击其他敌人；时长读 params.charm_duration 按件相加
	## （cupid_sugar 0.5 / rose_syrup 0.9 / charm_nectar 1.4）。与 fear（逃离）、confuse（乱走）无关。
	if not has_flag("charm"):
		return 0.0
	return maxf(0.0, param_add("charm_duration", 0.5 * float(copies("charm"))))


## ---- 第二批 flag（catalog v0.0.5）：freeze / poison / bounce / chain / mark / drill ----
## params 按件相加（与 charm_duration / burn_dps 同一方式）。


func freeze_duration() -> float:
	## freeze = 硬直停住；不改 move_speed，与 slow 分开。
	if not has_flag("freeze"):
		return 0.0
	return maxf(0.0, param_add("freeze_duration", 0.35 * float(copies("freeze"))))


func poison_dps() -> float:
	if not has_flag("poison"):
		return 0.0
	return maxf(0.0, param_add("poison_dps", 2.0 * float(copies("poison"))))


func poison_duration() -> float:
	if not has_flag("poison"):
		return 0.0
	return maxf(0.0, param_add("poison_duration", 2.2 * float(copies("poison"))))


func bounce_count() -> int:
	if not has_flag("bounce"):
		return 0
	return maxi(0, int(round(param_add("bounce_count", float(copies("bounce"))))))


func chain_jumps() -> int:
	if not has_flag("chain"):
		return 0
	return maxi(0, int(round(param_add("chain_jumps", float(copies("chain"))))))


func chain_dmg_ratio() -> float:
	## 按件相加（与其他 params 一致）
	if not has_flag("chain"):
		return 0.0
	return maxf(0.0, param_add("chain_dmg_ratio", 0.5 * float(copies("chain"))))


func mark_duration() -> float:
	if not has_flag("mark"):
		return 0.0
	return maxf(0.0, param_add("mark_duration", 2.0 * float(copies("mark"))))


func mark_vuln() -> float:
	## 按件相加（与其他 params 一致）
	if not has_flag("mark"):
		return 0.0
	return maxf(0.0, param_add("mark_vuln", 0.12 * float(copies("mark"))))


func drill_hits() -> int:
	## 同一发弹对同一只怪的总判定次数（含第一次命中）
	if not has_flag("drill"):
		return 1
	return maxi(1, int(round(param_add("drill_hits", 2.0 * float(copies("drill"))))))
