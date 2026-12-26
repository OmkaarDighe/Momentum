extends Node3D
## Lanternfall: an endless city, built block by block around the player.
##
## Blocks are laid out on a plain grid, then the whole plan is bent, so streets
## curve and blocks differ in size. to_grid() is the bend; the road shader has
## the same formula and the two must match.

const CELL := 64.0
const RADIUS := 8

## Merges geometry for one material in one block into a single mesh.
class Batch:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	func tri(a: Vector3, b: Vector3, d: Vector3, nor: Vector3, col: Color) -> void:
		if (b - a).cross(d - a).dot(nor) > 0.0:
			var t := b
			b = d
			d = t
		v.append(a)
		v.append(b)
		v.append(d)
		for i in 3:
			n.append(nor)
			c.append(col)

var player: CharacterBody3D
var cells := {}
var _queue: Array[Vector2i] = []
var _center := Vector2i(9999, 9999)
var _box := BoxMesh.new()
var _ball := SphereMesh.new()
var _orb := SphereMesh.new()
var _facade: ShaderMaterial
var _road: ShaderMaterial
var _plain := {}
var _ground: MeshInstance3D
var _floor: StaticBody3D
var _cars: MultiMesh
var _car_data := []
var _parked: ArrayMesh
var _lamp: ArrayMesh
var _tank: ArrayMesh
var _heights := FastNoiseLite.new()
var _districts := FastNoiseLite.new()
var _t := 0.0
# The block being built
var _b := {}
var _body: StaticBody3D
var _origin := Vector2.ZERO      # its centre in the world
var _mid := Vector2.ZERO         # its centre on the grid
signal orb_taken

# --- The bend -----------------------------------------------------------------

static func _wave(t: float, a: float, k: float, b: float, l: float, c: float, m: float) -> float:
	return a * (1.0 - cos(t * k)) + b * (1.0 - cos(t * l)) + c * pow(sin(t * m), 3.0)

static func _slope(t: float, a: float, k: float, b: float, l: float, c: float, m: float) -> float:
	var s := sin(t * m)
	return a * k * sin(t * k) + b * l * sin(t * l) + 3.0 * c * m * s * s * cos(t * m)

## World position to street plan. Flat around the start, so that street runs true.
static func to_grid(p: Vector2) -> Vector2:
	var x := p.x - 32.0
	return Vector2(
		p.x + _wave(p.y, 22.0, 0.0137, 5.0, 0.031, 6.0, 0.019) + 10.0 * (1.0 - cos(x * 0.02)),
		p.y + _wave(x, 19.0, 0.0121, 6.0, 0.027, -6.0, 0.0173) + 9.0 * (1.0 - cos(p.y * 0.0217)))

## How to_grid changes at p: x and y hold dGx/dx, dGx/dz, z and w dGz/dx, dGz/dz.
static func jacobian(p: Vector2) -> Vector4:
	var x := p.x - 32.0
	return Vector4(1.0 + 0.2 * sin(x * 0.02), _slope(p.y, 22.0, 0.0137, 5.0, 0.031, 6.0, 0.019),
		_slope(x, 19.0, 0.0121, 6.0, 0.027, -6.0, 0.0173), 1.0 + 0.1953 * sin(p.y * 0.0217))

static func _refine(g: Vector2, w: Vector2, times: int) -> Vector2:
	for i in times:
		var e := to_grid(w) - g
		var j := jacobian(w)
		w -= Vector2(j.w * e.x - j.y * e.y, j.x * e.y - j.z * e.x) / (j.x * j.w - j.y * j.z)
	return w

## Street plan to world.
static func to_world(g: Vector2) -> Vector2:
	var w := g
	for i in 5: w -= (to_grid(w) - g) * 0.8
	return _refine(g, w, 4)

# --- Setup --------------------------------------------------------------------

