extends Node2D
class_name CloudGround

## 2.5D 分层云海（《饥荒》式伪 3D 透视）：
## - 启动时一次性预烘焙 5 种蓬松积云云团贴图（顶光暖白高光 / 奶油中调 / 底部冷灰蓝体积阴影 / 柔边 / 底部接触投影），
##   运行时只用 Sprite2D 对象池绘制视口内的云片，不再有全屏逐像素的重片元循环。
## - 云片按世界坐标「排 × 列」网格哈希确定性生成，走动时按格子复用池节点，不闪烁、不跳变。
## - 每排有自己的深度：相对镜头中心做视差位移（前景排移动幅度大、远景排小，横向轻微透视展开）+ 轻柔呼吸飘动。
## - 层级：FloorBase(z=-10) < CloudBack(z=-10) < 单位(z=0) / 炮台(z=5) < CloudFront(z=6) < 液体子弹(z=8)。
##   身前的云片在 CloudFront 上以轻量遮罩只盖住身后单位的下半身。
## - 轻量 CPU 踩压：只压脚下和紧贴前方（dy > -10）的云片，身后的云保持饱满；压过的地方露出野外底图并平滑回弹。

const MAX_DENTS := 64
const MAX_UNITS := 32
const TRAIL_LIFE := 1.05
const PLAYER_DEPTH := 2.8
const ENEMY_DEPTH := 1.55
const TURRET_DEPTH := 2.4
const CAMP_DEPTH := 2.0
const TRAIL_STEP_FRAC := 0.28
const FLOOR_TEX_PATH := "res://assets/ground/tile_wild_floor.png"
const TILE_WORLD_SIZE := 460.0
## Above turrets (5), below liquid bullets (8).
const FRONT_Z := 6
const BACK_Z := -10
## 云下面的连续地面：云效果关闭、或云片被踩压让开时看得到。
const FLOOR_Z := -10
const FRONT_MASK_SHADER := "res://shaders/cloud_puff_front_mask.gdshader"

## 排间距 / 列间距（世界像素）。
const ROW_SPACING := 68.0
const COL_SPACING := 146.0
## 视口外扩边距（给视差位移、呼吸和大云片留余量）。
const VIEW_MARGIN := 120.0
## 视差：排深度随相对镜头中心的屏幕 Y 平滑变化。
const PARALLAX_Y_FAR := -0.07
const PARALLAX_Y_NEAR := 0.25
const PARALLAX_X_FAR := -0.02
const PARALLAX_X_NEAR := 0.10
## 云团立起高度（向上偏移），前景排更高 → 更强的立体感。
const LIFT_FAR := 3.0
const LIFT_NEAR := 9.0
## 踩压：身后不凹陷的判定阈值（dy > BEHIND_LIMIT 才压）。
const BEHIND_LIMIT := -10.0
const PRESS_SINK := 34.0
const PRESS_SHRINK_Y := 0.62
const PRESS_SHRINK_X := 0.22
const PRESS_FADE := 0.0
const PRESS_DARKEN := 0.18
const PRESS_RESPONSE := 9.0

const TEX_W := 224
const TEX_H := 160
const TEX_VARIANTS := 5
## 贴图内云团「底边」所在的行（用于把云片底边对齐到排的 base_y）。
const TEX_BASE_Y := 128.0
const PUFF_SCALE := 1.12
## 云团上下比例：压低立起高度，贴近脚底云海。
const PUFF_Y_RATIO := 0.70

var player: Player
var enemies_provider: Callable = Callable()
var turrets_provider: Callable = Callable()
var camp_layout: CampLayout
var day_night: DayNightCycle
var camera: Camera2D
var sandbox_mode: bool = false

var _floor_rect: ColorRect
var _floor_mat: ShaderMaterial
var _back_layer: Node2D
var _front_layer: Node2D
var _front_mask_mat: ShaderMaterial
var _textures: Array[Texture2D] = []
## 预烘焙云团贴图的进程级缓存：整个进程只烘焙一次，后续场景实例直接复用。
static var _shared_textures: Array[Texture2D] = []
static var _shared_bake_usec: int = 0
var _time: float = 0.0
var _trails: Array = []
var _last_player_pos: Vector2 = Vector2.INF
var _last_enemy_pos: Dictionary = {}
var _phase_blend: float = 0.0
var floor_texture: Texture2D
var has_floor_texture: bool = false
var last_dent_count: int = 0
var last_dents: PackedVector4Array = PackedVector4Array()
var last_unit_count: int = 0
var last_units: PackedVector4Array = PackedVector4Array()
## 模拟云层开关（游戏内固定关闭，使用 v5 纸面地面）。关闭时隐藏 CloudBack / CloudFront，跳过云层每帧更新。
var cloud_effect_enabled: bool = false

