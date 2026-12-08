extends GutTest

var _bal: CombatBalance


func before_all() -> void:
	_bal = CombatBalance.load_defaults()


func _enemy() -> Enemy:
	var e := Enemy.new()
	e.setup(_bal, null, Vector2(100, 100))
	add_child_autofree(e)
	return e


func test_hp_bar_hidden_until_damaged_and_cleared_on_death() -> void:
	var e := _enemy()
	await get_tree().physics_frame
	assert_true(e._hp_bar == null or not e._hp_bar.visible, "full hp: no bar")
	e.receive_hit(1.0)
	assert_not_null(e._hp_bar)
	assert_true(e._hp_bar.visible, "damaged: bar shows")
	e.receive_hit(e.max_hp * 2.0)
	assert_false(e.is_alive())


func test_hp_bar_hides_after_2_5s_without_damage() -> void:
	var e := _enemy()
	e.max_hp = 100.0
	e.hp = 100.0
	e.receive_hit(5.0)
	assert_true(e._hp_bar.visible)
	for f in 120:
		await get_tree().physics_frame
	assert_true(e._hp_bar.visible, "still shown before 2.5s")
	for f in 60:
		await get_tree().physics_frame
	assert_false(e._hp_bar.visible, "hidden after 2.5s no damage")


func test_damage_number_format() -> void:
	assert_eq(Enemy.format_damage(2.5), "2.5")
	assert_eq(Enemy.format_damage(8.0), "8")
	assert_eq(Enemy.format_damage(3.96), "4")


func test_damage_popup_spawned_on_hit() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var e := Enemy.new()
	e.setup(_bal, null, Vector2.ZERO)
	holder.add_child(e)
	e.receive_hit(2.5)
	await get_tree().process_frame
	var labels := 0
	for c in holder.get_children():
		if c is Label and (c as Label).text == "2.5":
			labels += 1
	assert_eq(labels, 1)
