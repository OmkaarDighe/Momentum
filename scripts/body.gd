extends Node3D
## Wren's one body, seen from inside and out. hero.gd decides the pose, this puts
## the rigged model (assets/wren.glb, built by tools/make_wren.py) into it.
## In first person the neck hangs from the camera, the chest turns with your view
## and the hips follow your movement.

const UPPER := 0.30
const FORE := 0.27
const THIGH := 0.43
const SHIN := 0.396
const EYE := Vector3(0, 0.185, -0.11)      # from the base of the neck to the eyes

var player: CharacterBody3D
var cam: Camera3D
var hero: Node3D
var props: Node = null
var _skel: Skeleton3D
var _head: MeshInstance3D
var _ids := {}
var _rest := {}
var _axis := {}
var _pose := {}
var _hand := [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _view := [Vector3(-0.3, -0.4, -0.4), Vector3(0.3, -0.4, -0.4)]
var _grip := [0.3, 0.3]
var _crouch := 0.0
var _throw := [0.0, 0.0]
var _t := 0.0
var _chest := Basis.IDENTITY
var _hips := Basis.IDENTITY

func _ready() -> void:
	top_level = true
	var model: Node3D = load("res://assets/wren.glb").instantiate()
	add_child(model)
	_skel = model.find_children("*", "Skeleton3D", true, false)[0]
	for m in model.find_children("*", "MeshInstance3D", true, false):
		m.extra_cull_margin = 3.0
		if m.name.begins_with("Head"): _head = m
	for i in _skel.get_bone_count():
		var n := _skel.get_bone_name(i)
		_ids[n] = i
		_rest[n] = _skel.get_bone_global_rest(i)
		_axis[n] = _rest[n].basis.y.normalized()
	player.landed.connect(func(i): _crouch = clampf((i - 9.0) / 20.0, 0.0, 1.0))

func thrown(side: int) -> void: _throw[0 if side < 0 else 1] = 1.0

func hand_pos(side: int) -> Vector3:
	return _hand[0 if side < 0 else 1] * Vector3(0, 0.07, -0.03)

## Rotation taking a bone's rest direction and a reference direction to new ones.
func _turn(d0: Vector3, r0: Vector3, d1: Vector3, r1: Vector3) -> Basis:
	return _frame(d1, r1) * _frame(d0, r0).inverse()

func _frame(y: Vector3, ref: Vector3) -> Basis:
	y = y.normalized()
	var x := y.cross(ref)
	x = x.normalized() if x.length() > 0.001 else y.cross(Vector3(0.31, 0.47, 0.83)).normalized()
	return Basis(x, y, x.cross(y))

## Everything here is in world space, like the skeleton itself.
func _bone(n: String, rot: Basis, at: Vector3) -> void:
	_pose[n] = Transform3D(rot, at)
	_skel.set_bone_global_pose(_ids[n], Transform3D(rot * _rest[n].basis, at))

## Follow a parent rigidly from its rest pose.
func _carry(n: String, parent: String, extra := Basis.IDENTITY) -> void:
	var p: Transform3D = _pose[parent]
	_bone(n, p.basis * extra, p * (_rest[n].origin - _rest[parent].origin))

func _process(dt: float) -> void:
	_t += dt
	_crouch = move_toward(_crouch, 0.0, dt * 2.2)
	var fp: bool = cam.first_person
	_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if fp else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var at: Transform3D = hero.global_transform
	var up: Vector3 = at.basis.y
	var fwd: Vector3 = -at.basis.z
	var hips := at.basis
	var chest := at.basis
	var neck := at * Vector3(0, 0.53, 0)
	if fp:
		var look := cam.global_transform.basis
		var face := -look.z
		var flat := face - up * face.dot(up)
		var w := smoothstep(0.15, 0.5, flat.length())
		var ahead := (fwd * (1.0 - w) + flat.normalized() * w)
		ahead = (ahead - up * ahead.dot(up)).normalized()
		# Hips follow travel, but a spine only twists so far.
		var twist := clampf(ahead.signed_angle_to(fwd, up), -0.8, 0.8)
		chest = Basis(up.cross(-ahead), up, -ahead).orthonormalized()
		hips = chest.rotated(up, twist)
		# The head tips on the neck, so looking down swings the eyes forward and down.
		var tip := asin(clampf(-face.dot(up), -1.0, 1.0)) * 0.45
		neck = cam.global_position - chest * (Basis(Vector3.RIGHT, -tip) * EYE)
	_chest = _chest.slerp(chest, 1.0 - exp(-22.0 * dt)).orthonormalized() if fp else chest
	_hips = _hips.slerp(hips, 1.0 - exp(-10.0 * dt)).orthonormalized() if fp else hips
	var lower := _chest.slerp(_hips, 0.5).orthonormalized()
	# Spine, built down from the neck.
	var c_at := neck - _chest.y * 0.24
	var s_at := c_at - lower.y * 0.16
	var h_at := s_at - _hips.y * 0.13
	_bone("hips", _hips, h_at)
	_bone("spine", lower, s_at)
	_bone("chest", _chest, c_at)
	_bone("neck", _chest, neck)
	var head_b := cam.global_transform.basis if fp else _chest
	_bone("head", _chest.slerp(head_b.orthonormalized(), 0.8).orthonormalized(), neck + _chest * Vector3(0, 0.09, -0.01))
	for i in 2:
		var s := -1 if i == 0 else 1
		var k: String = "l" if i == 0 else "r"
		_leg(k, s)
		_arm(i, s, k, fp, dt)

func _leg(k: String, s: int) -> void:
	var root: Vector3 = _pose.hips * (_rest["thigh_" + k].origin - _rest.hips.origin)
	var off: Vector3 = hero.pose["foot" + k]
	var planted: bool = player.state == player.GROUND or player.state == player.WALL
	# On a surface feet go where the ground is, however the camera moves the hips.
	var base := Transform3D(_hips, player.render_pos) if planted else _pose.hips as Transform3D
	var to: Vector3 = base * (off + Vector3(0, 0.065, 0))
	var pole: Vector3 = _hips * Vector3(0.12 * s, 0.1, -1)
	var j := _bend(root, to, THIGH, SHIN, pole)
	var knee: Vector3 = j[0]
	var ankle: Vector3 = j[1]
	var f0 := Vector3.FORWARD
	var d1 := knee - root
	var d2 := ankle - knee
	var out := _hips * Vector3.RIGHT
	_bone("thigh_" + k, _turn(_axis["thigh_" + k], f0, d1, out.cross(d1) * -1.0), root)
	_bone("shin_" + k, _turn(_axis["shin_" + k], f0, d2, out.cross(d2) * -1.0), knee)
	# Toes point down in the air and lie flat on a surface.
	var shin: Basis = _pose["shin_" + k].basis
	_bone("foot_" + k, shin.slerp(_hips, 0.75).orthonormalized() if planted else shin * Basis(Vector3.RIGHT, -0.55), ankle)

func _bend(root: Vector3, to: Vector3, a: float, b: float, pole: Vector3) -> Array:
	var v := to - root
	var d := clampf(v.length(), absf(a - b) + 0.12, a + b - 0.003)
	var dir := v.normalized() if v.length() > 0.001 else Vector3.DOWN
	var x := (a * a - b * b + d * d) / (2.0 * d)
	var perp := pole - dir * pole.dot(dir)
	perp = perp.normalized() if perp.length() > 0.001 else dir.cross(Vector3.RIGHT).normalized()
	return [root + dir * x + perp * sqrt(maxf(0.0, a * a - x * x)), root + dir * d]

func _arm(i: int, s: int, k: String, fp: bool, dt: float) -> void:
	_throw[i] = move_toward(_throw[i], 0.0, dt * 4.5)
	var goal := _goal(i, s, dt)
	var world: Vector3 = cam.global_transform * _view[i] if fp else _pose.chest * (hero.pose["hand" + k] - Vector3(0, 0.29, 0))
	# The collarbone gives a little toward the hand.
	var sh0: Vector3 = _pose.chest * (_rest["shoulder_" + k].origin - _rest.chest.origin)
	var tip0: Vector3 = _pose.chest * (_rest["upper_" + k].origin - _rest.chest.origin)
	var pull := (world - tip0).limit_length(0.6) * 0.09
	var root := tip0 + pull
	var base: Basis = _chest
	_bone("shoulder_" + k, base * _turn(_axis["shoulder_" + k], Vector3.UP, base.inverse() * (root - sh0), Vector3.UP), sh0)
	var pole: Vector3 = _chest * Vector3(0.7 * s, -1.0, 0.35)
	var j := _bend(root, world, UPPER, FORE, pole)
	var elbow: Vector3 = j[0]
	var wrist: Vector3 = j[1]
	var d1 := elbow - root
	var d2 := wrist - elbow
	# At rest the palm faces the body; the thumb side is forward.
	var thumb := (_chest * Vector3(-0.75 * s, 0.75, -0.25)).normalized()
	if fp: thumb = (cam.global_transform.basis * Vector3(-0.8 * s, 0.6, 0.15)).normalized()
	_bone("upper_" + k, _turn(_axis["upper_" + k], Vector3.FORWARD, d1, thumb.slerp(_chest * Vector3(-0.3 * s, 0.3, -1).normalized(), 0.5)), root)
	_bone("fore_" + k, _turn(_axis["fore_" + k], Vector3.FORWARD, d2, thumb), elbow)
	var fore: Basis = _pose["fore_" + k].basis
	# A slight cock of the wrist; the free hand trails.
	var wrist_turn := Basis(fore.inverse() * _frame(d2, thumb).x, goal)
	_bone("hand_" + k, fore * wrist_turn, wrist)
	var grip: float = _grip[i]
	var hb: Basis = _pose["hand_" + k].basis
	var along: Vector3 = _axis["hand_" + k]
	# Curl about the axis across the palm. Positive closes toward the palm.
	var across := Vector3.FORWARD * float(s)
	for f in 5:
		var a := "f%da_%s" % [f, k]
		var b := "f%db_%s" % [f, k]
		if f == 4:
			_carry(a, "hand_" + k, Basis(along, -0.7 * grip * s) * Basis(across, 0.35 * grip))
			_carry(b, a, Basis(across, 0.8 * grip))
		else:
			# Relaxed fingers never lie perfectly parallel.
			var g := clampf(grip + (f - 1.5) * 0.05 * (1.0 - grip), 0.0, 1.0)
			_carry(a, "hand_" + k, Basis(across, 0.08 + g * 1.3))
			_carry(b, a, Basis(across, 0.12 + g * 1.55))
	# +Y along the fingers, -Z out of the palm: what lines and carried things use.
	var y := (hb * along).normalized()
	var palm := (hb * across.cross(along)).normalized()
	_hand[i] = Transform3D(Basis(y.cross(-palm), y, -palm).orthonormalized(), wrist)

## Where the hand wants to be in view space. Sets _view and _grip, returns wrist bend.
func _goal(i: int, s: int, dt: float) -> float:
	var inv := cam.global_transform.affine_inverse()
	var v: Vector3 = player.velocity
	var rush := clampf(v.length() / 45.0, 0.0, 1.0)
	var goal := Vector3(0.34 * s, -0.42, -0.34)
	var grip := 0.35
	var rate := 11.0
	var wrist := 0.0
	match player.state:
		player.GROUND:
			var run := clampf(v.length() / 9.0, 0.0, 1.0)
			var sw: float = sin(hero.phase) * s
			goal = Vector3((0.26 - 0.06 * maxf(sw, 0.0) * run) * s, -0.4 + sw * 0.12 * run, -0.32 - sw * 0.16 * run)
			if run < 0.1: goal = Vector3(0.27 * s, -0.68, -0.05)
			grip = 0.7 if run > 0.1 else 0.35
			rate = 22.0
		player.SWING, player.SLING:
			if player.state == player.SLING or s == player.line_side:
				var to: Vector3 = player.anchor if player.state == player.SWING or s == player.line_side else player.anchor2
				goal = _reach(inv.basis * (to - cam.global_position).normalized(), s)
				grip = 1.0 if player.line_time > 0.09 else 0.1
				rate = 24.0
			else:
				# The free arm drags on the way down and swings through on the way up.
				var k := smoothstep(-0.9, 0.9, player.swing_angle())
				goal = Vector3(0.46 * s, -0.42, -0.16).lerp(Vector3(0.33 * s, -0.24, -0.42), k)
				grip = 0.25
				rate = 6.0
		player.ZIP:
			goal = _reach(inv.basis * (player.zip_point - cam.global_position).normalized(), s)
			grip = 1.0
			rate = 24.0
		player.WALL:
			var side_wall: float = (inv.basis * player.wall_normal).x
			var sw: float = sin(hero.phase) * s
			goal = Vector3(0.3 * s, -0.33 + sw * 0.13, -0.36 - sw * 0.1)
			if side_wall * s < -0.4: goal = Vector3(0.42 * s, -0.12 + sw * 0.06, -0.34)
			grip = 0.1
			rate = 14.0
		_:
			if player.dive:
				goal = Vector3(0.4 * s, -0.5, -0.1)
				grip = 0.6
			else:
				var fall := clampf(-v.y / 28.0, 0.0, 1.0)
				goal = Vector3((0.36 + fall * 0.12) * s, -0.34 + fall * 0.14, -0.38)
				grip = 0.12
				rate = 7.0
	if player.aim[i]:
		# Reach for the crosshair, in real time even while the world is slow.
		goal = Vector3(0.17 * s, -0.12, -0.6)
		grip = 0.0
		wrist = 0.25
		rate = 20.0 / Engine.time_scale
	if props != null and props.held[i] != null:
		var item: RigidBody3D = props.held[i]
		goal = inv * props.grip_point(i)
		goal = Vector3(clampf(goal.x, -0.5, 0.5), clampf(goal.y, -0.45, 0.2), clampf(goal.z, -0.6, -0.2))
		grip = clampf(0.75 - item.span * 0.5, 0.2, 0.7)
		rate = 26.0
	elif _throw[i] > 0.0:
		goal = Vector3(0.1 * s, -0.1, -0.62)
		grip = 0.0
		rate = 30.0
	if _crouch > 0.05: goal = goal.lerp(Vector3(0.24 * s, -0.42, -0.44), _crouch)
	goal += Vector3(sin(_t * 23.0 + s), sin(_t * 29.0 + s * 2.0), 0) * 0.005 * rush
	goal += Vector3(cam.look_sway.x, -cam.look_sway.y, 0) * 0.2
	_view[i] = _view[i].lerp(goal, 1.0 - exp(-rate * dt))
	_grip[i] = lerpf(_grip[i], grip, 1.0 - exp(-20.0 * dt))
	return wrist

## Point the arm down the line, but keep the hand where you can see it.
func _reach(dir: Vector3, s: int) -> Vector3:
	var p := Vector3(0.19 * s, -0.27, 0.08) + dir * 0.62
	return Vector3(clampf(p.x, -0.4, 0.4), clampf(p.y, -0.3, 0.19), clampf(p.z, -0.55, -0.36))
