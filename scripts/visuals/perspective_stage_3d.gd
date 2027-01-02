extends CanvasLayer
class_name PerspectiveStage3D

## Don't Starve style true 3D perspective stage over the 2D gameplay simulation.
## - Gameplay (movement, collisions, AI, bullets, saves, tests) stays 2D in CombatRun.
## - This CanvasLayer renders the entire scene with a real perspective Camera3D:
##   tiled 3D ground, converging camp grid/fence/bar/chest, upright billboards for
##   the live CatVisual, enemies, turrets, pickups, bottles, bullets, and dense
##   soft-edge 3D ground clouds that the cat genuinely walks behind and in front of.

const WORLD_SCALE := 0.01 ## 100 2D px = 1.0 3D unit
const PAPER_COLOR := Color("ffffff")
## v5 paper ground is always used (cloud_effect_enabled=false); the simulated 3D
## cloud sea stays off. The subtle cloud tile texture follows palette cloud_opacity.
const CAMERA_FOV := 48.0
const CAMERA_PITCH_DEG := 43.0
const CAMERA_DISTANCE := 13.4
const CAMERA_FOLLOW_SPEED := 14.0

const TILE_WORLD_SIZE := 460.0
const GROUND_SIZE := 56.0 ## 5600 px square, snapped every tile

## 3D cloud grid spacing (world px). Dense, soft, low-profile ground clouds.
## Row spacing doubled (46 -> 90) to halve on-screen cloud layers; each ridge body is extended downward to stay seamless.
const CLOUD_ROW_SPACING := 90.0
const CLOUD_COL_SPACING := 684.0 ## 380 * 1.8: wider columns for horizontally stretched ridges
const CLOUD_PUFF_SCALE := 1.35
## Horizontal stretch of each ridge (1.8x) so crests become wide, relaxed cotton lumps instead of dense small folds.
const CLOUD_X_STRETCH := 1.8
const CLOUD_Y_RATIO := 2.0
const CLOUD_TEX_W := 512.0
const CLOUD_TEX_H := 124.0
const CLOUD_TEX_BASE_Y := 70.0
const RIDGE_CROP_TOP := 114
## Extra solid cloud belly below the base (texture px) so doubled row spacing stays seamless.
const RIDGE_BODY_EXTEND := 50.0
## Baked ridge texture resolution scale (0.5 = half width and height); sprite pixel_size compensates.
const CLOUD_TEX_RES_SCALE := 0.5
## Downward shift of cloud billboards in texture px (0 = no shift).
const CLOUD_LOWER_PX := 0.0
## Crest height multiplier: lowers cloud tops to about the cat's lower legs while bodies still overlap.
const CLOUD_CREST_MUL := 0.80
## While clouds are on, the cloud-sea base plane and every ridge sink together by
## this many 3D units, so ridge tops only reach the cat's knees (~20% of its height).
const CLOUD_SEA_SINK := 0.66
const CLOUD_BEHIND_LIMIT := -10.0
const CLOUD_PRESS_SINK := 0.16
const CLOUD_PRESS_SHRINK_Y := 0.30
const CLOUD_PRESS_SHRINK_X := 0.16
const CLOUD_PRESS_RESPONSE := 9.0
const CLOUD_BUCKET := 160.0

## Cat mirror SubViewport size (px).
const CAT_VP_W := 220
const CAT_VP_H := 260
const CAT_VP_ORIGIN := Vector2(110.0, 174.0)

var player: Player
var cloud_ground: CloudGround
var camp_layout: CampLayout
var turret_system: TurretSystem
var day_night: DayNightCycle
var entities_node: Node2D
var bullets_node: Node2D
var ground_layer: Node2D
var loot_layer: Node2D
var bottle_layer: Node2D
var camera_2d: Camera2D
var sandbox_mode: bool = false

var cloud_effect_enabled: bool = false

var _container: TextureRect
var _viewport: SubViewport
var _quality_cb: Callable
var _quality_scale_3d: float = 1.0
var _quality_max_3d_long_edge: int = 1280
var _quality_max_blood_decals: int = 48
var _quality_cloud_detail: int = 2
var _prev_enemy_idx: int = 0
var _prev_pickup_idx: int = 0
var _prev_bullet_idx: int = 0
var _flash_active_count: int = 0
var _dead_scanned_frame: int = -1
var _world_root: Node3D
var _camera_3d: Camera3D
var _world_env: WorldEnvironment
var _env: Environment

var _ground_mesh: MeshInstance3D
var _ground_mat: StandardMaterial3D
var _ground_fx_mesh: GroundFxMesh3D
var _bomb_explosion_3d: BombExplosion3D
var _shockwave_3d: Shockwave3D
var _floor_tex_3d: Texture2D
## 模拟云关闭时铺在地面上的 4 张四方连续云彩贴图（同边缘，按格子哈希随机混铺）。
var _cloud_tile_mat: ShaderMaterial
var _palette_cb: Callable = Callable()

const CLOUD_TILE_PATHS := [
	"res://assets/ground/cloud_ground_var0.png",
	"res://assets/ground/cloud_ground_var1.png",
	"res://assets/ground/cloud_ground_var2.png",
	"res://assets/ground/cloud_ground_var3.png",
]
## 一张贴图覆盖的世界像素宽度。
const CLOUD_TILE_WORLD_SIZE := 1600.0
var _last_ground_on: int = -1
var _camp_root: Node3D
var _camp_lines_mesh: MeshInstance3D
var _camp_fence_posts: Node3D
var _bar_mesh: MeshInstance3D
var _chest_mesh: MeshInstance3D
var _bar_bottles: Array[Node3D] = []
var _last_camp_sig: String = ""

## Cat mirror SubViewport -> upright Sprite3D billboard
var _cat_vp: SubViewport
var _cat_mirror: CatVisual
var _player_sprite: Sprite3D
var _player_shadow: MeshInstance3D
var _player_hp_bg: MeshInstance3D
var _player_hp_fill: MeshInstance3D

## Pooled 3D clouds
var _cloud_root: Node3D
var _cloud_slots: Array[CloudSlot3D] = []
var _cloud_free: Array[int] = []
var _cloud_active: Dictionary = {}
var _cloud_textures: Array[Texture2D] = []
var _press_buckets: Dictionary = {}
var _visible_cloud_count: int = 0
var _cloud_time: float = 0.0

## Pooled dynamic entity billboards
var _entity_root: Node3D
var _enemy_pool: Array[EnemyVis3D] = []
var _mm_enemy_hp_bg: MultiMeshInstance3D
var _mm_enemy_hp_fill: MultiMeshInstance3D
const ENEMY_HP_BAR_MAX_INSTANCES := 192
var _turret_pool: Array[Sprite3D] = []
var _pickup_pool: Array[Sprite3D] = []
var _bullet_pool: Array[BulletVis3D] = []
var _turret_preview_ring: MeshInstance3D
var _turret_preview_mat: StandardMaterial3D

## Shared cached procedural textures (baked once per process)
static var _tex_enemy: Texture2D
static var _tex_turret: Texture2D
static var _tex_pickup: Texture2D
static var _tex_xp_gem: Texture2D
static var _tex_xp_gem_elite: Texture2D
static var _tex_loot: Texture2D
static var _tex_bottle: Texture2D
static var _tex_bullet: Texture2D
static var _ridge_day_textures: Array[Texture2D] = []
static var _ridge_night_textures: Array[Texture2D] = []
const RIDGE_VARIANTS := 4

var _cam_world: Vector2 = Vector2.ZERO
var _cam_initialized: bool = false
var _last_update_usec: int = 0
var _current_tint: Color = Color.WHITE


class CloudSlot3D:
	var sprite: Sprite3D
	var key: int = -1
	var row: int = 0
	var col: int = 0
	var world: Vector2 = Vector2.ZERO
	var base_y: float = 0.0
	var press: float = 0.0
	var variant: int = 0
	var phase: float = 0.0
	var scale0: float = 1.0


class _VisualTransformProxy:
	var visible: bool = false
	var global_position: Vector3 = Vector3.ZERO
	var scale: Vector3 = Vector3.ONE
	var rotation: Vector3 = Vector3.ZERO
	var alpha: float = 0.50
	var height_norm: float = 0.0


class EnemyVis3D:
	var sprite: Sprite3D
	var flash_mat: ShaderMaterial
	var shadow: _VisualTransformProxy
	var shadow_mat: StandardMaterial3D = null
	var elite_ring: _VisualTransformProxy
	# hp_bg, hp_fill, shadow & elite_ring consolidated into MultiMeshInstance3D batches
	var bottle: Sprite3D = null
	var last_tex: Texture2D = null
	var last_mod: Color = Color(-1.0, -1.0, -1.0, -1.0)
	var last_flash_amt: float = -1.0
	var last_flash_col: Color = Color(-1.0, -1.0, -1.0, -1.0)
	var last_shadow_alpha: float = -1.0
	var last_invert_init: bool = false


class BulletVis3D:
	var sprite: Sprite3D
	var shadow: MeshInstance3D

const SCREEN_CULL_MARGIN_PX := 80.0
const CAT_VP_UPDATE_INTERVAL := 1.0 / 30.0
const ENEMY_SHADOW_MAX_INSTANCES := 160
const ENEMY_ELITE_RING_MAX_INSTANCES := 64
const BULLET_SHADOW_MAX_INSTANCES := 128

var _mm_enemy_shadow: MultiMeshInstance3D = null
var _mm_enemy_elite_ring: MultiMeshInstance3D = null
var _mm_bullet_shadow: MultiMeshInstance3D = null
const ENEMY_BATCH_THRESHOLD := 12
const ENEMY_BATCH_MAX_INSTANCES := 160
const ENEMY_FLASH_SPRITE_CAP := 8
var _mm_enemy_sprite_mesh: QuadMesh = null
var _mm_enemy_batches: Dictionary = {} # Texture2D -> MultiMeshInstance3D
var _mm_enemy_counts: Dictionary = {} # Texture2D -> int
var _vis_enemies_buf: Array[Enemy] = []
var _cat_vp_accum: float = 0.0
var _cull_valid: bool = false
var _cull_min_x: float = -99999.0
var _cull_max_x: float = 99999.0
var _cull_min_z: float = -99999.0
var _cull_max_z: float = 99999.0
var last_culled_enemies: int = 0
var last_culled_bullets: int = 0
var last_culled_fx: int = 0


func _ready() -> void:
	name = "PerspectiveStage3D"
	layer = 1
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_shared_textures()
	_build_viewport()
	_build_camera_and_env()
	_build_ground()
	_build_camp_nodes()
	_build_cat_mirror()
	_build_dynamic_roots()
	_ensure_shard_pool()
	_quality_cb = _apply_quality_profile
	GameSettings.connect_quality_changed(_quality_cb)
	_apply_quality_profile()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_sync_viewport_size):
		vp.size_changed.connect(_sync_viewport_size)
	_sync_viewport_size()


func setup(
	p_player: Player,
	p_cloud_ground: CloudGround,
	p_camp: CampLayout,
	p_turrets: TurretSystem,
	p_day_night: DayNightCycle,
	p_entities: Node2D,
	p_bullets: Node2D,
	p_ground_layer: Node2D,
	p_loot_layer: Node2D,
	p_bottle_layer: Node2D,
	p_camera_2d: Camera2D,
	p_sandbox: bool = false
) -> void:
	player = p_player
	cloud_ground = p_cloud_ground
	camp_layout = p_camp
	turret_system = p_turrets
	day_night = p_day_night
	entities_node = p_entities
	bullets_node = p_bullets
	ground_layer = p_ground_layer
	loot_layer = p_loot_layer
	bottle_layer = p_bottle_layer
	camera_2d = p_camera_2d
	sandbox_mode = p_sandbox
	if cloud_ground != null:
		_cloud_textures = _ridge_textures_for_blend()
		cloud_effect_enabled = cloud_ground.is_cloud_effect_enabled()
		if _cloud_root != null:
			_cloud_root.visible = cloud_effect_enabled
	if player != null and is_instance_valid(player):
		_cam_world = player.global_position
		_cam_initialized = true
	_sync_camera_transform()
	_rebuild_camp_visuals(true)


func set_cloud_effect_enabled(enabled: bool) -> void:
	cloud_effect_enabled = enabled
	if _cloud_root != null:
		_cloud_root.visible = enabled


func is_cloud_effect_enabled() -> bool:
	return cloud_effect_enabled


func camera_3d() -> Camera3D:
	return _camera_3d


func visible_cloud_count() -> int:
	return _visible_cloud_count


func last_update_usec() -> int:
	return _last_update_usec


func player_sprite_3d() -> Sprite3D:
	return _player_sprite


func ground_fx_mesh() -> GroundFxMesh3D:
	return _ground_fx_mesh


func sync_ground_fx(
	fx_list: Array,
	fx_alpha: float,
	fx_cap: int,
	fx_time: float,
	scorch_marks: Array,
	enemy_hazards: Array,
	lod_level: int = 0
) -> void:
	if _ground_fx_mesh == null or not is_instance_valid(_ground_fx_mesh):
		return
	_ground_fx_mesh.rebuild(fx_list, fx_alpha, fx_cap, fx_time, scorch_marks, enemy_hazards, _cam_world, lod_level)


func clear_ground_fx() -> void:
	if _ground_fx_mesh != null and is_instance_valid(_ground_fx_mesh):
		_ground_fx_mesh.clear_ground_fx()


func bomb_explosion_3d() -> BombExplosion3D:
	return _bomb_explosion_3d


func spawn_bomb_explosion_3d(world_pos: Vector2, scale_mul: float = 1.0, seed_i: int = -1) -> int:
	if _bomb_explosion_3d == null or not is_instance_valid(_bomb_explosion_3d):
		return -1
	return _bomb_explosion_3d.spawn_explosion(world_pos, scale_mul, seed_i)


func clear_bomb_explosions_3d() -> void:
	if _bomb_explosion_3d != null and is_instance_valid(_bomb_explosion_3d):
		_bomb_explosion_3d.clear_all()


func shockwave_3d() -> Shockwave3D:
	return _shockwave_3d


func player_shadow_3d() -> MeshInstance3D:
	return _player_shadow


func enemy_shadow_multimesh() -> MultiMeshInstance3D:
	return _mm_enemy_shadow


func spawn_shockwave_3d(world_pos: Vector2, radius_px: float = 150.0, style: int = 0, seed_i: int = -1) -> int:
	if _shockwave_3d == null or not is_instance_valid(_shockwave_3d):
		return -1
	return _shockwave_3d.spawn_shockwave(world_pos, radius_px, style, seed_i)


func clear_shockwaves_3d() -> void:
	if _shockwave_3d != null and is_instance_valid(_shockwave_3d):
		_shockwave_3d.clear_all()


func active_3d_clouds() -> Array:
	var out: Array = []
	for key in _cloud_active.keys():
		var slot: CloudSlot3D = _cloud_slots[_cloud_active[key]]
		if not slot.sprite.visible:
			continue
		out.append({
			"row": slot.row,
			"col": slot.col,
			"world": slot.world,
			"base_y": slot.base_y,
			"pos_3d": slot.sprite.global_position,
			"press": slot.press,
			"modulate": slot.sprite.modulate,
		})
	return out


func project_world_2d(pos_2d: Vector2, height_y: float = 0.0) -> Vector2:
	if _camera_3d == null:
		return Vector2.ZERO
	return _camera_3d.unproject_position(Vector3(pos_2d.x * WORLD_SCALE, height_y, pos_2d.y * WORLD_SCALE))


func camera_depth_of_world_2d(pos_2d: Vector2, height_y: float = 0.0) -> float:
	if _camera_3d == null:
		return 0.0
	var p := Vector3(pos_2d.x * WORLD_SCALE, height_y, pos_2d.y * WORLD_SCALE)
	var fwd := -_camera_3d.global_transform.basis.z
	return (p - _camera_3d.global_position).dot(fwd)


# ---------------------------------------------------------------- Setup builders

func _build_viewport() -> void:
	_container = TextureRect.new()
	_container.name = "PerspectiveViewportContainer"
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_container.stretch_mode = TextureRect.STRETCH_SCALE
	_container.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)

	_viewport = SubViewport.new()
	_viewport.name = "PerspectiveSubViewport"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.use_debanding = false
	_viewport.positional_shadow_atlas_size = 0
	_viewport.handle_input_locally = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.use_debanding = false
	_viewport.positional_shadow_atlas_size = 0
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.size = Vector2i(720, 1280)
	_container.add_child(_viewport)
	_container.texture = _viewport.get_texture()

	_world_root = Node3D.new()
	_world_root.name = "World3D"
	_viewport.add_child(_world_root)


func _build_camera_and_env() -> void:
	_camera_3d = Camera3D.new()
	_camera_3d.name = "PerspectiveCamera3D"
	_camera_3d.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera_3d.fov = CAMERA_FOV
	_camera_3d.near = 0.25
	_camera_3d.far = 90.0
	_camera_3d.current = true
	_world_root.add_child(_camera_3d)

	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = PAPER_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.95, 0.96, 1.0, 1.0)
	_env.ambient_light_energy = 1.0
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_light_color = PAPER_COLOR
	_env.fog_depth_begin = 22.0
	_env.fog_depth_end = 44.0
	_env.fog_depth_curve = 1.15
	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnv3D"
	_world_env.environment = _env
	_world_root.add_child(_world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "SunLight3D"
	sun.rotation_degrees = Vector3(-54.0, 24.0, 0.0)
	sun.light_energy = 0.85
	sun.shadow_enabled = false
	_world_root.add_child(sun)


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	_ground_mat = StandardMaterial3D.new()
	_ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var tile_units := TILE_WORLD_SIZE * WORLD_SCALE
	var repeats := GROUND_SIZE / tile_units
	_ground_mat.uv1_scale = Vector3(repeats, repeats, 1.0)
	_ground_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if ResourceLoader.exists("res://assets/ground/tile_wild_floor.png"):
		_floor_tex_3d = load("res://assets/ground/tile_wild_floor.png") as Texture2D
		_ground_mat.albedo_texture = _floor_tex_3d
		_ground_mat.albedo_color = Color(0.96, 0.94, 0.90, 1.0)
	else:
		_ground_mat.albedo_color = Color(0.32, 0.44, 0.28, 1.0)
	_ground_mesh = MeshInstance3D.new()
	_ground_mesh.name = "GroundPlane3D"
	_ground_mesh.mesh = plane
	_ground_mesh.material_override = _ground_mat
	_build_cloud_tile_material()
	_ground_mesh.position = Vector3(0.0, 0.0, 0.0)
	_world_root.add_child(_ground_mesh)
	_ground_fx_mesh = GroundFxMesh3D.new()
	_world_root.add_child(_ground_fx_mesh)
	_bomb_explosion_3d = BombExplosion3D.new()
	_world_root.add_child(_bomb_explosion_3d)
	_shockwave_3d = Shockwave3D.new()
	_world_root.add_child(_shockwave_3d)


func _exit_tree() -> void:
	Enemy.suppress_2d_draw = false
	if _palette_cb.is_valid():
		ThemePalette.disconnect_changed(_palette_cb)
	if _quality_cb.is_valid():
		GameSettings.disconnect_quality_changed(_quality_cb)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_sync_viewport_size):
		vp.size_changed.disconnect(_sync_viewport_size)


func _apply_quality_profile(_prof: Variant = null) -> void:
	var prof := GameSettings.get_quality_profile()
	_quality_scale_3d = clampf(float(prof.get("scale_3d", 1.0)), 0.5, 1.0)
	_quality_max_3d_long_edge = maxi(480, int(prof.get("max_3d_long_edge", 1280)))
	var q_id := str(prof.get("id", "high"))
	var prof_decals := maxi(4, int(prof.get("max_blood_decals", 48)))
	_quality_max_blood_decals = maxi(96, prof_decals) if q_id == "high" else prof_decals
	_quality_cloud_detail = clampi(int(prof.get("cloud_detail", 2)), 0, 2)
	if _cloud_tile_mat != null:
		_cloud_tile_mat.set_shader_parameter("cloud_detail", _quality_cloud_detail)
	_trim_decals_to_cap()
	_sync_viewport_size()


func _trim_decals_to_cap() -> void:
	while _decal_active_count > _quality_max_blood_decals:
		var oldest: DecalSlot = null
		for dc in _decal_pool:
			if dc.active and (oldest == null or dc.born < oldest.born):
				oldest = dc
		if oldest == null:
			break
		oldest.active = false
		_decal_active_count -= 1
		_fx_batches_dirty = true


func _apply_palette_to_ground() -> void:
	## 运行时色板：纸底主色、坐标十字色、淡云透明度。
	var opacity := ThemePalette.get_float("cloud_opacity")
	if cloud_ground != null and is_instance_valid(cloud_ground):
		cloud_ground.cloud_texture_opacity = opacity
	if _cloud_tile_mat == null:
		return
	var paper := ThemePalette.get_color("paper")
	var cross := ThemePalette.get_color("ground_cross")
	_cloud_tile_mat.set_shader_parameter("paper_color", Vector3(paper.r, paper.g, paper.b))
	_cloud_tile_mat.set_shader_parameter("cross_color", Vector3(cross.r, cross.g, cross.b))
	_cloud_tile_mat.set_shader_parameter("cloud_opacity", opacity)
	_cloud_tile_mat.set_shader_parameter("cloud_detail", _quality_cloud_detail)


