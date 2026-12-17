"""Generate the Hollin Bridge stylized meshes as .glb files.

Run: blender --background --python tools/assets/gen_assets.py
Output: godot/assets/*.glb. Deterministic (fixed seeds). Pivots sit at the centre of each
asset's base on the ground. Blender is Z-up; the exporter maps it to Godot's Y-up, so Blender +Y
is Godot -Z. Objects named "*-colonly" become invisible static trimesh colliders when Godot imports the file.
"""
import math
import os
import random

import bpy

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "godot", "assets")
_mats = {}


def mat(name, rgb, rough=0.9, emit=None):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    # Colours below are sRGB; Blender wants linear.
    b.inputs["Base Color"].default_value = (*[c ** 2.2 for c in rgb], 1)
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = 4.0
    _mats[name] = m
    return m


STONE = lambda: mat("stone", (0.45, 0.43, 0.4))
STONE_DK = lambda: mat("stone_dark", (0.3, 0.29, 0.28))
PLASTER = lambda: mat("plaster", (0.82, 0.74, 0.58))
PLASTER2 = lambda: mat("plaster_warm", (0.78, 0.6, 0.45))
TIMBER = lambda: mat("timber", (0.25, 0.16, 0.1))
THATCH = lambda: mat("thatch", (0.62, 0.5, 0.25), 1.0)
TILE = lambda: mat("tile", (0.55, 0.22, 0.14), 0.8)
DARK = lambda: mat("dark", (0.04, 0.04, 0.05))
WOOD = lambda: mat("wood", (0.4, 0.28, 0.17))
BARK = lambda: mat("bark", (0.3, 0.2, 0.13))
LEAF = lambda: mat("leaf", (0.2, 0.38, 0.14))
LEAF2 = lambda: mat("leaf_light", (0.36, 0.5, 0.16))
IRON = lambda: mat("iron", (0.08, 0.08, 0.09), 0.5)
GLOW = lambda: mat("lantern_glow", (1.0, 0.75, 0.35), 0.4, emit=(1.0, 0.6, 0.2))


def reset():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()


def finish(obj, m):
    obj.data.materials.clear()
    obj.data.materials.append(m)
    return obj


def box(loc, size, m, rot=0.0):
    bpy.ops.mesh.primitive_cube_add(location=loc)
    o = bpy.context.object
    o.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
    o.rotation_euler.z = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return finish(o, m)


def cyl(loc, r1, r2, h, m, verts=8):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=h, location=(loc[0], loc[1], loc[2] + h / 2))
    return finish(bpy.context.object, m)


def mesh_obj(name, verts, faces, m):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    return finish(o, m)


def prism_roof(w, d, h, over, z0, m, ridge_along_x=True):
    """Gabled roof, ridge along x, eaves overhanging by `over`."""
    hw, hd = w / 2 + over, d / 2 + over
    v = [(-hw, -hd, z0), (hw, -hd, z0), (hw, hd, z0), (-hw, hd, z0), (-hw, 0, z0 + h), (hw, 0, z0 + h)]
    f = [(0, 1, 5, 4), (2, 3, 4, 5), (0, 4, 3), (1, 2, 5), (3, 2, 1, 0)]
    o = mesh_obj("roof", v, f, m)
    return o


