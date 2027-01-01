extends CharacterBody2D
class_name Player

## 小猫调酒师：展示入杯 → 摇杯 merge(flags) → 按杯子 shots/pattern 连射液体弹。

signal died
signal stats_changed
signal fired(bullet: Bullet)
signal load_changed(load_ids: Array)
signal ingredient_gained(ingredient_id: String)

enum Phase { IDLE, RELOADING, FIRING }

var inventory: Inventory
var balance: CombatBalance
var design: DesignCatalog
var deck: AmmoDeck

var move_intent: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0
var equipped_shaker_id: String = "tin"

var _alive: bool = true
var _radius: float = 30.0
var _bullet_container: Node
var _enemies_provider: Callable
var _visual: CatVisual
var _hurt_tween: Tween
var _phase: int = Phase.IDLE
var _cycle: ReloadCycle = ReloadCycle.new()
var _current_load: Array[String] = []
var _facing: float = 1.0
## 枪口连续朝向（单位向量）；出弹用这个，逐帧限速转向最近敌。
var _aim_dir: Vector2 = Vector2.RIGHT
var _last_show_index: int = -1
var _shot_state: ShotState
var _shots_left: int = 0
var _shot_interval: float = 0.08
var _shot_timer: float = 0.0
var _fire_tail: float = 0.12
var _shaker_cache: Dictionary = {}
## Shot feel randomness (aim spread per bullet, fire-cadence jitter per gap). Seedable for tests.
var _shot_rng: RandomNumberGenerator = RandomNumberGenerator.new()
## 开局选杯期间暂停装填/射击循环；选定后解除。
var combat_locked: bool = false
## 沙盘模式无敌：受伤直接忽略，血量不掉。
var sandbox_invincible: bool = false
var _external_slow_mul: float = 1.0
var _external_slow_timer: float = 0.0
var _invert_timer: float = 0.0


func setup(
	p_inventory: Inventory,
	p_balance: CombatBalance,
	bullet_container: Node,
	enemies_provider: Callable,
	p_deck: AmmoDeck,
	p_design: DesignCatalog,
	p_shaker_id: String = "tin"
) -> void:
	inventory = p_inventory
	balance = p_balance
	_bullet_container = bullet_container
	_enemies_provider = enemies_provider
	deck = p_deck
	design = p_design
	equipped_shaker_id = p_shaker_id if p_shaker_id != "" else "tin"
	if design and not design.has_shaker(equipped_shaker_id):
		equipped_shaker_id = design.default_shaker_id()
	_radius = balance.get_float("player", "radius", 30.0)
	_sync_from_stats()


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


func get_body_radius() -> float:
	return _radius


func set_move_intent(dir: Vector2) -> void:
	move_intent = dir


func get_phase_name() -> String:
	match _phase:
		Phase.RELOADING:
			match _cycle.phase:
				ReloadCycle.Phase.SHOWING:
					return "装弹展示"
				ReloadCycle.Phase.SHAKING:
					return "摇杯"
				_:
					return "装填"
		Phase.FIRING:
			return "射击"
		_:
			return "待机"


func current_load_ids() -> Array[String]:
	return _current_load.duplicate()


func clear_current_load() -> void:
	_current_load.clear()
	_shot_state = null
	load_changed.emit(_current_load.duplicate())


## Delete one copy of ammo_id from the cup (current load). Keeps the reload
## cycle's own copy in sync. Returns true if removed.
func remove_one_from_current_load(ammo_id: String) -> bool:
	var idx := _current_load.find(ammo_id)
	if idx < 0:
		return false
	_current_load.remove_at(idx)
	if _cycle != null:
		var ci := _cycle.load_ids.find(ammo_id)
		if ci >= 0:
			_cycle.load_ids.remove_at(ci)
			if ci < _cycle.show_index:
				_cycle.show_index -= 1
			elif _cycle.phase == ReloadCycle.Phase.SHOWING and _cycle.show_index >= _cycle.load_ids.size():
				_cycle.phase = ReloadCycle.Phase.SHAKING
				_cycle.timer = _cycle.shake_seconds
			_last_show_index = -1
	load_changed.emit(_current_load)
	stats_changed.emit()
	return true