func _build_cloud_tile_material() -> void:
	var shader := load("res://shaders/cloud_ground_tiles.gdshader") as Shader
	if shader == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for i in CLOUD_TILE_PATHS.size():
		var path: String = CLOUD_TILE_PATHS[i]
		if not ResourceLoader.exists(path):
			return
		mat.set_shader_parameter("tile%d" % i, load(path) as Texture2D)
	mat.set_shader_parameter("tile_world_size", CLOUD_TILE_WORLD_SIZE * WORLD_SCALE)
	mat.set_shader_parameter("cloud_opacity", 0.50)
	_cloud_tile_mat = mat
	_palette_cb = _apply_palette_to_ground
	ThemePalette.connect_changed(_palette_cb)
	_apply_palette_to_ground()


func _build_camp_nodes() -> void:
	_camp_root = Node3D.new()
	_camp_root.name = "Camp3D"
	_world_root.add_child(_camp_root)

	_camp_lines_mesh = MeshInstance3D.new()
	_camp_lines_mesh.name = "CampGroundLines3D"
	_camp_root.add_child(_camp_lines_mesh)

	_camp_fence_posts = Node3D.new()
	_camp_fence_posts.name = "CampFencePosts3D"
	_camp_root.add_child(_camp_fence_posts)

	# Bar counter (upright 3D wooden counter)
	_bar_mesh = MeshInstance3D.new()
	_bar_mesh.name = "BarCounter3D"
	var bar_box := BoxMesh.new()
	bar_box.size = Vector3(
		CampLayout.BAR_COUNTER_SIZE.x * WORLD_SCALE,
		0.56,
		CampLayout.BAR_COUNTER_SIZE.y * WORLD_SCALE
	)
	var bar_mat := StandardMaterial3D.new()
	bar_mat.albedo_color = Color(0.38, 0.22, 0.13, 1.0)
	bar_mat.roughness = 0.85
	_bar_mesh.mesh = bar_box
	_bar_mesh.material_override = bar_mat
	_camp_root.add_child(_bar_mesh)

	# Bar top trim slab
	var bar_top := MeshInstance3D.new()
	var top_box := BoxMesh.new()
	top_box.size = Vector3(
		(CampLayout.BAR_COUNTER_SIZE.x + 12.0) * WORLD_SCALE,
		0.08,
		(CampLayout.BAR_COUNTER_SIZE.y + 12.0) * WORLD_SCALE
	)
	var top_mat := StandardMaterial3D.new()
	top_mat.albedo_color = Color(0.84, 0.64, 0.36, 1.0)
	bar_top.mesh = top_box
	bar_top.material_override = top_mat
	bar_top.position = Vector3(0.0, 0.31, 0.0)
	_bar_mesh.add_child(bar_top)

	# 3 wine bottles standing on top of the bar counter
	_bar_bottles.clear()
	for i in CampLayout.BOTTLE_SLOT_COUNT:
		var holder := Node3D.new()
		var spr := Sprite3D.new()
		spr.texture = _tex_bottle
		spr.pixel_size = WORLD_SCALE * 1.15
		spr.offset = Vector2(0.0, 22.0)
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.shaded = false
		spr.transparent = true
		spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		holder.add_child(spr)
		holder.position = Vector3((float(i) - 1.0) * 0.34, 0.36, 0.0)
		_bar_mesh.add_child(holder)
		_bar_bottles.append(holder)

	# Storage chest (upright 3D box with gold rim)
	_chest_mesh = MeshInstance3D.new()
	_chest_mesh.name = "Chest3D"
	var cbox := BoxMesh.new()
	cbox.size = Vector3(0.68, 0.46, 0.50)
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.46, 0.29, 0.14, 1.0)
	_chest_mesh.mesh = cbox
	_chest_mesh.material_override = cmat
	var latch := MeshInstance3D.new()
	var lbox := BoxMesh.new()
	lbox.size = Vector3(0.72, 0.09, 0.54)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.92, 0.76, 0.34, 1.0)
	latch.mesh = lbox
	latch.material_override = lmat
	latch.position = Vector3(0.0, 0.12, 0.0)
	_chest_mesh.add_child(latch)
	_camp_root.add_child(_chest_mesh)


func _build_cat_mirror() -> void:
	_cat_vp = SubViewport.new()
	_cat_vp.name = "CatMirrorViewport"
	_cat_vp.size = Vector2i(CAT_VP_W, CAT_VP_H)
	_cat_vp.transparent_bg = true
	_cat_vp.handle_input_locally = false
	_cat_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_cat_vp)

	_cat_mirror = CatVisual.new()
	_cat_mirror.name = "CatVisualMirror"
	_cat_mirror.position = CAT_VP_ORIGIN
	_cat_vp.add_child(_cat_mirror)

	_player_sprite = Sprite3D.new()
	_player_sprite.name = "PlayerCat3D"
	_player_sprite.texture = _cat_vp.get_texture()
	_player_sprite.pixel_size = WORLD_SCALE
	# Align CatVisual FOOT_Y (38 px below origin) precisely to y = 0.0 in 3D.
	var foot_from_top := CAT_VP_ORIGIN.y + CatVisual.FOOT_Y
	var foot_from_bottom := float(CAT_VP_H) - foot_from_top
	_player_sprite.offset = Vector2(0.0, float(CAT_VP_H) * 0.5 - foot_from_bottom)
	_player_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_player_sprite.shaded = false
	_player_sprite.transparent = true
	_player_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_player_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_world_root.add_child(_player_sprite)

	_player_shadow = _make_shadow_disc(0.62)
	_world_root.add_child(_player_shadow)


func _build_dynamic_roots() -> void:
	_cloud_root = Node3D.new()
	_cloud_root.name = "Clouds3D"
	_world_root.add_child(_cloud_root)

	_entity_root = Node3D.new()
	_entity_root.name = "Entities3D"
	_world_root.add_child(_entity_root)

	_turret_preview_ring = MeshInstance3D.new()
	_turret_preview_ring.name = "TurretPreview3D"
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(0.70, 0.70)
	_turret_preview_mat = StandardMaterial3D.new()
	_turret_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_turret_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_turret_preview_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_turret_preview_mat.render_priority = -1
	_turret_preview_mat.albedo_color = Color(0.3, 0.95, 0.45, 0.38)
	_turret_preview_ring.mesh = pmesh
	_turret_preview_ring.material_override = _turret_preview_mat
	_turret_preview_ring.visible = false
	_world_root.add_child(_turret_preview_ring)


# ---------------------------------------------------------------- Per-frame sync

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if not Enemy.suppress_2d_draw:
		Enemy.suppress_2d_draw = true
	_sync_viewport_size()
	_sync_palette()
	var sim_delta := _step_hitstop_and_shake(delta)
	_update_camera(sim_delta)
	_refresh_cull_bounds()
	_sync_ground_snap()
	_rebuild_camp_visuals(false)
	_sync_player(delta)
	_anim_time += sim_delta
	if _bomb_explosion_3d != null and is_instance_valid(_bomb_explosion_3d):
		_bomb_explosion_3d.step(sim_delta)
	if _shockwave_3d != null and is_instance_valid(_shockwave_3d):
		_shockwave_3d.step(sim_delta)
	_ensure_death_watch_container()
	_sync_enemies(sim_delta)
	_step_death_fx(sim_delta)
	_sync_turrets()
	_sync_pickups_and_drops()
	_sync_bullets()
	_anim_frame += 1
	if cloud_effect_enabled:
		_cloud_time += delta
		_sync_clouds(delta)
	_last_update_usec = Time.get_ticks_usec() - t0


func _sync_viewport_size() -> void:
	var root_vp := get_viewport()
	if root_vp == null or _viewport == null:
		return
	var sz := root_vp.get_visible_rect().size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	var tw := sz.x * _quality_scale_3d
	var th := sz.y * _quality_scale_3d
	var long_edge := maxf(tw, th)
	if long_edge > float(_quality_max_3d_long_edge):
		var shrink := float(_quality_max_3d_long_edge) / long_edge
		tw *= shrink
		th *= shrink
	var target := Vector2i(
		maxi(64, int(round(tw))),
		maxi(64, int(round(th)))
	)
	if _viewport.size != target:
		_viewport.size = target
	if _camera_3d != null:
		var aspect := sz.x / sz.y
		var base_aspect := ViewportLayout.BASE_SIZE.x / ViewportLayout.BASE_SIZE.y
		if aspect < base_aspect - 0.001:
			var half_v := atan(tan(deg_to_rad(CAMERA_FOV * 0.5)) * (base_aspect / maxf(0.25, aspect)))
			_camera_3d.fov = clampf(rad_to_deg(half_v * 2.0), CAMERA_FOV, 64.0)
		else:
			_camera_3d.fov = CAMERA_FOV


func _sync_palette() -> void:
	var blend := 0.0
	if cloud_ground != null:
		blend = cloud_ground.phase_blend()
		_current_tint = cloud_ground.cloud_tint()
	else:
		_current_tint = Color.WHITE

	# Ground & sky palette smoothly follow day (0) -> prep/dusk (1) -> night (2)
	var day_sky := Color(0.60, 0.77, 0.93, 1.0)
	var dusk_sky := Color(0.66, 0.48, 0.42, 1.0)
	var night_sky := Color(0.08, 0.11, 0.22, 1.0)
	var day_gnd := Color(0.95, 0.93, 0.89, 1.0)
	var dusk_gnd := Color(0.86, 0.70, 0.58, 1.0)
	var night_gnd := Color(0.32, 0.37, 0.54, 1.0)

	var sky: Color
	var gnd: Color
	if blend <= 1.0:
		sky = day_sky.lerp(dusk_sky, blend)
		gnd = day_gnd.lerp(dusk_gnd, blend)
	else:
		var k := clampf(blend - 1.0, 0.0, 1.0)
		sky = dusk_sky.lerp(night_sky, k)
		gnd = dusk_gnd.lerp(night_gnd, k)

	var sea_on := cloud_effect_enabled
	if _env != null:
		if sea_on:
			_env.background_color = sky
			_env.fog_light_color = sky.lerp(_current_tint, 0.35)
		else:
			_env.background_color = ThemePalette.get_color("paper")
			_env.fog_light_color = ThemePalette.get_color("paper")
	if _ground_mat != null:
		if sea_on:
			var day_sea := Color(0.725, 0.824, 0.949, 1.0)
			var dusk_sea := Color(0.66, 0.56, 0.74, 1.0)
			var night_sea := Color(0.227, 0.282, 0.471, 1.0)
			var sea: Color
			if blend <= 1.0:
				sea = day_sea.lerp(dusk_sea, blend)
			else:
				sea = dusk_sea.lerp(night_sea, clampf(blend - 1.0, 0.0, 1.0))
			if _last_ground_on != 1:
				_ground_mesh.material_override = _ground_mat
				_ground_mat.albedo_texture = null
				# Cloud ridges are camera-facing billboards whose lower belly dips below the
				# cloud-sea base plane; if the plane writes depth it slices them along a
				# straight screen line near the bottom. The plane is only a backdrop colour,
				# so let the ridges draw over it.
				_ground_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
				# Draw the backdrop plane strictly before every cloud ridge (render_priority 0)
				# because DEPTH_DRAW_DISABLED puts it in the transparent pass where origin Z sorting
				# would otherwise paint it over every cloud row behind the snapped plane origin.
				_ground_mat.render_priority = -10
				_last_ground_on = 1
			_ground_mat.albedo_color = sea
		else:
			if _last_ground_on != 0:
				if _cloud_tile_mat != null:
					_ground_mesh.material_override = _cloud_tile_mat
				else:
					_ground_mat.albedo_texture = _floor_tex_3d
				_ground_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
				_ground_mat.render_priority = 0
				_last_ground_on = 0
			if _cloud_tile_mat != null:
				if cloud_ground != null:
					_cloud_tile_mat.set_shader_parameter("cloud_opacity", cloud_ground.cloud_texture_opacity)
			else:
				_ground_mat.albedo_color = gnd


func _update_camera(delta: float) -> void:
	var target := _cam_world
	if camera_2d != null and is_instance_valid(camera_2d):
		target = camera_2d.get_screen_center_position()
	elif player != null and is_instance_valid(player):
		target = player.global_position
	if not _cam_initialized:
		_cam_world = target
		_cam_initialized = true
	else:
		var k := clampf(delta * CAMERA_FOLLOW_SPEED, 0.0, 1.0)
		_cam_world = _cam_world.lerp(target, maxf(k, 0.35))
	_sync_camera_transform()


func _sync_camera_transform() -> void:
	if _camera_3d == null:
		return
	var target_3d := Vector3(_cam_world.x * WORLD_SCALE, 0.0, _cam_world.y * WORLD_SCALE) + _shake_offset_3d + _cam_kick_offset_3d
	var pitch := deg_to_rad(CAMERA_PITCH_DEG)
	var offset := Vector3(0.0, sin(pitch) * CAMERA_DISTANCE, cos(pitch) * CAMERA_DISTANCE)
	_camera_3d.global_position = target_3d + offset
	_camera_3d.look_at(target_3d, Vector3.UP)


func _refresh_cull_bounds() -> void:
	_cull_valid = false
	if _camera_3d == null or _viewport == null:
		return
	var vs := Vector2(_viewport.size)
	if vs.x <= 1.0 or vs.y <= 1.0:
		return
	var root_vp := get_viewport()
	var scale_x := vs.x / maxf(1.0, root_vp.get_visible_rect().size.x) if root_vp != null else 1.0
	var scale_y := vs.y / maxf(1.0, root_vp.get_visible_rect().size.y) if root_vp != null else 1.0
	var mx := SCREEN_CULL_MARGIN_PX * maxf(0.5, scale_x)
	var my := SCREEN_CULL_MARGIN_PX * maxf(0.5, scale_y)
	var corners := [
		Vector2(-mx, -my),
		Vector2(vs.x + mx, -my),
		Vector2(vs.x + mx, vs.y + my),
		Vector2(-mx, vs.y + my),
	]
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var hit_any := false
	for c in corners:
		var ro := _camera_3d.project_ray_origin(c)
		var rd := _camera_3d.project_ray_normal(c)
		if absf(rd.y) < 0.0001:
			continue
		var t := -ro.y / rd.y
		if t <= 0.0:
			continue
		var p := ro + rd * t
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.z)
		max_z = maxf(max_z, p.z)
		hit_any = true
	if hit_any:
		# Pad slightly in world units for sprite height / large radii
		_cull_min_x = min_x - 2.0
		_cull_max_x = max_x + 2.0
		_cull_min_z = min_z - 2.5
		_cull_max_z = max_z + 2.0
		_cull_valid = true


func _is_pos_3d_visible_fast(x: float, z: float, pad_units: float = 0.0) -> bool:
	if not _cull_valid:
		return true
	return x >= _cull_min_x - pad_units and x <= _cull_max_x + pad_units and z >= _cull_min_z - pad_units and z <= _cull_max_z + pad_units


func is_world_pos_visible(world_pos: Vector2, margin_px: float = SCREEN_CULL_MARGIN_PX) -> bool:
	if not _cull_valid:
		return true
	var extra := maxf(0.0, (margin_px - SCREEN_CULL_MARGIN_PX) * WORLD_SCALE)
	return _is_pos_3d_visible_fast(world_pos.x * WORLD_SCALE, world_pos.y * WORLD_SCALE, extra)


func _cloud_sea_sink() -> float:
	return CLOUD_SEA_SINK if cloud_effect_enabled else 0.0


func _sync_ground_snap() -> void:
	if _ground_mesh == null:
		return
	var step := TILE_WORLD_SIZE * WORLD_SCALE
	var gx := floorf((_cam_world.x * WORLD_SCALE) / step) * step
	var gz := floorf((_cam_world.y * WORLD_SCALE) / step) * step
	_ground_mesh.position = Vector3(gx, -_cloud_sea_sink(), gz)
	# Camp ground markings sit above the sunken cloud-sea base, so hide them while
	# clouds are on (dense clouds covered them anyway); restore them on grass.
	if _camp_lines_mesh != null:
		_camp_lines_mesh.visible = not cloud_effect_enabled


func _rebuild_camp_visuals(force: bool) -> void:
	var show_camp := camp_layout != null and is_instance_valid(camp_layout) and camp_layout.visible and not sandbox_mode
	_camp_root.visible = show_camp
	if not show_camp:
		return
	var bc := camp_layout.bar_center
	var br := camp_layout.bar_radius
	var fh := camp_layout.fence_half
	var restrict := camp_layout.is_fence_restricting()
	var draw_f := camp_layout.draw_fence
	var bottles := int(camp_layout.get("_bottles"))
	var sig := "%s|%s|%s|%s|%s|%d" % [bc, br, fh, restrict, draw_f, bottles]
	if not force and sig == _last_camp_sig:
		return
	_last_camp_sig = sig

	# Position 3D bar counter & chest
	_bar_mesh.position = Vector3(bc.x * WORLD_SCALE, 0.28, bc.y * WORLD_SCALE)
	var ch := camp_layout.chest_position()
	_chest_mesh.position = Vector3(ch.x * WORLD_SCALE, 0.23, ch.y * WORLD_SCALE)
	for i in _bar_bottles.size():
		_bar_bottles[i].visible = i < bottles

	# Ground markings (fence rect + converging grid lines + bar zone circle) on y = 0.015
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := 0.018
	if draw_f:
		var r := camp_layout.fence_rect()
		var x0 := r.position.x * WORLD_SCALE
		var x1 := (r.position.x + r.size.x) * WORLD_SCALE
		var z0 := r.position.y * WORLD_SCALE
		var z1 := (r.position.y + r.size.y) * WORLD_SCALE
		var line_col := Color(0.92, 0.58, 0.30, 0.92) if restrict else Color(0.68, 0.58, 0.38, 0.72)
		var grid_col := line_col.darkened(0.12)
		grid_col.a = 0.42
		# Outer fence ground border
		_add_ground_strip(st, Vector3(x0, y, z0), Vector3(x1, y, z0), 0.06, line_col)
		_add_ground_strip(st, Vector3(x0, y, z1), Vector3(x1, y, z1), 0.06, line_col)
		_add_ground_strip(st, Vector3(x0, y, z0), Vector3(x0, y, z1), 0.06, line_col)
		_add_ground_strip(st, Vector3(x1, y, z0), Vector3(x1, y, z1), 0.06, line_col)
		# Converging longitudinal & transverse camp grid lines
		var step := 68.0 * WORLD_SCALE
		var gx := x0 + step
		while gx < x1 - 0.05:
			_add_ground_strip(st, Vector3(gx, y, z0), Vector3(gx, y, z1), 0.024, grid_col)
			gx += step
		var gz := z0 + step
		while gz < z1 - 0.05:
			_add_ground_strip(st, Vector3(x0, y, gz), Vector3(x1, y, gz), 0.024, grid_col)
			gz += step

	# Bar zone circle on y = 0.02
	var segs := 48
	var rad := br * WORLD_SCALE
	var cx := bc.x * WORLD_SCALE
	var cz := bc.y * WORLD_SCALE
	var ring_col := Color(0.96, 0.78, 0.42, 0.78)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := Vector3(cx + cos(a0) * rad, y + 0.004, cz + sin(a0) * rad)
		var p1 := Vector3(cx + cos(a1) * rad, y + 0.004, cz + sin(a1) * rad)
		_add_ground_strip(st, p0, p1, 0.045, ring_col)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = -3
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_camp_lines_mesh.mesh = st.commit()
	_camp_lines_mesh.material_override = mat

	# Upright 3D wooden fence posts around perimeter for unmistakable perspective depth
	for c in _camp_fence_posts.get_children():
		c.queue_free()
	if draw_f:
		var r := camp_layout.fence_rect()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.11, 0.44, 0.11)
		var post_mat := StandardMaterial3D.new()
		post_mat.albedo_color = Color(0.78, 0.48, 0.25, 1.0) if restrict else Color(0.54, 0.42, 0.28, 1.0)
		var x0 := r.position.x * WORLD_SCALE
		var x1 := (r.position.x + r.size.x) * WORLD_SCALE
		var z0 := r.position.y * WORLD_SCALE
		var z1 := (r.position.y + r.size.y) * WORLD_SCALE
		var pstep := 1.15
		var px := x0
		while px <= x1 + 0.05:
			_add_fence_post(post_mesh, post_mat, Vector3(px, 0.22, z0))
			_add_fence_post(post_mesh, post_mat, Vector3(px, 0.22, z1))
			px += pstep
		var pz := z0 + pstep
		while pz < z1 - 0.05:
			_add_fence_post(post_mesh, post_mat, Vector3(x0, 0.22, pz))
			_add_fence_post(post_mesh, post_mat, Vector3(x1, 0.22, pz))
			pz += pstep
		# Horizontal wooden rails along all 4 sides of the camp fence
		var rail_mat := StandardMaterial3D.new()
		rail_mat.albedo_color = post_mat.albedo_color.lightened(0.08)
		var len_x := x1 - x0
		var len_z := z1 - z0
		var rail_x := BoxMesh.new()
		rail_x.size = Vector3(len_x, 0.055, 0.055)
		var rail_z := BoxMesh.new()
		rail_z.size = Vector3(0.055, 0.055, len_z)
		for ry in [0.16, 0.34]:
			_add_fence_post(rail_x, rail_mat, Vector3((x0 + x1) * 0.5, ry, z0))
			_add_fence_post(rail_x, rail_mat, Vector3((x0 + x1) * 0.5, ry, z1))
			_add_fence_post(rail_z, rail_mat, Vector3(x0, ry, (z0 + z1) * 0.5))
			_add_fence_post(rail_z, rail_mat, Vector3(x1, ry, (z0 + z1) * 0.5))