def extrude_profile(name, pts, x0, x1, m):
    """Solid from a (y, z) polygon extruded between x0 and x1."""
    n = len(pts)
    v = [(x0, y, z) for y, z in pts] + [(x1, y, z) for y, z in pts]
    f = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        f.append((i, j, n + j, n + i))
    return mesh_obj(name, v, f, m)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.object
    o.name = name
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.uv.smart_project(island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def export(name, visual, col=None):
    bpy.ops.object.select_all(action="DESELECT")
    visual.name = name
    visual.select_set(True)
    if col is not None:
        col.name = name + "-colonly"
        col.select_set(True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True)
    print("wrote", path)
    reset()


def bridge():
    half, crown, width = 7.0, 1.4, 4.0
    hx = width / 2
    ys = [-half + i * 1.0 for i in range(15)]
    top = [(y, crown * (1 - (y / half) ** 2)) for y in ys]
    # Underside: solid abutments at the ends, an elliptical arch between.
    arch = [(y / 2.0, -1.4 + 2.2 * math.sqrt(max(0.0, 1 - (y / 2.0 / 4.6) ** 2))) for y in range(-9, 10)]
    arch = [(y, z) for y, z in arch if abs(y) <= 4.6]
    bottom = [(half, -2.4), (4.6, -2.4)] + [(y, z) for y, z in reversed(arch)] + [(-4.6, -2.4), (-half, -2.4)]
    body = extrude_profile("body", top[::-1] and top + bottom, -hx, hx, STONE())
    parts = [body]
    for side in (-1, 1):
        x0, x1 = (side * (hx - 0.35), side * hx) if side > 0 else (side * hx, side * (hx - 0.35))
        wall = [(y, z) for y, z in top] + [(y, z + 0.6) for y, z in reversed(top)]
        parts.append(extrude_profile("parapet", wall, x0, x1, STONE_DK()))
        for i, (y, z) in enumerate(top[::2]):
            parts.append(box((side * (hx - 0.175), y, z + 0.68), (0.5, 0.5, 0.18), STONE()))
    vis = join(parts, "Bridge")
    # Collision: the deck slab and the parapets.
    cparts = [extrude_profile("c1", top + [(half, -0.6), (-half, -0.6)], -hx, hx, STONE())]
    for side in (-1, 1):
        x0, x1 = sorted((side * (hx - 0.35), side * hx))
        cparts.append(extrude_profile("c2", top + [(y, z + 0.6) for y, z in reversed(top)], x0, x1, STONE()))
    col = join(cparts, "col")
    export("bridge", vis, col)


def windows(parts, w, d, wall_h, spots):
    for (x, y, side) in spots:
        # side: 'f' front (-y), 'b' back (+y), 'l' left (-x), 'r' right (+x)
        z = wall_h * 0.55 + 0.5
        horizontal = side in ("f", "b")
        sx, sy = (0.7, 0.14) if horizontal else (0.14, 0.7)
        parts.append(box((x, y, z), (sx + 0.2, sy + 0.04, 0.9), TIMBER()))
        parts.append(box((x, y, z), (sx, sy + 0.06, 0.7), DARK()))


def cottage(name, w, d, wall_h, roof, wall_m, roof_h, chimney_x, lean_to=False):
    f = 0.45
    parts = [box((0, 0, f / 2), (w + 0.3, d + 0.3, f), STONE_DK())]
    parts.append(box((0, 0, f + wall_h / 2), (w, d, wall_h), wall_m))
    # Timber framing: corner posts, a mid-height beam and a gable truss.
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box((sx * w / 2, sy * d / 2, f + wall_h / 2), (0.2, 0.2, wall_h + 0.05), TIMBER()))
    for sy in (-1, 1):
        parts.append(box((0, sy * (d / 2 + 0.02), f + wall_h - 0.12), (w + 0.1, 0.12, 0.2), TIMBER()))
        parts.append(box((0, sy * (d / 2 + 0.02), f + 0.1), (w + 0.1, 0.12, 0.2), TIMBER()))
        for x in (-w / 4, w / 4):
            parts.append(box((x, sy * (d / 2 + 0.02), f + wall_h / 2), (0.14, 0.1, wall_h), TIMBER()))
    # Door at the front (-y) with a step and recessed frame.
    parts.append(box((0, -d / 2 - 0.04, f + 0.95), (1.1, 0.12, 1.9), TIMBER()))
    parts.append(box((0, -d / 2 - 0.1, f + 0.9), (0.85, 0.06, 1.7), WOOD()))
    parts.append(box((0, -d / 2 - 0.5, f / 2), (1.4, 0.7, f), STONE()))
    windows(parts, w, d, wall_h + f, [(-w / 3, -d / 2 - 0.02, "f"), (w / 3, -d / 2 - 0.02, "f"),
                                         (0, d / 2 + 0.02, "b"), (w / 2 + 0.02, 0, "r")])
    parts.append(prism_roof(w, d, roof_h, 0.5, f + wall_h, roof))
    parts.append(box((0, 0, f + wall_h + roof_h + 0.02), (w + 1.1, 0.25, 0.18), roof))
    parts.append(box((chimney_x, d / 4, f + wall_h + roof_h * 0.55), (0.7, 0.7, roof_h * 1.3 + 0.9), STONE()))
    parts.append(box((chimney_x, d / 4, f + wall_h + roof_h * 1.2 + 0.5), (0.85, 0.85, 0.15), STONE_DK()))
    col_parts = [box((0, 0, (wall_h + f) / 2), (w + 0.3, d + 0.3, wall_h + f), STONE())]
    if lean_to:
        lw = 2.2
        parts.append(box((w / 2 + lw / 2, 0, f + 1.0), (lw, d * 0.7, 2.0), wall_m))
        parts.append(box((w / 2 + lw / 2, 0, f + 2.1), (lw + 0.4, d * 0.7 + 0.4, 0.15), roof))
        col_parts.append(box((w / 2 + lw / 2, 0, f + 1.0), (lw, d * 0.7, 2.0), STONE()))
    export(name, join(parts, "Cottage"), join(col_parts, "col"))


