extends CharacterBody3D
## Movement. The swing is a real pendulum (gravity along the arc, line tension
## cancelling the rest) with a few deliberate assists, each marked ASSIST.

signal attached(point: Vector3)
signal released(quality: float)   # 0..1, how well timed the release was
signal landed(impact: float)
signal zipped
signal missed(side: int, end: Vector3)
signal aim_started

signal hurt(amount: float)
signal crashed(into: float, wall: bool)

enum { GROUND, AIR, SWING, WALL, ZIP, DEAD }

# --- Feel. These are the numbers worth playing with. ---
@export_group("Gravity and drag")
@export var gravity_rise := 19.0
@export var gravity_fall := 25.0
@export var gravity_swing := 27.0
@export var gravity_dive := 38.0
@export var drag := 0.0045            # quadratic: sets the top falling speed
@export var swing_drag := 0.0011
@export_group("Aiming")
@export var aim_time := 0.5           # real seconds to line up a shot
@export var aim_slow := 0.18          # how slow time runs meanwhile
@export var aim_cooldown := 0.35      # after a miss or a cancelled shot
@export_group("Swing")
@export var max_line := 130.0
@export var min_line := 9.0
@export var catch_rate := 13.0        # how quickly the line bends your path; lower is stretchier
@export var pump := 8.0               # leg pump while holding forward, strongest at the bottom
@export var pump_top_speed := 44.0
@export var swing_steer := 1.5        # radians per second
@export var centering := 0.4          # 0 = pivot on the wall, 1 = pivot straight ahead
@export var street_clearance := 3.5
@export var ground_help := true       # reel in so arcs clear the ground
@export var wall_help := true         # brush past walls you'd only clip
@export var canyon_height := 42.0     # swings stop adding free height above this
@export_group("Release")
@export var release_boost := 1.5
@export var perfect_boost := 4.0
@export var release_lift := 2.5
@export_group("Crashes")
## Speeds are straight into the surface, in m/s, so skimming past costs nothing.
@export var mortal := true
@export var toughness := 1.0
@export var wall_safe := 17.0
@export var wall_fatal := 31.0
@export var ground_safe := 22.0       # about a 10 m drop
@export var ground_fatal := 37.0      # about a 35 m drop
@export var heal_wait := 3.0
@export var heal_rate := 0.15         # per second
@export_group("Ground and air")
@export var run_speed := 9.5
@export var run_accel := 30.0
@export var jump_speed := 9.5
@export var air_accel := 10.0

var state := AIR
var bot: Node = null                  # tests can drive the player through this
var cam_yaw := 0.0
var cam_dir := Vector3.FORWARD

# Commands for this tick
var move_in := Vector2.ZERO
var held := [false, false]            # left, right
var pressed := [false, false]
var queued := [false, false]
var aim_side := 0                     # -1 or 1 while a hand is aiming
var aim_left := 0.0
var aim_lock := 0.0
var target := {}                      # what the crosshair is on, if in range
var cam_pos := Vector3.ZERO
var jump_pressed := false
var zip_pressed := false
var dive := false

var anchor := Vector3.ZERO            # where the line sticks
var pivot := Vector3.ZERO             # what we actually rotate around
var line_len := 0.0
var line_time := 0.0
var line_side := 1                    # 1 right hand, -1 left hand
var tension := 0.0
var wall_normal := Vector3.ZERO
var wall_time := 0.0
var wall_lock := 0.0
var zip_point := Vector3.ZERO
var zip_time := 0.0
var air_time := 0.0
var jump_buffer := 0.0
var coyote := 0.0
var wall_hits := 0
var damage := 0.0                     # 1 ends the run
var _heal_in := 0.0
var _dead_for := 0.0
var _grace := 0.0
var _fall := 0.0
var accel := Vector3.ZERO             # smoothed, for camera and animation

var _prev_pos := Vector3.ZERO
var render_pos := Vector3.ZERO
var _tick := 0

func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	add_child(cs)
	collision_layer = 2
	collision_mask = 1
	_prev_pos = global_position
	render_pos = global_position

func _process(d: float) -> void:
	# Real time, not slowed time, or the aiming clock would slow itself down.
	var real := d / maxf(Engine.time_scale, 0.01)
	if aim_side != 0: aim_left -= real
	var want := aim_slow if aim_side != 0 else 1.0
	if state == DEAD:
		_dead_for += real
		want = 0.2 if _dead_for < 1.0 else 1.0
	Engine.time_scale = move_toward(Engine.time_scale, want, real * (14.0 if want < 1.0 else 5.0))
	# 4.0 has no 3D physics interpolation, so do it by hand for smooth motion.
	render_pos = _prev_pos.lerp(global_position, Engine.get_physics_interpolation_fraction())

