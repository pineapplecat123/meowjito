extends Node2D
## Draws wall segments from a SlimeBlobSim or SlimeBlobField.

@export var sim_path: NodePath
@export var line_color := Color(0.78, 0.82, 0.90, 0.95)
@export var line_width := 6.0

var _host: Node


func _ready() -> void:
	if sim_path != NodePath(""):
		_host = get_node_or_null(sim_path)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _host == null:
		_host = get_node_or_null(sim_path)
	if _host == null:
		return
	if _host.has_method("draw_walls_on"):
		_host.call("draw_walls_on", self, line_color, line_width)
