
import bpy
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v11.blend')
sc = bpy.context.scene
sv = bpy.data.objects['SteamColumn']
nt = sv.material_slots[0].material.node_tree
vol = [n for n in nt.nodes if n.type=='PRINCIPLED_VOLUME'][0]
src = vol.inputs['Density'].links[0].from_socket
sub = nt.nodes.new('ShaderNodeMath'); sub.operation='SUBTRACT'
nt.links.new(src, sub.inputs[0])
sub.inputs[1].default_value = 0.18
mx = nt.nodes.new('ShaderNodeMath'); mx.operation='MAXIMUM'
nt.links.new(sub.outputs[0], mx.inputs[0])
mx.inputs[1].default_value = 0.0
mul = nt.nodes.new('ShaderNodeMath'); mul.operation='MULTIPLY'
nt.links.new(mx.outputs[0], mul.inputs[0])
mul.inputs[1].default_value = 1.6
nt.links.new(mul.outputs[0], vol.inputs['Density'])
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v12look.blend')
sc.render.resolution_percentage = 45
sc.cycles.samples = 36
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t12_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE')

