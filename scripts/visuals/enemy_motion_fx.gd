extends RefCounted
class_name EnemyMotionFx

## Locomotion poses (hop arc + squash & stretch + sway + shadow response),
## hit feedback (solid-white flash + directional squash/jitter + sparks), and
## death juice (telegraph swell + layered outlined bouncing shards + decals +
## shockwave rings + radial rays + screen shake + safe elite/boss hitstop).
## Pure data + math so PerspectiveStage3D and tests share the same numbers.

enum Archetype { SMALL, HEAVY, FLOAT, HOPPER }

const FLOAT_IDS := ["night_wine_imp", "sin_day4_envy", "sin_day7_pride"]
const HOPPER_IDS := ["night_hopper_demon"]
## Heavy ground units that are not tier elite/miniboss/boss.
const HEAVY_IDS := ["night_shell_demon"]
## Enemies with frontal armor / carapace / light-shield reduction.
const ARMORED_IDS := [
	"day_tin_beetle",
	"night_shell_demon",
	"night_elite_shell_demon",
	"sin_day7_pride",
]
const ARMORED_BEHAVIORS := ["shell_guard", "front_armor_tank", "sin_pride"]

## Per-archetype tuning.
## freq: hop cycles per second (float: bob cycles), hop_px: peak lift in 2D px,
## air_stretch: vertical stretch at apex, land_squash: horizontal squash at touchdown,
## sway: peak roll in radians, shadow_shrink / shadow_fade: shadow response at apex.
const PROFILES := {
	Archetype.SMALL: {"freq": 3.4, "hop_px": 11.0, "air_stretch": 0.16, "land_squash": 0.18, "sway": 0.07, "shadow_shrink": 0.34, "shadow_fade": 0.30, "float": false},
	Archetype.HEAVY: {"freq": 1.9, "hop_px": 7.0, "air_stretch": 0.10, "land_squash": 0.28, "sway": 0.035, "shadow_shrink": 0.24, "shadow_fade": 0.22, "float": false},
	Archetype.FLOAT: {"freq": 1.35, "hop_px": 9.0, "air_stretch": 0.07, "land_squash": 0.0, "sway": 0.05, "shadow_shrink": 0.16, "shadow_fade": 0.18, "float": true},
	Archetype.HOPPER: {"freq": 1.7, "hop_px": 30.0, "air_stretch": 0.30, "land_squash": 0.32, "sway": 0.09, "shadow_shrink": 0.50, "shadow_fade": 0.40, "float": false},
}

const IDLE_BREATH_HZ := 0.9
const IDLE_BREATH_AMP := 0.025
const MOVE_SPEED_EPS := 6.0 ## 2D px/s below which an enemy counts as standing still

## Hit feedback
const HIT_FLASH_DURATION := 0.07
const HIT_SQUASH_DURATION := 0.12
const HIT_SQUASH_MAJOR := 1.28
const HIT_SQUASH_MINOR := 0.74
const HIT_JITTER_PX_MIN := 3.0
const HIT_JITTER_PX_MAX := 5.0
const HIT_SPARK_MIN := 3
const HIT_SPARK_MAX := 5
const HIT_SPARK_LIFE := 0.14
const HIT_SPARK_POOL_CAP := 96

## Death telegraph (pre-burst swell & solid white / 1-frame invert)
const DEATH_TELEGRAPH_LIFE := 0.07
const DEATH_TELEGRAPH_INVERT_LIFE := 0.018
const DEATH_TELEGRAPH_SCALE := 1.25
const DEATH_TELEGRAPH_POOL_CAP := 32

## Death shards (layered primary chunks + debris, thick ink outline, ground bounce)
const SHARD_POOL_CAP := 360
const FLASH_POOL_CAP := 32
const SHARD_LIFE_MIN := 0.55
const SHARD_LIFE_MAX := 0.75
const FLASH_LIFE := 0.07
const NORMAL_SHARDS_MIN := 8
const NORMAL_SHARDS_MAX := 12
const BIG_SHARDS_MIN := 16
const BIG_SHARDS_MAX := 24
const PALETTE_MAX := 8
const INK_LUMA_MAX := 0.22
const SHARD_GRAVITY := 12.0
const SHARD_BOUNCE_RESTITUTION := 0.48
const SHARD_BOUNCE_FRICTION := 0.72

