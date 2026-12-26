extends Node3D
## Loose things you can grab, carry and throw. Each hand works alone. A light
## thing flies into the hand that fires at it; a heavy one needs both hands; a car
## only ever takes a line. Collision layers: 1 city, 2 player, 4 props, 8 props
## that stop the player, 16 lamp posts.

signal grabbed(item: RigidBody3D, side: int)
signal thrown(item: RigidBody3D, side: int, speed: float)
signal knocked(item: RigidBody3D, speed: float)
signal broke(item: RigidBody3D)

const REACH := 45.0
const LIFT_MAX := 110.0              # heavier than this and it never leaves the ground
const TWO_HANDS := 20.0              # from this mass up it takes both
const BODY_MASS := 70.0
const NEAR := 2                      # blocks around you that have loose things

## A prop. `span` is its rough width, `tough` the impact speed that breaks it.
class Item extends RigidBody3D:
	var kind := ""
	var span := 0.4
	var tough := INF
	var block := Vector2i.ZERO
	var keep := false                # never tidied away: the courier's parcel
	var look: Node3D
	var was := Transform3D.IDENTITY
	var now := Transform3D.IDENTITY
	var speed_was := 0.0
	var hot := 0.0                   # seconds since it was thrown, counting down

var player: CharacterBody3D
var cam: Camera3D
var city: Node3D
var body: Node3D
var held := [null, null]             # what each hand has, left then right
var line := [0.0, 0.0]               # line still out between hand and thing
var aimed: Item = null
var items: Array[Item] = []
var active := true
var _blocks := {}
var _kinds := {}
var _mats := {}
var _last_grip := [Vector3.ZERO, Vector3.ZERO]
var _flick := [Vector3.ZERO, Vector3.ZERO]