func respawn(p: Vector3) -> void:
	global_position = p
	_prev_pos = p
	velocity = Vector3.ZERO
	state = AIR
	aim_side = 0
	aim_lock = 0.0
	queued = [false, false]
	damage = 0.0
	jump_buffer = 0.0

func _read_input() -> void:
	if bot:
		bot.drive(self)
		return
	move_in = Input.get_vector("left", "right", "back", "forward")
	for i in 2:
		var a: String = ["hand_l", "hand_r"][i]
		held[i] = Input.is_action_pressed(a)
		pressed[i] = Input.is_action_just_pressed(a)
	jump_pressed = Input.is_action_just_pressed("jump")
	zip_pressed = Input.is_action_just_pressed("zip")
	dive = Input.is_action_pressed("dive")

func wish_dir() -> Vector3:
	var b := Basis(Vector3.UP, cam_yaw)
	return (b * Vector3(move_in.x, 0, -move_in.y)).limit_length(1.0)

func heading() -> Vector3:
	var h := Vector3(velocity.x, 0, velocity.z)
	return h.normalized() if h.length() > 4.0 else Basis(Vector3.UP, cam_yaw) * Vector3.FORWARD

## Angle past the bottom of the arc in radians: negative going down, positive going up.
func swing_angle() -> float:
	if state != SWING: return 0.0
	var r := (global_position - pivot).normalized()
	var a := acos(clampf(-r.y, -1.0, 1.0))
	return a * (1.0 if velocity.y > 0.0 else -1.0)

func _physics_process(dt: float) -> void:
	_tick += 1
	_prev_pos = global_position
	_read_input()
	var v0 := velocity
	_fall = maxf(0.0, -velocity.y)
	jump_buffer = 0.12 if jump_pressed else jump_buffer - dt
	wall_lock -= dt
	_grace -= dt
	coyote -= dt

	if state != DEAD:
		_heal_in -= dt
		if _heal_in <= 0.0: damage = maxf(0.0, damage - heal_rate * dt)
		if zip_pressed and state != ZIP: _try_zip()
		if state != ZIP: _hands(dt)
	match state:
		GROUND: _ground(dt)
		AIR: _air(dt)
		SWING: _swing(dt)
		WALL: _wall(dt)
		ZIP: _zip(dt)
		DEAD: _dead(dt)

	accel = accel.lerp((velocity - v0) / dt, 1.0 - exp(-9.0 * dt))
	if state != SWING:
		tension = 0.0

# --- States -----------------------------------------------------------------

func _ground(dt: float) -> void:
	var wish := wish_dir()
	var hv := Vector3(velocity.x, 0, velocity.z)
	# Fast landings carry their speed into the run rather than stopping dead.
	var target := wish * maxf(run_speed, hv.length() - 14.0 * dt)
	hv = hv.move_toward(target, (run_accel if hv.length() < run_speed + 2.0 else 20.0) * dt)
	velocity = hv + Vector3.DOWN * 3.0
	coyote = 0.12
	if jump_buffer > 0.0:
		_jump(jump_speed)
	var hit_floor := _move(dt)
	if state == GROUND and not hit_floor and not test_move(global_transform, Vector3.DOWN * 0.3):
		state = AIR
		velocity.y = 0.0
		air_time = 0.0

func _jump(speed: float) -> void:
	velocity.y = speed
	jump_buffer = 0.0
	coyote = 0.0
	air_time = 0.0
	state = AIR

func _air(dt: float) -> void:
	air_time += dt
	if jump_buffer > 0.0 and coyote > 0.0: _jump(jump_speed)
	var g := gravity_dive if dive else (gravity_rise if velocity.y > 0.0 else gravity_fall)
	velocity.y -= g * dt
	velocity -= velocity * velocity.length() * drag * (0.45 if dive else 1.0) * dt
	_steer_air(dt)
	_avoid_walls(dt)
	if _move(dt): _land()

## How bad a hit was: 0 is harmless, 1 or more ends the run.
func impact_damage(into: float, wall: bool) -> float:
	var safe := (wall_safe if wall else ground_safe) * toughness
	var fatal := (wall_fatal if wall else ground_fatal) * toughness
	return maxf(0.0, (into - safe) / (fatal - safe))

## Returns true if this was the end.
func _impact(into: float, wall: bool) -> bool:
	if not mortal or _grace > 0.0: return false
	var d := impact_damage(into, wall)
	if d <= 0.0: return false
	damage += d
	_heal_in = heal_wait
	if damage < 1.0:
		hurt.emit(d)
		return false
	damage = 1.0
	state = DEAD
	aim_side = 0
	_dead_for = 0.0
	crashed.emit(into, wall)
	return true

