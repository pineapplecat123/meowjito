extends RefCounted
class_name InfiniteFirepowerShakerRuntime

## v3.5 可编程调酒器运行时（对齐 /workspace/noita-demos-v3/ecs_engine.py）：
## - 无上限背包（允许重复），每次装填随机不重复抽取最多 10 张组成一杯
## - 无蓝条；仅 3 张终结大招有次数限制（fin_meteor_storm=3 / fin_omega_beam=2 / fin_super_nuke=1）
## - Deck / Hand / Discard 回绕、双计时器（base_cast_delay / base_recharge_time）
## - TriggerShotState 延迟隔离、指针卡、截断重置（首张不卡杯保底）、默认自动附着

var catalog: InfiniteFirepowerCatalog
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

## 无限背包条目：{uid: int, card_id: String, charges_left: Variant (int or null)}
var backpack_entries: Array[Dictionary] = []
var _next_uid: int = 1

## 当前杯的槽位（最多 10 张）：{slot_index, uid, card_id, charges_left, executed}
var current_cup: Array[Dictionary] = []
var deck: Array[int] = []
var hand: Array[int] = []
var discard: Array[int] = []
var cycle_recharge_delta: float = 0.0

var base_cast_delay: float = 0.22
var base_recharge_time: float = 0.45
var shaker_load_max: int = 10
var reshuffle_after_cast: bool = true

var total_casts: int = 0
var total_cups_drawn: int = 0
var total_refreshes: int = 0


func setup(p_catalog: InfiniteFirepowerCatalog, seed_value: int = -1) -> void:
	catalog = p_catalog
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	base_cast_delay = catalog.base_cast_delay()
	base_recharge_time = catalog.base_recharge_time()
	shaker_load_max = catalog.shaker_load_max()
	reshuffle_after_cast = bool(catalog.shaker_cfg.get("reshuffle_after_cast", true))
	backpack_entries.clear()
	_next_uid = 1
	for cid in catalog.starter_backpack_ids():
		add_card_to_backpack(cid)
	draw_new_cup()


func add_card_to_backpack(card_id: String) -> bool:
	if catalog == null or not catalog.has_item(card_id):
		return false
	var item := catalog.get_item(card_id)
	var charges: Variant = item.get("charges", null)
	if charges != null:
		charges = int(charges)
	backpack_entries.append({
		"uid": _next_uid,
		"card_id": card_id,
		"charges_left": charges,
	})
	_next_uid += 1
	return true


func backpack_ids() -> Array[String]:
	var out: Array[String] = []
	for e in backpack_entries:
		out.append(str(e["card_id"]))
	return out


func backpack_count() -> int:
	return backpack_entries.size()


func backpack_grouped() -> Array[Dictionary]:
	## 按 card_id 合并数量，保留首次出现顺序（供背包格子 UI 使用）
	var order: Array[String] = []
	var counts: Dictionary = {}
	var charges_sum: Dictionary = {}
	for e in backpack_entries:
		var cid := str(e["card_id"])
		if not counts.has(cid):
			order.append(cid)
			counts[cid] = 0
			charges_sum[cid] = null
		counts[cid] = int(counts[cid]) + 1
		if e["charges_left"] != null:
			var prev: int = 0 if charges_sum[cid] == null else int(charges_sum[cid])
			charges_sum[cid] = prev + int(e["charges_left"])
	var out: Array[Dictionary] = []
	for cid in order:
		out.append({
			"card_id": cid,
			"count": int(counts[cid]),
			"charges_left": charges_sum[cid],
		})
	return out


## 从无限背包中随机不重复抽取最多 10 张装入调酒器。
func draw_new_cup() -> Array[Dictionary]:
	current_cup.clear()
	deck.clear()
	hand.clear()
	discard.clear()
	cycle_recharge_delta = 0.0

	var n := backpack_entries.size()
	if n == 0:
		return current_cup

	var indices: Array[int] = []
	for i in range(n):
		indices.append(i)
	# Fisher-Yates shuffle
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := indices[i]
		indices[i] = indices[j]
		indices[j] = tmp

	var take := mini(shaker_load_max, n)
	for s in range(take):
		var entry: Dictionary = backpack_entries[indices[s]]
		current_cup.append({
			"slot_index": s,
			"backpack_index": indices[s],
			"uid": int(entry["uid"]),
			"card_id": str(entry["card_id"]),
			"charges_left": entry["charges_left"],
			"executed": false,
		})
		deck.append(s)

	total_cups_drawn += 1
	return current_cup


func _draw_slot(outer_state: Dictionary, allow_wrap: bool) -> Variant:
	if deck.is_empty():
		if not allow_wrap or discard.is_empty():
			return null
		deck = discard.duplicate()
		discard.clear()
		outer_state["wrapped"] = true
	if deck.is_empty():
		return null
	var idx: int = deck.pop_front()
	hand.append(idx)
	return current_cup[idx]


