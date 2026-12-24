extends Node
class_name PhaseSpawner

## 昼夜刷怪（数据驱动 EnemyCatalog，19 只怪物）：
## - 白天：按 unlock_day / spawn_weight 刷白天野外小怪，且每天野外定刷 1 只对应七宗罪小 Boss（D1–D7）。
## - 夜晚：按 unlock_day / spawn_weight / group_size 刷夜晚恶魔军团，且第 7 夜定刷最终 Boss 大恶魔。
## - 仍保留 spawn_wild_at / spawn_demon_at 兼容旧测试与联调。

signal wine_bottle_dropped(pos: Vector2)

const DAY_INTERVAL := 1.35
const DAY_MAX_ALIVE := 10
const NIGHT_INTERVAL := 0.95
const NIGHT_BASE_MAX := 12
const DEMON_FIRST_DELAY := 8.0
const DEMON_RESPAWN := 18.0

var day_night: DayNightCycle
var camp: CampStorage
var balance: CombatBalance
var player: Node2D
var enemy_container: Node
var spawner: EnemySpawner
var layout: CampLayout
var bottle_layer: Node
var catalog: EnemyCatalog
var enabled: bool = true

var _timer: float = 0.0
var _demon_timer: float = DEMON_FIRST_DELAY
var _rng := RandomNumberGenerator.new()
var _active_demon: WineDemon = null
var _sin_spawned_day: int = 0
var _night_boss_spawned_day: int = 0
var _active_sin_boss: Enemy = null
var _active_night_boss: Enemy = null


func setup(
	p_day_night: DayNightCycle,
	p_camp: CampStorage,
	p_balance: CombatBalance,
	p_player: Node2D,
	p_container: Node,
	p_spawner: EnemySpawner,
	p_layout: CampLayout,
	p_bottle_layer: Node,
	p_catalog: EnemyCatalog = null
) -> void:
	day_night = p_day_night
	camp = p_camp
	balance = p_balance
	player = p_player
	enemy_container = p_container
	spawner = p_spawner
	layout = p_layout
	bottle_layer = p_bottle_layer
	catalog = p_catalog if p_catalog != null else EnemyCatalog.load_default()
	_rng.randomize()
	name = "PhaseSpawner"
	if day_night and not day_night.phase_changed.is_connected(_on_phase_changed):
		day_night.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(
		day_night.phase if day_night else DayNightCycle.Phase.DAY,
		day_night.phase if day_night else DayNightCycle.Phase.DAY
	)


func _on_phase_changed(_prev: int, _next: int) -> void:
	_timer = 0.0
	_demon_timer = DEMON_FIRST_DELAY
	if spawner:
		spawner.enabled = false


func _physics_process(delta: float) -> void:
	if not enabled or day_night == null or player == null:
		return
	if day_night.is_terminal():
		return
	if player.has_method("is_alive") and not player.is_alive():
		return
	match day_night.phase:
		DayNightCycle.Phase.DAY:
			_tick_day(delta)
		DayNightCycle.Phase.NIGHT:
			_tick_night(delta)
		_:
			pass


func _current_day() -> int:
	return maxi(1, day_night.day) if day_night else 1


func _bar_center() -> Vector2:
	return layout.bar_center if layout else Vector2(0, 280)


func _effect_container() -> Node:
	if enemy_container != null and enemy_container.get_parent() != null:
		return enemy_container.get_parent()
	return enemy_container


func _tick_day(delta: float) -> void:
	var d := _current_day()
	if _sin_spawned_day != d and catalog != null:
		var sin_def := catalog.sin_boss_for_day(d)
		if not sin_def.is_empty():
			_sin_spawned_day = d
			_active_sin_boss = _spawn_from_def(sin_def, _spawn_pos_outside_fence(220.0, 360.0))
	_timer += delta
	while _timer >= DAY_INTERVAL and _alive_count() < DAY_MAX_ALIVE:
		_timer -= DAY_INTERVAL
		_spawn_wild()


func _tick_night(delta: float) -> void:
	var tier := camp.extra_enemy_tier if camp else 0
	var day_n := _current_day()
	if _night_boss_spawned_day != day_n and catalog != null:
		var boss_def := catalog.night_boss_for_day(day_n)
		if not boss_def.is_empty():
			_night_boss_spawned_day = day_n
			_active_night_boss = _spawn_from_def(boss_def, _spawn_pos_outside_fence(160.0, 260.0))
	var max_alive := NIGHT_BASE_MAX + tier * 2 + maxi(0, day_n - 1)
	var interval := maxf(0.45, NIGHT_INTERVAL - tier * 0.05)
	_timer += delta
	while _timer >= interval and _alive_count() < max_alive:
		_timer -= interval
		_spawn_night_group(max_alive)
	_demon_timer -= delta
	if _demon_timer <= 0.0:
		if _active_demon == null or not is_instance_valid(_active_demon) or not _active_demon.is_alive():
			_spawn_demon()
			_demon_timer = DEMON_RESPAWN


