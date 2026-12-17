extends RefCounted
class_name PropShapes

## 每个道具单独一个外形，不按 flag 共用。
## 用在装填掏出展示、头顶槽缩略图、背包里的道具。射出的仍是液体弹。
## 外形按设计文档的 shape 来，数据在 data/design/item_catalog.json。

const INK := Color(0.12, 0.08, 0.06, 1.0)


static var _sprite_cache: Dictionary = {}


static func _sprite(id: String) -> Texture2D:
	if _sprite_cache.has(id):
		return _sprite_cache[id]
	var path := "res://assets/props/%s.png" % id
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_sprite_cache[id] = tex
	return tex


static func _draw_sprite(ci: CanvasItem, tex: Texture2D, center: Vector2, radius: float, alpha: float) -> void:
	var sz := tex.get_size()
	var longest := maxf(sz.x, sz.y)
	if longest <= 0.0:
		return
	var scale := (radius * 2.0) / longest
	var draw_size := sz * scale
	var rect := Rect2(center - draw_size * 0.5, draw_size)
	var prev := ci.texture_filter
	ci.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _tint != Color.WHITE:
		# Same used-prop look as the shape fallback: darker + less saturated.
		tex = _dim_sprite(tex)
	ci.draw_texture_rect(tex, rect, false, Color(1.0, 1.0, 1.0, alpha))
	ci.texture_filter = prev


## Tint for "used" props (in the cup or discard pile): darker and less saturated.
const DIM_BRIGHTNESS := 0.42
const DIM_SATURATION := 0.55

static var _tint := Color.WHITE
static var _dim_sprite_cache: Dictionary = {}


static func _dim_sprite(tex: Texture2D) -> Texture2D:
	var key := tex.resource_path if not tex.resource_path.is_empty() else str(tex.get_instance_id())
	if _dim_sprite_cache.has(key):
		return _dim_sprite_cache[key]
	var img := tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var lum := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			img.set_pixel(x, y, Color(
				lerpf(lum, c.r, DIM_SATURATION) * DIM_BRIGHTNESS,
				lerpf(lum, c.g, DIM_SATURATION) * DIM_BRIGHTNESS,
				lerpf(lum, c.b, DIM_SATURATION) * DIM_BRIGHTNESS,
				c.a))
	var dim := ImageTexture.create_from_image(img)
	_dim_sprite_cache[key] = dim
	return dim


static func dim_tint() -> Color:
	## Grey-ish multiply tint; applied to sprites and to every shape color.
	return Color(DIM_BRIGHTNESS, DIM_BRIGHTNESS, DIM_BRIGHTNESS, 1.0)


static func draw(ci: CanvasItem, id: String, center: Vector2, radius: float, alpha: float = 1.0, dimmed: bool = false) -> void:
	var prev_tint := _tint
	_tint = dim_tint() if dimmed else Color.WHITE
	_draw_inner(ci, id, center, radius, alpha)
	_tint = prev_tint


static func _draw_inner(ci: CanvasItem, id: String, center: Vector2, radius: float, alpha: float) -> void:
	var tex := _sprite(id)
	if tex != null:
		_draw_sprite(ci, tex, center, radius, alpha)
		return
	match id:
		"base_spirit":
			_bottle(ci, center, radius, alpha)
		"lemon":
			_lemon(ci, center, radius, alpha)
		"blueberry":
			_blueberry(ci, center, radius, alpha)
		"watermelon":
			_watermelon(ci, center, radius, alpha)
		"chili":
			_chili(ci, center, radius, alpha, false)
		"ice":
			_ice(ci, center, radius, alpha)
		"soda":
			_soda(ci, center, radius, alpha)
		"seeker_dew":
			_seeker(ci, center, radius, alpha)
		"honey":
			_honey(ci, center, radius, alpha)
		"mint":
			_mint(ci, center, radius, alpha)
		"stardust":
			_stardust(ci, center, radius, alpha)
		"blacksugar":
			_blacksugar(ci, center, radius, alpha)
		"mist":
			_mist(ci, center, radius, alpha)
		"rubber_bead":
			_rubber(ci, center, radius, alpha)
		"nightshade":
			_nightshade(ci, center, radius, alpha)
		"dry_ice":
			_dry_ice(ci, center, radius, alpha)
		"peppercorn":
			_peppercorn(ci, center, radius, alpha)
		"coal_syrup":
			_coal(ci, center, radius, alpha)
		"sherbet":
			_sherbet(ci, center, radius, alpha)
		"moon_sip":
			_moon(ci, center, radius, alpha)
		"pause_fizz":
			_pause(ci, center, radius, alpha)
		"magnet_salt":
			_magnet(ci, center, radius, alpha)
		"lucky_clove":
			_clove(ci, center, radius, alpha)
		"thunder_fruit":
			_thunder(ci, center, radius, alpha)
		"boomerang_peel":
			_boomerang(ci, center, radius, alpha)
		"chili_oil":
			_oil(ci, center, radius, alpha)
		"vampire_berry":
			_vampire(ci, center, radius, alpha)
		"corkscrew":
			_corkscrew(ci, center, radius, alpha)
		"lemon_battery":
			_battery(ci, center, radius, alpha)
		"ghost_pepper":
			_chili(ci, center, radius, alpha, true)
		"kaleido_syrup":
			_kaleido(ci, center, radius, alpha)
		"rose_syrup":
			_rose(ci, center, radius, alpha)
		"iron_honey":
			_honeycomb(ci, center, radius, alpha)
		"cotton_candy":
			_cotton(ci, center, radius, alpha)
		"brand_ink":
			_inkwell(ci, center, radius, alpha)
		_:
			_fallback_wedge(ci, center, radius, Color(1.0, 0.55, 0.12, alpha))