func current_shot_state() -> ShotState:
	return _shot_state


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var shape := CircleShape2D.new()
	shape.radius = _radius
	var cs := CollisionShape2D.new()
	cs.shape = shape
	add_child(cs)
	_visual = CatVisual.new()
	if balance:
		_visual.bounce_amp = balance.get_float("player", "bounce_amp", 11.0)
		_visual.bounce_hz = balance.get_float("player", "bounce_hz", 6.2)
		_visual.idle_bob_amp = balance.get_float("player", "idle_bob_amp", 2.5)
		_visual.idle_bob_hz = balance.get_float("player", "idle_bob_hz", 1.6)
		_visual.squash = balance.get_float("player", "squash", 0.18)
	add_child(_visual)
	_shot_rng.randomize()
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 10.0
	add_child(cam)
	cam.make_current()


func _physics_process(delta: float) -> void:
	if not _alive:
		velocity = Vector2.ZERO
		if _visual:
			_visual.set_locomotion(false)
		return
	_tick_external_effects(delta)
	var speed := (inventory.get_stat(StatIds.MOVE_SPEED) if inventory else 220.0) * _external_slow_mul
	var intent := -move_intent if _invert_timer > 0.0 else move_intent
	velocity = JoystickMath.move_intent(intent, speed)
	move_and_slide()
	_update_aim(delta)
	var moving := velocity.length_squared() > 4.0
	if _visual:
		_visual.scale.x = absf(_visual.scale.y) * _facing
		_visual.set_locomotion(moving)
	_update_weapon(delta)


func apply_external_slow(mul: float, duration: float) -> void:
	if duration <= 0.0:
		return
	_external_slow_mul = minf(_external_slow_mul, clampf(mul, 0.2, 1.0))
	_external_slow_timer = maxf(_external_slow_timer, duration)


func external_slow_factor() -> float:
	return _external_slow_mul if _external_slow_timer > 0.0 else 1.0


func apply_control_invert(duration: float) -> void:
	if duration <= 0.0:
		return
	_invert_timer = maxf(_invert_timer, duration)


func is_control_inverted() -> bool:
	return _invert_timer > 0.0


func apply_pull_impulse(toward_pos: Vector2, strength: float) -> void:
	if not _alive or strength <= 0.0:
		return
	var diff := toward_pos - global_position
	var dist := diff.length()
	if dist <= 1.0:
		return
	global_position += (diff / dist) * minf(strength * 0.35, dist * 0.6)


func current_shaker_flags() -> PackedStringArray:
	var out := PackedStringArray()
	if design == null:
		return out
	for iid in _current_load:
		var fid := design.ingredient_flag(iid)
		if not fid.is_empty() and not out.has(fid):
			out.append(fid)
	return out


func _tick_external_effects(delta: float) -> void:
	if _external_slow_timer > 0.0:
		_external_slow_timer = maxf(0.0, _external_slow_timer - delta)
		if _external_slow_timer <= 0.0:
			_external_slow_mul = 1.0
	if _invert_timer > 0.0:
		_invert_timer = maxf(0.0, _invert_timer - delta)


func receive_hit(amount: float) -> void:
	if not _alive:
		return
	if sandbox_invincible:
		hp = max_hp
		return
	hp = maxf(0.0, hp - amount)
	_play_hurt_feedback()
	stats_changed.emit()
	if inventory:
		var ctx := EffectContext.new()
		ctx.base_damage = amount
		inventory.emit_hook(EffectHooks.ON_HURT, ctx)
	if hp <= 0.0:
		_die()


func _sync_from_stats() -> void:
	if inventory == null:
		return
	max_hp = inventory.get_stat(StatIds.MAX_HP)
	hp = max_hp
	stats_changed.emit()


