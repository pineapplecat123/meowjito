extends RefCounted
class_name InfiniteFirepowerShakerRuntime

## 无限火力 · 整杯顺序编译器运行时：
## - 废除逐槽轮流抽牌施放；每次从背包随机抽出最多 10 张组成一杯后，
##   一次性从左到右编译整杯，产出一份唯一的 CocktailProduct（酒产物蓝图）
## - 指针卡（ptr_alpha/gamma/mu/phi/omega/ptr_divide_3/meta_copy_prev/meta_reverse）
##   在编译期原地展开，硬上限 MAX_COMPILE_EXPANSION = 24 防死循环
## - ptr_refresh 改为编译期续杯增益（本杯 +3 发容量 & 射速加快 20%）
## - res_* 资源/冷却卡汇总为整杯 fire_interval（钳制 0.25s–0.95s）与发数加成
## - 同杯多载体编译为多个 segments，整杯每一枪同时打出全部 segments
## - 每杯打满 8 发（含续杯加成）或 6.0 秒（先到为准）自动重抽 10 张、编译下一杯新酒

signal cup_load_started(cup_index: int)
signal ingredient_tossed(slot_idx: int, item_id: String)
signal cup_shake_started(cup_index: int)
signal cup_shaken(compiled_product: Dictionary, cocktail_name: String, cup_index: int)
signal shot_fired(slot_indices: Array)
signal hook_triggered(hook_kind: String, payload_slots: Array)

const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const TOSS_FIRST_DELAY := 0.12
const TOSS_INTERVAL := 0.12
const SHAKE_GAP := 0.15
const SHAKE_DURATION := 0.75

## 默认即时完成，保证直接调用与单元测试确定性；实机由 combat_run 开启分阶段演出。
## 无论是否播放演出，编译产物都会立即就绪。
var animated_transitions: bool = false
var presentation_phase: String = "ready" ## ready / tossing / shaking
var current_cocktail_name: String = ""
var current_logic_summary: String = ""
var tossed_count: int = 0
var _presentation_time: float = 0.0

const DEFAULT_CUP_SHOTS := 8
const DEFAULT_CUP_DURATION := 6.0
const MAX_COMPILE_EXPANSION := 24
const BASE_FIRE_INTERVAL := 0.45
const FIRE_INTERVAL_MIN := 0.25
const FIRE_INTERVAL_MAX := 0.95

var catalog: InfiniteFirepowerCatalog
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

## 无限背包条目：{uid: int, card_id: String, charges_left: Variant (int or null)}
var backpack_entries: Array[Dictionary] = []
var _next_uid: int = 1

## 当前杯的 10 个槽位：{slot_index, backpack_index, uid, card_id, charges_left, executed}
var current_cup: Array[Dictionary] = []
## 当前杯编译出的唯一酒产物蓝图
var current_product: Dictionary = {}

## 换杯进度（每杯默认 8 发或 6.0 秒，先到为准）
var cup_shots_fired: int = 0
var cup_shots_max: int = DEFAULT_CUP_SHOTS
var cup_elapsed: float = 0.0
var cup_duration: float = DEFAULT_CUP_DURATION

## 兼容保留字段
var deck: Array[int] = []
var hand: Array[int] = []
var discard: Array[int] = []
var cycle_recharge_delta: float = 0.0
var base_cast_delay: float = 0.22
var base_recharge_time: float = 0.45
var shaker_load_max: int = 10
var reshuffle_after_cast: bool = true
## 沙盘「锁杯」：为 true 时整杯打完 / 到期都不自动重摇，只重置本杯计数继续打当前杯。
var cup_locked: bool = false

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
	total_casts = 0
	total_cups_drawn = 0
	total_refreshes = 0
	presentation_phase = "ready"
	_presentation_time = 0.0
	tossed_count = 0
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


## 从无限背包随机不重复抽取最多 10 张装入调酒器，并立即整杯编译成唯一 CocktailProduct。
func draw_new_cup() -> Array[Dictionary]:
	_draw_cup_data()
	_begin_cup_presentation()
	return current_cup


func reroll_cup() -> Array[Dictionary]:
	return draw_new_cup()