func _ready() -> void:
	_heights.seed = 7
	_heights.frequency = 0.13
	_districts.seed = 21
	_districts.frequency = 0.09
	_facade = ShaderMaterial.new()
	_facade.shader = load("res://shaders/facade.gdshader")
	_ball.radial_segments = 10
	_ball.rings = 5
	_orb.radius = 0.55
	_orb.height = 1.1
	_orb.radial_segments = 12
	_orb.rings = 6
	for c in [["roof", "8d8078"], ["metal", "5a6470"], ["leaf", "6f8f4e"], ["trunk", "5b4636"], ["walk", "a89f94"]]:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(c[1])
		m.roughness = 0.9
		_plain[c[0]] = m
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("ffd27a")
	glow.emission_enabled = true
	glow.emission = Color("ffb23e")
	glow.emission_energy_multiplier = 3.0
	_plain.glow = glow

	_floor = StaticBody3D.new()
	var body := _floor
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	body.add_child(cs)
	add_child(body)
	_ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2400, 2400)
	_ground.mesh = plane
	_road = ShaderMaterial.new()
	_road.shader = load("res://shaders/street.gdshader")
	_ground.material_override = _road
	add_child(_ground)
	_make_props()
	_make_cars()
	_refresh()
	while not _queue.is_empty(): _build(_queue.pop_front())

func set_lights(windows: float, window_power: float, shops: float, lamps: float) -> void:
	_facade.set_shader_parameter("lit_share", windows)
	_facade.set_shader_parameter("lit_power", window_power)
	_facade.set_shader_parameter("shop_power", shops)
	_road.set_shader_parameter("lamps", lamps)

## Merge boxes into one mesh, one surface per material, so props stay cheap.
func _combine(groups: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for g in groups:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for b in g[1]:
			st.append_from(_box, 0, Transform3D(Basis.from_scale(b[1]), b[0]))
		st.set_material(g[0])
		st.commit(out)
	return out

func _make_props() -> void:
	# The arm reaches toward +X.
	_lamp = _combine([
		[_plain.metal, [[Vector3(-1.8, 3.5, 0), Vector3(0.16, 7, 0.16)], [Vector3(-0.8, 7, 0), Vector3(2.2, 0.12, 0.12)]]],
		[_plain.glow, [[Vector3(0, 6.88, 0), Vector3(0.9, 0.12, 0.3)]]]])
	var legs := []
	for x in [-1.2, 1.2]:
		for z in [-1.2, 1.2]: legs.append([Vector3(x, 1.2, z), Vector3(0.2, 2.4, 0.2)])
	_tank = _combine([[_plain.metal, legs], [_plain.trunk, [[Vector3(0, 3.9, 0), Vector3(3.2, 3.0, 3.2)], [Vector3(0, 5.5, 0), Vector3(3.6, 0.25, 3.6)], [Vector3(0, 5.8, 0), Vector3(2.0, 0.4, 2.0)]]]])

func _make_cars() -> void:
	_cars = MultiMesh.new()
	_cars.transform_format = MultiMesh.TRANSFORM_3D
	_cars.use_colors = true
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.35
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("1d262e")
	glass.roughness = 0.1
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("ff4a30")
	red.emission_enabled = true
	red.emission = Color("ff3a20")
	red.emission_energy_multiplier = 2.0
	_cars.mesh = _combine([
		[mat, [[Vector3(0, -0.12, 0), Vector3(1.9, 0.7, 4.4)], [Vector3(0, 0.78, 0.25), Vector3(1.5, 0.08, 1.9)]]],
		[glass, [[Vector3(0, 0.48, 0.25), Vector3(1.6, 0.55, 2.3)], [Vector3(0, -0.5, 1.35), Vector3(1.94, 0.5, 0.65)], [Vector3(0, -0.5, -1.35), Vector3(1.94, 0.5, 0.65)]]],
		[_plain.glow, [[Vector3(0.65, 0, -2.2), Vector3(0.35, 0.16, 0.08)], [Vector3(-0.65, 0, -2.2), Vector3(0.35, 0.16, 0.08)]]],
		[red, [[Vector3(0.65, 0, 2.2), Vector3(0.35, 0.16, 0.08)], [Vector3(-0.65, 0, 2.2), Vector3(0.35, 0.16, 0.08)]]]])
	_cars.instance_count = 110
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _cars
	mi.extra_cull_margin = 16000.0
	add_child(mi)
	var cols := ["e9dfcf", "d9653b", "2f5d62", "f0b84a", "3a3f4a", "8fa7a0"]
	for i in 110:
		var dir := 1.0 if randf() < 0.5 else -1.0
		var vertical := i % 2 == 0
		var lane := dir * (3.0 if vertical else -3.0)
		# vertical?, across, along, speed, last grid spot, last world spot
		_car_data.append([vertical, (randi() % 8) * CELL + CELL * 0.5 - lane, randf() * 512.0, dir * randf_range(8, 14), Vector2.INF, Vector2.ZERO])
		_cars.set_instance_color(i, Color(cols[randi() % cols.size()]))

## A parked car, in the same shape as the traffic.
func car_mesh() -> ArrayMesh:
	if _parked == null:
		_parked = _cars.mesh.duplicate()
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("2f5d62")
		m.roughness = 0.35
		_parked.surface_set_material(0, m)
	return _parked

# --- Every frame --------------------------------------------------------------

func _physics_process(_d: float) -> void:
	_refresh()
	if not _queue.is_empty(): _build(_queue.pop_front())

func _process(dt: float) -> void:
	_t += dt
	var p := player.global_position
	var at := to_grid(Vector2(p.x, p.z))
	for i in _car_data.size():
		var c: Array = _car_data[i]
		c[2] += c[3] * dt
		var pa := at.x if c[0] else at.y
		var pl := at.y if c[0] else at.x
		var across := wrapf(c[1] - pa, -256.0, 256.0) + pa
		var along := wrapf(c[2] - pl, -256.0, 256.0) + pl
		var g := Vector2(across, along) if c[0] else Vector2(along, across)
		var w: Vector2 = _refine(g, c[5], 1) if g.distance_squared_to(c[4]) < 25.0 else to_world(g)
		c[4] = g
		c[5] = w
		var j := jacobian(w)
		var d := (Vector2(-j.y, j.x) if c[0] else Vector2(j.w, -j.z)) * signf(c[3])
		_cars.set_instance_transform(i, Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), Vector3(w.x, 0.75, w.y)))
	_collect(p)