func _update_weapon(delta: float) -> void:
	if deck == null or combat_locked:
		return
	match _phase:
		Phase.IDLE:
			_start_load_cycle()
		Phase.RELOADING:
			_tick_reload(delta)
		Phase.FIRING:
			_tick_fire(delta)


func _start_load_cycle() -> void:
	if deck.total_count() <= 0 and _current_load.is_empty():
		return
	_current_load = deck.draw_load()
	load_changed.emit(_current_load)
	stats_changed.emit()
	if _current_load.is_empty():
		return
	var show_s := balance.get_float("shaker", "show_seconds", 0.65) if balance else 0.65
	var shake_s := balance.get_float("shaker", "shake_seconds", 0.48) if balance else 0.48
	_cycle.start(_current_load, show_s, shake_s)
	_phase = Phase.RELOADING
	_last_show_index = -1
	_shot_state = null
	if _visual:
		_visual.begin_reload_slots(mini(3, _current_load.size() if _current_load.size() > 0 else 3))
	_sync_visual_to_cycle()


func _tick_reload(delta: float) -> void:
	_cycle.tick(delta)
	_sync_visual_to_cycle()
	if _cycle.phase == ReloadCycle.Phase.FIRING:
		_begin_fire_volley()


func _shaker_def() -> Dictionary:
	if not _shaker_cache.is_empty() and str(_shaker_cache.get("id", "")) == equipped_shaker_id:
		return _shaker_cache
	if design:
		_shaker_cache = design.get_shaker(equipped_shaker_id).duplicate(true)
	else:
		_shaker_cache = {
			"id": "tin",
			"shots": 10,
			"pattern": "straight",
			"dmg": 1.0,
			"fire_rate": 1.0,
			"bullet_scale": 1.0,
		}
	if _shaker_cache.is_empty():
		_shaker_cache = {
			"id": equipped_shaker_id,
			"shots": 10,
			"pattern": "straight",
			"dmg": 1.0,
			"fire_rate": 1.0,
			"bullet_scale": 1.0,
		}
	return _shaker_cache


func _begin_fire_volley() -> void:
	# 摇杯消耗装填并锁定 shotState
	_shot_state = ShotState.merge(design, _current_load)
	if deck:
		deck.discard_load(_current_load)
	var consumed := _current_load.duplicate()
	_current_load.clear()
	load_changed.emit(_current_load)
	stats_changed.emit()

	var cup := _shaker_def()
	var shots := int(cup.get("shots", 10))
	var fire_rate := float(cup.get("fire_rate", 1.0))
	fire_rate = maxf(0.2, fire_rate)
	if _shot_state:
		fire_rate *= maxf(0.2, _shot_state.fire_rate_multiplier())
	_shots_left = maxi(1, shots)
	_shot_interval = 0.085 / fire_rate
	_shot_timer = 0.0
	_fire_tail = balance.get_float("shaker", "fire_seconds", 0.28) if balance else 0.28
	_phase = Phase.FIRING
	if _visual:
		_visual.begin_fire()
		_visual.fire_progress = 0.0
	# tradeoffs.release_delay：出手额外延迟
	var delay := _shot_state.release_delay() if _shot_state else 0.0
	if delay > 0.0:
		_shot_timer = delay
		return
	# 立刻打出第一发
	_fire_one_shot()
	_shots_left -= 1
	_shot_timer = _next_shot_interval()
	# consumed 仅用于调试引用，避免未用警告
	consumed = consumed


func _tick_fire(delta: float) -> void:
	if _shots_left > 0:
		_shot_timer -= delta
		while _shot_timer <= 0.0 and _shots_left > 0:
			_fire_one_shot()
			_shots_left -= 1
			_shot_timer += _next_shot_interval()
		if _visual:
			var cup := _shaker_def()
			var total := maxf(1.0, float(cup.get("shots", 10)))
			var done := total - float(_shots_left)
			_visual.fire_progress = clampf(done / total, 0.0, 1.0)
		return
	_fire_tail = maxf(0.0, _fire_tail - delta)
	if _visual:
		_visual.fire_progress = 1.0
	if _fire_tail > 0.0:
		return
	if _visual:
		_visual.end_weapon_anim(velocity.length_squared() > 4.0)
	_phase = Phase.IDLE
	_start_load_cycle()