func _draw_cup_data() -> void:
	current_cup.clear()
	deck.clear()
	hand.clear()
	discard.clear()
	cycle_recharge_delta = 0.0
	cup_shots_fired = 0
	cup_elapsed = 0.0

	var n := backpack_entries.size()
	if n == 0:
		current_product = compile_card_sequence([])
		cup_shots_max = int(current_product.get("shots_max", DEFAULT_CUP_SHOTS))
		cup_duration = float(current_product.get("cup_duration", DEFAULT_CUP_DURATION))
		return

	var indices: Array[int] = []
	for i in range(n):
		indices.append(i)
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
			"executed": true,
		})
		deck.append(s)

	total_cups_drawn += 1
	current_product = compile_cup(current_cup)
	cup_shots_max = int(current_product.get("shots_max", DEFAULT_CUP_SHOTS))
	cup_duration = float(current_product.get("cup_duration", DEFAULT_CUP_DURATION))


## 直接指定槽位顺序编译（供单测验证「顺序改变产物明显变化」与热重编译）。
func set_cup_cards(card_ids: Array[String]) -> Dictionary:
	current_cup.clear()
	deck.clear()
	hand.clear()
	discard.clear()
	cup_shots_fired = 0
	cup_elapsed = 0.0
	var take := mini(shaker_load_max, card_ids.size())
	for s in range(take):
		var cid := str(card_ids[s])
		var charges: Variant = null
		if catalog != null and catalog.has_item(cid):
			charges = catalog.get_item(cid).get("charges", null)
		current_cup.append({
			"slot_index": s,
			"backpack_index": -1,
			"uid": -1,
			"card_id": cid,
			"charges_left": charges,
			"executed": true,
		})
		deck.append(s)
	total_cups_drawn += 1
	current_product = compile_cup(current_cup)
	cup_shots_max = int(current_product.get("shots_max", DEFAULT_CUP_SHOTS))
	cup_duration = float(current_product.get("cup_duration", DEFAULT_CUP_DURATION))
	_begin_cup_presentation()
	return current_product


func get_cup_index() -> int:
	return maxi(1, total_cups_drawn)


func is_presenting_cup() -> bool:
	return presentation_phase != "ready"


func get_cocktail_name() -> String:
	return current_cocktail_name


func get_cocktail_logic_summary() -> String:
	return current_logic_summary


func _begin_cup_presentation() -> void:
	current_cocktail_name = Namer.generate(catalog, current_product)
	current_logic_summary = Namer.describe_logic(catalog, current_product)
	current_product["cocktail_name"] = current_cocktail_name
	current_product["logic_summary"] = current_logic_summary
	_presentation_time = 0.0
	tossed_count = 0
	presentation_phase = "tossing"
	cup_load_started.emit(get_cup_index())
	if not animated_transitions:
		finish_cup_presentation()


func replay_cup_presentation() -> void:
	_begin_cup_presentation()


func get_shake_start_time() -> float:
	if current_cup.is_empty():
		return TOSS_FIRST_DELAY
	return TOSS_FIRST_DELAY + float(current_cup.size() - 1) * TOSS_INTERVAL + SHAKE_GAP


func advance_cup_presentation(delta: float) -> void:
	if presentation_phase == "ready":
		return
	_presentation_time += maxf(0.0, delta)
	var cup_id := total_cups_drawn
	while tossed_count < current_cup.size():
		var at := TOSS_FIRST_DELAY + float(tossed_count) * TOSS_INTERVAL
		if _presentation_time + 0.00001 < at:
			break
		var idx := tossed_count
		tossed_count += 1
		ingredient_tossed.emit(idx, str(current_cup[idx].get("card_id", "")))
		if cup_id != total_cups_drawn or presentation_phase == "ready":
			return
	var shake_at := get_shake_start_time()
	if presentation_phase == "tossing" and _presentation_time + 0.00001 >= shake_at:
		presentation_phase = "shaking"
		cup_shake_started.emit(get_cup_index())
		if cup_id != total_cups_drawn:
			return
	if presentation_phase == "shaking" and _presentation_time + 0.00001 >= shake_at + SHAKE_DURATION:
		_complete_cup_presentation()