func _collect(p: Vector3) -> void:
	for x in range(-1, 2):
		for y in range(-1, 2):
			var cell = cells.get(_center + Vector2i(x, y))
			if cell == null: continue
			for o in cell.orbs.duplicate():
				o.scale = Vector3.ONE * (1.0 + sin(_t * 4.0) * 0.12)
				if o.global_position.distance_to(p) < 5.0:
					cell.orbs.erase(o)
					o.queue_free()
					orb_taken.emit()

func _refresh() -> void:
	var p := player.global_position
	var g := to_grid(Vector2(p.x, p.z)) / CELL
	var c := Vector2i(roundi(g.x), roundi(g.y))
	if c == _center: return
	_center = c
	_ground.position = Vector3(p.x, 0, p.z)
	_floor.position = _ground.position      # the physics ground plane is not endless
	for k in cells.keys():
		if maxi(absi(k.x - c.x), absi(k.y - c.y)) > RADIUS + 1:
			cells[k].node.queue_free()
			cells.erase(k)
	_queue.clear()
	for x in range(-RADIUS, RADIUS + 1):
		for y in range(-RADIUS, RADIUS + 1):
			var k := c + Vector2i(x, y)
			if not cells.has(k): _queue.append(k)
	_queue.sort_custom(func(a, b): return (a - c).length_squared() < (b - c).length_squared())

# --- Building one block -------------------------------------------------------

func _is_start(k: Vector2i) -> bool:
	return k == Vector2i.ZERO or k == Vector2i(1, 0)

func _is_park(k: Vector2i) -> bool:
	return not _is_start(k) and posmod(hash(k * 7 + Vector2i(3, 11)), 100) < 7