## 对象池：key(排,列) -> 槽位下标；槽位保存 back/front 两个 Sprite2D。
var _slots: Array[PuffSlot] = []


class PuffSlot:
	var back: Sprite2D
	var front: Sprite2D
	var fmat: ShaderMaterial
	var key: int = -1
	var row: int = 0
	var col: int = 0
	var world: Vector2 = Vector2.ZERO
	var base_y: float = 0.0
	var depth: float = 0.5
	var factor: float = 1.0
	var press: float = 0.0
	var variant: int = 0
	var phase: float = 0.0
	var scale0: float = 1.0
	var front_units_synced: bool = false
	var front_base: float = INF
var _free_slots: Array[int] = []
var _active: Dictionary = {}
var _visible_count: int = 0
var _front_count: int = 0
var _last_cam: Vector2 = Vector2.ZERO
var _last_view: Vector2 = Vector2(720.0, 1280.0)
var _press_buckets: Dictionary = {}
var _units_dirty: bool = true
var _prev_units: PackedVector4Array = PackedVector4Array()
var _prev_unit_count: int = -1
const BUCKET := 160.0
var _last_update_usec: int = 0
## v5 paper ground: opacity of the four cloud tiles. 0.0 = pure #F2EFE6 paper.
@export_range(0.0, 1.0, 0.01) var cloud_texture_opacity: float = 0.50:
	set(value):
		cloud_texture_opacity = clampf(value, 0.0, 1.0)

## Alias for the shader uniform name.
var cloud_opacity: float:
	get:
		return cloud_texture_opacity
	set(value):
		cloud_texture_opacity = value

var _cloud_tint: Color = Color.WHITE
var _bake_usec: int = 0


var _palette_cb: Callable = Callable()


func _exit_tree() -> void:
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)


func _apply_palette() -> void:
	## 淡云叠加透明度跟随运行时色板。
	cloud_texture_opacity = ThemePalette.get_float("cloud_opacity")


func _ready() -> void:
	z_index = 0
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "CloudGround"
	_palette_cb = _apply_palette
	ThemePalette.connect_changed(_palette_cb)
	_apply_palette()

	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = load("res://shaders/floor_base.gdshader") as Shader
	_floor_rect = ColorRect.new()
	_floor_rect.name = "FloorBase"
	_floor_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floor_rect.material = _floor_mat
	_floor_rect.color = Color(1, 1, 1, 1)
	_floor_rect.size = Vector2(8000, 8000)
	_floor_rect.position = Vector2(-4000, -4000)
	_floor_rect.z_as_relative = false
	_floor_rect.z_index = FLOOR_Z
	_floor_mat.set_shader_parameter("world_origin", Vector2(-4000, -4000))
	_floor_mat.set_shader_parameter("rect_size", Vector2(8000, 8000))
	_floor_mat.set_shader_parameter("tile_world_size", TILE_WORLD_SIZE)
	add_child(_floor_rect)

	_back_layer = Node2D.new()
	_back_layer.name = "CloudBack"
	_back_layer.z_as_relative = false
	_back_layer.z_index = BACK_Z
	_back_layer.y_sort_enabled = true
	add_child(_back_layer)

	_front_layer = Node2D.new()
	_front_layer.name = "CloudFront"
	_front_layer.z_as_relative = false
	_front_layer.z_index = FRONT_Z
	_front_layer.y_sort_enabled = true
	add_child(_front_layer)

	_front_mask_mat = ShaderMaterial.new()
	_front_mask_mat.shader = load(FRONT_MASK_SHADER) as Shader
	_front_mask_mat.set_shader_parameter("unit_count", 0)

	_bind_floor_texture()
	var t0 := Time.get_ticks_usec()
	_bake_textures()
	_bake_usec = Time.get_ticks_usec() - t0
	last_dents.resize(MAX_DENTS)
	last_units.resize(MAX_UNITS)


# ---------------------------------------------------------------- 预烘焙云团贴图

func _bake_textures() -> void:
	if _shared_textures.size() == TEX_VARIANTS:
		_textures = _shared_textures.duplicate()
		return
	_textures.clear()
	for v in TEX_VARIANTS:
		_textures.append(ImageTexture.create_from_image(_bake_puff(v)))
	_shared_textures = _textures.duplicate()


