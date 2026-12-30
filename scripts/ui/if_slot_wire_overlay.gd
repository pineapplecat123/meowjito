extends Control
class_name IFSlotWireOverlay

## v5 retro pixel logic wires drawn in the 30px SlotWiringLane above the 10 recipe slots.
## Bottom rail: main-shot chain. Up to 2 upper tracks: trigger/host right-angle brackets with ▼ arrows.

const DEFAULT_LANE_HEIGHT := 30.0
const DEFAULT_SLOT_COUNT := 10
const LINE_W := 2.0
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
	queue_redraw()


## Shake finished: light the main chain left-to-right with a sliding pixel spark, then the trigger branches.
func play_shake_energize() -> void:
	_energize_t = 0.0
	var trig_count := _edges.size()
	_energize_duration = ENERGIZE_MAIN_TIME
	if trig_count > 0:
		_energize_duration += float(trig_count - 1) * ENERGIZE_TRIGGER_STEP + ENERGIZE_TRIGGER_TIME + 0.02
	_energize_duration = clampf(_energize_duration, 0.42, ENERGIZE_MAX_TIME)
	_wake()


func pulse_main_fire() -> void:
	_fire_t = 0.0
	_wake()


func pulse_trigger(from_slot: int, kind: String = "") -> void:
	var matched := false
	if from_slot >= 0:
		for e in _edges:
			if int(e["from_slot"]) == from_slot:
				matched = true
				break
		if matched:
			_trigger_pulses[from_slot] = 0.0
	if not matched and not kind.is_empty():
		var k := _norm_kind(kind)
		for e in _edges:
			if _norm_kind(str(e["kind"])) == k or _norm_kind(str(e["trigger_id"])) == k:
				matched = true
				break
		if matched:
			_kind_pulses[k] = 0.0
	if not matched:
		# Unknown source: flash every trigger branch so the feedback is never lost.
		_all_trigger_pulse_t = 0.0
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


func is_animating() -> bool:
	return _energize_t >= 0.0 or _fire_t >= 0.0 or not _trigger_pulses.is_empty() \
		or not _kind_pulses.is_empty() or _all_trigger_pulse_t >= 0.0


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
	queue_redraw()
	if not is_animating():
		set_process(false)


func _process(delta: float) -> void:
	advance(delta)


func _wake() -> void:
	set_process(true)
	queue_redraw()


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
	return IFUITheme.palette_color("paper", Color("#F2EFE6"))


func _ensure_contrast(c: Color) -> Color:
	var paper := _paper()
	var ink := IFUITheme.palette_color("ink", Color("#2E2E2E"))
	if absf(c.get_luminance() - paper.get_luminance()) < 0.22:
		return c.lerp(ink, 0.6)
	return c


func _main_static_color() -> Color:
	var ink := IFUITheme.palette_color("ink", Color("#2E2E2E"))
	var muted := IFUITheme.palette_color("muted", Color("#756C41"))
	var c := ink.lerp(muted, 0.45)
	c.a = 0.85
	return c


