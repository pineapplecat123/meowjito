extends RefCounted
class_name EnemyStageVisuals

## Procedural 2.5D front-view texture baker & cache for all 19 enemies in enemy_catalog.json
## plus Elite variants (golden radiant aura #FFD24A + elite crown badge).
## Matches the approved Grok Bot horizontal pill-eye design from enemy.gd.

const TEX_SIZE := 128
const ELITE_AURA_COLOR := Color(1.0, 0.824, 0.290, 1.0) # #FFD24A
const NIGHT_EYE_COLOR := Color(0.98, 0.92, 0.35, 1.0)
const DAY_EYE_COLOR := Color(0.12, 0.10, 0.12, 0.98)
const SIN_CROWN_COLOR := Color(0.98, 0.84, 0.30, 1.0)
const BOSS_CROWN_COLOR := Color(0.98, 0.28, 0.22, 1.0)

static var _cache: Dictionary = {} ## key -> Texture2D
static var _elite_ring_tex: Texture2D = null
static var _catalog: EnemyCatalog = null


static func clear_cache() -> void:
	_cache.clear()
	_elite_ring_tex = null
	_cutout_sources.clear()


static func is_enemy_elite(enemy: Node) -> bool:
	if enemy == null:
		return false
	if enemy.has_meta("is_elite") and bool(enemy.get_meta("is_elite")):
		return true
	var prop: Variant = enemy.get("is_elite")
	if typeof(prop) == TYPE_BOOL and bool(prop):
		return true
	var tier_v: Variant = enemy.get("tier")
	if typeof(tier_v) == TYPE_STRING and str(tier_v) == "elite":
		return true
	return false


static func enemy_visual_id(enemy: Node) -> String:
	if enemy == null:
		return ""
	var eid_v: Variant = enemy.get("enemy_id")
	if typeof(eid_v) == TYPE_STRING and not str(eid_v).is_empty():
		return str(eid_v)
	return ""


## Runtime palette signature: rebake cached textures when enemy_tint / surface /
## paper / accent_primary change.
static var _palette_sig_cache: String = ""


static func _palette_sig() -> String:
	var parts := PackedStringArray()
	for key in ["enemy_tint", "surface", "paper", "accent_primary"]:
		var fallback := IFUITheme.INK
		if key == "surface":
			fallback = IFUITheme.SURFACE
		elif key == "paper":
			fallback = IFUITheme.PAPER
		elif key == "accent_primary":
			fallback = IFUITheme.CRIMSON
		parts.append(IFUITheme.palette_color(key, fallback).to_html(false))
	var sig := "|".join(parts)
	if sig != _palette_sig_cache:
		_palette_sig_cache = sig
		clear_cache()
	return sig


static func _print_ink() -> Color:
	return IFUITheme.palette_color("enemy_tint", PRINT_INK)


static func _print_white() -> Color:
	return IFUITheme.palette_color("surface", PRINT_WHITE)


static func _print_crimson() -> Color:
	return IFUITheme.palette_color("accent_primary", PRINT_CRIMSON)


## v10 approved cutout art: transparent PNG per catalog id (max side 256, lossless, no mipmaps).
const CUTOUT_DIR := "res://assets/sprites/enemies/"
const CUTOUT_PAD := 6 ## transparent margin so the elite outline is never clipped
const ELITE_OUTLINE_PX := 3
const SLEEP_DIM := 0.72
const CUSTOM_TINT_STRENGTH := 0.30
## enemy_tint values that mean "show the art's own colours".
const NEUTRAL_ENEMY_TINTS := ["888888", "2e2e2e", "ffffff"]

static var _cutout_sources: Dictionary = {} ## enemy_id -> Image (or false when missing)


static func cutout_path(enemy_id: String) -> String:
	return CUTOUT_DIR + enemy_id + ".png"


static func has_cutout(enemy_id: String) -> bool:
	return _load_cutout_source(enemy_id) != null


static func _load_cutout_source(enemy_id: String) -> Image:
	if enemy_id.is_empty():
		return null
	if _cutout_sources.has(enemy_id):
		var cached: Variant = _cutout_sources[enemy_id]
		return cached as Image if cached is Image else null
	var path := cutout_path(enemy_id)
	var img: Image = null
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path, "Texture2D")
		if res is Texture2D:
			img = (res as Texture2D).get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
	_cutout_sources[enemy_id] = img if img != null else false
	return img


