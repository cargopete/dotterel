
import bpy, math

bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v8.blend')
sc = bpy.context.scene

# remove blotch snow
for mn in ('Boiler','Smokebox','Paint_Black','Cab_Roof','Roof'):
    m = bpy.data.materials.get(mn)
    if not m: continue
    for n in m.node_tree.nodes:
        if n.type=='MIX' and n.name=='Mix.003' and n.inputs[0].is_linked:
            srcn = n.inputs[0].links[0].from_node
            if srcn.type=='MATH':
                srcn.inputs[1].default_value = 0.0

# restore v7 steam shader
old = bpy.data.materials.get('SteamVol')
if old:
    old.name = 'SteamVol_v8bad'
with bpy.data.libraries.load('/Users/pepe/src/aurora-blender2/aurora_b2_v7.blend', link=False) as (src, dst):
    dst.materials = ['SteamVol']
bpy.data.objects['SteamVolume2'].material_slots[0].material = dst.materials[0]
# hide the old soft cloud; new column replaces it
bpy.data.objects['SteamVolume2'].hide_render = True

# fog back down so rock reads, keep some depth haze
fog = bpy.data.materials['Fog'].node_tree
for n in fog.nodes:
    if n.type=='MATH' and n.operation=='MULTIPLY' and not n.inputs[1].is_linked:
        n.inputs[1].default_value = 0.0024
        print('fog', n.inputs[1].default_value)

# aurora rays subtler
wnt = sc.world.node_tree
for n in wnt.nodes:
    if n.type=='VALTORGB' and n.name in ('Color Ramp.005','Color Ramp.010','Color Ramp.015'):
        els = n.color_ramp.elements
        els[0].color = (0.82, 0.82, 0.82, 1)
        els[1].color = (0.98, 0.98, 0.98, 1)
        els[2].color = (1.08, 1.08, 1.08, 1)
        print('rays', n.name)
    if n.type=='VALTORGB' and n.name in ('Color Ramp.006','Color Ramp.011','Color Ramp.016'):
        els = n.color_ramp.elements
        els[0].color = (0.35, 0.35, 0.35, 1)
        els[1].color = (0.8, 0.8, 0.8, 1)
        els[2].color = (1.15, 1.15, 1.15, 1)
        print('gaps', n.name)

# snow speed up so shutter 0.5 streaks
ng = bpy.data.objects['SnowEmitter'].modifiers['Snow'].node_group
ng.nodes['Math'].inputs[1].default_value = 1.6
ng.nodes['Math.001'].inputs[1].default_value = -6.5
for n in ng.nodes:
    if n.bl_idname=='GeometryNodeDistributePointsInVolume':
        n.inputs['Density'].default_value = 0.28
    if n.bl_idname=='GeometryNodeMeshIcoSphere':
        n.inputs['Radius'].default_value = 0.012
print('snow speed set')

# near-lens flakes: duplicate emitter, move toward camera, bigger
src = bpy.data.objects['SnowEmitter']
near = src.copy()
near.data = src.data.copy()
near.name = 'SnowNear'
sc.collection.objects.link(near)
near.location = (2.0, -7.4, 1.2)
# unique modifier group
mod = near.modifiers['Snow']
mod.node_group = mod.node_group.copy()
nng = mod.node_group
for n in nng.nodes:
    if n.bl_idname=='GeometryNodeDistributePointsInVolume':
        n.inputs['Density'].default_value = 0.05
    if n.bl_idname=='GeometryNodeMeshIcoSphere':
        n.inputs['Radius'].default_value = 0.045
near.scale = (0.45, 0.25, 0.45)
print('near snow')

# new steam column + trail, parented to loco
root = bpy.data.objects['LocoRoot']
bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, 0))
sv = bpy.context.active_object
sv.name = 'SteamColumn'
sv.parent = root
# local: chimney around (0, -5.0, 4.8). Cube spans local x -6..6, y -8..28, z 4..18
sv.location = (0.0, 8.0, 11.0)
sv.scale = (10.0, 36.0, 16.0)