func _spawn_wild() -> void:
	if catalog != null:
		var def := catalog.pick_weighted("day", _current_day(), _rng)
		if not def.is_empty():
			_spawn_from_def(def, _spawn_pos_outside_fence())
			return
	var enemy := Enemy.new()
	enemy.setup(balance, player, _spawn_pos_outside_fence(), "normal")
	_register(enemy)


func _spawn_night_group(max_alive: int) -> void:
	if catalog != null:
		var def := catalog.pick_weighted("night", _current_day(), _rng)
		if not def.is_empty():
			var group_size := maxi(1, int(def.get("group_size", 1)))
			var base_pos := _spawn_pos_outside_fence()
			for i in group_size:
				if _alive_count() >= max_alive:
					break
				var off := Vector2.ZERO if i == 0 else Vector2.from_angle(TAU * float(i) / float(group_size)) * 28.0
				_spawn_from_def(def, base_pos + off)
			return
	var enemy := Enemy.new()
	enemy.setup(balance, player, _spawn_pos_outside_fence(), "normal")
	enemy.move_speed *= 1.08
	enemy._base_speed = enemy.move_speed
	_register(enemy)


func _spawn_demon() -> void:
	if day_night == null:
		return
	var demon := WineDemon.new()
	demon.setup_demon(balance, player, _spawn_pos_outside_fence(), day_night, _bar_center())
	_register(demon)
	_active_demon = demon


func spawn_demon_at(pos: Vector2) -> WineDemon:
	var demon := WineDemon.new()
	demon.setup_demon(balance, player, pos, day_night, _bar_center())
	_register(demon)
	_active_demon = demon
	return demon


func spawn_wild_at(pos: Vector2, enemy_id: String = "") -> Enemy:
	if not enemy_id.is_empty() and catalog != null and catalog.has_enemy(enemy_id):
		return spawn_enemy_by_id(enemy_id, pos)
	var enemy := Enemy.new()
	enemy.setup(balance, player, pos, "normal")
	_register(enemy)
	return enemy


func spawn_enemy_by_id(enemy_id: String, pos: Vector2) -> Enemy:
	if catalog == null or not catalog.has_enemy(enemy_id):
		return null
	return _spawn_from_def(catalog.get_enemy(enemy_id), pos)


func spawn_sin_boss_for_day(day: int, pos: Vector2) -> Enemy:
	if catalog == null:
		return null
	var def := catalog.sin_boss_for_day(day)
	if def.is_empty():
		return null
	_sin_spawned_day = day
	_active_sin_boss = _spawn_from_def(def, pos)
	return _active_sin_boss


func spawn_night_boss_for_day(day: int, pos: Vector2) -> Enemy:
	if catalog == null:
		return null
	var def := catalog.night_boss_for_day(day)
	if def.is_empty():
		return null
	_night_boss_spawned_day = day
	_active_night_boss = _spawn_from_def(def, pos)
	return _active_night_boss


func _spawn_from_def(def: Dictionary, pos: Vector2) -> Enemy:
	var enemy := Enemy.new()
	enemy.setup_from_catalog(def, player, pos, day_night, _bar_center(), _effect_container())
	enemy.wine_dropped.connect(_on_enemy_wine_dropped)
	enemy.summon_requested.connect(_on_enemy_summon_requested)
	_register(enemy)
	return enemy


func _on_enemy_wine_dropped(_enemy: Enemy, drop_pos: Vector2) -> void:
	wine_bottle_dropped.emit(drop_pos)


func _on_enemy_summon_requested(boss: Enemy, summon_id: String, count: int) -> void:
	if catalog == null or not catalog.has_enemy(summon_id):
		return
	var origin := boss.global_position if boss != null and is_instance_valid(boss) else _spawn_pos_outside_fence()
	for i in maxi(1, count):
		var ang := TAU * float(i) / float(maxi(1, count))
		var pos := origin + Vector2.from_angle(ang) * 56.0
		_spawn_from_def(catalog.get_enemy(summon_id), pos)


func _register(enemy: Enemy) -> void:
	if enemy_container:
		enemy_container.add_child(enemy)
	if spawner:
		spawner.track_enemy(enemy)


func _spawn_pos_outside_fence(min_pad: float = 80.0, max_pad: float = 220.0) -> Vector2:
	var center := _bar_center()
	var half := layout.fence_half if layout else CampLayout.FENCE_HALF
	for _i in 12:
		var ang := _rng.randf() * TAU
		var dist := maxf(half.x, half.y) + _rng.randf_range(min_pad, max_pad)
		var pos := center + Vector2(cos(ang), sin(ang)) * dist
		if layout == null or not layout.is_inside_fence(pos, 0.0):
			return pos
	return center + Vector2(0, -half.y - min_pad - 60.0)


func _alive_count() -> int:
	if spawner:
		return spawner.alive_count()
	return 0