static func _tint_color(col: Color) -> Color:
	if _tint == Color.WHITE:
		return col
	var lum := col.r * 0.299 + col.g * 0.587 + col.b * 0.114
	var rr := lerpf(lum, col.r, DIM_SATURATION) * _tint.r
	var gg := lerpf(lum, col.g, DIM_SATURATION) * _tint.g
	var bb := lerpf(lum, col.b, DIM_SATURATION) * _tint.b
	return Color(rr, gg, bb, col.a)


static func _c(col: Color, alpha: float) -> Color:
	var t := _tint_color(col)
	return Color(t.r, t.g, t.b, col.a * alpha)


static func _poly(ci: CanvasItem, pts: PackedVector2Array, fill: Color, alpha: float, width: float = 2.0) -> void:
	if pts.size() < 3:
		return
	if Geometry2D.triangulate_polygon(pts).is_empty():
		return
	ci.draw_colored_polygon(pts, _c(fill, alpha))
	var ink := _c(INK, alpha)
	for i in pts.size():
		ci.draw_line(pts[i], pts[(i + 1) % pts.size()], ink, width, true)


static func _ellipse(center: Vector2, rx: float, ry: float, rot: float = 0.0, n: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var p := Vector2(cos(a) * rx, sin(a) * ry).rotated(rot)
		pts.append(center + p)
	return pts


static func _circle(center: Vector2, r: float, n: int = 28) -> PackedVector2Array:
	return _ellipse(center, r, r, 0.0, n)


static func _bottle(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var body := Color("E7F2EA")
	var glass := Color("C5DDD2")
	var label := Color("E7C27A")
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.22, -r * 0.95),
		c + Vector2(r * 0.22, -r * 0.95),
		c + Vector2(r * 0.22, -r * 0.62),
		c + Vector2(r * 0.62, -r * 0.28),
		c + Vector2(r * 0.68, r * 0.55),
		c + Vector2(r * 0.48, r * 0.85),
		c + Vector2(-r * 0.48, r * 0.85),
		c + Vector2(-r * 0.68, r * 0.55),
		c + Vector2(-r * 0.62, -r * 0.28),
		c + Vector2(-r * 0.22, -r * 0.62),
	])
	_poly(ci, pts, body, alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.55, -r * 0.02), Vector2(r * 1.1, r * 0.42)), _c(label, alpha), true)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.55, -r * 0.02), Vector2(r * 1.1, r * 0.42)), _c(INK, alpha), false, 1.6)
	ci.draw_line(c + Vector2(-r * 0.38, r * 0.18), c + Vector2(r * 0.38, r * 0.18), _c(Color("8A6232"), alpha), 1.4, true)
	ci.draw_circle(c + Vector2(-r * 0.28, -r * 0.35), r * 0.08, _c(Color(1, 1, 1, 0.7), alpha))
	# cork
	ci.draw_rect(Rect2(c + Vector2(-r * 0.16, -r * 1.08), Vector2(r * 0.32, r * 0.16)), _c(Color("C4A574"), alpha), true)


