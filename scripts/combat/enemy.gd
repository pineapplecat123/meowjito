extends CharacterBody2D
class_name Enemy

## 基础近战怪：持续朝玩家靠近，接触造成伤害；可挂灼烧/减速。
## charm 魅惑（策反）：被魅惑期间视为玩家盟友——不追玩家、不伤玩家，改追最近的未魅惑敌人并接触伤害它。
## 取舍（v0）：魅惑中的敌人仍会被玩家子弹命中并受伤（以撒魅惑敌人同样可被玩家打死；时长只有 0.5–1.4s）。

signal died(enemy: Enemy)

var max_hp: float = 20.0
var hp: float = 20.0
var move_speed: float = 90.0
var radius: float = 18.0
var contact_damage: float = 10.0
var contact_cooldown: float = 0.5
var color: Color = Color(0.35, 0.75, 0.95, 1.0)
var tier: String = "normal" ## normal / elite / boss（掉落用）
## Sandbox training dummy: stands still and never deals contact damage.
var immobile: bool = false
var deals_contact_damage: bool = true

var _player: Node2D
var _contact_timer: float = 0.0
var _alive: bool = true
var _visual: ColorRect
var _hitbox: Area2D
var _base_speed: float = 90.0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _burn_dps: float = 0.0
var _burn_timer: float = 0.0
var _charm_timer: float = 0.0
var _freeze_timer: float = 0.0
var _poison_dps: float = 0.0
var _poison_timer: float = 0.0
var _mark_timer: float = 0.0
var _mark_vuln: float = 0.0
var _mark_source: int = 0 ## instance id of the bullet that applied the brand (its own later hits get no bonus)
var _charm_mark: Node2D
## 血条（受伤后才显示；满血或 2.5s 无伤隐藏；死亡立刻清）
var _hp_bar: _HpBar
var _hp_bar_timer: float = 0.0
var _popup_seq: int = 0
var _hit_tween: Tween

const CHARM_TINT := Color(0.957, 0.561, 0.694, 1.0) ## #F48FB1 魅粉
const HP_BAR_GAP := 10.0 ## 血条底边离怪顶（半径上）的距离，8–12
const HP_BAR_HEIGHT := 4.5
const HP_BAR_HIDE_AFTER := 2.5
const DMG_POPUP_RISE := 40.0
const DMG_POPUP_TIME := 0.7


func setup(bal: CombatBalance, player: Node2D, pos: Vector2, p_tier: String = "normal") -> void:
	_player = player
	global_position = pos
	tier = p_tier
	max_hp = bal.get_float("enemy", "max_hp", 20.0)
	hp = max_hp
	move_speed = bal.get_float("enemy", "move_speed", 90.0)
	_base_speed = move_speed
	radius = bal.get_float("enemy", "radius", 18.0)
	contact_damage = bal.get_float("enemy", "contact_damage", 10.0)
	contact_cooldown = bal.get_float("enemy", "contact_cooldown", 0.5)
	color = bal.get_color("enemy", "color", color)
	immobile = false
	deals_contact_damage = true


## Sandbox dummy: fixed pose, huge HP, no contact damage.
func setup_training_dummy(bal: CombatBalance, player: Node2D, pos: Vector2, hp_value: float = 9999.0) -> void:
	setup(bal, player, pos, "elite")
	max_hp = hp_value
	hp = hp_value
	move_speed = 0.0
	_base_speed = 0.0
	contact_damage = 0.0
	immobile = true
	deals_contact_damage = false
	radius = maxf(radius, 28.0)
	color = Color(0.55, 0.35, 0.28, 1.0)
	if _visual:
		_visual.color = color
		_visual.size = Vector2(radius, radius) * 2.0
		_visual.position = -_visual.size * 0.5


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


func apply_slow(factor: float, duration: float) -> void:
	if duration <= 0.0:
		return
	_slow_factor = minf(_slow_factor, clampf(factor, 0.15, 1.0))
	_slow_timer = maxf(_slow_timer, duration)


func apply_burn(dps: float, duration: float) -> void:
	if duration <= 0.0 or dps <= 0.0:
		return
	_burn_dps = maxf(_burn_dps, dps)
	_burn_timer = maxf(_burn_timer, duration)


func apply_charm(duration: float) -> void:
	if duration <= 0.0 or not _alive:
		return
	_charm_timer = maxf(_charm_timer, duration)
	_refresh_charm_visual()


func apply_freeze(duration: float) -> void:
	## freeze: hard stun. Stops movement; does not touch _slow_factor.
	if duration <= 0.0 or not _alive:
		return
	_freeze_timer = maxf(_freeze_timer, duration)


func is_frozen() -> bool:
	return _alive and _freeze_timer > 0.0