func finish_cup_presentation() -> void:
	if presentation_phase == "ready":
		return
	var cup_id := total_cups_drawn
	while tossed_count < current_cup.size():
		var idx := tossed_count
		tossed_count += 1
		ingredient_tossed.emit(idx, str(current_cup[idx].get("card_id", "")))
		if cup_id != total_cups_drawn:
			return
	if presentation_phase == "tossing":
		presentation_phase = "shaking"
		cup_shake_started.emit(get_cup_index())
		if cup_id != total_cups_drawn:
			return
	_complete_cup_presentation()


func _complete_cup_presentation() -> void:
	presentation_phase = "ready"
	cup_shaken.emit(current_product, current_cocktail_name, get_cup_index())


func slots_for_cards(cards: Array, source: Array = []) -> Array:
	var raw: Array = source
	if raw.is_empty():
		for s in current_cup:
			raw.append(str(s.get("card_id", "")))
	var out: Array = []
	for card in cards:
		var cid := str(card)
		for i in range(raw.size()):
			if str(raw[i]) == cid and not out.has(i):
				out.append(i)
	out.sort()
	return out


func primary_slot_indices(product: Dictionary = {}) -> Array:
	var p := current_product if product.is_empty() else product
	var cards: Array = []
	for seg in p.get("segments", []):
		cards.append(str(seg.get("carrier", "")))
		cards.append_array(seg.get("modifiers", []))
	var raw: Array = p.get("raw_slots", [])
	if raw.is_empty():
		return []
	return slots_for_cards(cards, raw)


## 纯函数式整杯编译：传入卡牌 ID 数组即可产出 CocktailProduct。
func compile_card_sequence(card_ids: Array) -> Dictionary:
	var fake_slots: Array[Dictionary] = []
	for i in range(card_ids.size()):
		var cid := str(card_ids[i])
		var charges: Variant = null
		if catalog != null and catalog.has_item(cid):
			charges = catalog.get_item(cid).get("charges", null)
		fake_slots.append({
			"slot_index": i,
			"uid": -1,
			"card_id": cid,
			"charges_left": charges,
		})
	return compile_cup(fake_slots, false)