static func _lemon(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := TAU * float(i) / 36.0
		var pinch := 1.0 + 0.22 * cos(a * 2.0)
		var p := Vector2(cos(a) * r * 0.95 * pinch, sin(a) * r * 0.62)
		pts.append(c + p)
	_poly(ci, pts, Color("F6D84A"), alpha)
	# end nubs
	ci.draw_circle(c + Vector2(-r * 1.05, 0), r * 0.12, _c(Color("E7C23A"), alpha))
	ci.draw_circle(c + Vector2(r * 1.05, 0), r * 0.12, _c(Color("E7C23A"), alpha))
	ci.draw_arc(c + Vector2(-r * 1.05, 0), r * 0.12, 0, TAU, 12, _c(INK, alpha), 1.4, true)
	ci.draw_arc(c + Vector2(r * 1.05, 0), r * 0.12, 0, TAU, 12, _c(INK, alpha), 1.4, true)


static func _blueberry(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c + Vector2(0, r * 0.12), r * 0.72), Color("4C3AA8"), alpha)
	var crown := c + Vector2(0, -r * 0.48)
	for i in 5:
		var a := -PI * 0.5 + TAU * float(i) / 5.0
		var tip := crown + Vector2(cos(a), sin(a)) * r * 0.28
		var left := crown + Vector2(cos(a - 0.35), sin(a - 0.35)) * r * 0.08
		var right := crown + Vector2(cos(a + 0.35), sin(a + 0.35)) * r * 0.08
		_poly(ci, PackedVector2Array([crown, left, tip, right]), Color("3E6B3A"), alpha, 1.3)
	ci.draw_circle(c + Vector2(-r * 0.22, -r * 0.05), r * 0.12, _c(Color(1, 1, 1, 0.35), alpha))


static func _watermelon(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var rind := PackedVector2Array()
	var flesh := PackedVector2Array()
	var a0 := PI * 0.15
	var a1 := PI * 0.85
	rind.append(c + Vector2(0, r * 0.15))
	for i in 16:
		var a := lerpf(a0, a1, float(i) / 15.0)
		rind.append(c + Vector2(cos(a), sin(a)) * r * 1.05 + Vector2(0, -r * 0.15))
	_poly(ci, rind, Color("2F8A3A"), alpha)
	flesh.append(c + Vector2(0, r * 0.05))
	for i in 16:
		var a := lerpf(a0 + 0.12, a1 - 0.12, float(i) / 15.0)
		flesh.append(c + Vector2(cos(a), sin(a)) * r * 0.78 + Vector2(0, -r * 0.15))
	ci.draw_colored_polygon(flesh, _c(Color("E23B4A"), alpha))
	for s in [Vector2(-0.28, 0.18), Vector2(0.05, 0.32), Vector2(0.32, 0.12), Vector2(-0.05, 0.02)]:
		ci.draw_circle(c + s * r, r * 0.07, _c(Color("2A1A12"), alpha))


static func _chili(ci: CanvasItem, c: Vector2, r: float, alpha: float, ghost: bool) -> void:
	var col := Color("E7D27A") if ghost else Color("D9322A")
	var spine: Array[Vector2] = []
	for i in 14:
		var t := float(i) / 13.0
		var bend := sin(t * PI) * r * 0.38
		spine.append(c + Vector2(bend - r * 0.12, lerpf(-r * 0.55, r * 0.78, t)))
	for i in range(spine.size() - 1, -1, -1):
		var t := float(i) / 13.0
		var w := lerpf(r * 0.34, r * 0.06, t)
		# placeholder kept for ordering; outline built below
		spine[i] = spine[i]
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in spine.size():
		var t := float(i) / float(spine.size() - 1)
		var w := lerpf(r * 0.36, r * 0.05, pow(t, 1.15))
		var tangent := Vector2.DOWN
		if i == 0:
			tangent = (spine[1] - spine[0]).normalized()
		elif i == spine.size() - 1:
			tangent = (spine[i] - spine[i - 1]).normalized()
		else:
			tangent = (spine[i + 1] - spine[i - 1]).normalized()
		var n := Vector2(-tangent.y, tangent.x)
		left.append(spine[i] + n * w)
		right.append(spine[i] - n * w)
	var pts := PackedVector2Array()
	for p in left:
		pts.append(p)
	for i in range(right.size() - 1, -1, -1):
		pts.append(right[i])
	_poly(ci, pts, col, alpha)
	var stem := PackedVector2Array([
		c + Vector2(-r * 0.22, -r * 0.52),
		c + Vector2(-r * 0.34, -r * 0.92),
		c + Vector2(-r * 0.02, -r * 0.78),
		c + Vector2(r * 0.02, -r * 0.5),
	])
	_poly(ci, stem, Color("3E8F3A"), alpha, 1.4)
	if ghost:
		for k in 3:
			var tt := 0.25 + 0.22 * float(k)
			var base := c + Vector2(sin(tt * PI) * r * 0.38 - r * 0.12, lerpf(-r * 0.55, r * 0.78, tt))
			ci.draw_line(base + Vector2(-r * 0.12, 0), base + Vector2(r * 0.16, r * 0.06), _c(Color("A8883A"), alpha), 1.6, true)


static func _ice(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.7, -r * 0.62),
		c + Vector2(r * 0.62, -r * 0.72),
		c + Vector2(r * 0.72, r * 0.62),
		c + Vector2(-r * 0.62, r * 0.7),
	])
	_poly(ci, pts, Color("BFE7FF"), alpha)
	var hi := PackedVector2Array([
		c + Vector2(-r * 0.45, -r * 0.4),
		c + Vector2(-r * 0.05, -r * 0.48),
		c + Vector2(-r * 0.18, -r * 0.05),
		c + Vector2(-r * 0.52, 0.0),
	])
	ci.draw_colored_polygon(hi, _c(Color(1, 1, 1, 0.75), alpha))


