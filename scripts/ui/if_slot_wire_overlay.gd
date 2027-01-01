extends Control
class_name IFSlotWireOverlay

## v5 retro PCB logic wires drawn in the 30px SlotWiringLane above the 10 recipe slots.
## Bottom rail: main-shot chain. Up to 2 upper tracks: trigger/host rounded circuit traces with ▼ arrows.
## Rounded corners (4~6px), solder pads at slot anchors, traveling current pulses on activation,
## and a restrained ambient micro-flow on live traces. Everything is drawn in _draw(): zero child nodes.

const DEFAULT_LANE_HEIGHT := 30.0
const DEFAULT_SLOT_COUNT := 10
const LINE_W := 2.2
const CORNER_RADIUS := 5.0
const ARC_STEPS := 5
const PAD_OUTER_R := 3.2
const PAD_HOLE_R := 1.4
const MAIN_RAIL_OFFSET := 5.5
const TRACK_TOP_Y := 5.5
const TRACK_LOW_Y := 13.0

const MAX_CURRENT_PULSES := 24
const CURRENT_LEN_FRAC := 0.22
const AMBIENT_PERIOD := 2.2
const AMBIENT_ALPHA := 0.33
const AMBIENT_LEN_FRAC := 0.07
const MAIN_TRACK_COUNT := 2

const ENERGIZE_MAIN_TIME := 0.32
const ENERGIZE_TRIGGER_STEP := 0.06
const ENERGIZE_TRIGGER_TIME := 0.16
const ENERGIZE_MAX_TIME := 0.56
const FIRE_PULSE_TIME := 0.16
const TRIGGER_PULSE_TIME := 0.22

var lane_height: float = DEFAULT_LANE_HEIGHT
var slot_count: int = DEFAULT_SLOT_COUNT

var _anchor_xs: PackedFloat32Array = PackedFloat32Array()
var _holders: Array = []
var _graph: Dictionary = {}
var _main_slots: Array[int] = []
## Parsed trigger edges: {"from_slot": int, "to_slots": Array[int], "kind": String, "trigger_id": String,
##   "track": int, "x_shift": float, "color_index": int, "lo": float, "hi": float}
var _edges: Array[Dictionary] = []

var _energize_t: float = -1.0
var _energize_duration: float = 0.0
var _fire_t: float = -1.0
## from_slot -> elapsed seconds
var _trigger_pulses: Dictionary = {}
## kind -> elapsed seconds (pulses matching by kind)
var _kind_pulses: Dictionary = {}
var _all_trigger_pulse_t: float = -1.0

var _skin_revision: int = -1

## Active traveling current beams (hard cap MAX_CURRENT_PULSES, oldest overwritten).
var _current_pulses: Array[Dictionary] = []
var _ambient_phase: float = 0.0
var _wire_idle_hz: float = 30.0
var _idle_redraw_accum: float = 0.0
var _anim_redraw_accum: float = 0.0
const PULSE_COALESCE_SEC := 0.04
var _quality_cb: Callable


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	IFUITheme.watch(self)
	refresh_skin()
	_quality_cb = _apply_quality_profile
	GameSettings.connect_quality_changed(_quality_cb)
	_apply_quality_profile()


func _exit_tree() -> void:
	if _quality_cb.is_valid():
		GameSettings.disconnect_quality_changed(_quality_cb)


func _apply_quality_profile(_prof: Variant = null) -> void:
	var prof := GameSettings.get_quality_profile()
	_wire_idle_hz = float(prof.get("wire_idle_hz", 30.0))
	_idle_redraw_accum = 0.0
	_update_processing()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		if not _holders.is_empty():
			_recompute_from_holders()
		queue_redraw()


# ---------------------------------------------------------------- public API

## Set slot center X positions in this control's local coordinates.
## Also accepts an Array of slot holder Controls (or dictionaries with a "holder"/"panel" Control),
## which are converted to local center X automatically.
func set_slot_geometry(slot_centers_x: Variant, wire_bottom_y: float = 30.0) -> void:
	set_slot_anchors(slot_centers_x, wire_bottom_y)


func set_slot_anchors(anchor_xs: Variant, p_lane_height: float = DEFAULT_LANE_HEIGHT) -> void:
	if p_lane_height > 0.0:
		lane_height = p_lane_height
	if anchor_xs is Array and not (anchor_xs is PackedFloat32Array):
		var arr: Array = anchor_xs
		var looks_like_nodes := false
		for v in arr:
			if v is Object or v is Dictionary:
				looks_like_nodes = true
				break
		if looks_like_nodes or arr.is_empty():
			set_slot_holders(arr)
			return
		var packed := PackedFloat32Array()
		for v in arr:
			if v is float or v is int:
				packed.append(float(v))
		_holders.clear()
		_anchor_xs = packed
	elif anchor_xs is PackedFloat32Array:
		_holders.clear()
		_anchor_xs = anchor_xs
	elif anchor_xs is PackedFloat64Array:
		_holders.clear()
		_anchor_xs = PackedFloat32Array(anchor_xs)
	_rebuild_edges()
	_update_processing()
	queue_redraw()


