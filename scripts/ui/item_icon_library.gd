extends RefCounted
class_name ItemIconLibrary

## Cached loader for the 95 approved minimalist pixel item icons (ink + white).
## Callers should render with CanvasItem.TEXTURE_FILTER_NEAREST and centered aspect fit.

const INK_DIR := "res://assets/icons/items/ink"
const WHITE_DIR := "res://assets/icons/items/white"
const DARK_BG_LUMINANCE := 0.45

static var _cache_ink: Dictionary = {}
static var _cache_white: Dictionary = {}


static func icon_path(item_id: String, inverted: bool = false) -> String:
	if item_id.is_empty():
		return ""
	var base := WHITE_DIR if inverted else INK_DIR
	return "%s/%s.png" % [base, item_id]


static func has_icon(item_id: String, inverted: bool = false) -> bool:
	var p := icon_path(item_id, inverted)
	return not p.is_empty() and ResourceLoader.exists(p)


static func get_icon(item_id: String, inverted: bool = false) -> Texture2D:
	if item_id.is_empty():
		return null
	var cache := _cache_white if inverted else _cache_ink
	if cache.has(item_id):
		return cache[item_id] as Texture2D
	var p := icon_path(item_id, inverted)
	var tex: Texture2D = null
	if ResourceLoader.exists(p):
		var res := ResourceLoader.load(p)
		if res is Texture2D:
			tex = res as Texture2D
	cache[item_id] = tex
	return tex


static func should_use_white(bg_color: Color) -> bool:
	return bg_color.get_luminance() < DARK_BG_LUMINANCE


static func get_icon_for_bg(item_id: String, bg_color: Color) -> Texture2D:
	return get_icon(item_id, should_use_white(bg_color))


static func icon_rect_in(bounds: Rect2, tex: Texture2D, pad_ratio: float = 0.14) -> Rect2:
	if tex == null or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return Rect2()
	var tsz := tex.get_size()
	if tsz.x <= 0.0 or tsz.y <= 0.0:
		return Rect2()
	var pad := clampf(pad_ratio, 0.0, 0.4)
	var inner_w := bounds.size.x * (1.0 - pad * 2.0)
	var inner_h := bounds.size.y * (1.0 - pad * 2.0)
	var scale := minf(inner_w / tsz.x, inner_h / tsz.y)
	var draw_w := tsz.x * scale
	var draw_h := tsz.y * scale
	var origin := Vector2(
		bounds.position.x + (bounds.size.x - draw_w) * 0.5,
		bounds.position.y + (bounds.size.y - draw_h) * 0.5
	)
	return Rect2(origin, Vector2(draw_w, draw_h))