func _sync_visual_to_cycle() -> void:
	if _visual == null:
		return
	match _cycle.phase:
		ReloadCycle.Phase.SHOWING:
			if _cycle.show_index != _last_show_index:
				_last_show_index = _cycle.show_index
				var iid := _cycle.current_show_id()
				var col := design.ingredient_color(iid) if design else Color(1.0, 0.55, 0.12, 1)
				_visual.begin_show_ammo(iid, col, _cycle.show_index)
			_visual.show_progress = _cycle.showing_progress()
		ReloadCycle.Phase.SHAKING:
			if not _visual.shake_active:
				_visual.begin_shake()
		_:
			pass


func _aim_turn_rate_rad() -> float:
	var deg := 450.0
	if balance:
		deg = balance.get_float("player", "aim_turn_deg_per_sec", 450.0)
	return deg_to_rad(maxf(1.0, deg))


func _desired_aim_dir() -> Vector2:
	## 期望朝向：优先当前最近敌；无敌人时跟移动意图；再否则保持。
	var max_range := inventory.get_stat(StatIds.RANGE) if inventory else 420.0
	var enemies: Array = _enemies_provider.call() if _enemies_provider.is_valid() else []
	var target := Targeting.find_nearest(global_position, enemies, max_range)
	if target == null:
		target = Targeting.find_nearest(global_position, enemies, INF)
	if target != null:
		var dir := Targeting.direction_toward(global_position, target.global_position)
		if dir.length_squared() > 0.0001:
			return dir.normalized()
	if move_intent.length_squared() > 0.0001:
		return move_intent.normalized()
	if _aim_dir.length_squared() > 0.0001:
		return _aim_dir.normalized()
	return Vector2.RIGHT


func _update_aim(delta: float) -> void:
	var desired := _desired_aim_dir()
	if _aim_dir.length_squared() < 0.0001:
		_aim_dir = desired
	var max_step := _aim_turn_rate_rad() * maxf(delta, 0.0)
	var cur := _aim_dir.angle()
	var want := desired.angle()
	var diff := wrapf(want - cur, -PI, PI)
	var step := clampf(diff, -max_step, max_step)
	_aim_dir = Vector2.from_angle(cur + step)
	_facing = 1.0 if _aim_dir.x >= 0.0 else -1.0


func _aim_direction() -> Vector2:
	## 出弹用当前枪口朝向（已限速）；逐发仍由 _update_aim 追最近敌。
	if _aim_dir.length_squared() > 0.0001:
		return _aim_dir.normalized()
	return Vector2.RIGHT * _facing


## 杯 pattern 张角：优先 shaker.params.spread_deg / cone_deg，其次 rules.patterns；cone5 的半锥角。
func _pattern_spread(pattern: String, fallback: float) -> float:
	if design == null:
		return fallback
	var cup_p := design.shaker_params(equipped_shaker_id)
	var rule := design.pattern_rule(pattern)
	if pattern == "cone5":
		var cone := float(cup_p.get("cone_deg", rule.get("cone_deg", 0.0)))
		if cone > 0.0:
			return deg_to_rad(cone * 0.5) / 1.35
	var sd := float(cup_p.get("spread_deg", rule.get("spread_deg", 0.0)))
	if sd > 0.0:
		return deg_to_rad(sd)
	return fallback


func _next_shot_interval() -> float:
	## Gap to the next shot, jittered by ±fire_interval_jitter (symmetric, so the average cadence is unchanged).
	var jitter := balance.get_float("shaker", "fire_interval_jitter", 0.15) if balance else 0.15
	jitter = clampf(jitter, 0.0, 0.9)
	if jitter <= 0.0:
		return _shot_interval
	return _shot_interval * _shot_rng.randf_range(1.0 - jitter, 1.0 + jitter)


