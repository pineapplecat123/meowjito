extends CharacterBody2D
class_name Enemy

## 怪物基类（兼容旧版默认怪 + 数据驱动 19 只怪物目录）：
## 支持 4 白天野外怪、7 七宗罪小 Boss、8 夜晚恶魔（含大恶魔三阶段 Boss）。
## 仍完整支持 charm 魅惑、freeze 冰冻、burn/poison 持续伤、mark 易伤、血条与伤害数字。

signal died(enemy: Enemy)

## 沙盘遥测钩子：非空时每次实际受伤都会回调（正式局保持为空，零开销）。
static var sandbox_damage_hook: Callable = Callable()
signal damaged(enemy: Enemy, amount: float, hit_dir: Vector2, armor_reduced: bool)
signal escaped(enemy: Enemy)
signal wine_dropped(enemy: Enemy, drop_pos: Vector2)
signal summon_requested(enemy: Enemy, summon_id: String, count: int)

var enemy_id: String = ""
var enemy_name: String = ""
var faction: String = "" ## day_wild / day_sin_boss / night_demon
var phase_tag: String = "" ## day / night
var enemy_def: Dictionary = {}
var behavior: Dictionary = {}
var drops_def: Dictionary = {}

var max_hp: float = 20.0
var hp: float = 20.0
var move_speed: float = 90.0
var radius: float = 18.0
var contact_damage: float = 10.0
var contact_cooldown: float = 0.5
var skill_damage: float = 0.0
var color: Color = Color(0.35, 0.75, 0.95, 1.0)
var tier: String = "normal" ## normal / elite / miniboss / boss
## Sandbox training dummy: stands still and never deals contact damage.
var immobile: bool = false
var deals_contact_damage: bool = true

## 昼夜与营地上下文（供偷酒/逃跑/风筝/大恶魔使用）
var day_night: DayNightCycle = null
var bar_center: Vector2 = Vector2.ZERO
var effect_container: Node = null
var is_wine_demon: bool = false
var carrying_bottle: bool = false
var carried_bottles: int = 0
var steal_radius: float = 56.0
var show_nameplate: bool = false

## 行为运行时状态（对外可读便于测试与视觉渲染）
var facing_dir: Vector2 = Vector2.RIGHT
var burrowed: bool = false
var asleep: bool = false
var devour_stacks: int = 0
var devoured_props: Array[String] = []
var devoured_mob_count: int = 0
var archdemon_phase: int = 1
var last_damage_taken: float = 0.0

var _player: Node2D
var _contact_timer: float = 0.0
var _alive: bool = true
var _visual: ColorRect
var _hitbox: Area2D
var _body_shape: CircleShape2D
var _hitbox_shape: CircleShape2D
var _base_speed: float = 90.0
var _base_radius: float = 18.0
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _burn_dps: float = 0.0
var _burn_timer: float = 0.0
var _charm_timer: float = 0.0
var _freeze_timer: float = 0.0
var slam_lift_height: float = 0.0
var _slam_active: bool = false
var _slam_timer: float = 0.0
var _slam_duration: float = 0.42
var _slam_peak: float = 95.0
var _poison_dps: float = 0.0
var _poison_timer: float = 0.0
var _mark_timer: float = 0.0
var _mark_vuln: float = 0.0
var _mark_source: int = 0
var _charm_mark: Node2D
var _hp_bar: _HpBar
var _hp_bar_timer: float = 0.0
var _popup_seq: int = 0
var _hit_visual_t: float = 0.0
const DMG_POPUP_POOL_SIZE := 24
const DMG_POPUP_COALESCE_WINDOW := 0.18
const DMG_POPUP_CULL_MARGIN_PX := 80.0
static var popup_alloc_count: int = 0
static var popup_coalesced_count: int = 0
static var popup_culled_count: int = 0
static var suppress_2d_draw: bool = false

class _DamagePopupPool extends Node:
	var labels: Array[Label] = []
	var ages: PackedFloat32Array = PackedFloat32Array()
	var active: PackedByteArray = PackedByteArray()
	var amounts: PackedFloat32Array = PackedFloat32Array()
	var owner_ids: PackedInt64Array = PackedInt64Array()
	var starts: PackedVector2Array = PackedVector2Array()
	var drifts: PackedVector2Array = PackedVector2Array()
	var next_slot: int = 0
	var active_count: int = 0
	var _frame_id: int = -1
	var _updates_this_frame: int = 0
	const MAX_UPDATES_PER_FRAME := 4

	func _ready() -> void:
		set_process(false)

	func _ensure_slot(idx: int) -> Label:
		while labels.size() <= idx:
			var lbl := Label.new()
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lbl.z_index = 30
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			UiFont.apply_to_control(lbl, 30)
			lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.72, 1.0))
			lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.05, 0.02, 0.95))
			lbl.add_theme_constant_override("outline_size", 6)
			lbl.size = Vector2(72.0, 40.0)
			lbl.pivot_offset = lbl.size * 0.5
			lbl.visible = false
			var host := get_parent()
			if host != null:
				host.add_child(lbl)
			else:
				add_child(lbl)
			labels.append(lbl)
			ages.append(0.0)
			active.append(0)
			amounts.append(0.0)
			owner_ids.append(0)
			starts.append(Vector2.ZERO)
			drifts.append(Vector2.ZERO)
			Enemy.popup_alloc_count += 1
		return labels[idx]

	func show_popup(enemy_oid: int, amount: float, start_pos: Vector2, drift: Vector2) -> void:
		var now_us := Time.get_ticks_usec()
		if now_us - _frame_id >= 14000:
			_frame_id = now_us
			_updates_this_frame = 0
		if _updates_this_frame >= MAX_UPDATES_PER_FRAME:
			# Still coalesce amount silently if slot exists, avoid HarfBuzz Label.text reshapes
			for i in range(labels.size()):
				if active[i] == 1 and owner_ids[i] == enemy_oid and ages[i] <= Enemy.DMG_POPUP_COALESCE_WINDOW:
					amounts[i] += amount
					Enemy.popup_coalesced_count += 1
					return
			Enemy.popup_culled_count += 1
			return
		_updates_this_frame += 1
		for i in range(labels.size()):
			if active[i] == 1 and owner_ids[i] == enemy_oid and ages[i] <= Enemy.DMG_POPUP_COALESCE_WINDOW:
				amounts[i] += amount
				ages[i] = minf(ages[i], 0.04)
				var lbl := labels[i]
				lbl.text = Enemy.format_damage(amounts[i])
				lbl.scale = Vector2(1.34, 1.34)
				Enemy.popup_coalesced_count += 1
				return
		var slot := -1
		for i in range(labels.size()):
			if active[i] == 0:
				slot = i
				break
		if slot == -1:
			if labels.size() < Enemy.DMG_POPUP_POOL_SIZE:
				slot = labels.size()
			else:
				slot = next_slot % Enemy.DMG_POPUP_POOL_SIZE
				next_slot = (next_slot + 1) % Enemy.DMG_POPUP_POOL_SIZE
		var lbl := _ensure_slot(slot)
		if active[slot] == 0:
			active_count += 1
		active[slot] = 1
		ages[slot] = 0.0
		amounts[slot] = amount
		owner_ids[slot] = enemy_oid
		starts[slot] = start_pos
		drifts[slot] = drift
		lbl.text = Enemy.format_damage(amount)
		lbl.global_position = start_pos
		lbl.scale = Vector2(0.45, 0.45)
		lbl.modulate = Color(1.0, 1.0, 1.0, 1.0)
		lbl.visible = true
		set_process(true)

	func _process(delta: float) -> void:
		if active_count <= 0:
			set_process(false)
			return
		var dur := Enemy.DMG_POPUP_TIME
		var alive_now := 0
		for i in range(labels.size()):
			if active[i] == 0:
				continue
			var age := ages[i] + delta
			ages[i] = age
			var lbl := labels[i]
			if age >= dur:
				active[i] = 0
				lbl.visible = false
				continue
			alive_now += 1
			var t := clampf(age / maxf(0.01, dur), 0.0, 1.0)
			var ease_out := 1.0 - (1.0 - t) * (1.0 - t)
			lbl.global_position = starts[i] + drifts[i] * ease_out
			var sc := lerpf(0.45, 1.28, minf(1.0, age / 0.10)) if age < 0.10 else lerpf(1.28, 1.0, clampf((age - 0.10) / 0.12, 0.0, 1.0))
			lbl.scale = Vector2(sc, sc)
			var alpha := 1.0 if t < 0.45 else clampf(1.0 - (t - 0.45) / 0.55, 0.0, 1.0)
			lbl.modulate.a = alpha
		active_count = alive_now
		if active_count <= 0:
			set_process(false)
