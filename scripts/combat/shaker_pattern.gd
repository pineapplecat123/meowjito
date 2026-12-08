extends RefCounted
class_name ShakerPattern

## 杯子弹道 pattern → 相对瞄准方向的一组发射方向。未知 pattern 回退 straight。


static func directions(pattern: String, aim: Vector2, spread: float = 0.22) -> Array[Vector2]:
	var base := aim.normalized() if aim.length_squared() > 0.0001 else Vector2.RIGHT
	var p := pattern.strip_edges().to_lower()
	var out: Array[Vector2] = []
	match p:
		"straight", "":
			out.append(base)
		"split3":
			out.append(base.rotated(-spread))
			out.append(base)
			out.append(base.rotated(spread))
		"dual":
			var perp := base.orthogonal().normalized() * 10.0
			# 双道：同向，略带外张
			out.append(base.rotated(-spread * 0.35))
			out.append(base.rotated(spread * 0.35))
			# perp 仅语义占位，方向已外张
			perp = perp
		"cone5":
			for i in 5:
				var t := float(i) / 4.0
				var ang := lerpf(-spread * 1.35, spread * 1.35, t)
				out.append(base.rotated(ang))
		_:
			# 未知 pattern → straight 兜底，不拖主路径
			out.append(base)
	return out


static func projectiles_per_shot(pattern: String) -> int:
	return directions(pattern, Vector2.RIGHT).size()
