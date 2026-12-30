extends Control
class_name IFLevelUpTicketCard

## Approved 5-rarity single-base-color blueprint ticket card for Infinite Firepower 3-pick-1.
## Exact reference: /workspace/art_direction_ref/three_pick_ui_v4_5rarity/render.py

signal card_pressed(cid: String)
signal card_inspected(cid: String)

const WHITE := Color("#FFFFFF")
const INK := Color("#000000")
const MUTED := Color("#888888")
const MINT := Color("#90F9E4")
const RED := Color("#FF1A38")

const RARITY_LEVEL := {
	"common": 1,
	"uncommon": 2,
	"rare": 3,
	"epic": 4,
	"legendary": 5,
}

const RARITY_LABEL := {
	"common": "普通",
	"uncommon": "优秀",
	"rare": "稀有",
	"epic": "史诗",
	"legendary": "传说",
}

const STYLE := {
	"common": {
		"base": WHITE, "fg": INK, "tab": WHITE, "tabfg": INK, "border": MUTED,
		"btn": WHITE, "btnfg": INK, "inverted": false, "shadow": INK, "bw": 2.0, "off": 4.0,
	},
	"uncommon": {
		"base": WHITE, "fg": INK, "tab": INK, "tabfg": WHITE, "border": INK,
		"btn": INK, "btnfg": WHITE, "inverted": false, "shadow": INK, "bw": 2.0, "off": 4.0,
	},
	"rare": {
		"base": MINT, "fg": INK, "tab": MINT, "tabfg": INK, "border": INK,
		"btn": INK, "btnfg": WHITE, "inverted": false, "shadow": INK, "bw": 2.0, "off": 4.0,
	},
	"epic": {
		"base": INK, "fg": WHITE, "tab": INK, "tabfg": WHITE, "border": INK,
		"btn": WHITE, "btnfg": INK, "inverted": true, "shadow": INK, "bw": 2.0, "off": 5.0,
	},
	"legendary": {
		"base": RED, "fg": WHITE, "tab": RED, "tabfg": WHITE, "border": WHITE,
		"btn": WHITE, "btnfg": RED, "inverted": true, "shadow": INK, "bw": 3.0, "off": 5.0,
	},
}

const BAR_PATTERN := [2, 2, 4, 2, 1, 3, 2, 1, 4, 2, 1, 2, 3, 1, 2, 4, 1, 2, 2, 3]

var card_id: String = ""
var rarity: String = "common"
var category_tag: String = ""
var item_name: String = ""
var short_desc: String = ""
var meta_entries: Array = [] ## Array of [key_str, val_str_or_empty]
var card_index: int = 0
var card_total: int = 3
var icon_texture: Texture2D = null

var _hovered: bool = false
var _pressed: bool = false
var _icon_rect: TextureRect = null
var _hit_btn: Button = null


func _init() -> void:
	custom_minimum_size = Vector2(214, 608)
	size = Vector2(214, 608)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ready() -> void:
	_ensure_children()
	_sync_icon_node()


func _ensure_children() -> void:
	if _icon_rect == null:
		_icon_rect = TextureRect.new()
		_icon_rect.name = "IconRect"
		_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon_rect)
	if _hit_btn == null:
		_hit_btn = Button.new()
		_hit_btn.name = "TicketHitButton"
		_hit_btn.flat = true
		_hit_btn.focus_mode = Control.FOCUS_NONE
		_hit_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
		var empty_sb := StyleBoxEmpty.new()
		_hit_btn.add_theme_stylebox_override("normal", empty_sb)
		_hit_btn.add_theme_stylebox_override("hover", empty_sb)
		_hit_btn.add_theme_stylebox_override("pressed", empty_sb)
		_hit_btn.add_theme_stylebox_override("focus", empty_sb)
		_hit_btn.mouse_entered.connect(func() -> void:
			_hovered = true
			queue_redraw()
			if not card_id.is_empty():
				card_inspected.emit(card_id)
		)
		_hit_btn.mouse_exited.connect(func() -> void:
			_hovered = false
			_pressed = false
			queue_redraw()
		)
		_hit_btn.button_down.connect(func() -> void:
			_pressed = true
			queue_redraw()
			if not card_id.is_empty():
				card_inspected.emit(card_id)
		)
		_hit_btn.button_up.connect(func() -> void:
			_pressed = false
			queue_redraw()
		)
		_hit_btn.pressed.connect(func() -> void:
			if not card_id.is_empty():
				card_pressed.emit(card_id)
		)
		add_child(_hit_btn)


