extends Node
## Plays the game so the swing can be measured. Run with:
##   godot --headless --path . --fixed-fps 60 -- --bot [--turns] [--cross] [--seed=N] [--shots=DIR]
var main: Node3D
var t := 0.0
var air := 0.0
var log_t := 0.0
var hand := 0
var pick_side := 1
var last_side := 1
var dropping := false
var spot := Vector3.ZERO
var wobble := Vector2.ZERO
var misses := 0
var injuries := []
var deaths := []
var street := 32.0
var dir := 0
var swings := 0
var speeds: Array[float] = []
var low := INF
var ground_t := 0.0
var wall_t := 0.0
var peak_dv := 0.0
var last_v := Vector3.ZERO
var last_state := -1
var bottoms := []
var tops := []
var shots := ""
var turns := false
var long := false
var cross := false       # reach across the body for every shot
var next_shot := 2.0
var turn_at := 14.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="): shots = a.substr(8)
		if a == "--turns": turns = true
		if a == "--long": long = true
		if a == "--cross": cross = true
	main.player.attached.connect(func(_p): swings += 1)
	main.player.missed.connect(func(_s, _e): misses += 1)
	main.player.hurt.connect(func(d): injuries.append(snappedf(d, 0.01)))
	main.player.crashed.connect(func(v, w):
		deaths.append([snappedf(t, 0.1), snappedf(v, 0.1), "wall" if w else "ground"])
		_again())
	var s := 5
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="): s = int(a.substr(7))
	seed(s)

func drive(p) -> void:
	var dt := Engine.time_scale / 120.0
	t += dt
	var at: Vector2 = main.city.to_grid(Vector2(p.global_position.x, p.global_position.z))
	if turns and t > turn_at:
		turn_at += 12.0
		dir = (dir + 1) % 4
		var c: float = at.y if dir % 2 == 1 else at.x
		street = roundf((c + (-24.0 if dir < 2 else 24.0) - 32.0) / 64.0) * 64.0 + 32.0
	# Aim for a point further along the street, however it bends.
	var on: Vector2 = [Vector2(street, at.y - 45), Vector2(at.x - 45, street), Vector2(street, at.y + 45), Vector2(at.x + 45, street)][dir]
	on = main.city.to_world(on)
	var f := Vector3(on.x - p.global_position.x, 0, on.y - p.global_position.z).normalized()
	var r := f.cross(Vector3.UP)
	var yaw := atan2(-f.x, -f.z)
	main.cam.yaw = lerp_angle(main.cam.yaw, yaw, 0.03)
	main.cam._idle = 0.0
	main.cam.pitch = lerpf(main.cam.pitch, -0.1, 0.05)
	p.cam_yaw = yaw
	p.move_in = Vector2(clampf(-p.velocity.dot(r) * 0.08, -1, 1), 1)
	p.jump_pressed = false
	p.zip_pressed = false
	var was: Array = p.held.duplicate()
	if p.state == p.SWING:
		air = 0.0
		# A one-tick tap drops the line.
		hand = p.line_side if p.swing_angle() > deg_to_rad(42) or p.line_time > 4.0 else 0
		dropping = hand != 0
	else:
		air += dt
		if dropping:
			hand = 0
			dropping = false
		elif hand != 0 and (not p.aiming() or p.aim_age[p._index(hand)] > 0.45): hand = 0
		elif hand == 0 and t > 1.2 and air > 0.15 and p.velocity.y < 6.0 and p.aim_lock.max() <= 0.0:
			spot = _pick(p, f, r)
			if spot != Vector3.ZERO:
				hand = -pick_side if cross else pick_side
				wobble = Vector2(randfn(0, 1), randfn(0, 1)) * deg_to_rad(1.5)
				air = 0.0
	if p.aiming():
		var d: Vector3 = (spot - main.cam.global_position).normalized()
		main.cam.yaw = lerp_angle(main.cam.yaw, atan2(-d.x, -d.z) + wobble.x, 0.4)
		main.cam.pitch = lerpf(main.cam.pitch, asin(d.y) + wobble.y, 0.4)
	p.held = [hand == -1, hand == 1]
	p.pressed = [p.held[0] and not was[0], p.held[1] and not was[1]]
	if t > 5.0:
		speeds.append(p.velocity.length())
		low = minf(low, p.global_position.y)
		if p.state == p.GROUND: ground_t += dt
		if p.state == p.WALL: wall_t += dt
		if last_state == p.SWING and p.state == p.SWING: peak_dv = maxf(peak_dv, (p.velocity - last_v).length() / dt)
		if last_v.y < 0.0 and p.velocity.y >= 0.0: bottoms.append(snappedf(p.global_position.y, 0.1))
		if last_v.y > 0.0 and p.velocity.y <= 0.0: tops.append(snappedf(p.global_position.y, 0.1))
	last_v = p.velocity
	last_state = p.state
	if shots != "" and t > next_shot:
		next_shot += 1.7
		_shoot()
	if t > (22.0 if shots != "" else 75.0): _finish(p)

