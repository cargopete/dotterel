
import bpy, math
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v3.blend')
sc = bpy.context.scene
wnt = sc.world.node_tree
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        pos = [round(e.position, 3) for e in els]
        print('RAMP', n.name, pos, [tuple(round(c,2) for c in e.color) for e in els])
    if n.type == 'MATH' and n.operation == 'MULTIPLY':
        if not n.inputs[1].is_linked:
            pass
# snow
ng = bpy.data.objects['SnowEmitter'].modifiers['Snow'].node_group
for n in ng.nodes:
    if n.bl_idname == 'GeometryNodeMeshIcoSphere':
        n.inputs['Radius'].default_value = 0.011
    if n.bl_idname == 'GeometryNodeDistributePointsInVolume':
        n.inputs['Density'].default_value = 1.1
sc.camera.data.dof.aperture_fstop = 4.0

# restore ray contrast a bit
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        if len(els) == 3 and abs(els[0].position - 0.3) < 0.001 and abs(els[1].position - 0.5) < 0.001:
            els[0].color = (0.12, 0.12, 0.12, 1)
            els[1].color = (0.55, 0.55, 0.55, 1)
            els[2].color = (1.7, 1.7, 1.7, 1)

# soften aurora lower border
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        if len(els) >= 2 and abs(els[0].position + 0.02) < 0.002:
            els[0].position = -0.10
            els[1].position = 0.05
            print('soft', n.name)

# violet in upper aurora: shift green ramps
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        cols = [tuple(round(c,2) for c in e.color) for e in els]
        if cols and cols[0][1] > 0.8 and cols[0][0] < 0.4:
            # upper stops toward violet
            els[-1].color = (0.55, 0.18, 0.85, 1)
            if len(els) > 2:
                els[-2].color = (0.32, 0.35, 0.9, 1)
            print('violet', n.name, cols)

sc.render.resolution_percentage = 50
sc.cycles.samples = 48
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t4_f0084.png'
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v4.blend')
bpy.ops.render.render(write_still=True)
print('DONE t4')