var _hit_tween: Tween
var _hit_flash: float = 0.0
var last_hit_dir: Vector2 = Vector2.ZERO
var last_hit_armored: bool = false
var _hit_seq: int = 0
var _body_squash: Vector2 = Vector2.ONE
var _anim_t: float = 0.0
var _name_label: Label = null

## 各类行为计时器
var _rng := RandomNumberGenerator.new()
var _wander_dir: Vector2 = Vector2.RIGHT
var _wander_timer: float = 0.0
var _aggroed: bool = false
var _shell_guard_timer: float = 0.0
var _flee_elapsed: float = 0.0
var _flee_dir: Vector2 = Vector2.ZERO
var _skill_timer: float = 0.0
var _roll_timer: float = 0.0
var _roll_dir: Vector2 = Vector2.RIGHT
var _wrath_state: String = "chase" ## chase / windup / charge
var _wrath_state_timer: float = 0.0
var _wrath_charge_dir: Vector2 = Vector2.RIGHT
var _zigzag_timer: float = 0.0
var _zigzag_sign: float = 1.0
var _archdemon_p3_stolen: bool = false

const CHARM_TINT := Color(0.957, 0.561, 0.694, 1.0)
const HP_BAR_GAP := 10.0
const HP_BAR_HEIGHT := 4.5
const HP_BAR_HIDE_AFTER := 2.5
const DMG_POPUP_RISE := 40.0
const DMG_POPUP_TIME := 0.7


func setup(bal: CombatBalance, player: Node2D, pos: Vector2, p_tier: String = "normal") -> void:
	_player = player
	global_position = pos
	tier = p_tier
	enemy_id = ""
	enemy_name = ""
	faction = ""
	phase_tag = ""
	enemy_def = {}
	behavior = {}
	drops_def = {}
	max_hp = bal.get_float("enemy", "max_hp", 20.0)
	hp = max_hp
	move_speed = bal.get_float("enemy", "move_speed", 90.0)
	_base_speed = move_speed
	radius = bal.get_float("enemy", "radius", 18.0)
	_base_radius = radius
	contact_damage = bal.get_float("enemy", "contact_damage", 10.0)
	contact_cooldown = bal.get_float("enemy", "contact_cooldown", 0.5)
	skill_damage = 0.0
	color = bal.get_color("enemy", "color", color)
	immobile = false
	deals_contact_damage = true
	is_wine_demon = false
	carrying_bottle = false
	carried_bottles = 0
	burrowed = false
	asleep = false
	devour_stacks = 0
	devoured_props.clear()
	devoured_mob_count = 0
	archdemon_phase = 1
	_archdemon_p3_stolen = false
	_rng.randomize()
	_sync_body_shapes()


func setup_from_catalog(
	def: Dictionary,
	player: Node2D,
	pos: Vector2,
	p_day_night: DayNightCycle = null,
	p_bar_center: Vector2 = Vector2.ZERO,
	p_effect_container: Node = null
) -> void:
	_player = player
	global_position = pos
	day_night = p_day_night
	bar_center = p_bar_center
	effect_container = p_effect_container
	enemy_def = def.duplicate(true)
	enemy_id = str(def.get("id", ""))
	enemy_name = str(def.get("name", enemy_id))
	faction = str(def.get("faction", ""))
	phase_tag = str(def.get("phase", ""))
	tier = str(def.get("tier", "normal"))
	max_hp = maxf(1.0, float(def.get("max_hp", 10.0)))
	hp = max_hp
	move_speed = maxf(0.0, float(def.get("move_speed", 80.0)))
	_base_speed = move_speed
	radius = maxf(8.0, float(def.get("radius", 18.0)))
	_base_radius = radius
	contact_damage = maxf(0.0, float(def.get("contact_damage", 6.0)))
	contact_cooldown = maxf(0.1, float(def.get("contact_cooldown", 0.6)))
	skill_damage = maxf(0.0, float(def.get("skill_damage", 0.0)))
	var hex := str(def.get("placeholder_color", "#888888"))
	color = Color.html(hex) if not hex.is_empty() else Color(0.6, 0.6, 0.6, 1.0)
	var beh_raw: Variant = def.get("behavior", {})
	behavior = (beh_raw as Dictionary).duplicate(true) if typeof(beh_raw) == TYPE_DICTIONARY else {}
	var drp_raw: Variant = def.get("drops", {})
	drops_def = (drp_raw as Dictionary).duplicate(true) if typeof(drp_raw) == TYPE_DICTIONARY else {}
	immobile = false
	deals_contact_damage = contact_damage > 0.0
	burrowed = false
	devour_stacks = 0
	devoured_props.clear()
	devoured_mob_count = 0
	archdemon_phase = 1
	_archdemon_p3_stolen = false
	_aggroed = false
	_shell_guard_timer = 0.0
	_flee_elapsed = 0.0
	_flee_dir = Vector2.ZERO
	_roll_timer = 0.0
	_wrath_state = "chase"
	_wrath_state_timer = 0.0
	_zigzag_timer = 0.0
	_zigzag_sign = 1.0
	_rng.randomize()

	var btype := behavior_type()
	asleep = bool(behavior.get("sleep_until_damaged", false))
	is_wine_demon = btype == "steal_wine" or btype == "zigzag_hop_steal" or btype == "archdemon_3phase"
	carrying_bottle = false
	carried_bottles = 0
	if is_wine_demon:
		set_meta("wine_demon", true)
	show_nameplate = tier == "miniboss" or tier == "boss" or tier == "elite"
	_init_skill_cooldown()
	_sync_body_shapes()
	_refresh_nameplate()
	queue_redraw()


func _init_skill_cooldown() -> void:
	match behavior_type():
		"slow_patch_caster":
			_skill_timer = float(behavior.get("cast_cooldown", 3.5)) * 0.45
		"sin_sloth":
			_skill_timer = float(behavior.get("roll_cooldown", 4.5)) * 0.5
		"sin_greed":
			_skill_timer = float(behavior.get("trap_drop_cooldown", 2.6)) * 0.45
		"sin_envy":
			_skill_timer = float(behavior.get("mimic_cooldown", 3.0)) * 0.45
		"sin_lust":
			_skill_timer = float(behavior.get("charm_orb_cooldown", 3.2)) * 0.45
		"sin_wrath":
			_skill_timer = float(behavior.get("charge_cooldown", 4.0)) * 0.5
		"sin_pride":
			_skill_timer = float(behavior.get("ring_burst_cooldown", 3.6)) * 0.45
		"ranged_fire_pool":
			_skill_timer = float(behavior.get("cast_cooldown", 3.4)) * 0.45
		"archdemon_3phase":
			_skill_timer = float(behavior.get("phase1_summon_cooldown", 6.5)) * 0.35
		_:
			_skill_timer = 0.0


