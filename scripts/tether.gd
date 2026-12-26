extends MeshInstance3D
## The glowing lines, one per hand. Purely visual: a line shoots out, ripples,
## pulls straight and falls away.

var player: CharacterBody3D
var hero: Node3D
var props: Node3D
var _mat: StandardMaterial3D
var _live := [{}, {}]   # each hand's line: tail, end, age, and what it is on
var _loose := []        # lines let go or missed, falling away

func _ready() -> void:
	mesh = ImmediateMesh.new()
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 500.0
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = Color(1.0, 0.85, 0.45)
	_mat.vertex_color_use_as_albedo = true
	player.missed.connect(func(side, end):
		_loose.append({ tail = hero.hand_pos(side), end = end, t = 0.0, shot = true }))

## [end, what it is on], or null.
func _wanted(i: int) -> Variant:
	var side := -1 if i == 0 else 1
	if props.held[i] != null:
		return [props.held[i].look.global_position, props.held[i]] if props.line[i] > 0.0 else null
	if player.state == player.ZIP: return [player.anchor, player.zip_point]
	if player.state == player.SWING and side == player.line_side: return [player.anchor, player.anchor]
	if player.state == player.SLING:
		var at: Vector3 = player.anchor if side == player.line_side else player.anchor2
		return [at, at]
	return null

func _process(dt: float) -> void:
	global_transform = Transform3D.IDENTITY
	var im: ImmediateMesh = mesh
	im.clear_surfaces()
	for i in 2:
		var w: Variant = _wanted(i)
		var l: Dictionary = _live[i]
		if not l.is_empty() and (w == null or typeof(w[1]) != typeof(l.on) or w[1] != l.on):
			_loose.append({ tail = l.tail, end = l.end, t = 0.0, shot = false })
			_live[i] = {}
		if w == null: continue
		if _live[i].is_empty(): _live[i] = { age = 0.0, on = w[1] }
		l = _live[i]
		l.age += dt
		l.tail = hero.hand_pos(-1 if i == 0 else 1)
		l.end = w[0]
		_draw(im, l.tail, l.tail.lerp(l.end, clampf(l.age / 0.09, 0.0, 1.0)), exp(-l.age * 9.0) * 1.6, 1.0, l.age)
	for l in _loose.duplicate():
		l.t += dt
		if l.t > 0.6:
			_loose.erase(l)
			continue
		l.tail += Vector3.DOWN * 14.0 * l.t * dt
		if l.shot: l.end += Vector3.DOWN * 60.0 * l.t * dt     # a miss sags out of the air
		else: l.tail += (l.end - l.tail) * 1.2 * dt
		var out := clampf(l.t / 0.12, 0.0, 1.0) if l.shot else 1.0
		_draw(im, l.tail, l.tail.lerp(l.end, out), l.t * 2.0, 1.0 - l.t / 0.6, l.t)

func _draw(im: ImmediateMesh, a: Vector3, b: Vector3, wave: float, alpha: float, age: float) -> void:
	var dir := (b - a).normalized()
	if a.distance_to(b) < 0.2: return
	var cam := get_viewport().get_camera_3d().global_position
	var perp := dir.cross(Vector3.UP).normalized()
	wave *= clampf(a.distance_to(b) / 45.0, 0.0, 1.0) * 0.6   # short lines barely ripple
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
	for i in 33:
		var t := i / 32.0
		var p := a.lerp(b, t) + perp * sin(t * 22.0 - age * 40.0) * wave * sin(t * PI)
		# Keep it visible at a distance without looking like a pipe up close.
		var w := 0.0035 + p.distance_to(cam) * 0.0013
		var side := dir.cross(cam - p).normalized() * w
		im.surface_set_color(Color(1, 1, 1, alpha))
		im.surface_add_vertex(p - side)
		im.surface_set_color(Color(1, 1, 1, alpha))
		im.surface_add_vertex(p + side)
	im.surface_end()
