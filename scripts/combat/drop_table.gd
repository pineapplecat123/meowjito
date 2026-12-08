extends RefCounted
class_name DropTable

## 品质加权掉落；normal / elite / boss 概率按 catalog rules 注释落地。


static func quality_weights_for(kind: String) -> Dictionary:
	match kind:
		"elite":
			return {1: 0.1, 2: 0.45, 3: 0.35, 4: 0.1}
		"boss":
			return {1: 0.0, 2: 0.15, 3: 0.55, 4: 0.3}
		_:
			# normal：偏 Q1–Q2
			return {1: 0.45, 2: 0.4, 3: 0.12, 4: 0.03}


## 返回掉落的素材 id 列表（可能为空）。
static func roll_drops(design: DesignCatalog, kind: String, rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = []
	if design == null:
		return out
	match kind:
		"elite":
			out.append(design.pick_ingredient_by_quality(quality_weights_for("elite"), rng))
			if rng.randf() < 0.2:
				out.append(design.pick_ingredient_by_quality(quality_weights_for("elite"), rng))
		"boss":
			out.append(design.pick_ingredient_by_quality(quality_weights_for("boss"), rng))
		_:
			if rng.randf() < 0.3:
				out.append(design.pick_ingredient_by_quality(quality_weights_for("normal"), rng))
	# 过滤空
	var cleaned: Array[String] = []
	for id in out:
		if str(id) != "":
			cleaned.append(str(id))
	return cleaned