def tree_conifer(name, tiers, height, seed):
    rng = random.Random(seed)
    parts = [cyl((0, 0, 0), 0.38, 0.16, height * 0.45, BARK(), 7)]
    for i in range(tiers):
        t = i / (tiers - 1)
        r = (2.0 - 1.3 * t) * height / 6
        z = height * 0.22 + t * height * 0.62
        c = cyl((0, 0, z), r, 0.05, height * 0.3, LEAF() if i % 2 == 0 else LEAF2(), 7)
        c.rotation_euler.z = rng.random()
        parts.append(c)
    export(name, join(parts, "Tree"), join([cyl((0, 0, 0), 0.4, 0.4, 3.0, BARK(), 8)], "col"))


def tree_round(name, seed):
    rng = random.Random(seed)
    parts = [cyl((0, 0, 0), 0.45, 0.2, 2.8, BARK(), 7)]
    for i, (x, y, z, r) in enumerate([(0, 0, 4.0, 1.9), (0.9, 0.3, 3.4, 1.4), (-0.8, -0.4, 3.6, 1.5), (0.1, 0.8, 4.9, 1.2)]):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=r, location=(x, y, z))
        o = bpy.context.object
        for v in o.data.vertices:
            v.co *= 0.85 + rng.random() * 0.3
        parts.append(finish(o, LEAF2() if i % 2 else LEAF()))
    export(name, join(parts, "Tree"), join([cyl((0, 0, 0), 0.45, 0.45, 3.0, BARK(), 8)], "col"))


def rock(name, seed, scale):
    rng = random.Random(seed)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=1.0, location=(0, 0, 0))
    o = bpy.context.object
    for v in o.data.vertices:
        k = 0.75 + rng.random() * 0.5
        v.co.x *= k * scale * 1.2
        v.co.y *= (0.75 + rng.random() * 0.5) * scale
        v.co.z = max(v.co.z * k * scale * 0.7, -0.1 * scale)
    finish(o, STONE_DK() if seed % 2 else STONE())
    vis = join([o], "Rock")
    bpy.ops.object.shade_flat()
    export(name, vis)


def fence():
    parts = []
    for x in (-1.0, 1.0):
        parts.append(box((x, 0, 0.5), (0.14, 0.14, 1.0), WOOD()))
    for z in (0.35, 0.75):
        parts.append(box((0, 0, z), (2.1, 0.07, 0.1), WOOD()))
    export("fence", join(parts, "Fence"), join([box((0, 0, 0.5), (2.1, 0.15, 1.0), WOOD())], "col"))


def signpost():
    parts = [box((0, 0, 1.2), (0.16, 0.16, 2.4), WOOD())]
    parts.append(box((0.45, -0.1, 2.0), (1.0, 0.06, 0.28), PLASTER2()))
    parts.append(box((-0.4, -0.1, 1.6), (0.9, 0.06, 0.26), PLASTER()))
    export("signpost", join(parts, "Signpost"), join([box((0, 0, 1.2), (0.3, 0.3, 2.4), WOOD())], "col"))


def lantern():
    parts = [cyl((0, 0, 0), 0.14, 0.09, 2.5, IRON(), 6)]
    parts.append(box((0.28, 0, 2.4), (0.6, 0.06, 0.06), IRON()))
    parts.append(box((0.5, 0, 2.18), (0.24, 0.24, 0.34), GLOW()))
    parts.append(box((0.5, 0, 2.4), (0.34, 0.34, 0.06), IRON()))
    export("lantern", join(parts, "Lantern"), join([cyl((0, 0, 0), 0.2, 0.2, 2.5, IRON(), 6)], "col"))


def main():
    os.makedirs(OUT, exist_ok=True)
    reset()
    bridge()
    cottage("cottage_a", 5.0, 4.0, 2.4, THATCH(), PLASTER(), 1.9, -1.4)
    cottage("cottage_b", 6.0, 4.6, 2.6, TILE(), PLASTER2(), 2.2, 1.8, lean_to=True)
    cottage("cottage_c", 4.0, 3.6, 2.2, THATCH(), PLASTER2(), 1.7, 1.0)
    tree_conifer("tree_pine", 4, 7.0, 1)
    tree_conifer("tree_fir", 3, 5.0, 2)
    tree_round("tree_oak", 3)
    rock("rock_a", 1, 1.0)
    rock("rock_b", 2, 0.6)
    fence()
    signpost()
    lantern()


main()