func freeze_time_left() -> float:
	return _freeze_timer


func apply_poison(dps: float, duration: float) -> void:
	## poison: sustained DoT with its own timer/dps, independent of burn.
	if duration <= 0.0 or dps <= 0.0 or not _alive:
		return
	_poison_dps = maxf(_poison_dps, dps)
	_poison_timer = maxf(_poison_timer, duration)


func is_poisoned() -> bool:
	return _alive and _poison_timer > 0.0 and _poison_dps > 0.0


func is_burning() -> bool:
	return _alive and _burn_timer > 0.0 and _burn_dps > 0.0


func apply_mark(duration: float, vuln: float, source: int = 0) -> void:
	## mark: refresh duration on reapply; keep the stronger vuln if one is already there.
	if duration <= 0.0 or vuln <= 0.0 or not _alive:
		return
	if not is_marked():
		_mark_source = source
	_mark_timer = maxf(_mark_timer, duration)
	_mark_vuln = maxf(_mark_vuln, vuln)


func is_marked() -> bool:
	return _alive and _mark_timer > 0.0 and _mark_vuln > 0.0


func mark_vuln() -> float:
	return _mark_vuln if is_marked() else 0.0


func mark_vuln_for(source: int) -> float:
	## Bonus for a hit from `source`. The bullet that applied the brand gets no bonus on its own later hits.
	if not is_marked():
		return 0.0
	if source != 0 and source == _mark_source:
		return 0.0
	return _mark_vuln


func is_charmed() -> bool:
	return _alive and _charm_timer > 0.0


func charm_time_left() -> float:
	return _charm_timer


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 2
	collision_mask = 0
	var shape := CircleShape2D.new()
	shape.radius = radius
	var cs := CollisionShape2D.new()
	cs.shape = shape
	add_child(cs)
	_visual = ColorRect.new()
	_visual.color = color
	_visual.size = Vector2(radius, radius) * 2.0
	_visual.position = -_visual.size * 0.5
	add_child(_visual)
	_hitbox = Area2D.new()
	_hitbox.collision_layer = 0
	_hitbox.collision_mask = 1 ## 玩家
	_hitbox.monitoring = true
	_hitbox.monitorable = true
	var hs := CollisionShape2D.new()
	var hshape := CircleShape2D.new()
	hshape.radius = radius
	hs.shape = hshape
	_hitbox.add_child(hs)
	add_child(_hitbox)
	_hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_contact_timer = maxf(0.0, _contact_timer - delta)
	_tick_status(delta)
	if not _alive:
		return
	if immobile or is_frozen():
		velocity = Vector2.ZERO
		return
	var spd := _base_speed * _slow_factor
	if is_charmed():
		_tick_charmed(spd)
		return
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method("is_alive") and not _player.is_alive():
		velocity = Vector2.ZERO
		return
	var dir := Targeting.direction_toward(global_position, _player.global_position)
	velocity = dir * spd
	move_and_slide()
	_try_contact_damage()


## 魅惑中：追最近的未魅惑敌人；贴上就按接触伤害打它。没有可打的敌人就原地等。不碰玩家。
func _tick_charmed(spd: float) -> void:
	var target := _nearest_hostile_enemy()
	if target == null:
		velocity = Vector2.ZERO
		return
	var dir := Targeting.direction_toward(global_position, target.global_position)
	velocity = dir * spd
	move_and_slide()
	if _contact_timer > 0.0:
		return
	var reach := radius + target.radius + 2.0
	if global_position.distance_to(target.global_position) <= reach and target.is_alive():
		target.receive_hit(contact_damage)
		_contact_timer = contact_cooldown