func _put(mesh: Mesh, mat: Material, pos: Vector3, size := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = size
	_body.add_child(mi)
	return mi

## A spot in this block's plan, bent into place, relative to the block's centre.
func _spot(g: Vector2) -> Vector2:
	return to_world(_mid + g) - _origin

func _rect(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([_spot(r.position), _spot(Vector2(r.end.x, r.position.y)), _spot(r.end), _spot(Vector2(r.position.x, r.end.y))])

func _round(r: Rect2, sides: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in sides:
		var a := TAU * (i + 0.5) / sides
		out.append(_spot(r.get_center() + Vector2(cos(a), sin(a)) * r.size * 0.5))
	return out

func _square(at: Vector2, size: Vector2) -> PackedVector2Array:
	var h := size * 0.5
	return PackedVector2Array([at - h, at + Vector2(h.x, -h.y), at + h, at + Vector2(-h.x, h.y)])

## Grow (or shrink) a footprint by some metres.
func _grow(poly: PackedVector2Array, by: float) -> PackedVector2Array:
	var mid := Vector2.ZERO
	for p in poly: mid += p / poly.size()
	var out := PackedVector2Array()
	for p in poly: out.append(p + (p - mid).normalized() * by)
	return out

## Raise a footprint into a block.
func _prism(mat: String, poly: PackedVector2Array, y0: float, y1: float, col := Color.WHITE, solid := true, under := false) -> void:
	if not _b.has(mat): _b[mat] = Batch.new()
	var b: Batch = _b[mat]
	var mid := Vector2.ZERO
	for p in poly: mid += p / poly.size()
	var pts := PackedVector3Array()
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		var side := Vector2(q.y - p.y, p.x - q.x).normalized()
		if side.dot(p - mid) < 0.0: side = -side
		var n := Vector3(side.x, 0, side.y)
		var a0 := Vector3(p.x, y0, p.y)
		var a1 := Vector3(p.x, y1, p.y)
		var b0 := Vector3(q.x, y0, q.y)
		var b1 := Vector3(q.x, y1, q.y)
		b.tri(a0, b0, b1, n, col)
		b.tri(a0, b1, a1, n, col)
		b.tri(a1, b1, Vector3(mid.x, y1, mid.y), Vector3.UP, col)
		if under: b.tri(a0, b0, Vector3(mid.x, y0, mid.y), Vector3.DOWN, col)
		pts.append(a0)
		pts.append(a1)
	if not solid: return
	var cs := CollisionShape3D.new()
	var s := ConvexPolygonShape3D.new()
	s.points = pts
	cs.shape = s
	_body.add_child(cs)

func _build(k: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(k)
	_b = {}
	_mid = Vector2(k) * CELL
	_origin = to_world(_mid)
	_body = StaticBody3D.new()
	_body.position = Vector3(_origin.x, 0, _origin.y)
	# Pavement follows the curve of the kerb.
	var kerb := PackedVector2Array()
	for e in [[Vector2(-23, -23), Vector2(1, 0)], [Vector2(23, -23), Vector2(0, 1)], [Vector2(23, 23), Vector2(-1, 0)], [Vector2(-23, 23), Vector2(0, -1)]]:
		for i in 5: kerb.append(_spot(e[0] + e[1] * 46.0 * i / 5.0))
	_prism("walk", kerb, 0.0, 0.06, Color.WHITE, false)
	if _is_park(k): _park(rng)
	else: _buildings(k, rng)
	_lamps()
	var arch_x := _street_span(k, rng, true)
	var arch_z := _street_span(k, rng, false)
	if k == Vector2i.ZERO:
		var at := Vector2(32, 0) - _origin
		_prism("metal", _square(at, Vector2(25, 5)), 59.6, 60.4, Color.WHITE, true, true)
		for z in [-2.4, 2.4]: _prism("metal", _square(at + Vector2(0, z), Vector2(25, 0.3)), 58.4, 58.7, Color.WHITE, false, true)

	# A string of lanterns along the arc a good swing follows.
	var orbs := []
	var first := k == Vector2i(0, -1)
	var down_z := rng.randf() < 0.5 or first
	if first or (rng.randf() < 0.4 and not (arch_x if down_z else arch_z)):
		var base := rng.randf_range(12, 26)
		for i in 5:
			var t := (i - 2) / 2.0
			var s := _spot(Vector2(32, t * 22.0) if down_z else Vector2(t * 22.0, 32))
			orbs.append(_put(_orb, _plain.glow, Vector3(s.x, base + t * t * 9.0, s.y)))

	var mesh := ArrayMesh.new()
	for m in _b:
		var b: Batch = _b[m]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b.v
		arrays[Mesh.ARRAY_NORMAL] = b.n
		arrays[Mesh.ARRAY_COLOR] = b.c
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _facade if m == "facade" else _plain[m])
	_put(mesh, null, Vector3.ZERO)
	add_child(_body)
	cells[k] = { node = _body, orbs = orbs }

func _lamps() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _lamp
	mm.instance_count = 8
	# Something for a line to catch: seen by aiming, ignored by everything else.
	var posts := StaticBody3D.new()
	posts.collision_layer = 16
	posts.collision_mask = 0
	_body.add_child(posts)
	var i := 0
	for x in [-1, 1]:
		for z in [-22.0, -7.5, 7.5, 22.0]:
			var s := _spot(Vector2(23.8 * x, z))
			var out := s - _spot(Vector2(20.0 * x, z))
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, atan2(-out.y, out.x)), Vector3(s.x, 0, s.y)))
			var turn := Basis(Vector3.UP, atan2(-out.y, out.x))
			for b in [[Vector3(-1.8, 3.6, 0), Vector3(0.5, 7.2, 0.5)], [Vector3(-0.7, 6.95, 0), Vector3(2.5, 0.5, 0.6)]]:
				var cs := CollisionShape3D.new()
				cs.shape = _box_shape(b[1])
				cs.transform = Transform3D(turn, turn * b[0] + Vector3(s.x, 0, s.y))
				posts.add_child(cs)
			i += 1
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(mi)