func _bake_puff(variant: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9137 + variant * 7919
	# 云瓣：中心一颗大的 + 顶部几颗圆润凸起 + 两侧小瓣。坐标为贴图像素。
	var lobes: Array = []
	var cx := TEX_W * 0.5
	var base := TEX_BASE_Y - 6.0
	var wide := 1.0 + 0.06 * float(variant % 3)
	lobes.append([Vector2(cx, base - 30.0), Vector2(70.0 * wide, 30.0)])
	var top_n := 3 + (variant % 2)
	for i in top_n:
		var t := (float(i) + 0.5) / float(top_n)
		var x := cx + (t - 0.5) * 118.0 * wide + rng.randf_range(-6.0, 6.0)
		var r := rng.randf_range(24.0, 34.0)
		var y := base - 40.0 - rng.randf_range(4.0, 18.0) - (10.0 if i == top_n / 2 else 0.0)
		lobes.append([Vector2(x, y), Vector2(r * 1.12, r)])
	lobes.append([Vector2(cx - 66.0 * wide, base - 24.0), Vector2(30.0, 23.0)])
	lobes.append([Vector2(cx + 66.0 * wide, base - 25.0), Vector2(31.0, 23.0)])
	lobes.append([Vector2(cx - 30.0, base - 56.0 - float(variant % 2) * 6.0), Vector2(30.0, 27.0)])
	lobes.append([Vector2(cx + 28.0, base - 58.0), Vector2(32.0, 28.0)])

	var w := TEX_W
	var h := TEX_H
	var dens := PackedFloat32Array()
	dens.resize(w * h)
	var k := 9.0
	for y in h:
		for x in w:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			# 平滑并集（smooth-min）：云瓣融合成蓬松轮廓，没有尖 V 谷。
			var s := 1.0e9
			for lb in lobes:
				var c: Vector2 = lb[0]
				var rr: Vector2 = lb[1]
				var q := (p - c) / rr
				var d := (q.length() - 1.0) * minf(rr.x, rr.y)
				var hh := clampf(0.5 + 0.5 * (s - d) / k, 0.0, 1.0) if s < 1.0e8 else 0.0
				s = lerpf(s, d, hh) - k * hh * (1.0 - hh) if s < 1.0e8 else d
			# 底边略平：云团坐在自己的影子上。
			var flat := (p.y - TEX_BASE_Y) * 0.9
			s = maxf(s, flat)
			dens[y * w + x] = s

	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var top_c := Color(1.0, 0.995, 0.97)
	var mid_c := Color(0.965, 0.935, 0.875)
	var bot_c := Color(0.66, 0.71, 0.84)
	var shadow_c := Color(0.30, 0.33, 0.46)
	var light := Vector2(-0.35, -0.94)
	var top_y := base - 86.0
	for y in h:
		for x in w:
			var idx := y * w + x
			var s: float = dens[idx]
			# 底部接触投影：云团下方偏右的柔和椭圆暗影。
			var sp := Vector2(float(x) + 0.5 - (cx + 6.0), (float(y) + 0.5 - (TEX_BASE_Y + 8.0)) * 3.2)
			var sd := sp.length() / (86.0 * wide)
			var shadow_a := (1.0 - smoothstep(0.15, 1.05, sd)) * 0.24
			var a := 1.0 - smoothstep(-18.0, 24.0, s)
			a = a * a * (3.0 - 2.0 * a)
			if a <= 0.002 and shadow_a <= 0.002:
				continue
			# 由密度场梯度估法线，做顶光。
			var xl := maxi(x - 2, 0)
			var xr := mini(x + 2, w - 1)
			var yu := maxi(y - 2, 0)
			var yd := mini(y + 2, h - 1)
			var gx: float = dens[y * w + xr] - dens[y * w + xl]
			var gy: float = dens[yd * w + x] - dens[yu * w + x]
			var g := Vector2(gx, gy)
			var n2 := -g.normalized() if g.length() > 0.0001 else Vector2(0, -1)
			var lam := clampf(n2.dot(light), -1.0, 1.0)
			var vy := clampf((float(y) - top_y) / (TEX_BASE_Y - top_y), 0.0, 1.0)
			var col := mid_c.lerp(bot_c, smoothstep(0.45, 1.0, vy))
			col = col.lerp(top_c, clampf(lam, 0.0, 1.0) * (1.0 - vy * 0.55) * 0.9)
			# 边缘内侧柔和的体积暗部
			var inner := smoothstep(-16.0, -2.0, s)
			col = col.lerp(bot_c, inner * 0.22 * smoothstep(0.3, 1.0, vy))
			# 顶部受光边缘高光
			var rim := (1.0 - smoothstep(-9.0, -1.0, s)) * clampf(-n2.y, 0.0, 1.0)
			col = col.lerp(Color.WHITE, rim * 0.55)
			var out_rgb := shadow_c
			var out_a := shadow_a
			if a > 0.002:
				out_rgb = shadow_c.lerp(col, a)
				out_a = a + shadow_a * (1.0 - a)
			img.set_pixel(x, y, Color(out_rgb.r, out_rgb.g, out_rgb.b, out_a))
	img.generate_mipmaps()
	return img


func _bind_floor_texture() -> void:
	floor_texture = null
	has_floor_texture = false
	if ResourceLoader.exists(FLOOR_TEX_PATH):
		var tex := load(FLOOR_TEX_PATH)
		if tex is Texture2D:
			floor_texture = tex as Texture2D
			has_floor_texture = true
	if _floor_mat:
		if has_floor_texture and floor_texture != null:
			_floor_mat.set_shader_parameter("floor_tex", floor_texture)
			_floor_mat.set_shader_parameter("has_floor_tex", 1.0)
		else:
			_floor_mat.set_shader_parameter("has_floor_tex", 0.0)
	if not has_floor_texture:
		push_warning("CloudGround: floor tile missing, using procedural fallback")


func setup(
	p_player: Player,
	p_enemies: Callable,
	p_turrets: Callable,
	p_camp: CampLayout,
	p_day_night: DayNightCycle,
	p_camera: Camera2D,
	p_sandbox: bool = false
) -> void:
	player = p_player
	enemies_provider = p_enemies
	turrets_provider = p_turrets
	camp_layout = p_camp
	day_night = p_day_night
	camera = p_camera
	sandbox_mode = p_sandbox


# ---------------------------------------------------------------- 每帧更新

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_update_phase_palette(delta)
	if not cloud_effect_enabled:
		# 云层隐藏：只更新地面的昼夜色调，跳过云片更新。
		_last_update_usec = Time.get_ticks_usec() - t0
		return
	_time += delta
	_update_trails(delta)
	_collect_dents()
	_collect_units()
	_update_puffs(delta)
	_last_update_usec = Time.get_ticks_usec() - t0


func set_cloud_effect_enabled(enabled: bool) -> void:
	cloud_effect_enabled = enabled
	if _back_layer:
		_back_layer.visible = enabled
	if _front_layer:
		_front_layer.visible = enabled


func is_cloud_effect_enabled() -> bool:
	return cloud_effect_enabled


func floor_layer_or_null() -> ColorRect:
	return _floor_rect


func back_layer_or_null() -> Node2D:
	return _back_layer


func front_layer_or_null() -> Node2D:
	return _front_layer


func phase_blend() -> float:
	return _phase_blend


func trail_count() -> int:
	return _trails.size()


func back_layer_z() -> int:
	return BACK_Z if _back_layer == null else _back_layer.z_index


func front_layer_z() -> int:
	return FRONT_Z if _front_layer == null else _front_layer.z_index


func has_foreground_layer() -> bool:
	return _front_layer != null and is_instance_valid(_front_layer)


func visible_puff_count() -> int:
	return _visible_count


func front_puff_count() -> int:
	return _front_count


func last_update_usec() -> int:
	return _last_update_usec


func bake_usec() -> int:
	return _bake_usec


func texture_count() -> int:
	return _textures.size()


func puff_textures() -> Array[Texture2D]:
	return _textures


func cloud_tint() -> Color:
	return _cloud_tint


func uses_heavy_fullscreen_shader() -> bool:
	## 检查云层是否还挂着重片元全屏 shader（新架构应为 false）。
	for layer in [_back_layer, _front_layer]:
		if layer == null:
			continue
		if layer is ColorRect and (layer as ColorRect).material is ShaderMaterial:
			return true
		for c in layer.get_children():
			if c is ColorRect:
				return true
	return false


## 当前激活的云片信息（测试 / 调试用）。
func active_puffs() -> Array:
	var out: Array = []
	for key in _active.keys():
		var slot: PuffSlot = _slots[_active[key]]
		var back: Sprite2D = slot.back
		if not back.visible:
			continue
		out.append({
			"row": slot.row,
			"col": slot.col,
			"world": slot.world,
			"base_y": slot.base_y,
			"pos": back.position,
			"depth": slot.depth,
			"factor": slot.factor,
			"press": slot.press,
			"front": (slot.front as Sprite2D).visible,
			"scale": back.scale,
			"modulate": back.modulate,
			"variant": slot.variant,
		})
	return out


func _camera_state() -> Array:
	var vp := get_viewport()
	var size := Vector2(720.0, 1280.0)
	if vp != null:
		size = vp.get_visible_rect().size
	var center := Vector2.ZERO
	if camera != null and is_instance_valid(camera):
		center = camera.get_screen_center_position()
		var z := camera.zoom
		if z.x > 0.0 and z.y > 0.0:
			size = Vector2(size.x / z.x, size.y / z.y)
	elif player != null and is_instance_valid(player):
		center = player.global_position
	return [center, size]


func _hash01(a: int, b: int, salt: int) -> float:
	var h: int = (a * 374761393 + b * 668265263 + salt * 1442695041) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = (h ^ (h >> 16)) & 0x7fffffff
	return float(h) / 2147483647.0


func _cell_key(row: int, col: int) -> int:
	return ((row + 100000) << 20) | ((col + 100000) & 0xFFFFF)


func _acquire_slot() -> int:
	if not _free_slots.is_empty():
		return _free_slots.pop_back()
	var back := Sprite2D.new()
	back.centered = true
	back.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_back_layer.add_child(back)
	var front := Sprite2D.new()
	front.centered = true
	front.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var fm := _front_mask_mat.duplicate() as ShaderMaterial
	front.material = fm
	front.visible = false
	_front_layer.add_child(front)
	var s := PuffSlot.new()
	s.back = back
	s.front = front
	s.fmat = fm
	_slots.append(s)
	return _slots.size() - 1


func _assign_cell(idx: int, row: int, col: int, key: int) -> void:
	var slot: PuffSlot = _slots[idx]
	slot.key = key
	slot.row = row
	slot.col = col
	var stagger := 0.5 * COL_SPACING if (row & 1) == 1 else 0.0
	var jx := (_hash01(row, col, 1) - 0.5) * COL_SPACING * 0.36
	var jy := (_hash01(row, col, 2) - 0.5) * ROW_SPACING * 0.22
	var wx := float(col) * COL_SPACING + stagger + jx
	var wy := float(row) * ROW_SPACING + jy
	slot.world = Vector2(wx, wy)
	slot.base_y = wy
	slot.variant = int(_hash01(row, col, 3) * float(TEX_VARIANTS)) % TEX_VARIANTS
	slot.phase = _hash01(row, col, 4) * TAU
	slot.scale0 = 0.94 + _hash01(row, col, 5) * 0.16
	slot.press = 0.0
	var tex: Texture2D = _textures[slot.variant]
	var back: Sprite2D = slot.back
	var front: Sprite2D = slot.front
	back.texture = tex
	front.texture = tex
	back.flip_h = _hash01(row, col, 6) > 0.5
	front.flip_h = back.flip_h
	back.visible = true


func _update_puffs(delta: float) -> void:
	var cs := _camera_state()
	var cam: Vector2 = cs[0]
	var view: Vector2 = cs[1]
	_last_cam = cam
	_last_view = view
	_units_dirty = last_units != _prev_units or last_unit_count != _prev_unit_count
	_prev_units = last_units
	_prev_unit_count = last_unit_count
	_build_press_buckets()
	var half := view * 0.5
	var x0 := cam.x - half.x - VIEW_MARGIN
	var x1 := cam.x + half.x + VIEW_MARGIN
	var y0 := cam.y - half.y - VIEW_MARGIN
	var y1 := cam.y + half.y + VIEW_MARGIN
	var row_a := int(floor(y0 / ROW_SPACING)) - 1
	var row_b := int(floor(y1 / ROW_SPACING)) + 1
	var col_a := int(floor(x0 / COL_SPACING)) - 2
	var col_b := int(floor(x1 / COL_SPACING)) + 2

	var seen: Dictionary = {}
	var depth_span := maxf(half.y + VIEW_MARGIN * 0.5, 1.0)
	var k := 1.0 - exp(-PRESS_RESPONSE * maxf(delta, 0.0))
	var dent_n := last_dent_count
	_visible_count = 0
	_front_count = 0

	for row in range(row_a, row_b + 1):
		for col in range(col_a, col_b + 1):
			var key := _cell_key(row, col)
			var idx: int
			if _active.has(key):
				idx = _active[key]
			else:
				idx = _acquire_slot()
				_active[key] = idx
				_assign_cell(idx, row, col, key)
			seen[key] = true
			var slot: PuffSlot = _slots[idx]
			var world: Vector2 = slot.world
			if world.x < x0 - COL_SPACING or world.x > x1 + COL_SPACING or world.y < y0 - ROW_SPACING or world.y > y1 + ROW_SPACING:
				(slot.back as Sprite2D).visible = false
				(slot.front as Sprite2D).visible = false
				continue

			# --- 排级深度（相对镜头中心的屏幕 Y）：0 远景 .. 1 前景
			var rel := world - cam
			var depth := clampf(0.5 + rel.y / (2.0 * depth_span), 0.0, 1.0)
			depth = depth * depth * (3.0 - 2.0 * depth)
			slot.depth = depth
			var fy := lerpf(PARALLAX_Y_FAR, PARALLAX_Y_NEAR, depth)
			var fx := lerpf(PARALLAX_X_FAR, PARALLAX_X_NEAR, depth)
			var lift := lerpf(LIFT_FAR, LIFT_NEAR, depth)
			# 屏幕位置 = world + (world - cam) * f：前景排随镜头移动的幅度更大。
			var disp := world + Vector2(rel.x * fx, rel.y * fy)
			slot.factor = 1.0 + fy
			var ph: float = slot.phase
			disp += Vector2(sin(_time * 0.55 + ph) * 2.2, sin(_time * 0.8 + ph * 1.7) * 1.4)
			disp.y -= lift

			# --- 轻量 CPU 踩压：只压脚下和紧贴前方（dy > -10）
			var target := 0.0
			var base_y: float = slot.base_y
			var bx := int(floor(world.x / BUCKET))
			var by := int(floor(base_y / BUCKET))
			for ox in range(-1, 2):
				for oy in range(-1, 2):
					var bk: int = ((bx + ox + 4096) << 14) | ((by + oy + 4096) & 0x3FFF)
					if not _press_buckets.has(bk):
						continue
					for di in _press_buckets[bk]:
						var d: Vector4 = last_dents[di]
						var dy := base_y - d.y
						if dy <= BEHIND_LIMIT:
							continue
						var dx := world.x - d.x
						var rad := d.z * 1.35 + 56.0
						var nd := sqrt(dx * dx + dy * dy * 0.7) / rad
						if nd >= 1.0:
							continue
						var t := 1.0 - nd
						var behind_fade := smoothstep(BEHIND_LIMIT, BEHIND_LIMIT + 14.0, dy)
						var amt := clampf(t * (0.55 + 0.45 * t) * d.w / 2.2, 0.0, 1.0) * behind_fade
						target = maxf(target, amt)
			var press: float = lerpf(float(slot.press), target, k)
			if absf(press - target) < 0.002:
				press = target
			slot.press = press

			var s0: float = float(slot.scale0) * PUFF_SCALE * lerpf(0.94, 1.08, depth)
			var sx := s0 * (1.0 - PRESS_SHRINK_X * press)
			var sy := s0 * PUFF_Y_RATIO * (1.0 - PRESS_SHRINK_Y * press)
			var sink := PRESS_SINK * press
			# 贴图底边对齐到排 base_y（display 是排锚点）。
			# 云团底边（贴图 TEX_BASE_Y 行）对齐到锚点；压扁时绕底边收缩。
			var base_disp_y := disp.y + sink
			var pos := Vector2(disp.x, base_disp_y - (TEX_BASE_Y - float(TEX_H) * 0.5) * sy)

			# 排间色阶：后排略暗略偏冷（柔和景深），前排略亮。
			var shade := lerpf(0.86, 1.0, depth) * (1.0 - PRESS_DARKEN * press)
			var tint := Color(_cloud_tint.r * shade, _cloud_tint.g * shade, _cloud_tint.b * minf(shade * lerpf(1.03, 1.0, depth), 1.0), 1.0 - PRESS_FADE * press)

			var back: Sprite2D = slot.back
			if not back.visible:
				back.visible = true
			if back.position != pos:
				back.position = pos
			var scl := Vector2(sx, sy)
			if back.scale != scl:
				back.scale = scl
			if back.modulate != tint:
				back.modulate = tint
			_visible_count += 1

			# --- 前景遮挡：云片是否在某个单位前面，且横向与该单位下半身区域重叠
			var front: Sprite2D = slot.front
			var want_front := false
			for ui in last_unit_count:
				var u: Vector4 = last_units[ui]
				if base_y <= u.y + 1.0:
					continue
				if base_y - lift - float(TEX_H) * s0 > u.y + u.z * 1.8:
					continue
				if absf(world.x - u.x) > float(TEX_W) * s0 * 0.5 + u.z * 1.85 + 20.0:
					continue
				want_front = true
				break
			if want_front:
				if not front.visible:
					front.visible = true
				if front.position != pos:
					front.position = pos
				if front.scale != scl:
					front.scale = scl
				if front.modulate != tint:
					front.modulate = tint
				var fm: ShaderMaterial = slot.fmat
				if _units_dirty or not slot.front_units_synced:
					fm.set_shader_parameter("units", last_units)
					fm.set_shader_parameter("unit_count", last_unit_count)
					slot.front_units_synced = true
				# 与同排相邻云片的横向分界（取中点），避免重叠区域二次混合。
				fm.set_shader_parameter("span_x0", _neighbor_mid(row, col, -1, world.x))
				fm.set_shader_parameter("span_x1", _neighbor_mid(row, col, 1, world.x))
				if slot.front_base != base_disp_y:
					fm.set_shader_parameter("cloud_base_y", base_disp_y)
					slot.front_base = base_disp_y
				_front_count += 1
			elif front.visible:
				front.visible = false
				slot.front_units_synced = false

	# 回收离开视口的格子
	var gone: Array = []
	for key in _active.keys():
		if not seen.has(key):
			gone.append(key)
	for key in gone:
		var idx: int = _active[key]
		_active.erase(key)
		var slot: PuffSlot = _slots[idx]
		(slot.back as Sprite2D).visible = false
		(slot.front as Sprite2D).visible = false
		_free_slots.append(idx)


func _neighbor_mid(row: int, col: int, dir: int, wx: float) -> float:
	var ncol := col + dir
	var stagger := 0.5 * COL_SPACING if (row & 1) == 1 else 0.0
	var nx := float(ncol) * COL_SPACING + stagger + (_hash01(row, ncol, 1) - 0.5) * COL_SPACING * 0.36
	# 邻格的显示位置与本格视差几乎一致（同一排），直接用世界 x 的中点近似；
	# 视差只做整体平移 + 以镜头为中心的缩放，分界随之等比，误差可忽略。
	var cam := _last_cam
	var mid := (wx + nx) * 0.5
	var depth_rel_x := mid - cam.x
	var d := clampf(0.5 + ((float(row) * ROW_SPACING) - cam.y) / (2.0 * maxf(_view_half_y(), 1.0)), 0.0, 1.0)
	d = d * d * (3.0 - 2.0 * d)
	return mid + depth_rel_x * lerpf(PARALLAX_X_FAR, PARALLAX_X_NEAR, d)


func _view_half_y() -> float:
	return _last_view.y * 0.5 + VIEW_MARGIN * 0.5


func _build_press_buckets() -> void:
	_press_buckets.clear()
	for i in last_dent_count:
		var d: Vector4 = last_dents[i]
		if d.z <= 0.0 or d.w <= 0.0:
			continue
		var reach := d.z * 1.35 + 56.0
		var x0 := int(floor((d.x - reach) / BUCKET))
		var x1 := int(floor((d.x + reach) / BUCKET))
		# 云片在单位身后 BEHIND_LIMIT 以内不压；前方最多到 reach*1.3
		var y0 := int(floor((d.y + BEHIND_LIMIT - 4.0) / BUCKET))
		var y1 := int(floor((d.y + reach * 1.3) / BUCKET))
		for bx in range(x0, x1 + 1):
			for by in range(y0, y1 + 1):
				var bk: int = ((bx + 4096) << 14) | ((by + 4096) & 0x3FFF)
				if not _press_buckets.has(bk):
					_press_buckets[bk] = []
				(_press_buckets[bk] as Array).append(i)


# ---------------------------------------------------------------- 踩压源 / 单位

func _update_trails(delta: float) -> void:
	if _trails.is_empty():
		return
	var kept: Array = []
	for t in _trails:
		t["age"] = float(t["age"]) + delta
		if float(t["age"]) < float(t["life"]):
			kept.append(t)
	_trails = kept


func _trail_strength(t: Dictionary) -> float:
	var life := maxf(float(t["life"]), 0.001)
	var u := clampf(1.0 - float(t["age"]) / life, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _emit_trail(pos: Vector2, radius: float, depth: float, life: float = TRAIL_LIFE) -> void:
	if _trails.size() >= MAX_DENTS:
		_trails.pop_front()
	_trails.append({
		"pos": pos,
		"radius": radius,
		"depth": depth,
		"age": 0.0,
		"life": life,
	})


func _collect_dents() -> void:
	var arr := PackedVector4Array()
	arr.resize(MAX_DENTS)
	var count := 0

	if player != null and is_instance_valid(player) and player.is_alive():
		var pr := player.get_body_radius() if player.has_method("get_body_radius") else 30.0
		var ppos := player.global_position
		arr[count] = Vector4(ppos.x, ppos.y, pr * 1.85, PLAYER_DEPTH)
		count += 1
		if _last_player_pos != Vector2.INF:
			var step := pr * TRAIL_STEP_FRAC
			var dist := ppos.distance_to(_last_player_pos)
			if dist >= step:
				var n := mini(6, int(dist / maxf(step, 1.0)))
				for i in n:
					var t := float(i + 1) / float(n + 1)
					var sample: Vector2 = _last_player_pos.lerp(ppos, t)
					_emit_trail(sample, pr * 1.05, PLAYER_DEPTH * 0.85, TRAIL_LIFE)
				_last_player_pos = ppos
		else:
			_last_player_pos = ppos
	else:
		_last_player_pos = Vector2.INF

	var live_enemy_ids: Dictionary = {}
	if enemies_provider.is_valid():
		var enemies: Array = enemies_provider.call()
		for e in enemies:
			if e == null or not is_instance_valid(e) or not (e is Enemy):
				continue
			var en := e as Enemy
			if not en.is_alive():
				continue
			var eid := en.get_instance_id()
			live_enemy_ids[eid] = true
			var er := maxf(en.radius, 12.0)
			var epos := en.global_position
			var depth := ENEMY_DEPTH * clampf(er / 18.0, 0.75, 1.45)
			if count < MAX_DENTS:
				arr[count] = Vector4(epos.x, epos.y, er * 1.25, depth)
				count += 1
			if _last_enemy_pos.has(eid):
				var prev: Vector2 = _last_enemy_pos[eid]
				if epos.distance_to(prev) >= er * TRAIL_STEP_FRAC:
					_emit_trail(prev, er * 0.85, depth * 0.55, TRAIL_LIFE * 0.7)
					_last_enemy_pos[eid] = epos
			else:
				_last_enemy_pos[eid] = epos
	var drop_ids: Array = []
	for eid in _last_enemy_pos.keys():
		if not live_enemy_ids.has(eid):
			drop_ids.append(eid)
	for eid in drop_ids:
		_last_enemy_pos.erase(eid)

	if turrets_provider.is_valid():
		for t in turrets_provider.call():
			if t == null or not is_instance_valid(t) or not (t is Node2D):
				continue
			var tp := (t as Node2D).global_position
			if count < MAX_DENTS:
				arr[count] = Vector4(tp.x, tp.y, CampLayout.TURRET_RADIUS * 1.25, TURRET_DEPTH)
				count += 1

	if (not sandbox_mode) and camp_layout != null and is_instance_valid(camp_layout):
		var bar := camp_layout.bar_center
		var bar_r := maxf(camp_layout.bar_radius * 0.42, 48.0)
		if count < MAX_DENTS:
			arr[count] = Vector4(bar.x, bar.y, bar_r, CAMP_DEPTH)
			count += 1
		var chest := camp_layout.chest_position()
		if count < MAX_DENTS:
			arr[count] = Vector4(chest.x, chest.y, CampLayout.CHEST_RADIUS * 1.2, CAMP_DEPTH * 0.85)
			count += 1

	for t in _trails:
		if count >= MAX_DENTS:
			break
		var s := _trail_strength(t)
		if s <= 0.01:
			continue
		var tp2: Vector2 = t["pos"]
		arr[count] = Vector4(tp2.x, tp2.y, float(t["radius"]), float(t["depth"]) * s)
		count += 1

	last_dent_count = count
	last_dents = arr


func _collect_units() -> void:
	var arr := PackedVector4Array()
	arr.resize(MAX_UNITS)
	var count := 0

	if player != null and is_instance_valid(player) and player.is_alive():
		var pr := player.get_body_radius() if player.has_method("get_body_radius") else 30.0
		arr[count] = Vector4(player.global_position.x, player.global_position.y, pr, 78.0)
		count += 1

	if enemies_provider.is_valid():
		for e in enemies_provider.call():
			if count >= MAX_UNITS:
				break
			if e == null or not is_instance_valid(e) or not (e is Enemy):
				continue
			var en := e as Enemy
			if not en.is_alive():
				continue
			var er := maxf(en.radius, 12.0)
			arr[count] = Vector4(en.global_position.x, en.global_position.y, er, er * 2.4)
			count += 1

	if turrets_provider.is_valid():
		for t in turrets_provider.call():
			if count >= MAX_UNITS:
				break
			if t == null or not is_instance_valid(t) or not (t is Node2D):
				continue
			var tp := (t as Node2D).global_position
			arr[count] = Vector4(tp.x, tp.y, CampLayout.TURRET_RADIUS, 46.0)
			count += 1

	if (not sandbox_mode) and camp_layout != null and is_instance_valid(camp_layout):
		if count < MAX_UNITS:
			var bar := camp_layout.bar_center
			arr[count] = Vector4(bar.x, bar.y, 70.0, 42.0)
			count += 1
		if count < MAX_UNITS:
			var chest := camp_layout.chest_position()
			arr[count] = Vector4(chest.x, chest.y, CampLayout.CHEST_RADIUS, 40.0)
			count += 1

	last_unit_count = count
	last_units = arr
	if _front_mask_mat:
		_front_mask_mat.set_shader_parameter("units", arr)
		_front_mask_mat.set_shader_parameter("unit_count", count)


func _palette(phase: float) -> Color:
	var day_t := Color(1.0, 1.0, 1.0)
	var prep_t := Color(1.0, 0.90, 0.82)
	var night_t := Color(0.50, 0.55, 0.78)
	if phase < 1.0:
		return day_t.lerp(prep_t, clampf(phase, 0.0, 1.0))
	return prep_t.lerp(night_t, clampf(phase - 1.0, 0.0, 1.0))


func _update_phase_palette(delta: float) -> void:
	var target := 0.0
	if sandbox_mode or day_night == null:
		target = 0.0
	else:
		match day_night.phase:
			DayNightCycle.Phase.DAY:
				target = 0.0
			DayNightCycle.Phase.PREP:
				target = 1.0
			DayNightCycle.Phase.NIGHT, DayNightCycle.Phase.DEFEAT:
				target = 2.0
			DayNightCycle.Phase.VICTORY:
				target = 0.35
			_:
				target = 0.0
	_phase_blend = move_toward(_phase_blend, target, 2.8 * maxf(delta, 0.0))
	if _floor_mat:
		_floor_mat.set_shader_parameter("phase_blend", _phase_blend)
	_cloud_tint = _palette(_phase_blend)
