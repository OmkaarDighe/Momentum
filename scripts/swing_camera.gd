extends Camera3D
## First-person view that behaves like a head on a body: it sags under g-force,
## leans with the line, bobs with each step and dips on landing.
## V switches to the chase view. B is comfort mode (steady horizon, no shake).

const Body := preload("res://scripts/body.gd")

signal step

var player: CharacterBody3D
var hero: Node3D
var first_person := true
var comfort := false
var invert_y := false
var base_fov := 82.0
var yaw := 0.0
var pitch := -0.12
var sensitivity := 0.0021
var look_sway := Vector2.ZERO        # how far the arms trail behind the view
var fast := 0.0
var _idle := 0.0
var _dist := 6.0
var _lag := Vector3.ZERO
var _roll := 0.0
var _kick := 0.0
var _dip := 0.0
var _dip_v := 0.0
var _run := 0.0
var _last_step := 0
var _eye := Vector3(0, 0.72, 0)
var _down := 0.0
var _t := 0.0
var _noise := FastNoiseLite.new()

func _ready() -> void:
	far = 1200.0
	near = 0.04
	fov = 82.0
	_noise.frequency = 1.0
	player.landed.connect(func(impact): _dip_v -= clampf(impact * 0.14, 0.2, 5.0))

func kick(amount: float) -> void:
	_kick = maxf(_kick, amount)

func _turn(d: Vector2) -> void:
	yaw += d.x
	pitch = clampf(pitch + d.y, -1.45, 1.4)
	look_sway = (look_sway + d).limit_length(0.25)
	_idle = 0.0

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(Vector2(-e.relative.x, e.relative.y * (1.0 if invert_y else -1.0)) * sensitivity)
	elif e.is_action_pressed("view"): first_person = not first_person
	elif e.is_action_pressed("comfort"): comfort = not comfort

func _process(dt: float) -> void:
	_t += dt
	_idle += dt
	look_sway = look_sway.lerp(Vector2.ZERO, 1.0 - exp(-9.0 * dt))
	var stick := Input.get_vector("look_left", "look_right", "look_down", "look_up")
	if stick.length() > 0.05: _turn(Vector2(-stick.x * 2.8, stick.y * (-2.0 if invert_y else 2.0)) * dt)
	var v: Vector3 = player.velocity
	var hv := Vector3(v.x, 0, v.z)
	fast = lerpf(fast, clampf((v.length() - 12.0) / 45.0, 0.0, 1.0), 1.0 - exp(-5.0 * dt))
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-7.0 * dt))
	hero.first_person = first_person
	if first_person: _first(dt)
	else: _chase(dt, v, hv)
	player.cam_yaw = yaw
	# Exactly what the crosshair covers, lean and shake included.
	player.cam_dir = -global_transform.basis.z
	player.cam_pos = global_position

func _follow(dt: float, hv: Vector3, wait: float, rate: float) -> void:
	if not player.aiming() and _idle > wait and hv.length() > 12.0 and player.state != player.WALL:
		var w := clampf((_idle - wait) * 1.5, 0.0, 1.0)
		yaw = lerp_angle(yaw, atan2(-hv.x, -hv.z), 1.0 - exp(-rate * w * dt))

