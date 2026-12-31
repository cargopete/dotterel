# Aurora Express v2 - Blender scene builder
# Real CC-BY locomotive and coaches (vinish.dev), appended viaduct and track from the v1 scene,
# displaced terrain, procedural aurora sky, procedural steam volume, geometry-nodes snowfall.
# Usage: blender -b -P build2.py -- [--out scene.blend] [--speed 3.0] [--camx -7] [--camy -5.6] [--camz 0.95] [--lens 30]
import bpy, bmesh, math, os, sys, random
import numpy as np
from mathutils import Vector, Matrix

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = os.path.join(HERE, "tex")
MODELS = os.path.join(HERE, "models")
V1 = os.path.join(os.path.dirname(HERE), "aurora-blender", "aurora_v13.blend")
OUT_BLEND = arg("--out", os.path.join(HERE, "aurora_b2_v1.blend"))
FPS = 24
FRAMES = 168
SPEED = float(arg("--speed", 3.0))
FRONT0 = float(arg("--front0", 20.0))   # loco front x at frame 1
RAIL_TOP = 0.24
NCOACH = int(arg("--coaches", 3))

def coll(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c

def link(o, c):
    for cc in list(o.users_collection):
        cc.objects.unlink(o)
    c.objects.link(o)

def node(nt, kind, **kw):
    n = nt.nodes.new(kind)
    for k, v in kw.items():
        setattr(n, k, v)
    return n

def math_node(nt, op, a, b=None, clamp=False):
    n = node(nt, "ShaderNodeMath", operation=op, use_clamp=clamp)
    if op == "MULTIPLY_ADD":
        n.inputs[2].default_value = 0.0
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            nt.links.new(v, n.inputs[i])
    return n.outputs[0]

def mix_color(nt, fac, c1, c2, blend="MIX"):
    n = node(nt, "ShaderNodeMix", data_type="RGBA", blend_type=blend)
    if isinstance(fac, (int, float)):
        n.inputs[0].default_value = fac
    else:
        nt.links.new(fac, n.inputs[0])
    for idx, c in ((6, c1), (7, c2)):
        if isinstance(c, tuple):
            n.inputs[idx].default_value = c
        else:
            nt.links.new(c, n.inputs[idx])
    return n.outputs[2]

def mix_float(nt, fac, a, b):
    n = node(nt, "ShaderNodeMix", data_type="FLOAT")
    for idx, v in ((0, fac), (2, a), (3, b)):
        if isinstance(v, (int, float)):
            n.inputs[idx].default_value = v
        else:
            nt.links.new(v, n.inputs[idx])
    return n.outputs[0]

def ramp(nt, fac, stops, interp=None):
    n = node(nt, "ShaderNodeValToRGB")
    el = n.color_ramp.elements
    while len(el) > 1:
        el.remove(el[-1])
    for i, (p, c) in enumerate(stops):
        e = el[0] if i == 0 else el.new(p)
        e.position = p
        e.color = c
    if interp:
        n.color_ramp.interpolation = interp
    if not isinstance(fac, (int, float)):
        nt.links.new(fac, n.inputs["Fac"])
    return n.outputs["Color"]

def noise(nt, vec, scale, detail=6.0, rough=0.55, distortion=0.0, dim=None):
    n = node(nt, "ShaderNodeTexNoise")
    if dim:
        n.noise_dimensions = dim
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    if "Distortion" in n.inputs:
        n.inputs["Distortion"].default_value = distortion
    if vec is not None:
        nt.links.new(vec, n.inputs["Vector"])
    return n.outputs["Fac"]

def mapping(nt, vec, scale=(1, 1, 1), loc=(0, 0, 0)):
    n = node(nt, "ShaderNodeMapping")
    n.inputs["Scale"].default_value = scale
    n.inputs["Location"].default_value = loc
    if vec is not None:
        nt.links.new(vec, n.inputs["Vector"])
    return n.outputs["Vector"]

def img_node(nt, path, vec, noncolor=False):
    im = bpy.data.images.load(path, check_existing=True)
    if noncolor:
        im.colorspace_settings.name = "Non-Color"
    n = node(nt, "ShaderNodeTexImage")
    n.image = im
    n.projection = "BOX"
    n.projection_blend = 0.3
    if vec is not None:
        nt.links.new(vec, n.inputs["Vector"])
    return n

def obj_coord(nt):
    tc = node(nt, "ShaderNodeTexCoord")
    return tc.outputs["Object"]

def time_value(nt, name="T"):
    v = node(nt, "ShaderNodeValue")
    v.name = name
    v.outputs[0].driver_add("default_value").driver.expression = "frame / 24.0"
    return v.outputs[0]

def new_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    out = nt.nodes.get("Material Output")
    return m, nt, b, out

def mesh_from_bm(name, bm, c, mat=None, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    c.objects.link(o)
    if mat:
        o.data.materials.append(mat)
    return o

def box_bm(bm, size, loc):
    m = Matrix.Translation(loc) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)

# ------------------------------------------------------------------ append v1 environment
def append_env():
    with bpy.data.libraries.load(V1, link=False) as (src, dst):
        dst.collections = [n for n in ("Viaduct", "Track", "Snowfall") if n in src.collections]
    for c in dst.collections:
        bpy.context.scene.collection.children.link(c)
    # drop the v1 snow material quirks later if needed

# ------------------------------------------------------------------ train
def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.data.objects if o not in before]

def world_bounds(objs):
    pts = []
    for o in objs:
        if o.type == 'MESH':
            pts += [o.matrix_world @ Vector(cn) for cn in o.bound_box]
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    return mn, mx

def parent_keep(child, parent):
    mw = child.matrix_world.copy()
    child.parent = parent
    child.matrix_parent_inverse = Matrix.Identity(4)
    child.matrix_world = mw

ROT = Matrix.Rotation(-math.pi / 2, 4, 'Z')   # model front (-Y) -> world -X