static func _soda(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.42, -r * 0.7),
		c + Vector2(r * 0.42, -r * 0.7),
		c + Vector2(r * 0.48, r * 0.75),
		c + Vector2(-r * 0.48, r * 0.75),
	])
	_poly(ci, pts, Color("D94A4A"), alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.36, -r * 0.15), Vector2(r * 0.72, r * 0.28)), _c(Color("F4F0E6"), alpha), true)
	# open tab
	ci.draw_arc(c + Vector2(r * 0.08, -r * 0.78), r * 0.16, PI, TAU, 10, _c(Color("C0C6CE"), alpha), 2.2, true)
	ci.draw_circle(c + Vector2(-r * 0.15, -r * 1.05), r * 0.08, _c(Color(1, 1, 1, 0.8), alpha))
	ci.draw_circle(c + Vector2(r * 0.12, -r * 1.15), r * 0.06, _c(Color(1, 1, 1, 0.7), alpha))
	ci.draw_circle(c + Vector2(r * 0.28, -r * 0.98), r * 0.05, _c(Color(1, 1, 1, 0.6), alpha))


static func _seeker(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		var ry := r * (0.85 if sin(a) > 0.0 else 0.7)
		pts.append(c + Vector2(cos(a) * r * 0.72, sin(a) * ry + r * 0.05))
	_poly(ci, pts, Color("7ED0C8"), alpha)
	ci.draw_circle(c + Vector2(0, r * 0.08), r * 0.28, _c(Color("F7FBFF"), alpha))
	ci.draw_circle(c + Vector2(r * 0.06, r * 0.1), r * 0.14, _c(Color("1C2A33"), alpha))
	ci.draw_circle(c + Vector2(r * 0.1, r * 0.05), r * 0.05, _c(Color.WHITE, alpha))


static func _honey(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	# dipper stick
	ci.draw_line(c + Vector2(0, -r * 0.95), c + Vector2(0, r * 0.15), _c(Color("C8964A"), alpha), r * 0.16, true)
	ci.draw_line(c + Vector2(0, -r * 0.95), c + Vector2(0, r * 0.15), _c(INK, alpha), 1.2, true)
	_poly(ci, _ellipse(c + Vector2(0, r * 0.15), r * 0.42, r * 0.28), Color("E0A52A"), alpha)
	# drip
	var drip := PackedVector2Array([
		c + Vector2(-r * 0.12, r * 0.32),
		c + Vector2(r * 0.16, r * 0.32),
		c + Vector2(r * 0.08, r * 0.85),
		c + Vector2(-r * 0.02, r * 0.95),
		c + Vector2(-r * 0.1, r * 0.7),
	])
	_poly(ci, drip, Color("F0C14A"), alpha, 1.4)


static func _mint(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	ci.draw_line(c + Vector2(0, r * 0.85), c + Vector2(0, -r * 0.7), _c(Color("2F7A45"), alpha), r * 0.08, true)
	_leaf(ci, c + Vector2(0, -r * 0.05), r * 0.85, -0.7, Color("3CB878"), alpha)
	_leaf(ci, c + Vector2(0, -r * 0.05), r * 0.85, 0.7 + PI, Color("49C887"), alpha)


static func _leaf(ci: CanvasItem, origin: Vector2, length: float, rot: float, col: Color, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var t := float(i) / 15.0
		var w := sin(t * PI) * length * 0.28
		pts.append(origin + Vector2(t * length, -w).rotated(rot))
	for i in 16:
		var t := 1.0 - float(i) / 15.0
		var w := sin(t * PI) * length * 0.28
		pts.append(origin + Vector2(t * length, w).rotated(rot))
	_poly(ci, pts, col, alpha, 1.5)


static func _stardust(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_star(ci, c + Vector2(-r * 0.15, r * 0.1), r * 0.42, Color("F0B43A"), alpha)
	_star(ci, c + Vector2(r * 0.38, -r * 0.15), r * 0.28, Color("F6D36A"), alpha)
	_star(ci, c + Vector2(r * 0.15, r * 0.42), r * 0.22, Color("E39A2A"), alpha)
	ci.draw_circle(c + Vector2(-r * 0.45, r * 0.4), r * 0.08, _c(Color("F6D36A"), alpha))
	ci.draw_circle(c + Vector2(r * 0.5, r * 0.25), r * 0.06, _c(Color("F0B43A"), alpha))


static func _star(ci: CanvasItem, c: Vector2, r: float, col: Color, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + TAU * float(i) / 10.0
		var rr := r if i % 2 == 0 else r * 0.42
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	_poly(ci, pts, col, alpha, 1.3)


static func _blacksugar(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.7, -r * 0.55),
		c + Vector2(r * 0.55, -r * 0.7),
		c + Vector2(r * 0.35, -r * 0.25),
		c + Vector2(r * 0.72, -r * 0.05),
		c + Vector2(r * 0.62, r * 0.65),
		c + Vector2(-r * 0.65, r * 0.7),
	])
	_poly(ci, pts, Color("4A2A22"), alpha)


static func _mist(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var col := Color(0.82, 0.86, 0.94, 0.85)
	ci.draw_circle(c + Vector2(-r * 0.25, r * 0.05), r * 0.48, _c(col, alpha))
	ci.draw_circle(c + Vector2(r * 0.28, -r * 0.05), r * 0.42, _c(col, alpha))
	ci.draw_circle(c + Vector2(0, -r * 0.28), r * 0.4, _c(Color(0.9, 0.93, 0.98, 0.8), alpha))
	ci.draw_circle(c + Vector2(r * 0.05, r * 0.28), r * 0.38, _c(Color(0.75, 0.8, 0.9, 0.55), alpha))


static func _rubber(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c, r * 0.78), Color("F0C85A"), alpha)
	ci.draw_arc(c, r * 0.48, -0.6, 2.2, 16, _c(Color("C8963A"), alpha), 2.4, true)
	ci.draw_circle(c + Vector2(-r * 0.25, -r * 0.28), r * 0.12, _c(Color(1, 1, 1, 0.45), alpha))


static func _nightshade(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	ci.draw_line(c + Vector2(0, -r * 0.8), c + Vector2(0, r * 0.2), _c(Color("3E6B32"), alpha), 2.0, true)
	for p in [Vector2(-0.28, -0.15), Vector2(0.22, -0.28), Vector2(-0.05, 0.15), Vector2(0.28, 0.12)]:
		_poly(ci, _circle(c + p * r, r * 0.26), Color("5E2A78"), alpha, 1.5)
	_leaf(ci, c + Vector2(-r * 0.05, -r * 0.35), r * 0.7, -2.4, Color("3F8A3A"), alpha)
	_leaf(ci, c + Vector2(r * 0.05, -r * 0.45), r * 0.65, -0.6, Color("4E9A44"), alpha)


static func _dry_ice(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.62, -r * 0.15),
		c + Vector2(r * 0.55, -r * 0.28),
		c + Vector2(r * 0.7, r * 0.45),
		c + Vector2(-r * 0.5, r * 0.62),
	])
	_poly(ci, pts, Color("D7F3FF"), alpha)
	var smoke := Color("D5E4EE")
	for p in [Vector2(-0.22, -0.55), Vector2(0.02, -0.82), Vector2(0.26, -0.48), Vector2(0.12, -0.62)]:
		ci.draw_circle(c + p * r, r * 0.18, _c(smoke, alpha))
		ci.draw_arc(c + p * r, r * 0.18, 0, TAU, 14, _c(Color("8AA4B5"), alpha), 1.4, true)


static func _peppercorn(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c, r * 0.72), Color("6B4A32"), alpha)
	for i in 7:
		var a := TAU * float(i) / 7.0
		var p := c + Vector2(cos(a), sin(a)) * r * 0.38
		ci.draw_arc(p, r * 0.16, a, a + 2.2, 8, _c(Color("3E291C"), alpha), 1.5, true)


static func _coal(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.7, -r * 0.2),
		c + Vector2(-r * 0.35, -r * 0.7),
		c + Vector2(r * 0.4, -r * 0.62),
		c + Vector2(r * 0.75, -r * 0.05),
		c + Vector2(r * 0.45, r * 0.65),
		c + Vector2(-r * 0.4, r * 0.7),
		c + Vector2(-r * 0.75, r * 0.2),
	])
	_poly(ci, pts, Color("2C2A2C"), alpha)
	ci.draw_line(c + Vector2(-r * 0.2, -r * 0.3), c + Vector2(r * 0.15, r * 0.25), _c(Color("6A6568"), alpha), 1.6, true)
	ci.draw_line(c + Vector2(r * 0.1, -r * 0.4), c + Vector2(r * 0.35, r * 0.05), _c(Color("6A6568"), alpha), 1.4, true)