func _add_fence_post(mesh: Mesh, mat: Material, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	_camp_fence_posts.add_child(mi)


func _add_ground_strip(st: SurfaceTool, a: Vector3, b: Vector3, half_w: float, col: Color) -> void:
	var dir := b - a
	dir.y = 0.0
	var len := dir.length()
	if len < 0.0001:
		return
	var perp := Vector3(-dir.z / len, 0.0, dir.x / len) * half_w
	var v0 := a - perp
	var v1 := a + perp
	var v2 := b + perp
	var v3 := b - perp
	st.set_color(col)
	st.add_vertex(v0)
	st.set_color(col)
	st.add_vertex(v1)
	st.set_color(col)
	st.add_vertex(v2)
	st.set_color(col)
	st.add_vertex(v0)
	st.set_color(col)
	st.add_vertex(v2)
	st.set_color(col)
	st.add_vertex(v3)


func _sync_player(delta: float = 0.016) -> void:
	if player == null or not is_instance_valid(player):
		_player_sprite.visible = false
		_player_shadow.visible = false
		return
	var alive := not player.has_method("is_alive") or player.is_alive()
	_player_sprite.visible = alive and player.visible
	_player_shadow.visible = _player_sprite.visible
	var pos := Vector3(player.global_position.x * WORLD_SCALE, 0.0, player.global_position.y * WORLD_SCALE)
	_player_sprite.global_position = pos
	_player_shadow.global_position = Vector3(pos.x, 0.022, pos.z)
	var cat_h_norm := 0.0
	if _cat_mirror != null and is_instance_valid(_cat_mirror):
		var rig_node := _cat_mirror.get("_rig") as Node2D
		if rig_node != null:
			var lift_px := maxf(0.0, CatVisual.FOOT_Y - rig_node.position.y)
			cat_h_norm = clampf(lift_px / 18.0, 0.0, 1.0)
	var psh_mat := _player_shadow.material_override as ShaderMaterial
	if psh_mat != null:
		psh_mat.set_shader_parameter("height_norm", cat_h_norm)
	var psh_sc := lerpf(1.0, 1.10, cat_h_norm)
	_player_shadow.scale = Vector3(psh_sc, 1.0, psh_sc)

	# Sync mirror CatVisual state from Player's live CatVisual
	var src: Variant = player.get("_visual")
	if src is CatVisual and _cat_mirror != null:
		var cv := src as CatVisual
		_cat_mirror.facing = cv.facing
		_cat_mirror.anim = cv.anim
		_cat_mirror.locomotion_moving = cv.locomotion_moving
		_cat_mirror.shake_active = cv.shake_active
		_cat_mirror.fire_progress = cv.fire_progress
		_cat_mirror.show_progress = cv.show_progress
		_cat_mirror.show_ammo_visual = cv.show_ammo_visual
		_cat_mirror.show_ammo_color = cv.show_ammo_color
		_cat_mirror.show_slot_index = cv.show_slot_index
		_cat_mirror.slot_colors = cv.slot_colors
		_cat_mirror.slot_ids = cv.slot_ids
		_cat_mirror.slots_visible = cv.slots_visible
		_cat_mirror.sync_brew_motion_from(cv)
		_cat_vp_accum += delta
		if _cat_vp != null and _cat_vp_accum >= CAT_VP_UPDATE_INTERVAL:
			_cat_vp_accum = 0.0
			_cat_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


const ENEMY_FLASH_SHADER_PATH := "res://shaders/enemy_sprite_flash.gdshader"
const PROCEDURAL_SHADOW_SHADER_PATH := "res://shaders/procedural_ground_shadow.gdshader"
var _enemy_flash_shader: Shader = null
var _procedural_shadow_shader: Shader = null


func _get_procedural_shadow_shader() -> Shader:
	if _procedural_shadow_shader == null:
		_procedural_shadow_shader = load(PROCEDURAL_SHADOW_SHADER_PATH) as Shader
	return _procedural_shadow_shader


func _make_procedural_shadow_material(use_instance_custom: bool, base_alpha: float = 0.48, softness: float = 0.48, aspect_bias: float = 0.78) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = _get_procedural_shadow_shader()
	sm.render_priority = -1
	sm.set_shader_parameter("use_instance_custom", use_instance_custom)
	sm.set_shader_parameter("height_norm", 0.0)
	sm.set_shader_parameter("softness", softness)
	sm.set_shader_parameter("base_alpha", base_alpha)
	sm.set_shader_parameter("aspect_bias", aspect_bias)
	return sm


func _get_enemy_flash_shader() -> Shader:
	if _enemy_flash_shader == null:
		_enemy_flash_shader = load(ENEMY_FLASH_SHADER_PATH) as Shader
	return _enemy_flash_shader


func _make_enemy_flash_material() -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = _get_enemy_flash_shader()
	sm.set_shader_parameter("modulate_color", Color.WHITE)
	sm.set_shader_parameter("flash_amount", 0.0)
	sm.set_shader_parameter("flash_color", Color.WHITE)
	sm.set_shader_parameter("invert_amount", 0.0)
	return sm


func _make_procedural_shadow_multimesh(batch_name: String, max_instances: int, base_alpha: float = 0.48, softness: float = 0.48, aspect_bias: float = 0.78) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.use_custom_data = true
	mm.mesh = pm
	mm.instance_count = max_instances
	mm.visible_instance_count = 0
	mmi.multimesh = mm
	mmi.material_override = _make_procedural_shadow_material(true, base_alpha, softness, aspect_bias)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	_entity_root.add_child(mmi)
	return mmi


func _ensure_entity_multimeshes() -> void:
	if _mm_enemy_shadow == null and _entity_root != null:
		_mm_enemy_shadow = _make_procedural_shadow_multimesh("EnemyShadowBatch", ENEMY_SHADOW_MAX_INSTANCES, 0.48, 0.48, 0.78)
	if _mm_enemy_elite_ring == null and _entity_root != null:
		var ep := PlaneMesh.new()
		ep.size = Vector2(1.0, 1.0)
		_mm_enemy_elite_ring = _make_fx_multimesh("EnemyEliteRingBatch", ep, ENEMY_ELITE_RING_MAX_INSTANCES, EnemyStageVisuals.get_elite_aura_texture(), false, false)
		(_mm_enemy_elite_ring.material_override as StandardMaterial3D).render_priority = 1
	if _mm_bullet_shadow == null and _entity_root != null:
		_mm_bullet_shadow = _make_procedural_shadow_multimesh("BulletShadowBatch", BULLET_SHADOW_MAX_INSTANCES, 0.36, 0.52, 0.85)


func _get_enemy_sprite_batch(tex: Texture2D) -> MultiMeshInstance3D:
	if _mm_enemy_batches.has(tex):
		return _mm_enemy_batches[tex] as MultiMeshInstance3D
	if _mm_enemy_sprite_mesh == null:
		_mm_enemy_sprite_mesh = QuadMesh.new()
		_mm_enemy_sprite_mesh.size = Vector2(1.0, 1.0)
	var mmi := _make_fx_multimesh("EnemySpriteBatch_%d" % _mm_enemy_batches.size(), _mm_enemy_sprite_mesh, ENEMY_BATCH_MAX_INSTANCES, tex, false, true)
	_mm_enemy_batches[tex] = mmi
	return mmi


func _sync_enemies(delta: float = 0.0) -> void:
	_ensure_death_watch_container()
	_ensure_entity_multimeshes()
	var idx := 0
	var hp_idx := 0
	var sh_idx := 0
	var er_idx := 0
	var culled := 0
	var mm_hp_bg: MultiMesh = _mm_enemy_hp_bg.multimesh if _mm_enemy_hp_bg != null else null
	var mm_hp_fill: MultiMesh = _mm_enemy_hp_fill.multimesh if _mm_enemy_hp_fill != null else null
	var mm_sh: MultiMesh = _mm_enemy_shadow.multimesh if _mm_enemy_shadow != null else null
	var mm_er: MultiMesh = _mm_enemy_elite_ring.multimesh if _mm_enemy_elite_ring != null else null

	# Reset per-texture MultiMesh counters
	for tex_k in _mm_enemy_counts.keys():
		_mm_enemy_counts[tex_k] = 0

	# Fast pre-pass to collect visible alive enemies and decide MultiMesh batching (>12 enemies)
	_vis_enemies_buf.clear()
	if entities_node != null and is_instance_valid(entities_node):
		for n in entities_node.get_children():
			if not (n is Enemy):
				continue
			var e := n as Enemy
			if not e.visible or not e.is_alive():
				continue
			var px := e.global_position.x * WORLD_SCALE
			var pz := e.global_position.y * WORLD_SCALE
			if not _is_pos_3d_visible_fast(px, pz, 0.8):
				culled += 1
				continue
			_vis_enemies_buf.append(e)

	var use_mm_batch := _vis_enemies_buf.size() > ENEMY_BATCH_THRESHOLD
	var flash_sprites_used := 0

	for e in _vis_enemies_buf:
		var px := e.global_position.x * WORLD_SCALE
		var pz := e.global_position.y * WORLD_SCALE
		var r := maxf(10.0, e.radius)
		var pos := Vector3(px, 0.0, pz)
		var eid := e.enemy_id
		var is_elite := e.tier == "elite" or (e.has_meta("is_elite") and bool(e.get_meta("is_elite")))
		var is_asleep := e.asleep
		var mod := Color.WHITE
		var base_s := 1.0
		var base_off := Vector2(0.0, 30.0)
		var desired_tex: Texture2D = _tex_enemy
		var want_flip := false
		if not eid.is_empty():
			desired_tex = EnemyStageVisuals.get_texture(eid, is_elite, is_asleep)
			base_s = EnemyStageVisuals.sprite_scale_for(r, desired_tex)
			base_off = EnemyStageVisuals.sprite_offset_for(desired_tex)
			want_flip = e.facing_dir.x < -0.15
			if e.is_charmed():
				mod = Enemy.CHARM_TINT
		else:
			desired_tex = _tex_enemy
			base_s = (r * 2.2) / 64.0
			mod = Enemy.CHARM_TINT if e.is_charmed() else e.color

		var sh_s := (r * 2.1) * WORLD_SCALE
		var id := e.get_instance_id()
		var needs_flash := false
		if use_mm_batch:
			var seq: int = e._hit_seq
			if seq > 0 and seq > int(_enemy_hit_seen_seq.get(id, 0)):
				if flash_sprites_used < ENEMY_FLASH_SPRITE_CAP:
					needs_flash = true
				else:
					_enemy_hit_seen_seq[id] = seq
			elif _enemy_hit_fx.has(id) and flash_sprites_used < ENEMY_FLASH_SPRITE_CAP:
				needs_flash = true

		if use_mm_batch and not needs_flash and not (e is WineDemon):
			# Fast MultiMesh batched path: 1 draw call per unique texture, zero Node3D transform churn!
			var mmi := _get_enemy_sprite_batch(desired_tex)
			var bi := int(_mm_enemy_counts.get(desired_tex, 0))
			if bi < ENEMY_BATCH_MAX_INSTANCES:
				var ph := _anim_time * 7.5 + float(id & 63) * 0.37
				var bob := absf(sin(ph)) if not is_asleep else 0.0
				var sy := 1.0 + 0.05 * bob
				var sx := 1.0 - 0.03 * bob
				var lift_px := 4.5 * bob
				if e.has_meta("visual_lift_px"):
					lift_px += float(e.get_meta("visual_lift_px"))
				var tw := float(desired_tex.get_width()) if desired_tex != null else 64.0
				var th := float(desired_tex.get_height()) if desired_tex != null else 64.0
				var world_w := tw * WORLD_SCALE * base_s * sx
				if want_flip:
					world_w = -world_w
				var world_h := th * WORLD_SCALE * base_s * sy
				var world_y := (lift_px + base_off.y * base_s * sy) * WORLD_SCALE
				mmi.multimesh.set_instance_transform(bi, Transform3D(Basis.from_scale(Vector3(world_w, world_h, 1.0)), Vector3(px, world_y, pz)))
				mmi.multimesh.set_instance_color(bi, mod)
				_mm_enemy_counts[desired_tex] = bi + 1
				# Shadow & elite ring (procedural dual-layer soft shadow)
				var sh_h := clampf(bob * 0.48, 0.0, 0.60)
				var sh_sc := sh_s * 1.26 * lerpf(1.0 - 0.14 * bob, 1.06, sh_h * 0.4)
				if e.has_meta("visual_lift_px"):
					var meta_lift := maxf(0.0, float(e.get_meta("visual_lift_px")))
					if meta_lift > 0.5:
						var meta_lift_t := clampf(meta_lift / 160.0, 0.0, 1.0)
						sh_h = maxf(sh_h, meta_lift_t)
						sh_sc *= lerpf(1.0, 1.18, meta_lift_t)
				if mm_sh != null and sh_idx < ENEMY_SHADOW_MAX_INSTANCES:
					mm_sh.set_instance_transform(sh_idx, Transform3D(Basis.from_scale(Vector3(sh_sc, 1.0, sh_sc)), Vector3(px, 0.022, pz)))
					mm_sh.set_instance_custom_data(sh_idx, Color(sh_h, 0.48, 0.50 * (1.0 - 0.20 * bob), 0.78))
					sh_idx += 1
				if is_elite and mm_er != null and er_idx < ENEMY_ELITE_RING_MAX_INSTANCES:
					var pulse := 1.0 + 0.08 * sin(_cloud_time * 5.0 + float(bi))
					var er_s := (r * 3.1 * pulse) * WORLD_SCALE
					var er_basis := Basis(Vector3.UP, _cloud_time * 0.9).scaled(Vector3(er_s, 1.0, er_s))
					mm_er.set_instance_transform(er_idx, Transform3D(er_basis, Vector3(px, 0.032, pz)))
					mm_er.set_instance_color(er_idx, Color.WHITE)
					er_idx += 1
				# HP bar when damaged
				if e.hp < e.max_hp - 0.001 and e.max_hp > 0.0 and mm_hp_bg != null and mm_hp_fill != null and hp_idx < ENEMY_HP_BAR_MAX_INSTANCES:
					var hp_y := r * 2.4 * WORLD_SCALE + 0.14
					var frac := clampf(e.hp / e.max_hp, 0.0, 1.0)
					mm_hp_bg.set_instance_transform(hp_idx, Transform3D(Basis.IDENTITY, Vector3(px, hp_y, pz)))
					mm_hp_bg.set_instance_color(hp_idx, Color("#2e2e2e"))
					mm_hp_fill.set_instance_transform(hp_idx, Transform3D(Basis.from_scale(Vector3(maxf(0.02, frac), 1.0, 1.0)), Vector3(px - (1.0 - frac) * 0.24, hp_y + 0.005, pz + 0.01)))
					mm_hp_fill.set_instance_color(hp_idx, Color("#d33a3d"))
					hp_idx += 1
			continue

		if needs_flash:
			flash_sprites_used += 1
		var vis := _get_enemy_vis(idx)
		idx += 1
		var spr := vis.sprite
		if not spr.visible:
			spr.visible = true
		if spr.texture != desired_tex:
			spr.texture = desired_tex
		if spr.flip_h != want_flip:
			spr.flip_h = want_flip
		spr.scale = Vector3(base_s, base_s, 1.0)
		if spr.offset != base_off:
			spr.offset = base_off
		vis.shadow.visible = true
		vis.shadow.global_position = Vector3(pos.x, 0.022, pos.z)
		vis.shadow.scale = Vector3(sh_s, 1.0, sh_s)
		vis.elite_ring.visible = is_elite
		if is_elite:
			var pulse := 1.0 + 0.08 * sin(_cloud_time * 5.0 + float(idx))
			var er_s := (r * 3.1 * pulse) * WORLD_SCALE
			vis.elite_ring.global_position = Vector3(pos.x, 0.032, pos.z)
			vis.elite_ring.scale = Vector3(er_s, 1.0, er_s)
			vis.elite_ring.rotation.y = _cloud_time * 0.9

		# HP bar when damaged (batched into MultiMeshInstance3D)
		var show_hp := e.hp < e.max_hp - 0.001 and e.max_hp > 0.0
		if show_hp and mm_hp_bg != null and mm_hp_fill != null and hp_idx < ENEMY_HP_BAR_MAX_INSTANCES:
			var hp_y := r * 2.4 * WORLD_SCALE + 0.14
			var frac := clampf(e.hp / e.max_hp, 0.0, 1.0)
			mm_hp_bg.set_instance_transform(hp_idx, Transform3D(Basis.IDENTITY, Vector3(pos.x, hp_y, pos.z)))
			mm_hp_bg.set_instance_color(hp_idx, Color("#2e2e2e"))
			mm_hp_fill.set_instance_transform(hp_idx, Transform3D(Basis.from_scale(Vector3(maxf(0.02, frac), 1.0, 1.0)), Vector3(pos.x - (1.0 - frac) * 0.24, hp_y + 0.005, pos.z + 0.01)))
			mm_hp_fill.set_instance_color(hp_idx, Color("#d33a3d"))
			hp_idx += 1

		_apply_enemy_locomotion(vis, e, eid, is_elite, is_asleep, r, pos, sh_s, delta)
		if e.has_meta("visual_lift_px"):
			var lift_px := maxf(0.0, float(e.get_meta("visual_lift_px")))
			if lift_px > 0.5:
				vis.sprite.global_position.y += lift_px * WORLD_SCALE
				var lift_t := clampf(lift_px / 160.0, 0.0, 1.0)
				vis.shadow.height_norm = clampf(maxf(vis.shadow.height_norm, lift_t), 0.0, 1.0)
				var sh_mul := lerpf(1.0, 1.18, lift_t)
				vis.shadow.scale = Vector3(vis.shadow.scale.x * sh_mul, 1.0, vis.shadow.scale.z * sh_mul)
		_apply_enemy_hit_feedback(vis, e, mod, delta)

		# Write batched procedural shadow & elite ring MultiMesh instances
		if mm_sh != null and vis.shadow.visible and sh_idx < ENEMY_SHADOW_MAX_INSTANCES:
			mm_sh.set_instance_transform(sh_idx, Transform3D(Basis.from_scale(vis.shadow.scale), vis.shadow.global_position))
			mm_sh.set_instance_custom_data(sh_idx, Color(vis.shadow.height_norm, 0.48, vis.shadow.alpha, 0.78))
			sh_idx += 1
		if mm_er != null and vis.elite_ring.visible and er_idx < ENEMY_ELITE_RING_MAX_INSTANCES:
			var er_basis := Basis(Vector3.UP, vis.elite_ring.rotation.y).scaled(vis.elite_ring.scale)
			mm_er.set_instance_transform(er_idx, Transform3D(er_basis, vis.elite_ring.global_position))
			mm_er.set_instance_color(er_idx, Color.WHITE)
			er_idx += 1

		# Carrying wine bottle indicator for WineDemon (lazy-created Sprite3D)
		var carrying: bool = (e is WineDemon) and (e as WineDemon).carrying_bottle
		if carrying:
			if vis.bottle == null:
				vis.bottle = Sprite3D.new()
				vis.bottle.texture = _tex_bottle
				vis.bottle.pixel_size = WORLD_SCALE * 0.9
				vis.bottle.offset = Vector2(0.0, 18.0)
				vis.bottle.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				vis.bottle.shaded = false
				vis.bottle.transparent = true
				vis.bottle.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
				_entity_root.add_child(vis.bottle)
			vis.bottle.visible = true
			vis.bottle.global_position = Vector3(pos.x, r * 2.1 * WORLD_SCALE + 0.05, pos.z)
		elif vis.bottle != null:
			vis.bottle.visible = false

	# Finalize per-texture MultiMesh visible instance counts
	for tex_k in _mm_enemy_batches.keys():
		var mmi: MultiMeshInstance3D = _mm_enemy_batches[tex_k]
		var cnt := int(_mm_enemy_counts.get(tex_k, 0))
		mmi.multimesh.visible_instance_count = cnt
		mmi.visible = cnt > 0

	last_culled_enemies = culled
	for i in range(idx, mini(_prev_enemy_idx, _enemy_pool.size())):
		var vis := _enemy_pool[i]
		vis.sprite.visible = false
		vis.shadow.visible = false
		vis.elite_ring.visible = false
		if vis.bottle != null:
			vis.bottle.visible = false
	if _mm_enemy_hp_bg != null and _mm_enemy_hp_fill != null:
		_mm_enemy_hp_bg.multimesh.visible_instance_count = hp_idx
		_mm_enemy_hp_fill.multimesh.visible_instance_count = hp_idx
		_mm_enemy_hp_bg.visible = hp_idx > 0
		_mm_enemy_hp_fill.visible = hp_idx > 0
	if _mm_enemy_shadow != null:
		_mm_enemy_shadow.multimesh.visible_instance_count = sh_idx
		_mm_enemy_shadow.visible = sh_idx > 0
	if _mm_enemy_elite_ring != null:
		_mm_enemy_elite_ring.multimesh.visible_instance_count = er_idx
		_mm_enemy_elite_ring.visible = er_idx > 0
	_prev_enemy_idx = idx
	if (_anim_frame % 30) == 0:
		_prune_enemy_anim()
	_scan_dead_enemies_for_burst()
	_dead_scanned_frame = Engine.get_process_frames()


## ---------------------------------------------------------------- Enemy locomotion & hit feedback

var _anim_time: float = 0.0
## instance id -> {phase, last_pos, seen_frame}
var _enemy_anim: Dictionary = {}
## instance id -> {age, dir, seed, seq}
var _enemy_hit_fx: Dictionary = {}
var _enemy_hit_seen_seq: Dictionary = {}
var _hit_fx_serial: int = 0
var _hit_fx_budget_us: int = 0
var _hit_fx_events_window: int = 0
const MAX_HIT_FX_EVENTS_PER_FRAME := 8
const MAX_HIT_PARTICLES_PER_FRAME := 4
var _anim_frame: int = 0
var _burst_done: Dictionary = {}


func _enemy_is_moving(e: Enemy, st: Dictionary) -> bool:
	if e.immobile or e.is_frozen():
		return false
	if e.velocity.length_squared() > EnemyMotionFx.MOVE_SPEED_EPS * EnemyMotionFx.MOVE_SPEED_EPS:
		return true
	var last: Variant = st.get("last_pos")
	if last is Vector2:
		var eps := EnemyMotionFx.MOVE_SPEED_EPS * 0.004
		return e.global_position.distance_squared_to(last as Vector2) > eps * eps
	return false


func _apply_enemy_locomotion(vis: EnemyVis3D, e: Enemy, eid: String, is_elite: bool, asleep: bool, r: float, pos: Vector3, sh_s: float, delta: float) -> void:
	var id := e.get_instance_id()
	var st: Variant = _enemy_anim.get(id, null)
	var st_d: Dictionary
	if st == null:
		var arch := EnemyMotionFx.archetype_for(eid, e.tier, is_elite)
		var prof: Dictionary = EnemyMotionFx.PROFILES[arch]
		st_d = {
			"phase": float(id % 97) / 97.0 * PI,
			"last_pos": e.global_position,
			"watched": true,
			"seen_frame": _anim_frame,
			"phase_spd": EnemyMotionFx.phase_speed(eid, e.tier, is_elite),
			"is_float": bool(prof["float"]),
			"freq": float(prof["freq"]),
			"hop_px": float(prof["hop_px"]),
			"air_s": float(prof["air_stretch"]),
			"land_sq": float(prof["land_squash"]),
			"sway_amp": float(prof["sway"]),
			"sh_shrink": float(prof["shadow_shrink"]),
			"sh_fade": float(prof["shadow_fade"]),
			"id_ph": EnemyMotionFx._id_phase(eid),
		}
		_enemy_anim[id] = st_d
		_watch_enemy_death(e)
	else:
		st_d = st as Dictionary
	var cur_pos := e.global_position
	var moving := false
	if not e.immobile and not e.is_frozen():
		if e.velocity.length_squared() > 36.0:
			moving = true
		else:
			var lp: Vector2 = st_d["last_pos"]
			if cur_pos.distance_squared_to(lp) > 0.000576:
				moving = true
	st_d["last_pos"] = cur_pos
	st_d["seen_frame"] = _anim_frame
	var phase: float = float(st_d["phase"])
	if moving and not asleep:
		phase += delta * float(st_d["phase_spd"])
		st_d["phase"] = phase
	# Zero-allocation inline scalar locomotion pose (identical math to EnemyMotionFx.locomotion_pose)
	var lift_px := 0.0
	var sx := 1.0
	var sy := 1.0
	var sway := 0.0
	var sh_scale := 1.0
	var sh_alpha := 1.0
	var sh_height := 0.0
	var is_float: bool = bool(st_d["is_float"])
	if asleep or not moving:
		var b := sin(_anim_time * TAU * EnemyMotionFx.IDLE_BREATH_HZ + float(st_d["id_ph"]))
		var amp := EnemyMotionFx.IDLE_BREATH_AMP * (0.6 if asleep else 1.0)
		sy = 1.0 + amp * b
		sx = 1.0 - amp * 0.6 * b
		if is_float and not asleep:
			var fb := 0.5 + 0.5 * sin(_anim_time * TAU * float(st_d["freq"]) + float(st_d["id_ph"]))
			var fh := 0.35 + 0.3 * fb
			lift_px = float(st_d["hop_px"]) * fh
			sh_height = fh
			sh_scale = 1.0 - float(st_d["sh_shrink"]) * fh
			sh_alpha = 1.0 - float(st_d["sh_fade"]) * fh
	else:
		var h := 0.0
		if is_float:
			var s := sin(phase)
			h = 0.55 + 0.45 * s
			sy = 1.0 + float(st_d["air_s"]) * s
			sx = 1.0 - float(st_d["air_s"]) * 0.7 * s
			sway = float(st_d["sway_amp"]) * sin(phase * 0.5)
		else:
			h = absf(sin(phase))
			var air := float(st_d["air_s"]) * h
			var omh := 1.0 - h
			var omh2 := omh * omh
			var land := omh2 * omh2 * omh
			var sq := float(st_d["land_sq"]) * land
			sy = (1.0 + air) * (1.0 - sq)
			sx = (1.0 - air * 0.8) * (1.0 + sq)
			sway = float(st_d["sway_amp"]) * sin(phase)
		lift_px = float(st_d["hop_px"]) * h
		sh_height = h
		sh_scale = 1.0 - float(st_d["sh_shrink"]) * h
		sh_alpha = 1.0 - float(st_d["sh_fade"]) * h
	var spr := vis.sprite
	var base := spr.scale
	spr.scale = Vector3(base.x * sx, base.y * sy, 1.0)
	spr.position = Vector3(pos.x, lift_px * WORLD_SCALE, pos.z)
	if absf(spr.rotation.z - sway) > 0.0005:
		spr.rotation.z = sway
	if absf(sway) > 0.001:
		var off := spr.offset
		var sway_px := sin(sway) * float(spr.texture.get_height() if spr.texture != null else 64) * 0.35
		spr.offset = Vector2(off.x + sway_px, off.y)
	var pose_h := clampf(sh_height * 0.48, 0.0, 0.60)
	var ss := sh_s * 1.26 * lerpf(sh_scale, 1.06, pose_h * 0.4)
	vis.shadow.scale = Vector3(ss, 1.0, ss)
	vis.shadow.height_norm = pose_h
	vis.shadow.alpha = 0.50 * sh_alpha


func _apply_enemy_hit_feedback(vis: EnemyVis3D, e: Enemy, mod: Color, delta: float) -> void:
	var id := e.get_instance_id()
	var seq: int = e._hit_seq
	var st_v: Variant = _enemy_hit_fx.get(id, null)
	if seq == 0 and st_v == null and vis.last_invert_init and vis.last_tex == vis.sprite.texture and vis.last_mod == mod and vis.last_flash_amt <= 0.001:
		return
	var st: Dictionary = (st_v as Dictionary) if st_v != null else {}
	if seq > 0 and seq > int(_enemy_hit_seen_seq.get(id, 0)):
		_record_enemy_hit(e, e.last_hit_dir, e.last_hit_armored)
		st = _enemy_hit_fx.get(id, {})
	var flash_amt := 0.0
	var flash_col := Color.WHITE
	if not st.is_empty():
		var age := float(st.get("age", 0.0))
		var hdir_v: Variant = st.get("dir", Vector2.RIGHT)
		var dir := (hdir_v as Vector2) if (hdir_v is Vector2) else Vector2.RIGHT
		var pose := EnemyMotionFx.hit_feedback_pose(age, dir, int(st.get("seed", 0)))
		if bool(pose["active"]):
			flash_amt = float(pose["flash_amount"])
			flash_col = pose["flash_color"]
			var hsx := float(pose["sx"])
			var hsy := float(pose["sy"])
			var cur_s := vis.sprite.scale
			vis.sprite.scale = Vector3(cur_s.x * hsx, cur_s.y * hsy, cur_s.z)
			var off_px: Vector2 = pose["offset_px"]
			vis.sprite.global_position += Vector3(off_px.x * WORLD_SCALE, 0.0, off_px.y * WORLD_SCALE)
			st["age"] = age + delta
			_enemy_hit_fx[id] = st
		else:
			_enemy_hit_fx.erase(id)
	if vis.flash_mat != null:
		if vis.last_tex != vis.sprite.texture:
			vis.last_tex = vis.sprite.texture
			vis.flash_mat.set_shader_parameter("sprite_tex", vis.sprite.texture)
		if vis.last_mod != mod:
			vis.last_mod = mod
			vis.flash_mat.set_shader_parameter("modulate_color", mod)
		if absf(vis.last_flash_amt - flash_amt) > 0.001:
			vis.last_flash_amt = flash_amt
			vis.flash_mat.set_shader_parameter("flash_amount", flash_amt)
		if flash_amt > 0.001 and vis.last_flash_col != flash_col:
			vis.last_flash_col = flash_col
			vis.flash_mat.set_shader_parameter("flash_color", flash_col)
		if not vis.last_invert_init:
			vis.last_invert_init = true
			vis.flash_mat.set_shader_parameter("invert_amount", 0.0)


func _prune_enemy_anim() -> void:
	if _enemy_anim.size() > 400:
		for k in _enemy_anim.keys():
			if int((_enemy_anim[k] as Dictionary).get("seen_frame", -10)) < _anim_frame - 3:
				_enemy_anim.erase(k)
	if _enemy_hit_fx.size() > 400:
		_enemy_hit_fx.clear()
	if _enemy_hit_seen_seq.size() > 600:
		_enemy_hit_seen_seq.clear()
	if _burst_done.size() > 600:
		_burst_done.clear()


## ---------------------------------------------------------------- Camera shake, kick & safe visual hitstop

var _shake_px: float = 0.0
var _shake_phase: float = 0.0
var _shake_normal_cd: float = 0.0
var _shake_offset_3d: Vector3 = Vector3.ZERO
var _cam_kick_2d: Vector2 = Vector2.ZERO
var _cam_kick_cd: float = 0.0
var _cam_kick_offset_3d: Vector3 = Vector3.ZERO
var _hitstop_timer: float = 0.0
var _hitstop_cooldown: float = 0.0
var _hitstop_normal_cooldown: float = 0.0
var _hitstop_count: int = 0


func current_shake_px() -> float:
	var bomb_px := _bomb_shake_amp_px * (_bomb_shake_timer / maxf(0.01, _bomb_shake_duration)) if _bomb_shake_timer > 0.0 else 0.0
	return maxf(_shake_px, bomb_px)


func current_shake_offset_3d() -> Vector3:
	return _shake_offset_3d


func current_camera_kick_px() -> Vector2:
	return _cam_kick_2d


func is_hitstop_active() -> bool:
	return _hitstop_timer > 0.0


func _trigger_camera_kick(dir: Vector2) -> void:
	if _cam_kick_cd > 0.0:
		return
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
	_cam_kick_cd = EnemyMotionFx.CAMERA_KICK_COOLDOWN
	_cam_kick_2d += d * EnemyMotionFx.CAMERA_KICK_PX
	if _cam_kick_2d.length() > EnemyMotionFx.CAMERA_KICK_MAX_PX:
		_cam_kick_2d = _cam_kick_2d.normalized() * EnemyMotionFx.CAMERA_KICK_MAX_PX
	_cam_kick_offset_3d = Vector3(_cam_kick_2d.x * WORLD_SCALE, 0.0, _cam_kick_2d.y * WORLD_SCALE)


const BOMB_SHAKE_PX := 34.0
const BOMB_SHAKE_CHAIN_CAP_PX := 46.0
const BOMB_SHAKE_DURATION := 0.26
const BOMB_SHAKE_CD := 0.055
const SHOCKWAVE_KICK_PX := 11.0
const SHOCKWAVE_KICK_CAP_PX := 18.0
const SHOCKWAVE_KICK_DURATION := 0.14
const SHOCKWAVE_KICK_CD := 0.048

var _bomb_shake_cd: float = 0.0
var _bomb_shake_timer: float = 0.0
var _bomb_shake_duration: float = BOMB_SHAKE_DURATION
var _bomb_shake_amp_px: float = 0.0
var _bomb_shake_kick_dir: Vector2 = Vector2.RIGHT
var _bomb_shake_seed: int = 0


func trigger_bomb_shake(strength: float = 1.0) -> void:
	## Bomb detonation v4 camera shake: heavy frame-0 directional kick + crisp 0.26s high-freq decay,
	## rapid-chain throttled & capped to prevent nausea, and immediately synced to Camera3D for 2D lockstep.
	if _bomb_shake_cd > 0.0:
		return
	_bomb_shake_cd = BOMB_SHAKE_CD
	var s := clampf(strength, 0.4, 1.5)
	var boost := BOMB_SHAKE_PX * s
	if _bomb_shake_timer > 0.0:
		_bomb_shake_amp_px = minf(BOMB_SHAKE_CHAIN_CAP_PX, maxf(_bomb_shake_amp_px * 0.72 + boost * 0.55, boost))
	else:
		_bomb_shake_amp_px = minf(BOMB_SHAKE_CHAIN_CAP_PX, boost)
	_bomb_shake_duration = BOMB_SHAKE_DURATION
	_bomb_shake_timer = _bomb_shake_duration
	_bomb_shake_seed += 1
	_bomb_shake_kick_dir = Vector2.from_angle(float(_bomb_shake_seed) * 2.39996 + 0.45)
	var kick_mag := _bomb_shake_amp_px * WORLD_SCALE
	_shake_offset_3d = Vector3(_bomb_shake_kick_dir.x * kick_mag, 0.0, _bomb_shake_kick_dir.y * kick_mag * 0.85)
	_sync_camera_transform()
	_refresh_cull_bounds()


func trigger_shockwave_kick(strength: float = 1.0) -> void:
	## Light, crisp camera micro-kick for 3D procedural shockwaves (smaller & snappier than bomb shake,
	## anti-dizzy capped on rapid multi-shockwaves, and never stomps an active stronger bomb shake).
	if _bomb_shake_cd > 0.0:
		return
	var s := clampf(strength, 0.4, 1.8)
	var boost := SHOCKWAVE_KICK_PX * s
	if _bomb_shake_timer > 0.0 and _bomb_shake_amp_px > SHOCKWAVE_KICK_CAP_PX:
		return
	_bomb_shake_cd = SHOCKWAVE_KICK_CD
	if _bomb_shake_timer > 0.0:
		_bomb_shake_amp_px = minf(SHOCKWAVE_KICK_CAP_PX, maxf(_bomb_shake_amp_px * 0.65 + boost * 0.45, boost))
	else:
		_bomb_shake_amp_px = minf(SHOCKWAVE_KICK_CAP_PX, boost)
	_bomb_shake_duration = SHOCKWAVE_KICK_DURATION
	_bomb_shake_timer = _bomb_shake_duration
	_bomb_shake_seed += 1
	_bomb_shake_kick_dir = Vector2.from_angle(float(_bomb_shake_seed) * 2.39996 + 0.9)
	var kick_mag := _bomb_shake_amp_px * WORLD_SCALE
	_shake_offset_3d = Vector3(_bomb_shake_kick_dir.x * kick_mag, 0.0, _bomb_shake_kick_dir.y * kick_mag * 0.85)
	_sync_camera_transform()
	_refresh_cull_bounds()


func _trigger_screen_shake(big: bool) -> void:
	if big:
		_shake_px = minf(EnemyMotionFx.SHAKE_MAX_PX, maxf(_shake_px, EnemyMotionFx.SHAKE_BIG_PX))
	else:
		if _shake_normal_cd > 0.0:
			return
		_shake_normal_cd = EnemyMotionFx.SHAKE_NORMAL_COOLDOWN
		_shake_px = minf(EnemyMotionFx.SHAKE_MAX_PX, maxf(_shake_px, EnemyMotionFx.SHAKE_NORMAL_PX))


func _trigger_hitstop(big: bool) -> void:
	if big:
		if _hitstop_cooldown > 0.0:
			return
		_hitstop_timer = maxf(_hitstop_timer, EnemyMotionFx.HITSTOP_BIG_DURATION)
		_hitstop_cooldown = EnemyMotionFx.HITSTOP_COOLDOWN
		_hitstop_normal_cooldown = maxf(_hitstop_normal_cooldown, EnemyMotionFx.HITSTOP_NORMAL_COOLDOWN)
		_hitstop_count += 1
	else:
		if _hitstop_normal_cooldown > 0.0 or _hitstop_timer > 0.0:
			return
		_hitstop_timer = EnemyMotionFx.HITSTOP_NORMAL_DURATION
		_hitstop_normal_cooldown = EnemyMotionFx.HITSTOP_NORMAL_COOLDOWN
		_hitstop_count += 1


func _step_hitstop_and_shake(delta: float) -> float:
	if _shake_normal_cd > 0.0:
		_shake_normal_cd = maxf(0.0, _shake_normal_cd - delta)
	_bomb_shake_cd = maxf(0.0, _bomb_shake_cd - delta)
	if _hitstop_cooldown > 0.0:
		_hitstop_cooldown = maxf(0.0, _hitstop_cooldown - delta)
	if _hitstop_normal_cooldown > 0.0:
		_hitstop_normal_cooldown = maxf(0.0, _hitstop_normal_cooldown - delta)
	if _cam_kick_cd > 0.0:
		_cam_kick_cd = maxf(0.0, _cam_kick_cd - delta)
	if _cam_kick_2d.length_squared() > 0.0004:
		_cam_kick_2d *= exp(-EnemyMotionFx.CAMERA_KICK_DECAY * delta)
		if _cam_kick_2d.length() < 0.05:
			_cam_kick_2d = Vector2.ZERO
		_cam_kick_offset_3d = Vector3(_cam_kick_2d.x * WORLD_SCALE, 0.0, _cam_kick_2d.y * WORLD_SCALE)
	else:
		_cam_kick_2d = Vector2.ZERO
		_cam_kick_offset_3d = Vector3.ZERO
	if _bomb_shake_timer > 0.0:
		_bomb_shake_timer = maxf(0.0, _bomb_shake_timer - delta)
		var u := _bomb_shake_timer / maxf(0.01, _bomb_shake_duration)
		var env := u * u
		_shake_phase += delta * 92.0
		var b_mag := _bomb_shake_amp_px * env * WORLD_SCALE
		var kick_w := clampf((u - 0.72) / 0.28, 0.0, 1.0)
		var osc := Vector2(sin(_shake_phase * 1.9 + float(_bomb_shake_seed)), cos(_shake_phase * 2.7 + float(_bomb_shake_seed) * 1.3) * 0.85)
		var off_2d := _bomb_shake_kick_dir.lerp(osc, 1.0 - kick_w * 0.65) * b_mag
		_shake_offset_3d = Vector3(off_2d.x, 0.0, off_2d.y)
		if _shake_px > 0.01:
			_shake_px = maxf(0.0, _shake_px - EnemyMotionFx.SHAKE_DECAY * delta)
		else:
			_shake_px = 0.0
		if _bomb_shake_timer <= 0.0001:
			_bomb_shake_timer = 0.0
			_bomb_shake_amp_px = 0.0
			if _shake_px <= 0.01:
				_shake_offset_3d = Vector3.ZERO
	elif _shake_px > 0.01:
		_shake_phase += delta * 68.0
		var mag := _shake_px * WORLD_SCALE
		_shake_offset_3d = Vector3(sin(_shake_phase * 1.7) * mag, 0.0, cos(_shake_phase * 2.3) * mag * 0.7)
		_shake_px = maxf(0.0, _shake_px - EnemyMotionFx.SHAKE_DECAY * delta)
	else:
		_shake_px = 0.0
		_shake_offset_3d = Vector3.ZERO
	if _hitstop_timer > 0.0:
		_hitstop_timer = maxf(0.0, _hitstop_timer - delta)
		return 0.0
	return delta


## ---------------------------------------------------------------- Hit blood/sparks & death gore FX (all pooled)

class ShardSlot:
	var active: bool = false
	var gib_variant: int = -1
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color.WHITE
	var age: float = 0.0
	var life: float = 1.5
	var rest_age: float = 0.0
	var rest_duration: float = 1.5
	var max_life: float = 2.8
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var roll: float = 0.0
	var spin: float = 0.0
	var size: float = 0.10
	var is_large: bool = false
	var is_gib: bool = false
	var resting: bool = false
	var bounces: int = 0
	var born: int = 0
	var color: Color = Color.WHITE


class BloodSlot:
	var active: bool = false
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color("#d33a3d")
	var age: float = 0.0
	var rest_age: float = 0.0
	var rest_duration: float = 0.50
	var max_life: float = 1.60
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var size: float = 0.055
	var roll: float = 0.0
	var yaw: float = 0.0
	var color: Color = Color("#d33a3d")
	var landed: bool = false
	var is_death_spray: bool = false
	var born: int = 0


class FlashSlot:
	var active: bool = false
	var age: float = 0.0
	var size: float = 0.5
	var pos: Vector3 = Vector3.ZERO
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color.WHITE


class TelegraphSlot:
	var sprite: Sprite3D
	var mat: ShaderMaterial
	var active: bool = false
	var age: float = 0.0
	var base_scale: Vector3 = Vector3.ONE
	var pos: Vector3 = Vector3.ZERO
	var radius: float = 18.0
	var enemy_id: String = ""
	var tier: String = "normal"
	var is_elite: bool = false
	var fallback_color: Color = Color.WHITE
	var seed_id: int = 0
	var hit_dir: Vector2 = Vector2.RIGHT
	var born: int = 0


class SparkSlot:
	var active: bool = false
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color.WHITE
	var age: float = 0.0
	var life: float = 0.14
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var roll: float = 0.0
	var size: float = 0.05
	var color: Color = Color.WHITE
	var armored: bool = false
	var born: int = 0


class RingSlot:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var red_black: bool = false
	var visible_now: bool = false
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color.WHITE
	var age: float = 0.0
	var life: float = 0.18
	var delay: float = 0.0
	var start_size: float = 0.3
	var end_size: float = 1.4
	var color: Color = Color.WHITE
	var born: int = 0


class RaySlot:
	var active: bool = false
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color("#1a1a1a")
	var age: float = 0.0
	var life: float = 0.16
	var origin: Vector3 = Vector3.ZERO
	var dir_3d: Vector3 = Vector3.RIGHT
	var speed: float = 3.0
	var length: float = 0.25
	var thickness: float = 0.04
	var yaw: float = 0.0
	var color: Color = Color("#1a1a1a")
	var born: int = 0


class DecalSlot:
	var active: bool = false
	var variant: int = 0
	var xform: Transform3D = Transform3D.IDENTITY
	var render_color: Color = Color.WHITE
	var age: float = 0.0
	var life: float = 2.50
	var size: float = 0.8
	var color: Color = Color.WHITE
	var born: int = 0


var _shard_pool: Array[ShardSlot] = []
var _blood_pool: Array[BloodSlot] = []
var _flash_pool: Array[FlashSlot] = []
var _telegraph_pool: Array[TelegraphSlot] = []
var _spark_pool: Array[SparkSlot] = []
var _ring_pool: Array[RingSlot] = []
var _ray_pool: Array[RaySlot] = []
var _decal_pool: Array[DecalSlot] = []
var _mm_shard_body: MultiMeshInstance3D
var _mm_shard_gibs: Array[MultiMeshInstance3D] = []
var _mm_blood_drop: MultiMeshInstance3D
var _mm_blood_dot: MultiMeshInstance3D
var _mm_flash: MultiMeshInstance3D
var _mm_spark: MultiMeshInstance3D
var _mm_ring_rb: MultiMeshInstance3D
var _mm_ring_fx: MultiMeshInstance3D
var _mm_ray: MultiMeshInstance3D
var _mm_decals: Array[MultiMeshInstance3D] = []
var _fx_batches_dirty: bool = false

var _shard_mesh: QuadMesh
var _plane_fx_mesh: PlaneMesh
static var _cached_fx_textures_ready: bool = false
static var _cached_tex_shard_outlined: Texture2D
static var _cached_tex_gib_variants: Array[Texture2D] = []
static var _cached_tex_blood_drop: Texture2D
static var _cached_tex_blood_dot: Texture2D
static var _cached_tex_ring_fx: Texture2D
static var _cached_tex_ring_red_black: Texture2D
static var _cached_tex_blood_pool_variants: Array[Texture2D] = []
static var _cached_tex_flash_star: Texture2D

var _tex_shard_outlined: Texture2D
var _tex_gib_variants: Array[Texture2D] = []
var _tex_blood_drop: Texture2D
var _tex_blood_dot: Texture2D
var _tex_ring_fx: Texture2D
var _tex_ring_red_black: Texture2D
var _tex_blood_pool_variants: Array[Texture2D] = []
var _tex_flash_star: Texture2D

var _fx_serial: int = 0
var _shard_active_count: int = 0
var _blood_active_count: int = 0
var _telegraph_active_count: int = 0
var _spark_active_count: int = 0
var _ring_active_count: int = 0
var _ray_active_count: int = 0
var _decal_active_count: int = 0
var _death_bursts_total: int = 0
var _watched_deaths: Dictionary = {}


func active_shard_count() -> int:
	return _shard_active_count


func active_blood_count() -> int:
	return _blood_active_count


func active_telegraph_count() -> int:
	return _telegraph_active_count


func active_spark_count() -> int:
	return _spark_active_count


func active_ring_count() -> int:
	return _ring_active_count


func active_ray_count() -> int:
	return _ray_active_count


func active_decal_count() -> int:
	return _decal_active_count


var _death_watch_container: Node = null


## Connect every enemy's died and damaged signals as soon as it enters the entity container.
func _ensure_death_watch_container() -> void:
	if entities_node == null or not is_instance_valid(entities_node):
		return
	if _death_watch_container == entities_node:
		return
	_death_watch_container = entities_node
	if not entities_node.child_entered_tree.is_connected(_on_entity_child_entered):
		entities_node.child_entered_tree.connect(_on_entity_child_entered)
	for n in entities_node.get_children():
		_on_entity_child_entered(n)


func _on_entity_child_entered(n: Node) -> void:
	if n is Enemy:
		_watch_enemy_death(n as Enemy)


func _watch_enemy_death(e: Enemy) -> void:
	var id := e.get_instance_id()
	if _watched_deaths.has(id):
		return
	_watched_deaths[id] = true
	if not e.died.is_connected(_on_stage_enemy_died):
		e.died.connect(_on_stage_enemy_died)
	if e.has_signal("damaged") and not e.damaged.is_connected(_on_stage_enemy_damaged):
		e.damaged.connect(_on_stage_enemy_damaged)


func _on_stage_enemy_damaged(e: Enemy, _amount: float, hit_dir: Vector2, armor_reduced: bool) -> void:
	if e == null or not is_instance_valid(e):
		return
	_record_enemy_hit(e, hit_dir, armor_reduced)


func _record_enemy_hit(e: Enemy, hit_dir: Vector2, armor_reduced: bool) -> void:
	var id := e.get_instance_id()
	var seq := e._hit_seq
	_enemy_hit_seen_seq[id] = seq
	var now_us := Time.get_ticks_usec()
	if now_us - _hit_fx_budget_us >= 14000:
		_hit_fx_budget_us = now_us
		_hit_fx_events_window = 0
	_hit_fx_events_window += 1
	if _hit_fx_events_window > MAX_HIT_FX_EVENTS_PER_FRAME:
		return
	var px := e.global_position.x * WORLD_SCALE
	var pz := e.global_position.y * WORLD_SCALE
	if not _is_pos_3d_visible_fast(px, pz, 0.8):
		return
	var dir := hit_dir.normalized() if hit_dir.length_squared() > 0.0001 else Vector2.RIGHT
	_hit_fx_serial += 1
	_enemy_hit_fx[id] = {
		"age": 0.0,
		"dir": dir,
		"seed": _hit_fx_serial,
		"seq": seq,
	}
	if _hit_fx_events_window == 1:
		_trigger_camera_kick(dir)
	if _hit_fx_events_window > MAX_HIT_PARTICLES_PER_FRAME:
		return
	var eid := e.enemy_id
	var is_armored := armor_reduced or EnemyMotionFx.is_armored_enemy(eid, e.behavior_type())
	var r := maxf(10.0, e.radius)
	var impact_2d := e.global_position - dir * (r * 0.40)
	var impact_3d := Vector3(impact_2d.x * WORLD_SCALE, r * 1.15 * WORLD_SCALE, impact_2d.y * WORLD_SCALE)
	if is_armored:
		_spawn_hit_sparks(impact_3d, -dir, true, _hit_fx_serial)
	else:
		_spawn_hit_blood(impact_3d, dir, _hit_fx_serial)


func _spawn_hit_sparks(origin: Vector3, bounce_dir_2d: Vector2, armored: bool, seed_v: int) -> void:
	_ensure_shard_pool()
	var count := EnemyMotionFx.hit_spark_count_for(seed_v)
	var colors := EnemyMotionFx.hit_spark_colors(armored)
	var base_ang := atan2(bounce_dir_2d.y, bounce_dir_2d.x)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 31 + 7
	for i in count:
		var sp := _acquire_spark()
		var spread := rng.randf_range(-0.95, 0.95)
		var ang := base_ang + spread
		var spd := rng.randf_range(2.8, 5.6) * (1.15 if armored else 1.0)
		sp.active = true
		sp.age = 0.0
		sp.life = EnemyMotionFx.HIT_SPARK_LIFE * rng.randf_range(0.85, 1.15)
		sp.pos = origin + Vector3(cos(ang), rng.randf_range(-0.15, 0.25), sin(ang)) * 0.04
		sp.vel = Vector3(cos(ang) * spd, rng.randf_range(1.0, 2.6), sin(ang) * spd)
		sp.roll = rng.randf_range(0.0, TAU)
		sp.size = rng.randf_range(4.4, 7.2) * WORLD_SCALE
		sp.color = colors[i % colors.size()]
		sp.armored = armored
		sp.born = _fx_serial
		_fx_serial += 1
		_spark_active_count += 1
		_place_spark(sp)
		_fx_batches_dirty = true


func _spawn_hit_blood(origin: Vector3, hit_dir_2d: Vector2, seed_v: int) -> void:
	_ensure_shard_pool()
	var count := EnemyMotionFx.hit_blood_count_for(seed_v)
	var colors := EnemyMotionFx.blood_drop_colors()
	var base_ang := atan2(hit_dir_2d.y, hit_dir_2d.x)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 47 + 13
	for i in count:
		var bl := _acquire_blood()
		var spread := rng.randf_range(-0.72, 0.72)
		var ang := base_ang + spread
		var spd := rng.randf_range(3.0, 5.8)
		bl.active = true
		bl.age = 0.0
		bl.rest_age = 0.0
		bl.rest_duration = rng.randf_range(EnemyMotionFx.HIT_BLOOD_REST_MIN, EnemyMotionFx.HIT_BLOOD_REST_MAX)
		bl.max_life = bl.rest_duration + 0.90
		bl.landed = false
		bl.is_death_spray = false
		bl.pos = origin + Vector3(cos(ang), rng.randf_range(-0.12, 0.28), sin(ang)) * 0.04
		bl.vel = Vector3(cos(ang) * spd, rng.randf_range(1.4, 3.2), sin(ang) * spd)
		bl.size = rng.randf_range(4.2, 6.8) * WORLD_SCALE
		bl.yaw = -ang
		bl.roll = rng.randf_range(-0.4, 0.4)
		bl.color = colors[i % colors.size()]
		bl.born = _fx_serial
		_fx_serial += 1
		_blood_active_count += 1
		_place_blood(bl)
		_fx_batches_dirty = true


func _spawn_death_blood_spray(center: Vector3, hit_dir_2d: Vector2, r: float, big: bool, seed_v: int) -> void:
	_ensure_shard_pool()
	var count := EnemyMotionFx.blood_spray_count_for("boss" if big else "normal", big, seed_v)
	var colors := EnemyMotionFx.blood_drop_colors()
	var has_dir := hit_dir_2d.length_squared() > 0.0001
	var base_ang := atan2(hit_dir_2d.y, hit_dir_2d.x) if has_dir else 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 59 + 29
	for i in count:
		var bl := _acquire_blood()
		var ang: float
		if has_dir and (i % 5 != 4):
			# Directional fan along the killing shot direction (~80% forward spray)
			ang = base_ang + rng.randf_range(-0.72, 0.72)
		else:
			ang = rng.randf_range(0.0, TAU)
		var spd := rng.randf_range(4.2, 8.2) * (1.28 if big else 1.0) * clampf(r / 18.0, 0.85, 1.8)
		bl.active = true
		bl.age = 0.0
		bl.rest_age = 0.0
		bl.rest_duration = rng.randf_range(EnemyMotionFx.DEATH_BLOOD_REST_MIN, EnemyMotionFx.DEATH_BLOOD_REST_MAX)
		bl.max_life = bl.rest_duration + 1.0
		bl.landed = false
		bl.is_death_spray = true
		bl.pos = center + Vector3(cos(ang), rng.randf_range(-0.15, 0.35), sin(ang)) * (r * 0.32 * WORLD_SCALE)
		bl.vel = Vector3(cos(ang) * spd, rng.randf_range(1.6, 4.0) * (1.15 if big else 1.0), sin(ang) * spd * 0.90)
		bl.size = rng.randf_range(5.0, 8.4) * (1.22 if big else 1.0) * WORLD_SCALE
		bl.yaw = -ang
		bl.roll = rng.randf_range(-0.35, 0.35)
		bl.color = colors[i % colors.size()]
		bl.born = _fx_serial
		_fx_serial += 1
		_blood_active_count += 1
		_place_blood(bl)
		_fx_batches_dirty = true


func _on_stage_enemy_died(e: Enemy) -> void:
	if e == null or not is_instance_valid(e):
		return
	_spawn_death_burst(e)


## Backup: a killed enemy stays in the tree (dead) until the deferred free, so a
## death whose signal was missed is still caught here. Burrowed escapes are skipped.
func _scan_dead_enemies_for_burst() -> void:
	if entities_node == null or not is_instance_valid(entities_node):
		return
	for n in entities_node.get_children():
		if not (n is Enemy):
			continue
		var e := n as Enemy
		if e.is_alive() or bool(e.get("burrowed")):
			continue
		if _burst_done.has(e.get_instance_id()):
			continue
		_spawn_death_burst(e)


func _spawn_death_burst(e: Enemy) -> void:
	var id := e.get_instance_id()
	if _burst_done.has(id):
		return
	_burst_done[id] = true
	_death_bursts_total += 1
	_ensure_shard_pool()

	var eid := EnemyStageVisuals.enemy_visual_id(e)
	var tier := str(e.get("tier"))
	var elite := EnemyStageVisuals.is_enemy_elite(e)
	var r := maxf(10.0, e.radius)
	var pos := Vector3(e.global_position.x * WORLD_SCALE, 0.0, e.global_position.y * WORLD_SCALE)

	var slot := _acquire_telegraph()
	slot.active = true
	slot.age = 0.0
	slot.pos = pos
	slot.radius = r
	slot.enemy_id = eid
	slot.tier = tier
	slot.is_elite = elite
	slot.fallback_color = e.color
	slot.seed_id = id
	var hdir_v: Variant = e.get("last_hit_dir")
	slot.hit_dir = (hdir_v as Vector2).normalized() if (hdir_v is Vector2 and (hdir_v as Vector2).length_squared() > 0.0001) else Vector2.RIGHT
	slot.born = _fx_serial
	_fx_serial += 1

	var tex: Texture2D
	if not eid.is_empty():
		tex = EnemyStageVisuals.get_texture(eid, elite, bool(e.get("asleep")))
		var s := EnemyStageVisuals.sprite_scale_for(r, tex)
		slot.base_scale = Vector3(s, s, 1.0)
		slot.sprite.offset = EnemyStageVisuals.sprite_offset_for(tex)
		var face_v: Variant = e.get("facing_dir")
		slot.sprite.flip_h = (face_v is Vector2 and (face_v as Vector2).x < -0.15)
	else:
		tex = _tex_enemy
		var s := (r * 2.2) / 64.0
		slot.base_scale = Vector3(s, s, 1.0)
		slot.sprite.offset = Vector2(0.0, 30.0)
		slot.sprite.flip_h = false
	slot.sprite.texture = tex
	slot.sprite.global_position = pos
	slot.sprite.scale = slot.base_scale
	slot.mat.set_shader_parameter("sprite_tex", tex)
	slot.mat.set_shader_parameter("modulate_color", Color.WHITE)
	slot.mat.set_shader_parameter("flash_color", Color.WHITE)
	var p0 := EnemyMotionFx.death_telegraph_pose(0.0)
	slot.mat.set_shader_parameter("flash_amount", float(p0["flash_amount"]))
	slot.mat.set_shader_parameter("invert_amount", float(p0["invert_amount"]))
	slot.sprite.visible = true
	_telegraph_active_count += 1


func _execute_death_explosion(t_slot: TelegraphSlot) -> void:
	var r := t_slot.radius
	var tier := t_slot.tier
	var elite := t_slot.is_elite
	var eid := t_slot.enemy_id
	var id := t_slot.seed_id
	var big := EnemyMotionFx.is_big_death(tier, elite)
	var center := Vector3(t_slot.pos.x, r * 1.1 * WORLD_SCALE, t_slot.pos.z)

	_spawn_death_flash(center, r * (1.45 if big else 1.05))

	var palette := EnemyMotionFx.shard_palette(eid)
	if palette.is_empty():
		palette = PackedColorArray([t_slot.fallback_color, EnemyMotionFx.OUTLINE_INK])

	# 1. Chunky 2px-outlined meat chunks / gibs (~78%) + enemy body shards (~22%)
	var want := EnemyMotionFx.shard_count_for(tier, elite, id)
	var gib_count := int(round(float(want) * EnemyMotionFx.GIB_RATIO))
	var large_gib_count := maxi(3, int(round(float(gib_count) * 0.45)))
	var rng := RandomNumberGenerator.new()
	rng.seed = id
	var hit_ang := atan2(t_slot.hit_dir.y, t_slot.hit_dir.x)
	for i in want:
		var slot := _acquire_shard()
		var is_gib := i < gib_count
		var is_large := is_gib and (i < large_gib_count)
		# Slight bias along killing shot direction mixed with full 360 burst.
		var ang := TAU * float(i) / float(want) + rng.randf_range(-0.26, 0.26)
		if is_gib and (i % 3 == 0):
			ang = hit_ang + rng.randf_range(-0.95, 0.95)
		var spd := rng.randf_range(3.1, 6.2) * (1.32 if big else 1.0) * clampf(r / 18.0, 0.80, 2.0)
		if is_large:
			spd *= 0.86
		var rest_dur := EnemyMotionFx.gib_rest_duration_for(id + i * 37)
		slot.active = true
		slot.age = 0.0
		slot.rest_age = 0.0
		slot.rest_duration = rest_dur
		slot.life = rest_dur
		slot.max_life = rest_dur + 1.15
		slot.resting = false
		slot.bounces = 0
		slot.is_gib = is_gib
		slot.is_large = is_large
		slot.pos = center + Vector3(cos(ang), rng.randf_range(-0.15, 0.45), sin(ang)) * (r * 0.42 * WORLD_SCALE)
		slot.vel = Vector3(cos(ang) * spd, rng.randf_range(2.8, 5.4) * (1.18 if big else 1.0), sin(ang) * spd * 0.88)
		slot.roll = rng.randf_range(0.0, TAU)
		slot.spin = rng.randf_range(-17.0, 17.0) * (0.72 if is_large else 1.15)
		var px := rng.randf_range(11.5, 17.5) if is_large else (rng.randf_range(7.2, 11.2) if is_gib else rng.randf_range(5.8, 9.2))
		px *= (1.26 if big else 1.0)
		slot.size = px * WORLD_SCALE * clampf(r / 18.0, 0.85, 1.85)
		if is_gib:
			slot.gib_variant = rng.randi_range(0, _tex_gib_variants.size() - 1)
			slot.color = Color.WHITE
		else:
			slot.gib_variant = -1
			slot.color = palette[rng.randi_range(0, palette.size() - 1)]
		slot.born = _fx_serial
		_fx_serial += 1
		_shard_active_count += 1
		_place_shard(slot)
		_fx_batches_dirty = true

	# 2. Directional high-speed blood spray along killing bullet direction
	_spawn_death_blood_spray(center, t_slot.hit_dir, r, big, id)

	# 3. Persistent high-contrast crimson blood pool + radial splatter (2.0~3.0s)
	_spawn_death_decal(t_slot.pos, r, big, id)

	# 4. High-contrast red-black shockwave ring(s): single for normal, giant double for elite/sin/boss
	_spawn_death_ring(t_slot.pos, r * 0.72 * WORLD_SCALE, r * (3.6 if big else 2.8) * WORLD_SCALE, Color.WHITE, 0.0, true)
	if big:
		_spawn_death_ring(t_slot.pos, r * 1.05 * WORLD_SCALE, r * 5.0 * WORLD_SCALE, EnemyMotionFx.BLOOD_BRIGHT, 0.032, false)

	# 5. Short radial burst rays (crimson + bold black ink)
	_spawn_death_rays(center, r, big, EnemyMotionFx.OUTLINE_INK, EnemyMotionFx.BLOOD_BRIGHT, id)

	# 6. Heavy screen shake + safe visual hitstop (normal light hitstop + big heavy hitstop)
	_trigger_screen_shake(big)
	_trigger_hitstop(big)


func _acquire_shard() -> ShardSlot:
	var oldest: ShardSlot = null
	for s in _shard_pool:
		if not s.active:
			return s
		if oldest == null or s.born < oldest.born:
			oldest = s
	oldest.active = false
	_shard_active_count -= 1
	return oldest


func _acquire_blood() -> BloodSlot:
	var oldest: BloodSlot = null
	for bl in _blood_pool:
		if not bl.active:
			return bl
		if oldest == null or bl.born < oldest.born:
			oldest = bl
	oldest.active = false
	_blood_active_count -= 1
	return oldest


func _acquire_telegraph() -> TelegraphSlot:
	var oldest: TelegraphSlot = null
	for t in _telegraph_pool:
		if not t.active:
			return t
		if oldest == null or t.born < oldest.born:
			oldest = t
	oldest.active = false
	oldest.sprite.visible = false
	_telegraph_active_count -= 1
	return oldest


func _acquire_spark() -> SparkSlot:
	var oldest: SparkSlot = null
	for sp in _spark_pool:
		if not sp.active:
			return sp
		if oldest == null or sp.born < oldest.born:
			oldest = sp
	oldest.active = false
	_spark_active_count -= 1
	return oldest


func _acquire_ring() -> RingSlot:
	var oldest: RingSlot = null
	for rg in _ring_pool:
		if not rg.active:
			return rg
		if oldest == null or rg.born < oldest.born:
			oldest = rg
	oldest.active = false
	_ring_active_count -= 1
	return oldest


func _acquire_ray() -> RaySlot:
	var oldest: RaySlot = null
	for ry in _ray_pool:
		if not ry.active:
			return ry
		if oldest == null or ry.born < oldest.born:
			oldest = ry
	oldest.active = false
	_ray_active_count -= 1
	return oldest


func _acquire_decal() -> DecalSlot:
	var oldest: DecalSlot = null
	var free_slot: DecalSlot = null
	for dc in _decal_pool:
		if not dc.active:
			if free_slot == null:
				free_slot = dc
		elif oldest == null or dc.born < oldest.born:
			oldest = dc
	if free_slot != null and _decal_active_count < _quality_max_blood_decals:
		return free_slot
	if oldest != null:
		oldest.active = false
		_decal_active_count -= 1
		_fx_batches_dirty = true
		return oldest
	return free_slot if free_slot != null else _decal_pool[0]


func _spawn_death_flash(center: Vector3, r: float) -> void:
	var pick: FlashSlot = null
	for f in _flash_pool:
		if not f.active:
			pick = f
			break
	if pick == null:
		pick = _flash_pool[0]
		for f in _flash_pool:
			if f.age > pick.age:
				pick = f
	if not pick.active:
		_flash_active_count += 1
	pick.active = true
	pick.age = 0.0
	pick.size = r * 3.5 * WORLD_SCALE
	pick.pos = center
	pick.xform = Transform3D(_camera_basis() * Basis.from_scale(Vector3(pick.size, pick.size, 1.0)), center)
	pick.render_color = Color(1.0, 1.0, 1.0, 0.98)
	_fx_batches_dirty = true


func _spawn_death_decal(pos: Vector3, r: float, big: bool, seed_v: int) -> void:
	var dc := _acquire_decal()
	dc.active = true
	dc.age = 0.0
	dc.life = EnemyMotionFx.decal_life_for(seed_v)
	dc.size = r * (4.8 if big else 3.1) * WORLD_SCALE
	dc.color = Color.WHITE
	dc.born = _fx_serial
	_fx_serial += 1
	dc.variant = absi(seed_v) % _tex_blood_pool_variants.size()
	var yaw := float(absi(seed_v * 73) % 360) * PI / 180.0
	dc.xform = Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(dc.size, 1.0, dc.size)), Vector3(pos.x, 0.017, pos.z))
	dc.render_color = Color(1.0, 1.0, 1.0, 0.92)
	_decal_active_count += 1
	_fx_batches_dirty = true


