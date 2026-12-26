extends "res://tests/moves.gd"
## Checks the body, loose things, slingshot, lamp posts and deliveries. Run with:
##   godot --headless --path . --fixed-fps 60 -- --things [--poses=DIR]
## --poses saves each pose as JSON for tools/view_pose.py to draw without a window.
const Props := preload("res://scripts/props.gd")
var props: Node3D
var body: Node3D

func pose(n: String) -> void:
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--poses="): continue
		await get_tree().process_frame
		await get_tree().process_frame
		var flat := func(t: Transform3D) -> Array:
			var o := []
			for v in [t.basis.x, t.basis.y, t.basis.z, t.origin]: o.append_array([v.x, v.y, v.z])
			return o
		var d := { fp = main.cam.first_person, cam = flat.call(main.cam.global_transform), fov = main.cam.fov, bones = {}, items = [], lines = [] }
		for i in body._skel.get_bone_count(): d.bones[body._skel.get_bone_name(i)] = flat.call(body._skel.get_bone_global_pose(i))
		for i in 2:
			if props.held[i] != null: d.items.append([flat.call(props.held[i].look.global_transform), props._kinds[props.held[i].kind][3].x, props._kinds[props.held[i].kind][3].y, props._kinds[props.held[i].kind][3].z])
		if p.state == p.SWING:
			var h: Vector3 = body.hand_pos(p.line_side)
			d.lines.append([h.x, h.y, h.z, p.anchor.x, p.anchor.y, p.anchor.z])
		var f := FileAccess.open("%s/%s.json" % [a.substr(8), n], FileAccess.WRITE)
		f.store_string(JSON.stringify(d))

## Put one thing in front of the player and look at it.
func thing(kind: String, at: Vector3) -> RigidBody3D:
	var it: RigidBody3D = props.make(kind, at)
	it.gravity_scale = 0.0
	_look_at(at)
	await wait(0.05)
	_look_at(it.global_position)
	await wait(0.05)
	return it

func flat_start(pos: Vector3, v := Vector3.ZERO) -> void:
	for i in 2: props.let_go(i)
	for it in props.items.duplicate(): props.remove(it)
	await place(pos, 0.0, 0.0, v)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	p = main.player
	props = main.props
	body = main.body
	p.mortal = false
	await wait(1.0)
	check("blocks fill with loose things", props.items.size() > 60, props.items.size())
	var kinds := {}
	for it in props.items: kinds[it.kind] = true
	check("of many kinds", kinds.size() >= 8, kinds.keys())
	var moved := 0
	var spots := {}
	for it in props.items: spots[it] = it.global_position
	await wait(1.0)
	for it in spots:
		if is_instance_valid(it) and it.global_position.distance_to(spots[it]) > 0.4: moved += 1
	check("they rest where they are put", moved <= 3, moved)
	props.active = false
	await _body_checks()
	await _prop_checks()
	await _sling_checks()
	await _job_checks()
	print("%d failures" % fails)
	get_tree().quit(fails)

func _bone_at(n: String) -> Vector3: return body._pose[n].origin

func _body_checks() -> void:
	await flat_start(Vector3(32, 1.2, 20))
	await wait(0.5)
	main.cam.pitch = -1.2
	await wait(0.4)
	await pose("stand_down")
	check("feet reach the ground", absf(_bone_at("foot_l").y - 0.1) < 0.09 and absf(_bone_at("foot_r").y - 0.1) < 0.09, [_bone_at("foot_l").y, _bone_at("foot_r").y])
	check("the neck stays under the eyes", _bone_at("neck").distance_to(main.cam.global_position) < 0.3, _bone_at("neck").distance_to(main.cam.global_position))
	main.cam.first_person = false
	main.cam.pitch = -0.1
	await wait(0.3)
	await pose("stand_chase")
	Input.action_press("forward")
	await wait(0.62)
	await pose("run_chase")
	main.cam.first_person = true
	main.cam.pitch = -0.5
	await wait(0.3)
	await pose("run_fp")
	await flat_start(Vector3(32, 40, 20), Vector3(0, 0, -20))
	Input.action_press("hand_l")
	_look_at(wall(-1, 58, -4))
	await wait(0.3)
	await pose("aim_fp")
	Input.action_release("hand_l")
	await wait(0.3)
	await pose("swing_fp")
	check("the hand points down the line", (body.hand_pos(-1) - _bone_at("upper_l")).normalized().dot((p.anchor - _bone_at("upper_l")).normalized()) > 0.6)
	main.cam.yaw = 0.0
	main.cam.pitch = -0.9
	await wait(0.2)
	await pose("swing_down")
	main.cam.first_person = false
	main.cam.pitch = 0.0
	await wait(0.3)
	await pose("swing_chase")
	main.cam.first_person = true
	var longest := 0.0
	for k in ["l", "r"]: longest = maxf(longest, _bone_at("hand_" + k).distance_to(_bone_at("upper_" + k)))
	check("arms keep their length", longest < 0.58, longest)

