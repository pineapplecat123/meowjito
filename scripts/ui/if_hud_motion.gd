extends Control
class_name IFHudMotion

## Non-blocking overlay for the v3 Infinite Firepower HUD motion timeline.
## Reference timeline: shake begins at 5.20 s; 「叮！」 occurs at 6.35 s.

signal shake_flow_finished

const MAX_EFFECTS := 240

## Duration of the shaking phase. The default follows ui_motion_v3 (1.15 s).
var shake_duration: float = 1.15

var bound_slots: Array = []
var bound_logic_rows: Array = []
var bound_cup_icon: Control = null
var bound_title_label: Control = null
var bound_ammo_bar: Control = null
var bound_cat: Node = null

var _effects: Array[Dictionary] = []
var _events: Array[Dictionary] = []
var _shake_time: float = -1.0
var _shaking: bool = false
var _revealed: bool = false
var _cup: Control = null
var _title: Control = null
var _ammo: Control = null
var _saved: Dictionary = {}
var _connections: Array[Dictionary] = []
var _last_liquid: Color = IFUITheme.motion("gold")
var _staged_runtime: WeakRef = null
var _staged_shake: bool = false
var _integrated_hook_time: int = -1000
var _wire_overlay: IFSlotWireOverlay = null
var _wire_lane: WeakRef = null
var _wire_holders: Array = []
var _wire_graph: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	z_index = 20
	clip_contents = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	IFUITheme.watch(self)
	set_process(false)


func refresh_skin() -> void:
	_last_liquid = IFUITheme.motion("gold")
	if _wire_overlay != null and is_instance_valid(_wire_overlay):
		_wire_overlay.refresh_skin()
	queue_redraw()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _exit_tree() -> void:
	clear()
	_disconnect_all()


## Register the controls used by connect_runtime(). Safe to call again after rebuilding the HUD.
func bind_controls(slots: Array, logic_rows: Array, cup_icon: Control = null, title_label: Control = null, ammo_bar: Control = null, cat: Node = null) -> void:
	bound_slots = slots.duplicate()
	bound_logic_rows = logic_rows.duplicate()
	bound_cup_icon = cup_icon
	bound_title_label = title_label
	bound_ammo_bar = ammo_bar
	bound_cat = cat


# ---- Slot logic wires (single-row 10-slot recipe card) ----

## Feed the slot-level logic graph into the pixel wire overlay inside `wiring_lane`.
## graph: {"main_slots": Array, "trigger_edges": [{"from_slot": int, "to_slots": Array, "kind": String, "trigger_id": String}], "slot_count": int}
## Creates (or reuses) one IFSlotWireOverlay child of wiring_lane. Safe to call repeatedly.
func set_slot_logic_graph(graph: Dictionary, wiring_lane: Control = null, slot_holders: Array = []) -> void:
	_wire_graph = graph.duplicate(true) if graph != null else {}
	if wiring_lane != null and is_instance_valid(wiring_lane):
		_wire_lane = weakref(wiring_lane)
		_wire_overlay = _ensure_wire_overlay(wiring_lane)
	elif _wire_overlay != null and not is_instance_valid(_wire_overlay):
		_wire_overlay = null
	if not slot_holders.is_empty():
		_wire_holders = slot_holders.duplicate()
	var ov := get_wire_overlay()
	if ov == null:
		return
	_apply_wire_anchors(ov)
	ov.set_logic_graph(_wire_graph)
	if not ov.resized.is_connected(_on_wire_overlay_resized):
		ov.resized.connect(_on_wire_overlay_resized)


func get_wire_overlay() -> IFSlotWireOverlay:
	if _wire_overlay != null and is_instance_valid(_wire_overlay):
		return _wire_overlay
	_wire_overlay = null
	return null


func _ensure_wire_overlay(lane: Control) -> IFSlotWireOverlay:
	var found: IFSlotWireOverlay = null
	for child in lane.get_children():
		if child is IFSlotWireOverlay and not child.is_queued_for_deletion():
			if found == null:
				found = child as IFSlotWireOverlay
			else:
				child.queue_free()
	if found == null and _wire_overlay != null and is_instance_valid(_wire_overlay) \
			and _wire_overlay.get_parent() == null:
		found = _wire_overlay
		lane.add_child(found)
	if found == null:
		found = IFSlotWireOverlay.new()
		found.name = "IFSlotWireOverlay"
		lane.add_child(found)
	found.mouse_filter = Control.MOUSE_FILTER_IGNORE
	found.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return found


func _apply_wire_anchors(ov: IFSlotWireOverlay) -> void:
	var holders: Array = _wire_holders if not _wire_holders.is_empty() else bound_slots
	var lane: Control = _wire_lane.get_ref() if _wire_lane != null else null
	var lane_h := lane.size.y if lane != null and is_instance_valid(lane) and lane.size.y > 1.0 else 30.0
	if holders.is_empty():
		ov.set_slot_anchors(PackedFloat32Array(), lane_h)
		return
	ov.set_slot_holders(holders, lane_h)


func _on_wire_overlay_resized() -> void:
	var ov := get_wire_overlay()
	if ov != null:
		_apply_wire_anchors(ov)


## Main-shot wire pulse (also fired automatically on shot_fired).
func pulse_main_fire() -> void:
	var ov := get_wire_overlay()
	if ov != null:
		ov.pulse_main_fire()


## Trigger branch wire pulse (also fired automatically on hook_triggered).
func pulse_trigger(from_slot: int, kind: String = "") -> void:
	var ov := get_wire_overlay()
	if ov != null:
		ov.pulse_trigger(from_slot, kind)


func play_wire_energize() -> void:
	var ov := get_wire_overlay()
	if ov != null:
		ov.play_shake_energize()


