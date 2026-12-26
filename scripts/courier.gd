extends Node3D
## Wren's day job. A parcel waits somewhere ahead; get it onto the lit balcony.
## Throwing it in from far off pays more than walking it over.

signal paid(amount: int, note: String)
signal lost(why: String)

const KINDS := {
	plain = ["Parcel", 4.0, 0.0], fragile = ["Fragile parcel", 2.5, 0.0],
	heavy = ["Heavy parcel", 15.0, 0.0], express = ["Express parcel", 3.0, 45.0] }

var player: CharacterBody3D
var props: Node3D
var city: Node3D
var enabled := true:
	set(v):
		enabled = v
		if not v: clear()
var kind := ""
var parcel: RigidBody3D = null
var goal := Vector3.ZERO
var earned := 0
var delivered := 0
var clock := 0.0
var health := 1.0
var picked := false
var _from := Vector3.ZERO            # where it last left your hand
var _pad: StaticBody3D = null
var _beam: MeshInstance3D
var _wait := 1.5
var _rng := RandomNumberGenerator.new()
var _count := 0

func _ready() -> void:
	_rng.randomize()
	_beam = MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.5
	c.bottom_radius = 0.5
	c.height = 160.0
	c.cap_top = false
	c.cap_bottom = false
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(1.0, 0.65, 0.25, 0.3)
	c.material = m
	_beam.mesh = c
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	add_child(_beam)
	props.thrown.connect(func(it, _s, _v): if it == parcel: _from = player.global_position)
	props.knocked.connect(_on_knock)

func clear() -> void:
	if is_instance_valid(parcel): props.remove(parcel)
	parcel = null
	if is_instance_valid(_pad): _pad.queue_free()
	_pad = null
	kind = ""
	picked = false
	if _beam: _beam.visible = false

func restart() -> void:
	clear()
	earned = 0
	delivered = 0
	_count = 0
	_wait = 1.5

## Where to go now, for the marker.
func mark() -> Vector3:
	return goal if picked else (parcel.global_position if is_instance_valid(parcel) else Vector3.ZERO)

func text() -> String:
	if kind == "": return ""
	var t: String = KINDS[kind][0]
	if not picked: return "%s: pick it up" % t
	if clock > 0.0: t += "  %d s" % ceili(clock)
	if kind == "fragile" and health < 1.0: t += "  %d%% intact" % roundi(health * 100)
	return t + ": throw it onto the lit balcony"

## A street point some blocks from here, roughly the way you are heading.
func _street(dist: float) -> Vector2:
	var h: Vector3 = player.heading().rotated(Vector3.UP, _rng.randf_range(-0.7, 0.7))
	var g: Vector2 = city.to_grid(Vector2(player.global_position.x, player.global_position.z)) + Vector2(h.x, h.z) * dist
	g.x = (floorf(g.x / 64.0) + 0.5) * 64.0        # onto the middle of a street
	return g

func offer() -> bool:
	var g := _street(_rng.randf_range(70, 110))
	var w: Vector2 = city.to_world(g + Vector2(9.6, 0))
	var hit: Dictionary = player._ray(Vector3(w.x, 9, w.y), Vector3(w.x, -1, w.y))
	if hit.is_empty() or hit.position.y > 0.5: return false
	kind = "plain" if _count == 0 else ["plain", "fragile", "heavy", "express"][_rng.randi() % 4]
	parcel = props.make("parcel", Vector3(w.x, 0.3, w.y))
	parcel.keep = true
	parcel.mass = KINDS[kind][1]
	health = 1.0
	clock = 0.0
	picked = false
	_count += 1
	return true