## 整杯顺序编译器：一次性从左到右编译 10 槽，产出唯一 CocktailProduct。
func compile_cup(slots: Array[Dictionary], consume_charges: bool = true) -> Dictionary:
	var raw_slots: Array[String] = []
	for slot in slots:
		var cid := str(slot.get("card_id", ""))
		if catalog != null and catalog.has_item(cid):
			raw_slots.append(cid)

	var expanded: Array[String] = []
	var skipped_cards: Array[String] = []
	var refresh_bonus_shots: int = 0
	var resource_bonus_shots: int = 0
	var fire_interval_delta_sum: float = 0.0
	var prefix_power_mult: float = 1.0
	var cast_delay_sum: float = 0.0
	var recharge_sum: float = 0.0
	var interval_mult: float = 1.0
	var reverse_order := false
	var mirror_180 := false
	var truncated := false
	var divide_pending: int = 1
	var ultimate_seen: Dictionary = {}

	var mod_cats := ["force_kinematics", "geometry_expansion", "damage_field", "element_status"]

	# Phase 1: 从左到右编译期展开指针、累加资源/冷却与 ptr_refresh 续杯增益
	var compile_slots: Array[Dictionary] = []
	for s in slots:
		compile_slots.append(s)
	var i := 0
	while i < compile_slots.size():
		var slot: Dictionary = compile_slots[i]
		i += 1
		var cid := str(slot.get("card_id", ""))
		if cid.is_empty():
			continue
		var item: Dictionary = catalog.get_item(cid) if (catalog != null and catalog.has_item(cid)) else {}
		cast_delay_sum += float(item.get("cast_delay_delta", 0.0))
		recharge_sum += float(item.get("recharge_delta", 0.0))

		# v3.6 终结大招：charges_scope == "per_cup" 按杯独立生效，不跨杯永久耗尽；每杯最多纳入 1 张同类防卡帧
		var charges_scope := str(item.get("charges_scope", ""))
		if charges_scope == "per_cup":
			if ultimate_seen.has(cid):
				continue
			ultimate_seen[cid] = true
			_append_capped(expanded, cid, 1)
			divide_pending = 1
			continue
		elif slot.get("charges_left", null) != null:
			var left := int(slot["charges_left"])
			if left <= 0:
				skipped_cards.append(cid)
				continue
			if consume_charges:
				_consume_charge(slot, false)
			if ultimate_seen.has(cid):
				continue
			ultimate_seen[cid] = true
			_append_capped(expanded, cid, 1)
			divide_pending = 1
			continue

		if cid == "ptr_refresh":
			var rp: Dictionary = item.get("params", {})
			refresh_bonus_shots += int(rp.get("bonus_shots", 4))
			interval_mult *= float(rp.get("fire_interval_mult", 0.75))
			prefix_power_mult *= float(rp.get("prefix_power_mult", 1.6))
			if consume_charges:
				total_refreshes += 1
			divide_pending = 1
			if bool(rp.get("truncate_compile", true)):
				truncated = true
				break
			continue

		if cid.begins_with("res_"):
			var rp: Dictionary = item.get("params", {})
			resource_bonus_shots += int(rp.get("bonus_shots", 2))
			fire_interval_delta_sum += float(rp.get("fire_interval_delta", -0.22))
			divide_pending = 1
			continue

		if cid == "meta_chaos_dice":
			var inject_n := rng.randi_range(1, 2)
			for _k in range(inject_n):
				if catalog.item_order.is_empty():
					break
				var pick := catalog.item_order[rng.randi_range(0, catalog.item_order.size() - 1)]
				if pick != "meta_chaos_dice" and pick != "ptr_omega" and pick != "ptr_refresh":
					_append_capped(expanded, pick, 1)
			divide_pending = 1
			continue

		if cid == "ptr_divide_3":
			divide_pending = mini(6, divide_pending * 3)
			continue

		if cid == "ptr_alpha":
			if not raw_slots.is_empty():
				var target := raw_slots[0]
				if target != "ptr_alpha" and not _is_pointer_or_refresh(target):
					_append_capped(expanded, target, divide_pending)
			divide_pending = 1
			continue

		if cid == "ptr_omega":
			# 复制 raw_slots 中除自己外的所有非指针/非截断卡（遵守 MAX_COMPILE_EXPANSION=24 上限，含被 ptr_refresh 截断的隐藏料仓）
			for _k in range(divide_pending):
				for rc in raw_slots:
					if rc == "ptr_omega" or _is_pointer_or_refresh(rc):
						continue
					if expanded.size() >= MAX_COMPILE_EXPANSION:
						break
					expanded.append(rc)
			divide_pending = 1
			continue

		if cid == "ptr_gamma":
			# 复制 raw_slots 最后 1 张非自身卡（可读取被 ptr_refresh 截断藏在尾部的隐藏料仓）
			var target := ""
			for ri in range(raw_slots.size() - 1, -1, -1):
				var rc := raw_slots[ri]
				if rc != "ptr_gamma" and not _is_pointer_or_refresh(rc):
					target = rc
					break
			if not target.is_empty():
				_append_capped(expanded, target, divide_pending)
			divide_pending = 1
			continue

		if cid == "ptr_phi":
			# 复制整杯中所有 carrier 载体卡（遵守 24 展开上限）
			var carriers: Array[String] = []
			for rc in raw_slots:
				if catalog != null and catalog.item_category(rc) == "carrier":
					carriers.append(rc)
			for _k in range(divide_pending):
				for c_id in carriers:
					if expanded.size() >= MAX_COMPILE_EXPANSION:
						break
					expanded.append(c_id)
			divide_pending = 1
			continue

		if cid == "ptr_mu":
			var mods: Array[String] = []
			for rc in raw_slots:
				if mod_cats.has(catalog.item_category(rc)):
					mods.append(rc)
			for _k in range(divide_pending):
				for m in mods:
					if expanded.size() >= MAX_COMPILE_EXPANSION:
						break
					expanded.append(m)
			divide_pending = 1
			continue

		if cid == "meta_copy_prev":
			if not expanded.is_empty():
				_append_capped(expanded, expanded[expanded.size() - 1], divide_pending)
			divide_pending = 1
			continue

		if cid == "meta_reverse":
			# 仅倒序当前槽位之后的剩余槽位，并开启 180° 镜像发射
			reverse_order = not reverse_order
			mirror_180 = true
			if i < compile_slots.size():
				var tail: Array[Dictionary] = []
				for ti in range(compile_slots.size() - 1, i - 1, -1):
					tail.append(compile_slots[ti])
				for ti in range(tail.size()):
					compile_slots[i + ti] = tail[ti]
			divide_pending = 1
			continue

		_append_capped(expanded, cid, divide_pending)
		divide_pending = 1

	# Phase 2: 从左到右按段编译（前缀修饰绑定到紧随其后的载体；末尾悬空修饰回挂到最后一段载体）
	var segments: Array[Dictionary] = []
	var pending_prefix: Array[String] = []
	var idx := 0
	while idx < expanded.size():
		var cid := expanded[idx]
		var cat := catalog.item_category(cid)
		if cat == "carrier":
			var seg_cards: Array[String] = [cid]
			for pc in pending_prefix:
				seg_cards.append(pc)
			var seg := {
				"carrier": cid,
				"modifiers": pending_prefix.duplicate(),
				"hooks": [],
				"cards": seg_cards,
			}
			pending_prefix.clear()
			segments.append(seg)
			idx += 1
		elif cat == "hook":
			# 钩子绑定到当前最后一段载体（若前面还没有载体，先建 1 段 car_linear 兜底载体承载前缀与钩子）
			if segments.is_empty():
				var fb_cards: Array[String] = ["car_linear"]
				for pc in pending_prefix:
					fb_cards.append(pc)
				segments.append({
					"carrier": "car_linear",
					"modifiers": pending_prefix.duplicate(),
					"hooks": [],
					"cards": fb_cards,
				})
				pending_prefix.clear()
			elif not pending_prefix.is_empty():
				var last_seg: Dictionary = segments[segments.size() - 1]
				for pc in pending_prefix:
					(last_seg["modifiers"] as Array).append(pc)
					(last_seg["cards"] as Array).append(pc)
				pending_prefix.clear()

			var target_seg: Dictionary = segments[segments.size() - 1]
			var hcard := catalog.get_item(cid)
			var event := str(hcard.get("params", {}).get("event", "on_hit"))
			var host_sel := ""
			var payload: Array[String] = []
			var nxt := idx + 1
			if nxt < expanded.size() and catalog.item_category(expanded[nxt]) == "host":
				host_sel = expanded[nxt]
				nxt += 1
			# 收集紧随该钩子之后的子配方负载（遇到下一个 hook 或非空负载后的新 carrier 时结束）
			while nxt < expanded.size():
				var ncid := expanded[nxt]
				var ncat := catalog.item_category(ncid)
				if ncat == "hook":
					break
				if ncat == "carrier" and not payload.is_empty():
					break
				payload.append(ncid)
				nxt += 1
				if ncat == "carrier":
					# 允许紧贴 hook 后的单个子载体（如 命中->地雷），随后把下个载体留给新段
					break

			(target_seg["hooks"] as Array).append({
				"hook_id": cid,
				"event": event,
				"host_selector": host_sel,
				"payload": payload,
			})
			(target_seg["cards"] as Array).append(cid)
			if not host_sel.is_empty():
				(target_seg["cards"] as Array).append(host_sel)
			for pc in payload:
				(target_seg["cards"] as Array).append(pc)
			idx = nxt
		else:
			pending_prefix.append(cid)
			idx += 1

	# 兜底：若整杯无载体，自动补 1 个 car_linear；若有载体但末尾还有悬空修饰，挂到最后一段
	if segments.is_empty():
		var fb_cards: Array[String] = ["car_linear"]
		for pc in pending_prefix:
			fb_cards.append(pc)
		segments.append({
			"carrier": "car_linear",
			"modifiers": pending_prefix.duplicate(),
			"hooks": [],
			"cards": fb_cards,
		})
	elif not pending_prefix.is_empty():
		var last_seg: Dictionary = segments[segments.size() - 1]
		for pc in pending_prefix:
			(last_seg["modifiers"] as Array).append(pc)
			(last_seg["cards"] as Array).append(pc)

	# 补齐同一段内相邻钩子（如 hook_spawn + hook_relay）共享后续负载
	for seg in segments:
		var hooks: Array = seg["hooks"]
		var shared_tail: Array[String] = []
		for hi in range(hooks.size() - 1, -1, -1):
			var pa: Array = hooks[hi]["payload"]
			if not pa.is_empty():
				shared_tail = pa.duplicate()
			elif not shared_tail.is_empty():
				hooks[hi]["payload"] = shared_tail.duplicate()

	var fire_interval := clampf(
		(BASE_FIRE_INTERVAL + fire_interval_delta_sum + cast_delay_sum * 0.40 + recharge_sum * 0.25) * interval_mult,
		FIRE_INTERVAL_MIN,
		FIRE_INTERVAL_MAX
	)
	var shots_max := maxi(4, DEFAULT_CUP_SHOTS + refresh_bonus_shots + resource_bonus_shots)
	var effective_for_fx: Array = expanded if not expanded.is_empty() else raw_slots
	var cup_liquid_fx := LiquidFxProfile.compile_cup(effective_for_fx, total_cups_drawn)
	cup_liquid_fx["unified_cup"] = true
	if not cup_liquid_fx.has("color") and cup_liquid_fx.has("tint"):
		cup_liquid_fx["color"] = cup_liquid_fx["tint"]
	if not cup_liquid_fx.has("color_hex") and cup_liquid_fx.has("tint_hex"):
		cup_liquid_fx["color_hex"] = cup_liquid_fx["tint_hex"]
	var summary := _build_product_summary(segments, expanded)
	var signature := _build_product_signature(segments, fire_interval, shots_max) + ("|pm=%.2f" % prefix_power_mult) + ("|m180" if mirror_180 else "")

	return {
		"cup_id": total_cups_drawn,
		"raw_slots": raw_slots,
		"expanded_cards": expanded,
		"skipped_cards": skipped_cards,
		"segments": segments,
		"fire_interval": fire_interval,
		"shots_max": shots_max,
		"cup_duration": DEFAULT_CUP_DURATION,
		"refresh_bonus_shots": refresh_bonus_shots,
		"prefix_power_mult": prefix_power_mult,
		"mirror_180": mirror_180,
		"truncated": truncated,
		"summary": summary,
		"signature": signature,
		"cup_liquid_fx": cup_liquid_fx,
	}