def place_vehicle(objs, root_model_y, root_world_x, name, c):
    root = bpy.data.objects.new(name, None)
    c.objects.link(root)
    for o in objs:
        if o.parent is None or o.parent not in objs:
            parent_keep(o, root)
        link(o, c)
    root.rotation_euler = (0, 0, -math.pi / 2)
    root.location = (root_world_x, 0, RAIL_TOP)
    return root

def key_loc_x(root, x0):
    for f in (1, FRAMES):
        root.location.x = x0 - SPEED * (f - 1) / FPS
        root.keyframe_insert("location", index=0, frame=f)

def key_rot(o, axis, radius, sign=1.0, extra_phase=0.0):
    idx = "XYZ".index(axis)
    for f in (1, FRAMES):
        s = SPEED * (f - 1) / FPS
        o.rotation_mode = 'XYZ'
        o.rotation_euler[idx] = extra_phase + sign * s / radius
        o.keyframe_insert("rotation_euler", index=idx, frame=f)

def crank_delta(rest, phi):
    y, z = rest
    cs, sn = math.cos(phi), math.sin(phi)
    return (y * cs - z * sn - y, y * sn + z * cs - z)

def build_train():
    c = coll("Train")
    loco_objs = import_glb(os.path.join(MODELS, "vinish-northern-4-8-4-locomotive.glb"))
    mn, mx = world_bounds(loco_objs)
    front_y = mn.y
    rear_y = mx.y
    print("LOCO bounds", tuple(mn), tuple(mx))
    # root placed so that front (model y=front_y) is at FRONT0: world x = root_x + model_y
    loco_root_x = FRONT0 - front_y
    root = place_vehicle(loco_objs, 0, loco_root_x, "LocoRoot", c)
    key_loc_x(root, loco_root_x)
    byname = {o.name.split(".")[0]: o for o in loco_objs}

    # wheels
    DR = 0.978
    for n in ("Driver_1", "Driver_2", "Driver_3", "Driver_4"):
        key_rot(byname[n], 'X', DR)
    key_rot(byname["Trailing_Wheels"], 'X', 0.578)
    for n in ("Leading_Bogie_Wheelset_1", "Leading_Bogie_Wheelset_2"):
        key_rot(byname[n], 'X', 0.448)
    for n in [k for k in byname if k.startswith("Tender_Bogie_") and "Wheelset" in k]:
        key_rot(byname[n], 'X', 0.478)

    # rods and crossheads, keyed per frame
    axle = {"L": Vector((0.0, 0.0, 0.978)), "R": Vector((0.0, 0.0, 0.978))}
    pins = {}
    for side in ("L", "R"):
        pins[side] = byname["Side_Rod_" + side].location.copy()
    # driver 2 axle y is 0
    for side in ("L", "R"):
        sr = byname["Side_Rod_" + side]
        mr = byname["Main_Rod_" + side]
        ch = byname["Crosshead_" + side]
        pin_rest = pins[side].copy()
        rest_off = (pin_rest.y - 0.0, pin_rest.z - 0.978)
        sr_loc0 = sr.location.copy()
        mr_loc0 = mr.location.copy()
        ch_loc0 = ch.location.copy()
        # main rod length: crank pin to crosshead origin
        L = math.hypot(ch_loc0.y - pin_rest.y, ch_loc0.z - pin_rest.z)
        rest_dir = math.atan2(ch_loc0.z - pin_rest.z, ch_loc0.y - pin_rest.y)
        mr.rotation_mode = 'XYZ'
        for f in range(1, FRAMES + 1):
            s = SPEED * (f - 1) / FPS
            phi = s / DR
            dy, dz = crank_delta(rest_off, phi)
            sr.location = (sr_loc0.x, sr_loc0.y + dy, sr_loc0.z + dz)
            sr.keyframe_insert("location", frame=f)
            pin_y = pin_rest.y + dy
            pin_z = pin_rest.z + dz
            chz = ch_loc0.z
            ch_y = pin_y - math.sqrt(max(1e-6, L * L - (pin_z - chz) ** 2))
            ch.location = (ch_loc0.x, ch_y + (ch_loc0.y - (pin_rest.y - math.sqrt(max(1e-6, L * L - (pin_rest.z - chz) ** 2)))), chz)
            ch.keyframe_insert("location", frame=f)
            mr.location = (mr_loc0.x, mr_loc0.y + dy, mr_loc0.z + dz)
            mr.keyframe_insert("location", frame=f)
            cur_dir = math.atan2(chz - pin_z, ch_y - pin_y)
            mr.rotation_euler[0] = cur_dir - rest_dir
            mr.keyframe_insert("rotation_euler", index=0, frame=f)

    # coaches
    coach_roots = []
    gap = 0.9
    cursor_rear_model = rear_y  # model y of previous vehicle rear, in loco model coords... use world
    prev_rear_world_x = loco_root_x + rear_y
    for k in range(NCOACH):
        cobjs = import_glb(os.path.join(MODELS, "vinish-trains-passenger-coach.glb"))
        cmn, cmx = world_bounds(cobjs)
        # coach front is min y; after rotation world x = root_x + model y; front world = root_x + cmn.y
        # want front at prev_rear_world_x + gap
        rx = prev_rear_world_x + gap - cmn.y
        r = place_vehicle(cobjs, 0, rx, f"CoachRoot_{k}", c)
        key_loc_x(r, rx)
        for o in cobjs:
            nm = o.name.split(".")[0]
            if "Wheelset" in nm:
                key_rot(o, 'X', 0.488)
        prev_rear_world_x = rx + cmx.y
        coach_roots.append((r, cobjs))
    return root, loco_objs, coach_roots, byname

# ------------------------------------------------------------------ material pass on the train
def principled(m):
    return m.node_tree.nodes.get("Principled BSDF")

