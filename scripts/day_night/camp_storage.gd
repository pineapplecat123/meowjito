extends RefCounted
class_name CampStorage

## 背包 / 仓库（大箱子）/ 金币 / 吧台商店 / 空杯合成 / 炮塔数据接口。
## 杯子材料与道具分离；仓库原型不设上限；金币死亡不掉。

signal changed
signal gold_changed(gold: int)
signal materials_changed(carried: int, warehouse: int)
signal cups_changed(empty_cups: int)
signal turrets_changed
signal shop_changed

const SHAKER_UPGRADE_COSTS := [20, 40, 60]
const BACKPACK_UPGRADE_COSTS := [15, 30, 45]
const EXTRA_ENEMY_COST := 10
const SHAKER_SLOT_STEP := 1
const BACKPACK_CAP_STEP := 2

var carried_cup_materials: int = 0
var warehouse_cup_materials: int = 0
var warehouse_props: Array[String] = []
var empty_cups: int = 0
var gold: int = 0

var shaker_upgrade_level: int = 0
var backpack_upgrade_level: int = 0
var extra_enemy_tier: int = 0

## turret_id -> { "id": String, "pos": Vector2, "props": Array[String] }
var turrets: Dictionary = {}
var _next_turret_id: int = 1

var deck: AmmoDeck = null


func bind_deck(p_deck: AmmoDeck) -> void:
	deck = p_deck


func add_carried_materials(amount: int) -> int:
	var n := maxi(0, amount)
	if n <= 0:
		return 0
	carried_cup_materials += n
	materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
	changed.emit()
	return n


func add_warehouse_materials(amount: int) -> int:
	var n := maxi(0, amount)
	if n <= 0:
		return 0
	warehouse_cup_materials += n
	materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
	changed.emit()
	return n


func deposit_material(amount: int = -1) -> int:
	var want := carried_cup_materials if amount < 0 else mini(carried_cup_materials, maxi(0, amount))
	if want <= 0:
		return 0
	carried_cup_materials -= want
	warehouse_cup_materials += want
	materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
	changed.emit()
	return want


func deposit_all_materials() -> int:
	return deposit_material(-1)


func withdraw_material(amount: int = 1) -> int:
	var want := mini(warehouse_cup_materials, maxi(0, amount))
	if want <= 0:
		return 0
	warehouse_cup_materials -= want
	carried_cup_materials += want
	materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
	changed.emit()
	return want


## 把背包抽牌堆里的一件道具存进仓库。优先从 draw pile 拿。
func deposit_prop(prop_id: String) -> bool:
	if deck == null or prop_id.is_empty():
		return false
	if not deck.remove_one_from_backpack(prop_id):
		return false
	warehouse_props.append(prop_id)
	changed.emit()
	return true


## 从仓库取一件道具进背包；背包满则失败。
func withdraw_prop(prop_id: String) -> bool:
	if deck == null or prop_id.is_empty():
		return false
	var idx := warehouse_props.find(prop_id)
	if idx < 0:
		return false
	if deck.free_slots() <= 0:
		return false
	warehouse_props.remove_at(idx)
	deck.add_to_backpack(prop_id, 1)
	changed.emit()
	return true


func warehouse_prop_counts() -> Array:
	var counts: Dictionary = {}
	var order: Array[String] = []
	for id in warehouse_props:
		var k := str(id)
		if not counts.has(k):
			counts[k] = 0
			order.append(k)
		counts[k] = int(counts[k]) + 1
	order.sort()
	var out: Array = []
	for k in order:
		out.append({"id": k, "count": int(counts[k])})
	return out


func add_gold(amount: int) -> int:
	var n := maxi(0, amount)
	if n <= 0:
		return 0
	gold += n
	gold_changed.emit(gold)
	changed.emit()
	return n


func spend_gold(amount: int) -> bool:
	var n := maxi(0, amount)
	if n <= 0:
		return true
	if gold < n:
		return false
	gold -= n
	gold_changed.emit(gold)
	changed.emit()
	return true


func shaker_upgrade_cost() -> int:
	if shaker_upgrade_level >= SHAKER_UPGRADE_COSTS.size():
		return SHAKER_UPGRADE_COSTS[SHAKER_UPGRADE_COSTS.size() - 1] * (shaker_upgrade_level - SHAKER_UPGRADE_COSTS.size() + 2)
	return int(SHAKER_UPGRADE_COSTS[shaker_upgrade_level])


func backpack_upgrade_cost() -> int:
	if backpack_upgrade_level >= BACKPACK_UPGRADE_COSTS.size():
		return BACKPACK_UPGRADE_COSTS[BACKPACK_UPGRADE_COSTS.size() - 1] * (backpack_upgrade_level - BACKPACK_UPGRADE_COSTS.size() + 2)
	return int(BACKPACK_UPGRADE_COSTS[backpack_upgrade_level])


