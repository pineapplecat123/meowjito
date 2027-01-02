extends CanvasLayer
class_name BootLoadingOverlay

## 原生/Android/Web 启动过渡层：与静态 boot_splash_v2_720x1280.png 及 Web 加载页完全一致的
## -20° 倾斜 95 图标交替滚动墙（无前景卡片与文字），layer 35 高于 SettingsUI（layer 30），位于 HotPatcher（layer 40）之下。

signal dismissed

const ATLAS_PATH := "res://assets/ui/loading/icons_95_atlas.png"
const LAYOUT_PATH := "res://assets/ui/loading/layout_v2.json"

const COLOR_PAPER := Color(1.0, 1.0, 1.0, 1.0)
## 图集 icons_95_atlas.png 的图标像素是纯黑 (0,0,0,255)：用黑色 + alpha 0.3412 叠在纯白底上，
## 结果为 1 - 0.3412 = 0.6588，即 #A8A8A8，与 Web 加载页一致（直接乘灰色会得到纯黑）。
const COLOR_ICON := Color(0.0, 0.0, 0.0, 0.3412) # 叠白底 => #A8A8A8
const COLOR_LOCKED := Color(0.0, 0.0, 0.0, 1.0)
const COLOR_RED := Color(1.0, 0.102, 0.220, 1.0) # #FF1A38
const COLOR_MINT := Color(0.5647, 0.9765, 0.8941, 1.0) # #90F9E4
const MAX_ANIM_DELTA := 0.05
const FADE_OUT_DURATION := 0.22

var _canvas: Control
var _atlas: Texture2D
var _rows: Dictionary = {}
var _locks: Array = []
var _angle_rad: float = deg_to_rad(-20.0)
var _pitch_x: float = 84.0
var _pitch_y: float = 94.0
var _speed: float = 54.0
var _cell: float = 64.0
var _row_min: int = -11
var _row_max: int = 10
var _period_cols: int = 20
var _lock_period: float = 0.25
var _lock_dur: float = 0.40
var _elapsed: float = 0.0
var _next_gen_time: float = 5.0
var _rng := RandomNumberGenerator.new()
var _dismissing: bool = false
var _dismissed_emitted: bool = false
var _overlay_visible: bool = true
var rendered_frames: int = 0


func _ready() -> void:
	name = "BootLoadingOverlay"
	layer = 35  # 高于 SettingsUI（layer 30）的「设置」按钮，低于 HotPatcher（layer 40）
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 133795
	_load_assets()

	_canvas = Control.new()
	_canvas.name = "TiltedIconWall"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_canvas.draw.connect(_on_canvas_draw)
	_canvas.resized.connect(_canvas.queue_redraw)
	add_child(_canvas)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)


func _on_viewport_size_changed() -> void:
	if _canvas != null:
		_canvas.queue_redraw()


