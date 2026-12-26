extends Node
## Everything is synthesized at startup, so there are no audio files.

const RATE := 22050
var player: CharacterBody3D
var _wind: AudioStreamPlayer
var _shoot: AudioStreamPlayer
var _thump: AudioStreamPlayer
var _chime: AudioStreamPlayer
var _step: AudioStreamPlayer
var _creak: AudioStreamPlayer
var _crash: AudioStreamPlayer
var _focus: AudioStreamPlayer
var _whiff: AudioStreamPlayer
var _glass: AudioStreamPlayer
var _wood: AudioStreamPlayer
var _clank: AudioStreamPlayer
var _near := 0.0
var _loaded := false

func _wav(n: int, f: Callable, loop := false) -> AudioStreamPlayer:
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n: data.encode_s16(i * 2, int(clampf(f.call(i / float(RATE)), -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	var p := AudioStreamPlayer.new()
	p.stream = w
	add_child(p)
	return p

func _ready() -> void:
	# Wind: smoothed noise, cross-faded so the loop has no click.
	var n := RATE * 3
	var raw := PackedFloat32Array()
	var lp := 0.0
	for i in n + 4000:
		lp += (randf_range(-1, 1) - lp) * 0.09
		raw.append(lp)
	_wind = _wav(n, func(t):
		var i := int(round(t * RATE))
		var k := clampf(i / 4000.0, 0.0, 1.0)
		return (raw[i] * k + (raw[n + i] * (1.0 - k) if i < 4000 else 0.0)) * 2.2, true)
	_wind.volume_db = -60.0
	_wind.play()
	_shoot = _wav(4400, func(t): return (randf_range(-0.5, 0.5) + sin(t * TAU * (1500.0 - t * 5500.0))) * 0.4 * exp(-t * 26.0))
	_thump = _wav(5000, func(t): return sin(t * TAU * 62.0) * exp(-t * 20.0) + randf_range(-0.2, 0.2) * exp(-t * 60.0))
	_chime = _wav(9000, func(t): return (sin(t * TAU * 660.0) + 0.5 * sin(t * TAU * 1320.0)) * 0.3 * exp(-t * 11.0))
	_step = _wav(2200, func(t): return sin(t * TAU * 85.0) * 0.5 * exp(-t * 60.0) + randf_range(-0.35, 0.35) * exp(-t * 75.0))
	_creak = _wav(7000, func(t): return sin(t * TAU * (150.0 + 60.0 * t) + 3.0 * sin(t * TAU * 37.0)) * 0.35 * exp(-t * 9.0) * minf(t * 60.0, 1.0))
	_focus = _wav(9000, func(t): return sin(t * TAU * (150.0 - t * 180.0)) * 0.5 * exp(-t * 7.0) * minf(t * 80.0, 1.0))
	_whiff = _wav(5000, func(t): return randf_range(-0.4, 0.4) * exp(-t * 18.0) * minf(t * 50.0, 1.0))
	_crash = _wav(12000, func(t): return sin(t * TAU * (70.0 - t * 60.0)) * 0.9 * exp(-t * 8.0) + randf_range(-0.7, 0.7) * exp(-t * 30.0))
	player.crashed.connect(func(_v, _w):
		_crash.volume_db = 0.0
		_hit(_crash, 0.8))
	player.hurt.connect(func(d):
		_crash.volume_db = lerpf(-14.0, -4.0, d)
		_hit(_crash, 1.2))
	_glass = _wav(9000, func(t): return (sin(t * TAU * 3100.0) + sin(t * TAU * 4370.0) + randf_range(-1.4, 1.4)) * 0.3 * exp(-t * 16.0))
	_wood = _wav(5000, func(t): return sin(t * TAU * 210.0) * 0.6 * exp(-t * 45.0) + randf_range(-0.4, 0.4) * exp(-t * 55.0))
	_clank = _wav(9000, func(t): return (sin(t * TAU * 523.0) + 0.7 * sin(t * TAU * 1391.0) + 0.4 * sin(t * TAU * 2217.0)) * 0.3 * exp(-t * 14.0))
	_focus.volume_db = -9.0
	_whiff.volume_db = -12.0
	player.aim_started.connect(func(): _hit(_focus, 1.0))
	player.missed.connect(func(_s, _e): _hit(_whiff, 0.7))
	_step.volume_db = -11.0
	_creak.volume_db = -13.0
	_shoot.volume_db = -10.0
	_thump.volume_db = -8.0
	_chime.volume_db = -12.0
	player.attached.connect(func(_p): _hit(_shoot, randf_range(0.9, 1.1)))
	player.zipped.connect(func(): _hit(_shoot, 0.75))
	player.landed.connect(func(i):
		_thump.volume_db = lerpf(-20.0, -3.0, clampf(i / 30.0, 0.0, 1.0))
		_hit(_thump, randf_range(0.85, 1.05)))

func _hit(p: AudioStreamPlayer, pitch: float) -> void:
	p.pitch_scale = pitch
	p.play()

func step() -> void:
	_hit(_step, randf_range(0.85, 1.15))

func grab() -> void: _hit(_step, 0.7)

func throw() -> void: _hit(_whiff, randf_range(1.0, 1.2))

func _far(at: Vector3) -> float: return -minf(at.distance_to(player.global_position) * 0.6, 40.0)

func knock(it: RigidBody3D, speed: float) -> void:
	var p := _clank if it.kind in ["bin", "bench", "scooter", "car", "bottle"] else _wood
	p.volume_db = lerpf(-24.0, -6.0, clampf(speed / 18.0, 0.0, 1.0)) + _far(it.global_position)
	_hit(p, randf_range(0.85, 1.15) / (1.0 + it.mass * 0.004))

func smash(it: RigidBody3D) -> void:
	var p := _glass if it.kind == "bottle" else _wood
	p.volume_db = -5.0 + _far(it.global_position)
	_hit(p, randf_range(0.8, 1.1) if it.kind == "bottle" else 0.6)

func chime(count: int) -> void:
	_hit(_chime, pow(2.0, [0, 2, 4, 7, 9][count % 5] / 12.0))

func _process(dt: float) -> void:
	var k := clampf(player.velocity.length() / 55.0, 0.0, 1.0)
	# Air roars back at you off nearby walls.
	var side: Vector3 = player.heading().cross(Vector3.UP) * 9.0
	var close := 0.0
	for s in [side, -side]:
		var h: Dictionary = player._ray(player.global_position, player.global_position + s)
		if not h.is_empty(): close = maxf(close, 1.0 - h.position.distance_to(player.global_position) / 9.0)
	_near = lerpf(_near, close, 1.0 - exp(-10.0 * dt))
	# The line groans once as it takes your weight.
	var now: bool = player.state == player.SWING and player.tension > 45.0 or player.state == player.SLING and player.sling_pull > 0.3
	if now and not _loaded: _hit(_creak, randf_range(0.85, 1.15))
	_loaded = now or (_loaded and player.state in [player.SWING, player.SLING])
	_wind.volume_db = lerpf(_wind.volume_db, linear_to_db(0.002 + k * k * (0.55 + _near * 0.6)), 1.0 - exp(-6.0 * dt))
	_wind.pitch_scale = lerpf(0.6, 1.5, k) * lerpf(0.45, 1.0, Engine.time_scale)
