extends RefCounted
## 无限火力 UI 共用样式与独立运行时的兜底芯片。
const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const CHIP_PATH := "res://scripts/ui/if_item_chip.gd"
const MOTION_PATH := "res://scripts/ui/if_hud_motion.gd"
const ItemChip = preload("res://scripts/ui/if_item_chip.gd")
const FILTERS := ["全部", "载体", "修饰", "钩子", "宿主", "爆发", "指针"]
const TYPE_ZH := {
	"carrier": "载体", "modifier": "修饰", "hook": "钩子",
	"host": "宿主", "burst": "爆发", "meta": "指针", "empty": "空",
}

static var _bold: FontVariation = null

# ---- v5 MISSION BOARD 色板 × Bayer 4×4 像素网点（HUD / 背包外层结构） ----
## 运行时从 ThemePalette 同步（保留原常量名，外部读取方无需改动）；默认值即 v5 默认色板。
static var PAPER := Color("#FFFFFF")
static var SURFACE := Color("#FCFFFF")
static var INK := Color("#000000")
static var INK_SMALL := Color("#000000")
static var OLIVE := Color("#888888")
static var CRIMSON := Color("#FF1A38")
static var GREEN := Color("#888888")
static var GOLD := Color("#FF1A38")
static var PALE_STAR := Color("#FFFFFF")
static var DASH := Color("#888888")
static var SHADOW := Color("#888888")
static var HOVER := Color("#FCFFFF").lerp(Color("#FFFFFF"), 0.6)
static var HOVER_INK := Color("#000000")
static var CRIMSON_PRESSED := Color("#FF1A38").darkened(0.15)
static var _palette_revision: int = -1


static func sync_palette() -> void:
	## 把 ThemePalette 当前值同步到上面的静态色；返回是否有变化。
	ThemePalette.ensure_loaded()
	var rev := ThemePalette.revision()
	if rev == _palette_revision:
		return
	_palette_revision = rev
	PAPER = ThemePalette.get_color("paper")
	SURFACE = ThemePalette.get_color("surface")
	INK = ThemePalette.get_color("ink")
	OLIVE = ThemePalette.get_color("muted")
	CRIMSON = ThemePalette.get_color("accent_primary")
	GREEN = ThemePalette.get_color("accent_secondary_1")
	GOLD = ThemePalette.get_color("accent_secondary_2")
	PALE_STAR = ThemePalette.get_color("accent_secondary_2_light")
	DASH = ThemePalette.get_color("empty_line")
	SHADOW = ThemePalette.get_color("shadow")
	var ink_is_default := INK.is_equal_approx(Color("#2E2E2E"))
	INK_SMALL = Color("#1E1E1E") if ink_is_default else INK
	HOVER_INK = Color("#1E1E1E") if ink_is_default else INK.lightened(0.12)
	HOVER = Color("#E6E2D6") if SURFACE.is_equal_approx(Color("#FCFFFF")) and PAPER.is_equal_approx(Color("#F2EFE6")) else SURFACE.lerp(PAPER, 0.6)
	CRIMSON_PRESSED = Color("#B82E31") if CRIMSON.is_equal_approx(Color("#D33A3D")) else CRIMSON.darkened(0.15)
const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]


