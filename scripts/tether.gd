extends MeshInstance3D
## The glowing line. Purely visual: it shoots out, ripples, pulls straight, falls away.

var player: CharacterBody3D
var hero: Node3D
var _mat: StandardMaterial3D
var _age := 0.0
var _live := {}         # the line in use, if any
var _loose := []        # lines let go or missed, falling away

func _ready() -> void:
	mesh = ImmediateMesh.new()
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = Color(1.0, 0.85, 0.45)
	_mat.vertex_color_use_as_albedo = true
	player.attached.connect(func(_p): _age = 0.0)
	player.zipped.connect(func(): _age = 0.0)
	player.missed.connect(func(side, end):
		_loose.append({ tail = hero.hand_pos(side), end = end, t = 0.0, shot = true }))

func _process(dt: float) -> void:
	global_transform = Transform3D.IDENTITY
	var im: ImmediateMesh = mesh
	im.clear_surfaces()
	var on: bool = player.state == player.SWING or player.state == player.ZIP
	_age += dt
	if not _live.is_empty() and (not on or _live.end != player.anchor):
		_loose.append({ tail = _live.tail, end = _live.end, t = 0.0, shot = false })
		_live = {}
	if on:
		_live = { tail = hero.hand_pos(player.line_side), end = player.anchor }
		var reach := clampf(_age / 0.09, 0.0, 1.0)
		_draw(im, _live.tail, _live.tail.lerp(_live.end, reach), exp(-_age * 9.0) * 1.6, 1.0)
		if player.state == player.ZIP:
			_draw(im, hero.hand_pos(-player.line_side), _live.end, 0.0, 1.0)
	for l in _loose.duplicate():
		l.t += dt
		if l.t > 0.6:
			_loose.erase(l)
			continue
		l.tail += Vector3.DOWN * 14.0 * l.t * dt
		if l.shot: l.end += Vector3.DOWN * 60.0 * l.t * dt     # a miss sags out of the air
		else: l.tail += (l.end - l.tail) * 1.2 * dt
		var out := clampf(l.t / 0.12, 0.0, 1.0) if l.shot else 1.0
		_draw(im, l.tail, l.tail.lerp(l.end, out), l.t * 2.0, 1.0 - l.t / 0.6)

func _draw(im: ImmediateMesh, a: Vector3, b: Vector3, wave: float, alpha: float) -> void:
	var dir := (b - a).normalized()
	if a.distance_to(b) < 0.2: return
	var cam := get_viewport().get_camera_3d().global_position
	var perp := dir.cross(Vector3.UP).normalized()
	wave *= clampf(a.distance_to(b) / 45.0, 0.0, 1.0) * 0.6   # short lines barely ripple
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
	for i in 33:
		var t := i / 32.0
		var p := a.lerp(b, t) + perp * sin(t * 22.0 - _age * 40.0) * wave * sin(t * PI)
		# Keep it visible at a distance without looking like a pipe up close.
		var w := 0.0035 + p.distance_to(cam) * 0.0013
		var side := dir.cross(cam - p).normalized() * w
		im.surface_set_color(Color(1, 1, 1, alpha))
		im.surface_add_vertex(p - side)
		im.surface_set_color(Color(1, 1, 1, alpha))
		im.surface_add_vertex(p + side)
	im.surface_end()