func _spawn_death_ring(pos: Vector3, start_s: float, end_s: float, col: Color, delay: float, red_black: bool = false) -> void:
	var rg := _acquire_ring()
	rg.active = true
	rg.age = 0.0
	rg.life = EnemyMotionFx.RING_LIFE
	rg.delay = delay
	rg.start_size = start_s
	rg.end_size = end_s
	rg.color = col
	rg.born = _fx_serial
	_fx_serial += 1
	rg.red_black = red_black
	rg.pos = Vector3(pos.x, 0.036, pos.z)
	rg.xform = Transform3D(Basis.from_scale(Vector3(start_s, 1.0, start_s)), rg.pos)
	rg.render_color = Color(col.r, col.g, col.b, 0.96)
	rg.visible_now = delay <= 0.0
	_ring_active_count += 1
	_fx_batches_dirty = true


func _spawn_death_rays(center: Vector3, r: float, big: bool, primary_col: Color, accent_col: Color, seed_v: int) -> void:
	var count := EnemyMotionFx.ray_count_for("boss" if big else "normal", big, seed_v)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 17 + 3
	for i in count:
		var ry := _acquire_ray()
		var ang := TAU * float(i) / float(count) + rng.randf_range(-0.22, 0.22)
		ry.active = true
		ry.age = 0.0
		ry.life = EnemyMotionFx.RAY_LIFE * rng.randf_range(0.9, 1.1)
		ry.origin = Vector3(center.x, 0.042, center.z)
		ry.dir_3d = Vector3(cos(ang), 0.0, sin(ang))
		ry.speed = rng.randf_range(3.0, 5.2) * (1.35 if big else 1.0)
		ry.length = rng.randf_range(0.24, 0.42) * (1.38 if big else 1.0) * clampf(r / 18.0, 0.8, 1.8)
		ry.thickness = rng.randf_range(0.042, 0.064) * (1.25 if big else 1.0)
		ry.yaw = -ang
		ry.color = accent_col if (i % 2 == 1) else primary_col
		ry.born = _fx_serial
		_fx_serial += 1
		_ray_active_count += 1
		_place_ray(ry)
		_fx_batches_dirty = true