def weather_paint(m, wet=0.35, grime=0.5, frost=0.25, rough_base=None, darken=None):
    nt = m.node_tree
    b = principled(m)
    oc = obj_coord(nt)
    # grime streaks and blotches
    big = noise(nt, mapping(nt, oc, (0.6, 0.6, 0.6)), 1.4, 8.0, 0.6)
    streak = noise(nt, mapping(nt, oc, (3.0, 3.0, 0.35)), 2.2, 6.0, 0.55)
    fine = noise(nt, oc, 38.0, 4.0)
    bc = b.inputs["Base Color"]
    src = bc.links[0].from_socket if bc.is_linked else None
    base = src if src is not None else tuple(bc.default_value)
    if darken is not None:
        base = mix_color(nt, 1.0, base, darken, "MULTIPLY")
    g = math_node(nt, "MULTIPLY", big, streak)
    g = ramp(nt, g, [(0.12, (0, 0, 0, 1)), (0.32, (1, 1, 1, 1))])
    grimed = mix_color(nt, math_node(nt, "MULTIPLY", g, grime), base, (0.075, 0.06, 0.045, 1))
    # frost on upward faces
    geo = node(nt, "ShaderNodeNewGeometry")
    nsep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Normal"], nsep.inputs[0])
    up = ramp(nt, nsep.outputs["Z"], [(0.45, (0, 0, 0, 1)), (0.85, (1, 1, 1, 1))])
    fn = noise(nt, oc, 9.0, 6.0)
    fmask = math_node(nt, "MULTIPLY", up, ramp(nt, fn, [(0.42, (0, 0, 0, 1)), (0.62, (1, 1, 1, 1))]))
    frosted = mix_color(nt, math_node(nt, "MULTIPLY", fmask, frost), grimed, (0.75, 0.8, 0.86, 1))
    nt.links.new(frosted, bc)
    # roughness variation
    rr = b.inputs["Roughness"]
    rb = rr.default_value if rough_base is None else rough_base
    rv = math_node(nt, "MULTIPLY_ADD", fine, 0.18)
    rv = math_node(nt, "ADD", rv, rb - 0.09)
    rv = math_node(nt, "ADD", rv, math_node(nt, "MULTIPLY", g, 0.15))
    rv = mix_float(nt, fmask, rv, 0.85)
    nt.links.new(rv, rr)
    # wet clearcoat
    if "Coat Weight" in b.inputs:
        cw = math_node(nt, "MULTIPLY_ADD", big, 0.3)
        cw = math_node(nt, "ADD", cw, wet - 0.15)
        nt.links.new(cw, b.inputs["Coat Weight"])
        b.inputs["Coat Roughness"].default_value = 0.08
    # micro bump for grime / water beading
    bmp = node(nt, "ShaderNodeBump")
    bmp.inputs["Strength"].default_value = 0.12
    bmp.inputs["Distance"].default_value = 0.004
    bn = noise(nt, oc, 120.0, 3.0)
    nt.links.new(bn, bmp.inputs["Height"])
    if b.inputs["Normal"].is_linked:
        nt.links.new(b.inputs["Normal"].links[0].from_socket, bmp.inputs["Normal"])
    nt.links.new(bmp.outputs["Normal"], b.inputs["Normal"])

def edge_wear(m, amount=0.6):
    nt = m.node_tree
    b = principled(m)
    geo = node(nt, "ShaderNodeNewGeometry")
    p = geo.outputs["Pointiness"]
    pw = ramp(nt, p, [(0.52, (0, 0, 0, 1)), (0.62, (1, 1, 1, 1))])
    bc = b.inputs["Base Color"]
    src = bc.links[0].from_socket if bc.is_linked else tuple(bc.default_value)
    worn = mix_color(nt, math_node(nt, "MULTIPLY", pw, amount), src, (0.32, 0.33, 0.34, 1))
    nt.links.new(worn, bc)

def apply_train_materials(loco_objs, coach_roots):
    mats = {}
    for o in loco_objs + [x for _, co in coach_roots for x in co]:
        for s in o.material_slots:
            if s.material:
                mats[s.material.name] = s.material
    for nm in ("Boiler", "Paint_Black", "Smokebox", "Cab_Roof", "Frame_Dark", "Wheel_Black", "Cast"):
        if nm in mats:
            weather_paint(mats[nm], wet=0.45, grime=0.45, frost=0.22 if nm in ("Boiler", "Cab_Roof", "Smokebox") else 0.08)
    for nm in ("Rod", "Steel", "Tread", "Bolt", "Chrome"):
        if nm in mats:
            weather_paint(mats[nm], wet=0.3, grime=0.35, frost=0.05)
    # headlamp glow: soft warm, modest
    if "Lamp_Glow" in mats:
        b = principled(mats["Lamp_Glow"])
        b.inputs["Emission Strength"].default_value = 6.0
        b.inputs["Emission Color"].default_value = (1.0, 0.82, 0.55, 1)
    if "Fire" in mats:
        b = principled(mats["Fire"])
        b.inputs["Emission Strength"].default_value = 12.0
    # coaches: dark green body, warm windows
    for k, (r, co) in enumerate(coach_roots):
        pass
    if "Livery_Coach" in mats:
        m = mats["Livery_Coach"]
        weather_paint(m, wet=0.35, grime=0.4, frost=0.2, darken=(0.16, 0.2, 0.19, 1))
    for nm in ("Roof", "Roof_Unit", "Trim"):
        if nm in mats:
            weather_paint(mats[nm], wet=0.3, grime=0.5, frost=0.35)
    if "Glass" in mats:
        m = mats["Glass"]
        nt = m.node_tree
        b = principled(m)
        # warm interior seen through glass: emission varying per window via noise in object coords
        oc = obj_coord(nt)
        n = noise(nt, mapping(nt, oc, (0.9, 0.9, 0.9)), 1.0, 2.0)
        e = ramp(nt, n, [(0.35, (0.25, 0.25, 0.25, 1)), (0.6, (1, 1, 1, 1))])
        b.inputs["Emission Color"].default_value = (1.0, 0.66, 0.32, 1)
        strength = math_node(nt, "MULTIPLY", e, float(arg("--wine", 3.0)))
        nt.links.new(strength, b.inputs["Emission Strength"])
        b.inputs["Alpha"].default_value = 0.75
        b.inputs["Base Color"].default_value = (0.02, 0.015, 0.01, 1)
    if "Light" in mats:
        principled(mats["Light"]).inputs["Emission Strength"].default_value = 3.0
    return mats

