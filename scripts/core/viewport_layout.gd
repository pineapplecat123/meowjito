extends RefCounted
class_name ViewportLayout

## Unified responsive viewport and safe-area inset utility.
## Works with project.godot stretch/mode="canvas_items" + stretch/aspect="expand":
## world and 3D stage fill 100% edge-to-edge while interactive UI controls inset for safe areas.

const BASE_SIZE := Vector2(720.0, 1280.0)
const MAX_HUD_WIDTH := 820.0
const MAX_MODAL_WIDTH := 760.0
const MAX_INSET_RATIO := 0.35

static var _debug_safe_insets: Dictionary = {}


static func set_debug_safe_area_insets(top: float, bottom: float, left: float = 0.0, right: float = 0.0) -> void:
	_debug_safe_insets = {
		"top": maxf(0.0, top),
		"bottom": maxf(0.0, bottom),
		"left": maxf(0.0, left),
		"right": maxf(0.0, right),
	}


static func clear_debug_safe_area_insets() -> void:
	_debug_safe_insets.clear()


static func has_debug_safe_area_insets() -> bool:
	return not _debug_safe_insets.is_empty()


static func get_viewport_size(node_or_vp: Object = null) -> Vector2:
	var vp: Viewport = null
	if node_or_vp is Viewport:
		vp = node_or_vp as Viewport
	elif node_or_vp is Node and (node_or_vp as Node).is_inside_tree():
		vp = (node_or_vp as Node).get_viewport()
	if vp != null:
		var sz := vp.get_visible_rect().size
		if sz.x > 1.0 and sz.y > 1.0:
			return sz
	return BASE_SIZE


## Convert physical pixel safe area Rect2i + window size into logical viewport margins.
static func compute_safe_area_insets(safe_rect: Rect2i, window_size: Vector2i, logical_size: Vector2) -> Dictionary:
	var zero := {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
	if window_size.x <= 0 or window_size.y <= 0:
		return zero
	if safe_rect.size.x <= 0 or safe_rect.size.y <= 0:
		return zero
	if logical_size.x <= 1.0 or logical_size.y <= 1.0:
		return zero

	var left_px := clampi(safe_rect.position.x, 0, window_size.x)
	var top_px := clampi(safe_rect.position.y, 0, window_size.y)
	var right_px := clampi(safe_rect.end.x, left_px, window_size.x)
	var bottom_px := clampi(safe_rect.end.y, top_px, window_size.y)

	var sx := logical_size.x / float(window_size.x)
	var sy := logical_size.y / float(window_size.y)
	var max_x := logical_size.x * MAX_INSET_RATIO
	var max_y := logical_size.y * MAX_INSET_RATIO

	return {
		"top": clampf(float(top_px) * sy, 0.0, max_y),
		"bottom": clampf(float(window_size.y - bottom_px) * sy, 0.0, max_y),
		"left": clampf(float(left_px) * sx, 0.0, max_x),
		"right": clampf(float(window_size.x - right_px) * sx, 0.0, max_x),
	}


static func get_safe_area_insets(node_or_vp: Object = null) -> Dictionary:
	var logical_size := get_viewport_size(node_or_vp)
	var max_x := logical_size.x * MAX_INSET_RATIO
	var max_y := logical_size.y * MAX_INSET_RATIO
	if not _debug_safe_insets.is_empty():
		return {
			"top": clampf(float(_debug_safe_insets.get("top", 0.0)), 0.0, max_y),
			"bottom": clampf(float(_debug_safe_insets.get("bottom", 0.0)), 0.0, max_y),
			"left": clampf(float(_debug_safe_insets.get("left", 0.0)), 0.0, max_x),
			"right": clampf(float(_debug_safe_insets.get("right", 0.0)), 0.0, max_x),
		}
	if DisplayServer.get_name().to_lower().contains("headless"):
		return {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
	var safe_rect := DisplayServer.get_display_safe_area()
	var win_size := DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		win_size = DisplayServer.screen_get_size()
	return compute_safe_area_insets(safe_rect, win_size, logical_size)


static func get_safe_rect(node_or_vp: Object = null) -> Rect2:
	var sz := get_viewport_size(node_or_vp)
	var insets := get_safe_area_insets(node_or_vp)
	var l := float(insets["left"])
	var t := float(insets["top"])
	var r := float(insets["right"])
	var b := float(insets["bottom"])
	return Rect2(Vector2(l, t), Vector2(maxf(1.0, sz.x - l - r), maxf(1.0, sz.y - t - b)))


static func is_landscape(node_or_vp: Object = null) -> bool:
	var sz := get_viewport_size(node_or_vp)
	return sz.x > sz.y


## Horizontally centered clamped band inside safe_rect; returns Vector2(left_x, right_x).
static func centered_band_x(safe_rect: Rect2, max_width: float, margin: float = 18.0) -> Vector2:
	var avail := maxf(120.0, safe_rect.size.x - margin * 2.0)
	var w := minf(avail, max_width)
	var left := safe_rect.position.x + (safe_rect.size.x - w) * 0.5
	return Vector2(left, left + w)


## Centered modal rect clamped inside safe_rect with margin, preventing overflow on any ratio.
static func clamped_modal_rect(safe_rect: Rect2, preferred_size: Vector2, margin: Vector2 = Vector2(20.0, 20.0)) -> Rect2:
	var avail_w := maxf(120.0, safe_rect.size.x - margin.x * 2.0)
	var avail_h := maxf(120.0, safe_rect.size.y - margin.y * 2.0)
	var w := minf(preferred_size.x, avail_w)
	var h := minf(preferred_size.y, avail_h)
	var x := safe_rect.position.x + (safe_rect.size.x - w) * 0.5
	var y := safe_rect.position.y + (safe_rect.size.y - h) * 0.5
	return Rect2(Vector2(x, y), Vector2(w, h))


static func apply_rect_offsets(ctrl: Control, rect: Rect2) -> void:
	if ctrl == null:
		return
	ctrl.anchor_left = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_bottom = 0.0
	ctrl.offset_left = rect.position.x
	ctrl.offset_top = rect.position.y
	ctrl.offset_right = rect.end.x
	ctrl.offset_bottom = rect.end.y
