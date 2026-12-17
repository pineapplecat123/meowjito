extends RefCounted
class_name AmmoDeck

## 背包弹药牌库：随机抽取进调酒器，射击后进弃牌，空则洗回。

signal changed

var load_max: int = 3
var backpack_max: int = 12
var _backpack: Array[String] = []
var _discard: Array[String] = []
var _rng := RandomNumberGenerator.new()


func _init(p_load_max: int = 3, seed_value: int = -1, p_backpack_max: int = 12) -> void:
	load_max = maxi(1, p_load_max)
	backpack_max = maxi(1, p_backpack_max)
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


func clear() -> void:
	_backpack.clear()
	_discard.clear()
	changed.emit()


func add_to_backpack(ammo_id: String, count: int = 1) -> int:
	## 返回实际加入数量（受 backpack_max 限制）。
	var added := 0
	for _i in range(maxi(0, count)):
		if total_count() >= backpack_max:
			break
		_backpack.append(ammo_id)
		added += 1
	if added > 0:
		changed.emit()
	return added


func can_add(count: int = 1) -> bool:
	return total_count() + maxi(0, count) <= backpack_max


## Remove one copy of ammo_id from the draw pile. Returns true if removed.
func remove_one_from_backpack(ammo_id: String) -> bool:
	var idx := _backpack.find(ammo_id)
	if idx < 0:
		return false
	_backpack.remove_at(idx)
	changed.emit()
	return true


## Remove one copy of ammo_id from the discard pile. Returns true if removed.
func remove_one_from_discard(ammo_id: String) -> bool:
	var idx := _discard.find(ammo_id)
	if idx < 0:
		return false
	_discard.remove_at(idx)
	changed.emit()
	return true


func free_slots() -> int:
	return maxi(0, backpack_max - total_count())


func backpack_count() -> int:
	return _backpack.size()


func discard_count() -> int:
	return _discard.size()


func total_count() -> int:
	return _backpack.size() + _discard.size()


func backpack_ids() -> Array[String]:
	return _backpack.duplicate()


func discard_ids() -> Array[String]:
	return _discard.duplicate()


## 从背包随机取出最多 load_max 发；不够则取全部。背包空时先洗回弃牌。
func draw_load(max_count: int = -1) -> Array[String]:
	var want := load_max if max_count < 0 else maxi(0, max_count)
	want = mini(want, load_max)
	var drawn: Array[String] = []
	while drawn.size() < want:
		if _backpack.is_empty():
			if not _reshuffle_discard_into_backpack():
				break
		var idx := _rng.randi_range(0, _backpack.size() - 1)
		drawn.append(_backpack[idx])
		_backpack.remove_at(idx)
	changed.emit()
	return drawn


func discard_load(load_ids: Array) -> void:
	for id in load_ids:
		_discard.append(str(id))
	changed.emit()


func _reshuffle_discard_into_backpack() -> bool:
	if _discard.is_empty():
		return false
	for id in _discard:
		_backpack.append(id)
	_discard.clear()
	_shuffle_backpack()
	return true


func _shuffle_backpack() -> void:
	for i in range(_backpack.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := _backpack[i]
		_backpack[i] = _backpack[j]
		_backpack[j] = tmp


## 按素材 id 统计张数：背包抽牌堆 + 弃牌堆 + 额外传入（如本轮已抽出的装填）。
## 返回 [{id, count}]，按 id 排序。只读。
func owned_counts(extra: Array = []) -> Array:
	var counts: Dictionary = {}
	var order: Array[String] = []
	for src in [_backpack, _discard, extra]:
		for id in src:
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