mat = bpy.data.materials.new('SteamColumnVol')
mat.use_nodes = True
nt = mat.node_tree
nt.nodes.clear()
out = nt.nodes.new('ShaderNodeOutputMaterial')
vol = nt.nodes.new('ShaderNodeVolumePrincipled')
vol.inputs['Color'].default_value = (0.86, 0.88, 0.92, 1)
vol.inputs['Anisotropy'].default_value = 0.35
nt.links.new(vol.outputs['Volume'], out.inputs['Volume'])

tc = nt.nodes.new('ShaderNodeTexCoord')
sep = nt.nodes.new('ShaderNodeSeparateXYZ')
nt.links.new(tc.outputs['Object'], sep.inputs[0])

# object coords are -1..1 in cube. Map to local meters.
def mmap(sock, scale, offset, name):
    n = nt.nodes.new('ShaderNodeMath'); n.operation='MULTIPLY_ADD'; n.name=name
    n.inputs[1].default_value = scale
    n.inputs[2].default_value = offset
    nt.links.new(sock, n.inputs[0])
    return n.outputs[0]

# cube local before scale is -0.5..0.5, object coords typically generated? TexCoord Object is in object space before? 
# In Blender, Object texture coordinate is in object local space, including... actually object coords are local coordinates of the shading point.
# For a cube of size 1, local is -0.5..0.5, then object scale multiplies mesh but coordinates stay local unscaled? 
# Shader object coordinates are the position in the object's local space, which includes the mesh coordinates, not multiplied by object scale.
lx = mmap(sep.outputs['X'], 10.0, 0.0, 'lx')   # meters, cube local * scale
ly = mmap(sep.outputs['Y'], 36.0, 8.0, 'ly')
lz = mmap(sep.outputs['Z'], 16.0, 11.0, 'lz')

# chimney local (0, -5.0, 4.8)
# along = ly - (-5) = distance backward (positive Y is rear)
along = nt.nodes.new('ShaderNodeMath'); along.operation='SUBTRACT'
nt.links.new(ly, along.inputs[0]); along.inputs[1].default_value = -5.0

# column center stays near chimney for along<1, then drifts back
# height of plume center: rises from 4.9 to 8.5 over first meters then levels and slowly rises
# radial in x
# column: exp(-x^2 / r^2) * vertical profile around chimney

def mathn(op, a=None, b=None, c=None, aval=None, bval=None):
    n = nt.nodes.new('ShaderNodeMath'); n.operation=op
    if a is not None: nt.links.new(a, n.inputs[0])
    elif aval is not None: n.inputs[0].default_value = aval
    if b is not None: nt.links.new(b, n.inputs[1])
    elif bval is not None: n.inputs[1].default_value = bval
    if op=='MULTIPLY_ADD':
        n.inputs[2].default_value = 0.0 if c is None else c
    return n

# radius grows with along
# r = 0.55 + 0.10*max(along,0)
apos = mathn('MAXIMUM', along.outputs[0], bval=0.0)
rgrow = mathn('MULTIPLY_ADD', apos.outputs[0], bval=0.09, c=0.55)
# x^2 + (y offset within column small)
x2 = mathn('MULTIPLY', lx, lx)
# for trail, center y is chimney, x spreads
r2 = mathn('MULTIPLY', rgrow.outputs[0], rgrow.outputs[0])
xr = mathn('DIVIDE', x2.outputs[0], r2.outputs[0])
neg = mathn('MULTIPLY', xr.outputs[0], bval=-1.0)
rad = mathn('POWER', aval=2.71828, b=neg.outputs[0])  # wrong, POWER is base^exp. use exp node

# use exp
def expn(sock):
    n = nt.nodes.new('ShaderNodeMath'); n.operation='EXPONENT'
    nt.links.new(sock, n.inputs[0])
    return n

radg = expn(neg.outputs[0])

# vertical: column from z=4.7 upward, center rises with along
# center_z = 5.2 + 0.55*along_clamped
rise = mathn('MULTIPLY_ADD', apos.outputs[0], bval=0.28, c=5.6)
dz = mathn('SUBTRACT', lz, rise.outputs[0])
dz2 = mathn('MULTIPLY', dz.outputs[0], dz.outputs[0])
# vertical thickness grows
vgrow = mathn('MULTIPLY_ADD', apos.outputs[0], bval=0.07, c=1.1)
v2 = mathn('MULTIPLY', vgrow.outputs[0], vgrow.outputs[0])
zr = mathn('DIVIDE', dz2.outputs[0], v2.outputs[0])
zneg = mathn('MULTIPLY', zr.outputs[0], bval=-1.0)
zg = expn(zneg.outputs[0])

