extends CanvasLayer
## Pause and settings. Every row edits a live property, so changes apply at once.

signal changed

const ACTIONS := [
	["hand_l", "Left hand"], ["hand_r", "Right hand"], ["forward", "Forward / gain speed"], ["back", "Back / brake"],
	["left", "Steer left"], ["right", "Steer right"], ["jump", "Jump / leap off the line"], ["zip", "Zip"], ["dive", "Dive"],
	["restart", "Restart"], ["view", "Chase view"], ["comfort", "Comfort mode"], ["help", "Show help"]]

var player: Node
var cam: Node
var clock: Node
var courier: Node
var path := "user://settings.cfg"
var volume := 1.0:
	set(v):
		volume = v
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))
var _rows := []            # { key, obj, prop, start, control, show }
var _key_buttons := {}
var _default_keys := {}
var _listening := ""
var _root: Control
var _first: Control
var _note: Label

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in ACTIONS: _default_keys[a[0]] = _code(_bound(a[0]))
	_build()
	visible = false
	_load()

func open() -> void:
	for r in _rows: r.show.call()
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_first.grab_focus()

func close() -> void:
	_stop_listening()
	visible = false
	save()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# --- Layout -------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.theme = _theme()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.08, 0.1, 0.6)
	_root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mid := CenterContainer.new()
	_root.add_child(mid)
	mid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 690)
	mid.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 34)
	col.add_child(title)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(tabs)

	var t := _tab(tabs, "Aiming")
	_slider(t, "Line reach", player, "max_line", 40, 250, 5, "%d m")
	_slider(t, "Time to aim", player, "aim_time", 0.15, 2.0, 0.05, "%.2f s")
	_slider(t, "Speed of time while aiming", player, "aim_slow", 0.05, 1.0, 0.01, "%d%%", 100.0)
	_slider(t, "Wait after a miss", player, "aim_cooldown", 0.0, 2.0, 0.05, "%.2f s")
	_text(t, "A lower speed of time means a slower world while you aim. 100% turns slow motion off.")

	t = _tab(tabs, "Swing")
	_slider(t, "Gravity on the line", player, "gravity_swing", 10, 50, 1, "%d")
	_slider(t, "Speed gained by holding forward", player, "pump", 0, 20, 0.5, "%.1f")
	_slider(t, "Steering on the line", player, "swing_steer", 0.2, 4.0, 0.1, "%.1f")
	_slider(t, "Steering in the air", player, "air_steer", 0.2, 4.0, 0.1, "%.1f")
	_slider(t, "Steer by looking", player, "look_steer", 0.0, 1.0, 0.05, "%d%%", 100.0)
	_slider(t, "Line stiffness", player, "catch_rate", 4, 30, 1, "%d")
	_slider(t, "Boost for a clean release", player, "perfect_boost", 0, 12, 0.5, "%.1f")
	_slider(t, "Pull away from walls", player, "centering", 0, 0.9, 0.05, "%d%%", 100.0)
	_slider(t, "Inward pull when reaching across", player, "cross_pull", 0, 1, 0.05, "%d%%", 100.0)
	_check(t, "Steer around walls you would clip", player, "wall_help")
	_check(t, "Shorten the line to clear the ground", player, "ground_help")
	_text(t, "For the hardest swing, set the pull to 0% and turn both helpers off.")

	t = _tab(tabs, "Crashes")
	_check(t, "Hard crashes end the run", player, "mortal")
	_slider(t, "Toughness", player, "toughness", 0.5, 2.5, 0.1, "%d%%", 100.0)
	_slider(t, "Recovery speed after a hit", player, "heal_rate", 0.0, 0.6, 0.05, "%d%% / s", 100.0)
	_text(t, "Only speed straight into a surface counts, so skimming a wall is safe. A hard hit injures you, and another before you recover can end the run.")

	t = _tab(tabs, "View and sound")
	_check(t, "Courier jobs", courier, "enabled")
	_choice(t, "Time of day", clock, "time", clock.NAMES)
	_slider(t, "Mouse sensitivity", cam, "sensitivity", 0.0004, 0.008, 0.0001, "%.1f", 1000.0)
	_check(t, "Invert up and down", cam, "invert_y")
	_slider(t, "Field of view", cam, "base_fov", 60, 105, 1, "%d°")
	_check(t, "First person", cam, "first_person")
	_check(t, "Comfort mode (no blur, shake or tilt)", cam, "comfort")
	_slider(t, "Volume", self, "volume", 0, 1, 0.05, "%d%%", 100.0)

	t = _tab(tabs, "Keys")
	for a in ACTIONS:
		var row := _row(t, a[1])
		var b := Button.new()
		b.custom_minimum_size.x = 230
		b.pressed.connect(_listen.bind(a[0]))
		row.add_child(b)
		_key_buttons[a[0]] = b
	_label_keys()

	_note = _text(col, "")
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	col.add_child(foot)
	_first = _button(foot, "Resume", close)
	_button(foot, "Reset everything", reset)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	_button(foot, "Quit game", func():
		save()
		get_tree().quit())