func _make_fx_multimesh(
	batch_name: String,
	mesh: Mesh,
	max_instances: int,
	tex: Texture2D = null,
	depth_draw_disabled: bool = false,
	billboard: bool = false
) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = batch_name
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = max_instances
	mm.visible_instance_count = 0
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if depth_draw_disabled:
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	if tex != null:
		mat.albedo_texture = tex
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	_entity_root.add_child(mmi)
	return mmi


func _ensure_shard_pool() -> void:
	if not _shard_pool.is_empty():
		return
	_shard_mesh = QuadMesh.new()
	_shard_mesh.size = Vector2.ONE
	_plane_fx_mesh = PlaneMesh.new()
	_plane_fx_mesh.size = Vector2.ONE
	if not _cached_fx_textures_ready:
		_cached_tex_shard_outlined = _bake_outlined_shard_tex()
		_cached_tex_gib_variants = _bake_gib_textures()
		_cached_tex_blood_drop = _bake_blood_drop_tex()
		_cached_tex_blood_dot = _bake_blood_dot_tex()
		_cached_tex_ring_fx = _bake_ring_fx_tex()
		_cached_tex_ring_red_black = _bake_ring_red_black_tex()
		_cached_tex_blood_pool_variants = _bake_blood_pool_textures()
		_cached_tex_flash_star = _bake_flash_tex()
		_cached_fx_textures_ready = true
	_tex_shard_outlined = _cached_tex_shard_outlined
	_tex_gib_variants = _cached_tex_gib_variants
	_tex_blood_drop = _cached_tex_blood_drop
	_tex_blood_dot = _cached_tex_blood_dot
	_tex_ring_fx = _cached_tex_ring_fx
	_tex_ring_red_black = _cached_tex_ring_red_black
	_tex_blood_pool_variants = _cached_tex_blood_pool_variants
	_tex_flash_star = _cached_tex_flash_star

	# Consolidate all 7 FX pools (~1,056 individual MeshInstance3D nodes) into 15 MultiMeshInstance3D batches.
	_mm_shard_body = _make_fx_multimesh("FxShardBodyBatch", _shard_mesh, EnemyMotionFx.SHARD_POOL_CAP, _tex_shard_outlined)
	_mm_shard_gibs.clear()
	for gv in range(_tex_gib_variants.size()):
		_mm_shard_gibs.append(_make_fx_multimesh("FxShardGibBatch_%d" % gv, _shard_mesh, EnemyMotionFx.SHARD_POOL_CAP, _tex_gib_variants[gv]))
	_mm_blood_drop = _make_fx_multimesh("FxBloodDropBatch", _shard_mesh, EnemyMotionFx.BLOOD_POOL_CAP, _tex_blood_drop, true)
	_mm_blood_dot = _make_fx_multimesh("FxBloodDotBatch", _plane_fx_mesh, EnemyMotionFx.BLOOD_POOL_CAP, _tex_blood_dot, true)
	_mm_flash = _make_fx_multimesh("FxFlashBatch", _shard_mesh, EnemyMotionFx.FLASH_POOL_CAP, _tex_flash_star)
	_mm_spark = _make_fx_multimesh("FxSparkBatch", _shard_mesh, EnemyMotionFx.HIT_SPARK_POOL_CAP, _tex_flash_star)
	_mm_ring_rb = _make_fx_multimesh("FxRingRedBlackBatch", _plane_fx_mesh, EnemyMotionFx.RING_POOL_CAP, _tex_ring_red_black, true)
	_mm_ring_fx = _make_fx_multimesh("FxRingBatch", _plane_fx_mesh, EnemyMotionFx.RING_POOL_CAP, _tex_ring_fx, true)
	_mm_ray = _make_fx_multimesh("FxRayBatch", _plane_fx_mesh, EnemyMotionFx.RAY_POOL_CAP, null, true)
	_mm_decals.clear()
	for dv in range(_tex_blood_pool_variants.size()):
		_mm_decals.append(_make_fx_multimesh("FxDecalBatch_%d" % dv, _plane_fx_mesh, EnemyMotionFx.DECAL_POOL_CAP, _tex_blood_pool_variants[dv], true))

	for _i in EnemyMotionFx.SHARD_POOL_CAP:
		_shard_pool.append(ShardSlot.new())
	for _b in EnemyMotionFx.BLOOD_POOL_CAP:
		_blood_pool.append(BloodSlot.new())
	for _j in EnemyMotionFx.FLASH_POOL_CAP:
		_flash_pool.append(FlashSlot.new())

	for _t in EnemyMotionFx.DEATH_TELEGRAPH_POOL_CAP:
		var ts := TelegraphSlot.new()
		ts.sprite = Sprite3D.new()
		ts.sprite.texture = _tex_enemy
		ts.sprite.pixel_size = WORLD_SCALE
		ts.sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		ts.sprite.shaded = false
		ts.sprite.transparent = true
		ts.sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		ts.sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		ts.mat = _make_enemy_flash_material()
		ts.sprite.material_override = ts.mat
		ts.sprite.visible = false
		_entity_root.add_child(ts.sprite)
		_telegraph_pool.append(ts)

	for _k in EnemyMotionFx.HIT_SPARK_POOL_CAP:
		_spark_pool.append(SparkSlot.new())
	for _m in EnemyMotionFx.RING_POOL_CAP:
		_ring_pool.append(RingSlot.new())
	for _q in EnemyMotionFx.RAY_POOL_CAP:
		_ray_pool.append(RaySlot.new())
	for _d in EnemyMotionFx.DECAL_POOL_CAP:
		_decal_pool.append(DecalSlot.new())