var _box_shapes := {}
func _box_shape(size: Vector3) -> BoxShape3D:
	if not _box_shapes.has(size):
		_box_shapes[size] = BoxShape3D.new()
		_box_shapes[size].size = size
	return _box_shapes[size]

## Walls and window style. The style rides along in the colour's alpha.
func _look(k: Vector2i, rng: RandomNumberGenerator) -> Color:
	var brick := ["a9584a", "b9755a", "8f4d44", "c08a66", "7d5a50"]
	var stone := ["d8c2a0", "c9b79c", "e0cfae", "b8a88f", "a89a88"]
	var modern := ["8d9aa0", "6f858f", "a3b1b0", "5f717d", "c3c9c4"]
	var d := _districts.get_noise_2d(k.x, k.y) + rng.randf_range(-0.25, 0.25)
	var set_: Array = brick if d < -0.1 else (stone if d < 0.14 else modern)
	var c := Color(set_[rng.randi() % set_.size()]).lightened(rng.randf_range(0, 0.12)).srgb_to_linear()
	c.a = rng.randf_range(0.66, 1.0) if set_ == modern else rng.randf_range(0.0, 0.6)
	return c

## Cut the block into lots of uneven size.
func _split(r: Rect2, rng: RandomNumberGenerator, out: Array) -> void:
	var long := maxf(r.size.x, r.size.y)
	if long < 24.0 or (long < 32.0 and rng.randf() < 0.45) or (out.is_empty() and long > 39.0 and rng.randf() < 0.14):
		out.append(r)
		return
	var alley := 3.0 if rng.randf() < 0.25 else 0.0
	var t := rng.randf_range(0.34, 0.66)
	if r.size.x >= r.size.y:
		var w := r.size.x * t
		_split(Rect2(r.position, Vector2(w - alley * 0.5, r.size.y)), rng, out)
		_split(Rect2(r.position + Vector2(w + alley * 0.5, 0), Vector2(r.size.x - w - alley * 0.5, r.size.y)), rng, out)
	else:
		var h := r.size.y * t
		_split(Rect2(r.position, Vector2(r.size.x, h - alley * 0.5)), rng, out)
		_split(Rect2(r.position + Vector2(0, h + alley * 0.5), Vector2(r.size.x, r.size.y - h - alley * 0.5)), rng, out)