func _is_pointer_or_refresh(cid: String) -> bool:
	return cid in [
		"ptr_alpha", "ptr_gamma", "ptr_mu", "ptr_phi", "ptr_omega",
		"ptr_divide_3", "ptr_refresh", "meta_copy_prev", "meta_reverse"
	]


func _append_capped(arr: Array[String], cid: String, count: int) -> void:
	for _k in range(maxi(1, count)):
		if arr.size() >= MAX_COMPILE_EXPANSION:
			return
		arr.append(cid)


func _build_cup_liquid_fx(raw_slots: Array[String], expanded: Array[String]) -> Dictionary:
	## 混合整杯原料生成统一液体视觉参数（供 Cylinder 的 liquid_fx_profile / bullet_liquid_field 消费）
	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var color_n := 0
	var elements: Array[String] = []
	var has_heavy := false
	var has_fast := false
	var has_spark := false

	var elem_colors := {
		"elem_fire": Color.html("#FF6B35"),
		"elem_ice": Color.html("#73D7FF"),
		"elem_lightning": Color.html("#FFE45E"),
		"elem_poison": Color.html("#6CE868"),
		"elem_acid": Color.html("#B8FF4A"),
		"elem_oil": Color.html("#6B4E3D"),
		"elem_water": Color.html("#42B8FF"),
		"elem_holy": Color.html("#FFF3B0"),
		"elem_void": Color.html("#9E6BFF"),
		"elem_blood": Color.html("#E63956"),
	}

	var pool := expanded if not expanded.is_empty() else raw_slots
	for cid in pool:
		if catalog == null or not catalog.has_item(cid):
			continue
		var cat := catalog.item_category(cid)
		var col: Color
		if elem_colors.has(cid):
			col = elem_colors[cid]
			if not elements.has(cid):
				elements.append(cid)
			# 元素卡权重大（决定这杯酒的主色泽）
			r_sum += col.r * 2.5
			g_sum += col.g * 2.5
			b_sum += col.b * 2.5
			color_n += 2
		else:
			col = catalog.rarity_color(catalog.item_rarity(cid))
			r_sum += col.r
			g_sum += col.g
			b_sum += col.b
			color_n += 1
		if cid in ["force_gravity_well", "force_heavy", "car_mine", "fin_super_nuke"]:
			has_heavy = true
		if cid in ["force_accelerate", "force_homing", "car_beam", "res_fast_shake"]:
			has_fast = true
		if cat == "hook" or cid in ["elem_lightning", "dmg_chain_lightning", "fin_omega_beam"]:
			has_spark = true

	var primary := Color.html("#5ED6FF")
	if color_n > 0:
		primary = Color(
			clampf(r_sum / float(color_n), 0.18, 1.0),
			clampf(g_sum / float(color_n), 0.18, 1.0),
			clampf(b_sum / float(color_n), 0.18, 1.0),
			1.0
		)
	var accent := primary.lightened(0.28)
	var splash_style := "spark" if has_spark else ("heavy" if has_heavy else ("mist" if has_fast else "cocktail"))
	return {
		"cup_id": total_cups_drawn,
		"color": primary,
		"color_hex": "#" + primary.to_html(false),
		"accent_color": accent,
		"accent_hex": "#" + accent.to_html(false),
		"elements": elements,
		"viscosity": 0.85 if has_heavy else (0.35 if has_fast else 0.55),
		"splash_style": splash_style,
		"unified_cup": true,
	}