static func _bake_flash_tex() -> Texture2D:
	# Pixel burst star: white core with 4 spikes.
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 7.5
	for y in sz:
		for x in sz:
			var dx := absf(float(x) - c)
			var dy := absf(float(y) - c)
			if dx + dy <= 3.5 or (dx <= 0.6 and dy <= 7.0) or (dy <= 0.6 and dx <= 7.0):
				img.set_pixel(x, y, Color(1, 1, 1, 1))
	return ImageTexture.create_from_image(img)


static func _bake_outlined_shard_tex() -> Texture2D:
	# 16x16 chunky pixel shard with a bold 2px black ink outline so colored
	# body shards pop sharply against the light paper ground.
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var ink := EnemyMotionFx.OUTLINE_INK
	for y in sz:
		for x in sz:
			var edge := (x < 2 or x >= sz - 2 or y < 2 or y >= sz - 2)
			var corner := (x == 0 or x == sz - 1) and (y == 0 or y == sz - 1)
			if corner:
				continue
			img.set_pixel(x, y, ink if edge else Color(1, 1, 1, 1))
	return ImageTexture.create_from_image(img)


static func _bake_gib_textures() -> Array[Texture2D]:
	# 4 irregular retro pixel meat/bone chunks: bright red #D33A3D + deep crimson #8C1620
	# + bone white #F5EFE4 specks, wrapped in a bold 2px #1A1A1A black outline.
	var variants: Array[Texture2D] = []
	var shapes := [
		# 0: chunky jagged meat slab
		[[9.5, 9.5, 5.8], [6.2, 8.0, 3.6], [13.2, 11.2, 3.4]],
		# 1: meat hunk with protruding bone chip
		[[9.2, 10.2, 5.4], [13.0, 7.5, 3.4], [6.8, 12.6, 3.0]],
		# 2: ragged torn flesh piece
		[[8.5, 9.5, 5.2], [12.8, 9.2, 4.2], [10.0, 13.0, 3.2]],
		# 3: dark crimson meat clod
		[[10.0, 9.2, 5.6], [6.5, 11.2, 3.8], [13.0, 12.5, 3.0]],
	]
	var sz := 20
	var red_hi := EnemyMotionFx.BLOOD_BRIGHT
	var red_lo := EnemyMotionFx.BLOOD_DARK
	var bone := EnemyMotionFx.BONE_WHITE
	var ink := EnemyMotionFx.OUTLINE_INK
	for s_idx in shapes.size():
		var blobs: Array = shapes[s_idx]
		var mask := PackedByteArray()
		mask.resize(sz * sz)
		for y in range(2, sz - 2):
			for x in range(2, sz - 2):
				for b in blobs:
					var dx := float(x) - float(b[0])
					var dy := float(y) - float(b[1])
					if dx * dx + dy * dy <= float(b[2]) * float(b[2]):
						mask[y * sz + x] = 1
						break
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		for y in sz:
			for x in sz:
				if mask[y * sz + x] == 1:
					var col := red_hi
					if s_idx == 3:
						col = red_lo if (x + y > 17) else red_hi
					else:
						if x + y > 21 or y > 12:
							col = red_lo
					if s_idx == 1 and x >= 11 and x <= 14 and y >= 6 and y <= 9:
						col = bone
					elif (s_idx == 0 or s_idx == 3) and x >= 7 and x <= 8 and y >= 7 and y <= 8:
						col = bone
					img.set_pixel(x, y, col)
				else:
					# 2px bold black ink outline around the silhouette
					var near := false
					for oy in range(-2, 3):
						for ox in range(-2, 3):
							if ox * ox + oy * oy > 5:
								continue
							var nx := x + ox
							var ny := y + oy
							if nx >= 0 and nx < sz and ny >= 0 and ny < sz and mask[ny * sz + nx] == 1:
								near = true
								break
						if near:
							break
					if near:
						img.set_pixel(x, y, ink)
		variants.append(ImageTexture.create_from_image(img))
	return variants


static func _bake_blood_drop_tex() -> Texture2D:
	# 16x16 elongated high-contrast pixel blood droplet (tinted by albedo_color).
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var ink := Color(0.18, 0.04, 0.05, 1.0)
	for y in sz:
		for x in sz:
			var dx := (float(x) - 8.5) / 5.5
			var dy := (float(y) - 7.5) / 3.0
			var d2 := dx * dx + dy * dy
			if d2 <= 0.72:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
			elif d2 <= 1.15:
				img.set_pixel(x, y, ink)
	return ImageTexture.create_from_image(img)


static func _bake_blood_dot_tex() -> Texture2D:
	# 16x16 irregular landed pixel blood splat dot on the ground.
	var sz := 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var blobs := [[8.0, 8.0, 4.4], [5.2, 6.8, 2.3], [11.0, 9.2, 2.2], [11.8, 5.2, 1.4]]
	for y in sz:
		for x in sz:
			for b in blobs:
				var dx := float(x) - float(b[0])
				var dy := float(y) - float(b[1])
				if dx * dx + dy * dy <= float(b[2]) * float(b[2]):
					img.set_pixel(x, y, Color(1, 1, 1, 1))
					break
	return ImageTexture.create_from_image(img)


static func _bake_ring_fx_tex() -> Texture2D:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 31.5
	for y in sz:
		for x in sz:
			var dist := Vector2(float(x) - c, float(y) - c).length()
			if dist >= 24.5 and dist <= 30.5:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
	return ImageTexture.create_from_image(img)


static func _bake_ring_red_black_tex() -> Texture2D:
	# High-contrast red-black shockwave ring: bold #1A1A1A outer rim + #D33A3D crimson inner rim.
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 31.5
	for y in sz:
		for x in sz:
			var dist := Vector2(float(x) - c, float(y) - c).length()
			if dist >= 27.5 and dist <= 31.0:
				img.set_pixel(x, y, EnemyMotionFx.OUTLINE_INK)
			elif dist >= 23.5 and dist < 27.5:
				img.set_pixel(x, y, EnemyMotionFx.BLOOD_BRIGHT)
	return ImageTexture.create_from_image(img)


static func _bake_blood_pool_textures() -> Array[Texture2D]:
	# 3 irregular pixel crimson blood pools + radial splatter droplets with layered dark/bright red.
	var variants: Array[Texture2D] = []
	var pool_sets := [
		[
			[32.0, 32.0, 13.0], [23.0, 27.0, 7.2], [41.0, 30.0, 6.8], [30.0, 42.0, 7.0],
			[15.0, 39.0, 3.6], [48.0, 20.0, 3.4], [46.0, 45.0, 3.8], [18.0, 16.0, 3.0],
			[54.0, 33.0, 2.4], [10.0, 28.0, 2.3], [34.0, 54.0, 2.6],
		],
		[
			[32.0, 32.0, 12.2], [22.0, 35.0, 8.0], [42.0, 27.0, 7.4], [35.0, 41.0, 6.2],
			[14.0, 22.0, 3.4], [50.0, 38.0, 3.6], [24.0, 14.0, 3.0], [44.0, 50.0, 3.2],
			[53.0, 18.0, 2.4], [12.0, 46.0, 2.6], [30.0, 9.0, 2.2],
		],
		[
			[32.0, 32.0, 13.5], [26.0, 23.0, 7.0], [39.0, 38.0, 7.2], [21.0, 37.0, 6.4],
			[46.0, 22.0, 3.8], [16.0, 18.0, 3.2], [50.0, 46.0, 3.4], [13.0, 48.0, 3.0],
			[55.0, 30.0, 2.4], [33.0, 55.0, 2.5], [9.0, 32.0, 2.2],
		],
	]
	var sz := 64
	var red_hi := EnemyMotionFx.BLOOD_BRIGHT
	var red_lo := EnemyMotionFx.BLOOD_DARK
	var edge_dark := Color("#4c0b12")
	for blobs in pool_sets:
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		for y in sz:
			for x in sz:
				var best_norm := 99.0
				for b in blobs:
					var dx := float(x) - float(b[0])
					var dy := float(y) - float(b[1])
					var rad := float(b[2])
					var norm := (dx * dx + dy * dy) / (rad * rad)
					if norm < best_norm:
						best_norm = norm
				if best_norm <= 1.0:
					var col := red_hi if best_norm <= 0.56 else (red_lo if best_norm <= 0.88 else edge_dark)
					img.set_pixel(x, y, col)
		variants.append(ImageTexture.create_from_image(img))
	return variants


func _camera_basis() -> Basis:
	if _camera_3d != null and is_instance_valid(_camera_3d) and _camera_3d.is_inside_tree():
		return _camera_3d.global_transform.basis.orthonormalized()
	return Basis.IDENTITY


func _place_shard(s: ShardSlot) -> void:
	var fade := 1.0
	if s.resting:
		var rt := clampf(s.rest_age / maxf(0.01, s.rest_duration), 0.0, 1.0)
		fade = 1.0 if rt < 0.72 else clampf(1.0 - (rt - 0.72) / 0.28, 0.0, 1.0)
	var shrink := 1.0 if s.is_gib else lerpf(1.0, 0.82, clampf(s.age / maxf(0.1, s.max_life), 0.0, 1.0))
	var b := _camera_basis() * Basis(Vector3(0.0, 0.0, 1.0), s.roll)
	var w := s.size * shrink
	var h := s.size * shrink * (0.90 if s.is_large else 0.78)
	s.xform = Transform3D(b * Basis.from_scale(Vector3(w, h, 1.0)), s.pos)
	s.render_color = Color(s.color.r, s.color.g, s.color.b, fade)


func _place_blood(bl: BloodSlot) -> void:
	if bl.landed:
		var rt := clampf(bl.rest_age / maxf(0.01, bl.rest_duration), 0.0, 1.0)
		var fade := 0.92 if rt < 0.65 else 0.92 * clampf(1.0 - (rt - 0.65) / 0.35, 0.0, 1.0)
		var dot_s := bl.size * 1.45
		bl.xform = Transform3D(Basis(Vector3.UP, bl.yaw) * Basis.from_scale(Vector3(dot_s, 1.0, dot_s)), Vector3(bl.pos.x, 0.020, bl.pos.z))
		bl.render_color = Color(bl.color.r, bl.color.g, bl.color.b, fade)
	else:
		var b := _camera_basis() * Basis(Vector3(0.0, 0.0, 1.0), bl.roll)
		var w := bl.size * 1.95
		var h := bl.size * 0.72
		bl.xform = Transform3D(b * Basis.from_scale(Vector3(w, h, 1.0)), bl.pos)
		bl.render_color = Color(bl.color.r, bl.color.g, bl.color.b, 0.96)


func _place_spark(sp: SparkSlot) -> void:
	var t := clampf(sp.age / sp.life, 0.0, 1.0)
	var fade := 1.0 - t * t
	var shrink := lerpf(1.15, 0.25, t)
	var b := _camera_basis() * Basis(Vector3(0.0, 0.0, 1.0), sp.roll)
	var w := sp.size * shrink
	sp.xform = Transform3D(b * Basis.from_scale(Vector3(w, w, 1.0)), sp.pos)
	sp.render_color = Color(sp.color.r, sp.color.g, sp.color.b, fade)


func _place_ray(ry: RaySlot) -> void:
	var t := clampf(ry.age / ry.life, 0.0, 1.0)
	var dist := ry.speed * ry.age
	var p := ry.origin + ry.dir_3d * (dist + ry.length * 0.5)
	var cur_len := ry.length * lerpf(1.18, 0.45, t)
	var cur_thick := ry.thickness * (1.0 - t * 0.72)
	ry.xform = Transform3D(Basis(Vector3.UP, ry.yaw) * Basis.from_scale(Vector3(cur_len, 1.0, maxf(0.008, cur_thick))), p)
	ry.render_color = Color(ry.color.r, ry.color.g, ry.color.b, (1.0 - t) * 0.96)


