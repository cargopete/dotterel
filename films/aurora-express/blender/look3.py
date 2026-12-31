
import bpy, math, numpy as np
from mathutils import Vector

bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v2.blend')
sc = bpy.context.scene

# ---------- camera: side, low, tighter ----------
cam = sc.camera
cam.animation_data_clear()
cam.data.lens = 32
cam.data.dof.aperture_fstop = 2.8
for f in (1, 168):
    u = (f - 1) / 167
    cam.location = (2.2 + 0.6 * u, -8.2 + 0.3 * u, 1.45)
    cam.keyframe_insert('location', frame=f)

# ---------- steam: lit, less opaque ----------
nt = bpy.data.materials['SteamVol'].node_tree
nt.nodes['Math.050'].inputs[1].default_value = 1.8
vol = nt.nodes['Principled Volume']
vol.inputs['Color'].default_value = (0.92, 0.93, 0.95, 1)
vol.inputs['Anisotropy'].default_value = 0.45

root = bpy.data.objects['LocoRoot']
def pt(name, loc, energy, color, size=1.5):
    li = bpy.data.lights.new(name, 'POINT')
    li.energy = energy
    li.color = color
    li.shadow_soft_size = size
    o = bpy.data.objects.new(name, li)
    sc.collection.objects.link(o)
    o.parent = root
    o.location = loc
    return o

# model coords: front -Y. chimney around y=-5, z=4.8. steam trails +Y (behind)
pt('SteamMoon', (-2.5, -1.0, 10.5), 9000, (0.62, 0.76, 1.0), 4.0)
pt('SteamMoon2', (-2.0, 8.0, 10.0), 7000, (0.62, 0.76, 1.0), 5.0)
pt('SteamWarm', (0.0, -4.6, 3.2), 900, (1.0, 0.5, 0.2), 1.2)

# moon rim from far side / behind
moon = bpy.data.objects['Moon2']
moon.data.energy = 3.2
moon.rotation_euler = (math.radians(62), 0, math.radians(-40))

# headlamp stronger
bpy.data.objects['Headlamp2'].data.energy = 6000

# ---------- snow flakes bigger and brighter ----------
ng = bpy.data.objects['SnowEmitter'].modifiers['Snow'].node_group
for n in ng.nodes:
    if n.bl_idname == 'GeometryNodeMeshIcoSphere':
        n.inputs['Radius'].default_value = 0.028
snowmat = None
for s in bpy.data.objects['SnowEmitter'].material_slots:
    snowmat = s.material
if snowmat and snowmat.use_nodes:
    for n in snowmat.node_tree.nodes:
        if n.type == 'BSDF_PRINCIPLED':
            n.inputs['Base Color'].default_value = (0.9, 0.93, 1.0, 1)
            if 'Emission Strength' in n.inputs:
                n.inputs['Emission Color'].default_value = (0.8, 0.88, 1.0, 1)
                n.inputs['Emission Strength'].default_value = 1.5
        if n.type == 'EMISSION':
            n.inputs['Strength'].default_value = 2.0

# ---------- terrain: sharper ridges ----------
terr = bpy.data.objects['Terrain']
me = terr.data
nv = len(me.vertices)
co = np.empty(nv * 3, dtype=np.float32)
me.vertices.foreach_get('co', co)
co = co.reshape(-1, 3)
X, Y, Z = co[:, 0], co[:, 1], co[:, 2]

def ridged(x, y, octaves, seed):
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
        a *= 0.55
        f *= 2.1
    return v / norm

d = np.abs(Y)
t = np.clip((d - 70.0) / 500.0, 0, 1)
t = t * t * (3 - 2 * t)
detail = (ridged(X * 0.018, Y * 0.018, 5, 2.0) - 0.45) * 28.0
detail += (ridged(X * 0.045, Y * 0.045, 4, 7.0) - 0.45) * 9.0
# gullies
detail -= np.clip(ridged(X * 0.012 + 5, Y * 0.012, 4, 9.0) - 0.62, 0, 1) * 40.0
Z2 = Z + t * detail
co[:, 2] = Z2
me.vertices.foreach_set('co', co.astype(np.float32).ravel())
me.update()

# ---------- aurora: softer lower edge, more fold, less barcode ----------
wnt = sc.world.node_tree
# profile ramps: find color ramps whose first stops are the aurora profile
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        pos = [round(e.position, 3) for e in els]
        if pos[:2] == [-0.02, 0.015] or (len(pos) >= 2 and abs(els[0].position + 0.02) < 0.001):
            els[0].position = -0.12
            els[1].position = 0.06
            print('softened profile', n.name)
        # rays ramp
        if len(pos) == 3 and abs(els[0].position - 0.3) < 0.001 and abs(els[1].position - 0.5) < 0.001:
            els[0].color = (0.35, 0.35, 0.35, 1)
            els[2].color = (1.15, 1.15, 1.15, 1)
            print('softened rays', n.name)

# increase curtain fold by scaling the multiply constants that set fold amplitude
for n in wnt.nodes:
    if n.type == 'MATH' and n.operation == 'MULTIPLY_ADD':
        if abs(n.inputs[1].default_value - 0.07) < 1e-4:
            n.inputs[1].default_value = 0.16
            print('fold', n.name)
        if abs(n.inputs[1].default_value - 0.08) < 1e-4:
            n.inputs[1].default_value = 0.14
            print('warp', n.name)

sc.view_settings.exposure = 0.35
sc.render.resolution_percentage = 50
sc.cycles.samples = 48
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t3_f0084.png'
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v3.blend')
bpy.ops.render.render(write_still=True)
print('DONE t3')