func behavior_type() -> String:
	return str(behavior.get("type", ""))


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
	_base_radius = radius
	color = Color(0.55, 0.35, 0.28, 1.0)
	_sync_body_shapes()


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
	if duration <= 0.0 or not _alive:
		return
	_freeze_timer = maxf(_freeze_timer, duration)


func is_frozen() -> bool:
	return _alive and _freeze_timer > 0.0


func freeze_time_left() -> float:
	return _freeze_timer


func apply_pull_slam(peak_height: float = 95.0, duration: float = 0.42) -> void:
	if not _alive:
		return
	_slam_active = true
	_slam_timer = 0.0
	_slam_duration = maxf(0.18, duration)
	_slam_peak = maxf(30.0, peak_height)
	slam_lift_height = 0.0
	set_meta("visual_lift_px", 0.0)


func apply_poison(dps: float, duration: float) -> void:
	if duration <= 0.0 or dps <= 0.0 or not _alive:
		return
	_poison_dps = maxf(_poison_dps, dps)
	_poison_timer = maxf(_poison_timer, duration)


func is_poisoned() -> bool:
	return _alive and _poison_timer > 0.0 and _poison_dps > 0.0


func is_burning() -> bool:
	return _alive and _burn_timer > 0.0 and _burn_dps > 0.0


func apply_mark(duration: float, vuln: float, source: int = 0) -> void:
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
	if not is_marked():
		return 0.0
	if source != 0 and source == _mark_source:
		return 0.0
	return _mark_vuln


func is_charmed() -> bool:
	return _alive and _charm_timer > 0.0


func charm_time_left() -> float:
	return _charm_timer


func is_shell_guard_active() -> bool:
	var btype := behavior_type()
	if btype == "shell_guard":
		return _shell_guard_timer > 0.0
	return btype == "front_armor_tank" or btype == "sin_pride"


func effective_move_speed() -> float:
	var spd := _base_speed * _slow_factor
	if behavior_type() == "sin_wrath":
		var ratio := clampf(hp / maxf(0.001, max_hp), 0.0, 1.0)
		var max_mul := maxf(1.0, float(behavior.get("enrage_max_speed_mul", 1.7)))
		spd *= 1.0 + (1.0 - ratio) * (max_mul - 1.0)
	if carrying_bottle and behavior_type() != "archdemon_3phase":
		spd *= float(behavior.get("carry_speed_mul", 0.85))
	return spd


func apply_knockback(dir: Vector2, impulse: float) -> void:
	if not _alive or impulse <= 0.0:
		return
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
	global_position += d * impulse
	if carrying_bottle:
		var threshold := float(behavior.get("drop_wine_on_knockback_threshold", 0.0))
		if threshold > 0.0 and impulse >= threshold:
			_drop_carried_wine_now()


func _drop_carried_wine_now() -> void:
	if not carrying_bottle:
		return
	var count := maxi(1, carried_bottles)
	carrying_bottle = false
	carried_bottles = 0
	for i in count:
		var off := Vector2.ZERO if i == 0 else Vector2.from_angle(float(i) * 2.1) * 20.0
		wine_dropped.emit(self, global_position + off)
	queue_redraw()


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 2
	collision_mask = 0
	_body_shape = CircleShape2D.new()
	_body_shape.radius = radius
	var cs := CollisionShape2D.new()
	cs.shape = _body_shape
	add_child(cs)
	_visual = ColorRect.new()
	_visual.color = color
	_visual.size = Vector2(radius, radius) * 2.0
	_visual.position = -_visual.size * 0.5
	_visual.visible = false
	add_child(_visual)
	_hitbox = Area2D.new()
	_hitbox.collision_layer = 0
	_hitbox.collision_mask = 1 ## 玩家
	_hitbox.monitoring = true
	_hitbox.monitorable = true
	var hs := CollisionShape2D.new()
	_hitbox_shape = CircleShape2D.new()
	_hitbox_shape.radius = radius
	hs.shape = _hitbox_shape
	_hitbox.add_child(hs)
	add_child(_hitbox)
	_hitbox.body_entered.connect(_on_hitbox_body_entered)
	_refresh_nameplate()
	queue_redraw()


func _sync_body_shapes() -> void:
	if _body_shape != null:
		_body_shape.radius = radius
	if _hitbox_shape != null:
		_hitbox_shape.radius = radius
	if _visual != null:
		_visual.color = color
		_visual.size = Vector2(radius, radius) * 2.0
		_visual.position = -_visual.size * 0.5


func _refresh_nameplate() -> void:
	if not is_inside_tree():
		return
	if not show_nameplate or enemy_name.is_empty():
		if _name_label != null and is_instance_valid(_name_label):
			_name_label.visible = false
		return
	if _name_label == null or not is_instance_valid(_name_label):
		_name_label = Label.new()
		_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_label.z_index = 6
		UiFont.apply_to_control(_name_label, 14)
		_name_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.85, 0.95))
		_name_label.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.06, 0.95))
		_name_label.add_theme_constant_override("outline_size", 4)
		add_child(_name_label)
	_name_label.text = enemy_name
	_name_label.size = Vector2(140.0, 22.0)
	_name_label.position = Vector2(-70.0, radius + 4.0)
	_name_label.visible = true


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_anim_t += delta
	_contact_timer = maxf(0.0, _contact_timer - delta)
	if _shell_guard_timer > 0.0:
		_shell_guard_timer = maxf(0.0, _shell_guard_timer - delta)
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 6.0)
	_body_squash = _body_squash.lerp(Vector2.ONE, minf(1.0, delta * 12.0))
	_tick_status(delta)
	if not _alive:
		return
	if immobile or is_frozen():
		velocity = Vector2.ZERO
		queue_redraw()
		return
	var spd := effective_move_speed()
	if is_charmed():
		_tick_charmed(spd)
		queue_redraw()
		return
	var btype := behavior_type()
	if btype.is_empty():
		_tick_default_chase(spd)
	else:
		_tick_catalog_behavior(btype, delta, spd)
	if _alive:
		_try_contact_damage()
		if not suppress_2d_draw:
			queue_redraw()


