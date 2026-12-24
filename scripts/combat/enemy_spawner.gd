extends Node
class_name EnemySpawner

## 持续刷怪：在相机视野外生成，受数量上限约束。

signal enemy_spawned(enemy: Enemy)

var balance: CombatBalance
var player: Node2D
var enemy_container: Node
var camera: Camera2D
var enabled: bool = true

var _timer: float = 0.0
var _rng := RandomNumberGenerator.new()
var _alive: Array[Enemy] = []


func setup(p_balance: CombatBalance, p_player: Node2D, container: Node, p_camera: Camera2D = null) -> void:
	balance = p_balance
	player = p_player
	enemy_container = container
	camera = p_camera
	_rng.randomize()
	_timer = 0.0


func get_alive_enemies() -> Array:
	_prune()
	var out: Array = []
	for e in _alive:
		out.append(e)
	return out


func alive_count() -> int:
	_prune()
	return _alive.size()


func stop() -> void:
	enabled = false


## Register an externally created enemy so aiming / alive_count see it.
func track_enemy(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	if not _alive.has(enemy):
		_alive.append(enemy)
	if not enemy.died.is_connected(_on_enemy_died):
		enemy.died.connect(_on_enemy_died)
	if enemy.has_signal("escaped") and not enemy.escaped.is_connected(_on_enemy_died):
		enemy.escaped.connect(_on_enemy_died)
	enemy_spawned.emit(enemy)


func _physics_process(delta: float) -> void:
	if not enabled or player == null or not is_instance_valid(player):
		return
	if player.has_method("is_alive") and not player.is_alive():
		return
	var interval := balance.get_float("spawner", "interval", 0.55)
	var max_alive := int(balance.get_float("spawner", "max_alive", 36.0))
	_timer += delta
	while _timer >= interval and alive_count() < max_alive:
		_timer -= interval
		_spawn_one()


func _spawn_one() -> void:
	var view := _view_rect()
	var padding := balance.get_float("spawner", "spawn_padding", 80.0)
	var min_dist := balance.get_float("spawner", "min_distance_from_player", 420.0)
	var angle := _rng.randf() * TAU
	var pos := SpawnMath.point_outside_view(player.global_position, view, min_dist, padding, angle)
	var enemy := Enemy.new()
	enemy.setup(balance, player, pos)
	enemy.died.connect(_on_enemy_died)
	_alive.append(enemy)
	enemy_container.add_child(enemy)
	enemy_spawned.emit(enemy)


func _view_rect() -> Rect2:
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var center := player.global_position
	if camera != null and is_instance_valid(camera):
		center = camera.get_screen_center_position()
	return Rect2(center - size * 0.5, size)


func _on_enemy_died(enemy: Enemy) -> void:
	_alive.erase(enemy)


func _prune() -> void:
	var kept: Array[Enemy] = []
	for e in _alive:
		if e != null and is_instance_valid(e) and e.is_alive():
			kept.append(e)
	_alive = kept