func _ready() -> void:
	for c in [["wood", "a9794c"], ["plank", "7d5534"], ["cone", "f26a2a"], ["white", "eee8dc"], ["green", "3f7a58"], ["bin", "3b5a4c"],
			["metal", "6a7480"], ["rubber", "20242a"], ["ball", "d8483e"], ["bag", "2a2d33"], ["mint", "8fc7b5"], ["card", "c79a63"], ["tape", "f0e2c4"]]:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c[1])
		m.roughness = 0.35 if c[0] in ["metal", "mint", "bag"] else 0.8
		_mats[c[0]] = m
	var g := StandardMaterial3D.new()
	g.albedo_color = Color(0.3, 0.6, 0.42, 0.75)
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.roughness = 0.05
	_mats.glass = g
	# kind: mass, span, breaks at, collision box, parts [shape, material, position, size]
	_kinds = {
		bottle = [0.6, 0.12, 9.0, Vector3(0.1, 0.32, 0.1), [["cyl", "glass", Vector3(0, -0.05, 0), Vector3(0.09, 0.21, 0.09)], ["cyl", "glass", Vector3(0, 0.1, 0), Vector3(0.035, 0.1, 0.035)], ["cyl", "white", Vector3(0, 0.155, 0), Vector3(0.04, 0.02, 0.04)]]],
		ball = [0.7, 0.3, INF, Vector3(0.3, 0.3, 0.3), [["ball", "ball", Vector3.ZERO, Vector3(0.3, 0.3, 0.3)]]],
		cone = [3.0, 0.4, INF, Vector3(0.4, 0.6, 0.4), [["box", "rubber", Vector3(0, -0.28, 0), Vector3(0.4, 0.04, 0.4)], ["cone", "cone", Vector3(0, 0.02, 0), Vector3(0.3, 0.56, 0.3)], ["cyl", "white", Vector3(0, 0.02, 0), Vector3(0.19, 0.09, 0.19)]]],
		bag = [5.0, 0.5, INF, Vector3(0.5, 0.5, 0.5), [["ball", "bag", Vector3(0, -0.03, 0), Vector3(0.56, 0.5, 0.52)], ["cone", "bag", Vector3(0, 0.25, 0), Vector3(0.16, 0.16, 0.16)]]],
		sign = [6.0, 0.6, INF, Vector3(0.6, 1.0, 0.14), [["box", "wood", Vector3(0, 0, 0.04), Vector3(0.6, 1.0, 0.03)], ["box", "wood", Vector3(0, 0, -0.04), Vector3(0.6, 1.0, 0.03)], ["box", "green", Vector3(0, 0.08, 0.058), Vector3(0.5, 0.66, 0.01)], ["box", "green", Vector3(0, 0.08, -0.058), Vector3(0.5, 0.66, 0.01)]]],
		crate = [9.0, 0.6, 15.0, Vector3(0.6, 0.6, 0.6), _crate_parts()],
		bin = [35.0, 0.6, INF, Vector3(0.62, 1.05, 0.7), [["box", "bin", Vector3(0, -0.05, 0), Vector3(0.58, 0.86, 0.64)], ["box", "bin", Vector3(0, 0.44, 0.0), Vector3(0.64, 0.09, 0.72)], ["box", "metal", Vector3(0, 0.36, 0.36), Vector3(0.5, 0.04, 0.05)], ["wheel", "rubber", Vector3(0.27, -0.44, 0.26), Vector3(0.18, 0.06, 0.18)], ["wheel", "rubber", Vector3(-0.27, -0.44, 0.26), Vector3(0.18, 0.06, 0.18)]]],
		bench = [45.0, 1.7, INF, Vector3(1.8, 0.8, 0.6), [["box", "wood", Vector3(0, 0.02, 0.05), Vector3(1.8, 0.05, 0.42)], ["box", "wood", Vector3(0, 0.3, -0.23), Vector3(1.8, 0.22, 0.05)], ["box", "metal", Vector3(0.75, -0.2, 0), Vector3(0.06, 0.4, 0.5)], ["box", "metal", Vector3(-0.75, -0.2, 0), Vector3(0.06, 0.4, 0.5)], ["box", "metal", Vector3(0.75, 0.2, -0.25), Vector3(0.06, 0.4, 0.04)], ["box", "metal", Vector3(-0.75, 0.2, -0.25), Vector3(0.06, 0.4, 0.04)]]],
		scooter = [80.0, 1.2, INF, Vector3(0.45, 1.0, 1.6), [["box", "mint", Vector3(0, -0.22, 0.05), Vector3(0.32, 0.08, 0.7)], ["box", "mint", Vector3(0, 0.0, 0.45), Vector3(0.34, 0.36, 0.6)], ["box", "rubber", Vector3(0, 0.22, 0.42), Vector3(0.3, 0.09, 0.62)], ["box", "mint", Vector3(0, 0.1, -0.42), Vector3(0.36, 0.66, 0.08)], ["box", "metal", Vector3(0, 0.46, -0.46), Vector3(0.62, 0.04, 0.05)], ["wheel", "rubber", Vector3(0, -0.29, 0.58), Vector3(0.42, 0.12, 0.42)], ["wheel", "rubber", Vector3(0, -0.29, -0.58), Vector3(0.42, 0.12, 0.42)]]],
		car = [900.0, 2.0, INF, Vector3(1.9, 1.35, 4.4), []],
		parcel = [4.0, 0.45, INF, Vector3(0.46, 0.36, 0.46), [["box", "card", Vector3.ZERO, Vector3(0.46, 0.36, 0.46)], ["box", "tape", Vector3.ZERO, Vector3(0.09, 0.366, 0.466)], ["box", "tape", Vector3.ZERO, Vector3(0.466, 0.366, 0.09)]]],
	}

func _crate_parts() -> Array:
	var out := [["box", "wood", Vector3.ZERO, Vector3(0.56, 0.56, 0.56)]]
	for a in [-0.27, 0.27]:
		for b in [-0.27, 0.27]:
			out.append(["box", "plank", Vector3(a, 0, b), Vector3(0.07, 0.6, 0.07)])
			out.append(["box", "plank", Vector3(0, a, b), Vector3(0.6, 0.07, 0.07)])
			out.append(["box", "plank", Vector3(a, b, 0), Vector3(0.07, 0.07, 0.6)])
	return out