static func ink_box(bg: Color, border: Color = INK, width: int = 2, pad: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	## 直角硬墨线边：无圆角、无柔和投影。
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(0)
	s.anti_aliasing = false
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s


static func draw_checker(ci: CanvasItem, r: Rect2, col: Color, cell: float = 3.0, origin: Vector2 = Vector2.ZERO) -> void:
	## 1-bit 方格网点：按全局像素格对齐，保证颗粒清楚。
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var x0 := int(floor((r.position.x - origin.x) / cell))
	var y0 := int(floor((r.position.y - origin.y) / cell))
	var x1 := int(ceil((r.end.x - origin.x) / cell))
	var y1 := int(ceil((r.end.y - origin.y) / cell))
	for iy in range(y0, y1):
		for ix in range(x0, x1):
			if (ix + iy) % 2 != 0:
				continue
			var p := origin + Vector2(ix * cell, iy * cell)
			var q := Rect2(p, Vector2(cell, cell)).intersection(r)
			if q.size.x > 0.0 and q.size.y > 0.0:
				ci.draw_rect(q, col)


static func draw_bayer(ci: CanvasItem, r: Rect2, col: Color, cell: float = 3.0, level: int = 8, origin: Vector2 = Vector2.ZERO) -> void:
	## Bayer 4×4 有序网点点阵，level/16 为覆盖率。
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var x0 := int(floor((r.position.x - origin.x) / cell))
	var y0 := int(floor((r.position.y - origin.y) / cell))
	var x1 := int(ceil((r.end.x - origin.x) / cell))
	var y1 := int(ceil((r.end.y - origin.y) / cell))
	for iy in range(y0, y1):
		for ix in range(x0, x1):
			var b: int = BAYER4[(iy % 4 + 4) % 4 * 4 + (ix % 4 + 4) % 4]
			if b >= level:
				continue
			var p := origin + Vector2(ix * cell, iy * cell)
			var q := Rect2(p, Vector2(cell, cell)).intersection(r)
			if q.size.x > 0.0 and q.size.y > 0.0:
				ci.draw_rect(q, col)


static func attach_dither_shadow(target: Control, col: Color = INK, offset: float = 6.0, cell: float = 3.0) -> Control:
	## 在面板 / 按钮背后挂 5–7px 硬偏移的 1-bit 方格网点投影。
	var sh := DitherShadow.new()
	sh.name = "DitherShadow"
	sh.shadow_color = col
	sh.offset_px = clampf(offset, 5.0, 7.0)
	sh.cell = cell
	sh.show_behind_parent = true
	sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	target.add_child(sh)
	target.move_child(sh, 0)
	return sh


static func set_shadow_color(target: Control, col: Color) -> void:
	if target == null:
		return
	var sh := target.get_node_or_null("DitherShadow")
	if sh != null:
		sh.set("shadow_color", col)
		sh.queue_redraw()


class DitherShadow extends Control:
	static var _checker_cache: Dictionary = {}

	var shadow_color: Color = Color("#888888"):
		set(v):
			shadow_color = v
			queue_redraw()
	var offset_px: float = 6.0
	var cell: float = 3.0

	static func _get_checker_tex(cell_px: int) -> ImageTexture:
		var c := clampi(cell_px, 1, 16)
		if _checker_cache.has(c):
			return _checker_cache[c] as ImageTexture
		var sz := c * 2
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var white := Color(1.0, 1.0, 1.0, 1.0)
		var clear := Color(0.0, 0.0, 0.0, 0.0)
		for py in range(sz):
			var iy := py / c
			for px in range(sz):
				var ix := px / c
				img.set_pixel(px, py, white if ((ix + iy) % 2 == 0) else clear)
		var tex := ImageTexture.create_from_image(img)
		_checker_cache[c] = tex
		return tex

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		show_behind_parent = true
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		resized.connect(queue_redraw)

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		var tex := _get_checker_tex(int(round(cell)))
		draw_texture_rect(tex, Rect2(Vector2(offset_px, offset_px), size), true, shadow_color)


static func c(hex: String) -> Color:
	return Color.html(hex)

static func bold_font() -> Font:
	if _bold == null:
		var f := UiFont.get_font()
		if f == null:
			return ThemeDB.fallback_font
		_bold = FontVariation.new()
		_bold.base_font = f
		_bold.variation_embolden = 0.65
	return _bold

static func box(bg: Color, border: Color = Color(0, 0, 0, 0), width: int = 0, radius: int = 12, pad: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s

static func label(text: String, size: int = 20, color: Color = Color.html("#000000"), bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiFont.apply_to_control(l, size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", bold_font())
	return l

static func fit_label(l: Label, width: float, max_size: int, min_size: int = 13) -> void:
	var f := l.get_theme_font("font")
	var fs := max_size
	while fs > min_size and f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		fs -= 1
	if l.get_theme_font_size("font_size") != fs:
		l.add_theme_font_size_override("font_size", fs)

static func button(text: String, size: int = 20, gold: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	UiFont.apply_to_control(b, size)
	style_button(b, gold)
	return b

static func style_button(b: Button, gold: bool) -> void:
	## v5：亮白内底 + 墨色硬墨线；gold=true 表示选中 / 主按钮态（墨色实心反白字）。
	var s := ink_box(ThemePalette.get_color("ink") if gold else ThemePalette.get_color("surface"), ThemePalette.get_color("ink"), 2, Vector2(10, 3))
	var h := ink_box(HOVER if not gold else HOVER_INK, ThemePalette.get_color("ink"), 2, Vector2(10, 3))
	b.add_theme_stylebox_override("normal", s)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("focus", s)
	var fg := ThemePalette.get_color("surface") if gold else ThemePalette.get_color("ink")
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, fg)


static func rarity(catalog: InfiniteFirepowerCatalog, rar: String) -> Color:
	# v5: rarity is shown with ink / gold diamond pips, never rainbow bars.
	match rar:
		"common": return ThemePalette.get_color("muted")
		"uncommon": return ThemePalette.get_color("ink")
		"rare": return GOLD
		"epic": return ThemePalette.get_color("accent_primary")
		"legendary": return ThemePalette.get_color("accent_primary")
	return catalog.rarity_color(rar) if catalog != null else Color.WHITE

static func item_data(catalog: InfiniteFirepowerCatalog, cid: String, extra: Dictionary = {}) -> Dictionary:
	if catalog == null or cid.is_empty() or not catalog.has_item(cid):
		return {}
	var d: Dictionary = catalog.get_item(cid).duplicate(true)
	var vt := Namer.visual_type(d)
	var sn := Namer.short_name(catalog, cid)
	d["id"] = cid
	d["card_id"] = cid
	d["item_id"] = cid
	d["short_name"] = sn
	d["short"] = sn
	d["label"] = sn
	d["text"] = sn
	d["visual_type"] = vt
	d["chip_type"] = vt
	d["type"] = vt
	d["kind"] = vt
	d["type_zh"] = TYPE_ZH.get(vt, "")
	d["rarity_color"] = rarity(catalog, str(d.get("rarity", "common")))
	var element := "kin"
	match cid:
		"elem_fire", "elem_oil", "elem_catalyze": element = "fire"
		"elem_ice": element = "ice"
		"elem_volt": element = "geo"
	if str(d.get("category", "")) == "geometry_expansion":
		element = "geo"
	var actual_element := ""
	match cid:
		"elem_fire", "elem_oil", "elem_catalyze": actual_element = "fire"
		"elem_ice": actual_element = "ice"
		"elem_volt": actual_element = "volt"
		"elem_poison", "elem_acid": actual_element = "poison"
		"elem_heavy", "elem_charm", "elem_fragile": actual_element = "kin"
	if str(d.get("category", "")) == "geometry_expansion":
		actual_element = "gold"
	d["element"] = actual_element
	d["element_style"] = element
	d["count"] = 1
	d["in_cup"] = false
	d["slot_index"] = -1
	d.merge(extra, true)
	return d

static func make_chip(data: Dictionary, mode: String) -> Control:
	var m := "empty" if data.is_empty() else mode
	var chip: Control = ItemChip.create(data, m)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_chip_meta(chip, data, m)
	return chip

static func _set_chip_meta(chip: Control, data: Dictionary, m: String) -> void:
	chip.set_meta("card_id", str(data.get("id", "")))
	chip.set_meta("visual_type", str(data.get("visual_type", "empty")))
	chip.set_meta("slot_index", int(data.get("slot_index", -1)))
	chip.set_meta("chip_mode", m)

static func bind_chip(chip: Control, data: Dictionary, mode: String) -> void:
	var m := "empty" if data.is_empty() else mode
	chip.set_meta("card_id", str(data.get("id", "")))
	chip.set_meta("visual_type", str(data.get("visual_type", "empty")))
	chip.set_meta("slot_index", int(data.get("slot_index", -1)))
	chip.set_meta("chip_mode", m)
	# Cylinder 的芯片在 setup 中会直接设置 size，先临时解除拉伸锚点。
	var anchors := Vector4(chip.anchor_left, chip.anchor_top, chip.anchor_right, chip.anchor_bottom)
	var offsets := Vector4(chip.offset_left, chip.offset_top, chip.offset_right, chip.offset_bottom)
	var old_size := chip.size
	var stretched := not (chip is FallbackChip)
	if stretched:
		chip.set_anchors_preset(Control.PRESET_TOP_LEFT)
	chip.call("setup", data, m)
	if stretched:
		chip.anchor_left = anchors.x
		chip.anchor_top = anchors.y
		chip.anchor_right = anchors.z
		chip.anchor_bottom = anchors.w
		chip.offset_left = offsets.x
		chip.offset_top = offsets.y
		chip.offset_right = offsets.z
		chip.offset_bottom = offsets.w
		if anchors.x == anchors.z and anchors.y == anchors.w:
			chip.size = old_size

static func animate(chip: Control, pop: bool = false) -> void:
	if chip == null or not is_instance_valid(chip):
		return
	var method := "play_pop_flash" if pop else "play_pulse"
	if chip.has_method(method):
		chip.call(method)

static func clear(node: Node) -> void:
	for ch in node.get_children():
		node.remove_child(ch)
		ch.queue_free()

static func ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		ignore_mouse(ch)

static func rounded_points(r: Rect2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rad := minf(radius, minf(r.size.x, r.size.y) * 0.5)
	var centers := [
		Vector2(r.end.x - rad, r.position.y + rad),
		Vector2(r.end.x - rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.position.y + rad),
	]
	for i in range(4):
		for j in range(5):
			var a := -PI * 0.5 + float(i) * PI * 0.5 + float(j) * PI / 8.0
			pts.append((centers[i] as Vector2) + Vector2(cos(a), sin(a)) * rad)
	return pts

static func gradient_poly(ci: CanvasItem, pts: PackedVector2Array, r: Rect2, top: Color, bottom: Color) -> void:
	if pts.size() < 3:
		return
	var cols := PackedColorArray()
	for p in pts:
		var t := clampf((p.y - r.position.y) / maxf(1.0, r.size.y), 0.0, 1.0)
		cols.append(top.lerp(bottom, t))
	ci.draw_polygon(pts, cols)

static func closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out

static func dashed(ci: CanvasItem, pts: PackedVector2Array, col: Color, width: float = 2.0) -> void:
	var p := closed(pts)
	for i in range(p.size() - 1):
		var a := p[i]
		var b := p[i + 1]
		var length := a.distance_to(b)
		if length < 0.1:
			continue
		var n := maxi(1, int(ceil(length / 11.0)))
		for j in range(n):
			var t0 := float(j) / float(n)
			var t1 := (float(j) + 0.58) / float(n)
			ci.draw_line(a.lerp(b, t0), a.lerp(b, t1), col, width, true)


class FallbackChip extends Control:
	var data: Dictionary = {}
	var mode: String = "empty"
	var kind: String = "empty"
	var _flash: float = 0.0
	var _bold_cache: FontVariation = null
	var _tween: Tween

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(func() -> void:
			pivot_offset = size * 0.5
			queue_redraw())

	func setup(item_dict: Dictionary, p_mode: String) -> void:
		data = item_dict
		mode = p_mode
		kind = "empty" if data.is_empty() or mode == "empty" else str(data.get("visual_type", "modifier"))
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_flash = 0.0
		scale = Vector2.ONE * _base_scale()
		queue_redraw()

	func _base_scale() -> float:
		if kind == "burst":
			return 1.07 if mode == "slot" else 1.03
		return 1.0

	func play_pop_flash() -> void:
		_play(true)

	func play_pulse() -> void:
		_play(false)

	func _play(pop: bool) -> void:
		if not is_inside_tree():
			return
		if _tween != null and _tween.is_valid():
			_tween.kill()
		pivot_offset = size * 0.5
		var b := _base_scale()
		scale = Vector2.ONE * b * (0.35 if pop else 1.0)
		_tween = create_tween()
		_tween.tween_method(_set_anim.bind(pop), 0.0, 1.0, 0.30 if pop else 0.28)

	func _set_anim(t: float, pop: bool) -> void:
		var b := _base_scale()
		var s := 1.0
		if pop:
			if t < 0.34:
				s = lerpf(0.35, 1.18, t / 0.34)
			elif t < 0.72:
				s = lerpf(1.18, 0.96, (t - 0.34) / 0.38)
			else:
				s = lerpf(0.96, 1.0, (t - 0.72) / 0.28)
		else:
			s = 1.0 + sin(t * PI) * 0.12
		scale = Vector2.ONE * b * s
		_flash = sin(t * PI) if not pop else sin(t * PI)
		if t >= 1.0:
			_flash = 0.0
			scale = Vector2.ONE * b
		queue_redraw()

	func _draw() -> void:
		if size.x <= 2.0 or size.y <= 2.0:
			return
		var r := Rect2(Vector2(2, 2), size - Vector2(4, 4))
		var w := r.size.x
		var h := r.size.y
		var o := r.position
		var pts := PackedVector2Array()
		var top := Color.WHITE
		var bottom := Color.WHITE
		var border := Color.TRANSPARENT
		var bw := 2.0
		var fg := Color.WHITE
		var glow := Color.TRANSPARENT
		match kind:
			"carrier":
				top = Color.html("#62cfff"); bottom = Color.html("#1562c4")
				border = Color.html("#ddf5ff"); bw = 2.5
				glow = Color(0.28, 0.75, 1.0, 0.28)
			"modifier":
				match str(data.get("element_style", "kin")):
					"fire":
						top = Color.html("#ff8f52"); bottom = Color.html("#a82812")
					"ice":
						top = Color.html("#74bfff"); bottom = Color.html("#204ea6")
					"geo":
						top = Color.html("#f5c342"); bottom = Color.html("#99580b")
					_:
						top = Color.html("#3ee09e"); bottom = Color.html("#0c6948")
			"burst":
				top = Color.html("#ff9b45"); bottom = Color.html("#9d0840")
				border = Color.html("#ffe799"); bw = 3.0
				glow = Color(1.0, 0.19, 0.42, 0.42)
			"hook":
				top = Color.html("#ffd76a"); bottom = Color.html("#f0a928")
				fg = Color.html("#2b1600")
				glow = Color(1.0, 0.77, 0.27, 0.22)
			"host":
				top = Color(0.73, 0.48, 1.0, 0.07); bottom = top
				border = Color(0.85, 0.64, 1.0, 0.92)
				fg = Color.html("#e8c8ff")
			"meta":
				top = Color(0.30, 0.91, 0.97, 0.05); bottom = top
				border = Color(0.40, 0.93, 1.0, 0.42); bw = 1.0
				fg = Color.html("#9bf7ff")
			_:
				top = Color(1, 1, 1, 0.02); bottom = top
				border = Color(1, 1, 1, 0.14); bw = 1.5
				fg = Color(1, 1, 1, 0.22)

		var cut := minf(9.0, h * 0.23)
		if kind == "modifier":
			pts = PackedVector2Array([
				o + Vector2(cut, 0), o + Vector2(w-cut, 0), o + Vector2(w, cut),
				o + Vector2(w, h-cut), o + Vector2(w-cut, h), o + Vector2(cut, h),
				o + Vector2(0, h-cut), o + Vector2(0, cut)])
		elif kind == "hook":
			var tip := minf(12.0, w * 0.18)
			var notch := minf(6.0, w * 0.09)
			pts = PackedVector2Array([
				o, o + Vector2(w-tip, 0), o + Vector2(w, h*0.5),
				o + Vector2(w-tip, h), o + Vector2(0, h), o + Vector2(notch, h*0.5)])
		else:
			pts = _round(r, 8.0)

		if glow.a > 0.0 or _flash > 0.0:
			var gc := glow
			if _flash > 0.0:
				gc = Color(1.0, 0.91, 0.60, 0.55 * _flash)
			draw_polyline(_close(pts), Color(gc.r, gc.g, gc.b, gc.a * 0.45), 10.0, true)
			draw_polyline(_close(pts), gc, 5.0, true)

		var cols := PackedColorArray()
		for p in pts:
			var t := clampf((p.y-o.y)/maxf(h,1.0), 0.0, 1.0)
			var col := top.lerp(bottom, t)
			if kind == "burst":
				var u := clampf((p.x-o.x)/maxf(w,1.0)*0.5 + t*0.5, 0.0, 1.0)
				col = Color.html("#ffbd4a").lerp(Color.html("#ff3366"), u*2.0) if u < 0.5 else Color.html("#ff3366").lerp(Color.html("#6d0430"), (u-0.5)*2.0)
			cols.append(col)
		draw_polygon(pts, cols)

		if kind == "modifier":
			var gh := h * 0.45
			var gloss := PackedVector2Array([
				o + Vector2(cut, 0), o + Vector2(w-cut, 0), o + Vector2(w, cut),
				o + Vector2(w, gh), o + Vector2(0, gh), o + Vector2(0, cut)])
			var gcols := PackedColorArray()
			for p in gloss:
				gcols.append(Color(1, 1, 1, lerpf(0.34, 0.05, clampf((p.y-o.y)/gh, 0.0, 1.0))))
			draw_polygon(gloss, gcols)
		elif kind == "burst":
			draw_circle(o + Vector2(w*0.24, h*0.28), minf(h*0.20, w*0.15), Color(1, 0.97, 0.73, 0.22))

		if kind in ["host", "empty"]:
			var p := _close(pts)
			for i in range(p.size()-1):
				var a := p[i]
				var b := p[i+1]
				var n := maxi(1, int(ceil(a.distance_to(b)/11.0)))
				for j in range(n):
					draw_line(a.lerp(b, float(j)/n), a.lerp(b, (float(j)+0.58)/n), border, bw, true)
		elif border.a > 0.0:
			draw_polyline(_close(pts), border, bw, true)

		if kind == "meta":
			var cc := Color.html("#74f6ff")
			var k := minf(10.0, h*0.28)
			for sx in [0, 1]:
				for sy in [0, 1]:
					var corner := o + Vector2(w*float(sx), h*float(sy))
					var dx := 1.0 if sx == 0 else -1.0
					var dy := 1.0 if sy == 0 else -1.0
					draw_polyline(PackedVector2Array([corner+Vector2(k*dx,0), corner, corner+Vector2(0,k*dy)]), cc, 3.0, true)

		if _flash > 0.0:
			var fc := PackedColorArray()
			for _p in pts:
				fc.append(Color(1, 1, 0.85, 0.30*_flash))
			draw_polygon(pts, fc)

		var txt := str(data.get("display_text", data.get("short_name", "")))
		if kind == "empty":
			txt = "空"
		if txt.is_empty():
			return
		var f: Font = _font()
		var fs := 21 if mode != "backpack" else 23
		var avail := w - (20.0 if kind == "hook" else 8.0)
		while fs > 11 and f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail:
			fs -= 1
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var baseline := (size.y - (f.get_ascent(fs)+f.get_descent(fs))) * 0.5 + f.get_ascent(fs)
		var pos := Vector2((size.x-tw)*0.5 - (2.0 if kind == "hook" else 0.0), baseline)
		if kind in ["carrier", "modifier", "burst"]:
			draw_string_outline(f, pos+Vector2(0,1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.03, 0.05, 0.12, 0.65))
		draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)

	func _font() -> Font:
		var f := UiFont.get_font()
		if f == null:
			return ThemeDB.fallback_font
		if _bold_cache == null:
			_bold_cache = FontVariation.new()
			_bold_cache.base_font = f
			_bold_cache.variation_embolden = 0.65
		return _bold_cache

	func _round(r: Rect2, radius: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var rad := minf(radius, minf(r.size.x, r.size.y)*0.5)
		var centers := [Vector2(r.end.x-rad,r.position.y+rad), Vector2(r.end.x-rad,r.end.y-rad), Vector2(r.position.x+rad,r.end.y-rad), Vector2(r.position.x+rad,r.position.y+rad)]
		for i in range(4):
			for j in range(4):
				var a := -PI*0.5 + float(i)*PI*0.5 + float(j)*PI/6.0
				pts.append((centers[i] as Vector2)+Vector2(cos(a),sin(a))*rad)
		return pts

	func _close(pts: PackedVector2Array) -> PackedVector2Array:
		var p := pts.duplicate()
		p.append(pts[0])
		return p


class Icon extends Control:
	var icon: String = "cocktail"
	func _init(p_icon: String = "cocktail") -> void:
		icon = p_icon
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(func() -> void:
			pivot_offset = size*0.5
			queue_redraw())

	func _draw() -> void:
		var s := minf(size.x, size.y)
		var center := size*0.5
		if icon == "cocktail" or icon == "bag":
			var r := Rect2(center-Vector2(s,s)*0.5, Vector2(s,s))
			var sb := StyleBoxFlat.new()
			sb.bg_color = ThemePalette.get_color("surface")
			sb.border_color = ThemePalette.get_color("ink")
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(0)
			draw_style_box(sb,r)
		draw_set_transform(center, 0.0, Vector2(s,s)/32.0)
		match icon:
			"cocktail":
				var glass := PackedVector2Array([Vector2(-10,-8),Vector2(10,-8),Vector2(0,3)])
				draw_colored_polygon(PackedVector2Array([Vector2(-6,-4),Vector2(6,-4),Vector2(0,2)]), ThemePalette.get_color("accent_primary"))
				draw_polyline(PackedVector2Array([Vector2(-10,-8),Vector2(10,-8),Vector2(0,3),Vector2(-10,-8)]), ThemePalette.get_color("ink"), 2.0, true)
				draw_line(Vector2(0,3),Vector2(0,10),ThemePalette.get_color("ink"),2.0,true)
				draw_line(Vector2(-6,10),Vector2(6,10),ThemePalette.get_color("ink"),2.0,true)
			"bag":
				draw_arc(Vector2(0,-7),5,PI,TAU,12,ThemePalette.get_color("ink"),2.2,true)
				var body := StyleBoxFlat.new()
				body.bg_color = Color.html("#fff4d6")
				body.set_corner_radius_all(1)
				draw_rect(Rect2(-8,-7,16,17),ThemePalette.get_color("surface"))
				draw_rect(Rect2(-8,-7,16,17),ThemePalette.get_color("ink"),false,1.6)
				draw_line(Vector2(-8,-2),Vector2(8,-2),ThemePalette.get_color("ink"),1.5,true)
			"heart":
				var hp := PackedVector2Array()
				for i in range(32):
					var a := TAU*float(i)/32.0
					var x := 16.0*pow(sin(a),3)
					var y := -(13.0*cos(a)-5.0*cos(2*a)-2.0*cos(3*a)-cos(4*a))
					hp.append(Vector2(x,y)*0.85)
				draw_colored_polygon(hp,ThemePalette.get_color("accent_primary"))
			"branch":
				draw_polyline(PackedVector2Array([Vector2(-8,-13),Vector2(-8,3),Vector2(11,3)]),ThemePalette.get_color("ink"),3.0,true)
				draw_polyline(PackedVector2Array([Vector2(4,-4),Vector2(11,3),Vector2(4,10)]),ThemePalette.get_color("ink"),3.0,true)
		draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)

	func rounded(r: Rect2, radius: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var centers := [Vector2(r.end.x-radius,r.position.y+radius),Vector2(r.end.x-radius,r.end.y-radius),Vector2(r.position.x+radius,r.end.y-radius),Vector2(r.position.x+radius,r.position.y+radius)]
		for i in range(4):
			for j in range(5):
				var a := -PI*0.5+float(i)*PI*0.5+float(j)*PI/8.0
				pts.append((centers[i] as Vector2)+Vector2(cos(a),sin(a))*radius)
		return pts


class Bar extends Control:
	## v5 分段像素条：filled 为实心色块，其余格为灰绿 Bayer 4×4 点阵，外边硬墨线。
	var value: float = 1.0:
		set(v):
			value = clampf(v,0.0,1.0)
			queue_redraw()
	var left_color := Color("#FF1A38")
	var right_color := Color("#FF1A38")
	var segments: int = 10
	var gap: float = 2.0
	var framed: bool = true
	func _init(a: String = "#FF1A38", b: String = "#FF1A38") -> void:
		left_color = Color.html(a)
		right_color = Color.html(b)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		resized.connect(queue_redraw)
	func _draw() -> void:
		if size.x <= 0 or size.y <= 0:
			return
		var ink := ThemePalette.get_color("ink")
		var inner := Rect2(Vector2.ZERO, size)
		if framed:
			draw_rect(inner, ThemePalette.get_color("surface"))
			draw_rect(inner, ink, false, 1.5)
			inner = inner.grow(-2.5)
		var n := maxi(1, segments)
		var filled := int(round(value * float(n)))
		if value > 0.0:
			filled = maxi(1, filled)
		var seg_w := (inner.size.x - gap * float(n - 1)) / float(n)
		if seg_w <= 0.0:
			return
		for i in range(n):
			var x := inner.position.x + float(i) * (seg_w + gap)
			var r := Rect2(Vector2(x, inner.position.y), Vector2(seg_w, inner.size.y))
			if i < filled:
				draw_rect(r, left_color)
			else:
				var dot := 2.0 if size.y < 16.0 else 3.0
				_bayer(r, ThemePalette.get_color("muted"), dot)

	func _bayer(r: Rect2, col: Color, cell: float) -> void:
		const B := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
		var y := r.position.y
		var iy := 0
		while y < r.end.y - 0.01:
			var x := r.position.x
			var ix := 0
			while x < r.end.x - 0.01:
				if int(B[(iy % 4) * 4 + (ix % 4)]) < 8:
					draw_rect(Rect2(x, y, minf(cell, r.end.x - x), minf(cell, r.end.y - y)), col)
				x += cell
				ix += 1
			y += cell
			iy += 1



# ---------------------------------------------------------------- 运行时色板实时刷新
## 记录「上一次应用到界面上的色板」，刷新时把仍等于旧色的属性换成新色，并记住它对应的色槽。
const _ROLE_PRIORITY := ["ink", "shadow", "accent_primary", "surface", "paper", "muted", "accent_secondary_1",
	"accent_secondary_2", "accent_secondary_2_light", "empty_line", "joystick_knob", "ground_cross",
	"bullet_primary", "hit_ring", "enemy_tint", "xp_gem"]
const _FONT_KEYS := ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
	"font_disabled_color", "font_outline_color", "font_shadow_color", "default_color", "caret_color"]
const _STYLE_NAMES := ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed", "panel",
	"read_only", "slider", "grabber_area", "grabber_area_highlight"]


static func _current_snapshot() -> Dictionary:
	sync_palette()
	var snap: Dictionary = {}
	for key in ThemePalette.COLOR_KEYS:
		snap[key] = ThemePalette.get_color(key)
	snap["__ink_small"] = INK_SMALL
	snap["__hover"] = HOVER
	snap["__hover_ink"] = HOVER_INK
	snap["__crimson_pressed"] = CRIMSON_PRESSED
	return snap


static func _same_rgb(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.004 and absf(a.g - b.g) < 0.004 and absf(a.b - b.b) < 0.004


static func _derived_target(slot: String) -> Color:
	match slot:
		"__ink_small": return INK_SMALL
		"__hover": return HOVER
		"__hover_ink": return HOVER_INK
		"__crimson_pressed": return CRIMSON_PRESSED
	return ThemePalette.get_color(slot)


static func _derived_default(slot: String) -> Color:
	match slot:
		"__hover": return Color("#E6E2D6")
		"__crimson_pressed": return Color("#B82E31")
	return Color("#1E1E1E")


static func _match_slot(col: Color, shadow_role: bool) -> String:
	var order: Array = _ROLE_PRIORITY.duplicate()
	if shadow_role:
		order.erase("shadow")
		order.push_front("shadow")
	for key in order:
		if _same_rgb(col, ThemePalette.get_previous_color(str(key))):
			return str(key)
	for key in ["__ink_small", "__hover", "__hover_ink", "__crimson_pressed"]:
		if _same_rgb(col, ThemePalette.get_previous_derived(key, _derived_default(key))):
			return key
	return ""


static func _remap(owner: Object, prop: String, col: Color, shadow_role: bool = false) -> Color:
	## owner 上按属性名记住色槽；未记录时用旧色板反查。
	var slots: Dictionary = owner.get_meta("_palette_slots", {})
	var slot := str(slots.get(prop, ""))
	if slot != "":
		# 代码后来可能改写了这个属性（如选中态换色）：若既不是旧色也不是新色，重新识别。
		var prev := ThemePalette.get_previous_derived(slot, _derived_default(slot)) if slot.begins_with("__") else ThemePalette.get_previous_color(slot)
		if not _same_rgb(col, prev) and not _same_rgb(col, _derived_target(slot)):
			slot = ""
	if slot == "":
		slot = _match_slot(col, shadow_role)
		if slot == "":
			if slots.has(prop):
				slots.erase(prop)
				owner.set_meta("_palette_slots", slots)
			return col
		slots[prop] = slot
		owner.set_meta("_palette_slots", slots)
	var target := _derived_target(slot)
	return Color(target.r, target.g, target.b, col.a)


static func _refresh_stylebox(sb: StyleBox) -> void:
	if sb is StyleBoxFlat:
		var f := sb as StyleBoxFlat
		f.bg_color = _remap(f, "bg_color", f.bg_color)
		f.border_color = _remap(f, "border_color", f.border_color)
		f.shadow_color = _remap(f, "shadow_color", f.shadow_color, true)


static func note_palette_applied() -> void:
	## 界面刚按当前色板生成后调用，记录派生色基准。
	sync_palette()
	ThemePalette.remember_derived({
		"__ink_small": INK_SMALL, "__hover": HOVER,
		"__hover_ink": HOVER_INK, "__crimson_pressed": CRIMSON_PRESSED,
	})


static func refresh_palette_tree(root: Node) -> void:
	## 色板变更后调用：同步静态色并递归刷新 root 子树里已生成的样式 / 文字 / 投影颜色。
	## 同一轮色板变更里可以连续刷新多棵子树；基准色板只在色板版本变化时推进。
	if root == null:
		return
	sync_palette()
	_refresh_node(root)
	# 记住本次派生色，作为下一轮变更的「旧色」。
	ThemePalette.remember_derived({
		"__ink_small": INK_SMALL, "__hover": HOVER,
		"__hover_ink": HOVER_INK, "__crimson_pressed": CRIMSON_PRESSED,
	})



static func _refresh_node(n: Node) -> void:
	if n is DitherShadow:
		var ds := n as DitherShadow
		ds.shadow_color = _remap(ds, "shadow_color", ds.shadow_color, true)
	elif n is Bar:
		var bar := n as Bar
		bar.left_color = _remap(bar, "left_color", bar.left_color)
		bar.right_color = _remap(bar, "right_color", bar.right_color)
	if n is ColorRect:
		var cr := n as ColorRect
		cr.color = _remap(cr, "color", cr.color)
	if n is CanvasItem:
		var ci := n as CanvasItem
		var m := ci.modulate
		if not _same_rgb(m, Color.WHITE):
			ci.modulate = _remap(ci, "modulate", m)
		ci.queue_redraw()
	if n is Control:
		var c := n as Control
		for k in _FONT_KEYS:
			if c.has_theme_color_override(k):
				c.add_theme_color_override(k, _remap(c, "font:" + k, c.get_theme_color(k)))
		for s in _STYLE_NAMES:
			if c.has_theme_stylebox_override(s):
				_refresh_stylebox(c.get_theme_stylebox(s))
	for child in n.get_children():
		_refresh_node(child)