func _dead(dt: float) -> void:
	velocity.y -= gravity_fall * dt
	if _move(dt):
		velocity = velocity.move_toward(Vector3.ZERO, 30.0 * dt)

func _land() -> void:
	landed.emit(_fall)
	# Hard landings cost you: the legs soak it up and you stumble on slower.
	var keep := lerpf(1.0, 0.55, clampf((_fall - 12.0) / 30.0, 0.0, 1.0))
	velocity.x *= keep
	velocity.z *= keep
	state = GROUND

func _steer_air(dt: float) -> void:
	var wish := wish_dir()
	if wish.length() < 0.1: return
	var hv := Vector3(velocity.x, 0, velocity.z)
	var cap := maxf(hv.length(), run_speed)
	hv = (hv + wish * air_accel * dt).limit_length(cap)
	velocity.x = hv.x
	velocity.z = hv.z

func _swing(dt: float) -> void:
	line_time += dt
	if jump_buffer > 0.0:
		_release(true)
		return
	if not held[_index(line_side)]:
		_release(false)
		return
	var to_me := global_position - pivot
	var dist := maxf(to_me.length(), 0.01)
	var out := to_me / dist
	var taut := dist >= line_len - 0.15

	# Gravity. On a tight line only the part along the arc does any work.
	var g := Vector3.DOWN * gravity_swing
	if taut and g.dot(out) > 0.0:
		tension = velocity.length_squared() / line_len + g.dot(out)
		g -= out * g.dot(out)
	else:
		tension = 0.0
	velocity += g * dt
	velocity -= velocity * velocity.length() * swing_drag * dt

	# Pump: add energy along the arc, fading out as you near top swing speed.
	var speed := velocity.length()
	# The line takes a moment to fly out and load up, so weight comes on, not snaps on.
	var loaded := smoothstep(0.03, 0.16, line_time)
	if move_in.y > 0.0 and speed > 1.0:
		velocity += velocity / speed * pump * clampf(-out.y * 1.3, 0.0, 1.2) * move_in.y * clampf(1.0 - speed / pump_top_speed, 0.0, 1.0) * 2.0 * dt
	elif move_in.y < 0.0 and speed > 1.0:
		velocity -= velocity / speed * 10.0 * dt
	_steer_swing(dt)

	# The line bends the path instead of eating the speed: whatever moves along
	# the line is turned into motion along the arc over a few hundredths of a second.
	var vr := velocity.dot(out)
	if taut and vr > 0.0:
		_bend(out, vr, 1.0 - exp(-catch_rate * loaded * dt))
	elif vr < 0.0 and out.y < 0.0 and line_time < 0.6 and velocity.y < 8.0:
		# ASSIST: swoop down into the arc rather than drifting on a slack line.
		_bend(out, vr, 1.0 - exp(-5.0 * dt))
	if not taut:
		line_len = maxf(min_line, move_toward(line_len, dist, 14.0 * dt))

	# ASSIST: reel in so the bottom of the arc clears whatever is below.
	var room := pivot.y - _floor_below() - street_clearance
	if ground_help and line_len > room and room > min_line:
		line_len = maxf(room, line_len - clampf((line_len - room) * 4.0, 3.0, maxf(26.0, line_len * 0.4)) * dt)

	_avoid_walls(dt)
	var over := maxf(0.0, dist - line_len)
	var fix := -out * over * (1.0 - exp(-14.0 * loaded * dt))
	if _move(dt, fix): _land()

func _bend(out: Vector3, vr: float, amount: float) -> void:
	var speed := velocity.length()
	var v := velocity - out * vr * amount
	var along := velocity - out * vr
	if along.length() < speed * 0.25:
		# Nearly straight down the line: pick the arc that goes where you're facing.
		var h := heading() if wish_dir().length() < 0.1 else wish_dir()
		v += (h - out * h.dot(out)).normalized() * absf(vr) * amount
	if v.length() > 0.01:
		velocity = v.normalized() * speed

func _steer_swing(dt: float) -> void:
	var wish := wish_dir()
	var hv := Vector3(velocity.x, 0, velocity.z)
	if wish.length() < 0.1 or hv.length() < 3.0: return
	var ang := hv.signed_angle_to(wish, Vector3.UP)
	if absf(ang) > 2.4: return        # pulling back brakes, it doesn't spin you round
	var turn := clampf(ang, -swing_steer * dt, swing_steer * dt)
	velocity = velocity.rotated(Vector3.UP, turn)
	# ASSIST: the pivot leans with you so turns carve instead of fighting the line.
	var rel := pivot - global_position
	pivot = global_position + rel.rotated(Vector3.UP, turn * 0.6)