func _step_death_fx(delta: float) -> void:
	if _dead_scanned_frame != Engine.get_process_frames():
		_scan_dead_enemies_for_burst()
		_dead_scanned_frame = Engine.get_process_frames()
	if _shard_pool.is_empty():
		return
	if _telegraph_active_count == 0 and _spark_active_count == 0 and _blood_active_count == 0 and _shard_active_count == 0 and _flash_active_count == 0 and _ring_active_count == 0 and _ray_active_count == 0 and _decal_active_count == 0:
		if _fx_batches_dirty:
			_flush_fx_multimeshes()
		return

	# 1. Pre-burst death telegraphs (0.07s swell to 1.25x + solid white / 1-frame invert)
	for ts in _telegraph_pool:
		if not ts.active:
			continue
		ts.age += delta
		var pose := EnemyMotionFx.death_telegraph_pose(ts.age)
		if bool(pose["done"]):
			ts.active = false
			ts.sprite.visible = false
			_telegraph_active_count -= 1
			_execute_death_explosion(ts)
			continue
		var sc := float(pose["scale"])
		ts.sprite.scale = Vector3(ts.base_scale.x * sc, ts.base_scale.y * sc, 1.0)
		ts.mat.set_shader_parameter("flash_amount", float(pose["flash_amount"]))
		ts.mat.set_shader_parameter("invert_amount", float(pose["invert_amount"]))

	# 2. Armored hit sparks
	for sp in _spark_pool:
		if not sp.active:
			continue
		sp.age += delta
		if sp.age >= sp.life:
			sp.active = false
			_spark_active_count -= 1
			continue
		sp.vel.y -= 7.5 * delta
		sp.pos += sp.vel * delta
		sp.pos.y = maxf(0.03, sp.pos.y)
		sp.roll += 12.0 * delta
		_place_spark(sp)

	# 2b. Hit blood droplets & directional death blood spray
	for bl in _blood_pool:
		if not bl.active:
			continue
		bl.age += delta
		if bl.landed:
			bl.rest_age += delta
			if bl.rest_age >= bl.rest_duration or bl.age >= bl.max_life:
				bl.active = false
				_blood_active_count -= 1
				continue
			_place_blood(bl)
		else:
			if bl.age >= bl.max_life:
				bl.active = false
				_blood_active_count -= 1
				continue
			bl.vel.y -= EnemyMotionFx.BLOOD_GRAVITY * delta
			bl.pos += bl.vel * delta
			if bl.pos.y <= 0.022:
				bl.pos.y = 0.020
				bl.vel = Vector3.ZERO
				bl.landed = true
				bl.rest_age = 0.0
			_place_blood(bl)

	# 3. Chunky 2px-outlined meat gibs & body shards: bounce 1~2x, slide, rest 1.2~1.8s, fade
	for s in _shard_pool:
		if not s.active:
			continue
		s.age += delta
		if s.resting:
			s.rest_age += delta
			if s.rest_age >= s.rest_duration or s.age >= s.max_life:
				s.active = false
				_shard_active_count -= 1
				continue
			_place_shard(s)
		else:
			if s.age >= s.max_life:
				s.active = false
				_shard_active_count -= 1
				continue
			s.vel.y -= EnemyMotionFx.SHARD_GRAVITY * delta
			s.pos += s.vel * delta
			if s.pos.y <= 0.028:
				s.pos.y = 0.028
				if s.bounces < 2 and s.vel.y < -0.55:
					s.vel.y = -s.vel.y * EnemyMotionFx.SHARD_BOUNCE_RESTITUTION
					s.vel.x *= EnemyMotionFx.SHARD_BOUNCE_FRICTION
					s.vel.z *= EnemyMotionFx.SHARD_BOUNCE_FRICTION
					s.spin *= 0.60
					s.bounces += 1
				else:
					s.vel.y = 0.0
					var slide_k := exp(-EnemyMotionFx.SHARD_SLIDE_DAMP * delta)
					s.vel.x *= slide_k
					s.vel.z *= slide_k
					s.spin *= slide_k
					if s.vel.x * s.vel.x + s.vel.z * s.vel.z < 0.03:
						s.vel = Vector3.ZERO
						s.spin = 0.0
						s.resting = true
						s.rest_age = 0.0
			s.roll += s.spin * delta
			_place_shard(s)

	# 4. Short white burst stars
	for f in _flash_pool:
		if not f.active:
			continue
		f.age += delta
		if f.age >= EnemyMotionFx.FLASH_LIFE:
			f.active = false
			_flash_active_count = maxi(0, _flash_active_count - 1)
			continue
		var k := 1.0 + f.age / EnemyMotionFx.FLASH_LIFE * 0.78
		var b := _camera_basis()
		f.xform = Transform3D(b * Basis.from_scale(Vector3(f.size * k, f.size * k, 1.0)), f.pos)
		f.render_color = Color(1.0, 1.0, 1.0, 0.98 * (1.0 - f.age / EnemyMotionFx.FLASH_LIFE))

	# 5. Red-black shockwave rings
	for rg in _ring_pool:
		if not rg.active:
			continue
		if rg.delay > 0.0:
			rg.delay -= delta
			if rg.delay <= 0.0:
				rg.visible_now = true
			continue
		rg.age += delta
		if rg.age >= rg.life:
			rg.active = false
			rg.visible_now = false
			_ring_active_count -= 1
			continue
		var t := clampf(rg.age / rg.life, 0.0, 1.0)
		var ease_out := 1.0 - (1.0 - t) * (1.0 - t)
		var sc := lerpf(rg.start_size, rg.end_size, ease_out)
		rg.xform = Transform3D(Basis.from_scale(Vector3(sc, 1.0, sc)), rg.pos)
		rg.render_color = Color(rg.color.r, rg.color.g, rg.color.b, (1.0 - t) * 0.96)

	# 6. Radial burst rays
	for ry in _ray_pool:
		if not ry.active:
			continue
		ry.age += delta
		if ry.age >= ry.life:
			ry.active = false
			_ray_active_count -= 1
			continue
		_place_ray(ry)

	# 7. Ground crimson blood pool decals (2.0~3.0s)
	for dc in _decal_pool:
		if not dc.active:
			continue
		dc.age += delta
		if dc.age >= dc.life:
			dc.active = false
			_decal_active_count -= 1
			continue
		var t := clampf(dc.age / dc.life, 0.0, 1.0)
		var alpha := 0.92 if t < 0.70 else 0.92 * clampf(1.0 - (t - 0.70) / 0.30, 0.0, 1.0)
		dc.render_color = Color(dc.color.r, dc.color.g, dc.color.b, alpha)

	_flush_fx_multimeshes()


func _flush_fx_multimeshes() -> void:
	_fx_batches_dirty = false
	if _mm_shard_body == null:
		return
	var fx_culled := 0

	# Shards & Gibs
	var sb_n := 0
	var gib_counts: PackedInt32Array = PackedInt32Array()
	gib_counts.resize(_mm_shard_gibs.size())
	var sb_mm := _mm_shard_body.multimesh
	if _shard_active_count > 0:
		for s in _shard_pool:
			if not s.active:
				continue
			if not _is_pos_3d_visible_fast(s.xform.origin.x, s.xform.origin.z, 0.5):
				fx_culled += 1
				continue
			if s.gib_variant >= 0 and s.gib_variant < _mm_shard_gibs.size():
				var gv := s.gib_variant
				var gi := gib_counts[gv]
				var gmm := _mm_shard_gibs[gv].multimesh
				gmm.set_instance_transform(gi, s.xform)
				gmm.set_instance_color(gi, s.render_color)
				gib_counts[gv] = gi + 1
			else:
				sb_mm.set_instance_transform(sb_n, s.xform)
				sb_mm.set_instance_color(sb_n, s.render_color)
				sb_n += 1
	sb_mm.visible_instance_count = sb_n
	_mm_shard_body.visible = sb_n > 0
	for gv in range(_mm_shard_gibs.size()):
		var cnt := gib_counts[gv]
		_mm_shard_gibs[gv].multimesh.visible_instance_count = cnt
		_mm_shard_gibs[gv].visible = cnt > 0

	# Blood droplets & landed dots
	var bd_n := 0
	var bt_n := 0
	var bd_mm := _mm_blood_drop.multimesh
	var bt_mm := _mm_blood_dot.multimesh
	if _blood_active_count > 0:
		for bl in _blood_pool:
			if not bl.active:
				continue
			if not _is_pos_3d_visible_fast(bl.xform.origin.x, bl.xform.origin.z, 0.5):
				fx_culled += 1
				continue
			if bl.landed:
				bt_mm.set_instance_transform(bt_n, bl.xform)
				bt_mm.set_instance_color(bt_n, bl.render_color)
				bt_n += 1
			else:
				bd_mm.set_instance_transform(bd_n, bl.xform)
				bd_mm.set_instance_color(bd_n, bl.render_color)
				bd_n += 1
	bd_mm.visible_instance_count = bd_n
	_mm_blood_drop.visible = bd_n > 0
	bt_mm.visible_instance_count = bt_n
	_mm_blood_dot.visible = bt_n > 0

	# Flashes
	var fl_n := 0
	var fl_mm := _mm_flash.multimesh
	if _flash_active_count > 0:
		for f in _flash_pool:
			if not f.active:
				continue
			if not _is_pos_3d_visible_fast(f.xform.origin.x, f.xform.origin.z, 0.6):
				fx_culled += 1
				continue
			fl_mm.set_instance_transform(fl_n, f.xform)
			fl_mm.set_instance_color(fl_n, f.render_color)
			fl_n += 1
	fl_mm.visible_instance_count = fl_n
	_mm_flash.visible = fl_n > 0

	# Sparks
	var sp_n := 0
	var sp_mm := _mm_spark.multimesh
	if _spark_active_count > 0:
		for sp in _spark_pool:
			if not sp.active:
				continue
			if not _is_pos_3d_visible_fast(sp.xform.origin.x, sp.xform.origin.z, 0.5):
				fx_culled += 1
				continue
			sp_mm.set_instance_transform(sp_n, sp.xform)
			sp_mm.set_instance_color(sp_n, sp.render_color)
			sp_n += 1
	sp_mm.visible_instance_count = sp_n
	_mm_spark.visible = sp_n > 0

	# Rings
	var rrb_n := 0
	var rfx_n := 0
	var rrb_mm := _mm_ring_rb.multimesh
	var rfx_mm := _mm_ring_fx.multimesh
	if _ring_active_count > 0:
		for rg in _ring_pool:
			if not rg.active or not rg.visible_now:
				continue
			if not _is_pos_3d_visible_fast(rg.xform.origin.x, rg.xform.origin.z, 1.0):
				fx_culled += 1
				continue
			if rg.red_black:
				rrb_mm.set_instance_transform(rrb_n, rg.xform)
				rrb_mm.set_instance_color(rrb_n, rg.render_color)
				rrb_n += 1
			else:
				rfx_mm.set_instance_transform(rfx_n, rg.xform)
				rfx_mm.set_instance_color(rfx_n, rg.render_color)
				rfx_n += 1
	rrb_mm.visible_instance_count = rrb_n
	_mm_ring_rb.visible = rrb_n > 0
	rfx_mm.visible_instance_count = rfx_n
	_mm_ring_fx.visible = rfx_n > 0

	# Rays
	var ry_n := 0
	var ry_mm := _mm_ray.multimesh
	if _ray_active_count > 0:
		for ry in _ray_pool:
			if not ry.active:
				continue
			if not _is_pos_3d_visible_fast(ry.xform.origin.x, ry.xform.origin.z, 1.5):
				fx_culled += 1
				continue
			ry_mm.set_instance_transform(ry_n, ry.xform)
			ry_mm.set_instance_color(ry_n, ry.render_color)
			ry_n += 1
	ry_mm.visible_instance_count = ry_n
	_mm_ray.visible = ry_n > 0

	# Decals
	var dc_counts: PackedInt32Array = PackedInt32Array()
	dc_counts.resize(_mm_decals.size())
	if _decal_active_count > 0:
		for dc in _decal_pool:
			if not dc.active:
				continue
			if not _is_pos_3d_visible_fast(dc.xform.origin.x, dc.xform.origin.z, 0.8):
				fx_culled += 1
				continue
			var dv := clampi(dc.variant, 0, _mm_decals.size() - 1)
			var di := dc_counts[dv]
			var dmm := _mm_decals[dv].multimesh
			dmm.set_instance_transform(di, dc.xform)
			dmm.set_instance_color(di, dc.render_color)
			dc_counts[dv] = di + 1
	for dv in range(_mm_decals.size()):
		var cnt := dc_counts[dv]
		_mm_decals[dv].multimesh.visible_instance_count = cnt
		_mm_decals[dv].visible = cnt > 0
	last_culled_fx = fx_culled


func _get_enemy_vis(idx: int) -> EnemyVis3D:
	while _enemy_pool.size() <= idx:
		var v := EnemyVis3D.new()
		v.sprite = Sprite3D.new()
		v.sprite.texture = _tex_enemy
		v.sprite.pixel_size = WORLD_SCALE
		v.sprite.offset = Vector2(0.0, 30.0)
		v.sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		v.sprite.shaded = false
		v.sprite.transparent = true
		v.sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		v.sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		v.flash_mat = _make_enemy_flash_material()
		v.sprite.material_override = v.flash_mat
		_entity_root.add_child(v.sprite)

		v.shadow = _VisualTransformProxy.new()
		v.elite_ring = _VisualTransformProxy.new()

		if _mm_enemy_hp_bg == null:
			var q_bg := QuadMesh.new()
			q_bg.size = Vector2(0.48, 0.07)
			_mm_enemy_hp_bg = _make_fx_multimesh("EnemyHpBgBatch", q_bg, ENEMY_HP_BAR_MAX_INSTANCES, null, false, true)
			var q_fill := QuadMesh.new()
			q_fill.size = Vector2(0.46, 0.05)
			_mm_enemy_hp_fill = _make_fx_multimesh("EnemyHpFillBatch", q_fill, ENEMY_HP_BAR_MAX_INSTANCES, null, false, true)
		_enemy_pool.append(v)
	return _enemy_pool[idx]


func _sync_turrets() -> void:
	var idx := 0
	if turret_system != null and is_instance_valid(turret_system):
		for n in turret_system.turret_nodes():
			if n == null or not is_instance_valid(n) or not (n is Node2D):
				continue
			var spr := _get_pooled_sprite(_turret_pool, idx, _tex_turret, 28.0)
			idx += 1
			var p2 := (n as Node2D).global_position
			spr.visible = true
			spr.global_position = Vector3(p2.x * WORLD_SCALE, 0.0, p2.y * WORLD_SCALE)
			var props_v: Variant = n.get("props")
			var loaded := props_v is Array and not (props_v as Array).is_empty()
			spr.modulate = Color(0.55, 0.86, 1.0, 1.0) if loaded else Color(0.80, 0.84, 0.88, 1.0)

		if turret_system.placement_mode:
			_turret_preview_ring.visible = true
			var pp := turret_system.preview_pos
			_turret_preview_ring.global_position = Vector3(pp.x * WORLD_SCALE, 0.025, pp.y * WORLD_SCALE)
			_turret_preview_mat.albedo_color = (
				Color(0.28, 0.95, 0.45, 0.72)
				if turret_system.preview_valid
				else Color(0.95, 0.28, 0.28, 0.72)
			)
		else:
			_turret_preview_ring.visible = false
	else:
		_turret_preview_ring.visible = false

	for i in range(idx, _turret_pool.size()):
		_turret_pool[i].visible = false


func _sync_pickups_and_drops() -> void:
	var idx := 0
	var bob := sin(_cloud_time * 3.8) * 0.04
	if ground_layer != null and is_instance_valid(ground_layer):
		for n in ground_layer.get_children():
			if not (n is Node2D) or not (n as Node2D).visible:
				continue
			var spr := _get_pooled_sprite(_pickup_pool, idx, _tex_pickup, 22.0)
			idx += 1
			spr.visible = true
			var p2 := (n as Node2D).global_position
			var gcol: Variant = n.get("gem_color")
			if gcol is Color:
				var is_el := bool(n.get("is_elite_gem"))
				var xp_v := int(n.get("xp_value"))
				spr.texture = _tex_xp_gem_elite if is_el else _tex_xp_gem
				spr.modulate = gcol as Color
				var gs := (1.38 + 0.08 * sin(_cloud_time * 6.5)) if is_el else (1.16 if xp_v >= 8 else (1.02 if xp_v >= 4 else 0.88))
				spr.scale = Vector3(gs, gs, 1.0)
				var gy := (0.05 + bob * 1.35) if is_el else (0.025 + bob)
				spr.global_position = Vector3(p2.x * WORLD_SCALE, gy, p2.y * WORLD_SCALE)
			else:
				spr.texture = _tex_pickup
				spr.scale = Vector3.ONE
				spr.global_position = Vector3(p2.x * WORLD_SCALE, 0.02 + bob, p2.y * WORLD_SCALE)
				spr.modulate = Color(1.0, 0.94, 0.72, 1.0)
	if loot_layer != null and is_instance_valid(loot_layer):
		for n in loot_layer.get_children():
			if not (n is Node2D) or not (n as Node2D).visible:
				continue
			var spr := _get_pooled_sprite(_pickup_pool, idx, _tex_loot, 22.0)
			idx += 1
			spr.texture = _tex_loot
			spr.scale = Vector3.ONE
			spr.visible = true
			var p2 := (n as Node2D).global_position
			spr.global_position = Vector3(p2.x * WORLD_SCALE, 0.02 + bob, p2.y * WORLD_SCALE)
			spr.modulate = Color.WHITE
	if bottle_layer != null and is_instance_valid(bottle_layer):
		for n in bottle_layer.get_children():
			if not (n is Node2D) or not (n as Node2D).visible:
				continue
			var spr := _get_pooled_sprite(_pickup_pool, idx, _tex_bottle, 22.0)
			idx += 1
			spr.texture = _tex_bottle
			spr.scale = Vector3.ONE
			spr.visible = true
			var p2 := (n as Node2D).global_position
			spr.global_position = Vector3(p2.x * WORLD_SCALE, 0.02 + bob, p2.y * WORLD_SCALE)
			spr.modulate = Color.WHITE

	for i in range(idx, mini(_prev_pickup_idx, _pickup_pool.size())):
		_pickup_pool[i].visible = false
	_prev_pickup_idx = idx


func _sync_bullets() -> void:
	_ensure_entity_multimeshes()
	var idx := 0
	var sh_idx := 0
	var culled := 0
	var mm_bsh: MultiMesh = _mm_bullet_shadow.multimesh if _mm_bullet_shadow != null else null
	var liquid_overlay := false
	if bullets_node != null and is_instance_valid(bullets_node):
		var lf := bullets_node.get_node_or_null("LiquidField")
		if lf != null and lf.has_method("perspective_overlay_active"):
			liquid_overlay = bool(lf.call("perspective_overlay_active"))
		for n in bullets_node.get_children():
			if not (n is Bullet):
				continue
			var b := n as Bullet
			if not b.visible:
				continue
			var bx := b.global_position.x * WORLD_SCALE
			var bz := b.global_position.y * WORLD_SCALE
			if not _is_pos_3d_visible_fast(bx, bz, 0.5):
				culled += 1
				continue
			var bv := _get_bullet_vis(idx)
			idx += 1
			var r := maxf(6.0, b.radius)
			if liquid_overlay:
				bv.sprite.visible = false
			else:
				bv.sprite.visible = true
				bv.sprite.global_position = Vector3(bx, 0.28, bz)
				var s := (r * 2.5) / 48.0
				bv.sprite.scale = Vector3(s, s, 1.0)
				bv.sprite.modulate = b.color
			bv.shadow.visible = true
			var sh_pos := Vector3(bx, 0.022, bz)
			var sh_s := (r * 1.8) * WORLD_SCALE
			bv.shadow.global_position = sh_pos
			bv.shadow.scale = Vector3(sh_s, 1.0, sh_s)
			sh_idx += 1

	last_culled_bullets = culled
	for i in range(idx, mini(_prev_bullet_idx, _bullet_pool.size())):
		_bullet_pool[i].sprite.visible = false
		_bullet_pool[i].shadow.visible = false
	_prev_bullet_idx = idx
	if _mm_bullet_shadow != null:
		_mm_bullet_shadow.multimesh.visible_instance_count = 0
		_mm_bullet_shadow.visible = false


func _get_bullet_vis(idx: int) -> BulletVis3D:
	while _bullet_pool.size() <= idx:
		var bv := BulletVis3D.new()
		bv.sprite = Sprite3D.new()
		bv.sprite.texture = _tex_bullet
		bv.sprite.pixel_size = WORLD_SCALE
		bv.sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bv.sprite.shaded = false
		bv.sprite.transparent = true
		bv.sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		bv.sprite.visible = false
		_entity_root.add_child(bv.sprite)
		bv.shadow = _make_shadow_disc(1.0)
		bv.shadow.visible = false
		_entity_root.add_child(bv.shadow)
		_bullet_pool.append(bv)
	return _bullet_pool[idx]


func _get_pooled_sprite(pool: Array[Sprite3D], idx: int, tex: Texture2D, off_y: float) -> Sprite3D:
	while pool.size() <= idx:
		var s := Sprite3D.new()
		s.texture = tex
		s.pixel_size = WORLD_SCALE
		s.offset = Vector2(0.0, off_y)
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.shaded = false
		s.transparent = true
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		_entity_root.add_child(s)
		pool.append(s)
	return pool[idx]


# ---------------------------------------------------------------- 3D Ground Clouds