## Derive slot centers from holder controls. Falls back to even spacing while layout is pending.
func set_slot_holders(slot_holders: Array, p_lane_height: float = -1.0) -> void:
	if p_lane_height > 0.0:
		lane_height = p_lane_height
	_holders = slot_holders.duplicate()
	if not _holders.is_empty():
		slot_count = maxi(slot_count, _holders.size()) if _graph.is_empty() else slot_count
	_recompute_from_holders()
	_rebuild_edges()
	_update_processing()
	queue_redraw()


func set_logic_graph(graph_or_main_slots: Variant, trigger_edges_arg: Variant = null) -> void:
	var graph: Dictionary = {}
	if graph_or_main_slots is Dictionary:
		graph = graph_or_main_slots
	elif graph_or_main_slots is Array:
		graph = {
			"main_slots": graph_or_main_slots,
			"trigger_edges": trigger_edges_arg if trigger_edges_arg is Array else [],
		}
	_graph = graph.duplicate(true) if graph != null else {}
	slot_count = DEFAULT_SLOT_COUNT
	var sc: Variant = _graph.get("slot_count", DEFAULT_SLOT_COUNT)
	if sc is int or sc is float:
		slot_count = clampi(int(sc), 1, 64)
	_main_slots.clear()
	var mains: Variant = _graph.get("main_slots", [])
	if mains is Array:
		for v in mains:
			var idx := _to_index(v)
			if idx >= 0 and idx < slot_count and not _main_slots.has(idx):
				_main_slots.append(idx)
	if not _holders.is_empty():
		_recompute_from_holders()
	_rebuild_edges()
	_update_processing()
	queue_redraw()


## Shake finished: light the main chain left-to-right with a sliding pixel spark, then the trigger branches.
func play_shake_energize() -> void:
	_energize_t = 0.0
	_clear_energize_currents()
	var trig_count := _edges.size()
	_energize_duration = ENERGIZE_MAIN_TIME
	if trig_count > 0:
		_energize_duration += float(trig_count - 1) * ENERGIZE_TRIGGER_STEP + ENERGIZE_TRIGGER_TIME + 0.02
	_energize_duration = clampf(_energize_duration, 0.42, ENERGIZE_MAX_TIME)
	var main_time := minf(ENERGIZE_MAIN_TIME, _energize_duration * 0.7)
	var accent := _ensure_contrast(IFUITheme.palette_color("accent_primary", Color("#FF1A38")))
	var main_path := _main_rail_path()
	if main_path.size() >= 2:
		_spawn_current(main_path, 0.0, main_time, accent, true, _main_slots, true)
	for i in _edges.size():
		var start := main_time + float(i) * ENERGIZE_TRIGGER_STEP
		var dur := maxf(minf(ENERGIZE_TRIGGER_TIME + 0.06, _energize_duration - start), 0.08)
		_spawn_trigger_currents(i, start, dur, true)
	_wake()


func pulse_main_fire() -> void:
	# 40ms 窗口内合批连发脉冲，避免 10 槽高频发射反复堆积电流与重绘
	if _fire_t >= 0.0 and _fire_t < PULSE_COALESCE_SEC:
		_fire_t = 0.0
		return
	_fire_t = 0.0
	var accent := _ensure_contrast(IFUITheme.palette_color("accent_primary", Color("#FF1A38")))
	var main_path := _main_rail_path()
	if main_path.size() >= 2:
		_spawn_current(main_path, 0.0, FIRE_PULSE_TIME, accent, false, _main_slots, true)
	_wake()


func pulse_trigger(from_slot: int, kind: String = "") -> void:
	var matched := false
	if from_slot >= 0:
		for e in _edges:
			if int(e["from_slot"]) == from_slot:
				matched = true
				break
		if matched:
			var prev_t := float(_trigger_pulses.get(from_slot, -1.0))
			_trigger_pulses[from_slot] = 0.0
			if prev_t < 0.0 or prev_t >= PULSE_COALESCE_SEC or _current_pulses.size() < 24:
				for i in _edges.size():
					if int(_edges[i]["from_slot"]) == from_slot:
						_spawn_trigger_currents(i, 0.0, TRIGGER_PULSE_TIME, false)
	if not matched and not kind.is_empty():
		var k := _norm_kind(kind)
		for e in _edges:
			if _norm_kind(str(e["kind"])) == k or _norm_kind(str(e["trigger_id"])) == k:
				matched = true
				break
		if matched:
			_kind_pulses[k] = 0.0
			for i in _edges.size():
				if _norm_kind(str(_edges[i]["kind"])) == k or _norm_kind(str(_edges[i]["trigger_id"])) == k:
					_spawn_trigger_currents(i, 0.0, TRIGGER_PULSE_TIME, false)
	if not matched:
		# Unknown source: flash every trigger branch so the feedback is never lost.
		_all_trigger_pulse_t = 0.0
		for i in _edges.size():
			_spawn_trigger_currents(i, 0.0, TRIGGER_PULSE_TIME, false)
	_wake()


func refresh_skin() -> void:
	_skin_revision = IFUITheme.palette_revision()
	queue_redraw()


# ---------------------------------------------------------------- inspection (tests / upper layers)

func get_main_slots() -> Array[int]:
	return _main_slots.duplicate()


func get_trigger_edges() -> Array[Dictionary]:
	return _edges.duplicate(true)


func get_trigger_tracks() -> Array[int]:
	var out: Array[int] = []
	for e in _edges:
		out.append(int(e["track"]))
	return out