func _apply_aim_spread(dir: Vector2) -> Vector2:
	## Random angular deviation per bullet, ±aim_spread_deg.
	var deg := balance.get_float("bullet", "aim_spread_deg", 5.0) if balance else 5.0
	if deg <= 0.0 or dir.length_squared() < 0.0001:
		return dir
	return dir.rotated(deg_to_rad(_shot_rng.randf_range(-deg, deg)))


func _fire_one_shot() -> void:
	var cup := _shaker_def()
	var pattern := str(cup.get("pattern", "straight"))
	var dmg_mul := float(cup.get("dmg", 1.0))
	var scale_mul := float(cup.get("bullet_scale", 1.0))
	var aim := _aim_direction()
	var spread := balance.get_float("shaker", "muzzle_spread", 0.22) if balance else 0.22
	spread = _pattern_spread(pattern, spread)
	var dirs := ShakerPattern.directions(pattern, aim, spread)
	var state := _shot_state if _shot_state else ShotState.new()
	var hp_ratio := (hp / max_hp) if max_hp > 0.0 else 1.0
	var shot_base := balance.get_float("bullet", "base_damage", 1.0) if balance else 1.0
	var base_dmg := shot_base * dmg_mul * state.damage_multiplier(hp_ratio)
	if inventory:
		base_dmg *= maxf(0.25, inventory.get_stat(StatIds.DAMAGE) / 10.0)
	var speed := (balance.get_float("bullet", "speed", 1120.0) if balance else 1120.0) * state.speed_multiplier()
	var life := (balance.get_float("bullet", "lifetime", 0.8) if balance else 0.8) * state.lifetime_multiplier()
	var br := (balance.get_float("bullet", "radius", 10.0) if balance else 10.0) * scale_mul * state.scale_multiplier()
	var col := state.layered_color(design)
	var extra := state.extra_shot_count()
	for dir in dirs:
		if extra > 0 and state.extra_layout == "fan":
			var total := extra + 1
			var step := deg_to_rad(12.0)
			for i in total:
				var t := float(i) - float(total - 1) * 0.5
				_spawn_bullet(_apply_aim_spread(dir.rotated(t * step)), base_dmg, speed, life, br, col, state, false)
		else:
			_spawn_bullet(_apply_aim_spread(dir), base_dmg, speed, life, br, col, state, false)
			if extra > 0:
				var side := dir.orthogonal().normalized()
				for i in extra:
					var sign := -1.0 if i % 2 == 0 else 1.0
					var rank := float(i / 2 + 1)
					var bullet := _spawn_bullet(_apply_aim_spread(dir), base_dmg, speed, life, br, col, state, false)
					if bullet:
						bullet.global_position += side * sign * rank * 22.0
	if inventory:
		var ctx := EffectContext.new()
		ctx.base_damage = base_dmg * float(dirs.size())
		ctx.range_value = inventory.get_stat(StatIds.RANGE)
		inventory.emit_hook(EffectHooks.ON_FIRE, ctx)