func _build_product_summary(segments: Array[Dictionary], expanded: Array[String]) -> String:
	if catalog == null:
		return "产物：直线弹"
	# 统计载体
	var carrier_order: Array[String] = []
	var carrier_counts: Dictionary = {}
	for seg in segments:
		var c := str(seg.get("carrier", "car_linear"))
		if not carrier_counts.has(c):
			carrier_order.append(c)
			carrier_counts[c] = 0
		carrier_counts[c] = int(carrier_counts[c]) + 1
	var carrier_parts: Array[String] = []
	for c in carrier_order:
		var nm := catalog.item_name(c)
		var cnt := int(carrier_counts[c])
		carrier_parts.append("%s×%d" % [nm, cnt] if cnt > 1 else nm)

	# 统计代表性元素/几何/伤害标签（最多 2 个，保持一行清爽）
	var tags: Array[String] = []
	for cid in expanded:
		var cat := catalog.item_category(cid)
		if cat in ["element_status", "geometry_expansion", "force_kinematics"]:
			var nm := catalog.item_name(cid)
			if not tags.has(nm):
				tags.append(nm)
				if tags.size() >= 2:
					break

	# 统计代表性钩子（最多 1 条）
	var hook_text := ""
	for seg in segments:
		var hooks: Array = seg.get("hooks", [])
		if not hooks.is_empty():
			var h0: Dictionary = hooks[0]
			var hname := catalog.item_name(str(h0.get("hook_id", "")))
			var pl: Array = h0.get("payload", [])
			if not pl.is_empty():
				var pname := catalog.item_name(str(pl[0]))
				hook_text = "%s→%s" % [hname, pname]
			else:
				hook_text = hname
			break

	var parts: Array[String] = [" + ".join(carrier_parts)]
	if not tags.is_empty():
		parts.append("/".join(tags))
	if not hook_text.is_empty():
		parts.append(hook_text)
	return "产物：" + " · ".join(parts)


