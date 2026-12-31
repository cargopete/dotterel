
import bpy
from mathutils import Vector
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v13.blend')
sc = bpy.context.scene
root = bpy.data.objects['LocoRoot']
sc.frame_set(84)
root84 = root.matrix_world.translation.x

def light(name, kind, loc, energy, color, size=3.0, target=None):
    ld = bpy.data.lights.new(name, kind)
    ld.energy = energy; ld.color = color
    if kind == 'AREA': ld.size = size
    o = bpy.data.objects.new(name, ld)
    sc.collection.objects.link(o)
    o.parent = root
    o.location = loc
    if target is not None:
        dd = Vector(target) - Vector(loc)
        o.rotation_euler = dd.to_track_quat('-Z', 'Y').to_euler()
light('WheelRim', 'AREA', (2.6, -1.0, 2.2), 900, (0.55, 0.72, 1.0), 4.0, (0.0, -1.0, 1.0))
light('WheelFill', 'AREA', (-4.5, -2.0, 1.6), 350, (0.62, 0.76, 1.0), 5.0, (-1.2, -2.0, 1.0))
light('WheelWarm', 'POINT', (-1.3, -4.6, 1.2), 120, (1.0, 0.55, 0.25))

base = sc.camera
def mk(name, lens):
    c = base.copy(); c.data = base.data.copy(); c.name = name
    sc.collection.objects.link(c)
    for con in list(c.constraints): c.constraints.remove(con)
    c.animation_data_clear()
    c.data.lens = lens
    c.data.dof.use_dof = True
    c.data.dof.focus_object = None
    c.data.dof.aperture_fstop = 2.8
    return c

def place(c, loc, target):
    c.location = loc
    d = Vector(target) - Vector(loc)
    c.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    c.data.dof.focus_distance = d.length

def rootx(f):
    sc.frame_set(f)
    return root.matrix_world.translation.x

# wheels: tracking, camera follows root
cw = mk('CamWheels', 42)
for f in (40, 100, 160):
    dx = rootx(f) - root84
    place(cw, (12.0 + dx, -9.5, 1.3), (18.5 + dx, 0.0, 1.5))
    cw.keyframe_insert('location', frame=f)
    cw.keyframe_insert('rotation_euler', frame=f)

# sky: slow drift
cs = mk('CamSky', 22)
for f, loc, tgt in ((110, (2.0, -10.0, 0.9), (12.0, 0.0, 8.5)), (168, (0.5, -10.5, 0.9), (10.0, 0.0, 9.0))):
    sc.frame_set(f)
    place(cs, loc, tgt)
    cs.keyframe_insert('location', frame=f)
    cs.keyframe_insert('rotation_euler', frame=f)

# passing: static camera ahead, loco approaches and passes
cp = mk('CamPass', 35)
place(cp, (-9.0, -7.2, 1.6), (2.0, 0.0, 2.4))

# departure: wide static
cd = mk('CamDepart', 45)
place(cd, (-30.0, -14.0, 2.5), (-5.0, 0.0, 3.5))

sc.render.resolution_x = 1920
sc.render.resolution_y = 1080
sc.render.resolution_percentage = 100
sc.cycles.samples = 64
jobs = [
 ('wheels', cw, (40, 100, 160), True),
 ('sky', cs, (110, 140, 168), False),
 ('pass', cp, (96, 132, 168), False),
 ('depart', cd, (84, 126, 168), False),
]
for name, cam, frames, lights in jobs:
    for ln in ('WheelRim','WheelFill','WheelWarm'):
        bpy.data.objects[ln].hide_render = not lights
    sc.camera = cam
    for f in frames:
        sc.frame_set(f)
        sc.render.filepath = f'/Users/pepe/src/aurora-blender2/stills/L_{name}_{f:03d}.png'
        bpy.ops.render.render(write_still=True)
print('DONE')