func is_animating() -> bool:
	return _shaking or not _effects.is_empty() or not _events.is_empty()


func clear() -> void:
	_restore_targets()
	_effects.clear()
	_events.clear()
	_shaking = false
	_shake_time = -1.0
	_cup = null
	_title = null
	_ammo = null
	queue_redraw()
	set_process(false)


func play_slot_toss(slot_chip: Control, slot_idx: int) -> void:
	if not _valid(slot_chip):
		return
	if slot_chip.has_method("play_pop_flash"):
		slot_chip.call("play_pop_flash")
	var col := _accent(slot_chip)
	_last_liquid = col
	_add({"type": "ring", "target": weakref(slot_chip), "t": 0.0, "duration": 0.36, "color": col})
	for k in 4:
		_add({
			"type": "slot_spark", "target": weakref(slot_chip), "t": 0.0, "duration": 0.36,
			"offset": Vector2((float(k) - 1.5) * 9.0, -8.0),
			"rise": 14.0 + float(k % 2) * 9.0,
			"radius": 3.5 if k % 2 else 2.5,
			"color": IFUITheme.motion("spark") if k % 2 else col,
			"index": slot_idx
		})


func play_shake_flow(slot_chips: Array, logic_row_targets: Array, cup_icon: Control = null, title_label: Control = null, ammo_bar: Control = null) -> void:
	if _shaking:
		_restore_targets()
		_effects = _effects.filter(func(e: Dictionary) -> bool: return not bool(e.get("shake", false)))
	_shaking = false
	_shake_time = -1.0
	_revealed = false
	_cup = cup_icon if _valid(cup_icon) else null
	_title = title_label if _valid(title_label) else null
	_ammo = ammo_bar if _valid(ammo_bar) else null

	var slots: Array[Control] = []
	for s in _flatten(slot_chips):
		if not _is_empty_chip(s):
			slots.append(s)

	var groups: Array = []
	for entry in logic_row_targets:
		if entry is Array:
			var nested := _flatten(entry)
			if not nested.is_empty():
				groups.append(nested)
		elif _valid(entry):
			groups.append([entry as Control])

	if slots.is_empty() and groups.is_empty() and _cup == null and _title == null and _ammo == null:
		return

	_shaking = true
	_shake_time = 0.0
	for c in [_cup, _title]:
		if _valid(c):
			_save(c)

	# Split at the first hook when the caller supplies individual logic chips.
	var hook_at := -1
	for i in slots.size():
		if _kind(slots[i]) == "hook":
			hook_at = i
			break

	var flat_targets: Array[Control] = []
	for g in groups:
		for c in g:
			flat_targets.append(c)

	var individual := flat_targets.size() > 2 or (flat_targets.size() > 0 and flat_targets[0] is IFItemChip)
	for i in slots.size():
		var src := slots[i]
		var second := hook_at >= 0 and i >= hook_at
		var dst: Control = null
		if individual:
			dst = _match_target(src, flat_targets, i, slots.size())
			if dst != null:
				var ti := flat_targets.find(dst)
				for j in range(ti + 1):
					if _kind(flat_targets[j]) == "hook":
						second = true
						break
		elif not groups.is_empty():
			var gi := 1 if second and groups.size() > 1 else 0
			if hook_at < 0 and groups.size() > 1:
				gi = mini(groups.size() - 1, int(float(i) * float(groups.size()) / float(maxi(slots.size(), 1))))
			dst = groups[gi][0]
		if dst == null:
			continue
		var start := 0.0
		var travel := 0.30
		if second:
			var local_i := i - hook_at if hook_at >= 0 else i
			start = 0.28 + float(maxi(local_i, 0)) * 0.03
			travel = 0.38
		else:
			start = float(i) * 0.04
		# Keep every stream inside the shaking phase.
		start = minf(start, 0.62)
		_add({
			"type": "stream", "from": weakref(src), "target": weakref(dst),
			"t": 0.0, "start": start, "travel": travel, "duration": 1.20,
			"color": IFUITheme.motion("gold") if second else IFUITheme.motion("cyan"), "second": second,
			"arrived": false, "shake": true
		})
		if i + 1 < slots.size():
			_add({
				"type": "chain", "from": weakref(src), "target": weakref(slots[i + 1]),
				"t": 0.0, "start": start, "duration": 1.20,
				"color": IFUITheme.motion("gold") if second else IFUITheme.motion("cyan"), "shake": true
			})

	for k in 18:
		_add({
			"type": "cup_drop", "target": weakref(_cup) if _cup != null else null,
			"t": 0.0, "start": 0.02 + float(k % 9) * 0.105 + (0.05 if k >= 9 else 0.0),
			"duration": 0.48, "index": k,
			"color": IFUITheme.motion("drop") if k % 2 else IFUITheme.motion("drop_gold"),
			"star": k % 3 == 0, "shake": true
		})
	if _cup != null:
		_add({"type": "badge", "target": weakref(_cup), "t": 0.0, "duration": 1.12, "shake": true})
	_wake()


