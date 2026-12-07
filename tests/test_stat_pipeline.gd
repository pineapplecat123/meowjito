extends GutTest


func test_add_then_multiply_order() -> void:
	var base := {StatIds.DAMAGE: 10.0}
	var mods: Array = [
		StatModifier.new(StatModifier.Stage.MULTIPLY, StatIds.DAMAGE, 2.0, "b", 1),
		StatModifier.new(StatModifier.Stage.ADD, StatIds.DAMAGE, 5.0, "a", 0),
	]
	var result := StatPipeline.resolve(base, mods)
	# (10 + 5) * 2 = 30，即使 multiply 在数组里先出现
	assert_eq(float(result[StatIds.DAMAGE]), 30.0)


func test_override_wins_after_multiply() -> void:
	var base := {StatIds.DAMAGE: 10.0}
	var mods: Array = [
		StatModifier.new(StatModifier.Stage.ADD, StatIds.DAMAGE, 5.0, "a", 0),
		StatModifier.new(StatModifier.Stage.MULTIPLY, StatIds.DAMAGE, 2.0, "b", 1),
		StatModifier.new(StatModifier.Stage.OVERRIDE, StatIds.DAMAGE, 7.0, "c", 2),
	]
	var result := StatPipeline.resolve(base, mods)
	assert_eq(float(result[StatIds.DAMAGE]), 7.0)


func test_stable_sort_by_source_id() -> void:
	var base := {StatIds.DAMAGE: 0.0}
	var mods: Array = [
		StatModifier.new(StatModifier.Stage.ADD, StatIds.DAMAGE, 1.0, "z_item", 0),
		StatModifier.new(StatModifier.Stage.ADD, StatIds.DAMAGE, 2.0, "a_item", 0),
	]
	var result := StatPipeline.resolve(base, mods)
	assert_eq(float(result[StatIds.DAMAGE]), 3.0)