func _load_assets() -> void:
	if ResourceLoader.exists(ATLAS_PATH):
		_atlas = load(ATLAS_PATH) as Texture2D
	if FileAccess.file_exists(LAYOUT_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			var d := parsed as Dictionary
			_angle_rad = deg_to_rad(float(d.get("angle_degrees", -20.0)))
			_pitch_x = float(d.get("pitch_x", 84.0))
			_pitch_y = float(d.get("pitch_y", 94.0))
			_speed = float(d.get("speed_px_per_sec", 54.0))
			_cell = float(d.get("icon_cell", 64.0))
			_row_min = int(d.get("row_min", -11))
			_row_max = int(d.get("row_max", 10))
			_period_cols = maxi(1, int(d.get("period_columns", 20)))
			_lock_period = float(d.get("lock_period_sec", 0.25))
			_lock_dur = float(d.get("lock_duration_sec", 0.40))
			var raw_rows: Variant = d.get("rows", {})
			if typeof(raw_rows) == TYPE_DICTIONARY:
				_rows = raw_rows as Dictionary
			var raw_locks: Variant = d.get("initial_locks", [])
			if typeof(raw_locks) == TYPE_ARRAY:
				_locks = (raw_locks as Array).duplicate(true)


func _process(delta: float) -> void:
	# 单帧增量上限 50ms，避免单次卡顿瞬间吃掉最短展示时长或让滚动跳变。
	_elapsed += minf(maxf(delta, 0.0), MAX_ANIM_DELTA)
	rendered_frames += 1
	_ensure_locks_until(_elapsed)
	if _canvas != null:
		_canvas.queue_redraw()


func get_elapsed_time() -> float:
	return _elapsed


func get_rendered_frames() -> int:
	return rendered_frames


func is_dismissing() -> bool:
	return _dismissing


func is_overlay_visible() -> bool:
	return _overlay_visible and visible


func set_overlay_visible(shown: bool) -> void:
	_overlay_visible = shown
	visible = shown
	set_process(shown)
	if shown:
		_dismissing = false
		if _canvas != null:
			_canvas.visible = true
			_canvas.modulate.a = 1.0
			_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
			_canvas.queue_redraw()
	else:
		if _canvas != null:
			_canvas.visible = false
			_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE


func hide_overlay() -> void:
	set_overlay_visible(false)


func show_overlay() -> void:
	set_overlay_visible(true)


func get_scroll_offset(row: int = 0) -> float:
	var dir := 1.0 if (absi(row) % 2 == 0) else -1.0
	return float(absi(row) % 2) * (_pitch_x * 0.5) + dir * _speed * _elapsed


func get_active_lock_count() -> int:
	var count := 0
	for lk_v in _locks:
		var lk: Dictionary = lk_v
		var lt := float(lk.get("time", 0.0))
		if _elapsed >= lt and _elapsed <= lt + _lock_dur:
			count += 1
	return count


func dismiss() -> void:
	if _dismissing:
		return
	_dismissing = true
	if _canvas == null or not is_inside_tree():
		_finish_dismiss()
		return
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_QUAD)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(_canvas, "modulate:a", 0.0, FADE_OUT_DURATION)
	tw.tween_callback(_finish_dismiss)


func _finish_dismiss() -> void:
	if not _dismissed_emitted:
		_dismissed_emitted = true
		dismissed.emit()
	queue_free()


func _pmod(a: int, m: int) -> int:
	return ((a % m) + m) % m


func _ensure_locks_until(t: float) -> void:
	var sz := _canvas.size if (_canvas != null and _canvas.size.x > 1.0 and _canvas.size.y > 1.0) else ViewportLayout.get_viewport_size(self)
	var cx := sz.x * 0.5
	var cy := sz.y * 0.5
	var cos_a := cos(_angle_rad)
	var sin_a := sin(_angle_rad)
	var max_r := maxi(6, int(ceil((absf(cx * sin_a) + absf(cy * cos_a)) / _pitch_y)))
	var max_c := maxi(4, int(ceil((absf(cx * cos_a) + absf(cy * sin_a)) / _pitch_x)))
	while _next_gen_time <= t + 0.5:
		var cnt := 2 if (int(floor(_next_gen_time / _lock_period)) % 2 == 0) else 3
		var used_rows: Dictionary = {}
		for k in range(cnt):
			for _try in range(24):
				var r := _rng.randi_range(-max_r, max_r)
				if used_rows.has(r):
					continue
				var dir := 1.0 if (absi(r) % 2 == 0) else -1.0
				var col := int(floor(float(_rng.randi_range(-max_c, max_c)) - (dir * _speed * _next_gen_time) / _pitch_x))
				var u := float(col) * _pitch_x + float(absi(r) % 2) * (_pitch_x * 0.5) + dir * _speed * _next_gen_time
				var v := float(r) * _pitch_y
				var x := cx + u * cos_a - v * sin_a
				var y := cy + u * sin_a + v * cos_a
				if x > 52.0 and x < sz.x - 52.0 and y > 52.0 and y < sz.y - 52.0:
					used_rows[r] = true
					var col_hex := "#FF1A38" if ((k + int(floor(_next_gen_time * 4.0))) % 2 == 0) else "#90F9E4"
					_locks.append({"time": _next_gen_time, "row": r, "col": col, "color": col_hex})
					break
		_next_gen_time += _lock_period


