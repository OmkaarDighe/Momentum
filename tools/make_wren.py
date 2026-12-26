"""Builds Wren, the player's body: assets/wren.glb. Run with:
  blender --background --python tools/make_wren.py -- [preview folder]
Points below are in Godot axes: x right, y up, -z forward, origin mid-body.
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "wren.glb")
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

def B(p): return Vector((p[0], -p[2], p[1]))
def G(v): return (v.x, v.z, -v.y)

def material(name, hexcol, rough, metal=0.0, glow=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    c = [((int(hexcol[i:i+2], 16) / 255) ** 2.2) for i in (0, 2, 4)] + [1]
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = c
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if glow:
        b.inputs["Emission Color"].default_value = c
        b.inputs["Emission Strength"].default_value = glow
    return m

MATS = {n: material(n, *a) for n, a in {
    "suit": ("24505a", .8), "dark": ("1b2430", .75), "cream": ("e6d6b4", .8), "glove": ("5a3d2b", .65),
    "boot": ("33261f", .6), "steel": ("4a5560", .35, .8), "orange": ("f28a2e", .7), "glow": ("ffc05a", .4, 0, 2.0),
    "visor": ("f0a040", .12, .5)}.items()}

# --- Skeleton: name -> (parent, head, tail) -----------------------------------
SH, EL, WR = Vector((.185, .475, .0)), None, None
DOWN = Vector((.76, -.65, 0)).normalized()        # arms rest at about 40 degrees
EL = SH + DOWN * .30
WR = EL + DOWN * .27
BONES = {
    "hips": (None, (0, .0, 0), (0, .13, 0)),
    "spine": ("hips", (0, .13, 0), (0, .29, 0)),
    "chest": ("spine", (0, .29, 0), (0, .53, 0)),
    "neck": ("chest", (0, .53, .0), (0, .62, -.01)),
    "head": ("neck", (0, .62, -.01), (0, .88, -.01)),
}
HAND_SIDE = Vector((0, 0, -1))                     # the thumb points forward
PALM = DOWN.cross(HAND_SIDE).normalized()          # palm normal
if PALM.x > 0: PALM = -PALM
FING = []   # base along hand, across, lengths, radius
for i in range(4):
    FING.append((.088 - abs(i - 1.2) * .005, .031 - i * .0205, [.046, .050, .046, .036][i], [.043, .047, .043, .034][i], [.0098, .0102, .0098, .0086][i]))
for s, k in ((1, "r"), (-1, "l")):
    m = lambda v: (v[0] * s, v[1], v[2])
    BONES["shoulder_" + k] = ("chest", m((.03, .475, 0)), m(SH))
    BONES["upper_" + k] = ("shoulder_" + k, m(SH), m(EL))
    BONES["fore_" + k] = ("upper_" + k, m(EL), m(WR))
    BONES["hand_" + k] = ("fore_" + k, m(WR), m(WR + DOWN * .09))
    for i, (al, ac, l1, l2, r) in enumerate(FING):
        a = WR + DOWN * al + HAND_SIDE * ac
        b = a + DOWN * l1
        BONES["f%da_%s" % (i, k)] = ("hand_" + k, m(a), m(b))
        BONES["f%db_%s" % (i, k)] = ("f%da_%s" % (i, k), m(b), m(b + DOWN * l2))
    td = (DOWN * .75 + HAND_SIDE * .62 + PALM * .2).normalized()
    a = WR + DOWN * .028 + HAND_SIDE * .03
    b = a + td * .043
    BONES["f4a_" + k] = ("hand_" + k, m(a), m(b))
    BONES["f4b_" + k] = ("f4a_" + k, m(b), m(b + td * .036))
    BONES["thigh_" + k] = ("hips", m((.095, -.01, 0)), m((.1, -.44, -.012)))
    BONES["shin_" + k] = ("thigh_" + k, m((.1, -.44, -.012)), m((.1, -.835, .015)))
    BONES["foot_" + k] = ("shin_" + k, m((.1, -.835, .015)), m((.105, -.88, -.14)))

arm_data = bpy.data.armatures.new("Wren")
rig = bpy.data.objects.new("Wren", arm_data)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for n, (p, a, b) in BONES.items():
    e = arm_data.edit_bones.new(n)
    e.head, e.tail = B(a), B(b)
    if p: e.parent = arm_data.edit_bones[p]
bpy.ops.object.mode_set(mode="OBJECT")

# --- Shapes -------------------------------------------------------------------
def blob_mesh(name, chains, voxel, smooth):
    """Each chain is a list of (point, (rx, ry, rz)) in Godot axes, filled with ellipsoids and fused."""
    bm = bmesh.new()
    for chain in chains:
        for (p0, r0), (p1, r1) in zip(chain, chain[1:] or chain):
            p0, p1, r0, r1 = map(Vector, (p0, p1, r0, r1))
            n = max(2, int((p1 - p0).length / max(.004, min(*r0, *r1) * .16)))
            for i in range(n + 1):
                t = i / n
                p, r = p0.lerp(p1, t), r0.lerp(r1, t)
                bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1, matrix=Matrix.Translation(B(p)) @ Matrix.Diagonal((r.x, r.z, r.y, 1)))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    r = ob.modifiers.new("r", "REMESH"); r.mode = "VOXEL"; r.voxel_size = voxel
    s = ob.modifiers.new("s", "SMOOTH"); s.iterations = smooth; s.factor = .5
    for m in list(ob.modifiers): bpy.ops.object.modifier_apply(modifier=m.name)
    return ob

def ball(r): return (r, r, r)

def reduce(ob, ratio):
    bpy.context.view_layer.objects.active = ob
    d = ob.modifiers.new("d", "DECIMATE"); d.ratio = ratio
    bpy.ops.object.modifier_apply(modifier="d")

def paint(ob, names, pick, seams=()):
    """Colour faces by position, first cutting the mesh along each seam (point, normal) so borders are clean."""
    bm = bmesh.new(); bm.from_mesh(ob.data)
    for at, n in seams:
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=B(at), plane_no=B(n))
    bm.to_mesh(ob.data); bm.free()
    ob.data.materials.clear()
    for n in names: ob.data.materials.append(MATS[n])
    for f in ob.data.polygons:
        f.material_index = names.index(pick(Vector(G(f.center))))
        f.use_smooth = True

def weight(ob, bones, power=5.0, floor=.04):
    segs = [(n, Vector(BONES[n][1]), Vector(BONES[n][2])) for n in bones]
    groups = {n: ob.vertex_groups.new(name=n) for n in bones}
    for v in ob.data.vertices:
        p = Vector(G(v.co)); w = []
        for n, a, b in segs:
            t = max(0, min(1, (p - a).dot(b - a) / (b - a).length_squared))
            w.append((1 / max(.004, (p - a.lerp(b, t)).length) ** power, n))
        w = sorted(w, reverse=True)[:4]
        tot = sum(x for x, _ in w)
        w = [(x / tot, n) for x, n in w if x / tot > floor]
        tot = sum(x for x, _ in w)
        for x, n in w: groups[n].add([v.index], x / tot, "REPLACE")

def rigid(ob, bone): ob.vertex_groups.new(name=bone).add(range(len(ob.data.vertices)), 1.0, "REPLACE")

def solid(kind, bone, mat, at, size, along=None, bevel=.006, seg=24):
    """A hard part stuck to one bone. `along` is the direction of its y axis."""
    bm = bmesh.new()
    if kind == "box": bmesh.ops.create_cube(bm, size=1)
    else: bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=.5, radius2=.5, depth=1)
    bmesh.ops.transform(bm, matrix=Matrix.Diagonal((size[0], size[2], size[1], 1)), verts=bm.verts)
    if bevel: bmesh.ops.bevel(bm, geom=[e for e in bm.edges if e.calc_face_angle(0) > .8], offset=bevel, segments=2, affect="EDGES", profile=.7)
    q = Vector((0, 0, 1)).rotation_difference(B(along)) if along is not None else Matrix.Identity(3).to_quaternion()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(B(at)) @ q.to_matrix().to_4x4(), verts=bm.verts)
    me = bpy.data.meshes.new("part"); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new("part", me); scene.collection.objects.link(ob)
    me.materials.append(MATS[mat])
    for f in me.polygons: f.use_smooth = kind != "box"
    rigid(ob, bone)
    return ob

parts, head_parts = [], []

# Torso, arms and legs fused into one skin.
chains = [
    [((0, -.04, .005), (.150, .09, .112)), ((0, .05, .0), (.146, .07, .102)), ((0, .16, -.004), (.128, .07, .092)),
     ((0, .27, -.004), (.146, .07, .104)), ((0, .37, .002), (.162, .07, .112)), ((0, .455, .008), (.142, .05, .085)), ((0, .50, .008), (.08, .035, .062))],
    [((0, .49, .006), (.058, .04, .056)), ((0, .60, -.005), (.050, .04, .052))],
]
for s in (1, -1):
    X = lambda x, y, z: (x * s, y, z)
    L = lambda t, off=(0, 0, 0): tuple(Vector(((SH + DOWN * t).x * s, (SH + DOWN * t).y, (SH + DOWN * t).z)) + Vector((off[0] * s, off[1], off[2])))
    chains += [
        [(X(.04, .39, -.056), (.055, .045, .052)), (X(.095, .40, -.05), (.06, .046, .05))],           # chest
        [(X(.05, .505, .015), (.045, .03, .045)), (X(.15, .478, .008), (.05, .042, .05))],             # trapezius
        [(X(.09, .30, .03), (.055, .09, .07)), (X(.13, .41, .02), (.055, .06, .065))],                 # lats
        [(X(.17, .468, .002), (.058, .058, .062)), (L(.07, (.006, .004, 0)), (.052, .054, .056)),
         (L(.17), (.043, .044, .049)), (L(.285), (.036, .036, .038)), (L(.34), (.039, .039, .042)), (L(.42), (.035, .035, .037)), (L(.545), (.026, .026, .029))],
        [(X(.07, -.05, .035), (.082, .085, .085)), (X(.085, -.10, .02), (.088, .09, .092))],           # seat
        [(X(.09, -.06, .0), (.088, .08, .092)), (X(.098, -.20, -.006), (.078, .08, .085)), (X(.1, -.36, -.012), (.058, .06, .064)),
         (X(.1, -.445, -.014), (.052, .05, .056)), (X(.1, -.55, .012), (.054, .06, .06)), (X(.1, -.68, .012), (.043, .05, .047)), (X(.1, -.82, .012), (.036, .04, .04))],
    ]
body = blob_mesh("body", chains, .0085, 5)
def suit(p):
    x, y, z = abs(p.x), p.y, p.z
    t = (Vector((x, y, z)) - SH).dot(DOWN)
    arm = x > .19 and t > .03
    if arm: return "cream" if .10 < t < .135 else ("dark" if t > .33 else "suit")
    if y < -.46: return "cream" if z < -.028 and y > -.64 else "dark"
    if y < .01: return "suit" if x > .145 and y > -.42 else "dark"
    if y > .53: return "dark"
    if x > .118 and y < .36: return "dark"                      # side panels
    if .315 < y - x * .35 < .345 and z < .02: return "cream"    # chest chevron
    return "suit"
reduce(body, .42)
seams = [((0, y, 0), (0, 1, 0)) for y in (-.64, -.46, -.42, .01, .36, .53)] + [((0, 0, z), (0, 0, 1)) for z in (-.028, .02)]
for s in (1, -1):
    d = (DOWN.x * s, DOWN.y, 0)
    seams += [(tuple(Vector((SH.x * s, SH.y, 0)) + Vector(d) * t), d) for t in (.03, .10, .135, .33)]
    seams += [((x * s, 0, 0), (1, 0, 0)) for x in (.118, .145, .19)]
    seams += [((0, y, 0), (-.35 * s, 1, 0)) for y in (.315, .345)]
paint(body, ["suit", "cream", "dark"], suit, seams)
weight(body, [b for b in BONES if b[0] != "f" or b[:4] in ("fore", "foot")])
# Nothing in the torso should follow an arm, and nothing on one side the other leg.
for v in body.data.vertices:
    p = Vector(G(v.co))
    for g in list(v.groups):
        n = body.vertex_groups[g.group].name
        wrong_side = (n.endswith("_r") and p.x < -.004) or (n.endswith("_l") and p.x > .004)
        torso_arm = n[:5] in ("upper", "fore_", "hand_") and abs(p.x) < .125
        if (wrong_side or torso_arm) and len(v.groups) > 1: body.vertex_groups[g.group].remove([v.index])
parts.append(body)

for s, k in ((1, "r"), (-1, "l")):
    m = lambda v: Vector((v[0] * s, v[1], v[2]))
    H = lambda al, ac, pa=0: m(WR + DOWN * al + HAND_SIDE * ac + PALM * pa)
    hand = [
        [(H(-.05, 0), ball(.031)), (H(.0, 0), ball(.0285))],
        [(H(.015, .0), ball(.024)), (H(.045, .002), ball(.022))],
        [(H(.03, .018), ball(.02)), (H(.082, .028), ball(.0155))],
        [(H(.03, .004), ball(.02)), (H(.084, .009), ball(.0155))],
        [(H(.03, -.01), ball(.0195)), (H(.082, -.012), ball(.015))],
        [(H(.03, -.02), ball(.018)), (H(.076, -.03), ball(.0138))],
        [(H(.02, .02, .006), ball(.018)), (H(.045, .034, .008), ball(.014))],
    ]
    for i in range(5):
        a, b = BONES["f%da_%s" % (i, k)][1:]
        c = BONES["f%db_%s" % (i, k)][2]
        r = FING[i][4] if i < 4 else .0118
        hand.append([(a, ball(r * 1.08)), (b, ball(r)), (Vector(b).lerp(Vector(c), .8), ball(r * .86))])
    h = blob_mesh("hand", hand, .0034, 3)
    reduce(h, .3)
    paint(h, ["glove", "dark"], lambda p: "dark" if (Vector((abs(p.x), p.y, p.z)) - WR).dot(DOWN) < -.008 else "glove", [(tuple(m(WR - DOWN * .008)), tuple(m(DOWN)))])
    weight(h, ["fore_" + k, "hand_" + k] + ["f%d%s_%s" % (i, j, k) for i in range(5) for j in "ab"], 6.0)
    parts.append(h)
    # Knuckle guard, cuff and the reel that feeds the line.
    parts.append(solid("box", "hand_" + k, "cream", H(.062, .0, -.021), (.012, .034, .062), m(DOWN), .004))
    fore = lambda t, pa=0, ac=0: m(EL + DOWN * t + PALM * pa + HAND_SIDE * ac)
    parts.append(solid("cyl", "fore_" + k, "cream", fore(.205), (.078, .05, .082), m(DOWN), .006))
    parts.append(solid("cyl", "fore_" + k, "steel", fore(.13, -.043), (.06, .036, .06), m(PALM), .005))
    parts.append(solid("cyl", "fore_" + k, "glow", fore(.13, -.062), (.034, .008, .034), m(PALM), .002))
    parts.append(solid("box", "fore_" + k, "steel", fore(.18, -.04), (.02, .05, .02), m(DOWN), .004))
    # Boots
    f = lambda y, z, x=.1: (x * s, y, z)
    boot = blob_mesh("boot", [
        [(f(-.70, .012), (.054, .03, .058)), (f(-.83, .016), (.045, .04, .05))],
        [(f(-.855, .03), (.042, .035, .045)), (f(-.862, -.05, .102), (.043, .032, .05)), (f(-.873, -.135, .106), (.042, .024, .046))]], .0065, 3)
    reduce(boot, .3)
    paint(boot, ["boot", "cream", "dark"], lambda p: "dark" if p.y < -.879 else ("cream" if -.725 < p.y < -.69 else "boot"), [((0, y, 0), (0, 1, 0)) for y in (-.879, -.725, -.69)])
    weight(boot, ["shin_" + k, "foot_" + k], 6.0)
    parts.append(boot)
    pad = blob_mesh("pad", [[(f(-.40, -.058), (.036, .035, .018)), (f(-.475, -.056), (.034, .035, .02))]], .006, 3)
    paint(pad, ["cream"], lambda p: "cream"); reduce(pad, .4); rigid(pad, "shin_" + k); parts.append(pad)
    # Pack straps
    strap = blob_mesh("strap", [[((.085 * s, .20, .098), ball(.012)), ((.10 * s, .27, -.092), ball(.011)), ((.098 * s, .39, -.118), ball(.011)), ((.09 * s, .485, -.06), ball(.011)), ((.085 * s, .52, .02), ball(.011)), ((.08 * s, .45, .10), ball(.011))]], .006, 2)
    paint(strap, ["glove"], lambda p: "glove"); reduce(strap, .3); weight(strap, ["chest", "spine"]); parts.append(strap)

parts.append(solid("cyl", "hips", "glove", (0, .062, 0), (.312, .036, .226), None, .005, 40))
parts.append(solid("box", "hips", "steel", (0, .062, -.112), (.05, .034, .014), None, .004))
for x in (-.15, .15): parts.append(solid("box", "hips", "glove", (x, .03, .02), (.036, .08, .09), None, .008))
pack = blob_mesh("pack", [[((0, .22, .165), (.11, .06, .055)), ((0, .42, .16), (.10, .06, .05))]], .009, 6)
reduce(pack, .4); paint(pack, ["cream", "orange"], lambda p: "orange" if .30 < p.y < .335 else "cream", [((0, y, 0), (0, 1, 0)) for y in (.30, .335)]); rigid(pack, "chest"); parts.append(pack)

# Head: a rounded courier helmet with a wrap-round visor.
helm = blob_mesh("helm", [[((0, .735, .012), (.108, .125, .128)), ((0, .775, .008), (.108, .112, .125))], [((0, .665, -.035), (.07, .042, .075)), ((0, .70, -.045), (.082, .05, .082))]], .007, 6)
reduce(helm, .4)
paint(helm, ["suit", "cream", "dark"], lambda p: "dark" if p.y < .685 else ("cream" if abs(p.x) < .02 and p.y > .8 else "suit"), [((0, y, 0), (0, 1, 0)) for y in (.685, .8)] + [((x, 0, 0), (1, 0, 0)) for x in (-.02, .02)])
rigid(helm, "head"); head_parts.append(helm)
vis = blob_mesh("visor", [[((-.05, .758, -.055), (.056, .034, .07)), ((0, .756, -.066), (.06, .036, .074)), ((.05, .758, -.055), (.056, .034, .07))]], .006, 4)
paint(vis, ["visor"], lambda p: "visor"); reduce(vis, .4); rigid(vis, "head"); head_parts.append(vis)
for s in (-1, 1): head_parts.append(solid("cyl", "head", "steel", (.108 * s, .745, .015), (.06, .022, .06), (1, 0, 0), .005))

for o in head_parts: o.data.transform(Matrix.Translation(B((0, -.035, 0))))

def join(obs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = name
    o.parent = rig
    o.modifiers.new("a", "ARMATURE").object = rig
    print(name, len(o.data.polygons), "faces")
    return o
join(parts, "Body")
join(head_parts, "Head")
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False, export_skins=True)
print("wrote", os.path.getsize(OUT) // 1024, "KB")

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
if args:
    scene.render.engine = "CYCLES"; scene.cycles.samples = 12; scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 700, 900
    w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .62, .7, 1)
    sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); sun.data.energy = 3; sun.rotation_euler = (.8, .2, 2.6); scene.collection.objects.link(sun)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); scene.collection.objects.link(cam); scene.camera = cam
    for n, at, to, lens in [("front", (1.2, .5, -3.4), (0, 0, 0), 50), ("back", (-1.6, .5, 3.2), (0, 0, 0), 50), ("hand", (.95, .35, -.55), (.62, .1, 0), 60)]:
        cam.location = B(at); cam.data.lens = lens
        cam.rotation_euler = (B(to) - B(at)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(args[0], n + ".png")
        bpy.ops.render.render(write_still=True)