func _release(leap: bool) -> void:
	var a := swing_angle()
	var quality := 0.0
	var speed := velocity.length()
	if a > 0.0 and speed > 12.0:
		# Best between about 30 and 60 degrees up the far side.
		quality = clampf(1.0 - absf(a - deg_to_rad(45)) / deg_to_rad(32), 0.0, 1.0)
		var room := clampf((62.0 - speed) / 20.0, 0.0, 1.0) * _canyon()
		velocity += velocity / speed * lerpf(release_boost, perfect_boost, quality) * room
		velocity.y += release_lift * _canyon()
	if leap:
		velocity.y += 7.0
		velocity += heading() * 3.0
		jump_buffer = 0.0
	state = AIR
	air_time = 0.0
	released.emit(quality)

func _wall(dt: float) -> void:
	wall_time += dt
	var q := _ray(global_position, global_position - wall_normal * 1.3)
	if jump_buffer > 0.0:
		velocity = velocity * 0.8 + wall_normal * 12.0 + Vector3.UP * 10.0
		_leave_wall()
		return
	if q.is_empty():
		# Ran off the edge or over the top: vault onward.
		if velocity.y > 2.0: velocity += -wall_normal * 7.0 + Vector3.UP * 3.0
		_leave_wall()
		return
	if wall_time > 1.8 or (move_in.length() < 0.1 and wall_time > 0.25):
		velocity += wall_normal * 4.0
		_leave_wall()
		return
	wall_normal = q.normal
	velocity -= wall_normal * velocity.dot(wall_normal)
	velocity.y -= 9.0 * wall_time * dt * 2.0
	var along := Vector3(velocity.x, 0, velocity.z)
	if along.length() > 3.0 and along.length() < 18.0: velocity += along.normalized() * 12.0 * dt
	if _move(dt, -wall_normal * 1.0 * dt): _land()

func _leave_wall() -> void:
	state = AIR
	air_time = 0.0
	wall_lock = 0.35

func _try_zip() -> void:
	var from := cam_pos + cam_dir * maxf(0.0, (global_position - cam_pos).dot(cam_dir))
	var hit := _ray(from, from + cam_dir * max_line)
	if hit.is_empty() or hit.position.distance_to(from) < 5.0: return
	aim_side = 0
	zip_point = hit.position + hit.normal * 0.8
	# ASSIST: aim near a roof edge and you go over it, not into it.
	var top := _ray(hit.position - hit.normal * 0.6 + Vector3.UP * 7.0, hit.position - hit.normal * 0.6)
	if absf(hit.normal.y) < 0.3 and not top.is_empty() and top.normal.y > 0.7:
		zip_point = top.position + Vector3.UP * 1.6 + hit.normal * 0.6
	anchor = zip_point
	zip_time = 0.0
	state = ZIP
	zipped.emit()

func _zip(dt: float) -> void:
	zip_time += dt
	var to := zip_point - global_position
	var d := to.length()
	var speed := maxf(velocity.length(), 40.0)
	velocity = velocity.lerp(to / maxf(d, 0.01) * speed, 1.0 - exp(-14.0 * dt))
	var before := global_position
	_move(dt)
	var stuck := global_position.distance_to(before) < speed * dt * 0.2 and zip_time > 0.15
	if state != ZIP: return
	if d < 2.2 or stuck or zip_time > 3.0 or jump_buffer > 0.0:
		var h := heading()
		velocity = h * minf(speed * 0.55, 26.0) + Vector3.UP * 11.0
		_grace = 0.4                  # the hop off a zip goes toward the wall
		jump_buffer = 0.0
		state = AIR
		air_time = 0.0
		wall_lock = 0.3

# --- Hands ------------------------------------------------------------------

## Each mouse button is a hand: press to slow time and aim, hold to swing,
## let go to release. The line goes exactly where the crosshair is.
func _hands(dt: float) -> void:
	aim_lock -= dt
	for i in 2:
		var side := -1 if i == 0 else 1
		if pressed[i]: queued[i] = true
		if not held[i]: queued[i] = false
		if not queued[i] or (state == SWING and line_side == side): continue
		if aim_side == 0 and aim_lock <= 0.0:
			aim_side = side
			aim_left = aim_time
			queued[i] = false
			aim_started.emit()
		elif aim_side == -side:
			aim_side = side           # changed your mind: other hand, same clock
			queued[i] = false
	if _tick % 4 == 0 or aim_side != 0: target = _aim_ray()
	if aim_side == 0: return
	if not held[_index(aim_side)]:
		aim_side = 0                  # let go early: no shot
		aim_lock = aim_cooldown
	elif aim_left <= 0.0:
		_shoot()

