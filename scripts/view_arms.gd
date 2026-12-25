extends Node3D
## The arms you see in first person. Posed in view space with two-bone IK,
## with gloved hands whose fingers open and close.

const UPPER := 0.34
const FORE := 0.32

var player: CharacterBody3D
var cam: Camera3D
var hero: Node3D
var _arms := []
var _t := 0.0
var _crouch := 0.0

func _mat(c: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _cap(parent: Node3D, r: float, h: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	mi.mesh = c
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _tube(parent: Node3D, top: float, bottom: float, h: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	mi.mesh = c
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _ready() -> void:
	top_level = true
	var sleeve := _mat(Color("24505a"))
	var glove := _mat(Color("4a3428"), 0.7)
	var pad := _mat(Color("f0e2c4"))
	var steel := _mat(Color("39434d"), 0.35)
	steel.metallic = 0.7
	var glow := _mat(Color("ffd27a"))
	glow.emission_enabled = true
	glow.emission = Color("ffb23e")
	glow.emission_energy_multiplier = 1.6
	player.landed.connect(func(i): _crouch = clampf((i - 9.0) / 20.0, 0.0, 1.0))
	for side in [-1, 1]:
		var a := { side = side, pos = Vector3(0.3 * side, -0.4, -0.4), grip = 0.3, fingers = [] }
		a.upper = _tube(self, 0.043, 0.05, UPPER, sleeve)
		a.elbow = _cap(self, 0.044, 0.09, sleeve)
		a.fore = Node3D.new()
		add_child(a.fore)
		_tube(a.fore, 0.032, 0.043, FORE, sleeve)
		# The reel: a small winch strapped to the back of the forearm.
		var cuff := _tube(a.fore, 0.038, 0.041, 0.085, pad)
		cuff.position.y = 0.1
		var reel := _tube(a.fore, 0.026, 0.026, 0.05, steel)
		reel.position = Vector3(0, 0.08, 0.05)
		reel.rotation.z = PI / 2
		var ring := _tube(a.fore, 0.017, 0.017, 0.054, glow)
		ring.position = reel.position
		ring.rotation.z = PI / 2
		# Hand: +Y runs to the fingertips, the palm faces -Z.
		a.hand = Node3D.new()
		add_child(a.hand)
		var palm := _cap(a.hand, 0.034, 0.1, glove)
		palm.position.y = 0.045
		palm.scale = Vector3(1.25, 1.0, 0.62)
		for i in 5:
			var thumb := i == 4
			var root := Node3D.new()
			root.position = Vector3(-0.036 * side, 0.03, -0.008) if thumb else Vector3((i - 1.5) * 0.021, 0.088 - absf(i - 1.3) * 0.004, 0)
			a.hand.add_child(root)
			var l1 := 0.036 if thumb else 0.038
			var s1 := _cap(root, 0.0115, l1 + 0.016, glove)
			s1.position.y = l1 * 0.5
			var mid := Node3D.new()
			mid.position.y = l1
			root.add_child(mid)
			var s2 := _cap(mid, 0.0105, 0.05, glove)
			s2.position.y = 0.017
			a.fingers.append([root, mid, thumb])
		_arms.append(a)

func hand_pos(side: int) -> Vector3:
	var a: Dictionary = _arms[1 if side > 0 else 0]
	return a.hand.global_transform * Vector3(0, 0.07, -0.03)

func _aim(y: Vector3, back: Vector3) -> Basis:
	var x := y.cross(back).normalized()
	return Basis(x, y, x.cross(y))

func _process(dt: float) -> void:
	visible = cam.first_person
	if not visible: return
	_t += dt
	_crouch = move_toward(_crouch, 0.0, dt * 2.2)
	global_transform = cam.global_transform
	var inv := cam.global_transform.basis.inverse()
	var v: Vector3 = player.velocity
	var rush := clampf(v.length() / 45.0, 0.0, 1.0)
	for a in _arms:
		var s: int = a.side
		var goal := Vector3(0.34 * s, -0.42, -0.36)
		var grip := 0.35
		var rate := 11.0
		match player.state:
			player.GROUND:
				var run := clampf(v.length() / 9.0, 0.0, 1.0)
				var sw: float = sin(hero.phase) * s
				goal = Vector3((0.27 - 0.06 * maxf(sw, 0.0) * run) * s, -0.4 + sw * 0.13 * run, -0.36 - sw * 0.17 * run)
				if run < 0.1: goal.y = -0.6
				grip = 0.75
				rate = 22.0
			player.SWING:
				if s == player.line_side:
					goal = _reach(a, inv * (player.anchor - cam.global_position).normalized())
					grip = 1.0 if player.line_time > 0.09 else 0.1
					rate = 24.0
				else:
					# The free arm drags on the way down and swings through on the way up.
					var k := smoothstep(-0.9, 0.9, player.swing_angle())
					goal = Vector3(0.46 * s, -0.4, -0.2).lerp(Vector3(0.33 * s, -0.24, -0.46), k)
					grip = 0.25
					rate = 6.0
			player.ZIP:
				goal = _reach(a, inv * (player.zip_point - cam.global_position).normalized())
				grip = 1.0
				rate = 24.0
			player.WALL:
				var side_wall: float = (inv * player.wall_normal).x
				var sw: float = sin(hero.phase) * s
				goal = Vector3(0.3 * s, -0.33 + sw * 0.14, -0.4 - sw * 0.1)
				if side_wall * s < -0.4: goal = Vector3(0.42 * s, -0.12 + sw * 0.06, -0.42)
				grip = 0.1
				rate = 14.0
			_:
				if player.dive:
					goal = Vector3(0.4 * s, -0.48, -0.22)
					grip = 0.6
				else:
					var fall := clampf(-v.y / 28.0, 0.0, 1.0)
					goal = Vector3((0.36 + fall * 0.12) * s, -0.34 + fall * 0.14, -0.44)
					grip = 0.12
					rate = 7.0
		if player.aim_side == s:
			# Aim in real time even while the world is slow.
			goal = Vector3(0.2 * s, -0.14, -0.62)
			grip = 0.0
			rate = 20.0 / Engine.time_scale
		if _crouch > 0.05: goal = goal.lerp(Vector3(0.24 * s, -0.42, -0.48), _crouch)
		goal += Vector3(sin(_t * 23.0 + s), sin(_t * 29.0 + s * 2.0), 0) * 0.005 * rush
		goal += Vector3(cam.look_sway.x, -cam.look_sway.y, 0) * 0.22
		a.pos = a.pos.lerp(goal, 1.0 - exp(-rate * dt))
		a.grip = lerpf(a.grip, grip, 1.0 - exp(-20.0 * dt))
		_solve(a)

func _shoulder(s: int) -> Vector3:
	return Vector3(0.23 * s, -0.34, 0.0)

## Point the arm down the line, but keep the hand where you can see it.
func _reach(a: Dictionary, dir: Vector3) -> Vector3:
	var p := _shoulder(a.side) + dir * 0.62
	return Vector3(clampf(p.x, -0.4, 0.4), clampf(p.y, -0.3, 0.17), clampf(p.z, -0.6, -0.45))

func _solve(a: Dictionary) -> void:
	var root := _shoulder(a.side)
	var to: Vector3 = a.pos - root
	var d := clampf(to.length(), 0.1, UPPER + FORE - 0.004)
	var dir := to.normalized()
	var x := (UPPER * UPPER - FORE * FORE + d * d) / (2.0 * d)
	var pole := Vector3(0.6 * a.side, -1.0, 0.1)
	var perp := (pole - dir * pole.dot(dir)).normalized()
	var elbow := root + dir * x + perp * sqrt(maxf(0.0, UPPER * UPPER - x * x))
	var wrist := root + dir * d
	var up_dir := (elbow - root).normalized()
	var fore := (wrist - elbow).normalized()
	a.upper.transform = Transform3D(_aim(up_dir, Vector3.BACK), (root + elbow) * 0.5)
	a.elbow.position = elbow
	var back := Vector3(0.35 * a.side, 0.75, 0.5)
	a.fore.transform = Transform3D(_aim(fore, back), (elbow + wrist) * 0.5)
	a.hand.transform = Transform3D(_aim(fore, back), wrist)
	for f in a.fingers:
		if f[2]:
			f[0].rotation = Vector3(-0.5 - a.grip * 0.5, 0, (0.9 - a.grip * 0.5) * a.side)
			f[1].rotation.x = -a.grip * 0.9
		else:
			f[0].rotation = Vector3(-0.1 - a.grip * 1.35, 0, 0)
			f[1].rotation.x = -0.15 - a.grip * 1.5