static func _sherbet(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c + Vector2(0, -r * 0.25), r * 0.55), Color("F4B7C4"), alpha)
	var scoop := PackedVector2Array([
		c + Vector2(-r * 0.28, r * 0.05),
		c + Vector2(r * 0.28, r * 0.05),
		c + Vector2(r * 0.16, r * 0.9),
		c + Vector2(-r * 0.16, r * 0.9),
	])
	_poly(ci, scoop, Color("D9D3CC"), alpha, 1.5)
	ci.draw_arc(c + Vector2(0, r * 0.05), r * 0.28, PI, TAU, 12, _c(INK, alpha), 1.5, true)


static func _moon(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var outer := _circle(c + Vector2(-r * 0.08, 0), r * 0.85, 36)
	var inner := _circle(c + Vector2(r * 0.28, -r * 0.05), r * 0.68, 36)
	var pieces := Geometry2D.clip_polygons(outer, inner)
	for piece in pieces:
		_poly(ci, piece, Color("F3E2A0"), alpha)


static func _pause(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c, r * 0.78), Color("D5EEF8"), alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.28, -r * 0.32), Vector2(r * 0.16, r * 0.64)), _c(Color("3A4A62"), alpha), true)
	ci.draw_rect(Rect2(c + Vector2(r * 0.12, -r * 0.32), Vector2(r * 0.16, r * 0.64)), _c(Color("3A4A62"), alpha), true)