## Stands in for a player's eye: look for a wall worth aiming at.
func _pick(p, f: Vector3, r: Vector3) -> Vector3:
	var from: Vector3 = p.global_position + Vector3.UP * 0.6
	var high := clampf((p.global_position.y - 30.0) / 35.0, 0.0, 1.0)
	var best := Vector3.ZERO
	var top := -INF
	for side in [-1, 1]:
		for yaw in [7.0, 12.0, 20.0, 30.0, 45.0]:
			for pitch in [10.0, 15.0, 25.0, 35.0, 46.0, 58.0]:
				var y := deg_to_rad(yaw)
				var e := deg_to_rad(pitch)
				var d: Vector3 = (f * cos(y) + r * side * sin(y)) * cos(e) + Vector3.UP * sin(e)
				var hit: Dictionary = p._ray(from, from + d * (125.0 if long else 78.0))
				if hit.is_empty(): continue
				var l: float = hit.position.distance_to(from)
				var s: float = 2.0 - absf(pitch - lerpf(46.0, 26.0, high)) / 45.0 - absf(l - (lerpf(38.0, 52.0, high) + (45.0 if long else 0.0))) / 40.0 - yaw / 160.0
				if side != last_side: s += 0.3
				if s > top:
					top = s
					best = hit.position
					pick_side = side
	last_side = pick_side
	return best

## Carry on from the same spot after a crash, so one run measures many.
func _again() -> void:
	await get_tree().create_timer(0.3).timeout
	var p = main.player
	var w: Vector2 = main.city.to_world(main.city.to_grid(Vector2(p.global_position.x, p.global_position.z)).snapped(Vector2(64, 64)) + Vector2(32, 32) + [Vector2(0, -128), Vector2(-128, 0), Vector2(0, 128), Vector2(128, 0)][dir])
	p.respawn(Vector3(w.x, 60, w.y))
	hand = 0

func _shoot() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/shot_%04d.png" % [shots, int(t * 10)])

func _finish(p) -> void:
	speeds.sort()
	var sum := 0.0
	for s in speeds: sum += s
	print("misses %d" % misses)
	print("crashes ", deaths, "  injuries ", injuries)
	if FileAccess.file_exists(main.run.path): DirAccess.remove_absolute(ProjectSettings.globalize_path(main.run.path))
	print("swings %d  speed avg %.1f  p10 %.1f  p90 %.1f  max %.1f" % [swings, sum / speeds.size(), speeds[speeds.size() / 10], speeds[speeds.size() * 9 / 10], speeds[-1]])
	print("lowest %.1f  ground %.1fs  wall %.1fs  hard wall hits %d  peak accel %.0f  fps %d" % [low, ground_t, wall_t, p.wall_hits, peak_dv, Engine.get_frames_per_second()])
	print("bottoms ", bottoms)
	print("tops ", tops)
	print("travelled ", (p.global_position - main.START).length())
	get_tree().quit()