## Ground ink splatter decals
const DECAL_POOL_CAP := 48
const DECAL_LIFE := 0.80

## Shockwave rings & radial burst rays
const RING_POOL_CAP := 48
const RING_LIFE := 0.16
const RAY_POOL_CAP := 144
const RAY_LIFE := 0.15
const NORMAL_RAYS_MIN := 4
const NORMAL_RAYS_MAX := 6
const BIG_RAYS_MIN := 6
const BIG_RAYS_MAX := 8

## Screen shake & safe elite/boss visual hitstop
const SHAKE_NORMAL_PX := 2.0
const SHAKE_BIG_PX := 6.5
const SHAKE_MAX_PX := 9.0
const SHAKE_DECAY := 18.0
const SHAKE_NORMAL_COOLDOWN := 0.06
const HITSTOP_BIG_DURATION := 0.04
const HITSTOP_COOLDOWN := 0.25

static var _palette_cache: Dictionary = {} ## enemy_id -> PackedColorArray


static func archetype_for(enemy_id: String, tier: String = "normal", is_elite: bool = false) -> int:
	if enemy_id in FLOAT_IDS:
		return Archetype.FLOAT
	if enemy_id in HOPPER_IDS:
		return Archetype.HOPPER
	if is_elite or enemy_id in HEAVY_IDS or tier in ["elite", "miniboss", "boss"]:
		return Archetype.HEAVY
	return Archetype.SMALL


static func profile_for(enemy_id: String, tier: String = "normal", is_elite: bool = false) -> Dictionary:
	return PROFILES[archetype_for(enemy_id, tier, is_elite)]


static func is_armored_enemy(enemy_id: String, behavior_type: String = "") -> bool:
	return (enemy_id in ARMORED_IDS) or (behavior_type in ARMORED_BEHAVIORS)


## Pose at locomotion phase (radians). moving=false or asleep -> calm idle breath.
## Returns {height: 0..1, lift_px, sx, sy, rot, shadow_scale, shadow_alpha, archetype}.
static func locomotion_pose(enemy_id: String, tier: String, is_elite: bool, moving: bool, asleep: bool, phase: float, idle_time: float = 0.0) -> Dictionary:
	var arch := archetype_for(enemy_id, tier, is_elite)
	var p: Dictionary = PROFILES[arch]
	var out := {
		"archetype": arch,
		"height": 0.0,
		"lift_px": 0.0,
		"sx": 1.0,
		"sy": 1.0,
		"rot": 0.0,
		"shadow_scale": 1.0,
		"shadow_alpha": 1.0,
	}
	if asleep or not moving:
		var b := sin(idle_time * TAU * IDLE_BREATH_HZ + _id_phase(enemy_id))
		var amp := IDLE_BREATH_AMP * (0.6 if asleep else 1.0)
		out["sy"] = 1.0 + amp * b
		out["sx"] = 1.0 - amp * 0.6 * b
		if bool(p["float"]) and not asleep:
			# Floating enemies keep a soft hover even while standing.
			var fb := 0.5 + 0.5 * sin(idle_time * TAU * float(p["freq"]) + _id_phase(enemy_id))
			out["height"] = 0.35 + 0.3 * fb
			out["lift_px"] = float(p["hop_px"]) * float(out["height"])
			out["shadow_scale"] = 1.0 - float(p["shadow_shrink"]) * float(out["height"])
			out["shadow_alpha"] = 1.0 - float(p["shadow_fade"]) * float(out["height"])
		return out

	var h := 0.0
	var sx := 1.0
	var sy := 1.0
	if bool(p["float"]):
		# Smooth hover: never touches the ground, gentle elastic stretch.
		var s := sin(phase)
		h = 0.55 + 0.45 * s
		sy = 1.0 + float(p["air_stretch"]) * s
		sx = 1.0 - float(p["air_stretch"]) * 0.7 * s
		out["rot"] = float(p["sway"]) * sin(phase * 0.5)
	else:
		h = absf(sin(phase))
		var air := float(p["air_stretch"]) * h
		# Touchdown squash peaks sharply right at ground contact.
		var land := pow(1.0 - h, 5.0)
		var sq := float(p["land_squash"]) * land
		sy = (1.0 + air) * (1.0 - sq)
		sx = (1.0 - air * 0.8) * (1.0 + sq)
		out["rot"] = float(p["sway"]) * sin(phase)
	out["height"] = h
	out["lift_px"] = float(p["hop_px"]) * h
	out["sx"] = sx
	out["sy"] = sy
	out["shadow_scale"] = 1.0 - float(p["shadow_shrink"]) * h
	out["shadow_alpha"] = 1.0 - float(p["shadow_fade"]) * h
	return out


