extends CanvasLayer
## Keeps score for the run and shows it when the run ends.

var main: Node3D
var player: CharacterBody3D
var path := "user://best.cfg"
var distance := 0.0
var time := 0.0
var top_speed := 0.0
var best_chain := 0
var best := 0.0
var _shade := ColorRect.new()
var _box := VBoxContainer.new()
var _title: Label
var _stats: Label
var _hint: Label
var _since := -1.0

func _ready() -> void:
	layer = 5
	_shade.color = Color(0.04, 0.05, 0.07, 0.0)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mid)
	mid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box.add_theme_constant_override("separation", 18)
	mid.add_child(_box)
	_title = _line(44, Color("fff4e0"))
	_stats = _line(24, Color("e6d9c2"))
	_hint = _line(22, Color("ffd27a"))
	_box.visible = false
	var f := ConfigFile.new()
	if f.load(path) == OK: best = float(f.get_value("best", "distance", 0.0))
	player.crashed.connect(_on_crash)

func _line(size: int, col: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	_box.add_child(l)
	return l

func new_run() -> void:
	distance = 0.0
	time = 0.0
	top_speed = 0.0
	best_chain = 0
	_since = -1.0
	_box.visible = false
	_shade.color.a = 0.0

func _on_crash(into: float, wall: bool) -> void:
	_since = 0.0
	_title.text = "You hit %s at %d km/h" % ["a wall" if wall else "the ground", roundi(into * 3.6)]
	var record := distance > best and distance > 50.0
	if record:
		best = distance
		var f := ConfigFile.new()
		f.set_value("best", "distance", best)
		f.save(path)
	_stats.text = "Distance  %d m%s\nLanterns  %d\nDeliveries  %d, earned %d\nTop speed  %d km/h\nBest chain  %d clean releases\nTime  %d:%02d" % [
		distance, "   New best!" if record else "   (best %d m)" % best, main.orbs, main.courier.delivered, main.courier.earned, top_speed * 3.6, best_chain, int(time) / 60, int(time) % 60]
	_hint.text = "%s or %s: try again" % [main.menu.key_name("jump"), main.menu.key_name("restart")]

func _process(dt: float) -> void:
	if _since < 0.0:
		var v: Vector3 = player.velocity
		time += dt
		distance += Vector2(v.x, v.z).length() * dt
		top_speed = maxf(top_speed, v.length())
		best_chain = maxi(best_chain, main.chain)
		return
	_since += dt / maxf(Engine.time_scale, 0.01)
	# Let the fall play out before the words arrive.
	_shade.color.a = smoothstep(0.7, 1.8, _since) * 0.72
	_box.visible = _since > 1.2
	_box.modulate.a = smoothstep(1.2, 1.7, _since)

func _unhandled_input(e: InputEvent) -> void:
	# A short wait, so a jump you were already pressing doesn't skip the result.
	if _since > 0.8 and e.is_action_pressed("jump"):
		get_viewport().set_input_as_handled()
		main.restart()