func _find_balcony() -> bool:
	for n in 24:
		var g := _street(_rng.randf_range(130, 230))
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var y := _rng.randf_range(14, 32)
		var a: Vector2 = city.to_world(g)
		var b: Vector2 = city.to_world(g + Vector2(side * 20.0, 0))
		var hit: Dictionary = player._ray(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y))
		if hit.is_empty() or absf(hit.normal.y) > 0.1: continue
		# Both ends of the balcony need wall behind them.
		var n2: Vector3 = hit.normal
		var along := n2.cross(Vector3.UP).normalized()
		var ok := true
		for e in [-2.2, 2.2]:
			var s: Vector3 = hit.position + along * e + n2 * 1.0
			if player._ray(s, s - n2 * 1.6).is_empty(): ok = false
		if not ok or Vector2(a.x - b.x, a.y - b.y).length() < 5.0: continue
		_build_balcony(hit.position, n2, along)
		return true
	return false

func _build_balcony(at: Vector3, out: Vector3, along: Vector3) -> void:
	_pad = StaticBody3D.new()
	add_child(_pad)
	_pad.global_transform = Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)).orthonormalized(), at + out * 1.5)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("ffb23e")
	glow.emission_enabled = true
	glow.emission = Color("ff9a30")
	glow.emission_energy_multiplier = 2.0
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("a89f94")
	for b in [[Vector3.ZERO, Vector3(5, 0.25, 3), stone], [Vector3(0, 0.14, 0), Vector3(3.4, 0.04, 1.9), glow]]:
		_box(b[0], b[1], b[2], b[2] == stone)
	# Rails to stop a good throw rolling off. Which way is out depends on the basis.
	var o := signf(_pad.global_transform.basis.z.dot(out))
	for b in [[Vector3(0, 0.55, 1.45 * o), Vector3(5, 0.9, 0.1)], [Vector3(2.45, 0.55, 0), Vector3(0.1, 0.9, 3)], [Vector3(-2.45, 0.55, 0), Vector3(0.1, 0.9, 3)]]:
		_box(b[0], b[1], stone, true)
	goal = _pad.global_position + Vector3.UP * 0.8

func _box(at: Vector3, size: Vector3, mat: Material, solid: bool) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = at
	_pad.add_child(mi)
	if not solid: return
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	cs.position = at
	_pad.add_child(cs)

func _on_knock(it: RigidBody3D, speed: float) -> void:
	if it != parcel or kind != "fragile" or not picked or speed < 9.0: return
	health = maxf(0.0, health - (speed - 6.0) / 40.0)
	if health <= 0.0: _fail("The parcel broke")

func _fail(why: String) -> void:
	clear()
	_wait = 2.5
	lost.emit(why)

func _physics_process(dt: float) -> void:
	if not enabled or player.state == player.DEAD: return
	if kind == "":
		_wait -= dt
		if _wait <= 0.0 and not offer(): _wait = 0.3
		return
	if not is_instance_valid(parcel):
		_fail("The parcel is gone")
		return
	var at := parcel.global_position
	_beam.visible = true
	_beam.global_position = mark() + Vector3.UP * 80.0
	if not picked:
		if props.held.has(parcel):
			if _find_balcony():
				picked = true
				clock = KINDS[kind][2]
				_from = player.global_position
		elif at.distance_to(player.global_position) > 320.0: _fail("You left the parcel behind")
		return
	if clock > 0.0:
		clock -= dt
		if clock <= 0.0:
			_fail("Too late")
			return
	if at.distance_to(player.global_position) > 160.0 and not props.held.has(parcel):
		_fail("You lost the parcel")
		return
	var l: Vector3 = _pad.global_transform.affine_inverse() * at
	if absf(l.x) < 2.5 and absf(l.z) < 1.6 and l.y > 0.0 and l.y < 1.6 and (parcel.linear_velocity.length() < 6.0 or props.held.has(parcel)): _deliver()

func _deliver() -> void:
	var note := "Delivered"
	var pay := 60.0
	if not props.held.has(parcel):
		var d := _from.distance_to(goal)
		pay += d * 2.0
		if d > 12.0: note = "%d m throw" % roundi(d)
	if kind == "heavy": pay *= 1.5
	elif kind == "fragile": pay *= 0.6 + health
	elif kind == "express": pay += clock * 3.0
	earned += roundi(pay)
	delivered += 1
	clear()
	_wait = 2.0
	paid.emit(roundi(pay), note)