## Colour multiplier for the cutout art. Default paper-ink enemy_tint (#2E2E2E) and
## white keep the painted colours untouched; any custom enemy_tint gently shifts
## the art toward that colour instead of flattening it into a silhouette.
static func cutout_tint_multiplier() -> Color:
	var tint := _print_ink()
	if tint.to_html(false).to_lower() in NEUTRAL_ENEMY_TINTS:
		return Color.WHITE
	return Color.WHITE.lerp(Color(tint.r, tint.g, tint.b, 1.0), CUSTOM_TINT_STRENGTH)


static func _build_cutout_texture(enemy_id: String, is_elite: bool, asleep: bool) -> Texture2D:
	var src := _load_cutout_source(enemy_id)
	if src == null:
		return null
	var pad := CUTOUT_PAD
	var w := src.get_width() + pad * 2
	var h := src.get_height() + pad * 2
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.blit_rect(src, Rect2i(0, 0, src.get_width(), src.get_height()), Vector2i(pad, pad))

	if is_elite:
		# Thin golden outline hugging the silhouette (ground elite ring stays as before).
		var solid := PackedByteArray()
		solid.resize(w * h)
		for y in h:
			for x in w:
				solid[y * w + x] = 1 if img.get_pixel(x, y).a >= 0.5 else 0
		var r2 := ELITE_OUTLINE_PX * ELITE_OUTLINE_PX
		for y in h:
			for x in w:
				if solid[y * w + x] == 1:
					continue
				var near := false
				for dy in range(-ELITE_OUTLINE_PX, ELITE_OUTLINE_PX + 1):
					if near:
						break
					for dx in range(-ELITE_OUTLINE_PX, ELITE_OUTLINE_PX + 1):
						if dx * dx + dy * dy > r2:
							continue
						var nx := x + dx
						var ny := y + dy
						if nx < 0 or ny < 0 or nx >= w or ny >= h:
							continue
						if solid[ny * w + nx] == 1:
							near = true
							break
				if near:
					var prev := img.get_pixel(x, y)
					var gold := ELITE_AURA_COLOR
					# Keep soft edge pixels, paint gold behind them.
					var a := maxf(prev.a, 0.95)
					img.set_pixel(x, y, Color(gold.r, gold.g, gold.b, a) if prev.a < 0.5 else prev)

	var mul := cutout_tint_multiplier()
	var dim := SLEEP_DIM if asleep else 1.0
	if mul != Color.WHITE or asleep:
		for y in h:
			for x in w:
				var c := img.get_pixel(x, y)
				if c.a <= 0.0:
					continue
				img.set_pixel(x, y, Color(c.r * mul.r * dim, c.g * mul.g * dim, c.b * mul.b * dim, c.a))

	if asleep:
		_draw_sleep_zzz(img)

	var tex := ImageTexture.create_from_image(img)
	_stamp_foot_anchor(tex, img)
	return tex