# ------------------------------------------------------------------ terrain
def terrain_height(X, Y):
    # valley floor around -27, mountains rising away from the viaduct line (y=0)
    def fbm(x, y, octaves=6, lac=2.0, gain=0.5, seed=0.0):
        v = np.zeros_like(x)
        a = 1.0
        f = 1.0
        norm = 0.0
        for o in range(octaves):
            v += a * np.sin(f * (x * 0.8 + seed) + 1.7 * np.cos(f * y * 0.9 + seed * 2.0)) * np.cos(f * (y * 0.7 - seed) + 1.3 * np.sin(f * x * 1.1))
            norm += a
            a *= gain
            f *= lac
        return v / norm
    def ridged(x, y, octaves=7, seed=0.0):
        v = np.zeros_like(x)
        a = 1.0
        f = 1.0
        norm = 0.0
        w = np.ones_like(x)
        for o in range(octaves):
            n = np.sin(f * (x * 0.9 + seed) + 1.9 * np.cos(f * y * 0.8 + seed)) * np.cos(f * (y * 0.85 - seed * 0.5) + 1.1 * np.sin(f * x))
            n = 1.0 - np.abs(n)
            n = n * n
            n *= w
            w = np.clip(n * 1.6, 0, 1)
            v += a * n
            norm += a
            a *= 0.5
            f *= 2.05
        return v / norm
    d = np.abs(Y)
    # distance from viaduct: mountains start beyond ~120 m
    t = np.clip((d - 90.0) / 700.0, 0, 1)
    t = t * t * (3 - 2 * t)
    base = -27.0 + 2.0 * fbm(X * 0.01, Y * 0.01, 4)
    # ranges: vary height along x
    env = 0.55 + 0.45 * (0.5 + 0.5 * np.sin(X * 0.0021 + 0.7) * np.cos(Y * 0.0017 - 0.3))
    m1 = ridged(X * 0.0026, Y * 0.0026, 7, 1.0)
    m2 = ridged(X * 0.006 + 3.0, Y * 0.006, 6, 4.0)
    h = base + t * env * (330.0 * m1 + 60.0 * m2) + t * 40.0
    # far side (+Y) taller, near side lower so sky and aurora stay visible
    h = np.where(Y < 0, base + (h - base) * 0.55, h)
    return h

def build_terrain():
    c = coll("Terrain2")
    N = 900
    size = 3600.0
    xs = np.linspace(-size / 2, size / 2, N + 1)
    X, Y = np.meshgrid(xs, xs, indexing="ij")
    Z = terrain_height(X, Y)
    verts = np.stack([X.ravel(), Y.ravel(), Z.ravel()], axis=1)
    idx = np.arange((N + 1) * (N + 1)).reshape(N + 1, N + 1)
    f00 = idx[:-1, :-1].ravel(); f10 = idx[1:, :-1].ravel(); f11 = idx[1:, 1:].ravel(); f01 = idx[:-1, 1:].ravel()
    faces = np.stack([f00, f10, f11, f01], axis=1)
    me = bpy.data.meshes.new("Terrain")
    me.vertices.add(len(verts))
    me.vertices.foreach_set("co", verts.astype(np.float32).ravel())
    me.loops.add(faces.size)
    me.loops.foreach_set("vertex_index", faces.astype(np.int32).ravel())
    me.polygons.add(len(faces))
    me.polygons.foreach_set("loop_start", (np.arange(len(faces)) * 4).astype(np.int32))
    me.update()
    for p in me.polygons:
        p.use_smooth = True
    o = bpy.data.objects.new("Terrain", me)
    c.objects.link(o)
    o.data.materials.append(mat_terrain())
    return o

