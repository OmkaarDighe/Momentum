extends Node3D
## Dust hanging in the air that smears into streaks at speed, plus landing puffs.

const COUNT := 140
const BOX := 26.0
var player: CharacterBody3D
var cam: Camera3D
var _mm := MultiMesh.new()
var _spots: Array[Vector3] = []
var _mat := StandardMaterial3D.new()
var _puff := CPUParticles3D.new()

func _ready() -> void:
	top_level = true
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = Color(1.0, 0.93, 0.8, 0.0)
	var box := BoxMesh.new()
	box.size = Vector3(0.012, 0.012, 1.0)
	box.material = _mat
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = box
	_mm.instance_count = COUNT
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _mm
	mi.extra_cull_margin = 16000.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	for i in COUNT: _spots.append(Vector3(randf(), randf(), randf()) * BOX)

	var ball := SphereMesh.new()
	ball.radius = 0.16
	ball.height = 0.32
	ball.radial_segments = 8
	ball.rings = 4
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.78, 0.7, 0.62, 0.35)
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ball.material = pm
	_puff.mesh = ball
	_puff.emitting = false
	_puff.one_shot = true
	_puff.amount = 22
	_puff.lifetime = 0.8
	_puff.explosiveness = 1.0
	_puff.direction = Vector3.UP
	_puff.spread = 85.0
	_puff.initial_velocity_min = 1.5
	_puff.initial_velocity_max = 4.5
	_puff.gravity = Vector3(0, -2.0, 0)
	_puff.damping_min = 3.0
	_puff.damping_max = 5.0
	var c := Curve.new()
	c.add_point(Vector2(0, 0.5))
	c.add_point(Vector2(0.3, 1.0))
	c.add_point(Vector2(1, 0.0))
	_puff.scale_amount_curve = c
	add_child(_puff)
	player.landed.connect(func(impact):
		if impact > 8.0:
			_puff.global_position = player.global_position + Vector3.DOWN * 0.8
			_puff.restart())

func _process(_dt: float) -> void:
	var v: Vector3 = player.velocity
	var speed := v.length()
	_mat.albedo_color.a = clampf((speed - 14.0) / 40.0, 0.0, 0.32)
	var c := cam.global_position
	var dir := v / speed if speed > 1.0 else Vector3.FORWARD
	var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
	# One shutter's worth of travel, so the streaks are as long as real ones.
	b = b * Basis.from_scale(Vector3(1, 1, maxf(0.02, speed / 50.0)))
	for i in COUNT:
		var p := _spots[i]
		var rel := Vector3(wrapf(p.x - c.x, -BOX / 2, BOX / 2), wrapf(p.y - c.y, -BOX / 2, BOX / 2), wrapf(p.z - c.z, -BOX / 2, BOX / 2))
		# Nothing right in your eyes.
		var near_path := (rel - dir * rel.dot(dir)).length()
		_mm.set_instance_transform(i, Transform3D(b if near_path > 1.6 else b.scaled(Vector3.ZERO), c + rel))