func make(kind: String, at: Vector3, yaw := 0.0) -> Item:
	var d: Array = _kinds[kind]
	var it := Item.new()
	it.kind = kind
	it.mass = d[0]
	it.span = d[1]
	it.tough = d[2]
	it.collision_layer = 4 | (8 if kind == "car" else 0)
	it.collision_mask = 1 | 4
	it.continuous_cd = d[0] < 20.0
	it.angular_damp = 0.6
	it.linear_damp = 0.05
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.7 if kind == "ball" else 0.15
	pm.friction = 0.7
	it.physics_material_override = pm
	var cs := CollisionShape3D.new()
	if kind == "ball":
		var s := SphereShape3D.new()
		s.radius = 0.15
		cs.shape = s
	else:
		var s := BoxShape3D.new()
		s.size = d[3]
		cs.shape = s
	it.add_child(cs)
	it.look = Node3D.new()
	it.look.top_level = true
	it.add_child(it.look)
	if kind == "car":
		var mi := MeshInstance3D.new()
		mi.mesh = city.car_mesh()
		mi.position.y = 0.0
		it.look.add_child(mi)
	for p in d[4]:
		var mi := MeshInstance3D.new()
		mi.mesh = _shape(p[0])
		mi.material_override = _mats[p[1]]
		mi.position = p[2]
		mi.scale = p[3]
		if p[0] == "wheel":
			mi.basis = Basis(Vector3.BACK, PI / 2) * Basis.from_scale(p[3])
		it.look.add_child(mi)
	it.position = at
	it.rotation.y = yaw
	add_child(it)
	it.was = it.global_transform
	it.now = it.was
	it.look.global_transform = it.now
	items.append(it)
	return it

var _shapes := {}
func _shape(n: String) -> Mesh:
	if _shapes.has(n): return _shapes[n]
	var m: Mesh
	if n == "box": m = BoxMesh.new()
	elif n == "ball":
		m = SphereMesh.new()
	else:
		m = CylinderMesh.new()
		m.height = 1.0
		m.top_radius = 0.07 if n == "cone" else 0.5
		m.bottom_radius = 0.5
		m.radial_segments = 20
	_shapes[n] = m
	return m

# --- Where they are -------------------------------------------------------------

func _spread() -> void:
	if not active: return
	var g: Vector2 = city.to_grid(Vector2(player.global_position.x, player.global_position.z)) / 64.0
	var c := Vector2i(roundi(g.x), roundi(g.y))
	for k in _blocks.keys():
		if maxi(absi(k.x - c.x), absi(k.y - c.y)) > NEAR + 1: _blocks.erase(k)
	for it in items.duplicate():
		if it.keep or held.has(it): continue
		if it.global_position.y < -20.0 or it.global_position.distance_to(player.global_position) > 64.0 * (NEAR + 2): remove(it)
	for x in range(-NEAR, NEAR + 1):
		for y in range(-NEAR, NEAR + 1):
			var k := c + Vector2i(x, y)
			if not _blocks.has(k) and city.cells.has(k):
				_blocks[k] = true
				_fill(k)
				return                       # one block at a time, so it never hitches