func buy_shaker_slot_upgrade() -> bool:
	var cost := shaker_upgrade_cost()
	if not spend_gold(cost):
		return false
	shaker_upgrade_level += 1
	if deck:
		deck.load_max = maxi(1, deck.load_max + SHAKER_SLOT_STEP)
	shop_changed.emit()
	changed.emit()
	return true


func buy_backpack_upgrade() -> bool:
	var cost := backpack_upgrade_cost()
	if not spend_gold(cost):
		return false
	backpack_upgrade_level += 1
	if deck:
		deck.backpack_max = maxi(1, deck.backpack_max + BACKPACK_CAP_STEP)
	shop_changed.emit()
	changed.emit()
	return true


func buy_extra_enemies() -> bool:
	if not spend_gold(EXTRA_ENEMY_COST):
		return false
	extra_enemy_tier += 1
	shop_changed.emit()
	changed.emit()
	return true


## 吧台合成：优先扣仓库杯材，不够再扣随身；1 份材料 = 1 空杯。
func craft_empty_cup() -> bool:
	if warehouse_cup_materials > 0:
		warehouse_cup_materials -= 1
	elif carried_cup_materials > 0:
		carried_cup_materials -= 1
	else:
		return false
	empty_cups += 1
	materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
	cups_changed.emit(empty_cups)
	changed.emit()
	return true


func place_turret(pos: Vector2) -> String:
	if empty_cups <= 0:
		return ""
	empty_cups -= 1
	var tid := "turret_%d" % _next_turret_id
	_next_turret_id += 1
	turrets[tid] = {
		"id": tid,
		"pos": pos,
		"props": [] as Array[String],
	}
	cups_changed.emit(empty_cups)
	turrets_changed.emit()
	changed.emit()
	return tid


func get_turret(turret_id: String) -> Dictionary:
	if not turrets.has(turret_id):
		return {}
	return (turrets[turret_id] as Dictionary).duplicate(true)


func turret_ids() -> Array[String]:
	var out: Array[String] = []
	for k in turrets.keys():
		out.append(str(k))
	out.sort()
	return out


func load_prop_into_turret(turret_id: String, prop_id: String, from_warehouse: bool = false) -> bool:
	if not turrets.has(turret_id) or prop_id.is_empty():
		return false
	var t: Dictionary = turrets[turret_id]
	if from_warehouse:
		var idx := warehouse_props.find(prop_id)
		if idx < 0:
			return false
		warehouse_props.remove_at(idx)
	else:
		if deck == null or not deck.remove_one_from_backpack(prop_id):
			return false
	var props: Array = t["props"]
	props.append(prop_id)
	t["props"] = props
	turrets[turret_id] = t
	turrets_changed.emit()
	changed.emit()
	return true


func unload_prop_from_turret(turret_id: String, prop_id: String) -> bool:
	if not turrets.has(turret_id) or prop_id.is_empty():
		return false
	var t: Dictionary = turrets[turret_id]
	var props: Array = t["props"]
	var idx := props.find(prop_id)
	if idx < 0:
		return false
	props.remove_at(idx)
	t["props"] = props
	turrets[turret_id] = t
	_return_prop_to_inventory(prop_id)
	turrets_changed.emit()
	changed.emit()
	return true


## 准备阶段收回炮塔：空杯 + 杯内道具回背包/仓库，材料不退。
func reclaim_turret(turret_id: String) -> bool:
	if not turrets.has(turret_id):
		return false
	var t: Dictionary = turrets[turret_id]
	var props: Array = t.get("props", [])
	for pid in props:
		_return_prop_to_inventory(str(pid))
	turrets.erase(turret_id)
	empty_cups += 1
	cups_changed.emit(empty_cups)
	turrets_changed.emit()
	changed.emit()
	return true


func move_turret(turret_id: String, new_pos: Vector2) -> bool:
	if not turrets.has(turret_id):
		return false
	var t: Dictionary = turrets[turret_id]
	t["pos"] = new_pos
	turrets[turret_id] = t
	turrets_changed.emit()
	changed.emit()
	return true


## 死亡掉落快照：随身杯材 + 传入的随身道具列表。清空随身杯材。金币/仓库不掉。
func take_death_loot_materials() -> int:
	var n := carried_cup_materials
	carried_cup_materials = 0
	if n > 0:
		materials_changed.emit(carried_cup_materials, warehouse_cup_materials)
		changed.emit()
	return n


func _return_prop_to_inventory(prop_id: String) -> void:
	if deck != null and deck.free_slots() > 0:
		deck.add_to_backpack(prop_id, 1)
	else:
		warehouse_props.append(prop_id)
