extends Node3D

const Player := preload("res://scripts/player.gd")
const Cam := preload("res://scripts/swing_camera.gd")
const Hero := preload("res://scripts/hero.gd")
const Tether := preload("res://scripts/tether.gd")
const Body := preload("res://scripts/body.gd")
const Props := preload("res://scripts/props.gd")
const Courier := preload("res://scripts/courier.gd")
const Marker := preload("res://scripts/marker.gd")
const AirFx := preload("res://scripts/air_fx.gd")
const Crosshair := preload("res://scripts/crosshair.gd")
const Clock := preload("res://scripts/time_of_day.gd")
const GameOver := preload("res://scripts/game_over.gd")
const Menu := preload("res://scripts/settings_menu.gd")
const City := preload("res://scripts/city.gd")
const Sounds := preload("res://scripts/sounds.gd")
const START := Vector3(32, 61.6, 1.0)

var player: CharacterBody3D
var menu: CanvasLayer
var run: CanvasLayer
var clock := Clock.new()
var cam: Camera3D
var city: Node3D
var props: Node3D
var courier: Node3D
var body: Node3D
var _job: Label
var sounds: Node
var orbs := 0
var chain := 0
var _speed_label: Label
var _orb_label: Label
var _flash: Label
var _help: Label
var _lines: ShaderMaterial
var _lens: ShaderMaterial