func get_slot_anchor_xs() -> PackedFloat32Array:
	return _resolved_anchors()


func is_energizing() -> bool:
	return _energize_t >= 0.0


func get_energize_time() -> float:
	return _energize_t


func get_energize_duration() -> float:
	return _energize_duration


func get_main_fire_pulse() -> float:
	if _fire_t < 0.0:
		return 0.0
	return clampf(1.0 - _fire_t / FIRE_PULSE_TIME, 0.0, 1.0)


func get_trigger_pulse(from_slot: int) -> float:
	var best := 0.0
	if _trigger_pulses.has(from_slot):
		best = maxf(best, clampf(1.0 - float(_trigger_pulses[from_slot]) / TRIGGER_PULSE_TIME, 0.0, 1.0))
	if _all_trigger_pulse_t >= 0.0:
		best = maxf(best, clampf(1.0 - _all_trigger_pulse_t / TRIGGER_PULSE_TIME, 0.0, 1.0))
	for e in _edges:
		if int(e["from_slot"]) == from_slot:
			for k in _kind_pulses.keys():
				if _norm_kind(str(e["kind"])) == k or _norm_kind(str(e["trigger_id"])) == k:
					best = maxf(best, clampf(1.0 - float(_kind_pulses[k]) / TRIGGER_PULSE_TIME, 0.0, 1.0))
	return best


## True only while an active energize / pulse animation plays. The ambient micro-flow does not count.
func is_animating() -> bool:
	return _energize_t >= 0.0 or _fire_t >= 0.0 or not _trigger_pulses.is_empty() \
		or not _kind_pulses.is_empty() or _all_trigger_pulse_t >= 0.0 or not _current_pulses.is_empty()


func get_current_pulse_count() -> int:
	return _current_pulses.size()


## Normalized travel progress (0..1) of each active beam; delayed beams report 0.
func get_current_pulse_progresses() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in _current_pulses:
		out.append(_pulse_progress(p))
	return out


func get_ambient_phase() -> float:
	return _ambient_phase


func has_live_wires() -> bool:
	return _main_slots.size() >= 2 or not _edges.is_empty()


