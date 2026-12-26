extends Node3D
## Wren, a rooftop courier: decides which way the body faces and where hands and
## feet go. body.gd puts the model into this pose. The scarf lives here too.

var player: CharacterBody3D
var scarf_mat: StandardMaterial3D
var pose := {}
var _basis := Basis.IDENTITY
var _flip := 0.0
var phase := 0.0
var first_person := true
var body: Node3D
var _scarf: MeshInstance3D
var _pts: Array[Vector3] = []
var _t := 0.0

func _ready() -> void:
	top_level = true
	scarf_mat = StandardMaterial3D.new()
	scarf_mat.albedo_color = Color("f28a2e")
	scarf_mat.roughness = 0.75
	scarf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for k in ["l", "r"]:
		pose["hand" + k] = Vector3.ZERO
		pose["foot" + k] = Vector3(0, -0.9, 0)
	_scarf = MeshInstance3D.new()
	_scarf.mesh = ImmediateMesh.new()
	_scarf.top_level = true
	add_child(_scarf)
	for i in 10: _pts.append(player.global_position)
	player.released.connect(func(q): if q > 0.6: _flip = TAU)

func body_up() -> Vector3:
	return _basis.y

func hand_pos(side: int) -> Vector3:
	return body.hand_pos(side)

func _process(dt: float) -> void:
	_t += dt
	_scarf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if first_person else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var v: Vector3 = player.velocity
	var speed := v.length()
	var fwd: Vector3 = player.heading()
	var up := Vector3.UP
	var hl := Vector3(-0.5, 0.15, -0.1)
	var hr := Vector3(0.5, 0.15, -0.1)
	var fl := Vector3(-0.14, -0.9, 0.1)
	var fr := Vector3(0.14, -0.95, -0.05)
	var rate := 9.0
	var line_hand := 0
	match player.state:
		player.GROUND:
			phase += speed * dt * 0.95
			var run := clampf(speed / 13.0, 0.0, 1.0)
			var sw := sin(phase)
			var cw := cos(phase)
			fl = Vector3(-0.12, -0.9 + maxf(0.0, cw) * 0.4 * run, -sw * 0.55 * run)
			fr = Vector3(0.12, -0.9 + maxf(0.0, -cw) * 0.4 * run, sw * 0.55 * run)
			hl = Vector3(-0.32, -0.05 + 0.15 * run, sw * 0.4 * run)
			hr = Vector3(0.32, -0.05 + 0.15 * run, -sw * 0.4 * run)
			up = (Vector3.UP + fwd * 0.25 * run).normalized()
			rate = 18.0
		player.SWING:
			var line: Vector3 = (player.anchor - player.render_pos).normalized()
			up = (line + Vector3.UP * 0.25).normalized()
			line_hand = player.line_side
			# Reaching across, the chest turns after the arm.
			var over := Vector3(line.x, 0, line.z)
			fwd = (fwd + (over - fwd * over.dot(fwd)) * 1.2 * player.line_cross).normalized()
			var a := clampf(player.swing_angle() / 1.1, -1.0, 1.0)
			# Legs trail on the way down, punch through the bottom, tuck on the way up.
			var legs := Vector3(0, -0.92, 0.4).lerp(Vector3(0, -0.55, -0.6), smoothstep(-0.5, 0.7, a))
			fl = legs + Vector3(-0.13, 0.12, 0.12)
			fr = legs + Vector3(0.13, 0, 0)
			var free := Vector3(0.45 * -line_hand, 0.0, 0.45).lerp(Vector3(0.4 * -line_hand, 0.35, -0.4), (a + 1.0) * 0.5)
			if line_hand > 0: hl = free
			else: hr = free
		player.SLING:
			# Hung between two lines, knees drawn up as the pull builds.
			fwd = Vector3(player.cam_dir.x, 0, player.cam_dir.z).normalized()
			up = (Vector3.UP + fwd * 0.7 * player.sling_pull).normalized()
			fl = Vector3(-0.13, -0.8, 0.1).lerp(Vector3(-0.13, -0.5, -0.45), player.sling_pull)
			fr = Vector3(0.13, -0.85, 0.0).lerp(Vector3(0.13, -0.55, -0.4), player.sling_pull)
			var inv := global_transform.affine_inverse()
			hr = Vector3(0.19, 0.47, 0) + (inv * (player.anchor if player.line_side > 0 else player.anchor2)).normalized() * 0.56
			hl = Vector3(-0.19, 0.47, 0) + (inv * (player.anchor if player.line_side < 0 else player.anchor2)).normalized() * 0.56
		player.WALL:
			phase += speed * dt * 0.95
			var s := sin(phase)
			up = (player.wall_normal + Vector3.UP * 0.35).normalized()
			fwd = v.normalized() if speed > 1.0 else Vector3.UP
			fl = Vector3(-0.12, -0.75, -s * 0.5)
			fr = Vector3(0.12, -0.75, s * 0.5)
			hl = Vector3(-0.35, 0.1, s * 0.4)
			hr = Vector3(0.35, 0.1, -s * 0.4)
			rate = 14.0
		player.ZIP:
			up = (player.zip_point - player.render_pos).normalized()
			fwd = -Vector3.UP
			hl = Vector3(-0.12, 1.15, -0.05)
			hr = Vector3(0.12, 1.15, -0.05)
			fl = Vector3(-0.1, -1.0, 0.1)
			fr = Vector3(0.1, -0.6, -0.2)
		_:
			if player.dive and v.y < 5.0 and speed > 4.0:
				up = v.normalized()
				fwd = -Vector3.UP if v.y > -speed * 0.8 else fwd
				hl = Vector3(-0.3, -0.25, 0.2)
				hr = Vector3(0.3, -0.25, 0.2)
				fl = Vector3(-0.08, -1.05, 0.05)
				fr = Vector3(0.08, -1.05, 0.1)
			else:
				var fall := clampf(-v.y / 25.0, 0.0, 1.0)
				up = (Vector3.UP + fwd * lerpf(0.1, 1.1, fall)).normalized()
				var w := sin(_t * 9.0) * 0.05
				hl = Vector3(-0.62, 0.3 + fall * 0.25 + w, 0.1)
				hr = Vector3(0.62, 0.3 + fall * 0.25 - w, 0.1)
				fl = Vector3(-0.2, -0.65, 0.35)
				fr = Vector3(0.2, -0.55, -0.25).lerp(Vector3(0.22, -0.75, 0.4), fall)

	var z := -(fwd - up * fwd.dot(up))
	if z.length() < 0.05: z = _basis.z
	z = (z - up * z.dot(up)).normalized()
	_basis = _basis.slerp(Basis(up.cross(z), up, z).orthonormalized(), 1.0 - exp(-rate * dt)).orthonormalized()
	if player.state != player.AIR: _flip = 0.0
	if first_person: _flip = 0.0
	_flip = maxf(0.0, _flip - dt * TAU / 0.65)
	var curl := sin(_flip * 0.5)
	var spin := Basis(Vector3.RIGHT, -(TAU - _flip) if _flip > 0.0 else 0.0)
	global_transform = Transform3D(_basis * spin, player.render_pos)
	if curl > 0.0:
		fl = fl.lerp(Vector3(-0.13, -0.35, -0.35), curl)
		fr = fr.lerp(Vector3(0.13, -0.35, -0.35), curl)
		hl = hl.lerp(Vector3(-0.2, -0.1, -0.4), curl)
		hr = hr.lerp(Vector3(0.2, -0.1, -0.4), curl)

	var k := 1.0 - exp(-14.0 * dt)
	if player.state == player.GROUND or player.state == player.WALL: k = 1.0 - exp(-30.0 * dt)
	if line_hand != 0:
		var t: Vector3 = global_transform.affine_inverse() * player.anchor
		var sh := Vector3(0.19 * line_hand, 0.47, 0)
		var reach := sh + (t - sh).normalized() * 0.56
		if line_hand > 0: hr = reach
		else: hl = reach
	for i in 2:
		if not player.aim[i]: continue
		var at := Vector3(-0.19 if i == 0 else 0.19, 0.47, 0)
		at += (global_transform.basis.inverse() * player.cam_dir).normalized() * 0.55
		if i == 0: hl = at
		else: hr = at
	for p in [["handl", hl], ["handr", hr], ["footl", fl], ["footr", fr]]:
		pose[p[0]] = pose[p[0]].lerp(p[1], k)
	_update_scarf(dt, v)

func _update_scarf(dt: float, v: Vector3) -> void:
	var root := global_transform * Vector3(0, 0.55, 0.14)
	if _pts[0].distance_to(root) > 20.0:
		for i in _pts.size(): _pts[i] = root
	_pts[0] = root
	for i in range(1, _pts.size()):
		var flutter := global_transform.basis.x * sin(_t * 17.0 - i * 0.9) * 0.012 * i * clampf(v.length() / 25.0, 0.1, 1.0)
		var p := _pts[i] + Vector3.DOWN * 2.5 * dt + flutter
		var d := p - _pts[i - 1]
		if d.length() < 0.001: d = global_transform.basis.z
		_pts[i] = _pts[i - 1] + d.normalized() * 0.17
	var im: ImmediateMesh = _scarf.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, scarf_mat)
	var side := global_transform.basis.x
	for i in _pts.size():
		var w := lerpf(0.09, 0.13, float(i) / _pts.size())
		im.surface_set_normal(Vector3.UP)
		im.surface_add_vertex(_pts[i] - side * w)
		im.surface_set_normal(Vector3.UP)
		im.surface_add_vertex(_pts[i] + side * w)
	im.surface_end()
	_scarf.global_transform = Transform3D.IDENTITY
