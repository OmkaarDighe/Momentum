extends Node
## Checks every move through the real input actions. Run with:
##   godot --headless --path . --fixed-fps 60 -- --moves
var main: Node3D
var p
var fails := 0

func check(what: String, ok: bool, info = "") -> void:
	if not ok: fails += 1
	print("ok    " if ok else "FAIL  ", what, "  ", info)

func wait(s: float) -> void:
	for i in int(s * 120): await get_tree().physics_frame

func place(pos: Vector3, yaw := 0.0, pitch := 0.0, v := Vector3.ZERO) -> void:
	for a in ["forward", "hand_l", "hand_r", "jump", "zip", "dive", "right"]: Input.action_release(a)
	p.respawn(pos)
	p.velocity = v
	main.cam.yaw = yaw
	main.cam.pitch = pitch
	await wait(0.05)

func snap(n: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/move_%s.png" % [a.substr(8), n])

func tap(a: String) -> void:
	Input.action_press(a)
	await wait(0.05)
	Input.action_release(a)

func seen(state: int, secs: float) -> bool:
	for i in int(secs * 120):
		await get_tree().physics_frame
		if p.state == state: return true
	return false

## Hold a hand, bring the crosshair onto a point, then let go to fire.
func fire(hand: String, at: Vector3) -> bool:
	Input.action_press(hand)
	var side := -1 if hand == "hand_l" else 1
	for i in 120:
		var d: Vector3 = (at - main.cam.global_position).normalized()
		main.cam.yaw = atan2(-d.x, -d.z)
		main.cam.pitch = asin(d.y)
		if i == 24: Input.action_release(hand)
		await get_tree().physics_frame
		if i > 24 and p.state == p.SWING and p.line_side == side: return true
	return false

## The wall beside the opening street: side -1 is left, 1 is right.
func wall(side: int, y: float, z: float) -> Vector3:
	return p._ray(Vector3(32, y, z), Vector3(32 + side * 40, y, z)).position

func _look_at(at: Vector3) -> void:
	var d: Vector3 = (at - main.cam.global_position).normalized()
	main.cam.yaw = atan2(-d.x, -d.z)
	main.cam.pitch = asin(d.y)

func _hand_checks(misses: Array) -> void:
	await place(Vector3(32, 40, 20), 0.0, 0.0, Vector3(0, 0, -20))
	_look_at(wall(1, 55, 0))
	await wait(0.03)
	await tap("hand_r")
	await wait(0.03)
	check("a quick tap fires straight away", p.state == p.SWING and p.line_side == 1)
	main.cam.yaw = 0.0
	main.cam.pitch = 1.4
	await wait(0.4)
	check("the line holds with no button down", p.state == p.SWING)
	misses.clear()
	Input.action_press("hand_l")
	await wait(0.2)
	check("the other hand aims while you swing", p.state == p.SWING and p.line_side == 1 and p.aim == [true, false] and Engine.time_scale < 0.3)
	Input.action_release("hand_l")
	await wait(0.05)
	check("its miss leaves your line alone", misses == [-1] and p.state == p.SWING and p.line_side == 1, misses)
	misses.clear()
	await tap("hand_r")
	await wait(0.03)
	check("a tap on a line only lets go", p.state == p.AIR and misses.is_empty() and not p.aim[1])
	await place(Vector3(32, 40, 20), 0.0, 0.0, Vector3(0, 0, -20))
	await fire("hand_r", wall(1, 60, -6))
	var old: Vector3 = p.anchor
	Input.action_press("hand_r")
	await wait(0.03)
	var let_go: bool = p.state == p.AIR and p.aim[1]
	for i in 30:
		_look_at(wall(-1, 60, -10))
		await get_tree().physics_frame
	Input.action_release("hand_r")
	await wait(0.05)
	check("holding on a line lets go, then fires again", let_go and p.state == p.SWING and p.anchor.distance_to(old) > 10.0, [let_go, p.anchor])
	Input.action_press("hand_l")
	Input.action_press("hand_r")
	await wait(0.05)
	check("both hands can aim at once", p.aim == [true, true] and Engine.time_scale > 0.15, Engine.time_scale)
	# Same wall, same spot, each hand in turn.
	var drift := []
	for hand in ["hand_l", "hand_r"]:
		await place(Vector3(32, 40, 20), 0.0, 0.0, Vector3(0, 0, -22))
		await fire(hand, wall(-1, 62, -2))
		main.cam.yaw = 0.0
		main.cam.pitch = 0.0
		var from: float = p.global_position.x
		var most := 0.0
		for i in 130:
			await get_tree().physics_frame
			most = maxf(most, from - p.global_position.x)
		drift.append(most)
	check("reaching across pulls you in harder", drift[1] > drift[0] + 3.0, drift)
	# Looking is enough to steer, with no keys held.
	await place(Vector3(32, 90, 20), 0.6, 0.0, Vector3(0, 0, -25))
	await wait(0.8)
	var v := Vector2(p.velocity.x, p.velocity.z)
	check("looking steers you in the air", v.x < -9.0 and v.length() > 19.0, p.velocity)
	await place(Vector3(32, 90, 20), 0.0, 0.0, Vector3(0, 0, -25))
	var before: float = p.velocity.x
	Input.action_press("hand_l")
	await wait(0.02)
	main.cam.yaw = 1.2
	await wait(0.8)
	check("aiming doesn't steer you", absf(p.velocity.x - before) < 0.3 and p.aim[0], [before, p.velocity])
	Input.action_press("hand_r")
	await wait(0.05)
	await press(key(KEY_ESCAPE))
	var stopped: bool = not p.aiming()
	await press(key(KEY_ESCAPE))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("pausing cancels aiming", stopped)

func _crash_checks() -> void:
	p.mortal = true
	main.cam.first_person = true
	var ends := []
	var hurts := []
	p.crashed.connect(func(v, w): ends.append([snappedf(v, 0.1), w]))
	p.hurt.connect(func(d): hurts.append(snappedf(d, 0.01)))
	await place(Vector3(32, 8, 20))
	await seen(p.GROUND, 3.0)
	check("a small drop is harmless", ends.is_empty() and hurts.is_empty() and p.damage == 0.0)
	await place(Vector3(32, 19, 20))
	await seen(p.GROUND, 3.0)
	check("a big drop injures", ends.is_empty() and hurts.size() == 1, hurts)
	for i in 1500: await get_tree().physics_frame
	check("injuries heal", p.damage == 0.0, p.damage)
	hurts.clear()
	var left := wall(-1, 40, 16)
	await place(Vector3(left.x + 3, 40, 16), 0.0, 0.0, Vector3(-9, 0, -42))
	await wait(0.6)
	check("skimming a wall at 155 km/h is safe", ends.is_empty() and hurts.is_empty(), p.velocity.length())
	await place(Vector3(32, 30, 0), PI / 2, 0.3)
	await tap("zip")
	await wait(1.2)
	check("zipping to a wall is safe", ends.is_empty() and hurts.is_empty())
	await place(Vector3(32, 40, 0), PI / 2, 0.0, Vector3(-42, 0, 0))
	await wait(0.6)
	check("flying straight into a wall ends the run", p.state == p.DEAD and ends.size() == 1 and ends[0][1], ends)
	await snap("8crash")
	await wait(3.0)
	await snap("9over")
	check("shows the result", main.run._box.visible, main.run._title.text)
	await press(key(KEY_SPACE))
	await wait(1.5)
	check("jump starts a new run", p.state == p.GROUND and p.damage == 0.0 and p.global_position.y > 60 and not main.run._box.visible, p.global_position)
	await place(Vector3(32, 55, 20))
	await wait(3.0)
	check("a fall from height ends the run", p.state == p.DEAD and ends.size() == 2 and not ends[-1][1], ends)
	await press(key(KEY_R))
	await wait(0.5)
	check("restart works after a crash", p.state != p.DEAD and is_equal_approx(Engine.time_scale, 1.0))
	p.mortal = false
	await place(Vector3(32, 55, 20))
	await wait(3.0)
	check("turning crashes off works", p.state == p.GROUND and ends.size() == 2)
	if FileAccess.file_exists(main.run.path): DirAccess.remove_absolute(ProjectSettings.globalize_path(main.run.path))

func _city_checks() -> void:
	var c = main.city
	var worst := 0.0
	var tight := INF
	var turn := 0.0
	for i in 4000:
		var g := Vector2(randf_range(-6000, 6000), randf_range(-6000, 6000))
		var w: Vector2 = c.to_world(g)
		worst = maxf(worst, c.to_grid(w).distance_to(g))
		var j: Vector4 = c.jacobian(w)
		tight = minf(tight, j.x * j.w - j.y * j.z)
		turn = maxf(turn, absf(rad_to_deg(atan2(j.y, j.x))))
	check("street plan bends without folding", worst < 0.05 and tight > 0.15, "error %.4f m, tightest %.2f, streets turn up to %d degrees" % [worst, tight, turn])
	# Every street must be open at ground level.
	var blocked := 0
	var q := PhysicsPointQueryParameters3D.new()
	for a in range(-6, 6):
		for b in range(-380, 380, 4):
			for g in [Vector2(a * 64 + 32, b), Vector2(b, a * 64 + 32)]:
				var w: Vector2 = c.to_world(g)
				q.position = Vector3(w.x, 8, w.y)
				if not p.get_world_3d().direct_space_state.intersect_point(q, 1).is_empty(): blocked += 1
	check("no building blocks a road", blocked == 0, blocked)

func press(e: InputEvent) -> void:
	e.pressed = true
	Input.parse_input_event(e)
	await wait(0.05)
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.05)