func _ready() -> void:
	_bind_inputs()
	_make_sky()
	player = Player.new()
	player.position = START
	add_child(player)
	city = City.new()
	city.player = player
	add_child(city)
	clock.city = city
	clock.apply()
	var hero := Hero.new()
	hero.player = player
	add_child(hero)
	# Order matters: the pose, the camera on it, loose things, the body reaching
	# for them, then the lines in its hands.
	cam = Cam.new()
	cam.player = player
	cam.hero = hero
	add_child(cam)
	cam.make_current()
	props = Props.new()
	props.player = player
	props.cam = cam
	props.city = city
	add_child(props)
	player.props = props
	body = Body.new()
	body.player = player
	body.cam = cam
	body.hero = hero
	body.props = props
	hero.body = body
	add_child(body)
	props.thrown.connect(func(_i, side, _v): body.thrown(side))
	courier = Courier.new()
	courier.player = player
	courier.props = props
	courier.city = city
	add_child(courier)
	var tether := Tether.new()
	tether.player = player
	tether.hero = hero
	tether.props = props
	add_child(tether)
	var fx := AirFx.new()
	fx.player = player
	fx.cam = cam
	add_child(fx)
	sounds = Sounds.new()
	sounds.player = player
	add_child(sounds)
	cam.step.connect(sounds.step)
	props.grabbed.connect(func(_i, _s): sounds.grab())
	props.thrown.connect(func(_i, _s, _v): sounds.throw())
	props.knocked.connect(func(it, v): sounds.knock(it, v))
	props.broke.connect(func(it): sounds.smash(it))
	player.slung.connect(func(): _say("Hold %s to pull back, let go to launch" % menu.key_name("back")))
	player.launched.connect(func(p): cam.kick(1.0 + p * 3.0))
	courier.paid.connect(func(n, note):
		_say("%s   +%d" % [note, n])
		sounds.chime(courier.delivered))
	courier.lost.connect(func(why): _say(why))
	_make_hud()
	player.attached.connect(func(_p): cam.kick(0.5))
	player.zipped.connect(func(): cam.kick(0.8))
	player.released.connect(_on_release)
	player.landed.connect(func(_i): chain = 0)
	city.orb_taken.connect(_on_orb)
	var args := OS.get_cmdline_user_args()
	# Jobs are random; tests ask for one when they want it.
	if "--bot" in args or "--moves" in args or "--times" in args or "--things" in args: courier.enabled = false
	menu = Menu.new()
	menu.player = player
	menu.cam = cam
	menu.clock = clock
	menu.courier = courier
	# Tests measure the shipped defaults and never touch your own settings.
	if "--bot" in args or "--moves" in args or "--times" in args or "--things" in args: menu.path = "user://settings_test_%d.cfg" % OS.get_process_id()
	menu.changed.connect(_write_help)
	add_child(menu)
	run = GameOver.new()
	run.main = self
	run.player = player
	if menu.path != "user://settings.cfg": run.path = "user://best_test_%d.cfg" % OS.get_process_id()
	add_child(run)
	player.hurt.connect(func(d): cam.kick(1.5 + d * 3.0))
	player.crashed.connect(func(_v, _w):
		cam.kick(5.0)
		chain = 0)
	if "--bot" in args:
		var b = load("res://tests/bot.gd").new()
		b.main = self
		add_child(b)
		player.bot = b
	elif "--times" in args:
		var c = load("res://tests/times.gd").new()
		c.main = self
		add_child(c)
	elif "--things" in args:
		var c = load("res://tests/things.gd").new()
		c.main = self
		add_child(c)
	elif "--moves" in args:
		var c = load("res://tests/moves.gd").new()
		c.main = self
		add_child(c)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _bind_inputs() -> void:
	var keys := {
		forward = [KEY_W, KEY_UP], back = [KEY_S, KEY_DOWN], left = [KEY_A, KEY_LEFT], right = [KEY_D, KEY_RIGHT],
		hand_l = [], hand_r = [], jump = [KEY_SPACE], zip = [KEY_E], dive = [KEY_CTRL, KEY_C], restart = [KEY_R], pause = [KEY_ESCAPE],
		help = [KEY_H], view = [KEY_V], comfort = [KEY_B], look_left = [], look_right = [], look_up = [], look_down = [] }
	for a in keys:
		InputMap.add_action(a, 0.2)
		for k in keys[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
	for m in [["hand_r", MOUSE_BUTTON_RIGHT], ["hand_l", MOUSE_BUTTON_LEFT]]:
		var e := InputEventMouseButton.new()
		e.button_index = m[1]
		InputMap.action_add_event(m[0], e)
	for b in [["jump", JOY_BUTTON_A], ["dive", JOY_BUTTON_B], ["zip", JOY_BUTTON_RIGHT_SHOULDER], ["pause", JOY_BUTTON_START], ["restart", JOY_BUTTON_BACK], ["view", JOY_BUTTON_Y]]:
		var e := InputEventJoypadButton.new()
		e.button_index = b[1]
		InputMap.action_add_event(b[0], e)
	for x in [["left", JOY_AXIS_LEFT_X, -1], ["right", JOY_AXIS_LEFT_X, 1], ["forward", JOY_AXIS_LEFT_Y, -1], ["back", JOY_AXIS_LEFT_Y, 1],
			["look_left", JOY_AXIS_RIGHT_X, -1], ["look_right", JOY_AXIS_RIGHT_X, 1], ["look_up", JOY_AXIS_RIGHT_Y, -1], ["look_down", JOY_AXIS_RIGHT_Y, 1],
			["hand_r", JOY_AXIS_TRIGGER_RIGHT, 1], ["hand_l", JOY_AXIS_TRIGGER_LEFT, 1]]:
		var e := InputEventJoypadMotion.new()
		e.axis = x[1]
		e.axis_value = x[2]
		InputMap.action_add_event(x[0], e)

func _make_sky() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-34), deg_to_rad(-38), 0)
	sun.light_color = Color("ffd9a8")
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 260.0
	add_child(sun)
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.fog_enabled = true
	env.fog_light_color = Color("eec6a0")
	env.fog_density = 0.002
	env.fog_sky_affect = 0.0
	env.ssao_enabled = true
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	clock.sun = sun
	clock.env = env
	clock.sky = sky_mat
	add_child(clock)

func _label(parent: Node, size: int, preset: int, offset: Vector2) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("fff4e0"))
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.12, 0.16, 0.7))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	l.set_anchors_and_offsets_preset(preset)
	l.position += offset
	return l