func _tick_default_chase(spd: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method("is_alive") and not _player.is_alive():
		velocity = Vector2.ZERO
		return
	var dir := Targeting.direction_toward(global_position, _player.global_position)
	if dir.length_squared() > 0.001:
		facing_dir = dir
	velocity = dir * spd
	move_and_slide()


func _tick_catalog_behavior(btype: String, delta: float, spd: float) -> void:
	match btype:
		"wander_chase":
			_beh_wander_chase(delta, spd)
		"shell_guard":
			_beh_chase_player(spd)
		"flee_away_from_bar":
			_beh_flee_away_from_bar(delta, spd)
		"slow_patch_caster":
			_beh_slow_patch_caster(delta, spd)
		"sin_sloth":
			_beh_sin_sloth(delta, spd)
		"sin_greed":
			_beh_sin_greed(delta, spd)
		"sin_gluttony":
			_beh_sin_gluttony(delta, spd)
		"sin_envy":
			_beh_sin_envy(delta, spd)
		"sin_lust":
			_beh_sin_lust(delta, spd)
		"sin_wrath":
			_beh_sin_wrath(delta, spd)
		"sin_pride":
			_beh_sin_pride(delta, spd)
		"rush_player_or_bar":
			_beh_rush_player_or_bar(spd)
		"steal_wine":
			_beh_steal_wine(spd)
		"front_armor_tank":
			_beh_front_armor_tank(spd)
		"zigzag_hop_steal":
			_beh_zigzag_hop_steal(delta, spd)
		"ranged_fire_pool":
			_beh_ranged_fire_pool(delta, spd)
		"death_slow_puddle":
			_beh_chase_player(spd)
		"archdemon_3phase":
			_beh_archdemon_3phase(delta, spd)
		_:
			_tick_default_chase(spd)


func _player_alive() -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	if _player.has_method("is_alive"):
		return _player.is_alive()
	return true


func _move_in_dir(dir: Vector2, spd: float) -> void:
	if dir.length_squared() > 0.001:
		var n := dir.normalized()
		facing_dir = n
		velocity = n * spd
	else:
		velocity = Vector2.ZERO
	move_and_slide()


func _beh_chase_player(spd: float) -> void:
	if not _player_alive():
		velocity = Vector2.ZERO
		return
	_move_in_dir(_player.global_position - global_position, spd)


func _beh_wander_chase(delta: float, spd: float) -> void:
	var aggro_r := float(behavior.get("aggro_radius", 220.0))
	var w_spd := float(behavior.get("wander_speed", 35.0)) * _slow_factor
	if _player_alive() and (_aggroed or global_position.distance_to(_player.global_position) <= aggro_r):
		_aggroed = true
		_move_in_dir(_player.global_position - global_position, spd)
		return
	_wander_timer -= delta
	if _wander_timer <= 0.0:
		_wander_timer = _rng.randf_range(1.2, 2.4)
		_wander_dir = Vector2.from_angle(_rng.randf() * TAU)
	_move_in_dir(_wander_dir, w_spd)


func _beh_flee_away_from_bar(delta: float, spd: float) -> void:
	var trigger_r := float(behavior.get("flee_trigger_radius", 260.0))
	var burrow_s := float(behavior.get("burrow_after_seconds", 8.0))
	var burrow_dist := float(behavior.get("burrow_min_dist_from_bar", 750.0))
	var startled := _aggroed
	if _player_alive() and global_position.distance_to(_player.global_position) <= trigger_r:
		startled = true
		_aggroed = true
	if not startled:
		_wander_timer -= delta
		if _wander_timer <= 0.0:
			_wander_timer = _rng.randf_range(1.0, 2.0)
			_wander_dir = Vector2.from_angle(_rng.randf() * TAU)
		_move_in_dir(_wander_dir, spd * 0.3)
		return
	_flee_elapsed += delta
	var away_bar := global_position - bar_center
	if away_bar.length_squared() < 1.0:
		away_bar = Vector2.UP
	var dir := away_bar.normalized()
	if _player_alive():
		var away_p := global_position - _player.global_position
		if away_p.length_squared() > 1.0:
			dir = (dir * 0.65 + away_p.normalized() * 0.35).normalized()
	_move_in_dir(dir, spd)
	if _flee_elapsed >= burrow_s and global_position.distance_to(bar_center) >= burrow_dist:
		_burrow_escape()


func _burrow_escape() -> void:
	if not _alive:
		return
	burrowed = true
	_alive = false
	_slam_active = false
	slam_lift_height = 0.0
	set_meta("visual_lift_px", 0.0)
	if _hp_bar != null and is_instance_valid(_hp_bar):
		_hp_bar.visible = false
	escaped.emit(self)
	queue_free()


func _beh_slow_patch_caster(delta: float, spd: float) -> void:
	if not _player_alive():
		velocity = Vector2.ZERO
		return
	var dist := global_position.distance_to(_player.global_position)
	var cast_r := float(behavior.get("cast_range", 240.0))
	if dist > cast_r * 0.72:
		_move_in_dir(_player.global_position - global_position, spd)
	else:
		facing_dir = Targeting.direction_toward(global_position, _player.global_position)
		velocity = Vector2.ZERO
	_skill_timer -= delta
	if _skill_timer <= 0.0 and dist <= cast_r:
		_skill_timer = float(behavior.get("cast_cooldown", 3.5))
		var pr := float(behavior.get("patch_radius", 64.0))
		var dur := float(behavior.get("patch_duration", 3.5))
		var slow := float(behavior.get("player_slow_mul", 0.55))
		_spawn_slow_patch(_player.global_position, pr, dur, slow, Color(0.40, 0.65, 0.35, 0.48))
		if skill_damage > 0.0 and _player.has_method("receive_hit"):
			if _player.global_position.distance_to(_player.global_position) <= pr:
				_player.receive_hit(skill_damage)


func _beh_sin_sloth(delta: float, spd: float) -> void:
	if asleep:
		if _player_alive() and global_position.distance_to(_player.global_position) <= radius + 45.0:
			asleep = false
		else:
			velocity = Vector2.ZERO
			return
	# 半径 140 困倦减速光环
	var aura_r := float(behavior.get("aura_slow_radius", 140.0))
	var aura_mul := float(behavior.get("aura_slow_mul", 0.6))
	if _player_alive() and global_position.distance_to(_player.global_position) <= aura_r:
		if _player.has_method("apply_external_slow"):
			_player.apply_external_slow(aura_mul, 0.25)
	if _roll_timer > 0.0:
		_roll_timer -= delta
		var r_spd := float(behavior.get("roll_speed", 150.0)) * _slow_factor
		_move_in_dir(_roll_dir, r_spd)
		return
	_beh_chase_player(spd)
	_skill_timer -= delta
	if _skill_timer <= 0.0 and _player_alive():
		_skill_timer = float(behavior.get("roll_cooldown", 4.5))
		_roll_timer = float(behavior.get("roll_duration", 1.1))
		_roll_dir = Targeting.direction_toward(global_position, _player.global_position)


func _beh_sin_greed(delta: float, spd: float) -> void:
	var dir := (global_position - bar_center)
	if dir.length_squared() < 1.0:
		dir = Vector2.UP
	dir = dir.normalized()
	if _player_alive():
		var to_p := _player.global_position - global_position
		if to_p.length() < 260.0 and to_p.length_squared() > 1.0:
			dir = (dir * 0.55 - to_p.normalized() * 0.45).normalized()
	_move_in_dir(dir, spd)
	_skill_timer -= delta
	if _skill_timer <= 0.0:
		_skill_timer = float(behavior.get("trap_drop_cooldown", 2.6))
		var tr := float(behavior.get("trap_radius", 36.0))
		var tdur := float(behavior.get("trap_duration", 4.0))
		var tslow := float(behavior.get("trap_slow_mul", 0.6))
		_spawn_slow_patch(global_position, tr, tdur, tslow, Color(0.82, 0.66, 0.25, 0.52))


func _beh_sin_gluttony(delta: float, spd: float) -> void:
	var max_stacks := int(behavior.get("max_devour_stacks", 5))
	var seek_r := float(behavior.get("devour_seek_radius", 280.0))
	if devour_stacks < max_stacks:
		var edible := _find_nearest_edible(seek_r)
		if edible != null:
			_move_in_dir(edible.global_position - global_position, spd * 1.12)
			if global_position.distance_to(edible.global_position) <= radius + 22.0:
				_devour_target(edible)
			return
	_beh_chase_player(spd)


func _find_nearest_edible(seek_r: float) -> Node2D:
	if not is_inside_tree():
		return null
	var best: Node2D = null
	var best_d2 := seek_r * seek_r
	# 1. Ground pickups
	for node in get_tree().get_nodes_in_group("ground_pickups"):
		if node is Node2D and is_instance_valid(node) and not node.is_queued_for_deletion():
			var d2 := global_position.distance_squared_to((node as Node2D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = node as Node2D
	# Fallback: scan siblings if ground_pickups group wasn't registered on test nodes
	if best == null and get_parent() != null:
		for c in get_parent().get_children():
			if c is GroundPickup and is_instance_valid(c) and not c.is_queued_for_deletion():
				var d2 := global_position.distance_squared_to((c as Node2D).global_position)
				if d2 < best_d2:
					best_d2 = d2
					best = c as Node2D
	# 2. Normal small enemies
	for n in get_tree().get_nodes_in_group("enemies"):
		if n == self or not (n is Enemy):
			continue
		var e := n as Enemy
		if not e.is_alive() or e.tier != "normal":
			continue
		var d2 := global_position.distance_squared_to(e.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = e
	return best


func _devour_target(target: Node2D) -> void:
	var max_stacks := int(behavior.get("max_devour_stacks", 5))
	if devour_stacks >= max_stacks or target == null or not is_instance_valid(target):
		return
	if target is GroundPickup:
		var gp := target as GroundPickup
		var pid := gp.item_id
		if not pid.is_empty():
			devoured_props.append(pid)
		gp.queue_free()
	elif target is Enemy:
		var e := target as Enemy
		if not e.is_alive():
			return
		devoured_mob_count += 1
		e._alive = false
		e.queue_free()
	else:
		return
	devour_stacks += 1
	var heal := float(behavior.get("heal_per_devour", 6.0))
	var scale_gain := float(behavior.get("scale_gain_per_devour", 0.12))
	max_hp += heal
	hp = minf(max_hp, hp + heal)
	radius = _base_radius * (1.0 + float(devour_stacks) * scale_gain)
	_sync_body_shapes()
	queue_redraw()


func _beh_sin_envy(delta: float, spd: float) -> void:
	if not _player_alive():
		velocity = Vector2.ZERO
		return
	var pref := float(behavior.get("preferred_range", 240.0))
	var to_p := _player.global_position - global_position
	var dist := to_p.length()
	if dist > pref + 28.0:
		_move_in_dir(to_p, spd)
	elif dist < pref - 45.0:
		_move_in_dir(-to_p, spd * 0.8)
	else:
		facing_dir = to_p.normalized() if dist > 0.1 else facing_dir
		velocity = Vector2.ZERO
	_skill_timer -= delta
	if _skill_timer <= 0.0:
		_skill_timer = float(behavior.get("mimic_cooldown", 3.0))
		_fire_envy_mimic()


func _fire_envy_mimic() -> void:
	if not _player_alive():
		return
	var flags := PackedStringArray()
	if bool(behavior.get("mimic_copies_player_flags", true)) and _player.has_method("current_shaker_flags"):
		flags = _player.current_shaker_flags()
	var bspd := float(behavior.get("mimic_bullet_speed", 320.0))
	var base_dir := Targeting.direction_toward(global_position, _player.global_position)
	var count := 3 if (flags.has("split") or flags.has("spread") or flags.has("multi")) else 1
	var tint := Color(0.45, 0.92, 0.58, 1.0)
	if flags.has("burn") or flags.has("fire"):
		tint = Color(1.0, 0.5, 0.2, 1.0)
	elif flags.has("slow") or flags.has("freeze") or flags.has("chill"):
		tint = Color(0.45, 0.82, 1.0, 1.0)
	for i in count:
		var ang := 0.0 if count == 1 else lerpf(-0.24, 0.24, float(i) / float(count - 1))
		var proj := _spawn_projectile(base_dir.rotated(ang), bspd, skill_damage, "mimic", tint, 8.0)
		if proj != null:
			proj.mimicked_flags = flags.duplicate()
			if flags.has("slow") or flags.has("freeze") or flags.has("chill"):
				proj.slow_mul = 0.7
				proj.slow_duration = 1.2


func _beh_sin_lust(delta: float, spd: float) -> void:
	if not _player_alive():
		velocity = Vector2.ZERO
		return
	var pref := float(behavior.get("preferred_range", 260.0))
	var to_p := _player.global_position - global_position
	var dist := to_p.length()
	if dist > pref + 28.0:
		_move_in_dir(to_p, spd)
	elif dist < pref - 45.0:
		_move_in_dir(-to_p, spd * 0.75)
	else:
		facing_dir = to_p.normalized() if dist > 0.1 else facing_dir
		velocity = Vector2.ZERO
	_skill_timer -= delta
	if _skill_timer <= 0.0:
		_skill_timer = float(behavior.get("charm_orb_cooldown", 3.2))
		var ospd := float(behavior.get("charm_orb_speed", 260.0))
		var dir := Targeting.direction_toward(global_position, _player.global_position)
		var proj := _spawn_projectile(dir, ospd, skill_damage, "charm_orb", Color(0.95, 0.48, 0.72, 1.0), 10.0)
		if proj != null:
			proj.invert_duration = float(behavior.get("control_invert_duration", 1.4))
			proj.pull_origin = global_position
			proj.pull_strength = float(behavior.get("pull_strength", 110.0))


func _beh_sin_wrath(delta: float, spd: float) -> void:
	match _wrath_state:
		"windup":
			velocity = Vector2.ZERO
			_wrath_state_timer -= delta
			if _wrath_state_timer <= 0.0:
				_wrath_state = "charge"
				_wrath_state_timer = 0.65
		"charge":
			var c_spd := float(behavior.get("charge_speed", 290.0)) * _slow_factor
			_move_in_dir(_wrath_charge_dir, c_spd)
			_wrath_state_timer -= delta
			if _wrath_state_timer <= 0.0:
				_wrath_state = "chase"
				var fr := float(behavior.get("slam_fire_radius", 72.0))
				var fdps := float(behavior.get("slam_fire_dps", 10.0))
				var fdur := float(behavior.get("slam_fire_duration", 3.0))
				_spawn_fire_pool(global_position, fr, fdps, fdur)
		_:
			_beh_chase_player(spd)
			_skill_timer -= delta
			if _skill_timer <= 0.0 and _player_alive():
				_skill_timer = float(behavior.get("charge_cooldown", 4.0))
				_wrath_state = "windup"
				_wrath_state_timer = float(behavior.get("charge_windup", 0.65))
				_wrath_charge_dir = Targeting.direction_toward(global_position, _player.global_position)
				facing_dir = _wrath_charge_dir


func _beh_sin_pride(delta: float, spd: float) -> void:
	_beh_chase_player(spd)
	_skill_timer -= delta
	if _skill_timer <= 0.0:
		_skill_timer = float(behavior.get("ring_burst_cooldown", 3.6))
		var count := maxi(1, int(behavior.get("ring_burst_count", 8)))
		var bspd := float(behavior.get("ring_burst_speed", 270.0))
		for i in count:
			var ang := TAU * float(i) / float(count)
			_spawn_projectile(Vector2.from_angle(ang), bspd, skill_damage, "pride_ring", Color(0.96, 0.82, 0.25, 1.0), 8.0)


func _beh_rush_player_or_bar(spd: float) -> void:
	var prio := str(behavior.get("target_priority", "player"))
	if prio == "bar_wine":
		_move_in_dir(bar_center - global_position, spd)
	else:
		_beh_chase_player(spd)


func _beh_steal_wine(spd: float) -> void:
	if carrying_bottle:
		if _flee_dir.length_squared() < 0.01:
			_flee_dir = (global_position - bar_center).normalized()
			if _flee_dir.length_squared() < 0.01:
				_flee_dir = Vector2.RIGHT
		_move_in_dir(_flee_dir, spd)
		return
	_move_in_dir(bar_center - global_position, spd)
	if global_position.distance_to(bar_center) <= steal_radius:
		_try_steal_single_bottle()


func _try_steal_single_bottle() -> void:
	if carrying_bottle or day_night == null:
		return
	if day_night.take_bottle():
		carrying_bottle = true
		carried_bottles = 1
		_flee_dir = (global_position - bar_center).normalized()
		if _flee_dir.length_squared() < 0.01:
			_flee_dir = Vector2.RIGHT.rotated(_rng.randf() * TAU)
		queue_redraw()


func _beh_front_armor_tank(spd: float) -> void:
	var prio := str(behavior.get("target_priority", "player"))
	if prio == "bar_wine":
		_move_in_dir(bar_center - global_position, spd)
	else:
		_beh_chase_player(spd)


func _beh_zigzag_hop_steal(delta: float, spd: float) -> void:
	var interval := maxf(0.15, float(behavior.get("hop_interval", 0.85)))
	var zig_rad := deg_to_rad(float(behavior.get("zigzag_angle_deg", 42.0)))
	_zigzag_timer -= delta
	if _zigzag_timer <= 0.0:
		_zigzag_timer = interval
		_zigzag_sign = -_zigzag_sign
	var base_dir: Vector2
	if carrying_bottle:
		if _flee_dir.length_squared() < 0.01:
			_flee_dir = (global_position - bar_center).normalized()
			if _flee_dir.length_squared() < 0.01:
				_flee_dir = Vector2.RIGHT
		base_dir = _flee_dir
	else:
		base_dir = Targeting.direction_toward(global_position, bar_center)
	_move_in_dir(base_dir.rotated(_zigzag_sign * zig_rad), spd)
	if not carrying_bottle and global_position.distance_to(bar_center) <= steal_radius:
		_try_steal_single_bottle()


func _beh_ranged_fire_pool(delta: float, spd: float) -> void:
	if not _player_alive():
		velocity = Vector2.ZERO
		return
	var stop_r := float(behavior.get("stop_range", 280.0))
	var dist := global_position.distance_to(_player.global_position)
	if dist > stop_r:
		_move_in_dir(_player.global_position - global_position, spd)
	else:
		facing_dir = Targeting.direction_toward(global_position, _player.global_position)
		velocity = Vector2.ZERO
	_skill_timer -= delta
	if _skill_timer <= 0.0 and dist <= stop_r + 60.0:
		_skill_timer = float(behavior.get("cast_cooldown", 3.4))
		var pr := float(behavior.get("pool_radius", 58.0))
		var pdps := float(behavior.get("pool_dps", 9.0))
		var pdur := float(behavior.get("pool_duration", 2.6))
		_spawn_fire_pool(_player.global_position, pr, pdps, pdur)


func _beh_archdemon_3phase(delta: float, spd: float) -> void:
	var ratio := clampf(hp / maxf(0.001, max_hp), 0.0, 1.0)
	var new_phase := 1
	if ratio <= 0.25:
		new_phase = 3
	elif ratio <= 0.5:
		new_phase = 2
	if new_phase != archdemon_phase:
		archdemon_phase = new_phase
		if archdemon_phase == 2:
			_skill_timer = minf(_skill_timer, 0.5)
	var chase_player := bool(behavior.get("infinite_firepower_chase_player", false)) and _player_alive()
	var target_pos: Vector2 = _player.global_position if chase_player else bar_center
	match archdemon_phase:
		1:
			_move_in_dir(target_pos - global_position, spd)
			_skill_timer -= delta
			if _skill_timer <= 0.0:
				_skill_timer = float(behavior.get("phase1_summon_cooldown", 6.5))
				var sid := str(behavior.get("phase1_summon_id", "night_wine_imp"))
				var cnt := maxi(1, int(behavior.get("phase1_summon_count", 3)))
				summon_requested.emit(self, sid, cnt)
		2:
			_move_in_dir(target_pos - global_position, spd * 0.9)
			_skill_timer -= delta
			if _skill_timer <= 0.0:
				_skill_timer = float(behavior.get("phase2_fire_ring_cooldown", 5.5))
				var rr := float(behavior.get("phase2_fire_ring_radius", 150.0))
				var gap := float(behavior.get("phase2_fire_ring_gap_deg", 55.0))
				var rdps := float(behavior.get("phase2_fire_ring_dps", 14.0))
				var rdur := float(behavior.get("phase2_fire_ring_duration", 4.5))
				var gap_ang := _rng.randf() * TAU
				if _player_alive():
					gap_ang = (_player.global_position - global_position).angle() + PI * 0.65
				_spawn_fire_ring(global_position, rr, gap, gap_ang, rdps, rdur)
		3:
			if chase_player:
				# 无限火力三阶段：狂暴追击玩家而非逃离原点
				var esc_spd := float(behavior.get("phase3_escape_speed", 118.0)) * _slow_factor
				_move_in_dir(_player.global_position - global_position, esc_spd)
			else:
				if not _archdemon_p3_stolen:
					_archdemon_p3_stolen = true
					if bool(behavior.get("phase3_steal_all_wine", true)) and day_night != null:
						while day_night.bar_bottles > 0:
							if day_night.take_bottle():
								carried_bottles += 1
							else:
								break
						carrying_bottle = carried_bottles > 0
					_flee_dir = (global_position - bar_center).normalized()
					if _flee_dir.length_squared() < 0.01:
						_flee_dir = Vector2.UP
				var esc_spd := float(behavior.get("phase3_escape_speed", 118.0)) * _slow_factor
				_move_in_dir(_flee_dir, esc_spd)


func _effect_parent() -> Node:
	if effect_container != null and is_instance_valid(effect_container):
		return effect_container
	return get_parent()


func _spawn_slow_patch(pos: Vector2, p_radius: float, p_dur: float, p_slow: float, p_tint: Color) -> HazardZone:
	var parent := _effect_parent()
	if parent == null:
		return null
	var hz := HazardZone.new()
	hz.setup_slow_patch(pos, p_radius, p_dur, p_slow, _player, p_tint)
	parent.add_child(hz)
	return hz


func _spawn_fire_pool(pos: Vector2, p_radius: float, p_dps: float, p_dur: float) -> HazardZone:
	var parent := _effect_parent()
	if parent == null:
		return null
	var hz := HazardZone.new()
	hz.setup_fire_pool(pos, p_radius, p_dps, p_dur, _player)
	parent.add_child(hz)
	return hz


func _spawn_fire_ring(pos: Vector2, p_radius: float, p_gap_deg: float, p_gap_ang: float, p_dps: float, p_dur: float) -> HazardZone:
	var parent := _effect_parent()
	if parent == null:
		return null
	var hz := HazardZone.new()
	hz.setup_fire_ring(pos, p_radius, p_gap_deg, p_gap_ang, p_dps, p_dur, _player)
	parent.add_child(hz)
	return hz


func _spawn_projectile(dir: Vector2, speed: float, dmg: float, kind: String, tint: Color, p_radius: float = 8.0) -> EnemyProjectile:
	var parent := _effect_parent()
	if parent == null:
		return null
	var proj := EnemyProjectile.new()
	proj.setup(global_position, dir, speed, dmg, _player, kind, tint, p_radius)
	parent.add_child(proj)
	return proj


## 魅惑中：追最近的未魅惑敌人；贴上就按接触伤害打它。没有可打的敌人就原地等。不碰玩家。
func _tick_charmed(spd: float) -> void:
	var target := _nearest_hostile_enemy()
	if target == null:
		velocity = Vector2.ZERO
		return
	var dir := Targeting.direction_toward(global_position, target.global_position)
	facing_dir = dir
	velocity = dir * spd
	move_and_slide()
	if _contact_timer > 0.0:
		return
	var reach := radius + target.radius + 2.0
	if global_position.distance_to(target.global_position) <= reach and target.is_alive():
		target.receive_hit(contact_damage, true, dir)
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
	if not _alive or suppress_2d_draw:
		if _hp_bar != null and is_instance_valid(_hp_bar):
			_hp_bar.visible = false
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
	if absf(amount - roundf(amount)) < 0.05:
		return str(int(roundf(amount)))
	return "%.1f" % amount


func is_on_screen_padded(margin_px: float = DMG_POPUP_CULL_MARGIN_PX) -> bool:
	if not is_inside_tree():
		return true
	var vp := get_viewport()
	if vp == null:
		return true
	var rect := vp.get_visible_rect()
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return true
	var sp := vp.get_canvas_transform() * global_position
	return sp.x >= -margin_px and sp.x <= rect.size.x + margin_px and sp.y >= -margin_px and sp.y <= rect.size.y + margin_px


func _spawn_damage_popup(amount: float) -> void:
	if not is_inside_tree():
		return
	if not is_on_screen_padded(DMG_POPUP_CULL_MARGIN_PX):
		popup_culled_count += 1
		return
	var parent := get_parent()
	if parent == null:
		return
	var pool := parent.get_node_or_null("_DamagePopupPool") as _DamagePopupPool
	if pool == null:
		pool = _DamagePopupPool.new()
		pool.name = "_DamagePopupPool"
		parent.add_child(pool)
	const OFFSETS := [0.0, -16.0, 16.0, -8.0, 8.0]
	var ox: float = OFFSETS[_popup_seq % OFFSETS.size()]
	_popup_seq += 1
	var start := global_position + Vector2(ox - 36.0, -radius - HP_BAR_GAP - HP_BAR_HEIGHT - 52.0)
	var drift := Vector2(ox * 0.35, -DMG_POPUP_RISE - 12.0)
	pool.show_popup(get_instance_id(), amount, start, drift)


func _tick_status(delta: float) -> void:
	_tick_hp_bar(delta)
	if _slam_active:
		_slam_timer += delta
		var st_t := clampf(_slam_timer / maxf(0.05, _slam_duration), 0.0, 1.0)
		if st_t >= 1.0:
			_slam_active = false
			slam_lift_height = 0.0
			set_meta("visual_lift_px", 0.0)
		else:
			slam_lift_height = sin(st_t * PI) * _slam_peak
			set_meta("visual_lift_px", slam_lift_height)
	if _hit_visual_t > 0.0:
		_hit_visual_t = maxf(0.0, _hit_visual_t - delta)
		if _visual != null and _visual.visible:
			var k := _hit_visual_t / 0.18
			_visual.color = _base_display_color().lerp(Color(1.0, 1.0, 1.0, 1.0), k)
			_visual.scale = Vector2.ONE.lerp(Vector2(1.32, 0.70), k)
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
		receive_hit(_burn_dps * delta, false)
		if _burn_timer <= 0.0:
			_burn_dps = 0.0
	if _alive and _poison_timer > 0.0 and _poison_dps > 0.0:
		_poison_timer = maxf(0.0, _poison_timer - delta)
		receive_hit(_poison_dps * delta, false)
		if _poison_timer <= 0.0:
			_poison_dps = 0.0


func _is_frontal_hit(hit_dir: Vector2, front_arc_deg: float) -> bool:
	var incoming := hit_dir
	if incoming.length_squared() < 0.0001 and _player_alive():
		incoming = (global_position - _player.global_position)
	if incoming.length_squared() < 0.0001:
		return false
	var from_attacker := (-incoming).normalized()
	var face := facing_dir.normalized() if facing_dir.length_squared() > 0.0001 else Vector2.RIGHT
	var cos_half := cos(deg_to_rad(clampf(front_arc_deg, 0.0, 360.0) * 0.5))
	return from_attacker.dot(face) >= cos_half


func receive_hit(amount: float, show_popup: bool = true, hit_dir: Vector2 = Vector2.ZERO, knockback: float = 0.0) -> void:
	if not _alive:
		return
	var final_dmg := amount
	var btype := behavior_type()
	var armor_reduced := false
	var resolved_hit_dir := hit_dir.normalized() if hit_dir.length_squared() > 0.0001 else Vector2.ZERO
	if resolved_hit_dir.length_squared() < 0.0001 and _player_alive():
		var dp := global_position - _player.global_position
		if dp.length_squared() > 0.0001:
			resolved_hit_dir = dp.normalized()
	if resolved_hit_dir.length_squared() < 0.0001:
		resolved_hit_dir = -facing_dir.normalized() if facing_dir.length_squared() > 0.0001 else Vector2.RIGHT
	if show_popup and amount > 0.0:
		if asleep:
			asleep = false
		_aggroed = true
		if is_shell_guard_active():
			var arc := float(behavior.get("front_arc_deg", 120.0))
			var mul := float(behavior.get("front_damage_mul", 0.5))
			if _is_frontal_hit(hit_dir, arc):
				final_dmg *= mul
				armor_reduced = true
		if btype == "shell_guard":
			var recoil := float(behavior.get("on_hit_recoil_dist", 42.0))
			var push_dir := hit_dir.normalized() if hit_dir.length_squared() > 0.0001 else -facing_dir
			if push_dir.length_squared() > 0.0001 and recoil > 0.0:
				global_position += push_dir * recoil
			_shell_guard_timer = float(behavior.get("guard_duration", 1.2))
	last_damage_taken = final_dmg
	var before := hp
	hp -= final_dmg
	if knockback > 0.0:
		var kdir := hit_dir.normalized() if hit_dir.length_squared() > 0.0001 else -facing_dir
		apply_knockback(kdir, knockback)
	if final_dmg > 0.0 and sandbox_damage_hook.is_valid():
		sandbox_damage_hook.call(final_dmg)
	if final_dmg > 0.0:
		_show_hp_bar(before)
		if show_popup:
			last_hit_dir = resolved_hit_dir
			last_hit_armored = armor_reduced or EnemyMotionFx.is_armored_enemy(enemy_id, btype)
			_hit_seq += 1
			_spawn_damage_popup(final_dmg)
			_play_hit_feedback()
			damaged.emit(self, final_dmg, resolved_hit_dir, last_hit_armored)
	if hp <= 0.0:
		_die()
	elif btype == "archdemon_3phase":
		var ratio := clampf(hp / maxf(0.001, max_hp), 0.0, 1.0)
		if ratio <= 0.25:
			archdemon_phase = 3
		elif ratio <= 0.5:
			archdemon_phase = 2


func _play_hit_feedback() -> void:
	_hit_flash = 1.0
	_body_squash = Vector2(1.28, 0.74)
	if visible:
		queue_redraw()
	if _visual == null or not _visual.visible:
		return
	_visual.pivot_offset = _visual.size * 0.5
	_visual.color = Color(1.0, 1.0, 1.0, 1.0)
	_visual.scale = Vector2(1.32, 0.70)
	_hit_visual_t = 0.18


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
		var dmg := contact_damage
		if behavior_type() == "sin_sloth" and _roll_timer > 0.0 and skill_damage > 0.0:
			dmg = skill_damage
		body.receive_hit(dmg)
		_contact_timer = contact_cooldown


func _die() -> void:
	if not _alive:
		return
	_alive = false
	if behavior_type() == "death_slow_puddle":
		var pr := float(behavior.get("puddle_radius", 68.0))
		var pdur := float(behavior.get("puddle_duration", 3.5))
		var pslow := float(behavior.get("player_slow_mul", 0.5))
		_spawn_slow_patch(global_position, pr, pdur, pslow, Color(0.45, 0.28, 0.58, 0.52))
	if _hp_bar != null and is_instance_valid(_hp_bar):
		_hp_bar.visible = false
	died.emit(self)
	queue_free()


func _base_display_color() -> Color:
	var c := color
	if behavior_type() == "sin_wrath":
		var missing := 1.0 - clampf(hp / maxf(0.001, max_hp), 0.0, 1.0)
		c = c.lerp(Color(1.0, 0.22, 0.12, 1.0), missing * 0.65)
	if is_charmed():
		return c.lerp(CHARM_TINT, 0.8)
	return c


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
	queue_redraw()


func _draw() -> void:
	if suppress_2d_draw:
		return
	var btype := behavior_type()
	var base_c := _base_display_color()
	var fill_c := base_c.lerp(Color.WHITE, _hit_flash * 0.75)
	var outline_c := base_c.darkened(0.55)
	var r := radius

	# 1. 背景光环与预警圈
	if btype == "sin_sloth" and not asleep:
		var aura_r := float(behavior.get("aura_slow_radius", 140.0))
		draw_circle(Vector2.ZERO, aura_r, Color(0.62, 0.56, 0.78, 0.12))
		draw_arc(Vector2.ZERO, aura_r, 0.0, TAU, 36, Color(0.72, 0.66, 0.88, 0.42), 2.0, true)
	if btype == "sin_wrath" and _wrath_state == "windup":
		var pulse := 1.0 + sin(_anim_t * 24.0) * 0.12
		draw_arc(Vector2.ZERO, (r + 12.0) * pulse, 0.0, TAU, 28, Color(1.0, 0.25, 0.15, 0.85), 3.0, true)
		draw_line(Vector2.ZERO, _wrath_charge_dir * (r + 48.0), Color(1.0, 0.35, 0.18, 0.85), 3.5, true)
	if tier == "miniboss" or tier == "boss":
		draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color(base_c.r, base_c.g, base_c.b, 0.38), 2.5, true)

	# 2. 地面投影
	draw_circle(Vector2(0.0, r * 0.72), r * 0.78, Color(0.05, 0.04, 0.06, 0.26))

	# 3. 身体主轮廓（按挤压形变缩放）
	draw_set_transform(Vector2.ZERO, 0.0, _body_squash)
	draw_circle(Vector2.ZERO, r, fill_c)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, outline_c, 2.5, false)
	draw_circle(Vector2(-r * 0.28, -r * 0.3), r * 0.26, Color(1.0, 1.0, 1.0, 0.24))

	# 4. 阵营与原型特征轮廓
	if btype == "flee_away_from_bar":
		# 果鼠尖耳与小尾巴
		draw_circle(Vector2(-r * 0.65, -r * 0.75), r * 0.38, fill_c)
		draw_circle(Vector2(r * 0.65, -r * 0.75), r * 0.38, fill_c)
		draw_line(Vector2(-r * 0.8, r * 0.2), Vector2(-r * 1.5, r * 0.55), outline_c, 2.2, true)
	elif btype == "slow_patch_caster":
		# 刺藤怪荆棘触须
		for i in 6:
			var ang := float(i) * TAU / 6.0 + _anim_t * 0.6
			draw_line(Vector2.from_angle(ang) * (r * 0.85), Vector2.from_angle(ang) * (r * 1.32), Color(0.28, 0.48, 0.24, 0.95), 3.0, true)
	elif btype == "sin_gluttony" and devour_stacks > 0:
		draw_arc(Vector2.ZERO, r * 0.62, 0.0, TAU, 24, Color(0.95, 0.82, 0.58, 0.7), 2.5, true)
	elif faction == "night_demon":
		# 恶魔双角
		var h_scale := 1.35 if (tier == "boss" or tier == "elite") else 1.0
		var horn_c := Color(0.92, 0.85, 0.78, 0.95) if tier == "boss" else Color(0.22, 0.12, 0.16, 0.95)
		draw_colored_polygon(PackedVector2Array([
			Vector2(-r * 0.55, -r * 0.7),
			Vector2(-r * 0.95 * h_scale, -r * 1.45 * h_scale),
			Vector2(-r * 0.18, -r * 0.85)
		]), horn_c)
		draw_colored_polygon(PackedVector2Array([
			Vector2(r * 0.55, -r * 0.7),
			Vector2(r * 0.95 * h_scale, -r * 1.45 * h_scale),
			Vector2(r * 0.18, -r * 0.85)
		]), horn_c)

	if faction == "day_sin_boss" or tier == "boss":
		# 小 Boss / 最终 Boss 冠冕标记
		var crown_c := Color(0.98, 0.84, 0.30, 0.95) if faction == "day_sin_boss" else Color(0.98, 0.28, 0.22, 0.95)
		var cy := -r - 3.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(-r * 0.45, cy),
			Vector2(-r * 0.35, cy - 10.0),
			Vector2(-r * 0.12, cy - 4.0),
			Vector2(0.0, cy - 13.0),
			Vector2(r * 0.12, cy - 4.0),
			Vector2(r * 0.35, cy - 10.0),
			Vector2(r * 0.45, cy)
		]), crown_c)

	# 眼睛：正面 2.5D 左右横排（Grok Bot 风格竖向小胶囊），随朝向左右偏移、上下轻微偏移
	var face := facing_dir.normalized() if facing_dir.length_squared() > 0.001 else Vector2.RIGHT
	var eye_c := Color(0.98, 0.92, 0.35, 1.0) if faction == "night_demon" else Color(0.12, 0.1, 0.12, 0.95)
	var eye_sep := r * 0.28
	var eye_mid := Vector2(face.x * r * 0.22, -r * 0.06 + face.y * r * 0.10)
	var left_eye := eye_mid + Vector2(-eye_sep, 0.0)
	var right_eye := eye_mid + Vector2(eye_sep, 0.0)
	if asleep:
		# 睡着：左右两条横线闭眼 "-  -"
		var lid_half := maxf(2.6, r * 0.15)
		var lid_w := maxf(1.6, r * 0.07)
		draw_line(left_eye - Vector2(lid_half, 0.0), left_eye + Vector2(lid_half, 0.0), eye_c, lid_w, true)
		draw_line(right_eye - Vector2(lid_half, 0.0), right_eye + Vector2(lid_half, 0.0), eye_c, lid_w, true)
	else:
		var eye_w := maxf(2.2, r * 0.115) ## 胶囊半宽
		var eye_h := maxf(3.2, r * 0.19) ## 胶囊半高（竖向）
		_draw_eye_pill(left_eye, eye_w, eye_h, eye_c)
		_draw_eye_pill(right_eye, eye_w, eye_h, eye_c)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 5. 正面护盾 / 骨甲 / 光盾弧线
	if is_shell_guard_active() or btype == "shell_guard":
		var arc_deg := float(behavior.get("front_arc_deg", 120.0))
		var half_a := deg_to_rad(arc_deg * 0.5)
		var f_ang := face.angle()
		var shield_c := Color(0.85, 0.90, 0.96, 0.92)
		if btype == "sin_pride":
			shield_c = Color(1.0, 0.88, 0.38, 0.92)
		elif btype == "front_armor_tank":
			shield_c = Color(0.88, 0.84, 0.76, 0.9)
		elif btype == "shell_guard" and not is_shell_guard_active():
			shield_c = Color(0.75, 0.82, 0.88, 0.35)
		var w := 5.0 if is_shell_guard_active() else 2.5
		draw_arc(Vector2.ZERO, r + 4.0, f_ang - half_a, f_ang + half_a, 24, shield_c, w, false)

	# 6. 抱酒视觉
	if carrying_bottle:
		var count := maxi(1, carried_bottles)
		for i in mini(count, 3):
			var p := Vector2(r * 0.55 + float(i) * 11.0, -r * 0.75)
			draw_rect(Rect2(p + Vector2(-4.5, -11.0), Vector2(9.0, 16.0)), Color(0.55, 0.12, 0.22, 1.0), true)
			draw_circle(p + Vector2(0.0, -13.0), 3.2, Color(0.95, 0.8, 0.35, 1.0))


## 竖向小胶囊眼睛：中间矩形 + 上下两个半圆端。
func _draw_eye_pill(center: Vector2, half_w: float, half_h: float, col: Color) -> void:
	var cap := maxf(0.0, half_h - half_w)
	if cap <= 0.01:
		draw_circle(center, half_w, col)
		return
	draw_rect(Rect2(center + Vector2(-half_w, -cap), Vector2(half_w * 2.0, cap * 2.0)), col, true)
	draw_circle(center + Vector2(0.0, -cap), half_w, col)
	draw_circle(center + Vector2(0.0, cap), half_w, col)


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
		if rect.size.x <= rect.size.y:
			draw_circle(rect.position + Vector2(r, r), r, color)
			return
		draw_rect(Rect2(rect.position + Vector2(r, 0.0), Vector2(rect.size.x - rect.size.y, rect.size.y)), color, true)
		draw_circle(rect.position + Vector2(r, r), r, color)
		draw_circle(rect.position + Vector2(rect.size.x - r, r), r, color)