func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	return e

func _menu_checks() -> void:
	var m = main.menu
	var row := func(k): return m._rows.filter(func(r): return r.key == k)[0]
	await press(key(KEY_ESCAPE))
	check("Esc pauses and opens settings", m.visible and get_tree().paused)
	var tabs: TabContainer = m._root.find_children("*", "TabContainer", true, false)[0]
	for i in tabs.get_tab_count():
		tabs.current_tab = i
		await wait(0.05)
		await snap("7menu%d" % i)
	var bad := []
	for r in m._rows:
		var was = r.obj.get(r.key)
		if r.control is HSlider: r.control.value = r.control.min_value if r.control.value == r.control.max_value else r.control.max_value
		elif r.control is OptionButton: r.control.item_selected.emit(0)
		else: r.control.button_pressed = not r.control.button_pressed
		if r.obj.get(r.key) == was: bad.append(r.key)
	check("every setting changes the game", bad.is_empty(), "%d settings %s" % [m._rows.size(), bad])
	m._listen("zip")
	await press(key(KEY_F))
	check("rebinds a key", m.key_name("zip") == "F", m.key_name("zip"))
	m._listen("jump")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	await press(click)
	check("a taken key is swapped", m.key_name("jump") == "Left mouse" and m.key_name("hand_l") == "Space", [m.key_name("jump"), m.key_name("hand_l")])
	await press(key(KEY_ESCAPE))
	check("Esc resumes", not m.visible and not get_tree().paused)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Forget everything, then load the file back.
	m.reset()
	var fresh: bool = p.max_line == 130.0 and m.key_name("zip") == "E" and m.key_name("hand_l") == "Left mouse"
	check("reset restores the originals", fresh, [p.max_line, m.key_name("zip"), m.key_name("hand_l")])
	m._load()
	check("settings survive a restart", p.max_line == 250.0 and m.key_name("zip") == "F" and m.key_name("hand_l") == "Space", [p.max_line, m.key_name("zip")])
	m.reset()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.path))
	# Find somewhere along the street with a clear view of a wall that far off.
	var spot := Vector3.ZERO
	var far := Vector3.ZERO
	for z in range(20, -40, -6):
		for y in [30.0, 40.0]:
			for i in range(-25, 26):
				for e in [8.0, 11.0, 14.0, 17.0, 20.0]:
					var eye := Vector3(32, y + 0.7, z)
					var d := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(e)).rotated(Vector3.UP, deg_to_rad(i))
					var h: Dictionary = p._ray(eye, eye + d * 122.0)
					if far == Vector3.ZERO and not h.is_empty() and absf(h.normal.y) < 0.3 and h.position.distance_to(eye) > 105.0:
						spot = Vector3(32, y, z)
						far = h.position
	await place(spot)
	check("reaches a wall over 100 m away", far != Vector3.ZERO and await fire("hand_r", far) and p.line_len > 95.0, [p.line_len, p.anchor, p.max_line])
	main.cam.yaw = 0.0
	var low := INF
	for i in 360:
		await get_tree().physics_frame
		low = minf(low, p.global_position.y)
	check("a long line still clears the street", low > 1.5, low)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	p = main.player
	await wait(1.0)
	_city_checks()
	p.mortal = false          # movement first, crashes afterwards
	check("spawn stands on the catwalk", p.state == p.GROUND and p.global_position.y > 60, p.global_position)
	await place(Vector3(32, 1.2, 20))
	await wait(0.5)
	Input.action_press("forward")
	await wait(1.0)
	await snap("1run")
	main.cam.pitch = -1.3
	await wait(0.1)
	await snap("2down")
	main.cam.pitch = 0.0
	check("runs", p.state == p.GROUND and absf(p.velocity.length() - p.run_speed) < 1.0, p.velocity)
	await tap("jump")
	await wait(0.1)
	check("jumps", p.state == p.AIR and p.global_position.y > 1.5, p.global_position.y)
	check("lands", await seen(p.GROUND, 2.0))
	await place(Vector3(32, 1.2, 20))
	await wait(0.4)
	Input.action_press("forward")
	var mark := wall(1, 45, -6)
	check("swings from the street", await fire("hand_r", mark))
	check("line lands where you aimed", p.anchor.distance_to(mark) < 1.5, [p.anchor, mark])
	main.cam.yaw = 0.0
	main.cam.pitch = 0.0
	var low := INF
	var top := 0.0
	await wait(0.4)
	for i in 240:
		await get_tree().physics_frame
		low = minf(low, p.global_position.y)
		top = maxf(top, p.global_position.y)
	check("street swing clears the ground and climbs", low > 1.0 and top > 8.0, [low, top])
	# Straight-down fall must become forward speed, not a dead stop.
	await place(Vector3(32, 48, 20), 0.0, 0.0, Vector3(0, -35, 0))
	Input.action_press("forward")
	await fire("hand_l", wall(-1, 68, -8))
	main.cam.yaw = 0.0
	await wait(0.7)
	check("a fall turns into forward speed", Vector2(p.velocity.x, p.velocity.z).length() > 22.0, p.velocity)
	await tap("jump")
	check("leaps off the line", p.state == p.AIR, p.velocity)
	# No input held past the top: a real pendulum comes back.
	await place(Vector3(32, 30, 20), 0.0, 0.0, Vector3(0, 0, -15))
	await fire("hand_r", Vector3(32, 59.6, 0))     # the catwalk: open air all round
	var back := false
	for i in 900:
		await get_tree().physics_frame
		if p.velocity.z > 4.0: back = true
	check("hanging on swings back, stays finite", back and p.velocity.is_finite(), p.velocity)
	# Aim at open sky: slow time, then a miss.
	await place(Vector3(32, 50, 20), 0.0, 1.3)
	var misses := []
	p.missed.connect(func(s, _e): misses.append(s))
	Input.action_press("hand_l")
	await wait(0.07)
	var slowed := Engine.time_scale
	check("time slows while aiming", slowed < 0.3, slowed)
	await wait(1.0)
	check("slow motion runs out, and it never fires by itself", misses.is_empty() and is_equal_approx(Engine.time_scale, 1.0) and p.aim[0], Engine.time_scale)
	Input.action_release("hand_l")
	await wait(0.05)
	check("letting go at the sky misses", misses == [-1] and p.state == p.AIR, misses)
	check("a miss only holds up that hand", p.aim_lock[0] > 0.0 and p.aim_lock[1] <= 0.0, p.aim_lock)
	await _hand_checks(misses)
	await place(Vector3(32, 40, 20), 0.3, 0.5)
	Input.action_press("hand_l")
	await wait(0.25)
	await snap("0aim")
	# Hand over hand: the second line takes over from the first.
	await place(Vector3(32, 40, 20), 0.0, 0.0, Vector3(0, 0, -20))
	var one := await fire("hand_l", wall(-1, 62, -8))
	var two := await fire("hand_r", wall(1, 62, -14))
	await wait(0.1)
	check("swaps hands mid-swing", one and two and p.state == p.SWING and p.line_side == 1)
	# Zip at the wall of block 0 (face at x = 20).
	await place(Vector3(32, 30, 0), PI / 2, 0.3)
	await tap("zip")
	check("zips", p.state == p.ZIP)
	await snap("3zip")
	check("zip ends in a launch", await seen(p.AIR, 3.0) and p.velocity.y > 5.0, p.velocity)
	# Into a wall at an angle.
	await place(Vector3(24, 40, 18), 0.6, 0.0, Vector3(-12, 0, -18))
	Input.action_press("forward")
	check("runs on walls", await seen(p.WALL, 1.5), p.global_position)
	await wait(0.2)
	await snap("4wall")
	await tap("jump")
	check("jumps off walls", p.state == p.AIR and p.velocity.x > 3.0, p.velocity)
	# Very fast square hit must not go through.
	await place(Vector3(30, 40, 0), 0.0, 0.0, Vector3(-90, 0, 0))
	await wait(0.3)
	check("never passes through walls", p.global_position.x > wall(-1, 40, 0).x, [p.global_position.x, wall(-1, 40, 0).x])
	await place(Vector3(32, 50, 20))
	Input.action_press("dive")
	await wait(0.8)
	var dv: float = -p.velocity.y
	check("dive falls fast", dv > 24.0, dv)
	await place(Vector3(32, 40, 20))
	var hits := []
	p.landed.connect(func(i): hits.append(i))
	await seen(p.GROUND, 4.0)
	await wait(0.08)
	await snap("5land")
	check("a long fall lands hard", hits.size() > 0 and hits[0] > 20.0, hits)
	main.cam.first_person = false
	await wait(0.3)
	await snap("6chase")
	check("chase view still works", main.cam.global_position.distance_to(p.global_position) > 2.0)
	await tap("restart")
	await _crash_checks()
	if "--menu" in OS.get_cmdline_user_args(): await _menu_checks()
	print("%d failures" % fails)
	get_tree().quit(fails)
