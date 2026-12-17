extends Node
class_name PhaseSpawner

## 昼夜刷怪：白天野外掉杯材+道具；夜晚波次掉金币；夜晚刷抱酒恶魔。
## 怪通过 EnemySpawner.track_enemy 注册；抱酒恶魔掉酒瓶由 CombatRun._try_drop 处理。

const DAY_INTERVAL := 1.35
const DAY_MAX_ALIVE := 10
const NIGHT_INTERVAL := 0.85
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
var enabled: bool = true

var _timer: float = 0.0
var _demon_timer: float = DEMON_FIRST_DELAY
var _rng := RandomNumberGenerator.new()
var _active_demon: WineDemon = null


func setup(
	p_day_night: DayNightCycle,
	p_camp: CampStorage,
	p_balance: CombatBalance,
	p_player: Node2D,
	p_container: Node,
	p_spawner: EnemySpawner,
	p_layout: CampLayout,
	p_bottle_layer: Node
) -> void:
	day_night = p_day_night
	camp = p_camp
	balance = p_balance
	player = p_player
	enemy_container = p_container
	spawner = p_spawner
	layout = p_layout
	bottle_layer = p_bottle_layer
	_rng.randomize()
	name = "PhaseSpawner"
	if day_night and not day_night.phase_changed.is_connected(_on_phase_changed):
		day_night.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(
		day_night.phase if day_night else DayNightCycle.Phase.DAY,
		day_night.phase if day_night else DayNightCycle.Phase.DAY
	)


func _on_phase_changed(_prev: int, next: int) -> void:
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


func _tick_day(delta: float) -> void:
	_timer += delta
	while _timer >= DAY_INTERVAL and _alive_count() < DAY_MAX_ALIVE:
		_timer -= DAY_INTERVAL
		_spawn_wild()


func _tick_night(delta: float) -> void:
	var tier := camp.extra_enemy_tier if camp else 0
	var day_n := day_night.day if day_night else 1
	var max_alive := NIGHT_BASE_MAX + tier * 2 + maxi(0, day_n - 1)
	var interval := maxf(0.45, NIGHT_INTERVAL - tier * 0.05)
	_timer += delta
	while _timer >= interval and _alive_count() < max_alive:
		_timer -= interval
		_spawn_night_grunt()
	_demon_timer -= delta
	if _demon_timer <= 0.0:
		if _active_demon == null or not is_instance_valid(_active_demon) or not _active_demon.is_alive():
			_spawn_demon()
			_demon_timer = DEMON_RESPAWN


func _spawn_wild() -> void:
	var enemy := Enemy.new()
	enemy.setup(balance, player, _spawn_pos_outside_fence(), "normal")
	_register(enemy)


func _spawn_night_grunt() -> void:
	var enemy := Enemy.new()
	enemy.setup(balance, player, _spawn_pos_outside_fence(), "normal")
	enemy.move_speed *= 1.08
	enemy._base_speed = enemy.move_speed
	_register(enemy)


func _spawn_demon() -> void:
	if day_night == null:
		return
	var demon := WineDemon.new()
	var bar := layout.bar_center if layout else Vector2(0, 280)
	demon.setup_demon(balance, player, _spawn_pos_outside_fence(), day_night, bar)
	_register(demon)
	_active_demon = demon


func spawn_demon_at(pos: Vector2) -> WineDemon:
	var demon := WineDemon.new()
	var bar := layout.bar_center if layout else Vector2(0, 280)
	demon.setup_demon(balance, player, pos, day_night, bar)
	_register(demon)
	_active_demon = demon
	return demon


func spawn_wild_at(pos: Vector2) -> Enemy:
	var enemy := Enemy.new()
	enemy.setup(balance, player, pos, "normal")
	_register(enemy)
	return enemy


func _register(enemy: Enemy) -> void:
	if enemy_container:
		enemy_container.add_child(enemy)
	if spawner:
		spawner.track_enemy(enemy)


func _spawn_pos_outside_fence() -> Vector2:
	var center := layout.bar_center if layout else Vector2(0, 280)
	var half := layout.fence_half if layout else CampLayout.FENCE_HALF
	for _i in 12:
		var ang := _rng.randf() * TAU
		var dist := maxf(half.x, half.y) + _rng.randf_range(80.0, 220.0)
		var pos := center + Vector2(cos(ang), sin(ang)) * dist
		if layout == null or not layout.is_inside_fence(pos, 0.0):
			return pos
	return center + Vector2(0, -half.y - 140.0)


func _alive_count() -> int:
	if spawner:
		return spawner.alive_count()
	return 0