## Hit feedback pose at elapsed time age >= 0.
## Returns {active, flash_amount, sx, sy, offset_px: Vector2}.
static func hit_feedback_pose(age: float, hit_dir: Vector2 = Vector2.RIGHT, seed_v: int = 0) -> Dictionary:
	var max_dur := maxf(HIT_FLASH_DURATION, HIT_SQUASH_DURATION)
	if age < 0.0 or age >= max_dur:
		return {
			"active": false,
			"flash_amount": 0.0,
			"sx": 1.0,
			"sy": 1.0,
			"offset_px": Vector2.ZERO,
		}
	# Solid pure-white flash: holds 1.0 for the first 65%, then snaps to 0 by 0.07s.
	var flash := 0.0
	if age < HIT_FLASH_DURATION:
		var ft := clampf(age / HIT_FLASH_DURATION, 0.0, 1.0)
		flash = 1.0 if ft < 0.65 else clampf(1.0 - (ft - 0.65) / 0.35, 0.0, 1.0)

	# Directional elastic squash & stretch: peak (1.28, 0.74) or (0.74, 1.28) depending on hit axis.
	var dir := hit_dir.normalized() if hit_dir.length_squared() > 0.0001 else Vector2.RIGHT
	var sx := 1.0
	var sy := 1.0
	var offset_px := Vector2.ZERO
	if age < HIT_SQUASH_DURATION:
		var st := clampf(age / HIT_SQUASH_DURATION, 0.0, 1.0)
		# Damped cosine rebound: 1.0 at t=0, slight overshoot around t=0.65, 0 at t=1.
		var env := (1.0 - st) * exp(-st * 2.2) * cos(st * PI * 1.5)
		var horizontal_impact := absf(dir.x) > absf(dir.y) * 1.15
		var peak_x := HIT_SQUASH_MINOR if horizontal_impact else HIT_SQUASH_MAJOR
		var peak_y := HIT_SQUASH_MAJOR if horizontal_impact else HIT_SQUASH_MINOR
		sx = 1.0 + (peak_x - 1.0) * env
		sy = 1.0 + (peak_y - 1.0) * env

		# 3~5px directional micro-knockback + crisp high-frequency jitter.
		var amp := lerpf(HIT_JITTER_PX_MIN, HIT_JITTER_PX_MAX, float(absi(seed_v) % 100) / 99.0)
		var kick := dir * amp * (1.0 - st) * (1.0 - st)
		var perp := Vector2(-dir.y, dir.x)
		var vib := sin(st * TAU * 3.0 + float(absi(seed_v) % 17)) * (amp * 0.45) * (1.0 - st)
		offset_px = kick + perp * vib

	return {
		"active": true,
		"flash_amount": flash,
		"sx": sx,
		"sy": sy,
		"offset_px": offset_px,
	}


static func hit_spark_count_for(seed_v: int = 0) -> int:
	return HIT_SPARK_MIN + (absi(seed_v) % (HIT_SPARK_MAX - HIT_SPARK_MIN + 1))


static func hit_spark_colors(armored: bool) -> PackedColorArray:
	if armored:
		return PackedColorArray([
			Color("#ffffff"),
			Color("#dce8f5"),
			Color("#f7da70"),
			Color("#ccb356"),
		])
	return PackedColorArray([
		Color("#ffffff"),
		Color("#2e2e2e"),
		Color("#d33a3d"),
		Color("#f1ebb1"),
	])


## Pre-burst death telegraph pose over DEATH_TELEGRAPH_LIFE (0.07s).
## Swells quickly to 1.25x; first frame does crisp B&W invert, then solid pure white.
static func death_telegraph_pose(age: float) -> Dictionary:
	var t := clampf(age / DEATH_TELEGRAPH_LIFE, 0.0, 1.0)
	var ease_out := 1.0 - (1.0 - t) * (1.0 - t)
	var scale := lerpf(1.0, DEATH_TELEGRAPH_SCALE, ease_out)
	var invert := 1.0 if age < DEATH_TELEGRAPH_INVERT_LIFE else 0.0
	var flash := 0.0 if age < DEATH_TELEGRAPH_INVERT_LIFE else 1.0
	return {
		"scale": scale,
		"flash_amount": flash,
		"invert_amount": invert,
		"done": age >= DEATH_TELEGRAPH_LIFE,
	}