func _prop_checks() -> void:
	await flat_start(Vector3(32, 1.2, 20))
	await wait(0.3)
	var it := await thing("crate", Vector3(32.3, 1.4, 11))
	check("the crosshair finds it", props.aimed == it)
	await tap("hand_r")
	await wait(0.1)
	check("the line takes it, not a wall", props.held[1] == it and p.state == p.GROUND)
	await wait(1.2)
	check("it flies into the hand", props.carrying(1) and it.global_position.distance_to(p.global_position) < 1.7, it.global_position.distance_to(p.global_position))
	main.cam.pitch = -0.1
	main.cam.yaw = 0.0
	await wait(0.4)
	await pose("carry_fp")
	Input.action_press("hand_r")
	await wait(0.4)
	await pose("windup_fp")
	Input.action_release("hand_r")
	await wait(0.05)
	check("letting go throws it", props.held[1] == null and it.linear_velocity.z < -10.0, it.linear_velocity)
	it = await thing("bottle", p.global_position + Vector3(0, 0.4, -1.8))
	await tap("hand_l")
	await wait(0.4)
	check("grabs with the left as well", props.carrying(0))
	var b2 := await thing("ball", p.global_position + Vector3(0.2, 0.5, -1.8))
	await tap("hand_r")
	await wait(0.4)
	check("one in each hand", props.held[0] == it and props.held[1] == b2)
	await tap("hand_l")
	await wait(0.05)
	check("a tap drops only that one", props.held[0] == null and props.held[1] == b2 and it.linear_velocity.length() < 5.0, it.linear_velocity)
	# Heavy: one hand tows, two lift.
	await flat_start(Vector3(32, 1.2, 20))
	await wait(0.3)
	var bin := await thing("bin", Vector3(32, 0.6, 14))
	await tap("hand_r")
	await wait(0.5)
	check("one hand can't lift a bin", props.held[1] == bin and not props.carrying(1))
	_look_at(bin.global_position)
	await wait(0.03)
	await tap("hand_l")
	await wait(1.4)
	check("two hands can", props.carrying(0) and props.carrying(1), [props.held, props.line])
	check("carrying it slows you", p._load() > 30.0, p._load())
	main.cam.yaw = 0.0
	main.cam.pitch = -0.1
	await wait(0.3)
	await pose("bin_fp")
	Input.action_press("hand_r")
	await wait(0.5)
	Input.action_release("hand_r")
	await wait(0.05)
	check("and throw it with either", props.held == [null, null] and bin.linear_velocity.z < -8.0, bin.linear_velocity)
	await flat_start(Vector3(32, 1.2, 20))
	var car: RigidBody3D = props.make("car", Vector3(32, 0.72, 5))
	await wait(0.5)
	_look_at(car.global_position)
	await wait(0.05)
	var was := car.global_position
	await tap("hand_r")
	await wait(1.5)
	check("a car only gives a little", props.held[1] == car and not props.carrying(1) and car.global_position.distance_to(was) < 4.0 and p.velocity.is_finite(), car.global_position.distance_to(was))
	# The point of it all: swing on one hand, grab and throw with the other.
	await flat_start(Vector3(32, 40, 20), Vector3(0, 0, -20))
	await fire("hand_l", wall(-1, 62, -8))
	main.cam.yaw = 0.0
	main.cam.pitch = 0.0
	it = props.make("crate", p.global_position + Vector3(1, 0, -9))
	it.linear_velocity = p.velocity
	it.gravity_scale = 0.0
	for i in 6:
		_look_at(it.global_position)
		await get_tree().physics_frame
	Input.action_press("hand_r")
	for i in 20:
		_look_at(it.global_position)
		await get_tree().physics_frame
	Input.action_release("hand_r")
	await wait(0.6)
	check("grabs mid-swing without losing the line", p.state == p.SWING and p.line_side == -1 and props.held[1] == it, [p.state, props.held])
	await pose("swing_carry_fp")
	Input.action_press("hand_r")
	await wait(0.4)
	Input.action_release("hand_r")
	await wait(0.03)
	check("throws mid-swing and swings on", p.state == p.SWING and props.held[1] == null and it.linear_velocity.distance_to(p.velocity) > 8.0, [p.state, it.linear_velocity])
	# Breaking.
	await flat_start(Vector3(32, 1.2, 20))
	var smashed := []
	props.broke.connect(func(x): smashed.append(x.kind))
	var b := props.make("bottle", Vector3(32, 3, 10)) as RigidBody3D
	b.linear_velocity = Vector3(-25, 0, 0)
	await wait(1.0)
	check("bottles smash", smashed == ["bottle"], smashed)