func _trigger_color(index: int) -> Color:
	var palette: Array[Color] = [
		IFUITheme.palette_color("accent_primary", Color("#D33A3D")),
		IFUITheme.palette_color("accent_secondary_1", Color("#1CA84C")),
		IFUITheme.palette_color("accent_secondary_2", Color("#CCB356")),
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
	return roundf((5.0 if track == 1 else 13.0) * scale)


func _main_y() -> float:
	return roundf(_lane_h() - 5.0)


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


func _draw() -> void:
	if _skin_revision != IFUITheme.palette_revision():
		_skin_revision = IFUITheme.palette_revision()
	var anchors := _resolved_anchors()
	var h := _lane_h()
	_draw_main(anchors, h)
	for i in _edges.size():
		_draw_trigger(i, anchors, h)


func _draw_main(anchors: PackedFloat32Array, h: float) -> void:
	var y := _main_y()
	var ink := IFUITheme.palette_color("ink", Color("#2E2E2E"))
	var accent := _ensure_contrast(IFUITheme.palette_color("accent_primary", Color("#D33A3D")))
	var fire := get_main_fire_pulse()
	var ep := _main_energize_progress()
	var bottom := h

	if _main_slots.is_empty():
		return
	if _main_slots.size() == 1:
		var x := _anchor_x(anchors, _main_slots[0])
		var c := _main_static_color()
		if fire > 0.0 or ep >= 0.0:
			c = c.lerp(accent, maxf(fire, 1.0 if ep >= 0.0 else 0.0))
		_vline(x, y, bottom, c)
		_square(Vector2(x, y), 4.0, c if fire <= 0.0 else accent)
		return

	var xs: Array[float] = []
	for m in _main_slots:
		xs.append(_anchor_x(anchors, m))
	xs.sort()
	var x_first := xs[0]
	var x_last := xs[xs.size() - 1]
	var base := _main_static_color()
	var lit := base.lerp(accent, fire) if fire > 0.0 else base
	if fire > 0.5:
		lit = accent.lerp(ink, (fire - 0.5) * 0.4)

	# Static / pulsed rail and feet.
	_hline(x_first, x_last, y, lit)
	for x in xs:
		_vline(x, y, bottom, lit)

	if ep >= 0.0:
		# Energized portion grows left to right.
		var head := lerpf(x_first, x_last, ep)
		_hline(x_first, head, y, accent)
		for x in xs:
			if x <= head + 0.5:
				_vline(x, y, bottom, accent)
				_square(Vector2(x, y), 4.0, accent)
		if ep < 1.0:
			var spark := IFUITheme.palette_color("accent_secondary_2_light", Color("#F2E6A8"))
			spark = _ensure_contrast(spark)
			_square(Vector2(head, y), 4.0, spark)
			_square(Vector2(head, y), 2.0, Color.WHITE if spark.get_luminance() < 0.8 else ink)
	elif fire > 0.0:
		for x in xs:
			_square(Vector2(x, y), 4.0, accent.lerp(ink, 0.15))
	else:
		for x in xs:
			_square(Vector2(x, y), 2.0, base)


func _draw_trigger(i: int, anchors: PackedFloat32Array, h: float) -> void:
	var e: Dictionary = _edges[i]
	var from := int(e["from_slot"])
	var tos: Array = e["to_slots"]
	var ty := _track_y(int(e["track"]))
	var shift := float(e["x_shift"])
	var base := _trigger_color(int(e["color_index"]))
	var ink := IFUITheme.palette_color("ink", Color("#2E2E2E"))
	var pulse := maxf(get_trigger_pulse(from), _trigger_energize(i))
	var col := base
	var w := LINE_W
	if pulse > 0.0:
		col = base.lerp(ink, pulse * 0.25).lerp(Color.WHITE if base.get_luminance() > 0.5 else base.lightened(0.35), pulse * 0.45)
		w = 2.0

	var fx := _anchor_x(anchors, from) + shift
	var node_y := h - 2.0
	# Source riser and 4×4 source node.
	_vline(fx, ty, node_y, col, w)
	_square(Vector2(fx, node_y - 1.0), 4.0, col)

	if tos.is_empty():
		_square(Vector2(fx, ty), 4.0, col)
		return

	var xs: Array[float] = []
	for t in tos:
		xs.append(_anchor_x(anchors, int(t)))
	var lo := fx
	var hi := fx
	for x in xs:
		lo = minf(lo, x)
		hi = maxf(hi, x)
	_hline(lo, hi, ty, col, w)
	_square(Vector2(fx, ty), 2.0, col)
	for x in xs:
		var arrow_tip := h - 1.0
		_vline(x, ty, arrow_tip - 3.0, col, w)
		_arrow_down(x, arrow_tip, col)
		if pulse > 0.0:
			_square(Vector2(x, ty), 4.0, col)