func play_fire_wave(row1_chips: Array, slot_chips: Array) -> void:
	var row := _populated(row1_chips)
	var slots := _populated(slot_chips)
	for i in row.size():
		_schedule(float(i) * 0.06, _pulse_target.bind(weakref(row[i]), IFUITheme.motion("pulse")))

	var corresponding: Array[Control] = []
	if row.is_empty():
		corresponding = slots
	else:
		var used: Dictionary = {}
		for i in row.size():
			var found: Control = null
			var id := _item_id(row[i])
			if not id.is_empty():
				for s in slots:
					if not used.has(s.get_instance_id()) and _item_id(s) == id:
						found = s
						break
			if found == null and i < slots.size() and not used.has(slots[i].get_instance_id()):
				# Index fallback for generic controls or differently compiled products.
				if id.is_empty() or _item_id(slots[i]).is_empty() or slots.size() <= row.size():
					found = slots[i]
			if found != null:
				used[found.get_instance_id()] = true
				corresponding.append(found)
		# Preserve left-to-right order of the slot strip.
		corresponding.sort_custom(func(a: Control, b: Control) -> bool:
			if a.is_inside_tree() and b.is_inside_tree():
				var ax := a.get_global_rect().get_center().x
				var bx := b.get_global_rect().get_center().x
				if not is_equal_approx(ax, bx):
					return ax < bx
			return slots.find(a) < slots.find(b)
		)
	for i in corresponding.size():
		_schedule(float(i) * 0.06, _pulse_target.bind(weakref(corresponding[i]), IFUITheme.motion("pulse")))
	_run_due_events()


func play_hook_flash(hook_chip: Control, row2_chips: Array, burst_slot_chips: Array) -> void:
	if _valid(hook_chip):
		if hook_chip.has_method("play_hook_sweep"):
			hook_chip.call("play_hook_sweep")
		_add({"type": "burst", "target": weakref(hook_chip), "t": 0.0, "duration": 0.40, "color": IFUITheme.motion("gold")})
	var seen: Dictionary = {}
	if _valid(hook_chip):
		seen[hook_chip.get_instance_id()] = true
	for c in _populated(row2_chips) + _populated(burst_slot_chips):
		if seen.has(c.get_instance_id()):
			continue
		seen[c.get_instance_id()] = true
		_pulse_target(weakref(c), IFUITheme.motion("red_gold"))
		_add({"type": "burst", "target": weakref(c), "t": 0.0, "duration": 0.40, "color": IFUITheme.motion("gold")})


## Connect whichever of the four visual signals the runtime or engine exposes.
func connect_runtime(runtime: Object, engine: Object = null) -> void:
	_disconnect_all()
	_staged_runtime = null
	_staged_shake = false
	var handlers := {
		"ingredient_tossed": _on_ingredient_tossed,
		"cup_shaken": _on_cup_shaken,
		"shot_fired": _on_shot_fired,
		"hook_triggered": _on_hook_triggered,
	}
	for sig in handlers.keys():
		for source in [runtime, engine]:
			if source == null or not is_instance_valid(source):
				continue
			if source.has_signal(sig):
				var cb: Callable = handlers[sig]
				if not source.is_connected(sig, cb):
					source.connect(sig, cb)
				_connections.append({"source": weakref(source), "signal": sig, "callback": cb})
				break
	# The game runtime starts shaking before it reveals the finished cocktail.
	if runtime != null and is_instance_valid(runtime) and runtime.has_signal("cup_shake_started") and runtime.has_signal("cup_load_started"):
		_staged_runtime = weakref(runtime)
		var extra := {
			"cup_load_started": _on_staged_load_started,
			"cup_shake_started": _on_staged_shake_started,
		}
		for sig in extra:
			var cb: Callable = extra[sig]
			runtime.connect(sig, cb)
			_connections.append({"source": weakref(runtime), "signal": sig, "callback": cb})


func _disconnect_all() -> void:
	for c in _connections:
		var source: Object = (c["source"] as WeakRef).get_ref()
		if source != null and is_instance_valid(source):
			if source.is_connected(c["signal"], c["callback"]):
				source.disconnect(c["signal"], c["callback"])
	_connections.clear()


func _staged() -> Object:
	return _staged_runtime.get_ref() if _staged_runtime != null else null


func _on_staged_load_started(_cup_index: int) -> void:
	clear()
	_staged_shake = false
	if _valid_node(bound_cat) and bound_cat.has_method("_cancel_brew_motion"):
		bound_cat.call("_cancel_brew_motion")


func _on_staged_shake_started(_cup_index: int) -> void:
	var rt := _staged()
	if rt == null or not bool(rt.get("animated_transitions")):
		return
	_staged_shake = true
	if _valid_node(bound_cat) and bound_cat.has_method("play_cup_shake"):
		bound_cat.call("play_cup_shake", shake_duration)
	play_shake_flow(
		bound_slots, bound_logic_rows,
		bound_cup_icon if _valid(bound_cup_icon) else null,
		bound_title_label if _valid(bound_title_label) else null,
		bound_ammo_bar if _valid(bound_ammo_bar) else null
	)


func _on_ingredient_tossed(...args: Array) -> void:
	if args.is_empty():
		return
	var rt := _staged()
	if rt != null and not bool(rt.get("animated_transitions")):
		return
	var idx := int(args[0]) if (args[0] is int or args[0] is float) else -1
	var col := IFUITheme.motion("gold")
	if idx >= 0 and idx < bound_slots.size():
		var slot: Variant = bound_slots[idx]
		if _valid(slot):
			play_slot_toss(slot as Control, idx)
			col = _accent(slot as Control)
	if args.size() > 1 and (args[1] is String or args[1] is StringName):
		var tmp_id := str(args[1])
		if idx < 0 or idx >= bound_slots.size():
			var known: Dictionary = IFItemChip._defaults().get(tmp_id, {})
			if not known.is_empty():
				var fx: Variant = known.get("liquid_fx", {})
				if fx is Dictionary and Color.html_is_valid(str(fx.get("tint_hex", ""))):
					col = Color.html(str(fx.get("tint_hex")))
	if _valid_node(bound_cat) and bound_cat.has_method("play_ingredient_toss"):
		if _bound_cat_supports_ticket_toss():
			var ticket := _resolve_toss_ticket(idx, args)
			bound_cat.call("play_ingredient_toss", idx, col, str(ticket["item_id"]), str(ticket["rarity"]))
		else:
			bound_cat.call("play_ingredient_toss", idx, col)


