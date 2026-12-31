
import bpy, math
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v6.blend')
sc = bpy.context.scene
for o in bpy.data.objects:
    if o.type != 'MESH':
        continue
    n = o.name
    if not any(k in n for k in ('Driver', 'Wheelset', 'Side_Rod', 'Main_Rod', 'Crosshead')):
        continue
    vals = []
    locs = []
    for f in (1, 40, 84, 160):
        sc.frame_set(f)
        vals.append(round(math.degrees(o.rotation_euler.x), 1))
        locs.append(tuple(round(v, 3) for v in o.location))
    print(n, 'rotx', vals, 'loc', locs[0], locs[-1])
root = bpy.data.objects['LocoRoot']
for f in (1, 160):
    sc.frame_set(f)
    print('root', f, round(root.matrix_world.translation.x, 3))