func _sling_checks() -> void:
	await flat_start(Vector3(32, 40, 20), Vector3(0, 0, -12))
	# Aim one hand, then the other, and let both go together.
	_look_at(wall(-1, 52, 8))
	await wait(0.05)
	Input.action_press("hand_l")
	Input.action_press("hand_r")
	await wait(0.05)
	Input.action_release("hand_l")
	await wait(0.02)
	_look_at(wall(1, 52, 8))
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("hand_r")
	await wait(0.05)
	check("two quick lines make a slingshot", p.state == p.SLING, p.state)
	main.cam.yaw = 0.0
	main.cam.pitch = 0.35
	await wait(0.6)
	var rest: Vector3 = p.global_position
	Input.action_press("back")
	await wait(1.4)
	check("back pulls you back", p.sling_pull > 0.95 and p.global_position.z > rest.z + 4.0, [p.sling_pull, rest, p.global_position])
	await pose("sling_fp")
	Input.action_release("back")
	await wait(0.05)
	check("letting go launches you", p.state == p.AIR and p.velocity.length() > 45.0 and p.velocity.z < -30.0, p.velocity)
	await flat_start(Vector3(32, 9, 20), Vector3(0, 0, -8))
	var c = main.city
	var hit := {}
	for i in range(-60, 61):
		for e in range(-25, 5, 1):
			var d := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(e)).rotated(Vector3.UP, deg_to_rad(i))
			var h: Dictionary = p._ray(main.cam.global_position, main.cam.global_position + d * 60.0, 1 | 16)
			if hit.is_empty() and not h.is_empty() and h.collider.collision_layer == 16 and h.position.y > 6.0: hit = h
	check("a lamp post is in sight", not hit.is_empty())
	if not hit.is_empty(): check("lamp posts hold your line", await fire("hand_r", hit.position - hit.normal * 0.1) and p._on_lamp, p.anchor)

func _job_checks() -> void:
	var c = main.courier
	await flat_start(Vector3(32, 40, 20))
	var pays := []
	var losses := []
	c.paid.connect(func(n, note): pays.append([n, note]))
	c.lost.connect(func(w): losses.append(w))
	c.enabled = true
	for i in 1200:
		await get_tree().physics_frame
		if c.kind != "": break
	check("a job turns up", c.kind != "" and is_instance_valid(c.parcel), c.text())
	if c.kind == "": return
	p.respawn(c.parcel.global_position + Vector3(0, 1.2, 4))
	await wait(0.3)
	_look_at(c.parcel.global_position)
	await wait(0.06)
	await tap("hand_r")
	await wait(0.6)
	check("picking it up names a balcony", c.picked and is_instance_valid(c._pad), [c.text(), c.goal])
	if not c.picked: return
	var g: Vector3 = c.goal
	c._from = g + Vector3(0, 0, 30)
	props.let_go(1)
	c.parcel.global_position = g + Vector3.UP * 0.5
	c.parcel.linear_velocity = Vector3.ZERO
	p.respawn(g + Vector3(0, 40, 0))
	await wait(1.0)
	check("landing it there pays", pays.size() == 1 and pays[0][0] >= 60 and c.earned == pays[0][0], [pays, losses])
	# Jobs must be possible wherever you are in the city.
	var offers := 0
	var homes := 0
	for n in 12:
		c.clear()
		var w: Vector2 = main.city.to_world(Vector2(32 + 64 * randi_range(-20, 20), 64 * randi_range(-20, 20)))
		p.respawn(Vector3(w.x, 150, w.y))
		for i in 330:
			await get_tree().physics_frame
			p.global_position = Vector3(w.x, 150, w.y)
			p.velocity = Vector3.ZERO
			if main.city._queue.is_empty() and i > 5: break
		for i in 40:
			if c.kind != "" or c.offer(): break
		if c.kind != "": offers += 1
		for i in 5:
			if c._find_balcony():
				homes += 1
				break
	check("jobs work all over the city", offers >= 11 and homes >= 11, [offers, homes])
	c.enabled = false