func _bound_cat_supports_ticket_toss() -> bool:
	var scr: Script = bound_cat.get_script() as Script
	while scr != null:
		for method in scr.get_script_method_list():
			if str(method.get("name", "")) == "play_ingredient_toss":
				if (int(method.get("flags", 0)) & METHOD_FLAG_VARARG) != 0:
					return true
				return (method.get("args", []) as Array).size() >= 4
		scr = scr.get_base_script()
	return false


static func _ticket_dict_id(d: Dictionary) -> String:
	for key in ["item_id", "card_id", "id"]:
		var v: Variant = d.get(key, null)
		if (v is String or v is StringName) and not str(v).is_empty():
			return str(v)
	return ""


func _resolve_toss_ticket(idx: int, args: Array) -> Dictionary:
	var slot_chip: IFItemChip = null
	if idx >= 0 and idx < bound_slots.size():
		var slot: Variant = bound_slots[idx]
		if _valid(slot) and slot is IFItemChip:
			slot_chip = slot as IFItemChip

	var sources: Array = []
	var staged := _staged()
	if staged != null:
		sources.append(staged)
	for connection in _connections:
		var source: Variant = (connection["source"] as WeakRef).get_ref()
		if source != null and is_instance_valid(source) and not sources.has(source):
			sources.append(source)

	var cups: Array = []
	if idx >= 0:
		for source in sources:
			var cup: Variant = (source as Object).get("current_cup")
			if cup is Array and idx < (cup as Array).size() and cup[idx] is Dictionary:
				cups.append(cup[idx])

	var id := ""
	var explicit_rarity := ""
	var payload: Variant = args[1] if args.size() > 1 else null
	if payload is String or payload is StringName:
		id = str(payload)
	elif payload is Dictionary:
		id = _ticket_dict_id(payload as Dictionary)
		explicit_rarity = CatVisual.known_ticket_rarity((payload as Dictionary).get("rarity", ""))
	else:
		# Legacy slot-only events: recover the item from its runtime or bound slot.
		for cup_entry in cups:
			id = _ticket_dict_id(cup_entry as Dictionary)
			if not id.is_empty():
				break
		if id.is_empty() and slot_chip != null:
			id = slot_chip.item_id
	if args.size() > 2:
		var supplied := CatVisual.known_ticket_rarity(args[2])
		if not supplied.is_empty():
			explicit_rarity = supplied

	var rarity := explicit_rarity
	if rarity.is_empty() and not id.is_empty():
		for cup_entry in cups:
			if _ticket_dict_id(cup_entry as Dictionary) == id:
				rarity = CatVisual.known_ticket_rarity((cup_entry as Dictionary).get("rarity", ""))
				if not rarity.is_empty():
					break
	if rarity.is_empty() and not id.is_empty() and slot_chip != null and slot_chip.item_id == id:
		rarity = CatVisual.known_ticket_rarity(slot_chip.item.get("rarity", ""))
	if rarity.is_empty() and not id.is_empty():
		for source in sources:
			var cat_data: Variant = (source as Object).get("catalog")
			if cat_data is InfiniteFirepowerCatalog and (cat_data as InfiniteFirepowerCatalog).has_item(id):
				rarity = CatVisual.known_ticket_rarity((cat_data as InfiniteFirepowerCatalog).item_rarity(id))
				if not rarity.is_empty():
					break
	if rarity.is_empty():
		rarity = CatVisual.resolve_toss_rarity(id)
	return {"item_id": id, "rarity": rarity}


func _on_cup_shaken(compiled_product: Variant = null, cocktail_name: Variant = "", cup_index: Variant = -1) -> void:
	# Supports both (compiled_product, cocktail_name) and the variant with cup_index.
	var product: Dictionary = compiled_product if compiled_product is Dictionary else {}
	var cocktail := str(cocktail_name) if cocktail_name != null else ""
	var rt := _staged()
	if rt != null:
		set_meta("last_cup_index", cup_index)
		if _staged_shake:
			_staged_shake = false
			if _shaking:
				_shake_time = maxf(_shake_time, shake_duration)
				if not _revealed:
					_reveal()
				_effects = _effects.filter(func(e: Dictionary) -> bool:
					return not bool(e.get("shake", false)) or str(e.get("type", "")) == "ring")
			else:
				_cup = bound_cup_icon if _valid(bound_cup_icon) else null
				_title = bound_title_label if _valid(bound_title_label) else null
				_ammo = bound_ammo_bar if _valid(bound_ammo_bar) else null
				for target in [_cup, _title]:
					if _valid(target):
						_save(target)
				_shaking = true
				_shake_time = shake_duration
				_reveal()
			if _valid_node(bound_cat) and bound_cat.has_method("_cancel_brew_motion"):
				bound_cat.call("_cancel_brew_motion")
			_wake()
			return
		# Instant transitions still reveal the completed cocktail.
		if not bool(rt.get("animated_transitions")):
			return
	if _valid(bound_title_label) and not cocktail.is_empty():
		if bound_title_label is Label:
			(bound_title_label as Label).text = cocktail
	if _valid_node(bound_cat) and bound_cat.has_method("play_cup_shake"):
		bound_cat.call("play_cup_shake", shake_duration)
	set_meta("last_cup_index", cup_index)
	if product.has("cocktail_name") and cocktail.is_empty() and _valid(bound_title_label) and bound_title_label is Label:
		(bound_title_label as Label).text = str(product["cocktail_name"])
	play_shake_flow(
		bound_slots, bound_logic_rows,
		bound_cup_icon if _valid(bound_cup_icon) else null,
		bound_title_label if _valid(bound_title_label) else null,
		bound_ammo_bar if _valid(bound_ammo_bar) else null
	)


