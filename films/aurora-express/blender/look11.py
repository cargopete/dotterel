
import bpy
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v10.blend')
sc = bpy.context.scene
sv = bpy.data.objects['SteamColumn']
nt = sv.material_slots[0].material.node_tree
vol = [n for n in nt.nodes if n.type=='PRINCIPLED_VOLUME'][0]
dens_sock = vol.inputs['Density'].links[0].from_socket

tc = [n for n in nt.nodes if n.type=='TEX_COORD'][0]
sep = [n for n in nt.nodes if n.type=='SEPXYZ'][0]

def M(op, a=None, b=None, aval=None, bval=None):
    n = nt.nodes.new('ShaderNodeMath'); n.operation = op
    if a is not None: nt.links.new(a, n.inputs[0])
    elif aval is not None: n.inputs[0].default_value = aval
    if b is not None: nt.links.new(b, n.inputs[1])
    elif bval is not None: n.inputs[1].default_value = bval
    return n

fades = []
for sock in (sep.outputs['X'], sep.outputs['Y'], sep.outputs['Z']):
    ab = M('ABSOLUTE', sock)
    # 0.5 at edge, fade from 0.38 to 0.48
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.clamp = True
    mr.inputs['From Min'].default_value = 0.36
    mr.inputs['From Max'].default_value = 0.48
    mr.inputs['To Min'].default_value = 1.0
    mr.inputs['To Max'].default_value = 0.0
    nt.links.new(ab.outputs[0], mr.inputs['Value'])
    fades.append(mr.outputs['Result'])
f = M('MULTIPLY', fades[0], fades[1]).outputs[0]
f = M('MULTIPLY', f, fades[2]).outputs[0]
d = M('MULTIPLY', dens_sock, f).outputs[0]
nt.links.new(d, vol.inputs['Density'])

# stronger contrast on billow: find density multiplier 9 and raise erosion by scaling? 
# boost noise erosion by multiplying density? skip

bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v11.blend')
sc.render.resolution_percentage = 45
sc.cycles.samples = 36
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t11_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE t11')