static func _magnet(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 18:
		var a := lerpf(PI, TAU, float(i) / 17.0)
		pts.append(c + Vector2(cos(a), sin(a)) * r * 0.85 + Vector2(0, r * 0.15))
	for i in 14:
		var a := lerpf(TAU, PI, float(i) / 13.0)
		pts.append(c + Vector2(cos(a), sin(a)) * r * 0.42 + Vector2(0, r * 0.15))
	_poly(ci, pts, Color("D64545"), alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.85, r * 0.05), Vector2(r * 0.42, r * 0.28)), _c(Color("D0D5DC"), alpha), true)
	ci.draw_rect(Rect2(c + Vector2(r * 0.43, r * 0.05), Vector2(r * 0.42, r * 0.28)), _c(Color("D0D5DC"), alpha), true)


static func _clove(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var stem := PackedVector2Array([
		c + Vector2(-r * 0.12, -r * 0.15),
		c + Vector2(r * 0.12, -r * 0.15),
		c + Vector2(r * 0.08, r * 0.75),
		c + Vector2(-r * 0.06, r * 0.9),
		c + Vector2(-r * 0.14, r * 0.7),
	])
	_poly(ci, stem, Color("8A5A32"), alpha, 1.5)
	_poly(ci, _ellipse(c + Vector2(0, -r * 0.35), r * 0.28, r * 0.34), Color("6E4528"), alpha)
	for i in 4:
		var a := -PI * 0.5 + TAU * float(i) / 4.0
		var p := c + Vector2(0, -r * 0.55) + Vector2(cos(a), sin(a)) * r * 0.22
		_poly(ci, _circle(p, r * 0.16), Color("C4A06A"), alpha, 1.2)


static func _thunder(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c, r * 0.75), Color("F0C43A"), alpha)
	var bolt := PackedVector2Array([
		c + Vector2(r * 0.08, -r * 0.55),
		c + Vector2(-r * 0.22, r * 0.02),
		c + Vector2(r * 0.02, r * 0.02),
		c + Vector2(-r * 0.12, r * 0.58),
		c + Vector2(r * 0.28, -r * 0.08),
		c + Vector2(r * 0.04, -r * 0.08),
	])
	ci.draw_colored_polygon(bolt, _c(Color("FFF4B0"), alpha))
	for i in bolt.size():
		ci.draw_line(bolt[i], bolt[(i + 1) % bolt.size()], _c(Color("3A2A10"), alpha), 1.4, true)