func _logic_groups() -> Array:
	var rows: Array = []
	for entry in bound_logic_rows:
		if entry is Array:
			rows.append(_flatten(entry))
		elif _valid(entry):
			if entry is IFItemChip:
				if rows.is_empty():
					rows.append([])
				(rows[0] as Array).append(entry)
			else:
				var chips: Array = []
				_collect_chips(entry as Node, chips)
				rows.append(chips if not chips.is_empty() else [entry])
	if rows.size() == 1:
		var only: Array = rows[0]
		for i in only.size():
			if i > 0 and _kind(only[i]) == "hook":
				return [only.slice(0, i), only.slice(i)]
	return rows


func _collect_chips(n: Node, result: Array) -> void:
	for child in n.get_children():
		if child is IFItemChip:
			result.append(child)
		else:
			_collect_chips(child, result)


func _on_shot_fired(..._args: Array) -> void:
	var rows := _logic_groups()
	var first: Array = rows[0] if not rows.is_empty() else []
	play_fire_wave(first, bound_slots)
	pulse_main_fire()
	if _valid_node(bound_cat) and bound_cat.has_method("begin_fire"):
		bound_cat.call("begin_fire")


func _on_hook_triggered(...args: Array) -> void:
	var rt := _staged()
	if rt != null:
		if str(rt.get("presentation_phase")) != "ready":
			return
		var now := Time.get_ticks_msec()
		if now - _integrated_hook_time < 120:
			return
		_integrated_hook_time = now
		if args.size() > 0 and (args[0] is String or args[0] is StringName):
			var event := str(args[0])
			for candidate in _flatten(bound_logic_rows):
				if candidate is IFItemChip and (candidate as IFItemChip).kind == "hook":
					var chip := candidate as IFItemChip
					var params: Variant = chip.item.get("params", {})
					if params is Dictionary and str(params.get("event", "")).trim_prefix("on_") == event:
						args = [chip]
						break
	var rows := _logic_groups()
	var second: Array = []
	for i in range(1, rows.size()):
		second.append_array(rows[i])
	var hook: Control = null
	var wanted := ""
	for a in args:
		if a is IFItemChip and _valid(a):
			hook = a as Control
		elif a is String or a is StringName:
			wanted = str(a)
		elif a is Dictionary:
			wanted = str(a.get("id", a.get("hook_id", a.get("card_id", ""))))
	var candidates: Array = second.duplicate()
	candidates.append_array(_flatten(bound_slots))
	if hook == null and not wanted.is_empty():
		for c in candidates:
			if _kind(c) == "hook" and _item_id(c) == wanted:
				hook = c
				break
	if hook == null:
		for c in candidates:
			if _kind(c) == "hook":
				hook = c
				break
	var bursts: Array = []
	for s in _populated(bound_slots):
		if _kind(s) == "burst":
			bursts.append(s)
	play_hook_flash(hook, second, bursts)
	_pulse_wire_trigger(args, hook)


## Map a hook_triggered payload (hook_kind, payload_slots) onto the wire overlay.
func _pulse_wire_trigger(args: Array, hook: Control) -> void:
	if get_wire_overlay() == null:
		return
	var kind := ""
	var from := -1
	for a in args:
		if a is String or a is StringName:
			if kind.is_empty():
				kind = str(a)
		elif a is int or a is float:
			from = int(a)
		elif a is Dictionary:
			if a.has("from_slot"):
				from = int(a["from_slot"])
			kind = str(a.get("kind", a.get("event", a.get("id", kind))))
		elif a is Array and from < 0:
			for v in a:
				if v is int or v is float:
					from = int(v)
					break
	if from < 0 and hook != null:
		var idx := bound_slots.find(hook)
		if idx >= 0:
			from = idx
	pulse_trigger(from, kind)


func _valid(v: Variant) -> bool:
	if v == null or not is_instance_valid(v):
		return false
	return v is Control and not (v as Control).is_queued_for_deletion()


func _valid_node(v: Variant) -> bool:
	return v != null and is_instance_valid(v) and v is Node and not (v as Node).is_queued_for_deletion()


func _ref(v: Variant) -> Control:
	if v == null or not (v is WeakRef):
		return null
	var o: Object = (v as WeakRef).get_ref()
	if o == null or not _valid(o):
		return null
	return o as Control


func _flatten(values: Array) -> Array[Control]:
	var result: Array[Control] = []
	for v in values:
		if v is Array:
			result.append_array(_flatten(v))
		elif _valid(v):
			result.append(v as Control)
	return result


func _populated(values: Array) -> Array[Control]:
	var result: Array[Control] = []
	for c in _flatten(values):
		if not _is_empty_chip(c):
			result.append(c)
	return result


func _is_empty_chip(c: Control) -> bool:
	return c is IFItemChip and (c as IFItemChip).kind == "empty"


func _kind(c: Control) -> String:
	return (c as IFItemChip).kind if _valid(c) and c is IFItemChip else ""


func _item_id(c: Control) -> String:
	return (c as IFItemChip).item_id if _valid(c) and c is IFItemChip else ""


func _accent(c: Control) -> Color:
	if c is IFItemChip:
		return (c as IFItemChip).accent_color
	return IFUITheme.motion("gold")


func _match_target(src: Control, targets: Array[Control], index: int, count: int) -> Control:
	if targets.is_empty():
		return null
	var id := _item_id(src)
	if not id.is_empty():
		for t in targets:
			if _item_id(t) == id:
				return t
	return targets[mini(targets.size() - 1, int(float(index) * float(targets.size()) / float(maxi(count, 1))))]