func _theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 20
	var box := func(c: Color, pad: int, r: int) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(r)
		s.set_content_margin_all(pad)
		return s
	var ink := Color("fff4e0")
	th.set_stylebox("panel", "PanelContainer", box.call(Color("1c2b33"), 28, 10))
	th.set_stylebox("panel", "TabContainer", box.call(Color("243843"), 18, 6))
	th.set_stylebox("tab_selected", "TabContainer", box.call(Color("243843"), 12, 6))
	th.set_stylebox("tab_unselected", "TabContainer", box.call(Color("1c2b33"), 12, 6))
	th.set_color("font_selected_color", "TabContainer", Color("ffd27a"))
	th.set_color("font_unselected_color", "TabContainer", Color("b9c4c4"))
	th.set_stylebox("normal", "Button", box.call(Color("34505c"), 10, 6))
	th.set_stylebox("hover", "Button", box.call(Color("446675"), 10, 6))
	th.set_stylebox("pressed", "Button", box.call(Color("b5651f"), 10, 6))
	var ring: StyleBoxFlat = box.call(Color(0, 0, 0, 0), 10, 6)
	ring.set_border_width_all(2)
	ring.border_color = Color("ffd27a")
	th.set_stylebox("focus", "Button", ring)
	th.set_color("font_color", "Button", ink)
	th.set_color("font_color", "Label", ink)
	return th

func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.name = title
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(s)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	s.add_child(v)
	return v