func _buildings(k: Vector2i, rng: RandomNumberGenerator) -> void:
	var start := _is_start(k)
	var tall := clampf(_heights.get_noise_2d(k.x, k.y) * 1.4 + 0.5, 0.0, 1.0)
	var lots := []
	if start: lots = [Rect2(-20, -20, 40, 40)]
	else: _split(Rect2(-20, -20, 40, 40), rng, lots)
	for lot in lots:
		var col := _look(k, rng)
		var h := 30.0 + tall * 48.0 + pow(rng.randf(), 1.8) * 60.0
		if rng.randf() < 0.05: h += rng.randf_range(50, 90)      # the odd landmark
		if start: h = 78.0
		var slim: float = minf(lot.size.x, lot.size.y)
		var sides := 4
		if not start and slim > 15.0 and rng.randf() < 0.16: sides = [6, 8, 12][rng.randi() % 3]
		var tiers: int = 1 if start else [1, 1, 2, 2, 3][rng.randi() % 5]
		var r: Rect2 = lot
		var y := 0.0
		for i in tiers:
			var top := h if i == tiers - 1 else maxf(20.0, h * (0.5 + 0.25 * i) * rng.randf_range(0.85, 1.1))
			top = maxf(top, y + 5.0)
			# A round tower sits on a square base, so the street stays walled in.
			var poly := _rect(r) if sides == 4 or (i == 0 and tiers > 1) else _round(r, sides)
			_prism("facade", poly, y, top, col)
			_prism("walk", _grow(poly, 0.5), top - 0.78, top + 0.02, Color.WHITE, false, true)
			y = top
			if i < tiers - 1:
				var cut := r.size * rng.randf_range(0.14, 0.3)
				r = Rect2(r.position + cut * Vector2(rng.randf_range(0.2, 0.8), rng.randf_range(0.2, 0.8)), r.size - cut)
		var c := _spot(r.get_center())
		var size := Vector2(minf(rng.randf_range(2.5, 5), r.size.x * 0.4), minf(rng.randf_range(2.5, 5), r.size.y * 0.4))
		_prism("roof", _square(c, size), y, y + rng.randf_range(2, 4))
		var pick := rng.randf()
		if pick < 0.3 and minf(r.size.x, r.size.y) > 14.0:
			var s := _spot(r.position + Vector2(3.4, 3.4))
			_put(_tank, null, Vector3(s.x, y, s.y))
		elif pick < 0.55:
			_prism("metal", _square(c, Vector2(0.3, 0.3)), y, y + rng.randf_range(9, 20), Color.WHITE, false)

## Something over the street beside this block: a building on legs, or a skybridge.
## Returns true if a building now stands there.
func _street_span(k: Vector2i, rng: RandomNumberGenerator, along_z: bool) -> bool:
	var pick := rng.randf()
	# Keep the opening street clear.
	if absi(k.x) <= 1 and k.y >= -3 and k.y <= 1: return false
	var turn := func(r: Rect2) -> Rect2:
		return r if along_z else Rect2(Vector2(r.position.y, r.position.x), Vector2(r.size.y, r.size.x))
	if pick < 0.11:
		var deep := rng.randf_range(10, 22)
		var from := rng.randf_range(-18, 18 - deep)
		var low := rng.randf_range(15, 24)
		var poly := _rect(turn.call(Rect2(20.3, from, 23.4, deep)))
		var top := low + rng.randf_range(16, 55)
		_prism("facade", poly, low, top, _look(k, rng), true, true)
		_prism("walk", _grow(poly, 0.5), top - 0.78, top + 0.02, Color.WHITE, false, true)
		for x in [20.6, 41.9]:
			for z in [from + 0.3, from + deep - 1.8]: _prism("walk", _rect(turn.call(Rect2(x, z, 1.5, 1.5))), 0.0, low)
		return true
	var next := k + (Vector2i(1, 0) if along_z else Vector2i(0, 1))
	if pick < 0.24 and not _is_park(k) and not _is_park(next):
		var low := rng.randf_range(12, 15.5)
		var at := rng.randf_range(-15, 10)
		_prism("facade", _rect(turn.call(Rect2(17.5, at, 29, 4.5))), low, low + 4.0, _look(k, rng), true, true)
	return false

func _park(rng: RandomNumberGenerator) -> void:
	_prism("leaf", _rect(Rect2(-20, -20, 40, 40)), 0.06, 0.12, Color.WHITE, false)
	for i in 12:
		var g := _spot(Vector2(rng.randf_range(-17, 17), rng.randf_range(-17, 17)))
		var s := rng.randf_range(4, 7)
		_prism("trunk", _square(g, Vector2(0.5, 0.5)), 0.0, 4.0, Color.WHITE, false)
		_put(_ball, _plain.leaf, Vector3(g.x, 3 + s * 0.4, g.y), Vector3(s, s, s))