func _first(dt: float) -> void:
	var calm := 0.0 if comfort else 1.0
	var look := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)

	# Knees and neck: a damped spring that landings push down.
	_dip_v += (-_dip * 130.0 - _dip_v * 15.0) * dt
	_dip = clampf(_dip + _dip_v * dt, -0.6, 0.15)

	var on_foot: bool = player.state == player.GROUND or player.state == player.WALL
	_run = lerpf(_run, clampf(player.velocity.length() / 9.0, 0.0, 1.0) if on_foot else 0.0, 1.0 - exp(-9.0 * dt))
	var ph: float = hero.phase
	var stride := floori(ph / PI)
	if stride != _last_step:
		_last_step = stride
		if on_foot and _run > 0.25: step.emit()
	var bob := (absf(sin(ph)) - 0.6) * 0.055 * _run * calm
	var weave := cos(ph) * 0.028 * _run * calm

	# The neck sits at the top of the body, so it swings out as the body leans.
	var up: Vector3 = Vector3.UP if comfort else hero.body_up()
	_eye = _eye.lerp((up * 0.62 + Vector3.UP * 0.14) , 1.0 - exp(-10.0 * dt))
	_lag = _lag.lerp((-player.accel * 0.0022).limit_length(0.14) * calm, 1.0 - exp(-8.0 * dt))
	# A crash drops you onto your side.
	_down = lerpf(_down, 1.0, 1.0 - exp(-5.0 * dt)) if player.state == player.DEAD else 0.0
	var center: Vector3 = player.render_pos
	var flat := Basis(Vector3.UP, yaw)
	var pos := center + _eye + _lag + flat.x * weave - flat.z * 0.1 + Vector3.UP * (bob + _dip * lerpf(0.4, 1.0, calm) - _down * 1.25)
	# Eyes sit forward of the neck, so looking down carries them down and out.
	pos += flat * (Basis(Vector3.RIGHT, pitch * 0.45) * Body.EYE - Body.EYE)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(center, pos + (pos - center).normalized() * 0.15, 1))
	if not hit.is_empty(): pos = hit.position + hit.normal * 0.15

	# Lean toward the line, into corners and away from walls.
	# A line across the body rolls you further.
	var cross: float = player.line_cross if player.state == player.SWING else 0.0
	var lean: float = up.dot(look.x) * (0.3 + 0.25 * cross) - player.accel.dot(look.x) * 0.0016
	_roll = lerpf(_roll, clampf(-lean, -0.42, 0.42) * calm, 1.0 - exp(-5.0 * dt))
	# Wind buffeting. Smooth noise, not a sine, so it never feels mechanical.
	var shake := (fast * fast * 0.006 + _kick * 0.012) * calm
	var jx := _noise.get_noise_2d(_t * 13.0, 0.0) * shake
	var jy := _noise.get_noise_2d(0.0, _t * 13.0) * shake
	var nod := _dip * 0.35 * calm + bob * 0.12 - clampf(player.tension * 0.00035, 0.0, 0.045) * calm
	global_transform = Transform3D(look * Basis(Vector3.RIGHT, nod + jx) * Basis(Vector3.UP, jy) * Basis(Vector3.BACK, _roll + weave * 0.25 + _down * 1.0 * calm), pos)
	fov = lerpf(fov, base_fov + (fast * 16.0 + _kick * 3.0) * calm, 1.0 - exp(-4.0 * dt))

func _chase(dt: float, v: Vector3, hv: Vector3) -> void:
	_follow(dt, hv, 0.9, 1.6)
	if _idle > 0.9 and hv.length() > 12.0:
		var want := clampf(atan2(v.y, hv.length()) * 0.35 - 0.1, -0.6, 0.3)
		pitch = lerpf(pitch, want, 1.0 - exp(-1.2 * dt))
	_dist = lerpf(_dist, lerpf(5.2, 7.6, fast), 1.0 - exp(-3.0 * dt))
	_lag = _lag.lerp((-player.accel * 0.016).limit_length(1.3), 1.0 - exp(-6.0 * dt))
	var look := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var side: float = player.accel.dot(look.x)
	_roll = lerpf(_roll, 0.0 if comfort else clampf(-side * 0.005, -0.16, 0.16), 1.0 - exp(-4.0 * dt))
	var focus: Vector3 = player.render_pos + Vector3.UP * 1.1
	var want_pos := focus + look.z * _dist + look.y * 0.7 + _lag
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(focus, want_pos, 1))
	if not hit.is_empty(): want_pos = hit.position + hit.normal * 0.25
	global_transform = Transform3D(look * Basis(Vector3.BACK, _roll), want_pos)
	fov = lerpf(fov, base_fov - 10.0 + fast * 26.0 + _kick * 5.0, 1.0 - exp(-4.0 * dt))