def mat_terrain():
    m, nt, b, out = new_mat("TerrainSnowRock")
    oc = obj_coord(nt)
    mp = mapping(nt, oc, (0.035, 0.035, 0.035))
    rock = img_node(nt, os.path.join(TEX, "aerial_rocks_02_diff.jpg"), mp)
    rock_r = img_node(nt, os.path.join(TEX, "aerial_rocks_02_rough.jpg"), mp, True)
    rock_n = img_node(nt, os.path.join(TEX, "aerial_rocks_02_nor_gl.jpg"), mp, True)
    smp = mapping(nt, oc, (0.12, 0.12, 0.12))
    snow = img_node(nt, os.path.join(TEX, "snow_02_diff.jpg"), smp)
    snow_n = img_node(nt, os.path.join(TEX, "snow_02_nor_gl.jpg"), smp, True)
    geo = node(nt, "ShaderNodeNewGeometry")
    nsep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["True Normal"], nsep.inputs[0])
    slope = nsep.outputs["Z"]
    sn = noise(nt, oc, 0.05, 8.0)
    sn2 = noise(nt, oc, 0.4, 6.0)
    # snow where flat-ish; rock on steep faces; noise breaks the boundary
    v = math_node(nt, "MULTIPLY_ADD", slope, 1.0)
    v = math_node(nt, "ADD", v, math_node(nt, "MULTIPLY_ADD", sn, 0.35))
    v = math_node(nt, "ADD", v, math_node(nt, "MULTIPLY", sn2, 0.12))
    snowmask = ramp(nt, v, [(0.62, (0, 0, 0, 1)), (0.86, (1, 1, 1, 1))])
    # rock colour: cool dark grey
    hsv = node(nt, "ShaderNodeHueSaturation")
    hsv.inputs["Saturation"].default_value = 0.35
    hsv.inputs["Value"].default_value = 0.55
    nt.links.new(rock.outputs["Color"], hsv.inputs["Color"])
    rockcol = mix_color(nt, 1.0, hsv.outputs["Color"], (0.55, 0.62, 0.75, 1), "MULTIPLY")
    snowcol = mix_color(nt, 1.0, snow.outputs["Color"], (0.62, 0.68, 0.8, 1), "MULTIPLY")
    col = mix_color(nt, snowmask, rockcol, snowcol)
    nt.links.new(col, b.inputs["Base Color"])
    nt.links.new(mix_float(nt, snowmask, rock_r.outputs["Color"], 0.75), b.inputs["Roughness"])
    nm1 = node(nt, "ShaderNodeNormalMap"); nm1.inputs["Strength"].default_value = 1.0
    nt.links.new(rock_n.outputs["Color"], nm1.inputs["Color"])
    nm2 = node(nt, "ShaderNodeNormalMap"); nm2.inputs["Strength"].default_value = 0.6
    nt.links.new(snow_n.outputs["Color"], nm2.inputs["Color"])
    mixn = node(nt, "ShaderNodeMix", data_type="VECTOR")
    nt.links.new(snowmask, mixn.inputs[0])
    nt.links.new(nm1.outputs["Normal"], mixn.inputs[4])
    nt.links.new(nm2.outputs["Normal"], mixn.inputs[5])
    # large-scale bump from rock displacement texture
    disp = img_node(nt, os.path.join(TEX, "aerial_rocks_02_disp.jpg"), mapping(nt, oc, (0.012, 0.012, 0.012)), True)
    bmp = node(nt, "ShaderNodeBump")
    bmp.inputs["Strength"].default_value = 0.7
    bmp.inputs["Distance"].default_value = 3.0
    nt.links.new(disp.outputs["Color"], bmp.inputs["Height"])
    nt.links.new(mixn.outputs[1], bmp.inputs["Normal"])
    nt.links.new(bmp.outputs["Normal"], b.inputs["Normal"])
    set_sss = b.inputs.get("Subsurface Weight")
    if set_sss:
        nt.links.new(math_node(nt, "MULTIPLY", snowmask, 0.25), set_sss)
    return m