shape = mathn('MULTIPLY', radg.outputs[0], zg.outputs[0])

# only behind chimney a bit and fade far
# along from -1 to 26
fade_in = mathn('MULTIPLY_ADD', along.outputs[0], bval=0.8, c=0.6)
fade_in_c = mathn('MINIMUM', fade_in.outputs[0], bval=1.0)
fade_in_c2 = mathn('MAXIMUM', fade_in_c.outputs[0], bval=0.0)
fade_out = mathn('MULTIPLY_ADD', along.outputs[0], bval=-0.035, c=1.05)
fade_out_c = mathn('MINIMUM', fade_out.outputs[0], bval=1.0)
fade_out_c2 = mathn('MAXIMUM', fade_out_c.outputs[0], bval=0.0)
shape2 = mathn('MULTIPLY', shape.outputs[0], fade_in_c2.outputs[0])
shape3 = mathn('MULTIPLY', shape2.outputs[0], fade_out_c2.outputs[0])

# noise breakup
noise = nt.nodes.new('ShaderNodeTexNoise')
noise.noise_dimensions = '4D'
noise.inputs['Scale'].default_value = 0.55
noise.inputs['Detail'].default_value = 12.0
noise.inputs['Roughness'].default_value = 0.7
comb = nt.nodes.new('ShaderNodeCombineXYZ')
nt.links.new(lx, comb.inputs['X'])
nt.links.new(ly, comb.inputs['Y'])
nt.links.new(lz, comb.inputs['Z'])
nt.links.new(comb.outputs[0], noise.inputs['Vector'])
# time
tim = nt.nodes.new('ShaderNodeValue'); tim.name='T'
tim.outputs[0].default_value = 0.0
drv = tim.outputs[0].driver_add('default_value').driver
drv.expression = 'frame/24'
nt.links.new(tim.outputs[0], noise.inputs['W'])

noise2 = nt.nodes.new('ShaderNodeTexNoise')
noise2.noise_dimensions = '4D'
noise2.inputs['Scale'].default_value = 1.6
noise2.inputs['Detail'].default_value = 10.0
noise2.inputs['Roughness'].default_value = 0.65
nt.links.new(comb.outputs[0], noise2.inputs['Vector'])
nt.links.new(tim.outputs[0], noise2.inputs['W'])

nsum = mathn('MULTIPLY', noise.outputs['Fac'], bval=0.65)
nsum2 = mathn('MULTIPLY_ADD', noise2.outputs['Fac'], bval=0.45)
nt.links.new(nsum.outputs[0], nsum2.inputs[2])
# billow: threshold
nb = mathn('SUBTRACT', nsum2.outputs[0], bval=0.28)
nb2 = mathn('MAXIMUM', nb.outputs[0], bval=0.0)
nb3 = mathn('MULTIPLY', nb2.outputs[0], bval=2.4)

dens = mathn('MULTIPLY', shape3.outputs[0], nb3.outputs[0])
# denser near stack
nearstack = mathn('MULTIPLY_ADD', apos.outputs[0], bval=-0.06, c=1.8)
nearstack2 = mathn('MAXIMUM', nearstack.outputs[0], bval=0.7)
dens2 = mathn('MULTIPLY', dens.outputs[0], nearstack2.outputs[0])
dens3 = mathn('MULTIPLY', dens2.outputs[0], bval=6.5)
nt.links.new(dens3.outputs[0], vol.inputs['Density'])

sv.data.materials.append(mat)
print('steam column built')

# lights for steam
bpy.data.objects['SteamMoon'].data.energy = 9000
bpy.data.objects['SteamMoon2'].data.energy = 7000
bpy.data.objects['SteamWarm'].data.energy = 1600

sc.view_settings.exposure = -1.05
sc.render.use_motion_blur = True
sc.render.motion_blur_shutter = 0.5

bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v9.blend')
sc.render.resolution_percentage = 45
sc.cycles.samples = 40
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t9_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE t9')