func _schedule(delay: float, cb: Callable) -> void:
	_events.append({"delay": delay, "callback": cb})
	_wake()


func _run_due_events() -> void:
	var due: Array[Dictionary] = []
	var later: Array[Dictionary] = []
	for e in _events:
		if float(e["delay"]) <= 0.000001:
			due.append(e)
		else:
			later.append(e)
	_events = later
	for e in due:
		(e["callback"] as Callable).call()


func _pulse_target(r: WeakRef, tint: Color) -> void:
	var c := _ref(r)
	if c == null:
		return
	if c.has_method("play_pulse"):
		c.call("play_pulse", tint)
	else:
		_add({"type": "burst", "target": r, "t": 0.0, "duration": 0.28, "color": tint})


func _add(e: Dictionary) -> void:
	if _effects.size() >= MAX_EFFECTS:
		_effects.pop_front()
	_effects.append(e)
	_wake()


func _wake() -> void:
	set_process(true)
	queue_redraw()


func _save(c: Control) -> void:
	var id := c.get_instance_id()
	if _saved.has(id):
		return
	_saved[id] = {
		"ref": weakref(c), "rotation": c.rotation, "scale": c.scale,
		"pivot": c.pivot_offset
	}


func _restore(c: Control) -> void:
	if not _valid(c):
		return
	var id := c.get_instance_id()
	if not _saved.has(id):
		return
	var s: Dictionary = _saved[id]
	c.rotation = float(s["rotation"])
	c.scale = s["scale"]
	c.pivot_offset = s["pivot"]
	_saved.erase(id)


func _restore_targets() -> void:
	for id in _saved.keys():
		var c := _ref(_saved[id]["ref"])
		if c != null:
			_restore(c)
	_saved.clear()


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	var reveal_count := -1
	var reveal_step := 0.0
	for e in _events:
		e["delay"] = float(e["delay"]) - dt
	_run_due_events()

	if _shaking:
		_shake_time += dt
		var duration := maxf(shake_duration, 0.05)
		var ratio := 1.15 / duration
		var t := _shake_time * ratio
		if _valid(_cup):
			var s: Dictionary = _saved.get(_cup.get_instance_id(), {})
			if not s.is_empty():
				var env := smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(1.04, 1.15, t))
				var w := cos((t - 0.55) * TAU * 5.0) * env
				_cup.pivot_offset = _cup.size * 0.5
				_cup.rotation = float(s["rotation"]) + deg_to_rad(w * 24.0)
				_cup.scale = (s["scale"] as Vector2) * (1.0 + 0.08 * env)
		if not _revealed and t >= 1.15 and not _staged_shake:
			reveal_count = _effects.size()
			reveal_step = (t - 1.15) / ratio
			_reveal()
		if _revealed and _valid(_title):
			var ts: Dictionary = _saved.get(_title.get_instance_id(), {})
			if not ts.is_empty():
				var d := t - 1.15
				var x := clampf(d / 0.15, 0.0, 1.0) - 1.0
				var back := 1.0 + 3.0 * x * x * x + 2.0 * x * x
				_title.scale = (ts["scale"] as Vector2) * lerpf(0.78, 1.0, back)
		if t >= 1.70 and not _staged_shake:
			_restore_targets()
			_shaking = false
			_shake_time = -1.0
			shake_flow_finished.emit()

	var remaining: Array[Dictionary] = []
	for effect_index in _effects.size():
		var e: Dictionary = _effects[effect_index]
		var step := dt
		if reveal_count >= 0 and effect_index >= reveal_count:
			step = reveal_step
		if bool(e.get("shake", false)):
			step = dt * 1.15 / maxf(shake_duration, 0.05)
		e["t"] = float(e["t"]) + step
		var et := float(e["t"])
		if e["type"] == "stream" and not bool(e["arrived"]) and et >= float(e["start"]) + float(e["travel"]):
			e["arrived"] = true
			var dst := _ref(e["target"])
			if dst != null and dst is IFItemChip:
				(dst as IFItemChip).play_pulse(e["color"])
		var end := float(e["duration"])
		if e["type"] == "cup_drop":
			end += float(e["start"])
		if et < end:
			remaining.append(e)
	_effects = remaining
	queue_redraw()
	if not is_animating():
		set_process(false)


func _reveal() -> void:
	_revealed = true
	play_wire_energize()
	if _valid(_cup):
		_restore(_cup)
		_add({"type": "ring", "target": weakref(_cup), "t": 0.0, "duration": 0.50, "color": IFUITheme.motion("gold")})
	if _valid(_title):
		_title.pivot_offset = Vector2(0.0, _title.size.y * 0.5)
		_add({"type": "ding", "target": weakref(_title), "t": 0.0, "duration": 0.55, "color": IFUITheme.motion("gold")})
	elif _valid(_cup):
		_add({"type": "ding", "target": weakref(_cup), "t": 0.0, "duration": 0.55, "color": IFUITheme.motion("gold")})
	if _valid(_ammo):
		_add({"type": "ammo", "target": weakref(_ammo), "t": 0.0, "duration": 0.50, "color": IFUITheme.motion("gold")})


func _rect_of(r: Variant) -> Rect2:
	var c := _ref(r)
	if c == null:
		return Rect2()
	if not c.is_inside_tree() or not is_inside_tree():
		return Rect2(c.position, c.size)
	var xf := get_global_transform_with_canvas().affine_inverse() * c.get_global_transform_with_canvas()
	return xf * Rect2(Vector2.ZERO, c.size)


func _u() -> float:
	return IFItemChip.UI_SCALE


static func _ease(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * a, 0.0, 1.0))