func _nearest_hostile_enemy() -> Enemy:
	if not is_inside_tree():
		return null
	var best: Enemy = null
	var best_d2 := INF
	for n in get_tree().get_nodes_in_group("enemies"):
		if n == self or not (n is Enemy):
			continue
		var e := n as Enemy
		if not e.is_alive() or e.is_charmed():
			continue
		var d2 := global_position.distance_squared_to(e.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = e
	return best


func _tick_hp_bar(delta: float) -> void:
	if _hp_bar == null or not is_instance_valid(_hp_bar) or not _hp_bar.visible:
		return
	_hp_bar_timer -= delta
	if _hp_bar_timer <= 0.0 or hp >= max_hp - 0.001:
		_hp_bar.visible = false


func _show_hp_bar(hp_before: float = -1.0) -> void:
	if not _alive:
		return
	if _hp_bar == null or not is_instance_valid(_hp_bar):
		_hp_bar = _HpBar.new()
		_hp_bar.enemy = self
		_hp_bar.z_index = 5
		add_child(_hp_bar)
	_hp_bar.visible = hp < max_hp - 0.001
	_hp_bar_timer = HP_BAR_HIDE_AFTER
	if hp_before >= 0.0:
		_hp_bar.note_damage(hp_before)
	_hp_bar.queue_redraw()


static func format_damage(amount: float) -> String:
	## 整数直接显示整数；否则一位小数
	if absf(amount - roundf(amount)) < 0.05:
		return str(int(roundf(amount)))
	return "%.1f" % amount


func _spawn_damage_popup(amount: float) -> void:
	if not is_inside_tree():
		return
	var lbl := Label.new()
	lbl.text = format_damage(amount)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.z_index = 30
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiFont.apply_to_control(lbl, 30)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.72, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.05, 0.02, 0.95))
	lbl.add_theme_constant_override("outline_size", 6)
	var parent := get_parent()
	if parent == null:
		lbl.free()
		return
	parent.add_child(lbl)
	var offsets := [0.0, -16.0, 16.0, -8.0, 8.0]
	var ox: float = offsets[_popup_seq % offsets.size()]
	_popup_seq += 1
	lbl.size = Vector2(72.0, 40.0)
	lbl.pivot_offset = lbl.size * 0.5
	var start := global_position + Vector2(ox - 36.0, -radius - HP_BAR_GAP - HP_BAR_HEIGHT - 52.0)
	lbl.global_position = start
	lbl.scale = Vector2(0.45, 0.45)
	var drift := Vector2(ox * 0.35, -DMG_POPUP_RISE - 12.0)
	var tw := lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "scale", Vector2(1.28, 1.28), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "global_position", start + drift, DMG_POPUP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, DMG_POPUP_TIME * 0.55).set_delay(DMG_POPUP_TIME * 0.45).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(lbl.queue_free)


func _tick_status(delta: float) -> void:
	_tick_hp_bar(delta)
	if _slow_timer > 0.0:
		_slow_timer = maxf(0.0, _slow_timer - delta)
		if _slow_timer <= 0.0:
			_slow_factor = 1.0
	if _charm_timer > 0.0:
		_charm_timer = maxf(0.0, _charm_timer - delta)
		if _charm_timer <= 0.0:
			_refresh_charm_visual()
	if _freeze_timer > 0.0:
		_freeze_timer = maxf(0.0, _freeze_timer - delta)
	if _mark_timer > 0.0:
		_mark_timer = maxf(0.0, _mark_timer - delta)
		if _mark_timer <= 0.0:
			_mark_vuln = 0.0
			_mark_source = 0
	if _burn_timer > 0.0 and _burn_dps > 0.0:
		_burn_timer = maxf(0.0, _burn_timer - delta)
		receive_hit(_burn_dps * delta, false)  # 灼烧逐帧微量伤害：不逐帧弹数字
		if _burn_timer <= 0.0:
			_burn_dps = 0.0
	if _alive and _poison_timer > 0.0 and _poison_dps > 0.0:
		_poison_timer = maxf(0.0, _poison_timer - delta)
		receive_hit(_poison_dps * delta, false)  # poison tick: no per-frame popup
		if _poison_timer <= 0.0:
			_poison_dps = 0.0


func receive_hit(amount: float, show_popup: bool = true) -> void:
	if not _alive:
		return
	var before := hp
	hp -= amount
	if amount > 0.0:
		_show_hp_bar(before)
		if show_popup:
			_spawn_damage_popup(amount)
			_play_hit_feedback()
	if hp <= 0.0:
		_die()


