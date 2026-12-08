extends RefCounted
class_name DropTable

## 品质加权掉落；normal / elite / boss 概率按 catalog rules 注释落地。


## 表里没有 rules.drops 时的兜底权重。
static func quality_weights_for(kind: String) -> Dictionary:
	match kind:
		"elite":
			return {1: 0.1, 2: 0.45, 3: 0.35, 4: 0.1}
		"boss":
			return {1: 0.0, 2: 0.15, 3: 0.55, 4: 0.3}
		_:
			# normal：偏 Q1–Q2
			return {1: 0.45, 2: 0.4, 3: 0.12, 4: 0.03}


## 读 rules.drops[kind][weights_key]（v0.0.3）；只取数字品质键（如 "shaker_rare" 暂不掉杯子）。
static func catalog_quality_weights(design: DesignCatalog, kind: String, weights_key: String = "quality_weights") -> Dictionary:
	if design != null:
		var rule := design.drop_rule(kind)
		var raw: Variant = rule.get(weights_key, {})
		if typeof(raw) == TYPE_DICTIONARY and not (raw as Dictionary).is_empty():
			var out := {}
			for k in (raw as Dictionary).keys():
				if str(k).is_valid_int():
					out[int(str(k))] = float((raw as Dictionary)[k])
			if not out.is_empty():
				return out
	if weights_key == "extra_quality_weights":
		return catalog_quality_weights(design, kind)
	return quality_weights_for(kind)


static func _rule_float(design: DesignCatalog, kind: String, key: String, fallback: float) -> float:
	if design == null:
		return fallback
	var rule := design.drop_rule(kind)
	if not rule.has(key):
		return fallback
	return float(rule[key])


## 返回掉落的素材 id 列表（可能为空）。
static func roll_drops(design: DesignCatalog, kind: String, rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = []
	if design == null:
		return out
	var k := kind if design.drop_rule(kind).size() > 0 else "normal"
	var chance := _rule_float(design, k, "chance", 0.3 if k == "normal" else 1.0)
	var count := int(_rule_float(design, k, "count", 1.0))
	if rng.randf() < chance:
		for _i in maxi(0, count):
			out.append(design.pick_ingredient_by_quality(catalog_quality_weights(design, k), rng))
	var extra := _rule_float(design, k, "extra_chance", 0.0)
	if extra > 0.0 and rng.randf() < extra:
		out.append(design.pick_ingredient_by_quality(catalog_quality_weights(design, k, "extra_quality_weights"), rng))
	# 过滤空
	var cleaned: Array[String] = []
	for id in out:
		if str(id) != "":
			cleaned.append(str(id))
	return cleaned


## rules.drops[kind].quality_weights 里的 "shaker_rare" 权重（杯子掉落份额）。
static func shaker_rare_weight(design: DesignCatalog, kind: String) -> float:
	if design == null:
		return 0.0
	var raw: Variant = design.drop_rule(kind).get("quality_weights", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return 0.0
	return float((raw as Dictionary).get("shaker_rare", 0.0))


## 杯子掉落：boss 按 shaker_rare 份额；elite 小概率。池 = 全部杯子去掉本局已装备的
## （未选中的开局杯 tin/wide/flute 仍在池里；twin/mortar/atomizer 也在）。
static func roll_shaker_drop(design: DesignCatalog, kind: String, equipped_id: String, rng: RandomNumberGenerator) -> String:
	if design == null:
		return ""
	var pool := design.droppable_shaker_ids(equipped_id)
	if pool.is_empty():
		return ""
	var chance := 0.0
	var rare := shaker_rare_weight(design, kind)
	if rare > 0.0:
		var total := rare
		var raw: Variant = design.drop_rule(kind).get("quality_weights", {})
		if typeof(raw) == TYPE_DICTIONARY:
			for k in (raw as Dictionary).keys():
				if str(k).is_valid_int():
					total += float((raw as Dictionary)[k])
		chance = rare / maxf(total, 0.0001)
	elif kind == "elite":
		chance = 0.08
	if chance <= 0.0 or rng.randf() >= chance:
		return ""
	return pool[rng.randi_range(0, pool.size() - 1)]