func _on_canvas_draw() -> void:
	var sz := _canvas.size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	_canvas.draw_rect(Rect2(Vector2.ZERO, sz), COLOR_PAPER)
	if _atlas == null or _rows.is_empty():
		return

	var cx := sz.x * 0.5
	var cy := sz.y * 0.5
	var cos_a := cos(_angle_rad)
	var sin_a := sin(_angle_rad)
	var u_half := absf(cx * cos_a) + absf(cy * sin_a) + _pitch_x * 2.0
	var v_half := absf(cx * sin_a) + absf(cy * cos_a) + _pitch_y * 2.0
	var r_start := int(floor(-v_half / _pitch_y)) - 1
	var r_end := int(ceil(v_half / _pitch_y)) + 1
	var r_span := maxi(1, _row_max - _row_min + 1)

	var active: Dictionary = {}
	for lk_v in _locks:
		var lk: Dictionary = lk_v
		var lt := float(lk.get("time", 0.0))
		if _elapsed >= lt and _elapsed <= lt + _lock_dur:
			var key := "%d,%d" % [int(lk.get("row", 0)), int(lk.get("col", 0))]
			active[key] = COLOR_RED if str(lk.get("color", "")) == "#FF1A38" else COLOR_MINT

	_canvas.draw_set_transform(Vector2(cx, cy), _angle_rad, Vector2.ONE)
	var half_cell := _cell * 0.5
	for r in range(r_start, r_end + 1):
		var rr := _row_min + _pmod(r - _row_min, r_span)
		var seq: Array = _rows.get(str(rr), [])
		if seq.is_empty():
			continue
		var dir := 1.0 if (absi(r) % 2 == 0) else -1.0
		var shift := float(absi(r) % 2) * (_pitch_x * 0.5) + dir * _speed * _elapsed
		var c_start := int(floor((-u_half - shift) / _pitch_x)) - 1
		var c_end := int(ceil((u_half - shift) / _pitch_x)) + 1
		var v := float(r) * _pitch_y
		for j in range(c_start, c_end + 1):
			var u := float(j) * _pitch_x + shift
			var icon_idx := int(seq[_pmod(j, _period_cols)])
			var src := Rect2(float(icon_idx % 10) * _cell, float(int(icon_idx / 10)) * _cell, _cell, _cell)
			var dst := Rect2(roundf(u - half_cell), roundf(v - half_cell), _cell, _cell)
			var lk_key := "%d,%d" % [r, j]
			if active.has(lk_key):
				_canvas.draw_texture_rect_region(_atlas, dst, src, COLOR_LOCKED)
				_draw_bracket(roundf(u), roundf(v), active[lk_key] as Color)
			else:
				_canvas.draw_texture_rect_region(_atlas, dst, src, COLOR_ICON)
	_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bracket(u: float, v: float, col: Color) -> void:
	const HALF := 36.0
	const ARM := 12.0
	const TH := 4.0
	_canvas.draw_rect(Rect2(u - HALF, v - HALF, ARM, TH), col)
	_canvas.draw_rect(Rect2(u - HALF, v - HALF, TH, ARM), col)
	_canvas.draw_rect(Rect2(u + HALF - ARM, v - HALF, ARM, TH), col)
	_canvas.draw_rect(Rect2(u + HALF - TH, v - HALF, TH, ARM), col)
	_canvas.draw_rect(Rect2(u - HALF, v + HALF - TH, ARM, TH), col)
	_canvas.draw_rect(Rect2(u - HALF, v + HALF - ARM, TH, ARM), col)
	_canvas.draw_rect(Rect2(u + HALF - ARM, v + HALF - TH, ARM, TH), col)
	_canvas.draw_rect(Rect2(u + HALF - TH, v + HALF - ARM, TH, ARM), col)