func _play_hit_feedback() -> void:
	if _visual == null:
		return
	_visual.pivot_offset = _visual.size * 0.5
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	_visual.color = Color(1.0, 1.0, 1.0, 1.0)
	_visual.scale = Vector2(1.32, 0.70)
	_hit_tween = create_tween()
	_hit_tween.set_parallel(true)
	_hit_tween.tween_property(_visual, "color", _base_display_color(), 0.16).set_ease(Tween.EASE_OUT)
	_hit_tween.tween_property(_visual, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _try_contact_damage() -> void:
	if _contact_timer > 0.0 or _hitbox == null:
		return
	for body in _hitbox.get_overlapping_bodies():
		_apply_contact(body)


func _on_hitbox_body_entered(body: Node) -> void:
	_apply_contact(body)


func _apply_contact(body: Node) -> void:
	if not _alive or not deals_contact_damage or _contact_timer > 0.0 or is_charmed() or is_frozen():
		return
	if body != null and body.has_method("receive_hit") and body.has_method("is_alive") and body.is_alive():
		body.receive_hit(contact_damage)
		_contact_timer = contact_cooldown


func _die() -> void:
	_alive = false
	if _hp_bar != null and is_instance_valid(_hp_bar):
		_hp_bar.visible = false
	died.emit(self)
	queue_free()


func _base_display_color() -> Color:
	if is_charmed():
		return color.lerp(CHARM_TINT, 0.8)
	return color


func _refresh_charm_visual() -> void:
	if _visual:
		_visual.color = _base_display_color()
	if is_charmed():
		if _charm_mark == null or not is_instance_valid(_charm_mark):
			_charm_mark = _CharmHeart.new()
			_charm_mark.position = Vector2(0.0, -radius - HP_BAR_GAP - HP_BAR_HEIGHT - 12.0)
			add_child(_charm_mark)
		_charm_mark.visible = true
	elif _charm_mark != null and is_instance_valid(_charm_mark):
		_charm_mark.visible = false


## 头顶小粉心，标记魅惑状态。
class _CharmHeart extends Node2D:
	func _draw() -> void:
		var c := Enemy.CHARM_TINT
		var outline := Color(0.45, 0.1, 0.25, 0.9)
		var r := 5.5
		draw_circle(Vector2(-r * 0.55, -r * 0.25), r * 0.62, c)
		draw_circle(Vector2(r * 0.55, -r * 0.25), r * 0.62, c)
		draw_colored_polygon(PackedVector2Array([
			Vector2(-r * 1.12, -r * 0.05), Vector2(r * 1.12, -r * 0.05), Vector2(0.0, r * 1.25)
		]), c)
		draw_arc(Vector2(-r * 0.55, -r * 0.25), r * 0.62, PI * 0.8, PI * 1.9, 10, outline, 1.4, true)
		draw_arc(Vector2(r * 0.55, -r * 0.25), r * 0.62, PI * 1.1, PI * 2.2, 10, outline, 1.4, true)


## 怪头顶血条：宽≈直径，底暗 + 绿/黄/红比例；刚掉的血量用亮色拖影慢慢跟上。
class _HpBar extends Node2D:
	var enemy: Enemy
	var chip_ratio: float = 1.0
	var chip_wait: float = 0.0
	var punch: float = 0.0

	func note_damage(hp_before: float) -> void:
		if enemy == null or not is_instance_valid(enemy):
			return
		var before := clampf(hp_before / maxf(0.001, enemy.max_hp), 0.0, 1.0)
		chip_ratio = maxf(chip_ratio, before)
		chip_wait = 0.18
		punch = 1.0

	func _process(delta: float) -> void:
		if not visible or enemy == null or not is_instance_valid(enemy):
			return
		var ratio := clampf(enemy.hp / maxf(0.001, enemy.max_hp), 0.0, 1.0)
		if chip_wait > 0.0:
			chip_wait -= delta
		elif chip_ratio > ratio:
			chip_ratio = move_toward(chip_ratio, ratio, delta * 1.6)
		if punch > 0.0:
			punch = move_toward(punch, 0.0, delta * 6.0)
		queue_redraw()

	func _draw() -> void:
		if enemy == null or not is_instance_valid(enemy):
			return
		var w := enemy.radius * 2.0 + 6.0
		var h := 7.0 + punch * 2.0
		var top := -enemy.radius - Enemy.HP_BAR_GAP - h
		var rect := Rect2(Vector2(-w * 0.5, top), Vector2(w, h))
		_round_rect(rect.grow(1.6), Color(0.04, 0.03, 0.03, 0.95))
		_round_rect(rect, Color(0.16, 0.12, 0.12, 0.92))
		var ratio := clampf(enemy.hp / maxf(0.001, enemy.max_hp), 0.0, 1.0)
		if chip_ratio > ratio + 0.004:
			_round_rect(Rect2(rect.position, Vector2(w * chip_ratio, h)), Color(1.0, 0.93, 0.78, 0.95))
		if ratio <= 0.0:
			return
		var fill := Color(0.32, 0.86, 0.38, 1.0)
		if ratio <= 0.28:
			fill = Color(0.95, 0.32, 0.28, 1.0)
		elif ratio <= 0.55:
			fill = Color(0.98, 0.82, 0.22, 1.0)
		_round_rect(Rect2(rect.position, Vector2(maxf(h, w * ratio), h)), fill)

	func _round_rect(rect: Rect2, color: Color) -> void:
		var r := rect.size.y * 0.5
		if rect.size.x <= 1.0 or rect.size.y <= 0.5:
			return
		if rect.size.x <= rect.size.y + 0.5:
			draw_circle(rect.get_center(), r, color)
			return
		draw_rect(Rect2(rect.position + Vector2(r, 0.0), Vector2(rect.size.x - r * 2.0, rect.size.y)), color, true)
		draw_circle(Vector2(rect.position.x + r, rect.position.y + r), r, color)
		draw_circle(Vector2(rect.end.x - r, rect.position.y + r), r, color)