func _is_modifier_like(cid: String) -> bool:
	if catalog == null or not catalog.has_item(cid):
		return false
	var cat := catalog.item_category(cid)
	if cat in ["host", "force_kinematics", "geometry_expansion", "element_status"]:
		return true
	if cid in [
		"res_fast_shake", "cond_near_enemy", "cond_low_hp_boost",
		"ptr_alpha", "ptr_gamma", "ptr_mu", "ptr_phi", "ptr_omega", "ptr_divide_3", "meta_copy_prev", "meta_reverse",
		"meta_loop_2x", "meta_chaos_dice", "meta_random_host",
		"meta_mutate", "meta_if_hit_or_kill", "meta_contagion"
	]:
		return true
	return false


func _consume_charge(slot: Dictionary, free_override: bool) -> bool:
	var cl: Variant = slot.get("charges_left", null)
	if cl == null:
		return true
	var left := int(cl)
	if left <= 0:
		return false
	if not free_override:
		left -= 1
		slot["charges_left"] = left
		# Sync back to backpack_entries by uid
		var uid := int(slot.get("uid", -1))
		for e in backpack_entries:
			if int(e["uid"]) == uid:
				e["charges_left"] = left
				break
	return true


## 执行一次调酒器施法，返回：
## {
##   fired: bool,
##   effective_cards: Array[String],
##   source_slots: Array[String],
##   cast_delay: float,
##   recharge_time: float,
##   wait_time: float,
##   wrapped: bool,
##   refreshed: bool,
##   cup_finished: bool,
##   executed_slots: Array[int],
##   skipped_cards: Array[String],
## }
func cast_once(has_near_enemy: bool = true, is_low_hp: bool = false) -> Dictionary:
	if current_cup.is_empty() or (deck.is_empty() and discard.is_empty()):
		draw_new_cup()
	if current_cup.is_empty():
		return {
			"fired": false,
			"effective_cards": [],
			"source_slots": [],
			"cast_delay": base_cast_delay,
			"recharge_time": 0.0,
			"wait_time": base_cast_delay,
			"wrapped": false,
			"refreshed": false,
			"cup_finished": false,
			"executed_slots": [],
			"skipped_cards": [],
		}

	if deck.is_empty() and not discard.is_empty():
		deck = discard.duplicate()
		discard.clear()
		cycle_recharge_delta = 0.0

	var outer := {
		"cast_delay": 0.0,
		"recharge_delta": 0.0,
		"wrapped": false,
		"refreshed": false,
	}
	var effective_cards: Array[String] = []
	var executed_slots: Array[int] = []
	var skipped_cards: Array[String] = []

	var try_pay := func(slot: Dictionary, state: Dictionary, free_override: bool = false) -> bool:
		var cid := str(slot["card_id"])
		var meta := catalog.get_item(cid)
		if not _consume_charge(slot, free_override):
			skipped_cards.append(cid)
			return false
		state["cast_delay"] = float(state["cast_delay"]) + float(meta.get("cast_delay", 0.0))
		var rd := float(meta.get("recharge_time", 0.0))
		state["recharge_delta"] = float(state["recharge_delta"]) + rd
		cycle_recharge_delta += rd
		var si := int(slot["slot_index"])
		slot["executed"] = true
		if not executed_slots.has(si):
			executed_slots.append(si)
		return true

	var draw_trigger_payload := func(hook_cid: String) -> Array[String]:
		## 独立 TriggerShotState：cast_delay 不泄漏到外层
		var tstate := {"cast_delay": 0.0, "recharge_delta": 0.0}
		var payload: Array[String] = [hook_cid]
		var t_free := false
		var t_boost := false
		var steps := 0
		var max_p := current_cup.size()
		while steps < max_p:
			if not deck.is_empty() and str(current_cup[deck[0]]["card_id"]) == "ptr_refresh":
				break
			var sl: Variant = _draw_slot(outer, true)
			if sl == null:
				break
			steps += 1
			var slot: Dictionary = sl
			var cid := str(slot["card_id"])
			if cid == "ptr_refresh":
				outer["refreshed"] = true
				total_refreshes += 1
				break
			if cid == "cond_near_enemy":
				slot["executed"] = true
				var si := int(slot["slot_index"])
				if not executed_slots.has(si):
					executed_slots.append(si)
				if not has_near_enemy:
					var nxt: Variant = _draw_slot(outer, true)
					if nxt != null:
						skipped_cards.append(str((nxt as Dictionary)["card_id"]))
				continue
			if cid == "cond_low_hp_boost":
				slot["executed"] = true
				var si := int(slot["slot_index"])
				if not executed_slots.has(si):
					executed_slots.append(si)
				if is_low_hp:
					t_free = true
					t_boost = true
				continue
			var ok: bool = try_pay.call(slot, tstate, t_free)
			var use_boost := t_boost
			t_free = false
			t_boost = false
			if not ok:
				continue
			if use_boost:
				payload.append("geo_overload")
			if cid == "res_fast_shake":
				continue
			payload.append(cid)
			var cat := catalog.item_category(cid)
			if cat == "hook":
				continue
			if not _is_modifier_like(cid):
				break
		return payload

	var draw_budget := 1
	var free_next := false
	var boost_next := false
	var safety := 0
	var max_steps := maxi(24, current_cup.size() * 2)

	while draw_budget > 0 and safety < max_steps:
		var sl: Variant = _draw_slot(outer, true)
		if sl == null:
			break
		safety += 1
		var slot: Dictionary = sl
		var cid := str(slot["card_id"])

		if cid == "ptr_refresh":
			if effective_cards.is_empty():
				# 保底：截断重置前没有任何产出卡时不卡杯，跳过继续抽
				skipped_cards.append(cid)
				continue
			if not bool(outer["refreshed"]):
				try_pay.call(slot, outer, false)
				outer["refreshed"] = true
				total_refreshes += 1
			break

		if cid == "cond_near_enemy":
			slot["executed"] = true
			var si := int(slot["slot_index"])
			if not executed_slots.has(si):
				executed_slots.append(si)
			if not has_near_enemy:
				var nxt: Variant = _draw_slot(outer, true)
				if nxt != null:
					skipped_cards.append(str((nxt as Dictionary)["card_id"]))
			continue

		if cid == "cond_low_hp_boost":
			slot["executed"] = true
			var si := int(slot["slot_index"])
			if not executed_slots.has(si):
				executed_slots.append(si)
			if is_low_hp:
				free_next = true
				boost_next = true
			continue

		var ok: bool = try_pay.call(slot, outer, free_next)
		var use_boost := boost_next
		free_next = false
		boost_next = false
		if not ok:
			continue

		if use_boost:
			effective_cards.append("geo_overload")
		if cid == "res_fast_shake":
			continue

		var cat := catalog.item_category(cid)
		if cat == "hook":
			var p: Array[String] = draw_trigger_payload.call(cid)
			effective_cards.append_array(p)
			draw_budget -= 1
			continue

		effective_cards.append(cid)
		if _is_modifier_like(cid):
			continue

		draw_budget -= 1
		# 载体紧跟钩子时，直接把钩子及独立负载绑上去
		if cat == "carrier" and not deck.is_empty():
			var next_cid := str(current_cup[deck[0]]["card_id"])
			if catalog.item_category(next_cid) == "hook":
				var hsl: Variant = _draw_slot(outer, false)
				if hsl != null and try_pay.call(hsl, outer, false):
					var p2: Array[String] = draw_trigger_payload.call(str((hsl as Dictionary)["card_id"]))
					effective_cards.append_array(p2)

	# 整杯无任何载体保底（先展开 ptr_alpha/gamma/phi/omega 指向的目标判断是否已有载体）
	var has_carrier := false
	for ec in effective_cards:
		if catalog.item_category(ec) == "carrier":
			has_carrier = true
			break
		if ec in ["ptr_alpha", "ptr_gamma", "ptr_phi", "ptr_omega"]:
			for s in current_cup:
				if catalog.item_category(str(s["card_id"])) == "carrier":
					has_carrier = true
					break
			if has_carrier:
				break
	if not has_carrier:
		effective_cards.append("car_linear")

	var source_slots: Array[String] = []
	for s in current_cup:
		source_slots.append(str(s["card_id"]))

	var cast_wait := maxf(0.05, base_cast_delay + float(outer["cast_delay"]))
	var recharge_wait := 0.0
	var cup_finished := false

	if bool(outer["refreshed"]):
		hand.clear()
		discard.clear()
		deck.clear()
		if not reshuffle_after_cast:
			for i in range(current_cup.size()):
				deck.append(i)
		cycle_recharge_delta = 0.0
		recharge_wait = 0.0
		cup_finished = true
	else:
		discard.append_array(hand)
		hand.clear()
		if deck.is_empty() or bool(outer["wrapped"]):
			recharge_wait = maxf(0.08, base_recharge_time + cycle_recharge_delta)
			cycle_recharge_delta = 0.0
			cup_finished = true
			if reshuffle_after_cast:
				# 本杯打完，下次装填从无限背包重新随机抽最多 10 张
				deck.clear()
				discard.clear()
			else:
				deck.clear()
				for i in range(current_cup.size()):
					deck.append(i)
				discard.clear()

	total_casts += 1
	var wait_time := maxf(cast_wait, recharge_wait) if cup_finished and not bool(outer["refreshed"]) else cast_wait
	return {
		"fired": true,
		"effective_cards": effective_cards,
		"source_slots": source_slots,
		"cast_delay": cast_wait,
		"recharge_time": recharge_wait,
		"wait_time": wait_time,
		"wrapped": bool(outer["wrapped"]),
		"refreshed": bool(outer["refreshed"]),
		"cup_finished": cup_finished,
		"executed_slots": executed_slots,
		"skipped_cards": skipped_cards,
	}


static func smart_default_host(event: String, has_hit_enemy: bool) -> String:
	if event == "on_hit":
		return "host_hit_enemy" if has_hit_enemy else "host_self_proj"
	if event == "on_kill":
		return "host_corpse"
	if event == "on_land" or event == "on_expire":
		return "host_ground"
	return "host_self_proj"
