extends Node2D
## Draws LiquidFlowSim wall segments.

@export var sim_path: NodePath
@export var line_color := Color(0.78, 0.82, 0.90, 0.95)
@export var line_width := 6.0

var _sim: LiquidFlowSim


func _ready() -> void:
	if sim_path != NodePath(""):
		_sim = get_node_or_null(sim_path) as LiquidFlowSim


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _sim == null:
		_sim = get_node_or_null(sim_path) as LiquidFlowSim
	if _sim == null:
		return
	_sim.draw_walls_on(self, line_color, line_width)