# ------------------------------------------------------------------ sky and aurora
def build_sky(scene):
    w = bpy.data.worlds.new("AuroraSky")
    scene.world = w
    nt = w.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = node(nt, "ShaderNodeOutputWorld")
    bg = node(nt, "ShaderNodeBackground")
    nt.links.new(bg.outputs[0], out.inputs["Surface"])
    tc = node(nt, "ShaderNodeTexCoord")
    d = tc.outputs["Generated"]
    sep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(d, sep.inputs[0])
    t = time_value(nt, "SkyTime")
    dx, dy, dz = sep.outputs["X"], sep.outputs["Y"], sep.outputs["Z"]
    elev = dz
    # sky gradient
    grad = ramp(nt, elev, [(-0.1, (0.03, 0.045, 0.07, 1)), (0.05, (0.018, 0.03, 0.052, 1)), (0.35, (0.006, 0.011, 0.024, 1)), (1.0, (0.002, 0.004, 0.011, 1))])
    # stars
    vor = node(nt, "ShaderNodeTexVoronoi", feature="F1")
    vor.inputs["Scale"].default_value = 520.0
    nt.links.new(d, vor.inputs["Vector"])
    sd = ramp(nt, vor.outputs["Distance"], [(0.0, (1, 1, 1, 1)), (0.045, (0, 0, 0, 1))])
    sp = ramp(nt, vor.outputs["Color"], [(0.0, (0, 0, 0, 1)), (0.965, (0, 0, 0, 1)), (0.966, (1, 1, 1, 1))])
    stars = mix_color(nt, 1.0, sd, sp, "MULTIPLY")
    star_above = ramp(nt, elev, [(0.0, (0, 0, 0, 1)), (0.12, (1, 1, 1, 1))])
    stars = mix_color(nt, 1.0, stars, star_above, "MULTIPLY")
    stars = mix_color(nt, 1.0, stars, (0.9, 0.95, 1.0, 1), "MULTIPLY")
    base = mix_color(nt, 1.0, grad, mix_color(nt, 1.0, stars, (1.6, 1.6, 1.6, 1), "MULTIPLY"), "ADD")

    # direction projected on sky: use azimuth
    phi = math_node(nt, "ARCTAN2", dy, dx)
    drift = math_node(nt, "MULTIPLY", t, 0.006)

    def curtain(freq, phase, sharp, e0, e1, warp_scale, speed, ray_scale):
        # curtain centre elevation varies along azimuth: a folded ribbon
        p = math_node(nt, "ADD", phi, drift)
        a = math_node(nt, "MULTIPLY", p, freq)
        a = math_node(nt, "ADD", a, phase)
        # slow time evolution of the fold
        a = math_node(nt, "ADD", a, math_node(nt, "MULTIPLY", t, speed))
        fold = math_node(nt, "SINE", a)
        fold2 = math_node(nt, "SINE", math_node(nt, "MULTIPLY_ADD", a, 0.47))
        centre = math_node(nt, "MULTIPLY_ADD", fold, 0.07)
        centre = math_node(nt, "ADD", centre, math_node(nt, "MULTIPLY", fold2, 0.035))
        centre = math_node(nt, "ADD", centre, e0)
        # noise warp of the fold
        wv = node(nt, "ShaderNodeCombineXYZ")
        nt.links.new(phi, wv.inputs["X"])
        nt.links.new(math_node(nt, "MULTIPLY", t, 0.03), wv.inputs["Y"])
        wn = noise(nt, wv.outputs[0], warp_scale, 5.0)
        centre = math_node(nt, "ADD", centre, math_node(nt, "MULTIPLY_ADD", wn, 0.08))
        # distance above the lower border
        h = math_node(nt, "SUBTRACT", elev, centre)
        u = math_node(nt, "DIVIDE", h, e1 - e0)
        prof = ramp(nt, u, [(-0.02, (0, 0, 0, 1)), (0.015, (1, 1, 1, 1)), (0.12, (0.75, 0.75, 0.75, 1)), (0.55, (0.22, 0.22, 0.22, 1)), (1.0, (0, 0, 0, 1))])
        # vertical rays: streaks along azimuth, stretched vertically, drifting
        rv = node(nt, "ShaderNodeCombineXYZ")
        nt.links.new(math_node(nt, "ADD", phi, math_node(nt, "MULTIPLY", t, 0.004)), rv.inputs["X"])
        nt.links.new(math_node(nt, "MULTIPLY", elev, 0.06), rv.inputs["Y"])
        nt.links.new(math_node(nt, "MULTIPLY", t, 0.02), rv.inputs["Z"])
        r1 = noise(nt, rv.outputs[0], ray_scale, 6.0, 0.65)
        r2 = noise(nt, rv.outputs[0], ray_scale * 3.1, 4.0, 0.6)
        rays = math_node(nt, "MULTIPLY", r1, 0.65)
        rays = math_node(nt, "ADD", rays, math_node(nt, "MULTIPLY", r2, 0.35))
        rays = ramp(nt, rays, [(0.3, (0.08, 0.08, 0.08, 1)), (0.5, (0.6, 0.6, 0.6, 1)), (0.7, (1.6, 1.6, 1.6, 1))])
        # brightness modulation along the curtain
        bm = noise(nt, wv.outputs[0], 1.3, 3.0)
        bm = ramp(nt, bm, [(0.3, (0.25, 0.25, 0.25, 1)), (0.7, (1.2, 1.2, 1.2, 1))])
        inten = math_node(nt, "MULTIPLY", prof, rays)
        inten = math_node(nt, "MULTIPLY", inten, bm)
        # horizon fade
        inten = math_node(nt, "MULTIPLY", inten, ramp(nt, elev, [(0.0, (0, 0, 0, 1)), (0.08, (1, 1, 1, 1))]))
        return inten, u

    layers = []
    specs = [
        (2.3, 0.3, 0.10, 0.62, 2.0, 0.05, 140.0, 1.0, 0.0),
        (3.7, 2.1, 0.16, 0.70, 2.6, -0.04, 190.0, 0.7, 0.3),
        (1.6, 4.0, 0.24, 0.85, 1.4, 0.03, 110.0, 0.55, 0.7),
        (5.1, 1.2, 0.12, 0.50, 3.1, 0.06, 240.0, 0.45, 0.15),
    ]
    acc = None
    for (freq, phase, e0, e1, ws, spd, rs, strength, violet) in specs:
        inten, u = curtain(freq, phase, 1.0, e0, e1, ws, spd, rs)
        col = ramp(nt, u, [(0.0, (0.25, 1.0, 0.45, 1)), (0.06, (0.08, 1.0, 0.38, 1)), (0.35, (0.06, 0.75, 0.42, 1)), (0.7, (0.35, 0.25, 0.85, 1)), (1.0, (0.5, 0.15, 0.7, 1))])
        if violet > 0.5:
            col = ramp(nt, u, [(0.0, (0.1, 0.9, 0.5, 1)), (0.3, (0.3, 0.35, 0.9, 1)), (1.0, (0.55, 0.12, 0.75, 1))])
        tinted = mix_color(nt, 1.0, col, inten, "MULTIPLY")
        sc = node(nt, "ShaderNodeVectorMath", operation="SCALE")
        nt.links.new(tinted, sc.inputs[0])
        sc.inputs["Scale"].default_value = strength * float(arg("--aurora", 1.0))
        if acc is None:
            acc = sc.outputs[0]
        else:
            ad = node(nt, "ShaderNodeVectorMath", operation="ADD")
            nt.links.new(acc, ad.inputs[0]); nt.links.new(sc.outputs[0], ad.inputs[1])
            acc = ad.outputs[0]
    total = mix_color(nt, 1.0, base, acc, "ADD")
    nt.links.new(total, bg.inputs["Color"])
    bg.inputs["Strength"].default_value = float(arg("--sky", 1.0))
    return w

