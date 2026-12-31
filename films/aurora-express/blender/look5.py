
import bpy, math, bmesh
from mathutils import Vector

bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v4.blend')
sc = bpy.context.scene

sv = bpy.data.objects['SteamVolume2']
sv.scale = (1.0, 4.0, 2.5)

# steam breakup: stronger noise warp, lower density
nt = bpy.data.materials['SteamVol'].node_tree
# Math.027 multiplies rad by 1.3 for warp amplitude
if 'Math.027' in nt.nodes:
    nt.nodes['Math.027'].inputs[1].default_value = 2.4
nt.nodes['Math.050'].inputs[1].default_value = 2.4
# erosion threshold lower so more holes
if 'Math.039' in nt.nodes:
    nt.nodes['Math.039'].inputs[1].default_value = 0.30

# camera tracking
cam = sc.camera
cam.animation_data_clear()
cam.data.lens = 32
cam.data.dof.aperture_fstop = 3.5
for f, x in ((1, 7.0), (168, -5.0)):
    cam.location = (x, -8.6, 1.5)
    cam.keyframe_insert('location', frame=f)

# headlamp beam cone volume, parented to loco, pointing forward (-Y model)
root = bpy.data.objects['LocoRoot']
bm = bmesh.new()
# cone along -Y: apex near lamp, base far ahead
length = 28.0
r0 = 0.25
r1 = 4.2
segs = 24
apex = []
base = []
# build in model local coords
for i in range(segs):
    a = 2*math.pi*i/segs
    apex.append(bm.verts.new((r0*math.cos(a), -6.7, 3.2 + r0*math.sin(a))))
    base.append(bm.verts.new((r1*math.cos(a), -6.7 - length, 3.2 - 1.2 + r1*math.sin(a))))
for i in range(segs):
    j = (i+1) % segs
    bm.faces.new((apex[i], apex[j], base[j], base[i]))
bm.faces.new(list(reversed(base)))
me = bpy.data.meshes.new('BeamCone')
bm.to_mesh(me)
bm.free()
beam = bpy.data.objects.new('BeamCone', me)
sc.collection.objects.link(beam)
beam.parent = root

m = bpy.data.materials.new('BeamVol')
m.use_nodes = True
ntb = m.node_tree
for n in list(ntb.nodes):
    if n.type != 'OUTPUT_MATERIAL':
        ntb.nodes.remove(n)
out = [n for n in ntb.nodes if n.type == 'OUTPUT_MATERIAL'][0]
pv = ntb.nodes.new('ShaderNodeVolumePrincipled')
pv.inputs['Color'].default_value = (1.0, 0.86, 0.62, 1)
pv.inputs['Anisotropy'].default_value = 0.6
# density fades with distance from lamp along -Y, and radially
tc = ntb.nodes.new('ShaderNodeTexCoord')
sep = ntb.nodes.new('ShaderNodeSeparateXYZ')
ntb.links.new(tc.outputs['Object'], sep.inputs[0])
# object coords = model coords
dist = ntb.nodes.new('ShaderNodeMath'); dist.operation = 'SUBTRACT'
dist.inputs[0].default_value = -6.7
ntb.links.new(sep.outputs['Y'], dist.inputs[1])  # positive forward distance
mr = ntb.nodes.new('ShaderNodeMapRange')
mr.inputs['From Min'].default_value = 0.5
mr.inputs['From Max'].default_value = 26.0
mr.inputs['To Min'].default_value = 0.045
mr.inputs['To Max'].default_value = 0.004
mr.clamp = True
ntb.links.new(dist.outputs[0], mr.inputs['Value'])
ntb.links.new(mr.outputs['Result'], pv.inputs['Density'])
ntb.links.new(pv.outputs[0], out.inputs['Volume'])
# no surface
beam.data.materials.append(m)
beam.visible_shadow = False

# moon a bit stronger to lift shadowed slopes
bpy.data.objects['Moon2'].data.energy = 4.0

sc.render.resolution_percentage = 45
sc.cycles.samples = 40
for f in (1, 84, 160):
    sc.frame_set(f)
    sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t5_f%04d.png' % f
    bpy.ops.render.render(write_still=True)
    print('DONE', f)
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v5.blend')