func _row(parent: Control, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.custom_minimum_size.y = 36
	h.add_theme_constant_override("separation", 16)
	parent.add_child(h)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h

func _text(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Color("b9c4c4"))
	l.add_theme_font_size_override("font_size", 17)
	parent.add_child(l)
	return l

func _button(parent: Control, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(f)
	parent.add_child(b)
	return b

func _slider(parent: Control, text: String, obj: Object, prop: String, lo: float, hi: float, by: float, fmt: String, times := 1.0) -> void:
	var row := _row(parent, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = by
	s.custom_minimum_size.x = 300
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var n := Label.new()
	n.custom_minimum_size.x = 80
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(n)
	var write := func():
		var v: float = obj.get(prop) * times
		n.text = fmt % (roundi(v) if "%d" in fmt else v)
	s.value_changed.connect(func(v):
		obj.set(prop, v)
		write.call())
	_rows.append({ key = prop, obj = obj, start = obj.get(prop), control = s, show = func():
		s.set_value_no_signal(obj.get(prop))
		write.call() })

func _check(parent: Control, text: String, obj: Object, prop: String) -> void:
	var row := _row(parent, text)
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size.x = 90
	row.add_child(b)
	b.toggled.connect(func(on):
		obj.set(prop, on)
		b.text = "On" if on else "Off")
	_rows.append({ key = prop, obj = obj, start = obj.get(prop), control = b, show = func():
		b.set_pressed_no_signal(obj.get(prop))
		b.text = "On" if obj.get(prop) else "Off" })

func _choice(parent: Control, text: String, obj: Object, prop: String, names: Array) -> void:
	var row := _row(parent, text)
	var b := OptionButton.new()
	b.custom_minimum_size.x = 160
	for n in names: b.add_item(n)
	row.add_child(b)
	b.item_selected.connect(func(i): obj.set(prop, i))
	_rows.append({ key = prop, obj = obj, start = obj.get(prop), control = b, show = func(): b.select(obj.get(prop)) })

# --- Keys ---------------------------------------------------------------------

func _bound(action: String) -> InputEvent:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey or e is InputEventMouseButton: return e
	return null

func _code(e: InputEvent) -> String:
	if e is InputEventKey: return "key:%d" % (e.physical_keycode if e.physical_keycode != 0 else e.keycode)
	if e is InputEventMouseButton: return "mouse:%d" % e.button_index
	return ""

func bind(action: String, code: String) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey or e is InputEventMouseButton: InputMap.action_erase_event(action, e)
	var bits := code.split(":")
	if bits.size() != 2: return
	var ev: InputEvent
	if bits[0] == "key":
		ev = InputEventKey.new()
		ev.physical_keycode = int(bits[1])
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = int(bits[1])
	InputMap.action_add_event(action, ev)

func key_name(action: String) -> String:
	var e := _bound(action)
	if e is InputEventMouseButton:
		var names := { 1: "Left mouse", 2: "Right mouse", 3: "Middle mouse", 4: "Wheel up", 5: "Wheel down", 8: "Mouse back", 9: "Mouse forward" }
		return names.get(e.button_index, "Mouse %d" % e.button_index)
	if e is InputEventKey:
		var local := DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode)
		return OS.get_keycode_string(local if local != 0 else e.physical_keycode)
	return "Not set"

func _label_keys() -> void:
	for a in _key_buttons: _key_buttons[a].text = key_name(a)
	changed.emit()

func _listen(action: String) -> void:
	_stop_listening()
	_listening = action
	_key_buttons[action].text = "Press a key..."
	_note.text = "Press a key or mouse button. Esc cancels."

func _stop_listening() -> void:
	_listening = ""
	_note.text = ""
	_label_keys()

func _input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if _listening != "": _stop_listening()
		elif visible: close()
		else: open()
		return
	if _listening == "" or not e.is_pressed() or e.is_echo(): return
	var code := _code(e)
	if code == "": return
	get_viewport().set_input_as_handled()
	# Wheel notches can't be held, and a hand has to be held to aim.
	if code in ["mouse:4", "mouse:5"] and _listening not in ["jump", "zip", "restart", "view", "comfort", "help"]:
		_note.text = "The wheel can't be held down. Pick another button, or Esc to cancel."
		return
	var action := _listening
	var old := _code(_bound(action))
	var swapped := ""
	for a in ACTIONS:
		if a[0] != action and _code(_bound(a[0])) == code:
			bind(a[0], old)          # taken: trade, so nothing is left without a key
			swapped = a[1]
	bind(action, code)
	_stop_listening()
	if swapped != "": _note.text = "That was in use, so \"%s\" got the old key." % swapped

# --- Saving -------------------------------------------------------------------

func reset() -> void:
	_stop_listening()
	for r in _rows:
		r.obj.set(r.key, r.start)
		r.show.call()
	for a in _default_keys: bind(a, _default_keys[a])
	_label_keys()
	_note.text = "Everything is back to its original setting."

func save() -> void:
	var f := ConfigFile.new()
	# Only what you changed, so later tuning of the defaults still reaches you.
	for r in _rows:
		if r.obj.get(r.key) != r.start: f.set_value("game", r.key, r.obj.get(r.key))
	for a in _default_keys:
		var c := _code(_bound(a))
		if c != _default_keys[a]: f.set_value("keys", a, c)
	var err := f.save(path)
	if err != OK: push_warning("Could not save settings: %d" % err)

func _load() -> void:
	var f := ConfigFile.new()
	if f.load(path) == OK:
		for r in _rows:
			var v = f.get_value("game", r.key, r.start)
			if typeof(v) != typeof(r.start): continue
			if r.control is HSlider: v = clampf(v, r.control.min_value, r.control.max_value)
			r.obj.set(r.key, v)
		for a in _default_keys:
			var c = f.get_value("keys", a, "")
			if c is String and c != "": bind(a, c)
	_label_keys()

func _notification(what: int) -> void:
	# Alt-tabbing mid-swing shouldn't drop you in the street.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and not visible and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		open()