func _build_product_signature(segments: Array[Dictionary], fire_interval: float, shots_max: int) -> String:
	var seg_strs: Array[String] = []
	for seg in segments:
		var c := str(seg.get("carrier", ""))
		var mods := ",".join(PackedStringArray(seg.get("modifiers", [])))
		var hk_parts: Array[String] = []
		for hk in seg.get("hooks", []):
			var hid := str(hk.get("hook_id", ""))
			var hsel := str(hk.get("host_selector", ""))
			var pl := ",".join(PackedStringArray(hk.get("payload", [])))
			hk_parts.append("%s(%s:%s)" % [hid, hsel, pl])
		seg_strs.append("%s[%s]{%s}" % [c, mods, ";".join(hk_parts)])
	return "%s|fi=%.2f|sh=%d" % ["|".join(seg_strs), fire_interval, shots_max]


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
		var uid := int(slot.get("uid", -1))
		for e in backpack_entries:
			if int(e["uid"]) == uid:
				e["charges_left"] = left
				break
	return true


## 推进当前杯计时（6.0 秒到期自动换杯）。返回 true 表示本帧触发了自动换杯。
func tick_cup(delta: float) -> bool:
	if is_presenting_cup():
		advance_cup_presentation(delta)
		return false
	if current_product.is_empty():
		if cup_locked:
			return false
		draw_new_cup()
		return true
	cup_elapsed += maxf(0.0, delta)
	if cup_elapsed >= cup_duration:
		if cup_locked:
			cup_elapsed = 0.0
			cup_shots_fired = 0
		elif reshuffle_after_cast:
			draw_new_cup()
		return true
	return false