static func _cubic(a: Vector2, b: Vector2, c: Vector2, d: Vector2, t: float) -> Vector2:
	return a.bezier_interpolate(b, c, d, t)


func _star(pos: Vector2, radius: float, color: Color) -> void:
	if radius <= 0.0 or color.a <= 0.001:
		return
	var pts := PackedVector2Array()
	for i in 8:
		var a := -PI * 0.5 + float(i) * PI / 4.0
		pts.append(pos + Vector2(cos(a), sin(a)) * radius * (1.0 if i % 2 == 0 else 0.36))
	draw_colored_polygon(pts, color)


func _ellipse(center: Vector2, radii: Vector2, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 41:
		var a := TAU * float(i) / 40.0
		pts.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_polyline(pts, _alpha(color, 0.25), width * 3.0, true)
	draw_polyline(pts, color, width, false)


func _glow_line(points: PackedVector2Array, color: Color, width: float) -> void:
	if points.size() < 2:
		return
	var u := _u()
	draw_polyline(points, _alpha(color, 0.16), (width + 7.0) * u, true)
	draw_polyline(points, _alpha(color, 0.35), 5.0 * u, true)
	draw_polyline(points, color, width * u, false)


func _draw() -> void:
	var u := _u()
	for e in _effects:
		var t := float(e["t"])
		var duration := maxf(float(e["duration"]), 0.001)
		var p := clampf(t / duration, 0.0, 1.0)
		var col: Color = e.get("color", IFUITheme.motion("gold"))
		match str(e["type"]):
			"ring", "burst":
				var c := _ref(e.get("target"))
				if c == null:
					continue
				var r := _rect_of(e["target"])
				if e["type"] == "ring":
					var radii := Vector2(lerpf(22.0, 48.0, _ease(p)), lerpf(16.0, 36.0, _ease(p))) * 0.5 * u
					_ellipse(r.get_center(), radii, _alpha(col, (1.0 - p) * 0.95), 2.0 * u)
				else:
					var sc := lerpf(0.5, 1.5, _ease(p))
					var radii2 := Vector2(maxf(r.size.x, 30.0 * u), maxf(r.size.y, 30.0 * u)) * 0.5 * sc
					_ellipse(r.get_center(), radii2, _alpha(IFUITheme.motion("burst"), (1.0 - p) * 0.45), 3.0 * u)
					_ellipse(r.get_center(), radii2, _alpha(col, (1.0 - p) * 0.9), 2.5 * u)
			"slot_spark":
				if _ref(e.get("target")) == null:
					continue
				var r2 := _rect_of(e["target"])
				var pos := r2.get_center() + (e["offset"] as Vector2) * u
				pos.y -= _ease(p) * float(e["rise"]) * u
				_star(pos, float(e["radius"]) * u * 1.4, _alpha(col, 1.0 - p))
			"stream":
				var a := _ref(e.get("from"))
				var b := _ref(e.get("target"))
				if a == null or b == null:
					continue
				var start := float(e["start"])
				if t < start:
					continue
				var ra := _rect_of(e["from"])
				var rb := _rect_of(e["target"])
				var p0 := Vector2(ra.get_center().x, ra.position.y + u)
				var p3 := Vector2(rb.get_center().x, rb.end.y - u)
				var c1 := p0 + Vector2(0, -18.0 * u)
				var c2 := p3 + Vector2(0, 25.0 * u)
				if bool(e["second"]):
					p3 = Vector2(rb.get_center().x, rb.position.y + 2.0 * u)
					var dir := 1.0 if p0.x < p3.x else -1.0
					c1 = Vector2(p0.x + dir * 24.0 * u, p3.y - 20.0 * u)
					c2 = Vector2(p3.x + dir * 30.0 * u, p3.y - 22.0 * u)
				var travel := float(e["travel"])
				var progress := _ease((t - start) / travel)
				var fade := 1.0 - smoothstep(1.0, 1.20, t)
				if not bool(e["second"]):
					fade = minf(fade, 1.0 - smoothstep(0.60, 0.68, t))
				else:
					fade *= 1.0 - 0.78 * smoothstep(start + travel + 0.02, start + travel + 0.16, t)
				var pts := PackedVector2Array()
				for k in 17:
					pts.append(_cubic(p0, c1, c2, p3, progress * float(k) / 16.0))
				_glow_line(pts, _alpha(col, fade * 0.95), 2.0)
				var hp := progress if progress < 1.0 else fmod((t - start - travel) * 2.2, 1.0)
				var head := _cubic(p0, c1, c2, p3, hp)
				draw_circle(head, 5.0 * u, _alpha(col, fade * 0.8), true, -1.0, true)
				draw_circle(head, 3.3 * u, _alpha(Color.WHITE, fade), true, -1.0, true)
			"chain":
				if _ref(e.get("from")) == null or _ref(e.get("target")) == null:
					continue
				var cs := float(e["start"])
				if t < cs:
					continue
				var ca := _rect_of(e["from"])
				var cb := _rect_of(e["target"])
				var a0 := Vector2(ca.get_center().x, ca.end.y + 3.0 * u)
				var a2 := Vector2(cb.get_center().x, cb.end.y + 3.0 * u)
				var a1 := Vector2((a0.x + a2.x) * 0.5, ca.end.y + 10.0 * u)
				var cp := clampf((t - cs) / 0.16, 0.0, 1.0)
				var chain := PackedVector2Array()
				for k in 9:
					var q := cp * float(k) / 8.0
					chain.append(a0.lerp(a1, q).lerp(a1.lerp(a2, q), q))
				draw_polyline(chain, _alpha(col, 1.0 - smoothstep(1.0, 1.20, t)), 2.5 * u, true)
			"cup_drop":
				if _ref(e.get("target")) == null:
					continue
				var local := t - float(e["start"])
				if local < 0.0:
					continue
				var q2 := clampf(local / duration, 0.0, 1.0)
				var k2 := int(e["index"])
				var angle := -PI * 0.95 + float(k2) / 17.0 * PI * 0.9
				var dist := _ease(q2) * (18.0 + float(k2 % 4) * 5.0)
				var center := _rect_of(e["target"]).get_center()
				var dp := center + Vector2(cos(angle) * dist, sin(angle) * dist + 22.0 * q2 * q2) * u
				if bool(e["star"]):
					_star(dp, 4.5 * u, _alpha(col, (1.0 - q2) * 0.95))
				else:
					draw_circle(dp, 2.5 * u, _alpha(col, (1.0 - q2) * 0.95), true, -1.0, true)
			"badge":
				if _ref(e.get("target")) == null:
					continue
				var br := _rect_of(e["target"])
				var opacity := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(1.0, 1.12, t))
				_draw_badge(br, opacity)
			"ding":
				if _ref(e.get("target")) == null:
					continue
				_draw_ding(_rect_of(e["target"]), t, p)
			"ammo":
				if _ref(e.get("target")) == null:
					continue
				var ar := _rect_of(e["target"])
				var fill := _ease(t / 0.29)
				var fade2 := 1.0 - smoothstep(0.32, 0.50, t)
				var fw := ar.size.x * fill
				if fw > 0.5:
					var pts2 := PackedVector2Array([
						ar.position, ar.position + Vector2(fw, 0),
						ar.position + Vector2(fw, ar.size.y), ar.position + Vector2(0, ar.size.y)
					])
					var left := _alpha(IFUITheme.motion("ammo_start"), fade2)
					var right := _alpha(IFUITheme.motion("ammo_end"), fade2)
					draw_polygon(pts2, PackedColorArray([left, right, right, left]))
				var sp := clampf((t - 0.14) / 0.36, 0.0, 1.0)
				if sp > 0.0 and sp < 1.0:
					var sx := lerpf(-40.0 * u, ar.size.x, sp)
					for k in 8:
						var x0 := clampf(sx + 40.0 * u * float(k) / 8.0, 0.0, ar.size.x)
						var x1 := clampf(sx + 40.0 * u * float(k + 1) / 8.0, 0.0, ar.size.x)
						if x1 > x0:
							var intensity: float = 1.0 - abs((float(k) + 0.5) / 4.0 - 1.0)
							draw_rect(Rect2(ar.position + Vector2(x0, 0), Vector2(x1 - x0, ar.size.y)), _alpha(IFUITheme.motion("ammo_shine"), intensity))