func _fill(k: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(k * 31 + Vector2i(5, 9))
	var mid := Vector2(k) * 64.0
	var street := ["bottle", "cone", "bag", "sign", "crate", "bin", "bench", "scooter", "ball", "cone", "crate"]
	for i in rng.randi_range(5, 8):
		var along := rng.randf_range(-19, 19)
		var side := 21.7 if rng.randf() < 0.5 else -21.7
		var g := Vector2(side, along) if rng.randf() < 0.5 else Vector2(along, side)
		_place(street[rng.randi() % street.size()], city.to_world(mid + g), 0.0, rng)
	for i in rng.randi_range(0, 2):
		var along := rng.randf_range(-16, 16)
		var w: Vector2 = city.to_world(mid + Vector2(25.0, along))
		var to: Vector2 = city.to_world(mid + Vector2(25.0, along + 1.0)) - w
		_place("car", w, 0.0, rng, atan2(to.x, to.y))
	# And some up on the roofs, where you spend your time.
	for i in rng.randi_range(2, 4):
		var w: Vector2 = city.to_world(mid + Vector2(rng.randf_range(-16, 16), rng.randf_range(-16, 16)))
		var hit: Dictionary = player._ray(Vector3(w.x, 300, w.y), Vector3(w.x, 2, w.y))
		if not hit.is_empty() and hit.normal.y > 0.9:
			_place(["crate", "bottle", "crate", "ball", "bin"][rng.randi() % 5], w, hit.position.y, rng)
	if k == Vector2i.ZERO:
		for s in [["crate", 27.5, 0.6], ["crate", 27.4, -0.4], ["ball", 36.0, 0.2], ["bottle", 36.7, -0.8], ["cone", 37.4, 1.2], ["crate", 27.5, 0.61, 0.62]]:
			_place(s[0], Vector2(s[1], s[2]), 60.4 + (s[3] if s.size() > 3 else 0.0), rng, 0.0)

func _place(kind: String, w: Vector2, y: float, rng: RandomNumberGenerator, yaw := -1.0) -> void:
	var size: Vector3 = _kinds[kind][3]
	var at := Vector3(w.x, y + size.y * 0.5 + 0.02, w.y)
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = size * 0.96
	q.shape = b
	if yaw < 0.0: yaw = rng.randf() * TAU
	q.transform = Transform3D(Basis(Vector3.UP, yaw), at + Vector3.UP * 0.03)
	q.collision_mask = 1 | 4
	if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty(): return
	make(kind, at, yaw).sleeping = true

func remove(it: Item) -> void:
	for i in 2:
		if held[i] == it: held[i] = null
	if aimed == it: aimed = null
	items.erase(it)
	it.queue_free()

func reset() -> void:
	let_go(0)
	let_go(1)
	for it in items.duplicate():
		if not it.keep: remove(it)
	_blocks.clear()

# --- Hands ----------------------------------------------------------------------

func lifted(i: int) -> bool:
	var it: Item = held[i]
	if it == null or it.mass > LIFT_MAX: return false
	return it.mass < TWO_HANDS or held[0] == held[1]

## Held close, rather than still on its way in or being towed.
func carrying(i: int) -> bool: return lifted(i) and line[i] <= 0.0

## Kilos you are carrying.
func load_mass() -> float:
	var m := 0.0
	for i in 2:
		if carrying(i) and not (i == 1 and held[0] == held[1]): m += held[i].mass
	return m

## The thing under the crosshair. Small things far away get a little forgiveness;
## anything behind a wall gets none.
func look_for() -> Item:
	aimed = null
	var from: Vector3 = player.cam_pos + player.cam_dir * maxf(0.0, (player.global_position - player.cam_pos).dot(player.cam_dir) - 0.4)
	var hit: Dictionary = player._ray(from, from + player.cam_dir * REACH, 1 | 4)
	if not hit.is_empty() and hit.collider is Item:
		aimed = hit.collider
		return aimed
	var best := 1.0
	for it in items:
		var to := it.global_position - from
		var d := to.length()
		if d > REACH or d < 0.05 or it.mass > LIFT_MAX: continue
		var ang := to.angle_to(player.cam_dir)
		# ASSIST: about a degree at range, more within arm's length.
		var ok := deg_to_rad(1.3) + (it.span * 0.5 + (0.35 if d < 4.0 else 0.0)) / maxf(d, 0.6)
		if ang / ok >= best: continue
		var wall: Dictionary = player._ray(from, it.global_position)
		if not wall.is_empty() and wall.position.distance_to(it.global_position) > it.span: continue
		best = ang / ok
		aimed = it
	return aimed

func grab(i: int) -> void:
	var it := aimed
	if it == null: return
	held[i] = it
	line[i] = it.global_position.distance_to(player.global_position)
	if line[i] < 3.0 and it.mass < TWO_HANDS: line[i] = 0.0
	it.sleeping = false
	it.add_collision_exception_with(player)
	_last_grip[i] = grip_point(i)
	_flick[i] = Vector3.ZERO
	grabbed.emit(it, -1 if i == 0 else 1)

func let_go(i: int) -> void:
	var it: Item = held[i]
	if it == null: return
	held[i] = null
	line[i] = 0.0
	if held[1 - i] != it:
		it.gravity_scale = 1.0
		it.angular_damp = 0.6
		it.hot = 6.0                 # out of your hand first, before you can kick it
		it.remove_collision_exception_with(player)

## Let it fall, without the lift of a hand that was starting to wind up.
func drop(i: int) -> void:
	var it: Item = held[i]
	if lifted(i): it.linear_velocity = player.velocity + (it.linear_velocity - player.velocity).limit_length(1.0)
	let_go(i)
	if held[1 - i] == it: let_go(1 - i)

## Throw at the crosshair. Your own motion is added, and so is a flick of the view.
func throw(i: int, charge: float) -> void:
	var it: Item = held[i]
	if it == null: return
	var both: bool = held[0] == held[1]
	var strong := lerpf(0.55, 1.0, charge)
	if not carrying(i):
		# Still on the line: a yank toward you instead.
		var to: Vector3 = (player.global_position + Vector3.UP * 2.0 - it.global_position).normalized()
		it.apply_central_impulse(to * minf(it.mass * 14.0, 2200.0) * strong)
		player.velocity -= to * minf(it.mass * 14.0, 350.0) / BODY_MASS * strong
		let_go(i)
		return
	var speed := sqrt(2.0 * (5600.0 if both else 1400.0) / (it.mass + 1.5)) * strong
	# Aim from the object itself, so it goes where the crosshair is and not beside it.
	var hit: Dictionary = player._ray(player.cam_pos, player.cam_pos + player.cam_dir * 60.0, 1)
	var mark: Vector3 = hit.position if not hit.is_empty() else player.cam_pos + player.cam_dir * 60.0
	var dir := (mark - it.global_position).normalized()
	if mark.distance_to(it.global_position) < 2.5: dir = player.cam_dir
	var flick: Vector3 = _flick[i].limit_length(9.0) * 0.6
	let_go(i)
	if both: let_go(1 - i)
	it.linear_velocity = player.velocity + dir * speed + flick
	it.angular_velocity = cam.global_transform.basis * Vector3(-7.0, 1.5, 0) / (1.0 + it.mass * 0.05)
	it.hot = 6.0
	player.velocity -= dir * speed * minf(it.mass / BODY_MASS, 0.8) * 0.4
	thrown.emit(it, -1 if i == 0 else 1, speed)

## Where a carried thing should be: out in front, on its hand's side.
func hold_point(i: int) -> Vector3:
	var it: Item = held[i]
	var s := -1.0 if i == 0 else 1.0
	var at := Vector3(s * (0.3 + it.span * 0.4), -0.3 - it.span * 0.4, -0.6 - it.span * 0.45)
	if held[0] == held[1]: at = Vector3(0, -0.72, -0.85 - minf(it.span, 1.0) * 0.35)
	if player.aim[i]: at += Vector3(s * 0.16 if held[0] != held[1] else 0.0, 0.16, 0.16)
	return player.global_position + (cam.global_position - player.render_pos) + cam.global_transform.basis * at

## The spot on the thing where the hand sits.
func grip_point(i: int) -> Vector3:
	var it: Item = held[i]
	var s := -1.0 if i == 0 else 1.0
	var right := cam.global_transform.basis.x
	if line[i] > 0.0:
		return cam.global_position + (it.now.origin - cam.global_position).normalized() * 0.6 + right * s * 0.1
	var wide := minf(it.span * 0.5, 0.42) if held[0] == held[1] else 0.0
	if wide == 0.0:
		# Small things sit in the fist; bigger ones are held by the near edge.
		var big := minf(it.span, 0.6)
		return it.look.global_position + cam.global_transform.basis * Vector3(s * big * 0.12, big * 0.2, 0.06 + big * 0.42)
	return it.look.global_position + right * s * wide + cam.global_transform.basis * Vector3(0, 0.25, 0.3)

func _physics_process(dt: float) -> void:
	_spread()
	if player.state == player.DEAD:
		for i in 2: let_go(i)
	for i in 2:
		if held[i] == null: continue
		if i == 1 and held[0] == held[1] and lifted(1):
			line[1] = line[0]
			continue
		_pull(i, dt)
	for it in items:
		it.was = it.now
		it.now = it.global_transform
		if it.sleeping: continue
		it.hot = maxf(0.0, it.hot - dt)
		_bump(it)
		_kick(it)

func _pull(i: int, dt: float) -> void:
	var it: Item = held[i]
	var from := it.global_position
	it.sleeping = false
	if lifted(i):
		var goal := hold_point(i)
		var to := goal - from
		var want: Vector3
		var firm := 1.0
		if line[i] > 0.0:
			# Coming in on the line.
			var fast := minf(16.0 + to.length() * 1.6, 55.0) / (1.0 + it.mass * 0.012)
			want = player.velocity + to.normalized() * fast
			firm = 1.0 - exp(-10.0 * dt)
			line[i] = to.length()
			if to.length() < 1.3: line[i] = 0.0
		else:
			# Weight shows as lag: a bottle sticks to the hand, a bin wallows after it.
			var stiff := 26.0 / (1.0 + it.mass * 0.03)
			want = player.velocity + to * stiff
			firm = 1.0 - exp(-60.0 / (1.0 + it.mass * 0.05) * dt)
			if to.length() > 5.0:
				let_go(i)
				if held[1 - i] == it: let_go(1 - i)
				return
			var turn := (it.global_transform.basis.inverse() * Basis(Vector3.UP, cam.yaw)).orthonormalized().get_rotation_quaternion()
			var axis := turn.get_axis() if absf(turn.w) < 0.9999 else Vector3.UP
			it.angular_velocity = it.angular_velocity.lerp(it.global_transform.basis * axis * wrapf(turn.get_angle(), -PI, PI) * 7.0, 1.0 - exp(-12.0 * dt))
			var k := player.global_position
			_flick[i] = _flick[i].lerp((goal - k - _last_grip[i]) / maxf(dt, 0.0001), 1.0 - exp(-18.0 * dt))
			_last_grip[i] = goal - k
		it.gravity_scale = 0.0
		it.angular_damp = 4.0
		it.linear_velocity = it.linear_velocity.lerp(want, firm)
		return
	# Too heavy: a line under tension. It drags the thing, and it drags you.
	it.gravity_scale = 1.0
	var to := player.global_position - from
	var d := to.length()
	line[i] = maxf(2.5, move_toward(line[i], minf(line[i], d), 30.0 * dt) - 5.0 * dt)
	if d <= line[i]: return
	var dir := to / d
	var apart: float = maxf(0.0, (player.velocity - it.linear_velocity).dot(dir))
	var force := clampf((d - line[i]) * 900.0 + apart * 160.0, 0.0, 3200.0)
	it.apply_force(dir * force, Vector3.UP * 0.2)
	player.velocity -= dir * minf(force / BODY_MASS, 26.0) * dt

## Notice hits by the sudden loss of speed.
func _bump(it: Item) -> void:
	var speed := it.linear_velocity.length()
	var lost := it.speed_was - speed
	it.speed_was = speed
	if held.has(it): return
	if lost < 2.5: return
	knocked.emit(it, lost)
	if lost > it.tough:
		_shatter(it)
		broke.emit(it)
		remove(it)

## Running or flying into light things sends them tumbling.
func _kick(it: Item) -> void:
	if held.has(it) or it.mass > LIFT_MAX or it.hot > 5.7: return
	var to := it.global_position - player.global_position
	to.y *= 0.55
	if to.length() > 0.55 + it.span * 0.5: return
	var into: float = (player.velocity - it.linear_velocity).dot(to.normalized())
	if into < 1.0: return
	var share := BODY_MASS / (BODY_MASS + it.mass)
	it.linear_velocity += (to.normalized() + Vector3.UP * 0.25) * into * share
	it.angular_velocity += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * into * 0.5 * share

func wake_near() -> void:
	for it in items:
		if it.sleeping and it.global_position.distance_squared_to(player.global_position) < 4.0: it.sleeping = false

func _shatter(it: Item) -> void:
	var p := CPUParticles3D.new()
	p.mesh = _shape("box")
	p.material_override = _mats["glass" if it.kind == "bottle" else "wood"]
	p.amount = 18
	p.lifetime = 1.1
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 7.0
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	p.scale_amount_min = 0.03 if it.kind == "bottle" else 0.07
	p.scale_amount_max = 0.06 if it.kind == "bottle" else 0.16
	p.gravity = Vector3(0, -14, 0)
	add_child(p)
	p.global_position = it.global_position
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)

func _process(_dt: float) -> void:
	# Same hand-made smoothing as the player, so carried things don't shiver.
	wake_near()
	var f := Engine.get_physics_interpolation_fraction()
	for it in items:
		if it.sleeping and it.was == it.now: continue
		it.look.global_transform = it.was.interpolate_with(it.now, f)