func _index(side: int) -> int:
	return 0 if side < 0 else 1

func _aim_ray() -> Dictionary:
	# Start level with the body so the chase view can't hit things behind you.
	var from := cam_pos + cam_dir * maxf(0.0, (global_position - cam_pos).dot(cam_dir))
	var hit := _ray(from, from + cam_dir * max_line)
	return hit if not hit.is_empty() and hit.position.distance_to(global_position) > 4.0 else {}

func _shoot() -> void:
	var side := aim_side
	aim_side = 0
	target = _aim_ray()
	if target.is_empty():
		aim_lock = aim_cooldown
		missed.emit(side, cam_pos + cam_dir * max_line)
		return
	if state == WALL:
		velocity += wall_normal * 9.0 + Vector3.UP * 6.0
		wall_lock = 0.35
	elif state == GROUND:
		velocity.y = jump_speed
	anchor = target.position
	line_side = side
	# ASSIST: ease the pivot partly back over your path so side walls don't
	# yank you straight into them. The line itself stays where you put it.
	var right := heading().cross(Vector3.UP)
	pivot = anchor - right * (anchor - global_position).dot(right) * centering
	line_len = clampf(global_position.distance_to(pivot), 4.0, max_line)
	line_time = 0.0
	state = SWING
	attached.emit(anchor)

# --- Helpers ----------------------------------------------------------------

## ASSIST: 1 down in the streets, fading to 0 up high, so chained swings settle
## into the space between buildings instead of ratcheting up to the rooftops.
func _canyon() -> float:
	return clampf(1.0 - (global_position.y - canyon_height) / 25.0, 0.0, 1.0)

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))

func _floor_below() -> float:
	var ahead := global_position + heading() * 5.0
	var h := _ray(ahead, ahead + Vector3.DOWN * 200.0)
	return h.position.y if not h.is_empty() else 0.0

## ASSIST: brush past buildings you'd only clip. Head-on hits are still yours.
func _avoid_walls(dt: float) -> void:
	var speed := velocity.length()
	if speed < 10.0 or not wall_help: return
	var hit := _ray(global_position, global_position + velocity * 0.5)
	if hit.is_empty() or absf(hit.normal.y) > 0.4: return
	var into: float = -velocity.dot(hit.normal) / speed
	if into > 0.65: return
	if wish_dir().dot(hit.normal) < -0.45: return   # steering into it on purpose
	velocity += hit.normal * into * speed * 5.0 * dt
	velocity = velocity.normalized() * speed

## Slide along whatever we touch. Returns true if we touched a floor.
func _move(dt: float, extra := Vector3.ZERO) -> bool:
	var motion := velocity * dt + extra
	var on_floor := false
	for i in 4:
		var c := move_and_collide(motion)
		if c == null: break
		var n := c.get_normal()
		var into := velocity.dot(n)
		if n.y > 0.7: on_floor = velocity.y <= 0.5 or state == GROUND
		if into < 0.0:
			var speed := velocity.length()
			var slid := velocity - n * into
			# Glancing contact keeps its speed, a square hit loses it.
			var keep := lerpf(slid.length(), speed, clampf(slid.length() / speed, 0.0, 1.0) * 0.8)
			if state == GROUND or state == DEAD: keep = slid.length()
			# A zip reels you in under control, so arriving never counts as a crash.
			if state != ZIP and state != DEAD and _impact(-into, n.y < 0.7):
				velocity = slid * 0.3 + n * 2.5
				return false
			if absf(n.y) < 0.4 and state != GROUND and state != WALL and state != DEAD:
				if -into > 6.0: wall_hits += 1
				if wall_lock <= 0.0 and state != ZIP and (move_in.y > 0.0 or state == SWING):
					# Run up or along the wall with what's left.
					if state == SWING: released.emit(0.0)
					state = WALL
					wall_time = 0.0
					wall_normal = n
					slid.y = maxf(slid.y, -4.0)   # catching a wall breaks a fall
					slid += Vector3.UP * minf(-into * 0.6, 16.0)
					keep = clampf(speed * 0.85, 9.0, 40.0)
			velocity = slid.normalized() * keep if slid.length() > 0.01 else Vector3.ZERO
		motion = c.get_remainder().slide(n)
	return on_floor and state != WALL