static func phase_speed(enemy_id: String, tier: String = "normal", is_elite: bool = false) -> float:
	var p := profile_for(enemy_id, tier, is_elite)
	# Ground hoppers: one hop per |sin| period -> phase advances at freq * PI.
	return float(p["freq"]) * (TAU if bool(p["float"]) else PI)


static func _id_phase(enemy_id: String) -> float:
	return float(absi(enemy_id.hash()) % 628) / 100.0


static func is_big_death(tier: String, is_elite: bool) -> bool:
	return is_elite or tier in ["elite", "miniboss", "boss"]


## Deterministic shard count per enemy instance seed.
static func shard_count_for(tier: String, is_elite: bool, seed_v: int = 0) -> int:
	var lo := BIG_SHARDS_MIN if is_big_death(tier, is_elite) else NORMAL_SHARDS_MIN
	var hi := BIG_SHARDS_MAX if is_big_death(tier, is_elite) else NORMAL_SHARDS_MAX
	return lo + (absi(seed_v) % (hi - lo + 1))


static func ray_count_for(tier: String, is_elite: bool, seed_v: int = 0) -> int:
	var lo := BIG_RAYS_MIN if is_big_death(tier, is_elite) else NORMAL_RAYS_MIN
	var hi := BIG_RAYS_MAX if is_big_death(tier, is_elite) else NORMAL_RAYS_MAX
	return lo + (absi(seed_v) % (hi - lo + 1))


static func shard_life_for(seed_v: int) -> float:
	return lerpf(SHARD_LIFE_MIN, SHARD_LIFE_MAX, float(absi(seed_v) % 1000) / 999.0)


static func clear_palette_cache() -> void:
	_palette_cache.clear()


## Representative colours sampled from the enemy's own cutout PNG: the coarse
## black ink outline plus the painted body colours, ordered by coverage.
static func shard_palette(enemy_id: String) -> PackedColorArray:
	if _palette_cache.has(enemy_id):
		return _palette_cache[enemy_id]
	var out := PackedColorArray()
	var img: Image = EnemyStageVisuals._load_cutout_source(enemy_id)
	if img != null:
		var counts := {}
		var w := img.get_width()
		var h := img.get_height()
		var step := maxi(1, int(float(maxi(w, h)) / 96.0))
		for y in range(0, h, step):
			for x in range(0, w, step):
				var c := img.get_pixel(x, y)
				if c.a < 0.6:
					continue
				# Quantize to 5 bits per channel so anti-aliased shades merge.
				var key := (int(c.r * 31.0) << 10) | (int(c.g * 31.0) << 5) | int(c.b * 31.0)
				if counts.has(key):
					var e: Array = counts[key]
					e[0] = int(e[0]) + 1
					e[1] = (e[1] as Color) + Color(c.r, c.g, c.b, 0.0)
				else:
					counts[key] = [1, Color(c.r, c.g, c.b, 0.0)]
		var entries: Array = []
		for k in counts.keys():
			var e2: Array = counts[k]
			var n := int(e2[0])
			var avg: Color = (e2[1] as Color) / float(n)
			entries.append([n, Color(avg.r, avg.g, avg.b, 1.0)])
		entries.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
		var ink_added := false
		for ent in entries:
			var col: Color = ent[1]
			var luma := col.r * 0.299 + col.g * 0.587 + col.b * 0.114
			if luma <= INK_LUMA_MAX:
				if ink_added:
					continue
				ink_added = true
			out.append(col)
			if out.size() >= PALETTE_MAX:
				break
		if not ink_added:
			# Guarantee the ink line is represented: darkest sampled colour.
			var darkest := Color(0.12, 0.11, 0.12, 1.0)
			var best := 2.0
			for ent2 in entries:
				var c2: Color = ent2[1]
				var l2 := c2.r * 0.299 + c2.g * 0.587 + c2.b * 0.114
				if l2 < best:
					best = l2
					darkest = c2
			if out.size() >= PALETTE_MAX:
				out[out.size() - 1] = darkest
			else:
				out.append(darkest)
	_palette_cache[enemy_id] = out
	return out
