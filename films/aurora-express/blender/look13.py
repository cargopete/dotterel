
import bpy
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v12look.blend')
sc = bpy.context.scene
nt = bpy.data.objects['SteamColumn'].material_slots[0].material.node_tree
nt.nodes['Math.040'].inputs[1].default_value = 0.58
nt.nodes['Math.048'].inputs[1].default_value = 5.5
nt.nodes['Math.055'].inputs[1].default_value = 0.08

def snow_top(matname, z0, z1, amount):
    m = bpy.data.materials.get(matname)
    if not m: 
        print('missing', matname); return
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type=='BSDF_PRINCIPLED')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['Object'], sep.inputs[0])
    mr = nt.nodes.new('ShaderNodeMapRange'); mr.clamp = True
    mr.inputs['From Min'].default_value = z0
    mr.inputs['From Max'].default_value = z1
    mr.inputs['To Min'].default_value = 0.0
    mr.inputs['To Max'].default_value = 1.0
    nt.links.new(sep.outputs['Z'], mr.inputs['Value'])
    noise = nt.nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 3.5
    noise.inputs['Detail'].default_value = 8.0
    nt.links.new(tc.outputs['Object'], noise.inputs['Vector'])
    mul = nt.nodes.new('ShaderNodeMath'); mul.operation='MULTIPLY'
    nt.links.new(mr.outputs['Result'], mul.inputs[0])
    nt.links.new(noise.outputs['Fac'], mul.inputs[1])
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position = 0.25
    ramp.color_ramp.elements[0].color = (0,0,0,1)
    ramp.color_ramp.elements[1].position = 0.55
    ramp.color_ramp.elements[1].color = (1,1,1,1)
    nt.links.new(mul.outputs[0], ramp.inputs['Fac'])
    amt = nt.nodes.new('ShaderNodeMath'); amt.operation='MULTIPLY'
    nt.links.new(ramp.outputs['Color'], amt.inputs[0])
    amt.inputs[1].default_value = amount
    mix = nt.nodes.new('ShaderNodeMix'); mix.data_type='RGBA'
    nt.links.new(amt.outputs[0], mix.inputs[0])
    if b.inputs['Base Color'].is_linked:
        nt.links.new(b.inputs['Base Color'].links[0].from_socket, mix.inputs[6])
    else:
        mix.inputs[6].default_value = b.inputs['Base Color'].default_value
    mix.inputs[7].default_value = (0.62, 0.66, 0.72, 1)
    nt.links.new(mix.outputs[2], b.inputs['Base Color'])
    print('snowtop', matname)

snow_top('Boiler', 3.7, 4.35, 0.85)
snow_top('Smokebox', 3.6, 4.3, 0.7)
snow_top('Cab_Roof', 3.9, 4.4, 0.9)
snow_top('Paint_Black', 3.5, 4.2, 0.6)

# wet sheen
for mn in ('Boiler','Smokebox','Paint_Black','Frame_Dark'):
    m = bpy.data.materials.get(mn)
    if not m: continue
    b = next((n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED'), None)
    if b and 'Coat Weight' in b.inputs and not b.inputs['Coat Weight'].is_linked:
        b.inputs['Coat Weight'].default_value = 0.35
        b.inputs['Coat Roughness'].default_value = 0.18
        print('coat', mn)

bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v13.blend')
sc.render.resolution_percentage = 50
sc.cycles.samples = 40
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t13_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE')