func cup_shots_remaining() -> int:
	return maxi(0, cup_shots_max - cup_shots_fired)


func cup_time_remaining() -> float:
	return maxf(0.0, cup_duration - cup_elapsed)


## 使用当前编译好的 CocktailProduct 发射 1 枪（整杯每一枪发射完全一致的产物）。
func consume_cup_shot() -> Dictionary:
	if current_product.is_empty() and not cup_locked:
		draw_new_cup()
	if current_product.is_empty():
		return {"fired": false, "wait_time": BASE_FIRE_INTERVAL, "cup_finished": false}

	cup_shots_fired += 1
	total_casts += 1
	var fi := float(current_product.get("fire_interval", BASE_FIRE_INTERVAL))
	var finished := cup_shots_fired >= cup_shots_max or cup_elapsed >= cup_duration
	var executed_slots: Array[int] = []
	for s in current_cup:
		executed_slots.append(int(s.get("slot_index", 0)))

	return {
		"fired": true,
		"product": current_product,
		"segments": current_product.get("segments", []),
		"effective_cards": current_product.get("expanded_cards", []),
		"skipped_cards": current_product.get("skipped_cards", []),
		"source_slots": current_product.get("raw_slots", []),
		"executed_slots": executed_slots,
		"cast_delay": fi,
		"recharge_time": 0.0,
		"wait_time": fi,
		"wrapped": finished,
		"refreshed": int(current_product.get("refresh_bonus_shots", 0)) > 0,
		"cup_finished": finished,
		"shots_fired": cup_shots_fired,
		"shots_max": cup_shots_max,
		"shots_remaining": cup_shots_remaining(),
		"cup_time_remaining": cup_time_remaining(),
		"cup_liquid_fx": current_product.get("cup_liquid_fx", {}),
	}


## 兼容旧调用签名（内部直接走整杯产物发射）。
func cast_once(_has_near_enemy: bool = false, _is_low_hp: bool = false) -> Dictionary:
	var cur_ids: Array[String] = []
	for s in current_cup:
		cur_ids.append(str(s.get("card_id", "")))
	var prod_ids: Array = current_product.get("raw_slots", [])
	if cur_ids != prod_ids:
		current_product = compile_cup(current_cup)
		current_cocktail_name = Namer.generate(catalog, current_product)
		current_product["cocktail_name"] = current_cocktail_name
		cup_shots_max = int(current_product.get("shots_max", DEFAULT_CUP_SHOTS))
		cup_duration = float(current_product.get("cup_duration", DEFAULT_CUP_DURATION))
	return consume_cup_shot()


static func smart_default_host(event: String, has_hit_enemy: bool) -> String:
	if event == "on_hit":
		return "host_hit_enemy" if has_hit_enemy else "host_self_proj"
	if event == "on_kill":
		return "host_corpse"
	if event == "on_land" or event == "on_expire":
		return "host_ground"
	return "host_self_proj"