static func _boomerang(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.85, r * 0.15),
		c + Vector2(-r * 0.35, -r * 0.55),
		c + Vector2(0, -r * 0.15),
		c + Vector2(r * 0.45, -r * 0.7),
		c + Vector2(r * 0.85, -r * 0.25),
		c + Vector2(r * 0.15, r * 0.15),
		c + Vector2(-r * 0.15, r * 0.7),
	])
	_poly(ci, pts, Color("E39A4A"), alpha)


static func _oil(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		var stretch := 1.0 + 0.35 * maxf(0.0, sin(a))
		pts.append(c + Vector2(cos(a) * r * 0.55, sin(a) * r * 0.75 * stretch))
	_poly(ci, pts, Color("D6452A"), alpha)
	ci.draw_circle(c + Vector2(-r * 0.08, r * 0.05), r * 0.08, _c(Color("F2D27A"), alpha))
	ci.draw_circle(c + Vector2(r * 0.12, r * 0.22), r * 0.06, _c(Color("F2D27A"), alpha))


static func _vampire(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _circle(c + Vector2(0, -r * 0.08), r * 0.62), Color("C4244A"), alpha)
	var f1 := PackedVector2Array([
		c + Vector2(-r * 0.28, r * 0.35),
		c + Vector2(-r * 0.12, r * 0.35),
		c + Vector2(-r * 0.2, r * 0.78),
	])
	var f2 := PackedVector2Array([
		c + Vector2(r * 0.12, r * 0.35),
		c + Vector2(r * 0.28, r * 0.35),
		c + Vector2(r * 0.2, r * 0.78),
	])
	_poly(ci, f1, Color("F7F1E4"), alpha, 1.2)
	_poly(ci, f2, Color("F7F1E4"), alpha, 1.2)


static func _corkscrew(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	ci.draw_line(c + Vector2(-r * 0.7, -r * 0.7), c + Vector2(r * 0.7, -r * 0.7), _c(Color("8E99A4"), alpha), r * 0.16, true)
	ci.draw_line(c + Vector2(-r * 0.7, -r * 0.7), c + Vector2(r * 0.7, -r * 0.7), _c(INK, alpha), 1.3, true)
	var prev := c + Vector2(0, -r * 0.62)
	for i in 16:
		var t := float(i) / 15.0
		var p := c + Vector2(sin(t * TAU * 2.2) * r * 0.28, lerpf(-r * 0.55, r * 0.85, t))
		ci.draw_line(prev, p, _c(Color("3E4A55"), alpha), 4.2, true)
		prev = p


static func _battery(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_poly(ci, _ellipse(c, r * 0.85, r * 0.55), Color("F2D84A"), alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 1.05, -r * 0.12), Vector2(r * 0.28, r * 0.24)), _c(Color("B0B7C0"), alpha), true)
	ci.draw_rect(Rect2(c + Vector2(r * 0.78, -r * 0.12), Vector2(r * 0.28, r * 0.24)), _c(Color("D0D5DC"), alpha), true)
	ci.draw_rect(Rect2(c + Vector2(-r * 1.05, -r * 0.12), Vector2(r * 0.28, r * 0.24)), _c(INK, alpha), false, 1.3)
	ci.draw_rect(Rect2(c + Vector2(r * 0.78, -r * 0.12), Vector2(r * 0.28, r * 0.24)), _c(INK, alpha), false, 1.3)


static func _kaleido(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(-r * 0.7, -r * 0.28),
		c + Vector2(r * 0.55, -r * 0.42),
		c + Vector2(r * 0.7, r * 0.28),
		c + Vector2(-r * 0.55, r * 0.42),
	])
	_poly(ci, pts, Color("8E6BB0"), alpha)
	var mouth := c + Vector2(r * 0.62, -r * 0.05)
	var cols := [Color("F25C7A"), Color("F2D14A"), Color("4AC4C4"), Color("7AD46A")]
	for i in 4:
		var a0 := -0.9 + float(i) * 0.55
		var tri := PackedVector2Array([
			mouth,
			mouth + Vector2(cos(a0), sin(a0)) * r * 0.42,
			mouth + Vector2(cos(a0 + 0.5), sin(a0 + 0.5)) * r * 0.42,
		])
		ci.draw_colored_polygon(tri, _c(cols[i], alpha))


