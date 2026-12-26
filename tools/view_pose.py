"""Draws poses saved by tests/things.gd without opening a window.
  blender --background --python tools/view_pose.py -- OUTDIR pose.json...
First-person poses are drawn through the game camera, others from the side."""
import bpy, json, os, sys
from mathutils import Matrix, Vector
out, files = sys.argv[sys.argv.index("--") + 1], sys.argv[sys.argv.index("--") + 2:]
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))    # Godot to Blender
def M(a): return Matrix(((a[0], a[3], a[6], a[9]), (a[1], a[4], a[7], a[10]), (a[2], a[5], a[8], a[11]), (0, 0, 0, 1)))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "wren.glb"))
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.samples = 8; sc.cycles.use_denoising = False
sc.render.resolution_x, sc.render.resolution_y = 800, 450
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (.6, .65, .72, 1)
sun = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); sun.data.energy = 3; sun.rotation_euler = (.7, .3, 2.6); sc.collection.objects.link(sun)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.clip_start = .04; cam.data.sensor_fit = "VERTICAL"
bpy.ops.mesh.primitive_plane_add(size=400); ground = bpy.context.object
extra = []
import math
depth = {b.name: len(b.parent_recursive) for b in rig.pose.bones}
for f in files:
    d = json.load(open(f))
    for o in extra: bpy.data.objects.remove(o)
    extra = []
    at = Vector((0, 0, 0))
    rig.matrix_world = Matrix.Identity(4)
    # The importer turns bones to point along +Y as glTF does, so rest poses match.
    for n in sorted(depth, key=depth.get):
        b = rig.pose.bones[n]
        b.matrix = C @ M(d["bones"][n]); bpy.context.view_layer.update()
    hips = (C @ M(d["bones"]["hips"])).to_translation()
    for it in d["items"]:
        bpy.ops.mesh.primitive_cube_add(size=1); o = bpy.context.object
        o.matrix_world = C @ M(it[0]) @ Matrix.Diagonal((it[1], it[2], it[3], 1)); extra.append(o)
    for l in d["lines"]:
        a, b = C @ Vector(l[:3]), C @ Vector(l[3:])
        bpy.ops.mesh.primitive_cylinder_add(radius=.006, depth=(b - a).length); o = bpy.context.object
        o.matrix_world = Matrix.Translation((a + b) / 2) @ (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4(); extra.append(o)
    for o in bpy.data.objects:
        if o.name.startswith("Head"): o.visible_camera = not d["fp"]
    if d["fp"]:
        cam.matrix_world = C @ M(d["cam"]); cam.data.angle_y = math.radians(d["fov"])
    else:
        cam.location = hips + Vector((2.6, 1.8, .3)); cam.data.angle_y = math.radians(45)
        cam.rotation_euler = (hips - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(out, os.path.basename(f)[:-5] + ".png")
    bpy.ops.render.render(write_still=True)
