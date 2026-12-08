extends CharacterBody2D
class_name Player

## 小猫调酒师（定稿 B）：待机/走路动画 + 一发一发装填展示 → 摇杯 → 射击。

signal died
signal stats_changed
signal fired(bullet: Bullet)
signal load_changed(load_ids: Array)

enum Phase { IDLE, RELOADING, FIRING }

var inventory: Inventory
var balance: CombatBalance
var ammo_catalog: AmmoCatalog
var deck: AmmoDeck

var move_intent: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0

var _alive: bool = true
var _radius: float = 30.0
var _bullet_container: Node
var _enemies_provider: Callable
var _visual: CatVisual
var _phase: int = Phase.IDLE
var _cycle: ReloadCycle = ReloadCycle.new()
var _current_load: Array[String] = []
var _facing: float = 1.0
var _last_show_index: int = -1
var _fire_timer: float = 0.0
var _fire_hold_s: float = 0.25


func setup(
	p_inventory: Inventory,
	p_balance: CombatBalance,
	bullet_container: Node,
	enemies_provider: Callable,
	p_deck: AmmoDeck,
	p_ammo_catalog: AmmoCatalog
) -> void:
	inventory = p_inventory
	balance = p_balance
	_bullet_container = bullet_container
	_enemies_provider = enemies_provider
	deck = p_deck
	ammo_catalog = p_ammo_catalog
	_radius = balance.get_float("player", "radius", 30.0)
	_sync_from_stats()


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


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
	var speed := inventory.get_stat(StatIds.MOVE_SPEED) if inventory else 220.0
	velocity = JoystickMath.move_intent(move_intent, speed)
	move_and_slide()
	if move_intent.length_squared() > 0.0001:
		_facing = 1.0 if move_intent.x >= 0.0 else -1.0
	var moving := velocity.length_squared() > 4.0
	if _visual:
		_visual.scale.x = absf(_visual.scale.y) * _facing
		if _phase == Phase.IDLE:
			_visual.set_locomotion(moving)
		elif _phase == Phase.FIRING:
			pass
		elif _phase == Phase.RELOADING and (
			_cycle.phase == ReloadCycle.Phase.SHOWING or _cycle.phase == ReloadCycle.Phase.SHAKING
		):
			pass
		else:
			_visual.set_locomotion(moving)
	_update_weapon(delta)


func receive_hit(amount: float) -> void:
	if not _alive:
		return
	hp = maxf(0.0, hp - amount)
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
	if deck == null:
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
	var show_s := balance.get_float("shaker", "show_seconds", 0.32) if balance else 0.32
	var shake_s := balance.get_float("shaker", "shake_seconds", 0.48) if balance else 0.48
	_cycle.start(_current_load, show_s, shake_s)
	_phase = Phase.RELOADING
	_last_show_index = -1
	_sync_visual_to_cycle()


func _tick_reload(delta: float) -> void:
	_cycle.tick(delta)
	_sync_visual_to_cycle()
	if _cycle.phase == ReloadCycle.Phase.FIRING:
		_begin_fire_pose()


func _begin_fire_pose() -> void:
	_phase = Phase.FIRING
	_fire_hold_s = balance.get_float("shaker", "fire_seconds", 0.25) if balance else 0.25
	_fire_timer = _fire_hold_s
	if _visual:
		_visual.begin_fire()
		_visual.fire_progress = 0.0
	_fire_current_load()


func _tick_fire(delta: float) -> void:
	_fire_timer = maxf(0.0, _fire_timer - delta)
	if _visual and _fire_hold_s > 0.0:
		_visual.fire_progress = 1.0 - clampf(_fire_timer / _fire_hold_s, 0.0, 1.0)
	elif _visual:
		_visual.fire_progress = 1.0
	if _fire_timer > 0.0:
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
				var ammo_id := _cycle.current_show_id()
				var def: AmmoDefinition = ammo_catalog.get_ammo(ammo_id) if ammo_catalog else null
				var visual := def.visual if def else ammo_id
				_visual.begin_show_ammo(visual)
			_visual.show_progress = _cycle.showing_progress()
		ReloadCycle.Phase.SHAKING:
			if not _visual.shake_active:
				_visual.begin_shake()
		_:
			pass


func _aim_direction() -> Vector2:
	var max_range := inventory.get_stat(StatIds.RANGE) if inventory else 420.0
	var enemies: Array = _enemies_provider.call() if _enemies_provider.is_valid() else []
	var target := Targeting.find_nearest(global_position, enemies, max_range)
	if target == null:
		target = Targeting.find_nearest(global_position, enemies, INF)
	if target != null:
		var dir := Targeting.direction_toward(global_position, target.global_position)
		if dir != Vector2.ZERO:
			_facing = 1.0 if dir.x >= 0.0 else -1.0
			if _visual:
				_visual.scale.x = absf(_visual.scale.y) * _facing
			return dir
	return Vector2.RIGHT * _facing


func _fire_current_load() -> void:
	if _current_load.is_empty():
		return
	var dir := _aim_direction()
	var spread := balance.get_float("shaker", "muzzle_spread", 0.12) if balance else 0.12
	var n := _current_load.size()
	var load_copy := _current_load.duplicate()
	for i in n:
		var ammo_id := _current_load[i]
		var ang := 0.0
		if n > 1:
			ang = lerpf(-spread, spread, float(i) / float(n - 1))
		_spawn_bullet(dir.rotated(ang), ammo_id, load_copy)
	if inventory:
		var ctx := EffectContext.new()
		ctx.base_damage = float(n)
		ctx.range_value = inventory.get_stat(StatIds.RANGE)
		inventory.emit_hook(EffectHooks.ON_FIRE, ctx)
	deck.discard_load(_current_load)
	_current_load.clear()
	load_changed.emit(_current_load)
	stats_changed.emit()


func _spawn_bullet(dir: Vector2, ammo_id: String, load_ids: Array) -> void:
	var def: AmmoDefinition = ammo_catalog.get_ammo(ammo_id) if ammo_catalog else null
	var dmg := AmmoDamage.damage_for_load(ammo_id, load_ids)
	var speed := balance.get_float("bullet", "speed", 560.0)
	var life := balance.get_float("bullet", "lifetime", 1.6)
	var br := balance.get_float("bullet", "radius", 10.0)
	var col := def.color if def else Color(1.0, 0.55, 0.12, 1)
	var visual := def.visual if def else "orange_slice"
	var bullet := Bullet.new()
	bullet.setup(
		global_position + dir * (_radius + 6.0),
		dir,
		speed,
		dmg,
		life,
		br,
		col,
		visual,
		ammo_id
	)
	bullet.damage_resolver = func(_target: Node) -> float:
		var base := AmmoDamage.damage_for_load(ammo_id, load_ids)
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
	if _bullet_container:
		_bullet_container.add_child(bullet)
	else:
		add_child(bullet)
	fired.emit(bullet)


func _die() -> void:
	_alive = false
	velocity = Vector2.ZERO
	_phase = Phase.IDLE
	died.emit()
	stats_changed.emit()