func get_hit_button() -> Button:
	_ensure_children()
	return _hit_btn


func get_icon_rect() -> TextureRect:
	_ensure_children()
	return _icon_rect


func bind_item(
	p_cid: String,
	p_rarity: String,
	p_cat_tag: String,
	p_name: String,
	p_short_desc: String,
	p_meta_entries: Array,
	p_index: int,
	p_total: int
) -> void:
	_ensure_children()
	card_id = p_cid
	rarity = p_rarity if STYLE.has(p_rarity) else "common"
	category_tag = p_cat_tag
	item_name = p_name
	short_desc = p_short_desc
	meta_entries = p_meta_entries.duplicate(true)
	card_index = p_index
	card_total = maxi(1, p_total)
	var st: Dictionary = STYLE[rarity]
	icon_texture = ItemIconLibrary.get_icon(card_id, bool(st["inverted"]))
	_hit_btn.name = "PickCard_%s" % card_id
	_sync_icon_node()
	queue_redraw()


func _sync_icon_node() -> void:
	if _icon_rect == null:
		return
	var cw := size.x if size.x > 10.0 else 214.0
	var h := size.y if size.y > 10.0 else 608.0
	var sx := cw / 214.0
	var sy := h / 608.0
	var top := 84.0 * sy
	var split := 310.0 * sy
	var sh := split - 22.0 * sy - top
	var icon_sz := 142.0 * minf(sx, sy)
	var cx := cw * 0.5
	var icy := top + sh * 0.5
	_icon_rect.position = Vector2(cx - icon_sz * 0.5, icy - icon_sz * 0.5)
	_icon_rect.size = Vector2(icon_sz, icon_sz)
	_icon_rect.texture = icon_texture
	_icon_rect.visible = icon_texture != null


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_sync_icon_node()
		queue_redraw()


