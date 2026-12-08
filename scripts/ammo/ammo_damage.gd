extends RefCounted
class_name AmmoDamage

## 弹药伤害纯函数，便于单测。


static func damage_for_load(ammo_id: String, load_ids: Array) -> float:
	## 橘子瓣：同一次装填里该弹药数量 = 每发伤害。
	match ammo_id:
		"orange_slice":
			return float(_count_id(load_ids, "orange_slice"))
		_:
			## 未知弹药默认按装填中同 id 数量（可扩展入口）。
			return float(maxi(1, _count_id(load_ids, ammo_id)))


static func _count_id(load_ids: Array, ammo_id: String) -> int:
	var n := 0
	for id in load_ids:
		if str(id) == ammo_id:
			n += 1
	return n