## Small pixel "z Z" above the upper-right of the sleeping monster.
static func _draw_sleep_zzz(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var min_x := w
	var max_x := 0
	var min_y := h
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a >= 0.5:
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_y = mini(min_y, y)
	if max_x <= min_x:
		return
	var ink := Color("#2e2e2e")
	var glyphs := [
		["111", "001", "010", "100", "111"],
	]
	var spots := [Vector2i(0, 12), Vector2i(11, 0)]
	var scales := [3, 4]
	var base_x := mini(w - 26, max_x - int(float(max_x - min_x) * 0.18))
	var base_y := maxi(0, min_y - 2)
	for gi in spots.size():
		var sc: int = scales[gi]
		var ox: int = base_x + spots[gi].x
		var oy: int = base_y + spots[gi].y
		var g: Array = glyphs[0]
		for gy in g.size():
			var row: String = g[gy]
			for gx in row.length():
				if row[gx] != "1":
					continue
				for sy in sc:
					for sx in sc:
						var px := ox + gx * sc + sx
						var py := oy + gy * sc + sy
						# 1px ink outline for readability.
						for oy2 in range(-1, 2):
							for ox2 in range(-1, 2):
								var qx := px + ox2
								var qy := py + oy2
								if qx >= 0 and qy >= 0 and qx < w and qy < h and img.get_pixel(qx, qy).a < 0.5:
									img.set_pixel(qx, qy, Color(1.0, 1.0, 1.0, 0.9))
		for gy in g.size():
			var row2: String = g[gy]
			for gx in row2.length():
				if row2[gx] != "1":
					continue
				for sy in sc:
					for sx in sc:
						var px2 := ox + gx * sc + sx
						var py2 := oy + gy * sc + sy
						if px2 >= 0 and py2 >= 0 and px2 < w and py2 < h:
							img.set_pixel(px2, py2, ink)


## Store the vertical Sprite3D offset (texture px, +up) that puts the lowest
## opaque pixel on the ground plane.
static func _stamp_foot_anchor(tex: ImageTexture, img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var bottom := -1
	for y in range(h - 1, -1, -1):
		for x in w:
			if img.get_pixel(x, y).a >= 0.35:
				bottom = y
				break
		if bottom >= 0:
			break
	if bottom < 0:
		bottom = h - 1
	tex.set_meta("foot_offset_y", float(bottom + 1) - float(h) * 0.5)
	tex.set_meta("cutout", true)


## Uniform scale so a TEX_SIZE-tall texture keeps the legacy on-screen size.
static func sprite_scale_for(radius: float, tex: Texture2D) -> float:
	var h := float(TEX_SIZE)
	if tex != null and tex.get_height() > 0:
		h = float(tex.get_height())
	return (radius * 3.35) / h


static func sprite_offset_for(tex: Texture2D) -> Vector2:
	if tex != null and tex.has_meta("foot_offset_y"):
		return Vector2(0.0, float(tex.get_meta("foot_offset_y")))
	var h := float(TEX_SIZE)
	if tex != null and tex.get_height() > 0:
		h = float(tex.get_height())
	return Vector2(0.0, h * 0.44)


static func get_texture(enemy_id: String, is_elite: bool = false, asleep: bool = false) -> Texture2D:
	_palette_sig()
	var key := "%s|%d|%d" % [enemy_id, 1 if is_elite else 0, 1 if asleep else 0]
	if _cache.has(key):
		return _cache[key] as Texture2D
	var tex := _build_cutout_texture(enemy_id, is_elite, asleep)
	if tex == null:
		tex = _bake_enemy_texture(enemy_id, is_elite, asleep)
	_cache[key] = tex
	return tex


static func get_elite_aura_texture() -> Texture2D:
	_palette_sig()
	if _elite_ring_tex != null:
		return _elite_ring_tex
	var sz := 96
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var max_r := float(sz) * 0.48
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - c
			var d := p.length() / max_r
			# v5: crisp charcoal ink ring with a Bayer dithered inner band.
			if d >= 0.76 and d <= 0.86:
				img.set_pixel(x, y, _print_ink())
			elif d > 0.56 and d < 0.76:
				var dens := (0.76 - d) / 0.20 * 0.6
				if bayer_threshold(x, y) < dens:
					img.set_pixel(x, y, _print_ink())
	_elite_ring_tex = ImageTexture.create_from_image(img)
	return _elite_ring_tex


static func _bake_enemy_texture(enemy_id: String, is_elite: bool, asleep: bool) -> Texture2D:
	if _catalog == null:
		_catalog = EnemyCatalog.load_default()
	var def := _catalog.get_enemy(enemy_id)
	var base_col := Color(0.68, 0.64, 0.60, 1.0)
	var faction := "day_wild"
	var tier := "normal"
	var btype := ""
	if not def.is_empty():
		var hex := str(def.get("placeholder_color", ""))
		if Color.html_is_valid(hex):
			base_col = Color.html(hex)
		faction = str(def.get("faction", "day_wild"))
		tier = str(def.get("tier", "normal"))
		var beh: Variant = def.get("behavior", {})
		if beh is Dictionary:
			btype = str((beh as Dictionary).get("type", (beh as Dictionary).get("kind", "")))

	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var cx := float(TEX_SIZE) * 0.5
	var cy := float(TEX_SIZE) * 0.56
	var r := float(TEX_SIZE) * 0.295
	var outline_col := base_col.darkened(0.56)
	var is_demon := faction == "night_demon"
	var is_sin := faction == "day_sin_boss"
	var is_boss := tier == "boss" or enemy_id == "boss_day7_archdemon"

	# 1. Elite / Boss / Sin outer aura ring behind body
	if is_elite:
		_draw_ring(img, Vector2(cx, cy), r + 7.5, 4.2, Color(ELITE_AURA_COLOR.r, ELITE_AURA_COLOR.g, ELITE_AURA_COLOR.b, 0.88))
		_draw_ring(img, Vector2(cx, cy), r + 12.5, 2.0, Color(1.0, 0.94, 0.62, 0.45))
	elif is_boss:
		_draw_ring(img, Vector2(cx, cy), r + 7.0, 3.8, Color(0.95, 0.22, 0.22, 0.72))
	elif is_sin:
		_draw_ring(img, Vector2(cx, cy), r + 5.5, 2.6, Color(base_col.r, base_col.g, base_col.b, 0.48))

	# 2. Archetype back features (thorn tendrils, fruit mouse ears/tail, wine imp wings, demon horns)
	if enemy_id == "day_thorn_vine" or btype == "slow_patch_caster":
		var vine_c := Color(0.24, 0.46, 0.20, 1.0)
		var tip_c := Color(0.50, 0.76, 0.34, 1.0)
		for i in 6:
			var ang := float(i) * TAU / 6.0 + 0.25
			var p0 := Vector2(cx, cy) + Vector2.from_angle(ang) * (r * 0.80)
			var p1 := Vector2(cx, cy) + Vector2.from_angle(ang) * (r * 1.42)
			_draw_segment(img, p0, p1, 3.4, vine_c)
			_draw_disc(img, p1, 3.2, tip_c)

	if enemy_id == "day_fruit_mouse" or btype == "flee_away_from_bar":
		var ear_inner := base_col.lightened(0.32)
		_draw_disc(img, Vector2(cx - r * 0.66, cy - r * 0.78), r * 0.40, outline_col)
		_draw_disc(img, Vector2(cx - r * 0.66, cy - r * 0.78), r * 0.34, base_col)
		_draw_disc(img, Vector2(cx - r * 0.66, cy - r * 0.78), r * 0.19, ear_inner)
		_draw_disc(img, Vector2(cx + r * 0.66, cy - r * 0.78), r * 0.40, outline_col)
		_draw_disc(img, Vector2(cx + r * 0.66, cy - r * 0.78), r * 0.34, base_col)
		_draw_disc(img, Vector2(cx + r * 0.66, cy - r * 0.78), r * 0.19, ear_inner)
		_draw_segment(img, Vector2(cx - r * 0.85, cy + r * 0.28), Vector2(cx - r * 1.45, cy + r * 0.52), 2.8, outline_col)

	if enemy_id == "night_wine_imp":
		var wing_c := base_col.darkened(0.28)
		_draw_triangle(img, Vector2(cx - r * 0.70, cy - r * 0.10), Vector2(cx - r * 1.50, cy - r * 0.62), Vector2(cx - r * 1.15, cy + r * 0.28), wing_c)
		_draw_triangle(img, Vector2(cx + r * 0.70, cy - r * 0.10), Vector2(cx + r * 1.50, cy - r * 0.62), Vector2(cx + r * 1.15, cy + r * 0.28), wing_c)

	if is_demon:
		var h_scale := 1.38 if (is_boss or tier == "elite") else (1.18 if enemy_id == "night_hopper_demon" else 1.0)
		var horn_c := Color(0.94, 0.88, 0.80, 1.0) if is_boss else Color(0.20, 0.11, 0.16, 1.0)
		_draw_triangle(
			img,
			Vector2(cx - r * 0.55, cy - r * 0.66),
			Vector2(cx - r * 0.98 * h_scale, cy - r * 1.42 * h_scale),
			Vector2(cx - r * 0.16, cy - r * 0.82),
			horn_c
		)
		_draw_triangle(
			img,
			Vector2(cx + r * 0.55, cy - r * 0.66),
			Vector2(cx + r * 0.98 * h_scale, cy - r * 1.42 * h_scale),
			Vector2(cx + r * 0.16, cy - r * 0.82),
			horn_c
		)

	# 3. Main shaded 2.5D body sphere
	_draw_shaded_body(img, Vector2(cx, cy), r, base_col, outline_col, is_elite)

	# 4. Archetype body details
	if enemy_id == "day_mud_slime":
		# Little mud drip blobs at the bottom hem
		_draw_disc(img, Vector2(cx - r * 0.55, cy + r * 0.76), r * 0.22, base_col.darkened(0.12))
		_draw_disc(img, Vector2(cx + r * 0.52, cy + r * 0.78), r * 0.18, base_col.darkened(0.12))
	elif enemy_id == "night_ooze_demon":
		var ooze_c := Color(0.46, 0.86, 0.34, 0.92)
		_draw_disc(img, Vector2(cx - r * 0.45, cy + r * 0.80), r * 0.20, ooze_c)
		_draw_disc(img, Vector2(cx + r * 0.08, cy + r * 0.88), r * 0.16, ooze_c)
		_draw_disc(img, Vector2(cx + r * 0.48, cy + r * 0.76), r * 0.19, ooze_c)
	elif enemy_id == "night_pyro_demon":
		# Fiery crest on forehead
		_draw_triangle(img, Vector2(cx - r * 0.28, cy - r * 0.78), Vector2(cx, cy - r * 1.38), Vector2(cx + r * 0.28, cy - r * 0.78), Color(1.0, 0.48, 0.14, 1.0))
		_draw_triangle(img, Vector2(cx - r * 0.14, cy - r * 0.82), Vector2(cx, cy - r * 1.18), Vector2(cx + r * 0.14, cy - r * 0.82), Color(1.0, 0.88, 0.32, 1.0))
	elif enemy_id == "sin_day3_gluttony":
		_draw_ring(img, Vector2(cx, cy + r * 0.18), r * 0.48, 2.8, Color(0.95, 0.82, 0.58, 0.75))
	elif enemy_id == "sin_day5_lust":
		var heart_c := Color(1.0, 0.42, 0.70, 0.95)
		_draw_disc(img, Vector2(cx - 4.0, cy - r * 0.48), 4.2, heart_c)
		_draw_disc(img, Vector2(cx + 4.0, cy - r * 0.48), 4.2, heart_c)
	elif enemy_id == "sin_day6_wrath":
		_draw_ring(img, Vector2(cx, cy), r * 0.82, 2.4, Color(1.0, 0.34, 0.16, 0.75))

	# 5. Frontal armor / shield / light-shield arc (Tin Beetle, Pride, Shell Demons)
	if enemy_id == "day_tin_beetle" or enemy_id == "sin_day7_pride" or enemy_id == "night_shell_demon" or enemy_id == "night_elite_shell_demon":
		var sh_col := Color(0.86, 0.92, 0.98, 0.95)
		if enemy_id == "sin_day7_pride":
			sh_col = Color(1.0, 0.90, 0.40, 0.96)
		elif enemy_id == "night_shell_demon" or enemy_id == "night_elite_shell_demon":
			sh_col = Color(0.90, 0.86, 0.76, 0.95)
		_draw_arc_band(img, Vector2(cx, cy), r + 3.5, 4.6, -0.95, 0.95, sh_col)

	# 6. Crown (7 Deadly Sins golden crown, Archdemon crimson crown, or Elite golden crown badge)
	if is_sin or is_boss:
		var crown_c := SIN_CROWN_COLOR if is_sin else BOSS_CROWN_COLOR
		_draw_crown(img, Vector2(cx, cy - r - 2.0), r * 0.50, 14.0, crown_c)
	elif is_elite:
		_draw_crown(img, Vector2(cx, cy - r - 3.0), r * 0.40, 11.0, ELITE_AURA_COLOR)

	# 7. Grok Bot style horizontal pill eyes (slightly right-facing by default; Sprite3D.flip_h mirrors left)
	var eye_c := NIGHT_EYE_COLOR if is_demon else DAY_EYE_COLOR
	var eye_sep := r * 0.30
	var eye_mid := Vector2(cx + r * 0.12, cy - r * 0.06)
	var left_eye := eye_mid + Vector2(-eye_sep, 0.0)
	var right_eye := eye_mid + Vector2(eye_sep, 0.0)
	if asleep:
		var half_l := maxf(4.5, r * 0.17)
		_draw_segment(img, left_eye - Vector2(half_l, 0.0), left_eye + Vector2(half_l, 0.0), 3.0, eye_c)
		_draw_segment(img, right_eye - Vector2(half_l, 0.0), right_eye + Vector2(half_l, 0.0), 3.0, eye_c)
	else:
		var ew := maxf(3.2, r * 0.125)
		var eh := maxf(5.2, r * 0.215)
		_draw_pill(img, left_eye, ew, eh, eye_c)
		_draw_pill(img, right_eye, ew, eh, eye_c)

	_apply_print_style(img, is_elite, is_boss or is_sin)
	return ImageTexture.create_from_image(img)


const PRINT_INK := Color("#888888")
const PRINT_WHITE := Color("#fcffff")
const PRINT_CRIMSON := Color("#ff1a38")
const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
const INK_RADIUS := 4 ## texture px; ~4-4.5 screen px at stage scale
const DITHER_CELL := 3 ## 3x3 px Bayer grains


static func bayer_threshold(x: int, y: int) -> float:
	var cx := int(floor(float(x) / float(DITHER_CELL)))
	var cy := int(floor(float(y) / float(DITHER_CELL)))
	return (float(BAYER4[(cx % 4) + (cy % 4) * 4]) + 0.5) / 16.0


## v5 print pass: keep each archetype silhouette, repaint as charcoal ink line
## (#2E2E2E, ~4 px) + white body (#FCFFFF) + lower crescent Bayer 4x4 dither shade.
## Interior dark details (eyes, mouths) stay ink. Boss / sin marks turn crimson.
static func _apply_print_style(img: Image, is_elite: bool, boss_mark: bool) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var solid := PackedByteArray()
	solid.resize(w * h)
	var min_y := h
	var max_y := 0
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var on := 1 if c.a >= 0.45 else 0
			solid[y * w + x] = on
			if on == 1:
				min_y = mini(min_y, y)
				max_y = maxi(max_y, y)
	if max_y <= min_y:
		return
	var body_h := float(max_y - min_y)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var r2 := INK_RADIUS * INK_RADIUS
	var ink_c := _print_ink()
	var white_c := _print_white()
	var crimson_c := _print_crimson()
	for y in h:
		for x in w:
			var src := img.get_pixel(x, y)
			if solid[y * w + x] == 0:
				if src.a > 0.01:
					# Soft fringe becomes a crisp ink edge.
					out.set_pixel(x, y, Color(ink_c.r, ink_c.g, ink_c.b, 1.0 if src.a >= 0.25 else 0.0))
				continue
			var edge := false
			for dy in range(-INK_RADIUS, INK_RADIUS + 1):
				if edge:
					break
				for dx in range(-INK_RADIUS, INK_RADIUS + 1):
					if dx * dx + dy * dy > r2:
						continue
					var nx := x + dx
					var ny := y + dy
					if nx < 0 or ny < 0 or nx >= w or ny >= h or solid[ny * w + nx] == 0:
						edge = true
						break
			var lum := src.r * 0.299 + src.g * 0.587 + src.b * 0.114
			var col := white_c
			if edge:
				col = ink_c
			elif lum < 0.30:
				col = ink_c
			else:
				var rel := (float(y) - float(min_y)) / body_h
				# Lower crescent: density grows toward the bottom.
				var dens := clampf((rel - 0.52) / 0.42, 0.0, 1.0) * 0.85
				if dens > 0.0 and bayer_threshold(x, y) < dens:
					col = ink_c
			# Boss / sin aura rings and crowns: crimson marker.
			if boss_mark and not edge and src.r > 0.85 and src.g < 0.45 and src.b < 0.40:
				col = crimson_c
			if boss_mark and float(y) < float(min_y) + body_h * 0.22 and src.r > 0.75 and src.g > 0.55 and src.b < 0.55 and lum > 0.5:
				col = crimson_c if src.r > src.g + 0.05 else col
			out.set_pixel(x, y, Color(col.r, col.g, col.b, 1.0))
	for y in h:
		for x in w:
			img.set_pixel(x, y, out.get_pixel(x, y))


static func _blend_px(img: Image, x: int, y: int, col: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	if col.a <= 0.002:
		return
	var dst := img.get_pixel(x, y)
	var out_a := col.a + dst.a * (1.0 - col.a)
	if out_a <= 0.001:
		return
	var out_rgb := (Vector3(col.r, col.g, col.b) * col.a + Vector3(dst.r, dst.g, dst.b) * dst.a * (1.0 - col.a)) / out_a
	img.set_pixel(x, y, Color(out_rgb.x, out_rgb.y, out_rgb.z, out_a))


static func _draw_shaded_body(img: Image, center: Vector2, r: float, base_col: Color, outline_col: Color, is_elite: bool) -> void:
	var min_x := maxi(0, int(floor(center.x - r - 4.0)))
	var max_x := mini(img.get_width() - 1, int(ceil(center.x + r + 4.0)))
	var min_y := maxi(0, int(floor(center.y - r - 4.0)))
	var max_y := mini(img.get_height() - 1, int(ceil(center.y + r + 4.0)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - center
			var d := p.length()
			var alpha := clampf((r + 2.2 - d) / 1.6, 0.0, 1.0)
			if alpha <= 0.002:
				continue
			var shade := base_col
			var grad := clampf((p.y / r) * 0.22 + (p.x / r) * 0.12, -0.25, 0.35)
			if grad < 0.0:
				shade = shade.lightened(-grad * 0.75)
			else:
				shade = shade.darkened(grad * 0.65)
			# Top-left glossy highlight
			var hl_d := (p - Vector2(-r * 0.30, -r * 0.32)).length() / (r * 0.32)
			if hl_d < 1.0:
				var hl := pow(1.0 - hl_d, 1.6) * 0.32
				shade = shade.lerp(Color.WHITE, hl)
			# Crisp outline band
			var rim_t := clampf((d - (r - 1.8)) / 2.4, 0.0, 1.0)
			var rim_c := ELITE_AURA_COLOR.lerp(outline_col, 0.45) if is_elite else outline_col
			shade = shade.lerp(rim_c, rim_t)
			_blend_px(img, x, y, Color(shade.r, shade.g, shade.b, alpha))


static func _draw_disc(img: Image, center: Vector2, r: float, col: Color) -> void:
	var min_x := maxi(0, int(floor(center.x - r - 2.0)))
	var max_x := mini(img.get_width() - 1, int(ceil(center.x + r + 2.0)))
	var min_y := maxi(0, int(floor(center.y - r - 2.0)))
	var max_y := mini(img.get_height() - 1, int(ceil(center.y + r + 2.0)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var d := (Vector2(float(x) + 0.5, float(y) + 0.5) - center).length()
			var a := clampf((r + 0.75 - d) / 1.5, 0.0, 1.0) * col.a
			if a > 0.002:
				_blend_px(img, x, y, Color(col.r, col.g, col.b, a))


static func _draw_ring(img: Image, center: Vector2, r: float, thickness: float, col: Color) -> void:
	var half_t := thickness * 0.5
	var outer := r + half_t + 2.0
	var min_x := maxi(0, int(floor(center.x - outer)))
	var max_x := mini(img.get_width() - 1, int(ceil(center.x + outer)))
	var min_y := maxi(0, int(floor(center.y - outer)))
	var max_y := mini(img.get_height() - 1, int(ceil(center.y + outer)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var d := absf((Vector2(float(x) + 0.5, float(y) + 0.5) - center).length() - r)
			var a := clampf((half_t + 0.75 - d) / 1.5, 0.0, 1.0) * col.a
			if a > 0.002:
				_blend_px(img, x, y, Color(col.r, col.g, col.b, a))


static func _draw_arc_band(img: Image, center: Vector2, r: float, thickness: float, a0: float, a1: float, col: Color) -> void:
	var half_t := thickness * 0.5
	var outer := r + half_t + 2.0
	var min_x := maxi(0, int(floor(center.x - outer)))
	var max_x := mini(img.get_width() - 1, int(ceil(center.x + outer)))
	var min_y := maxi(0, int(floor(center.y - outer)))
	var max_y := mini(img.get_height() - 1, int(ceil(center.y + outer)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - center
			var ang := atan2(p.y, p.x)
			if ang < a0 or ang > a1:
				continue
			var d := absf(p.length() - r)
			var a := clampf((half_t + 0.75 - d) / 1.5, 0.0, 1.0) * col.a
			if a > 0.002:
				_blend_px(img, x, y, Color(col.r, col.g, col.b, a))


static func _draw_pill(img: Image, center: Vector2, half_w: float, half_h: float, col: Color) -> void:
	var cap := maxf(0.0, half_h - half_w)
	var min_x := maxi(0, int(floor(center.x - half_w - 2.0)))
	var max_x := mini(img.get_width() - 1, int(ceil(center.x + half_w + 2.0)))
	var min_y := maxi(0, int(floor(center.y - half_h - 2.0)))
	var max_y := mini(img.get_height() - 1, int(ceil(center.y + half_h + 2.0)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - center
			var clamped_y := clampf(p.y, -cap, cap)
			var d := (p - Vector2(0.0, clamped_y)).length()
			var a := clampf((half_w + 0.7 - d) / 1.4, 0.0, 1.0) * col.a
			if a > 0.002:
				_blend_px(img, x, y, Color(col.r, col.g, col.b, a))


static func _draw_segment(img: Image, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var half_w := width * 0.5
	var min_x := maxi(0, int(floor(minf(a.x, b.x) - half_w - 2.0)))
	var max_x := mini(img.get_width() - 1, int(ceil(maxf(a.x, b.x) + half_w + 2.0)))
	var min_y := maxi(0, int(floor(minf(a.y, b.y) - half_w - 2.0)))
	var max_y := mini(img.get_height() - 1, int(ceil(maxf(a.y, b.y) + half_w + 2.0)))
	var ab := b - a
	var ab_len2 := maxf(ab.length_squared(), 0.0001)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var t := clampf((p - a).dot(ab) / ab_len2, 0.0, 1.0)
			var d := (p - (a + ab * t)).length()
			var al := clampf((half_w + 0.7 - d) / 1.4, 0.0, 1.0) * col.a
			if al > 0.002:
				_blend_px(img, x, y, Color(col.r, col.g, col.b, al))


static func _draw_triangle(img: Image, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	var min_x := maxi(0, int(floor(minf(a.x, minf(b.x, c.x)) - 2.0)))
	var max_x := mini(img.get_width() - 1, int(ceil(maxf(a.x, maxf(b.x, c.x)) + 2.0)))
	var min_y := maxi(0, int(floor(minf(a.y, minf(b.y, c.y)) - 2.0)))
	var max_y := mini(img.get_height() - 1, int(ceil(maxf(a.y, maxf(b.y, c.y)) + 2.0)))
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var d1 := (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
			var d2 := (p.x - c.x) * (b.y - c.y) - (b.x - c.x) * (p.y - c.y)
			var d3 := (p.x - a.x) * (c.y - a.y) - (c.x - a.x) * (p.y - a.y)
			var has_neg := (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
			var has_pos := (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
			if not (has_neg and has_pos):
				_blend_px(img, x, y, col)


static func _draw_crown(img: Image, base_center: Vector2, half_w: float, h: float, col: Color) -> void:
	var dark := col.darkened(0.42)
	var bl := base_center + Vector2(-half_w, 0.0)
	var br := base_center + Vector2(half_w, 0.0)
	var tl := base_center + Vector2(-half_w * 0.80, -h * 0.78)
	var tm := base_center + Vector2(0.0, -h)
	var tr := base_center + Vector2(half_w * 0.80, -h * 0.78)
	var vl := base_center + Vector2(-half_w * 0.28, -h * 0.34)
	var vr := base_center + Vector2(half_w * 0.28, -h * 0.34)
	_draw_triangle(img, bl, tl, vl, col)
	_draw_triangle(img, vl, tm, vr, col)
	_draw_triangle(img, vr, tr, br, col)
	_draw_triangle(img, bl, vl, br, col)
	_draw_triangle(img, vl, vr, br, col)
	_draw_segment(img, bl, br, 2.2, dark)