func _build_ticket_polygon(cw: float, h: float, tab: float, tabw: float, c: float, chamfer: float, split: float, notch: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	# Top protruding tab (clockwise from top-left chamfer)
	pts.append(Vector2(0.0, c))
	pts.append(Vector2(c, 0.0))
	pts.append(Vector2(tabw - c, 0.0))
	pts.append(Vector2(tabw, c))
	pts.append(Vector2(tabw, tab))
	pts.append(Vector2(cw, tab))
	# Right edge down to punch notch
	pts.append(Vector2(cw, split - notch))
	for i in range(1, 8):
		var a := -PI * 0.5 - PI * (float(i) / 8.0)
		pts.append(Vector2(cw + cos(a) * notch, split + sin(a) * notch))
	pts.append(Vector2(cw, split + notch))
	# Right edge down to bottom-right chamfer
	pts.append(Vector2(cw, h - chamfer))
	pts.append(Vector2(cw - chamfer, h))
	pts.append(Vector2(chamfer, h))
	pts.append(Vector2(0.0, h - chamfer))
	# Left edge up to punch notch
	pts.append(Vector2(0.0, split + notch))
	for i in range(1, 8):
		var a := PI * 0.5 - PI * (float(i) / 8.0)
		pts.append(Vector2(cos(a) * notch, split + sin(a) * notch))
	pts.append(Vector2(0.0, split - notch))
	return pts


func _draw() -> void:
	var cw := size.x if size.x > 10.0 else 214.0
	var h := size.y if size.y > 10.0 else 608.0
	var sx := cw / 214.0
	var sy := h / 608.0
	var s := minf(sx, sy)
	var st: Dictionary = STYLE.get(rarity, STYLE["common"])

	var base_c: Color = st["base"]
	var fg: Color = st["fg"]
	var tab_c: Color = st["tab"]
	var tabfg: Color = st["tabfg"]
	var border_c: Color = RED if (_hovered or _pressed) else (st["border"] as Color)
	var btn_c: Color = st["btn"]
	var btnfg: Color = st["btnfg"]
	var shadow_c: Color = st["shadow"]
	var bw: float = float(st["bw"]) + (1.0 if _hovered else 0.0)
	var off: float = float(st["off"])

	var tab := 42.0 * sy
	var split := 310.0 * sy
	var chamfer := 18.0 * s
	var notch := 10.0 * s
	var tabw := 192.0 * sx
	var c := 10.0 * s

	var poly := _build_ticket_polygon(cw, h, tab, tabw, c, chamfer, split, notch)
	# Hard-offset drop shadow
	var sh_poly := PackedVector2Array()
	var sh_off := Vector2(off, off)
	for p in poly:
		sh_poly.append(p + sh_off)
	draw_colored_polygon(sh_poly, shadow_c)

	# Main ticket fill
	draw_colored_polygon(poly, base_c)

	# Protruding top tab fill (when different from base, e.g. uncommon black tab on white body)
	if tab_c != base_c:
		var tpoly := PackedVector2Array([
			Vector2(0.0, c), Vector2(c, 0.0), Vector2(tabw - c, 0.0),
			Vector2(tabw, c), Vector2(tabw, tab), Vector2(0.0, tab),
		])
		draw_colored_polygon(tpoly, tab_c)
		draw_line(Vector2(0.0, tab), Vector2(tabw, tab), border_c, bw)

	# Bottom button fill (clipped cleanly to bottom chamfer)
	var bh := 58.0 * sy
	var by := h - bh
	var bpoly := PackedVector2Array([
		Vector2(0.0, by), Vector2(cw, by),
		Vector2(cw, h - chamfer), Vector2(cw - chamfer, h),
		Vector2(chamfer, h), Vector2(0.0, h - chamfer),
	])
	draw_colored_polygon(bpoly, btn_c)
	if rarity == "common":
		draw_line(Vector2(0.0, by), Vector2(cw, by), MUTED, 2.0)

	# Outer crisp border
	var loop := poly.duplicate()
	loop.append(poly[0])
	draw_polyline(loop, border_c, bw, false)

	var font := UiFont.get_font()
	if font == null:
		font = ThemeDB.fallback_font

	# 1) Top protruding tab: Rarity label + 5 pips
	var r_label := str(RARITY_LABEL.get(rarity, "普通"))
	var r_lvl := int(RARITY_LEVEL.get(rarity, 1))
	var ls := maxi(12, int(round(19.0 * s)))
	var pip := 12.0 * s
	var gap := 5.5 * s
	var between := 11.0 * s
	var lw := font.get_string_size(r_label, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
	var group_w := lw + between + 5.0 * pip + 4.0 * gap
	var start_x := (tabw - group_w) * 0.5
	var cy := tab * 0.5
	draw_string(font, Vector2(start_x, cy + float(ls) * 0.35), r_label, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, tabfg)
	var px := start_x + lw + between
	var py := cy - pip * 0.5
	for j in range(5):
		var pr := Rect2(Vector2(px + float(j) * (pip + gap), py), Vector2(pip, pip))
		if j < r_lvl:
			draw_rect(pr, tabfg, true)
		else:
			draw_rect(pr, tabfg, false, maxf(1.2, 1.5 * s))

	# 2) Category strip + 01/03 index
	var cat_fs := maxi(11, int(round(15.0 * s)))
	var idx_fs := maxi(10, int(round(13.0 * s)))
	var strip_y := 67.0 * sy
	draw_string(font, Vector2(15.0 * sx, strip_y), category_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, cat_fs, fg)
	var idx_str := "%02d/%02d" % [card_index + 1, card_total]
	var iw := font.get_string_size(idx_str, HORIZONTAL_ALIGNMENT_LEFT, -1, idx_fs).x
	draw_string(font, Vector2(cw - 15.0 * sx - iw, strip_y), idx_str, HORIZONTAL_ALIGNMENT_LEFT, -1, idx_fs, fg)

	# 3) Blueprint 4-corner brackets + 4 registration "+" marks
	var left := 17.0 * sx
	var top := 84.0 * sy
	var sw := cw - 2.0 * left
	var sh := split - 22.0 * sy - top
	var arm := 16.0 * s
	var th := maxf(1.5, 2.0 * s)
	# Top-left
	draw_line(Vector2(left, top), Vector2(left + arm, top), fg, th)
	draw_line(Vector2(left, top), Vector2(left, top + arm), fg, th)
	# Top-right
	draw_line(Vector2(left + sw - arm, top), Vector2(left + sw, top), fg, th)
	draw_line(Vector2(left + sw, top), Vector2(left + sw, top + arm), fg, th)
	# Bottom-left
	draw_line(Vector2(left, top + sh - arm), Vector2(left, top + sh), fg, th)
	draw_line(Vector2(left, top + sh), Vector2(left + arm, top + sh), fg, th)
	# Bottom-right
	draw_line(Vector2(left + sw, top + sh - arm), Vector2(left + sw, top + sh), fg, th)
	draw_line(Vector2(left + sw - arm, top + sh), Vector2(left + sw, top + sh), fg, th)

	var cx := cw * 0.5
	var icy := top + sh * 0.5
	var cr := 4.0 * s
	for q in [Vector2(cx, top + 5.0 * s), Vector2(cx, top + sh - 5.0 * s), Vector2(left + 5.0 * s, icy), Vector2(left + sw - 5.0 * s, icy)]:
		draw_line(q + Vector2(-cr, 0), q + Vector2(cr, 0), fg, 1.2)
		draw_line(q + Vector2(0, -cr), q + Vector2(0, cr), fg, 1.2)

	# 4) Dashed perforation tear line between punch notches
	var xx := notch + 9.0 * s
	var x_end := cw - notch - 8.0 * s
	while xx < x_end:
		var seg_end := minf(xx + 6.0 * s, x_end)
		draw_line(Vector2(xx, split), Vector2(seg_end, split), fg, maxf(1.5, 2.0 * s))
		xx += 11.0 * s

	# 5) Item name (auto-fit)
	var pad := 14.0 * sx
	var max_w := cw - 2.0 * pad
	var name_fs := maxi(15, int(round(26.0 * s)))
	while name_fs > 14 and font.get_string_size(item_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs).x > max_w:
		name_fs -= 1
	draw_string(font, Vector2(pad, 348.0 * sy), item_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs, fg)

	# 6) Short description (wrapped up to 3 lines)
	var desc_fs := maxi(12, int(round(16.0 * s)))
	var lines := _wrap_cjk(font, short_desc, desc_fs, max_w, 3)
	for li in range(lines.size()):
		draw_string(font, Vector2(pad, (378.0 + float(li) * 22.0) * sy), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, desc_fs, fg)

	# 7) Thin divider + stat rows
	draw_line(Vector2(pad, 445.0 * sy), Vector2(cw - pad, 445.0 * sy), fg, 1.0)
	var entries := meta_entries
	if entries.is_empty():
		entries = [["无额外冷却修正", ""], ["无次数限制", ""]]
	var right_x := cw - 41.0 * sx
	var stat_fs := maxi(11, int(round(14.0 * s)))
	var y_list := [466.0, 491.0, 516.0] if entries.size() >= 3 else [477.0, 505.0]
	for ei in range(mini(entries.size(), y_list.size())):
		var pair: Array = entries[ei]
		var k_txt := str(pair[0])
		var v_txt := str(pair[1]) if pair.size() > 1 else ""
		var yy := float(y_list[ei]) * sy + float(stat_fs) * 0.35
		draw_string(font, Vector2(pad, yy), k_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, stat_fs, fg)
		if not v_txt.is_empty():
			var vw := font.get_string_size(v_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, stat_fs).x
			draw_string(font, Vector2(right_x - vw, yy), v_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, stat_fs, fg)

	# 8) Vertical micro-barcode on right side of spec area
	var by_cur := 459.0 * sy
	var by_end := 525.0 * sy
	var bi := 0
	while by_cur < by_end:
		var bh_bar := maxf(1.0, float(BAR_PATTERN[bi % BAR_PATTERN.size()]) * sy)
		bh_bar = minf(bh_bar, by_end - by_cur)
		if bi % 2 == 0:
			draw_rect(Rect2(Vector2(cw - 28.0 * sx, by_cur), Vector2(13.0 * sx, bh_bar)), fg, true)
		by_cur += bh_bar
		bi += 1

	# 9) Footer button text "[ + 选择 ]"
	var btn_fs := maxi(13, int(round(18.0 * s)))
	var btn_txt := "[ + 选择 ]"
	var bw_txt := font.get_string_size(btn_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, btn_fs).x
	draw_string(font, Vector2((cw - bw_txt) * 0.5, by + bh * 0.5 + float(btn_fs) * 0.35), btn_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, btn_fs, btnfg)


func _wrap_cjk(font: Font, txt: String, fs: int, max_w: float, max_lines: int) -> Array[String]:
	var out: Array[String] = []
	var cur := ""
	for i in range(txt.length()):
		var ch := txt.substr(i, 1)
		if ch == "\n":
			out.append(cur)
			cur = ""
			if out.size() >= max_lines:
				break
			continue
		if font.get_string_size(cur + ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_w and not cur.is_empty():
			out.append(cur)
			cur = ch
			if out.size() >= max_lines:
				break
		else:
			cur += ch
	if not cur.is_empty() and out.size() < max_lines:
		out.append(cur)
	return out