func advance(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	if _energize_t >= 0.0:
		_energize_t += dt
		if _energize_t >= _energize_duration:
			_energize_t = -1.0
	if _fire_t >= 0.0:
		_fire_t += dt
		if _fire_t >= FIRE_PULSE_TIME:
			_fire_t = -1.0
	for key in _trigger_pulses.keys():
		var t := float(_trigger_pulses[key]) + dt
		if t >= TRIGGER_PULSE_TIME:
			_trigger_pulses.erase(key)
		else:
			_trigger_pulses[key] = t
	for key in _kind_pulses.keys():
		var t := float(_kind_pulses[key]) + dt
		if t >= TRIGGER_PULSE_TIME:
			_kind_pulses.erase(key)
		else:
			_kind_pulses[key] = t
	if _all_trigger_pulse_t >= 0.0:
		_all_trigger_pulse_t += dt
		if _all_trigger_pulse_t >= TRIGGER_PULSE_TIME:
			_all_trigger_pulse_t = -1.0
	if _energize_t < 0.0:
		_clear_energize_currents()
	_advance_currents(dt)
	_ambient_phase = fmod(_ambient_phase + dt, AMBIENT_PERIOD * 64.0)
	if is_animating():
		_idle_redraw_accum = 0.0
		var q := GameSettings.get_quality()
		var anim_interval := (1.0 / 30.0) if q == "smooth" else ((1.0 / 45.0) if q == "standard" else (1.0 / 60.0))
		_anim_redraw_accum += dt
		if _anim_redraw_accum >= anim_interval:
			_anim_redraw_accum = fmod(_anim_redraw_accum, anim_interval)
			queue_redraw()
	elif _wire_idle_hz > 0.0:
		_idle_redraw_accum += dt
		var interval := 1.0 / _wire_idle_hz
		if _idle_redraw_accum >= interval:
			_idle_redraw_accum = fmod(_idle_redraw_accum, interval)
			queue_redraw()
	_update_processing()


func _process(delta: float) -> void:
	advance(delta)


func _wake() -> void:
	_idle_redraw_accum = 0.0
	set_process(true)
	queue_redraw()


## Keep processing while active animations run, or while live wires have ambient flow enabled.
func _update_processing() -> void:
	set_process(is_animating() or (has_live_wires() and _wire_idle_hz > 0.0))


# ---------------------------------------------------------------- parsing / layout

static func _to_index(v: Variant) -> int:
	if v is int:
		return v
	if v is float and is_finite(v):
		return int(v)
	if v is String and (v as String).is_valid_int():
		return int(v)
	return -1


static func _norm_kind(k: String) -> String:
	return k.strip_edges().to_lower().trim_prefix("on_")


func _holder_control(v: Variant) -> Control:
	if v is Control and is_instance_valid(v):
		return v as Control
	if v is Dictionary:
		for key in ["holder", "panel", "chip"]:
			var c: Variant = (v as Dictionary).get(key)
			if c is Control and is_instance_valid(c):
				return c as Control
	return null


func _recompute_from_holders() -> void:
	var out := PackedFloat32Array()
	var any_valid := false
	var origin_x := global_position.x if is_inside_tree() else 0.0
	for h in _holders:
		var c := _holder_control(h)
		var x := NAN
		if c != null and c.is_inside_tree() and is_inside_tree() and c.size.x > 0.5:
			x = c.global_position.x + c.size.x * 0.5 - origin_x
			any_valid = true
		out.append(x)
	if not any_valid:
		_anchor_xs = PackedFloat32Array()
		return
	# Fill holders without layout from neighbours / even spacing.
	var fallback := _even_anchors(out.size())
	for i in out.size():
		if is_nan(out[i]):
			out[i] = fallback[i]
	_anchor_xs = out


func _even_anchors(count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var w := size.x
	if w <= 1.0:
		w = float(maxi(count, 1)) * 36.0
	for i in count:
		out.append((float(i) + 0.5) * w / float(maxi(count, 1)))
	return out


func _resolved_anchors() -> PackedFloat32Array:
	var need := slot_count
	for m in _main_slots:
		need = maxi(need, m + 1)
	for e in _edges:
		need = maxi(need, int(e["from_slot"]) + 1)
	if _anchor_xs.size() >= need and need > 0:
		var ok := true
		for x in _anchor_xs:
			if is_nan(x):
				ok = false
		if ok:
			return _anchor_xs
	var even := _even_anchors(maxi(need, 1))
	for i in mini(_anchor_xs.size(), even.size()):
		if not is_nan(_anchor_xs[i]):
			even[i] = _anchor_xs[i]
	return even


func _anchor_x(anchors: PackedFloat32Array, idx: int) -> float:
	if idx < 0 or idx >= anchors.size():
		return 0.0
	return roundf(anchors[idx])


func _rebuild_edges() -> void:
	_edges.clear()
	var raw: Variant = _graph.get("trigger_edges", [])
	if not (raw is Array):
		return
	var anchors := _resolved_anchors()
	for item in raw:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var from := _to_index(d.get("from_slot", -1))
		if from < 0 or from >= slot_count:
			continue
		var tos: Array[int] = []
		var tv: Variant = d.get("to_slots", [])
		if tv is Array:
			for t in tv:
				var ti := _to_index(t)
				if ti >= 0 and ti < slot_count and ti != from and not tos.has(ti):
					tos.append(ti)
		elif tv is int or tv is float:
			var ti := _to_index(tv)
			if ti >= 0 and ti < slot_count and ti != from:
				tos.append(ti)
		var lo := _anchor_x(anchors, from)
		var hi := lo
		for t in tos:
			lo = minf(lo, _anchor_x(anchors, t))
			hi = maxf(hi, _anchor_x(anchors, t))
		_edges.append({
			"from_slot": from,
			"to_slots": tos,
			"kind": str(d.get("kind", "")),
			"trigger_id": str(d.get("trigger_id", "")),
			"track": 0,
			"x_shift": 0.0,
			"color_index": _edges.size(),
			"lo": lo,
			"hi": hi,
		})
	_assign_tracks()


static func _spans_overlap(a: Dictionary, b: Dictionary) -> bool:
	return not (float(a["hi"]) + 3.0 < float(b["lo"]) or float(b["hi"]) + 3.0 < float(a["lo"]))


## Greedy: first track with no horizontal overlap; otherwise alternate tracks and nudge the source X.
func _assign_tracks() -> void:
	var occupants: Array = [[], []]
	for i in _edges.size():
		var e: Dictionary = _edges[i]
		var placed := -1
		for t in MAIN_TRACK_COUNT:
			var clash := false
			for o in occupants[t]:
				if _spans_overlap(e, o):
					clash = true
					break
			if not clash:
				placed = t
				break
		if placed >= 0:
			e["track"] = placed
			e["x_shift"] = 0.0
		else:
			var t := i % MAIN_TRACK_COUNT
			# Prefer the less crowded track when counts differ.
			if (occupants[0] as Array).size() != (occupants[1] as Array).size():
				t = 0 if (occupants[0] as Array).size() < (occupants[1] as Array).size() else 1
			e["track"] = t
			var reuse := 0
			for o in occupants[t]:
				if _spans_overlap(e, o):
					reuse += 1
			e["x_shift"] = float(reuse) * 3.0 * (1.0 if reuse % 2 == 1 else -1.0)
		(occupants[int(e["track"])] as Array).append(e)


# ---------------------------------------------------------------- colors

func _paper() -> Color:
	return IFUITheme.palette_color("paper", Color("#FFFFFF"))


func _ensure_contrast(c: Color) -> Color:
	var paper := _paper()
	var ink := IFUITheme.palette_color("ink", Color("#000000"))
	if absf(c.get_luminance() - paper.get_luminance()) < 0.22:
		return c.lerp(ink, 0.6)
	return c


func _main_static_color() -> Color:
	var ink := IFUITheme.palette_color("ink", Color("#000000"))
	var muted := IFUITheme.palette_color("muted", Color("#888888"))
	var c := ink.lerp(muted, 0.45)
	c.a = 0.85
	return c


func _trigger_color(index: int) -> Color:
	var palette: Array[Color] = [
		IFUITheme.palette_color("accent_primary", Color("#FF1A38")),
		IFUITheme.palette_color("accent_secondary_1", Color("#888888")),
		IFUITheme.palette_color("accent_secondary_2", Color("#FF1A38")),
	]
	return _ensure_contrast(palette[index % palette.size()])


# ---------------------------------------------------------------- drawing

func _lane_h() -> float:
	return size.y if size.y > 1.0 else lane_height


func _hline(x0: float, x1: float, y: float, color: Color, w: float = LINE_W) -> void:
	var a := roundf(minf(x0, x1))
	var b := roundf(maxf(x0, x1))
	var top := roundf(y - w * 0.5)
	draw_rect(Rect2(a - w * 0.5 + (0.0 if w <= 2.0 else 0.0), top, (b - a) + w, w), color)


func _vline(x: float, y0: float, y1: float, color: Color, w: float = LINE_W) -> void:
	var a := roundf(minf(y0, y1))
	var b := roundf(maxf(y0, y1))
	var left := roundf(x - w * 0.5)
	draw_rect(Rect2(left, a, w, (b - a) + w * 0.0), color)


func _square(center: Vector2, side: float, color: Color) -> void:
	var half := floorf(side * 0.5)
	draw_rect(Rect2(roundf(center.x) - half, roundf(center.y) - half, side, side), color)


## Pixel ▼ arrow, 5px wide × 3px tall, tip at (cx, tip_y).
func _arrow_down(cx: float, tip_y: float, color: Color) -> void:
	var x := roundf(cx)
	var y := roundf(tip_y)
	draw_rect(Rect2(x - 2.0, y - 2.0, 5.0, 1.0), color)
	draw_rect(Rect2(x - 1.0, y - 1.0, 3.0, 1.0), color)
	draw_rect(Rect2(x, y, 1.0, 1.0), color)


func _track_y(track: int) -> float:
	var h := _lane_h()
	var scale := h / DEFAULT_LANE_HEIGHT
	return roundf((TRACK_TOP_Y if track == 1 else TRACK_LOW_Y) * scale)


func _main_y() -> float:
	return roundf(_lane_h() - MAIN_RAIL_OFFSET)


func _pad_y() -> float:
	return _lane_h() - PAD_OUTER_R - 0.4


func _main_energize_progress() -> float:
	if _energize_t < 0.0:
		return -1.0
	var main_time := minf(ENERGIZE_MAIN_TIME, _energize_duration * 0.7)
	return clampf(_energize_t / main_time, 0.0, 1.0)


func _trigger_energize(i: int) -> float:
	if _energize_t < 0.0:
		return 0.0
	var main_time := minf(ENERGIZE_MAIN_TIME, _energize_duration * 0.7)
	var start := main_time + float(i) * ENERGIZE_TRIGGER_STEP
	if _energize_t < start:
		return 0.0
	# 1 at the moment it lights, fading back to 0 by the end of the energize.
	var local := (_energize_t - start) / ENERGIZE_TRIGGER_TIME
	if local < 0.35:
		return clampf(local / 0.35, 0.0, 1.0)
	var tail := (_energize_duration - start - ENERGIZE_TRIGGER_TIME * 0.35)
	return clampf(1.0 - (local - 0.35) * ENERGIZE_TRIGGER_TIME / maxf(tail, 0.01), 0.0, 1.0)


# ---------------------------------------------------------------- rounded PCB geometry

## Smooth every corner of a polyline into an arc of about corner_radius
## (clamped to half of each adjacent segment so arcs never overlap or overshoot).
static func build_rounded_polyline(raw_points: PackedVector2Array, corner_radius: float = 5.0, arc_steps: int = 5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in raw_points:
		if not (is_finite(p.x) and is_finite(p.y)):
			continue
		if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 0.01:
			pts.append(p)
	if pts.size() < 3 or not is_finite(corner_radius) or corner_radius <= 0.0:
		return pts
	var steps := maxi(arc_steps, 1)
	var out := PackedVector2Array()
	out.append(pts[0])
	for i in range(1, pts.size() - 1):
		var a := pts[i - 1]
		var b := pts[i]
		var c := pts[i + 1]
		var v1 := a - b
		var v2 := c - b
		var l1 := v1.length()
		var l2 := v2.length()
		if l1 < 0.01 or l2 < 0.01:
			out.append(b)
			continue
		var d1 := v1 / l1
		var d2 := v2 / l2
		var ang := acos(clampf(d1.dot(d2), -1.0, 1.0))
		if ang > PI - 0.05 or ang < 0.05:
			out.append(b)
			continue
		var tan_half := tan(ang * 0.5)
		var sin_half := sin(ang * 0.5)
		if tan_half < 0.001 or sin_half < 0.001:
			out.append(b)
			continue
		var tdist := corner_radius / tan_half
		var max_t := minf(l1, l2) * 0.5
		if tdist > max_t:
			tdist = max_t
		var r := tdist * tan_half
		if r < 0.35:
			out.append(b)
			continue
		var p1 := b + d1 * tdist
		var p2 := b + d2 * tdist
		var bis := d1 + d2
		if bis.length() < 0.0001:
			out.append(b)
			continue
		var center := b + bis.normalized() * (r / sin_half)
		var a0 := (p1 - center).angle()
		var a1 := (p2 - center).angle()
		var delta := wrapf(a1 - a0, -PI, PI)
		out.append(p1)
		for s in range(1, steps):
			var aa := a0 + delta * float(s) / float(steps)
			out.append(center + Vector2(cos(aa), sin(aa)) * r)
		out.append(p2)
	out.append(pts[pts.size() - 1])
	return out


## Continuous sub-polyline between normalized arc-length positions t_start and t_end (0..1).
static func sample_polyline_segment(pts: PackedVector2Array, t_start: float, t_end: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.is_empty():
		return out
	if pts.size() == 1:
		out.append(pts[0])
		return out
	var a := clampf(t_start if is_finite(t_start) else 0.0, 0.0, 1.0)
	var b := clampf(t_end if is_finite(t_end) else 1.0, 0.0, 1.0)
	if b < a:
		var tmp := a
		a = b
		b = tmp
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	if total <= 0.0001:
		out.append(pts[0])
		return out
	var d0 := a * total
	var d1 := b * total
	var acc := 0.0
	for i in range(pts.size() - 1):
		var seg_len := pts[i].distance_to(pts[i + 1])
		var seg_start := acc
		var seg_end := acc + seg_len
		acc = seg_end
		if seg_len <= 0.0001 or seg_end < d0:
			continue
		if seg_start > d1:
			break
		var l0 := clampf((d0 - seg_start) / seg_len, 0.0, 1.0)
		var l1 := clampf((d1 - seg_start) / seg_len, 0.0, 1.0)
		var q0 := pts[i].lerp(pts[i + 1], l0)
		var q1 := pts[i].lerp(pts[i + 1], l1)
		if out.is_empty():
			out.append(q0)
		if l1 > l0 + 0.00001:
			if l1 >= 0.99999 and i + 1 < pts.size() - 1 and seg_end <= d1:
				out.append(pts[i + 1])
			else:
				out.append(q1)
		if seg_end >= d1:
			break
	if out.size() == 1:
		out.append(out[0])
	return out


static func polyline_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total


func _main_xs(anchors: PackedFloat32Array) -> Array[float]:
	var xs: Array[float] = []
	for m in _main_slots:
		xs.append(_anchor_x(anchors, m))
	xs.sort()
	return xs


## Main rail path: up from the leftmost main pad, along the rail, down into the rightmost main pad.
func _main_rail_path() -> PackedVector2Array:
	if _main_slots.size() < 2:
		return PackedVector2Array()
	var anchors := _resolved_anchors()
	var xs := _main_xs(anchors)
	var y := _main_y()
	var py := _pad_y() - PAD_OUTER_R
	var raw := PackedVector2Array([Vector2(xs[0], py), Vector2(xs[0], y)])
	for x in xs:
		raw.append(Vector2(x, y))
	raw.append(Vector2(xs[xs.size() - 1], py))
	return build_rounded_polyline(raw, CORNER_RADIUS, ARC_STEPS)


## Trigger branch path from the source pad up to its track, across, and down into the target pad.
func _trigger_branch_path(e: Dictionary, target: int, anchors: PackedFloat32Array) -> PackedVector2Array:
	var fx := _anchor_x(anchors, int(e["from_slot"])) + float(e["x_shift"])
	var tx := _anchor_x(anchors, target)
	var ty := _track_y(int(e["track"]))
	var py := _pad_y() - PAD_OUTER_R + 1.0
	var raw := PackedVector2Array([Vector2(fx, py), Vector2(fx, ty), Vector2(tx, ty), Vector2(tx, py)])
	return build_rounded_polyline(raw, CORNER_RADIUS, ARC_STEPS)


# ---------------------------------------------------------------- current pulses

func _spawn_current(path: PackedVector2Array, delay: float, duration: float, color: Color, energize: bool, targets: Array, main: bool = false) -> void:
	if path.size() < 2 or duration <= 0.0:
		return
	if _current_pulses.size() >= MAX_CURRENT_PULSES:
		_current_pulses.remove_at(0)
	_current_pulses.append({
		"path": path,
		"delay": maxf(delay, 0.0),
		"age": 0.0,
		"duration": duration,
		"len": CURRENT_LEN_FRAC,
		"color": color,
		"energize": energize,
		"targets": targets.duplicate(),
		"main": main,
	})


func _spawn_trigger_currents(i: int, delay: float, duration: float, energize: bool) -> void:
	if i < 0 or i >= _edges.size():
		return
	var e: Dictionary = _edges[i]
	var anchors := _resolved_anchors()
	var col := _trigger_color(int(e["color_index"]))
	var tos: Array = e["to_slots"]
	if tos.is_empty():
		var fx := _anchor_x(anchors, int(e["from_slot"])) + float(e["x_shift"])
		var raw := PackedVector2Array([Vector2(fx, _pad_y()), Vector2(fx, _track_y(int(e["track"])))])
		_spawn_current(raw, delay, duration, col, energize, [int(e["from_slot"])])
		return
	for t in tos:
		_spawn_current(_trigger_branch_path(e, int(t), anchors), delay, duration, col, energize, [int(e["from_slot"]), int(t)])


func _clear_energize_currents() -> void:
	var kept: Array[Dictionary] = []
	for p in _current_pulses:
		if not bool(p["energize"]):
			kept.append(p)
	_current_pulses = kept


func _advance_currents(dt: float) -> void:
	if _current_pulses.is_empty():
		return
	var kept: Array[Dictionary] = []
	for p in _current_pulses:
		p["age"] = float(p["age"]) + dt
		if float(p["age"]) < float(p["delay"]) + float(p["duration"]):
			kept.append(p)
	_current_pulses = kept


func _pulse_progress(p: Dictionary) -> float:
	var local := float(p["age"]) - float(p["delay"])
	if local <= 0.0:
		return 0.0
	return clampf(local / maxf(float(p["duration"]), 0.0001), 0.0, 1.0)


# ---------------------------------------------------------------- drawing

func _trace(pts: PackedVector2Array, color: Color, w: float = LINE_W) -> void:
	if pts.size() < 2:
		return
	draw_polyline(pts, color, w, false)


## PCB solder pad: filled ring with a paper-colored hole; the hole flashes bright when lit.
func _solder_pad(center: Vector2, ring: Color, lit: float) -> void:
	var ink := IFUITheme.palette_color("ink", Color("#000000"))
	draw_circle(center, PAD_OUTER_R + 0.9, ink, true, -1.0, false)
	draw_circle(center, PAD_OUTER_R, ring, true, -1.0, false)
	var hole := _paper()
	if lit > 0.0:
		var hot := Color.WHITE if ring.get_luminance() < 0.75 else ring.lightened(0.5)
		hole = hole.lerp(hot, clampf(lit, 0.0, 1.0))
	draw_circle(center, PAD_HOLE_R, hole, true, -1.0, false)


func _draw_current_beam(p: Dictionary) -> void:
	if float(p["age"]) < float(p["delay"]):
		return
	var prog := _pulse_progress(p)
	var path: PackedVector2Array = p["path"]
	var lf := float(p["len"])
	# Head travels from 0 to 1+len so the tail fully exits at the target.
	var head := prog * (1.0 + lf)
	var tail := head - lf
	var seg := sample_polyline_segment(path, tail, minf(head, 1.0))
	if seg.size() < 2:
		return
	var col: Color = p["color"]
	var fade := 1.0
	if prog > 0.85:
		fade = clampf((1.0 - prog) / 0.15, 0.25, 1.0)
	var glow := col
	glow.a = 0.32 * fade
	draw_polyline(seg, glow, LINE_W + 4.0, false)
	var mid := col.lightened(0.35)
	mid.a = 0.9 * fade
	draw_polyline(seg, mid, LINE_W + 1.4, false)
	var core := Color.WHITE.lerp(col.lightened(0.6), 0.15)
	core.a = fade
	draw_polyline(seg, core, 1.6, false)


func _draw_ambient(path: PackedVector2Array, color: Color, offset: float) -> void:
	if path.size() < 2:
		return
	var t := fmod(_ambient_phase / AMBIENT_PERIOD + offset, 1.0)
	var head := t * (1.0 + AMBIENT_LEN_FRAC)
	var seg := sample_polyline_segment(path, head - AMBIENT_LEN_FRAC, minf(head, 1.0))
	if seg.size() < 2:
		return
	var c := color.lerp(Color.WHITE, 0.45)
	c.a = AMBIENT_ALPHA
	draw_polyline(seg, c, LINE_W + 0.6, false)


## Beam flash for a pad: source pads flash at launch, target pads flash on arrival.
func _beam_pad_lit(slot: int, arrival_only: bool) -> float:
	var best := 0.0
	for p in _current_pulses:
		if float(p["age"]) < float(p["delay"]) or bool(p["main"]):
			continue
		var tg: Array = p["targets"]
		if not tg.has(slot):
			continue
		var prog := _pulse_progress(p)
		if not arrival_only:
			best = maxf(best, clampf(1.0 - prog / 0.25, 0.0, 1.0) * 0.7)
		if prog > 0.75:
			best = maxf(best, clampf((prog - 0.75) / 0.2, 0.0, 1.0))
	return best


## Main-rail beams light each main pad as the beam head passes its x position.
func _main_beam_lit_at(x: float, xs: Array[float]) -> float:
	var best := 0.0
	var span := maxf(xs[xs.size() - 1] - xs[0], 1.0)
	var frac := clampf((x - xs[0]) / span, 0.0, 1.0)
	for p in _current_pulses:
		if not bool(p["main"]) or float(p["age"]) < float(p["delay"]):
			continue
		var prog := _pulse_progress(p)
		var head := prog * (1.0 + float(p["len"]))
		if head >= frac:
			best = maxf(best, clampf(1.0 - (head - frac) / 0.35, 0.3, 1.0))
	return best


## Fraction of the main path length where the rail reaches x (for the energize reveal).
func _rail_fraction_at_x(path: PackedVector2Array, x: float) -> float:
	var total := polyline_length(path)
	if total <= 0.0:
		return 1.0
	var acc := 0.0
	var best := -1.0
	var y := _main_y()
	for i in range(path.size() - 1):
		var a := path[i]
		var b := path[i + 1]
		var seg := a.distance_to(b)
		if absf(a.y - y) < 0.6 and absf(b.y - y) < 0.6 and seg > 0.0:
			var lo := minf(a.x, b.x)
			var hi := maxf(a.x, b.x)
			if x >= lo - 0.01 and x <= hi + 0.01:
				best = acc + seg * clampf(absf(x - a.x) / seg, 0.0, 1.0)
				break
		acc += seg
	if best < 0.0:
		return 0.0 if x < path[0].x else 1.0
	return clampf(best / total, 0.0, 1.0)


func _draw() -> void:
	if _skin_revision != IFUITheme.palette_revision():
		_skin_revision = IFUITheme.palette_revision()
	var anchors := _resolved_anchors()
	var h := _lane_h()
	_draw_main(anchors, h)
	for i in _edges.size():
		_draw_trigger(i, anchors, h)
	for p in _current_pulses:
		_draw_current_beam(p)


func _draw_main(anchors: PackedFloat32Array, h: float) -> void:
	var y := _main_y()
	var ink := IFUITheme.palette_color("ink", Color("#000000"))
	var accent := _ensure_contrast(IFUITheme.palette_color("accent_primary", Color("#FF1A38")))
	var fire := get_main_fire_pulse()
	var ep := _main_energize_progress()
	var pad_y := _pad_y()

	if _main_slots.is_empty():
		return
	var base := _main_static_color()
	if _main_slots.size() == 1:
		var x := _anchor_x(anchors, _main_slots[0])
		var c := base
		if fire > 0.0 or ep >= 0.0:
			c = c.lerp(accent, maxf(fire, 1.0 if ep >= 0.0 else 0.0))
		_trace(PackedVector2Array([Vector2(x, y), Vector2(x, pad_y - PAD_OUTER_R)]), c)
		_solder_pad(Vector2(x, pad_y), c, maxf(fire, 1.0 if ep >= 0.0 else 0.0))
		return

	var xs := _main_xs(anchors)
	var lit := base.lerp(accent, fire) if fire > 0.0 else base
	if fire > 0.5:
		lit = accent.lerp(ink, (fire - 0.5) * 0.4)

	var path := _main_rail_path()
	_trace(path, lit)
	for k in range(1, xs.size() - 1):
		_trace(PackedVector2Array([Vector2(xs[k], y), Vector2(xs[k], pad_y - PAD_OUTER_R)]), lit)

	var head := INF
	if ep >= 0.0:
		head = lerpf(xs[0], xs[xs.size() - 1], ep)
		var energized := sample_polyline_segment(path, 0.0, _rail_fraction_at_x(path, head))
		_trace(energized, accent, LINE_W + 0.4)
		for k in range(1, xs.size() - 1):
			if xs[k] <= head + 0.5:
				_trace(PackedVector2Array([Vector2(xs[k], y), Vector2(xs[k], pad_y - PAD_OUTER_R)]), accent)

	if ep < 0.0 and fire <= 0.0:
		_draw_ambient(path, base.lerp(accent, 0.5), 0.0)

	for k in xs.size():
		var x := xs[k]
		var lit_amt := 0.0
		var ring := base
		if ep >= 0.0 and x <= head + 0.5:
			lit_amt = 1.0
			ring = accent
		elif fire > 0.0:
			lit_amt = fire
			ring = accent
		var beam := _main_beam_lit_at(x, xs)
		if beam > lit_amt:
			lit_amt = beam
			ring = accent
		_solder_pad(Vector2(x, pad_y), ring, lit_amt)


func _draw_trigger(i: int, anchors: PackedFloat32Array, h: float) -> void:
	var e: Dictionary = _edges[i]
	var from := int(e["from_slot"])
	var tos: Array = e["to_slots"]
	var ty := _track_y(int(e["track"]))
	var shift := float(e["x_shift"])
	var base := _trigger_color(int(e["color_index"]))
	var ink := IFUITheme.palette_color("ink", Color("#000000"))
	var pulse := maxf(get_trigger_pulse(from), _trigger_energize(i))
	var col := base
	var w := LINE_W
	if pulse > 0.0:
		col = base.lerp(ink, pulse * 0.2).lerp(Color.WHITE if base.get_luminance() > 0.5 else base.lightened(0.4), pulse * 0.5)
		w = LINE_W + 0.4

	var fx := _anchor_x(anchors, from) + shift
	var pad_y := _pad_y()
	var src_lit := maxf(pulse, _beam_pad_lit(from, false))

	if tos.is_empty():
		_trace(PackedVector2Array([Vector2(fx, ty), Vector2(fx, pad_y - PAD_OUTER_R)]), col, w)
		_solder_pad(Vector2(fx, pad_y), col, src_lit)
		draw_circle(Vector2(fx, ty), 2.2, col, true, -1.0, true)
		return

	var paths: Array[PackedVector2Array] = []
	for t in tos:
		var path := _trigger_branch_path(e, int(t), anchors)
		paths.append(path)
		_trace(path, col, w)
	if pulse <= 0.0:
		var k := 0
		for path in paths:
			_draw_ambient(path, base, 0.37 * float(i) + 0.13 * float(k))
			k += 1

	_solder_pad(Vector2(fx, pad_y), col, src_lit)
	for t in tos:
		var ti := int(t)
		var x := _anchor_x(anchors, ti)
		var tip := pad_y - PAD_OUTER_R - 0.6
		var tlit := maxf(pulse, _beam_pad_lit(ti, true))
		var acol := col.lerp(Color.WHITE, tlit * 0.6) if tlit > 0.0 else col
		_arrow_down(x, tip, acol)
		_solder_pad(Vector2(x, pad_y), col, tlit)