func _make_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var lens := ColorRect.new()
	lens.set_anchors_preset(Control.PRESET_FULL_RECT)
	lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lens = ShaderMaterial.new()
	_lens.shader = load("res://shaders/lens.gdshader")
	lens.material = _lens
	layer.add_child(lens)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines = ShaderMaterial.new()
	_lines.shader = load("res://shaders/speed.gdshader")
	rect.material = _lines
	layer.add_child(rect)
	var cross := Crosshair.new()
	cross.player = player
	layer.add_child(cross)
	cross.props = props
	var mark := Marker.new()
	mark.courier = courier
	mark.cam = cam
	mark.player = player
	layer.add_child(mark)
	_job = _label(layer, 24, Control.PRESET_TOP_LEFT, Vector2(28, 56))
	_orb_label = _label(layer, 26, Control.PRESET_TOP_LEFT, Vector2(28, 20))
	_speed_label = _label(layer, 34, Control.PRESET_BOTTOM_LEFT, Vector2(28, -70))
	_flash = _label(layer, 32, Control.PRESET_CENTER, Vector2(-150, 150))
	_flash.custom_minimum_size.x = 300
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash.modulate.a = 0.0
	_help = _label(layer, 20, Control.PRESET_TOP_LEFT, Vector2(28, 100))
	get_tree().create_timer(30.0).timeout.connect(func(): _help.visible = false)
	_on_orb(0)

func _write_help() -> void:
	var k := func(a): return menu.key_name(a)
	_help.text = "%s: left hand    %s: right hand\nHold to aim in slow motion, let go to fire. Tap that hand again to drop the line.\nThe mouse steers you in the air. Fire the other hand to swap lines.\nHands also grab things: hold to wind up, let go to throw, tap to drop. Heavy things take both hands.\nFire both hands together at two walls for a slingshot.\n" % [k.call("hand_l"), k.call("hand_r")]
	_help.text += "%s: gain speed    %s / %s: steer    %s: jump, or leap off the line\n" % [k.call("forward"), k.call("left"), k.call("right"), k.call("jump")]
	_help.text += "%s: zip to where you aim    %s: dive    %s: restart\n" % [k.call("zip"), k.call("dive"), k.call("restart")]
	_help.text += "Esc: pause and settings    %s: hide this" % k.call("help")

func _on_orb(n := 1) -> void:
	orbs += n
	_orb_label.text = "Lanterns  %d" % orbs
	if n > 0:
		sounds.chime(orbs)
		if player.velocity.length() < 50.0: player.velocity += player.velocity.normalized() * 1.2

func _say(t: String) -> void:
	_flash.text = t
	_flash.modulate.a = 1.6

func _on_release(q: float) -> void:
	if q > 0.6:
		chain += 1
		_flash.text = "Clean release" + ("  x%d" % chain if chain > 1 else "")
		_flash.modulate.a = 1.0
		cam.kick(0.6)
	elif q < 0.25:
		chain = 0

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("help"): _help.visible = not _help.visible
	elif e.is_action_pressed("restart"):
		restart()

func restart() -> void:
	player.respawn(START)
	cam.yaw = 0.0
	cam.pitch = -0.12
	orbs = 0
	chain = 0
	_on_orb(0)
	props.reset()
	courier.restart()
	run.new_run()

func _process(dt: float) -> void:
	var s := player.velocity.length()
	_job.text = courier.text()
	_orb_label.text = "Lanterns  %d    Earned  %d" % [orbs, courier.earned]
	_speed_label.text = "%d km/h" % roundi(s * 3.6)
	_flash.modulate.a = move_toward(_flash.modulate.a, 0.0, dt * 0.9)
	_lines.set_shader_parameter("amount", 0.0 if cam.first_person or cam.comfort else clampf((s - 24.0) / 30.0, 0.0, 1.0))
	# Blur streams from the point you're travelling toward, not the screen centre.
	var ahead := cam.global_position + player.velocity.normalized() * 50.0
	var focus := Vector2(0.5, 0.5)
	if s > 5.0 and not cam.is_position_behind(ahead):
		focus = cam.unproject_position(ahead) / get_viewport().get_visible_rect().size
	_lens.set_shader_parameter("focus", focus.clamp(Vector2(-0.5, -0.5), Vector2(1.5, 1.5)))
	_lens.set_shader_parameter("blur", 0.0 if cam.comfort else cam.fast)
	_lens.set_shader_parameter("dim", 0.0 if cam.comfort else clampf((player.accel.length() - 35.0) / 200.0, 0.0, 0.3))
	_lens.set_shader_parameter("hurt", player.damage)
	_lens.set_shader_parameter("slow", 1.0 - Engine.time_scale)