static func _rose(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	_leaf(ci, c + Vector2(-r * 0.05, r * 0.15), r * 0.7, 2.5, Color("3E8A45"), alpha)
	_leaf(ci, c + Vector2(r * 0.05, r * 0.2), r * 0.65, 0.5, Color("4C9A4E"), alpha)
	ci.draw_line(c + Vector2(0, r * 0.1), c + Vector2(0, r * 0.9), _c(Color("2F6B34"), alpha), 2.0, true)
	for i in 5:
		var a := TAU * float(i) / 5.0 - PI * 0.5
		var p := c + Vector2(0, -r * 0.2) + Vector2(cos(a), sin(a)) * r * 0.28
		_poly(ci, _ellipse(p, r * 0.32, r * 0.22, a), Color("E45A78"), alpha, 1.3)
	_poly(ci, _circle(c + Vector2(0, -r * 0.2), r * 0.2), Color("F28AA0"), alpha, 1.3)


static func _honeycomb(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var offsets := [Vector2(0, 0), Vector2(0.62, 0), Vector2(-0.62, 0), Vector2(0.31, 0.54), Vector2(-0.31, 0.54), Vector2(0.31, -0.54), Vector2(-0.31, -0.54)]
	for o in offsets:
		_hex(ci, c + o * r * 0.7, r * 0.34, Color("8E939C"), alpha)


static func _hex(ci: CanvasItem, c: Vector2, r: float, col: Color, alpha: float) -> void:
	var pts := PackedVector2Array()
	for i in 6:
		var a := PI / 6.0 + TAU * float(i) / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	_poly(ci, pts, col, alpha, 1.3)


static func _cotton(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	ci.draw_line(c + Vector2(0, r * 0.1), c + Vector2(r * 0.15, r * 0.95), _c(Color("C4A574"), alpha), r * 0.08, true)
	var col := Color("F7F4FB")
	for p in [Vector2(-0.28, -0.05), Vector2(0.25, -0.1), Vector2(0, -0.38), Vector2(-0.05, 0.15), Vector2(0.32, 0.18), Vector2(-0.32, 0.2)]:
		ci.draw_circle(c + p * r, r * 0.36, _c(col, alpha))
	for p in [Vector2(-0.28, -0.05), Vector2(0.25, -0.1), Vector2(0, -0.38), Vector2(0.32, 0.18)]:
		ci.draw_arc(c + p * r, r * 0.36, 0, TAU, 16, _c(Color(0.55, 0.5, 0.62, 0.8), alpha), 1.3, true)


static func _inkwell(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var bottle := PackedVector2Array([
		c + Vector2(-r * 0.28, -r * 0.15),
		c + Vector2(r * 0.28, -r * 0.15),
		c + Vector2(r * 0.5, r * 0.15),
		c + Vector2(r * 0.48, r * 0.7),
		c + Vector2(-r * 0.48, r * 0.7),
		c + Vector2(-r * 0.5, r * 0.15),
	])
	_poly(ci, bottle, Color("3A3348"), alpha)
	ci.draw_rect(Rect2(c + Vector2(-r * 0.22, -r * 0.32), Vector2(r * 0.44, r * 0.18)), _c(Color("5A4E68"), alpha), true)
	# pen
	ci.draw_line(c + Vector2(r * 0.05, -r * 0.25), c + Vector2(r * 0.35, -r * 0.95), _c(Color("E8D7B0"), alpha), 3.0, true)
	var nib := PackedVector2Array([
		c + Vector2(r * 0.28, -r * 0.82),
		c + Vector2(r * 0.48, -r * 1.05),
		c + Vector2(r * 0.42, -r * 0.72),
	])
	_poly(ci, nib, Color("C0C6CE"), alpha, 1.2)


static func _fallback_wedge(ci: CanvasItem, pos: Vector2, radius: float, col: Color) -> void:
	var pts := PackedVector2Array([pos])
	for i in 11:
		var a := lerpf(-PI * 0.55, PI * 0.55, float(i) / 10.0)
		pts.append(pos + Vector2(cos(a), sin(a)) * radius)
	ci.draw_colored_polygon(pts, _tint_color(col))
	for i in pts.size():
		ci.draw_line(pts[i], pts[(i + 1) % pts.size()], _tint_color(Color(0.08, 0.07, 0.06, col.a)), 2.2, true)