# ------------------------------------------------------------------ atmosphere fog
def build_fog():
    c = coll("Atmosphere2")
    bm = bmesh.new()
    box_bm(bm, (5000, 5000, 700), (0, 0, 250))
    m, nt, b, out = new_mat("Fog")
    for n in list(nt.nodes):
        if n.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(n)
    vol = node(nt, "ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (0.62, 0.7, 0.85, 1)
    vol.inputs["Anisotropy"].default_value = 0.55
    # density decreases with height
    tc = node(nt, "ShaderNodeTexCoord")
    sep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    z = sep.outputs["Z"]
    mr = node(nt, "ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -40.0
    mr.inputs["From Max"].default_value = 260.0
    mr.inputs["To Min"].default_value = 1.0
    mr.inputs["To Max"].default_value = 0.15
    mr.clamp = True
    nt.links.new(z, mr.inputs["Value"])
    dens = math_node(nt, "MULTIPLY", mr.outputs["Result"], float(arg("--fog", 0.0022)))
    nt.links.new(dens, vol.inputs["Density"])
    nt.links.new(vol.outputs[0], out.inputs["Volume"])
    o = mesh_from_bm("Fog", bm, c, m, smooth=False)
    o.visible_shadow = False
    return o

# ------------------------------------------------------------------ steam
def build_steam(loco_root, byname):
    c = coll("Steam2")
    # chimney position in model coords
    ch_local = Vector((0.0, float(arg("--chimy", -5.0)), 4.8))
    bm = bmesh.new()
    box_bm(bm, (110.0, 16.0, 16.0), (0, 0, 0))
    m, nt, b, out = new_mat("SteamVol")
    for n in list(nt.nodes):
        if n.type != "OUTPUT_MATERIAL":
            nt.nodes.remove(n)
    vol = node(nt, "ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (0.85, 0.86, 0.88, 1)
    vol.inputs["Anisotropy"].default_value = 0.3
    nt.links.new(vol.outputs[0], out.inputs["Volume"])
    o = mesh_from_bm("SteamVolume2", bm, c, m, smooth=False)
    # volume box is static in world; shader uses world position
    box_center = Vector((6.0, 0.0, 9.0))
    o.location = box_center

    t = time_value(nt, "SteamTime")
    geo = node(nt, "ShaderNodeNewGeometry")
    P = geo.outputs["Position"]
    sep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(P, sep.inputs[0])
    px, py, pz = sep.outputs["X"], sep.outputs["Y"], sep.outputs["Z"]
    # chimney world position: root_x + ch_local.y (after -90 z rotation), y = -ch_local.x
    root_x0 = loco_root.location.x  # at frame 1? root keyed; location currently frame?
    chim_x0 = None
    # compute from FRONT0: chimney model y
    chim_x0 = (FRONT0 - (-7.95)) + ch_local.y
    # stack x at time t: chim_x0 - SPEED*t
    stack_x = math_node(nt, "MULTIPLY_ADD", t, -SPEED)
    stack_x = math_node(nt, "ADD", stack_x, chim_x0)
    stack_z = RAIL_TOP + ch_local.z
    # behind: distance backward (+x) from stack
    behind = math_node(nt, "SUBTRACT", px, stack_x)
    age = math_node(nt, "DIVIDE", behind, SPEED)  # seconds since emitted
    # centreline: rises quickly then slowly, drifts slightly in y and with wind
    rise = math_node(nt, "MULTIPLY", math_node(nt, "POWER", math_node(nt, "MAXIMUM", behind, 0.0), 0.62), 0.55)
    cz = math_node(nt, "ADD", stack_z + 0.3, rise)
    cy = math_node(nt, "MULTIPLY", behind, 0.012)
    # radius grows with age
    rad = math_node(nt, "MULTIPLY_ADD", math_node(nt, "POWER", math_node(nt, "MAXIMUM", behind, 0.0), 0.7), 0.42)
    rad = math_node(nt, "ADD", rad, 0.38)
    dyy = math_node(nt, "SUBTRACT", py, cy)
    dzz = math_node(nt, "SUBTRACT", pz, cz)
    # vertical extent a bit squashed
    dzz2 = math_node(nt, "MULTIPLY", dzz, 0.85)
    dist = math_node(nt, "SQRT", math_node(nt, "ADD", math_node(nt, "MULTIPLY", dyy, dyy), math_node(nt, "MULTIPLY", dzz2, dzz2)))
    # advected noise coordinates: move with the train? steam is left behind, so world-static plus slow rise
    nv = node(nt, "ShaderNodeCombineXYZ")
    nt.links.new(px, nv.inputs["X"])
    nt.links.new(py, nv.inputs["Y"])
    nt.links.new(math_node(nt, "SUBTRACT", pz, math_node(nt, "MULTIPLY", t, 0.35)), nv.inputs["Z"])
    n1 = noise(nt, nv.outputs[0], 0.55, 7.0, 0.62, 0.4)
    n2 = noise(nt, nv.outputs[0], 1.7, 6.0, 0.6, 0.6)
    n3 = noise(nt, nv.outputs[0], 4.5, 4.0, 0.55)
    nn = math_node(nt, "MULTIPLY", n1, 0.5)
    nn = math_node(nt, "ADD", nn, math_node(nt, "MULTIPLY", n2, 0.32))
    nn = math_node(nt, "ADD", nn, math_node(nt, "MULTIPLY", n3, 0.18))
    # warp distance by noise -> billows
    dw = math_node(nt, "ADD", dist, math_node(nt, "MULTIPLY_ADD", nn, math_node(nt, "MULTIPLY", rad, 1.3)))
    dw = math_node(nt, "SUBTRACT", dw, math_node(nt, "MULTIPLY", rad, 0.65))
    q = math_node(nt, "DIVIDE", dw, rad)
    tube = math_node(nt, "SUBTRACT", 1.0, q, clamp=True)
    tube = math_node(nt, "POWER", tube, 1.1)
    # erosion grows with age
    er = math_node(nt, "MULTIPLY_ADD", nn, 1.9)
    er = math_node(nt, "SUBTRACT", er, math_node(nt, "MULTIPLY_ADD", math_node(nt, "MINIMUM", age, 12.0), 0.035))
    er = math_node(nt, "SUBTRACT", er, 0.42)
    er = math_node(nt, "MINIMUM", math_node(nt, "MAXIMUM", er, 0.0), 1.0)
    dens = math_node(nt, "MULTIPLY", tube, er)
    # emission start at chimney, fade far back
    start = ramp(nt, behind, [(-1.2, (0, 0, 0, 1)), (-0.1, (1, 1, 1, 1))])
    fade = node(nt, "ShaderNodeMapRange")
    fade.inputs["From Min"].default_value = 30.0
    fade.inputs["From Max"].default_value = 75.0
    fade.inputs["To Min"].default_value = 1.0
    fade.inputs["To Max"].default_value = 0.0
    fade.clamp = True
    nt.links.new(behind, fade.inputs["Value"])
    dens = math_node(nt, "MULTIPLY", dens, start)
    dens = math_node(nt, "MULTIPLY", dens, fade.outputs["Result"])
    # chuffs: periodic puffs
    puff = math_node(nt, "SINE", math_node(nt, "MULTIPLY", behind, 1.35))
    puff = math_node(nt, "MULTIPLY_ADD", puff, 0.22)
    puff = math_node(nt, "ADD", puff, 0.9)
    dens = math_node(nt, "MULTIPLY", dens, puff)
    dens = math_node(nt, "MULTIPLY", dens, float(arg("--steam", 9.0)))
    nt.links.new(dens, vol.inputs["Density"])
    o.visible_shadow = True
    print("STEAM chim_x0", chim_x0)
    return o, chim_x0

# ------------------------------------------------------------------ lights and camera
def build_lights(loco_root, coach_roots, chim_x0):
    c = coll("Lights2")
    moon = bpy.data.lights.new("Moon2", "SUN")
    moon.energy = float(arg("--moon", 1.2))
    moon.color = (0.62, 0.74, 1.0)
    moon.angle = math.radians(1.5)
    mo = bpy.data.objects.new("Moon2", moon)
    c.objects.link(mo)
    mo.rotation_euler = (math.radians(float(arg("--moonx", 55))), 0, math.radians(float(arg("--moonz", 140))))
    # aurora fill from above
    af = bpy.data.lights.new("AuroraFill2", "SUN")
    af.energy = 0.35
    af.color = (0.45, 1.0, 0.65)
    af.angle = math.radians(60)
    afo = bpy.data.objects.new("AuroraFill2", af)
    c.objects.link(afo)
    afo.rotation_euler = (math.radians(25), 0, math.radians(200))
    # headlamp spot
    sp = bpy.data.lights.new("Headlamp2", "SPOT")
    sp.energy = float(arg("--lamp", 2500.0))
    sp.color = (1.0, 0.8, 0.55)
    sp.spot_size = math.radians(float(arg("--lampcone", 38)))
    sp.spot_blend = 0.6
    sp.shadow_soft_size = 0.18
    spo = bpy.data.objects.new("Headlamp2", sp)
    c.objects.link(spo)
    spo.parent = loco_root
    # lamp in model coords: front around y=-6.4, z=3.2. parent is rotated, so local coords = model coords
    spo.location = (0.0, -6.5, 3.2)
    spo.rotation_euler = (math.radians(-90), 0, 0)  # spot points -Z by default; rotate to point -Y (model front)
    # warm fill from headlamp onto front
    # firebox glow
    fb = bpy.data.lights.new("Firebox2", "POINT")
    fb.energy = 60
    fb.color = (1.0, 0.42, 0.12)
    fb.shadow_soft_size = 0.3
    fbo = bpy.data.objects.new("Firebox2", fb)
    c.objects.link(fbo)
    fbo.parent = loco_root
    fbo.location = (0.0, 6.0, 2.4)
    # cab glow
    cb = bpy.data.lights.new("Cab2", "POINT")
    cb.energy = 25
    cb.color = (1.0, 0.6, 0.28)
    cbo = bpy.data.objects.new("Cab2", cb)
    c.objects.link(cbo)
    cbo.parent = loco_root
    cbo.location = (0.0, 6.9, 3.1)
    # coach interior lights
    for k, (r, co) in enumerate(coach_roots):
        for j, yy in enumerate((-5.0, 0.0, 5.0)):
            li = bpy.data.lights.new(f"CoachLight_{k}_{j}", "POINT")
            li.energy = float(arg("--coachl", 18.0))
            li.color = (1.0, 0.68, 0.36)
            li.shadow_soft_size = 0.4
            lo = bpy.data.objects.new(li.name, li)
            c.objects.link(lo)
            lo.parent = r
            lo.location = (0.0, yy, 2.5)

def build_camera(loco_root):
    c = coll("Camera2")
    cam = bpy.data.cameras.new("Camera2")
    cam.lens = float(arg("--lens", 30.0))
    cam.dof.use_dof = True
    cam.dof.aperture_fstop = float(arg("--fstop", 3.2))
    co = bpy.data.objects.new("Camera2", cam)
    c.objects.link(co)
    bpy.context.scene.camera = co
    target = bpy.data.objects.new("CamTarget2", None)
    c.objects.link(target)
    target.parent = loco_root
    target.location = (float(arg("--tgx", 0.0)), float(arg("--tgy", -6.0)), float(arg("--tgz", 2.6)))
    cam.dof.focus_object = target
    tr = co.constraints.new("TRACK_TO")
    tr.target = target
    tr.track_axis = "TRACK_NEGATIVE_Z"
    tr.up_axis = "UP_Y"
    cx, cy, cz = float(arg("--camx", -8.0)), float(arg("--camy", -5.4)), float(arg("--camz", 0.9))
    push = float(arg("--push", 0.8))
    rnd = random.Random(3)
    for f in (1, FRAMES):
        u = (f - 1) / (FRAMES - 1)
        co.location = (cx + push * u, cy + 0.25 * u, cz + 0.05 * u)
        co.keyframe_insert("location", frame=f)
    # handheld drift
    for i in range(3):
        fc = co.driver_add("location", i) if False else None
    for fcurve_idx, amp in ((0, 0.015), (1, 0.02), (2, 0.025)):
        pass
    return co

def setup_render(scene):
    scene.render.engine = "CYCLES"
    scene.cycles.device = "GPU"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == "METAL"
    scene.cycles.samples = int(arg("--samples", 96))
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.volume_step_rate = 1.0
    scene.cycles.volume_max_steps = 512
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.02
    scene.render.resolution_x = 1920
    scene.render.resolution_y = 1080
    scene.render.resolution_percentage = 100
    scene.render.use_motion_blur = True
    scene.render.motion_blur_shutter = 0.5
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = FRAMES
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except Exception as e:
        print("look", e)
    scene.view_settings.exposure = float(arg("--exp", 0.0))
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_depth = "16"

def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    append_env()
    root, loco_objs, coach_roots, byname = build_train()
    apply_train_materials(loco_objs, coach_roots)
    build_terrain()
    build_sky(scene)
    build_fog()
    steam, chim_x0 = build_steam(root, byname)
    build_lights(root, coach_roots, chim_x0)
    build_camera(root)
    setup_render(scene)
    scene.frame_set(1)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    print("SAVED", OUT_BLEND)

build()

