extends CharacterBody2D
class_name Player

## 小猫调酒师：摇杆移动 + 背包弹药装填/摇杯/连射循环。

signal died
signal stats_changed
signal fired(bullet: Bullet)
signal load_changed(load_ids: Array)

enum Phase { IDLE, SHAKING, FIRING }

var inventory: Inventory
var balance: CombatBalance
var ammo_catalog: AmmoCatalog
var deck: AmmoDeck

var move_intent: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0

var _alive: bool = true
var _radius: float = 28.0
var _bullet_container: Node
var _enemies_provider: Callable
var _visual: CatVisual
var _phase: int = Phase.IDLE
var _shake_left: float = 0.0
var _current_load: Array[String] = []
var _facing: float = 1.0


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
	_radius = balance.get_float("player", "radius", 28.0)
	_sync_from_stats()


func is_alive() -> bool:
	return _alive and is_instance_valid(self)


func set_move_intent(dir: Vector2) -> void:
	move_intent = dir


func get_phase_name() -> String:
	match _phase:
		Phase.SHAKING:
			return "摇杯"
		Phase.FIRING:
			return "射击"
		_:
			return "装填"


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
	_visual.bounce_amp = balance.get_float("player", "bounce_amp", 7.0) if balance else 7.0
	_visual.bounce_hz = balance.get_float("player", "bounce_hz", 7.5) if balance else 7.5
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
			_visual.moving = false
		return
	var speed := inventory.get_stat(StatIds.MOVE_SPEED) if inventory else 220.0
	velocity = JoystickMath.move_intent(move_intent, speed)
	move_and_slide()
	if move_intent.length_squared() > 0.0001:
		_facing = 1.0 if move_intent.x >= 0.0 else -1.0
	if _visual:
		_visual.moving = velocity.length_squared() > 4.0
		_visual.facing = _facing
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
		Phase.SHAKING:
			_shake_left -= delta
			if _shake_left <= 0.0:
				_phase = Phase.FIRING
				_fire_current_load()
				_phase = Phase.IDLE
				# 立刻进入下一轮：同帧再尝试装填
				_start_load_cycle()
		Phase.FIRING:
			pass


func _start_load_cycle() -> void:
	## 没弹药就停；有弹药则抽装并进入摇杯。无目标时仍装填/射击（方向取最近或面朝）。
	if deck.total_count() <= 0 and _current_load.is_empty():
		return
	_current_load = deck.draw_load()
	load_changed.emit(_current_load)
	stats_changed.emit()
	if _current_load.is_empty():
		return
	_phase = Phase.SHAKING
	_shake_left = balance.get_float("shaker", "shake_seconds", 0.42) if balance else 0.42
	if _visual:
		_visual.shake_t = _shake_left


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
				_visual.facing = _facing
			return dir
	return Vector2.RIGHT * _facing


func _fire_current_load() -> void:
	if _current_load.is_empty():
		return
	var dir := _aim_direction()
	var spread := balance.get_float("shaker", "muzzle_spread", 0.12) if balance else 0.12
	var n := _current_load.size()
	for i in n:
		var ammo_id := _current_load[i]
		var ang := 0.0
		if n > 1:
			ang = lerpf(-spread, spread, float(i) / float(n - 1))
		var shot_dir := dir.rotated(ang)
		_spawn_bullet(shot_dir, ammo_id, _current_load.duplicate())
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
	## 命中伤害以装填公式为准；仍抛 on_hit 钩子供未来道具协同（不改伤害基线除非钩子自己加）。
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
