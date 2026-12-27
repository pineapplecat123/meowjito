extends RefCounted
## 无限火力 UI 共用样式与独立运行时的兜底芯片。
const Namer = preload("res://scripts/infinite_firepower/if_cocktail_namer.gd")
const CHIP_PATH := "res://scripts/infinite_firepower/if_card_chip.gd"
const MOTION_PATH := "res://scripts/infinite_firepower/if_hud_motion.gd"
const FILTERS := ["全部", "载体", "修饰", "钩子", "宿主", "爆发", "指针"]
const TYPE_ZH := {
	"carrier": "载体", "modifier": "修饰", "hook": "钩子",
	"host": "宿主", "burst": "爆发", "meta": "指针", "empty": "空",
}

static var _bold: FontVariation = null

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

static func label(text: String, size: int = 20, color: Color = Color.html("#f6f2ea"), bold: bool = false) -> Label:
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
	var bg := Color(1.0, 0.81, 0.42, 0.18) if gold else Color(1, 1, 1, 0.08)
	var bd := Color(1.0, 0.81, 0.42, 0.50) if gold else Color(1, 1, 1, 0.18)
	var s := box(bg, bd, 1, 13, Vector2(10, 3))
	var h := box(bg.lightened(0.12), bd.lightened(0.15), 1, 13, Vector2(10, 3))
	h.bg_color.a = minf(1.0, bg.a + 0.10)
	b.add_theme_stylebox_override("normal", s)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	var fg := Color.html("#ffe5a6") if gold else Color.html("#f5f2eb")
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, fg)

static func rarity(catalog: InfiniteFirepowerCatalog, rar: String) -> Color:
	match rar:
		"common": return Color(0.68, 0.74, 0.83, 0.55)
		"uncommon": return Color.html("#4cc46a")
		"rare": return Color.html("#52b8ff")
		"epic": return Color.html("#c578ff")
		"legendary": return Color.html("#ffd152")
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
	var chip: Control = null
	if ResourceLoader.exists(CHIP_PATH):
		var scr: Variant = load(CHIP_PATH)
		if scr is Script and (scr as Script).can_instantiate():
			var obj: Variant = (scr as Script).new()
			if obj is Control and (obj as Control).has_method("setup"):
				chip = obj
			elif obj is Node:
				(obj as Node).free()
			elif obj != null and not (obj is RefCounted) and obj is Object:
				(obj as Object).free()
	if chip == null:
		chip = FallbackChip.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bind_chip(chip, data, mode)
	return chip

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
			sb.bg_color = Color.html("#f76d60") if icon == "cocktail" else Color.html("#f5ad40")
			sb.border_color = Color(1,0.91,0.73,0.8)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(int(s*0.28))
			sb.shadow_color = Color(1,0.46,0.34,0.30) if icon == "cocktail" else Color(1,0.74,0.28,0.25)
			sb.shadow_size = 6
			draw_style_box(sb,r)
			var pts := rounded(r, s*0.28)
			var cols := PackedColorArray()
			for p in pts:
				var t := clampf(((p.x-r.position.x)+(p.y-r.position.y))/(2.0*s),0.0,1.0)
				cols.append(Color.html("#ff9966").lerp(Color.html("#b83478"),t) if icon == "cocktail" else Color.html("#ffd166").lerp(Color.html("#d98520"),t))
			draw_polygon(pts, cols)
			draw_polyline(pts + PackedVector2Array([pts[0]]), sb.border_color, 2.0, true)

		draw_set_transform(center, 0.0, Vector2(s,s)/32.0)
		match icon:
			"cocktail":
				var glass := PackedVector2Array([Vector2(-10,-8),Vector2(10,-8),Vector2(0,3)])
				draw_colored_polygon(PackedVector2Array([Vector2(-6,-4),Vector2(6,-4),Vector2(0,2)]), Color.html("#fff0b8"))
				draw_polyline(PackedVector2Array([Vector2(-10,-8),Vector2(10,-8),Vector2(0,3),Vector2(-10,-8)]), Color.WHITE, 2.0, true)
				draw_line(Vector2(0,3),Vector2(0,10),Color.WHITE,2.0,true)
				draw_line(Vector2(-6,10),Vector2(6,10),Color.WHITE,2.0,true)
			"bag":
				draw_arc(Vector2(0,-7),5,PI,TAU,12,Color.html("#3b2108"),2.2,true)
				var body := StyleBoxFlat.new()
				body.bg_color = Color.html("#fff4d6")
				body.set_corner_radius_all(1)
				draw_rect(Rect2(-8,-7,16,17),Color.html("#fff4d6"))
				draw_rect(Rect2(-5,2,10,6),Color.html("#e99b32"))
				draw_line(Vector2(-8,-2),Vector2(8,-2),Color.html("#e99b32"),1.5,true)
			"heart":
				var hp := PackedVector2Array()
				for i in range(32):
					var a := TAU*float(i)/32.0
					var x := 16.0*pow(sin(a),3)
					var y := -(13.0*cos(a)-5.0*cos(2*a)-2.0*cos(3*a)-cos(4*a))
					hp.append(Vector2(x,y)*0.85)
				draw_colored_polygon(hp,Color.html("#ff5d73"))
			"branch":
				draw_polyline(PackedVector2Array([Vector2(-8,-13),Vector2(-8,3),Vector2(11,3)]),Color.html("#ffcb6b"),3.0,true)
				draw_polyline(PackedVector2Array([Vector2(4,-4),Vector2(11,3),Vector2(4,10)]),Color.html("#ffcb6b"),3.0,true)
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
	var value: float = 1.0:
		set(v):
			value = clampf(v,0.0,1.0)
			queue_redraw()
	var left_color := Color.html("#ff8f5c")
	var right_color := Color.html("#ffd166")
	func _init(a: String = "#ff8f5c", b: String = "#ffd166") -> void:
		left_color = Color.html(a)
		right_color = Color.html(b)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
	func _draw() -> void:
		if size.x <= 0 or size.y <= 0:
			return
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1,1,1,0.13)
		bg.set_corner_radius_all(int(size.y*0.5))
		draw_style_box(bg,Rect2(Vector2.ZERO,size))
		if value <= 0.0:
			return
		var w := size.x*value
		var segments := 12
		for i in range(segments):
			var x0 := w*float(i)/segments
			var x1 := w*float(i+1)/segments
			var c0 := left_color.lerp(right_color,float(i)/segments)
			var c1 := left_color.lerp(right_color,float(i+1)/segments)
			draw_polygon(PackedVector2Array([Vector2(x0,0),Vector2(x1,0),Vector2(x1,size.y),Vector2(x0,size.y)]),PackedColorArray([c0,c1,c1,c0]))