func _draw_badge(r: Rect2, opacity: float) -> void:
	var font := IFItemChip._font()
	var u := _u()
	var fs := int(round(12.5 * u))
	var label := "摇一摇!"
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var box := Rect2(Vector2(r.end.x + 6.0 * u, r.position.y - 22.0 * u), Vector2(tw + 18.0 * u, 22.0 * u))
	if box.position.y < 0.0:
		box.position.y = r.end.y + 3.0 * u
	var sb := StyleBoxFlat.new()
	sb.bg_color = _alpha(IFUITheme.motion("badge"), opacity)
	sb.border_color = _alpha(IFUITheme.motion("badge_border"), opacity)
	sb.set_border_width_all(maxi(1, int(round(1.5 * u))))
	sb.set_corner_radius_all(int(round(11.0 * u)))
	sb.shadow_color = _alpha(IFUITheme.motion("badge_shadow"), opacity)
	sb.shadow_size = int(round(7.0 * u))
	draw_style_box(sb, box)
	var baseline := box.get_center().y + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5
	draw_string(font, Vector2(box.position.x + 9.0 * u, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, _alpha(IFUITheme.motion("badge_text"), opacity))


func _draw_ding(r: Rect2, t: float, p: float) -> void:
	var u := _u()
	var opacity := 1.0 - smoothstep(0.37, 0.55, t)
	var center := r.get_center()
	var flash := 1.0 - smoothstep(0.0, 0.45, t)
	for k in range(8, 0, -1):
		var f := float(k) / 8.0
		draw_circle(center, 43.0 * u * f, _alpha(IFUITheme.motion("ding_flash"), flash), true, -1.0, true)
	var shine := clampf((t - 0.18) / 0.32, 0.0, 1.0)
	if shine > 0.0 and shine < 1.0:
		var x := lerpf(r.position.x - 20.0 * u, r.end.x, shine)
		draw_rect(Rect2(Vector2(x, r.position.y), Vector2(minf(20.0 * u, maxf(0.0, r.end.x - x)), r.size.y)), IFUITheme.motion("title_shine"))
	var font := IFItemChip._font()
	var fs := int(round(20.0 * u))
	var label := "叮！"
	var pop := _ease(t / 0.17)
	var size_now := maxi(1, int(round(float(fs) * lerpf(0.5, 1.0, pop))))
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now).x
	var pos := Vector2(maxf(4.0 * u, r.position.x + minf(r.size.x * 0.45, maxf(0.0, r.size.x - tw - 12.0 * u))), r.position.y - 2.0 * u)
	if pos.x + tw > size.x:
		pos.x = maxf(0.0, size.x - tw - 2.0 * u)
	if pos.y - float(size_now) < 0.0:
		pos.y = float(size_now)
	draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, maxi(1, int(round(4.0 * u))), _alpha(IFUITheme.motion("ding_outline"), opacity))
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_now, _alpha(IFUITheme.motion("ding_text"), opacity))
	_star(Vector2(r.position.x, r.position.y), lerpf(9.0, 3.0, p) * u, _alpha(IFUITheme.motion("ding_star"), opacity))
