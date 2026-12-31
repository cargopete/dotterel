
import bpy
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v5.blend')
sc = bpy.context.scene
m = bpy.data.materials['BeamVol']
nt = m.node_tree
pv = [n for n in nt.nodes if n.type == 'PRINCIPLED_VOLUME'][0]
for l in list(pv.inputs['Density'].links):
    nt.links.remove(l)
sep = [n for n in nt.nodes if n.type == 'SEPXYZ'][0]

def math(op, a=None, b=None, c=None, clamp=False):
    n = nt.nodes.new('ShaderNodeMath')
    n.operation = op
    n.use_clamp = clamp
    for idx, val in ((0, a), (1, b), (2, c)):
        if val is None:
            continue
        if isinstance(val, (int, float)):
            n.inputs[idx].default_value = val
        else:
            nt.links.new(val, n.inputs[idx])
    if op == 'MULTIPLY_ADD' and c is None:
        n.inputs[2].default_value = 0.0
    return n.outputs[0]

fwd = math('SUBTRACT', -6.7, sep.outputs['Y'])
fwd0 = math('MAXIMUM', fwd, 0.15)
rad = math('MULTIPLY_ADD', fwd0, 0.141, 0.25)
# radial distance from beam axis: axis drops 1.2 over 28 m
zc = math('MULTIPLY_ADD', fwd0, -1.2/28.0, 3.2)
dy = sep.outputs['X']
dz = math('SUBTRACT', sep.outputs['Z'], zc)
rr = math('SQRT', math('ADD', math('MULTIPLY', dy, dy), math('MULTIPLY', dz, dz)))
q = math('DIVIDE', rr, rad)
# soft edge: 1 - smoothstep
edge = math('SUBTRACT', 1.0, q, clamp=True)
edge = math('POWER', edge, 1.6)
fade = math('DIVIDE', fwd0, 26.0)
fade = math('SUBTRACT', 1.0, fade, clamp=True)
fade = math('POWER', fade, 1.3)
dens = math('MULTIPLY', edge, fade)
dens = math('MULTIPLY', dens, 0.028)
# start just in front of lamp
start = math('SUBTRACT', fwd, 0.1)
start = math('MULTIPLY', start, 4.0, clamp=True)
dens = math('MULTIPLY', dens, start)
nt.links.new(dens, pv.inputs['Density'])
pv.inputs['Color'].default_value = (1.0, 0.84, 0.58, 1)

sc.render.resolution_percentage = 45
sc.cycles.samples = 40
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t6_f0084.png'
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v6.blend')
bpy.ops.render.render(write_still=True)
print('DONE')