func _sync_clouds(delta: float) -> void:
	if _cloud_textures.is_empty():
		if cloud_ground != null:
			_cloud_textures = _ridge_textures_for_blend()
		if _cloud_textures.is_empty():
			return

	# Compute generous 3D camera frustum footprint on the y = 0 ground plane (trapezoid!).
	var fov_deg := _camera_3d.fov if _camera_3d != null else CAMERA_FOV
	var fov_scale := maxf(1.0, tan(deg_to_rad(fov_deg * 0.5)) / tan(deg_to_rad(CAMERA_FOV * 0.5)))
	var z_min := _cam_world.y - 1300.0 * fov_scale
	var z_max := _cam_world.y + 720.0 * fov_scale
	var row_min := int(floor(z_min / CLOUD_ROW_SPACING)) - 1
	var row_max := int(ceil(z_max / CLOUD_ROW_SPACING)) + 1

	var vp_size := Vector2(_viewport.size)
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		vp_size = ViewportLayout.BASE_SIZE
	var half_tan_v := tan(deg_to_rad(fov_deg * 0.5))
	var aspect := vp_size.x / vp_size.y
	var cam_pos := _camera_3d.global_position
	var cam_fwd := -_camera_3d.global_transform.basis.z

	_build_press_buckets()

	var needed: Dictionary = {}
	var press_k := clampf(delta * CLOUD_PRESS_RESPONSE, 0.0, 1.0)
	var dent_count := cloud_ground.last_dent_count if cloud_ground != null else 0
	var dents := cloud_ground.last_dents if cloud_ground != null else PackedVector4Array()

	for row in range(row_min, row_max + 1):
		var row_z_px := float(row) * CLOUD_ROW_SPACING
		var row_z_3d := row_z_px * WORLD_SCALE
		# Compute horizontal half-width visible at this row's distance from camera.
		var depth_3d := maxf(4.0, (Vector3(cam_pos.x, 0.0, row_z_3d) - cam_pos).dot(cam_fwd))
		# Cover stretched cloud width + odd-row half-column stagger so screen edges never pop or clip.
		var half_w_px := (depth_3d * half_tan_v * aspect) / WORLD_SCALE + CLOUD_COL_SPACING * 0.75
		var col_min := int(floor((_cam_world.x - half_w_px) / CLOUD_COL_SPACING)) - 1
		var col_max := int(ceil((_cam_world.x + half_w_px) / CLOUD_COL_SPACING))
		var row_slice := (posmod(row, 4) == (_anim_frame & 3))
		for col in range(col_min, col_max + 1):
			var key := _cell_key(row, col)
			needed[key] = true
			var is_new := not _cloud_active.has(key)
			var slot := _acquire_cloud_slot(key, row, col)
			if not row_slice and not is_new:
				continue

			var target_press := 0.0
			if dent_count > 0:
				target_press = _eval_cloud_press(slot.world, slot.base_y, dents)
			slot.press = lerpf(slot.press, target_press, minf(1.0, press_k * 4.0))

			var drift := sin(_cloud_time * 0.52 + slot.phase) * 0.045
			var bob := sin(_cloud_time * 0.88 + slot.phase * 1.3) * 0.014
			var sx := slot.scale0 * CLOUD_PUFF_SCALE * CLOUD_X_STRETCH * (1.0 - slot.press * CLOUD_PRESS_SHRINK_X)
			var sy := slot.scale0 * CLOUD_PUFF_SCALE * CLOUD_Y_RATIO * (1.0 - slot.press * CLOUD_PRESS_SHRINK_Y)
			var y_pos := maxf(-0.18, bob - slot.press * CLOUD_PRESS_SINK) - _cloud_sea_sink()

			var spr := slot.sprite
			if not spr.visible:
				spr.visible = true
			spr.position = Vector3(slot.world.x * WORLD_SCALE + drift, y_pos, slot.base_y * WORLD_SCALE)
			spr.scale = Vector3(sx, sy, 1.0)
			# Subtle row-to-row shading variation + gentle press darkening for lush volume
			var shade := 1.0 - slot.press * 0.10
			var want := _ridge_textures_for_blend()
			if want.size() > slot.variant and spr.texture != want[slot.variant]:
				spr.texture = want[slot.variant]
			var mod := Color(shade, shade, shade, 1.0)
			var bl := cloud_ground.phase_blend() if cloud_ground != null else 0.0
			if bl > 0.01 and bl < 1.99:
				var warm := Color(1.0, 0.86, 0.76)
				var wk := bl if bl <= 1.0 else (2.0 - bl)
				mod = mod.lerp(Color(warm.r * shade, warm.g * shade, warm.b * shade, 1.0), wk * 0.8)
			spr.modulate = mod

	var to_release: Array = []
	for key in _cloud_active.keys():
		if not needed.has(key):
			to_release.append(key)
	for key in to_release:
		_release_cloud_slot(key)
	_visible_cloud_count = _cloud_active.size()


func _cell_key(row: int, col: int) -> int:
	return ((row + 32768) << 17) | (col + 32768)


func _cell_hash(row: int, col: int, salt: int) -> float:
	var n: int = (row * 374761393 + col * 668265263 + salt * 2147483647) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	n = n ^ (n >> 16)
	return float(n & 0xffff) / 65535.0


func _acquire_cloud_slot(key: int, row: int, col: int) -> CloudSlot3D:
	if _cloud_active.has(key):
		return _cloud_slots[_cloud_active[key]]
	var idx: int
	if not _cloud_free.is_empty():
		idx = _cloud_free.pop_back()
	else:
		idx = _create_cloud_slot()
	var slot := _cloud_slots[idx]
	slot.key = key
	slot.row = row
	slot.col = col
	var stagger := 0.5 * CLOUD_COL_SPACING if (row & 1) != 0 else 0.0
	var jx := (_cell_hash(row, col, 1) - 0.5) * 60.0
	var jy := (_cell_hash(row, col, 2) - 0.5) * 4.0
	slot.world = Vector2(float(col) * CLOUD_COL_SPACING + stagger + jx, float(row) * CLOUD_ROW_SPACING + jy)
	slot.base_y = slot.world.y
	slot.variant = int(_cell_hash(row, col, 3) * float(_cloud_textures.size())) % _cloud_textures.size()
	slot.phase = _cell_hash(row, col, 4) * TAU
	slot.scale0 = 1.0 + _cell_hash(row, col, 5) * 0.04
	slot.press = 0.0
	var texs := _ridge_textures_for_blend()
	if texs.size() > slot.variant:
		slot.sprite.texture = texs[slot.variant]
	slot.sprite.flip_h = _cell_hash(row, col, 6) > 0.5
	_cloud_active[key] = idx
	return slot


func _create_cloud_slot() -> int:
	var slot := CloudSlot3D.new()
	var spr := Sprite3D.new()
	spr.pixel_size = WORLD_SCALE / CLOUD_TEX_RES_SCALE
	# Align cloud base (TEX_BASE_Y from top) to y = 0.0 on the 3D ground!
	var base_from_bottom := CLOUD_TEX_H - CLOUD_TEX_BASE_Y
	spr.offset = Vector2(0.0, CLOUD_TEX_BASE_Y - (CLOUD_TEX_H + RIDGE_BODY_EXTEND) * 0.5 - CLOUD_LOWER_PX) * CLOUD_TEX_RES_SCALE
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Prevent premature AABB frustum culling on wide stretched billboard clouds at viewport edges.
	spr.extra_cull_margin = 16.0
	spr.visible = false
	_cloud_root.add_child(spr)
	slot.sprite = spr
	var idx := _cloud_slots.size()
	_cloud_slots.append(slot)
	return idx


func _release_cloud_slot(key: int) -> void:
	var idx: int = _cloud_active[key]
	_cloud_active.erase(key)
	var slot := _cloud_slots[idx]
	slot.key = -1
	slot.sprite.visible = false
	_cloud_free.append(idx)


func _build_press_buckets() -> void:
	_press_buckets.clear()
	if cloud_ground == null or cloud_ground.last_dent_count <= 0:
		return
	var dents := cloud_ground.last_dents
	for i in cloud_ground.last_dent_count:
		var d := dents[i]
		var r := d.z * 1.45
		var x0 := int(floor((d.x - r) / CLOUD_BUCKET))
		var x1 := int(floor((d.x + r) / CLOUD_BUCKET))
		var y0 := int(floor((d.y - r) / CLOUD_BUCKET))
		var y1 := int(floor((d.y + r) / CLOUD_BUCKET))
		for by in range(y0, y1 + 1):
			for bx in range(x0, x1 + 1):
				var bk := ((by + 4096) << 14) | (bx + 4096)
				if not _press_buckets.has(bk):
					_press_buckets[bk] = [i]
				else:
					(_press_buckets[bk] as Array).append(i)


func _eval_cloud_press(world_pos: Vector2, base_y: float, dents: PackedVector4Array) -> float:
	var bx := int(floor(world_pos.x / CLOUD_BUCKET))
	var by := int(floor(base_y / CLOUD_BUCKET))
	var bk := ((by + 4096) << 14) | (bx + 4096)
	if not _press_buckets.has(bk):
		return 0.0
	var p := 0.0
	var list: Array = _press_buckets[bk]
	for idx in list:
		var d := dents[idx]
		var dy := base_y - d.y
		if dy < CLOUD_BEHIND_LIMIT:
			continue
		var dx := world_pos.x - d.x
		var r := maxf(d.z, 1.0)
		var qx := dx / (r * 1.25)
		var qy := (dy - 14.0) / (r * 0.95)
		var q2 := qx * qx + qy * qy
		if q2 < 1.0:
			var t := 1.0 - q2
			var f := clampf((dy - CLOUD_BEHIND_LIMIT) / 26.0, 0.0, 1.0)
			var w := t * t * f * minf(1.0, d.w * 0.45)
			p = maxf(p, w)
	return clampf(p, 0.0, 1.0)


# ---------------------------------------------------------------- Shared visual helpers

func _make_elite_ring_disc(size_units: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size_units, size_units)
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = EnemyStageVisuals.get_elite_aura_texture()
	mat.render_priority = 1
	mi.material_override = mat
	return mi


func _make_shadow_disc(size_units: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size_units * 1.28, size_units * 1.28)
	mi.mesh = pm
	mi.material_override = _make_procedural_shadow_material(false, 0.48, 0.46, 0.76)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_billboard_bar(w: float, h: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = col
	mat.render_priority = 2
	mi.mesh = qm
	mi.material_override = mat
	mi.visible = false
	return mi


static func _ensure_shared_textures() -> void:
	if _tex_enemy != null:
		return
	_tex_enemy = _bake_enemy_tex()
	_tex_turret = _bake_turret_tex()
	_tex_pickup = _bake_pickup_tex()
	_tex_xp_gem = _bake_xp_gem_tex(false)
	_tex_xp_gem_elite = _bake_xp_gem_tex(true)
	_tex_loot = _bake_loot_tex()
	_tex_bottle = _bake_bottle_tex()
	_tex_bullet = _bake_bullet_tex()


static func _bake_enemy_tex() -> Texture2D:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var cx := 32.0
	var cy := 34.0
	for y in sz:
		for x in sz:
			var dx := (float(x) + 0.5 - cx) / 24.0
			var dy := (float(y) + 0.5 - cy) / 26.0
			var r := sqrt(dx * dx + dy * dy)
			if r > 1.08:
				continue
			var a := clampf((1.08 - r) / 0.14, 0.0, 1.0)
			var rim := 1.0 if r < 0.88 else 0.72
			var hi := clampf(1.0 - ((dx + 0.25) * (dx + 0.25) + (dy + 0.35) * (dy + 0.35)), 0.0, 1.0) * 0.25
			var v := clampf(rim + hi, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v, a))
	# Cute angry eyes
	for ex in [24, 40]:
		for dy in range(-4, 5):
			for dx in range(-3, 4):
				if dx * dx + dy * dy <= 10:
					img.set_pixel(ex + dx, 30 + dy, Color(0.12, 0.10, 0.15, 1.0))
	return ImageTexture.create_from_image(img)


static func _bake_turret_tex() -> Texture2D:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(10, 58):
		var t := float(y - 10) / 48.0
		var hw := lerpf(21.0, 14.0, t)
		for x in sz:
			var dx := absf(float(x) + 0.5 - 32.0)
			if dx <= hw:
				var rim := 1.0 if (y < 16 or dx > hw - 3.0) else 0.84
				img.set_pixel(x, y, Color(rim, rim, rim, 0.96))
	return ImageTexture.create_from_image(img)


static func _bake_pickup_tex() -> Texture2D:
	var sz := 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 24.0
	for y in sz:
		for x in sz:
			var r := Vector2(float(x) + 0.5 - c, float(y) + 0.5 - c).length()
			if r <= 22.0:
				var glow := clampf(1.0 - r / 22.0, 0.0, 1.0) * 0.35
				var core := clampf((13.0 - r) / 2.2, 0.0, 1.0)
				var a := clampf(glow + core, 0.0, 1.0)
				var col := Color(1.0, 0.92, 0.52, a).lerp(Color(1.0, 0.98, 0.88, a), core * 0.65)
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _bake_xp_gem_tex(elite: bool) -> Texture2D:
	var sz := 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 24.0
	for y in sz:
		for x in sz:
			var dx := float(x) + 0.5 - c
			var dy := float(y) + 0.5 - c
			var r := sqrt(dx * dx + dy * dy)
			var diamond := absf(dx) / 11.5 + absf(dy) / 15.0
			var a := 0.0
			var shade := 0.85
			if diamond <= 1.0:
				a = 0.98
				# Bright top-left facet highlight + crisp white rim
				var rim := clampf((diamond - 0.78) / 0.22, 0.0, 1.0)
				var facet := 1.0 if (dx - dy * 0.45) < 0.0 else 0.78
				shade = clampf(facet + rim * 0.25, 0.72, 1.0)
			else:
				var glow_r := 22.0 if elite else 19.0
				if r <= glow_r:
					a = clampf(1.0 - r / glow_r, 0.0, 1.0) * (0.48 if elite else 0.30)
					shade = 1.0
			if elite and absf(r - 19.0) <= 1.7:
				a = maxf(a, 0.92)
				shade = 1.0
			if a > 0.005:
				img.set_pixel(x, y, Color(shade, shade, shade, a))
	return ImageTexture.create_from_image(img)


static func _bake_loot_tex() -> Texture2D:
	var sz := 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 24.0
	for y in sz:
		for x in sz:
			var r := Vector2(float(x) + 0.5 - c, float(y) + 0.5 - (c + 3.0)).length()
			if r <= 17.0:
				var rim := r > 13.5
				var col := Color(0.95, 0.80, 0.45, 0.96) if rim else Color(0.58, 0.38, 0.18, 0.95)
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _bake_bottle_tex() -> Texture2D:
	var w := 36
	var h := 48
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(18, 44):
		for x in range(10, 26):
			img.set_pixel(x, y, Color(0.58, 0.14, 0.24, 1.0))
	for y in range(8, 20):
		for x in range(14, 22):
			img.set_pixel(x, y, Color(0.84, 0.90, 0.96, 0.94))
	for y in range(4, 10):
		for x in range(13, 23):
			img.set_pixel(x, y, Color(0.96, 0.80, 0.34, 1.0))
	return ImageTexture.create_from_image(img)


static func _bake_bullet_tex() -> Texture2D:
	var sz := 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := 24.0
	for y in sz:
		for x in sz:
			var dx := (float(x) + 0.5 - c) / 18.0
			var dy := (float(y) + 0.5 - c) / 18.0
			var r := sqrt(dx * dx + dy * dy)
			if r > 1.05:
				continue
			var a := clampf((1.05 - r) / 0.18, 0.0, 1.0)
			var spec := clampf(1.0 - ((dx + 0.35) * (dx + 0.35) + (dy + 0.38) * (dy + 0.38)) * 3.2, 0.0, 1.0)
			var v := clampf(0.82 + spec * 0.45, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v, a * 0.92))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- cloud sea ridge textures (palette from v0.0.25 cloud_ground.gdshader)

func _ridge_textures_for_blend() -> Array[Texture2D]:
	_ensure_ridge_textures()
	var bl := cloud_ground.phase_blend() if cloud_ground != null else 0.0
	if bl >= 1.5:
		return _ridge_night_textures
	return _ridge_day_textures


static func _ensure_ridge_textures() -> void:
	if _ridge_day_textures.size() == RIDGE_VARIANTS and _ridge_night_textures.size() == RIDGE_VARIANTS:
		return
	_ridge_day_textures.clear()
	_ridge_night_textures.clear()
	for v in RIDGE_VARIANTS:
		var pair := _bake_ridge(v)
		_ridge_day_textures.append(pair[0])
		_ridge_night_textures.append(pair[1])


static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _smax(a: float, b: float, k: float) -> float:
	var hh := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(a, b, hh) + k * hh * (1.0 - hh)


## One horizontally periodic fluffy cloud ridge: round crests on top, solid body
## extending downward and fading softly. Returns [day_tex, night_tex].
static func _bake_ridge(variant: int) -> Array:
	var w := int(CLOUD_TEX_W)
	var h := int(CLOUD_TEX_H + RIDGE_BODY_EXTEND) + RIDGE_CROP_TOP
	var base := CLOUD_TEX_BASE_Y + float(RIDGE_CROP_TOP)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242 + variant * 131
	var big: Array = []
	var n_big := 3 + (variant % 2)
	for i in n_big:
		var cx := (float(i) + 0.5 + rng.randf_range(-0.18, 0.18)) * float(w) / float(n_big)
		big.append([cx, rng.randf_range(48.0, 60.0), rng.randf_range(104.0, 136.0)])
	var mid: Array = []
	var n_mid := 6 + (variant % 3)
	for i in n_mid:
		var cx := (float(i) + 0.5 + rng.randf_range(-0.25, 0.25)) * float(w) / float(n_mid)
		mid.append([cx, rng.randf_range(14.0, 22.0), rng.randf_range(44.0, 64.0)])

	var crest := PackedFloat32Array()
	crest.resize(w)
	for x in w:
		var px := float(x) + 0.5
		var hb := 0.0
		for lb in big:
			for k in [-1, 0, 1]:
				var c: float = float(lb[0]) + float(k) * float(w)
				var t := absf(px - c) / float(lb[2])
				if t < 1.0:
					var dm := sqrt(1.0 - t * t)
					dm = lerpf(dm, dm * dm * (3.0 - 2.0 * dm), 0.35)
					hb = _smax(hb, float(lb[1]) * dm, 10.0)
		var hm := 0.0
		for lb in mid:
			for k in [-1, 0, 1]:
				var c: float = float(lb[0]) + float(k) * float(w)
				var t := absf(px - c) / float(lb[2])
				if t < 1.0:
					hm = _smax(hm, float(lb[1]) * sqrt(1.0 - t * t), 8.0)
		var fluff := 3.0 * sin(px * 0.11 + float(variant)) + 2.0 * sin(px * 0.23 + 1.7 * float(variant))
		crest[x] = clampf((hb + hm * 0.8 + fluff * 0.7) * CLOUD_CREST_MUL, 44.0, 68.0)

	var day_top := Color(1.0, 0.992, 0.976)
	var day_mid := Color(0.90, 0.94, 0.99)
	var day_bot := Color(0.788, 0.863, 0.969)
	var day_ao := Color(0.608, 0.722, 0.902)
	var night_top := Color(0.863, 0.902, 1.0)
	var night_mid := Color(0.55, 0.62, 0.84)
	var night_bot := Color(0.36, 0.44, 0.68)
	var night_ao := Color(0.19, 0.24, 0.45)

	var day := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var night := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for x in w:
		var cy := base - crest[x]
		var xl := (x - 3 + w) % w
		var xr := (x + 3) % w
		var slope := (crest[xr] - crest[xl]) / 6.0
		for y in h:
			var py := float(y) + 0.5
			var d := py - cy
			var edge := _ss(-3.0, 5.0, d)
			if edge <= 0.001:
				continue
			var fade := 1.0 - _ss(base + 8.0 + RIDGE_BODY_EXTEND, float(h) - 1.0, py)
			var side_f := _ss(0.0, 70.0, float(x)) * _ss(0.0, 70.0, float(w - 1 - x))
			var a := edge * fade * side_f
			if a <= 0.002:
				continue
			var body := clampf(d / maxf(crest[x] * 0.95, 20.0), 0.0, 1.0)
			var rim := 1.0 - _ss(0.0, 30.0, d)
			var valley := clampf(1.0 - crest[x] / 60.0, 0.0, 1.0)
			var side := clampf(0.5 - slope * 0.6, 0.0, 1.0)
			for pass_i in 2:
				var top_c := day_top if pass_i == 0 else night_top
				var mid_c := day_mid if pass_i == 0 else night_mid
				var bot_c := day_bot if pass_i == 0 else night_bot
				var ao_c := day_ao if pass_i == 0 else night_ao
				# Bright solid body so whatever shows through the valleys of the row in front
				# reads as cloud, not as a gap. Volume comes from a soft shadow that follows
				# each crest contour (distance d below the crest edge), fading back to bright.
				var col := top_c.lerp(mid_c, 0.30 if pass_i == 0 else 0.28)
				col = col.lerp(top_c, rim)
				var fold := _ss(4.0, 18.0, d) * (1.0 - _ss(26.0, 52.0, d))
				col = col.lerp(ao_c, fold * (0.38 if pass_i == 0 else 0.36))
				col = col.lerp(ao_c, valley * rim * 0.30)
				col = col.lerp(top_c, side * rim * 0.12)
				var out := Color(col.r, col.g, col.b, a)
				if pass_i == 0:
					day.set_pixel(x, y, out)
				else:
					night.set_pixel(x, y, out)
	day = day.get_region(Rect2i(0, RIDGE_CROP_TOP, w, h - RIDGE_CROP_TOP))
	night = night.get_region(Rect2i(0, RIDGE_CROP_TOP, w, h - RIDGE_CROP_TOP))
	var rw := maxi(1, int(round(float(w) * CLOUD_TEX_RES_SCALE)))
	var rh := maxi(1, int(round(float(h - RIDGE_CROP_TOP) * CLOUD_TEX_RES_SCALE)))
	day.resize(rw, rh, Image.INTERPOLATE_LANCZOS)
	night.resize(rw, rh, Image.INTERPOLATE_LANCZOS)
	day.generate_mipmaps()
	night.generate_mipmaps()
	return [ImageTexture.create_from_image(day), ImageTexture.create_from_image(night)]