func _spawn_bullet(
	dir: Vector2,
	dmg: float,
	speed: float,
	life: float,
	br: float,
	col: Color,
	state: ShotState,
	as_child: bool
) -> Bullet:
	var bullet := Bullet.new()
	_apply_bullet_feel(bullet)
	bullet.setup(
		global_position + dir * (_radius + 6.0),
		dir,
		speed,
		dmg,
		life,
		br,
		col,
		"liquid",
		equipped_shaker_id
	)
	bullet.is_split_child = as_child
	bullet.apply_shot_flags(state)
	bullet.split_dmg_ratio = state.split_damage_ratio()
	if as_child:
		bullet.split_on_hit = 0
		bullet.pierce_left = 0
	bullet.damage_resolver = func(_target: Node) -> float:
		var base := dmg
		if inventory == null:
			return base
		var ctx := EffectContext.new()
		ctx.base_damage = base
		inventory.emit_hook(EffectHooks.ON_HIT, ctx)
		return ctx.total_damage()
	bullet.on_killed = func(_target: Node, dealt: float) -> void:
		if inventory:
			var ctx := EffectContext.new()
			ctx.base_damage = dealt
			inventory.emit_hook(EffectHooks.ON_KILL, ctx)
		if state and state.harvest_bonus_chance() > 0.0:
			ingredient_gained.emit("__harvest__")
	var homing_rng := state.homing_range() if state else 0.0
	bullet.homing_target = func() -> Node2D:
		var enemies: Array = _enemies_provider.call() if _enemies_provider.is_valid() else []
		return Targeting.find_nearest(bullet.global_position, enemies, homing_rng if homing_rng > 0.0 else 520.0)
	bullet.aoe_query = func(origin: Vector2, rad: float) -> Array:
		var out: Array = []
		var enemies: Array = _enemies_provider.call() if _enemies_provider.is_valid() else []
		for e in enemies:
			if e == null or not is_instance_valid(e):
				continue
			if e is Node2D and (e as Node2D).global_position.distance_to(origin) <= rad:
				out.append(e)
		return out
	bullet.spawn_child = func(origin: Vector2, child_dir: Vector2, child_dmg: float) -> void:
		var child := Bullet.new()
		_apply_bullet_feel(child)
		child.setup(origin, child_dir, speed * 0.85, child_dmg, life * 0.7, br * 0.75, col, "liquid", "split")
		child.is_split_child = true
		child.apply_shot_flags(state)
		child.split_dmg_ratio = state.split_damage_ratio()
		child.split_on_hit = 0
		child.pierce_left = 0
		child.damage_resolver = bullet.damage_resolver
		child.on_killed = bullet.on_killed
		child.homing_target = bullet.homing_target
		child.aoe_query = bullet.aoe_query
		if _bullet_container:
			_bullet_container.add_child(child)
		else:
			add_child(child)
		fired.emit(child)
	if _bullet_container:
		_bullet_container.add_child(bullet)
	else:
		add_child(bullet)
	fired.emit(bullet)
	return bullet


func _apply_bullet_feel(bullet: Bullet) -> void:
	## Must run before setup(): setup uses muzzle_speed_mul for the exit speed.
	if balance == null:
		return
	bullet.muzzle_speed_mul = maxf(0.05, balance.get_float("bullet", "muzzle_speed_mul", bullet.muzzle_speed_mul))
	bullet.end_speed_mul = maxf(0.05, balance.get_float("bullet", "end_speed_mul", bullet.end_speed_mul))
	bullet.landing_seconds = maxf(0.0, balance.get_float("bullet", "landing_seconds", bullet.landing_seconds))


## 开局选杯：设为本局杯子并清缓存。
func equip_shaker(id: String) -> void:
	if id.is_empty():
		return
	if design and not design.has_shaker(id):
		return
	equipped_shaker_id = id
	_shaker_cache = {}
	stats_changed.emit()


func _play_hurt_feedback() -> void:
	if _visual == null:
		return
	if _hurt_tween != null and _hurt_tween.is_valid():
		_hurt_tween.kill()
	_visual.modulate = Color(1.0, 0.45, 0.42, 1.0)
	_hurt_tween = create_tween()
	_hurt_tween.tween_property(_visual, "modulate", Color.WHITE, 0.22).set_ease(Tween.EASE_OUT)



## 吧台复活：恢复存活状态与生命，可选传送到指定位置。
func revive(at_pos: Vector2 = Vector2.INF, fill_hp: bool = true) -> void:
	_alive = true
	_phase = Phase.IDLE
	_cycle = ReloadCycle.new()
	_current_load.clear()
	_shots_left = 0
	_shot_state = null
	if fill_hp:
		hp = max_hp
	velocity = Vector2.ZERO
	if at_pos != Vector2.INF:
		global_position = at_pos
	if _visual:
		_visual.modulate = Color.WHITE
	load_changed.emit(_current_load.duplicate())
	stats_changed.emit()


func _die() -> void:
	_alive = false
	velocity = Vector2.ZERO
	_phase = Phase.IDLE
	died.emit()
	stats_changed.emit()
