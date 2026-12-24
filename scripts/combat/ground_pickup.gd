extends Node2D
class_name GroundPickup

## A prop lying on the ground after an enemy dies. The cat walks over it to pick it up.

const BOB_AMP := 4.0
const BOB_HZ := 1.4

var item_id: String = ""
var radius: float = 34.0
var _t: float = 0.0


func _ready() -> void:
	add_to_group("ground_pickups")


func setup(id: String, p_radius: float = 34.0) -> void:
	item_id = id
	radius = p_radius
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	# Soft shadow on the ground, then the pixel sprite bobbing above it.
	draw_set_transform(Vector2(0, radius * 0.55), 0.0, Vector2(1.0, 0.38))
	draw_circle(Vector2.ZERO, radius * 0.62, Color(0, 0, 0, 0.38))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var bob := sin(_t * TAU * BOB_HZ) * BOB_AMP
	# Faint glow ring so drops read against the dark floor.
	draw_circle(Vector2(0, bob - radius * 0.15), radius * 1.05, Color(1.0, 0.92, 0.6, 0.10))
	PropShapes.draw(self, item_id, Vector2(0, bob - radius * 0.15), radius, 1.0)
