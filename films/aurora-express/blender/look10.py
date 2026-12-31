
import bpy
bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v9.blend')
sc = bpy.context.scene
sv = bpy.data.objects['SteamColumn']
sv.hide_render = False
# larger box so edges are outside frame and fade inside
sv.location = (0.0, 10.0, 12.0)
sv.scale = (16.0, 48.0, 20.0)

mat = sv.material_slots[0].material
nt = mat.node_tree
# rebuild density from scratch but keep material
nt.nodes.clear()
out = nt.nodes.new('ShaderNodeOutputMaterial')
vol = nt.nodes.new('ShaderNodeVolumePrincipled')
vol.inputs['Color'].default_value = (0.78, 0.80, 0.84, 1)
vol.inputs['Anisotropy'].default_value = 0.2
nt.links.new(vol.outputs['Volume'], out.inputs['Volume'])

def M(op, a=None, b=None, aval=None, bval=None, c=0.0):
    n = nt.nodes.new('ShaderNodeMath'); n.operation = op
    if a is not None: nt.links.new(a, n.inputs[0])
    elif aval is not None: n.inputs[0].default_value = aval
    if b is not None: nt.links.new(b, n.inputs[1])
    elif bval is not None: n.inputs[1].default_value = bval
    if op == 'MULTIPLY_ADD':
        n.inputs[2].default_value = c
    return n

tc = nt.nodes.new('ShaderNodeTexCoord')
sep = nt.nodes.new('ShaderNodeSeparateXYZ')
nt.links.new(tc.outputs['Object'], sep.inputs[0])
# local cube -0.5..0.5, object scale applied to mesh, coords unscaled
lx = M('MULTIPLY_ADD', sep.outputs['X'], bval=16.0, c=0.0).outputs[0]
ly = M('MULTIPLY_ADD', sep.outputs['Y'], bval=48.0, c=10.0).outputs[0]
lz = M('MULTIPLY_ADD', sep.outputs['Z'], bval=20.0, c=12.0).outputs[0]

along = M('SUBTRACT', ly, bval=-5.0).outputs[0]
apos = M('MAXIMUM', along, bval=0.0).outputs[0]

tim = nt.nodes.new('ShaderNodeValue')
tim.outputs[0].default_value = 0.0
tim.outputs[0].driver_add('default_value').driver.expression = 'frame/40'

comb = nt.nodes.new('ShaderNodeCombineXYZ')
nt.links.new(lx, comb.inputs['X'])
nt.links.new(ly, comb.inputs['Y'])
nt.links.new(lz, comb.inputs['Z'])

def noise(scale, detail):
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.noise_dimensions = '4D'
    n.inputs['Scale'].default_value = scale
    n.inputs['Detail'].default_value = detail
    n.inputs['Roughness'].default_value = 0.72
    nt.links.new(comb.outputs[0], n.inputs['Vector'])
    nt.links.new(tim.outputs[0], n.inputs['W'])
    return n

# warp centerline
wx = noise(0.35, 6)
wy = noise(0.42, 6)
wz = noise(0.38, 6)
# offset coords by noise
xoff = M('MULTIPLY_ADD', wx.outputs['Fac'], bval=3.2, c=-1.6).outputs[0]
zoff = M('MULTIPLY_ADD', wz.outputs['Fac'], bval=2.6, c=-1.3).outputs[0]
yoff = M('MULTIPLY_ADD', wy.outputs['Fac'], bval=2.2, c=-1.1).outputs[0]

xw = M('ADD', lx, xoff).outputs[0]
zw = M('ADD', lz, zoff).outputs[0]
aw = M('ADD', along, yoff).outputs[0]
awp = M('MAXIMUM', aw, bval=0.0).outputs[0]

# plume center drifts backward? train moves -X, rear is +Y local.
# center x stays 0, center z rises then the trail rolls back and spreads
rise = M('MULTIPLY_ADD', awp, bval=0.22, c=5.3).outputs[0]
# cap rise
rise2 = M('MINIMUM', rise, bval=9.2).outputs[0]

dx = xw
dz = M('SUBTRACT', zw, rise2).outputs[0]

# radius grows and is modulated by noise
rg = M('MULTIPLY_ADD', awp, bval=0.11, c=0.42).outputs[0]
rmod = M('MULTIPLY_ADD', wx.outputs['Fac'], bval=0.7, c=0.65).outputs[0]
rad = M('MULTIPLY', rg, rmod).outputs[0]
rad2 = M('MULTIPLY', rad, rad).outputs[0]
x2 = M('MULTIPLY', dx, dx).outputs[0]
xr = M('DIVIDE', x2, rad2).outputs[0]

vg = M('MULTIPLY_ADD', awp, bval=0.08, c=0.7).outputs[0]
vg2 = M('MULTIPLY', vg, vg).outputs[0]
dz2 = M('MULTIPLY', dz, dz).outputs[0]
zr = M('DIVIDE', dz2, vg2).outputs[0]
rr = M('ADD', xr, zr).outputs[0]
neg = M('MULTIPLY', rr, bval=-1.15).outputs[0]
shape = nt.nodes.new('ShaderNodeMath'); shape.operation='EXPONENT'
nt.links.new(neg, shape.inputs[0])

# fade along
fin = M('MULTIPLY_ADD', along, bval=1.2, c=0.4).outputs[0]
fin = M('MINIMUM', fin, bval=1.0).outputs[0]
fin = M('MAXIMUM', fin, bval=0.0).outputs[0]
fout = M('MULTIPLY_ADD', along, bval=-0.03, c=1.1).outputs[0]
fout = M('MINIMUM', fout, bval=1.0).outputs[0]
fout = M('MAXIMUM', fout, bval=0.0).outputs[0]
sh = M('MULTIPLY', shape.outputs[0], fin).outputs[0]
sh = M('MULTIPLY', sh, fout).outputs[0]

# strong billow erosion
bn = noise(0.9, 12)
bn2 = noise(2.4, 8)
mixn = M('MULTIPLY', bn.outputs['Fac'], bval=0.62).outputs[0]
mixn = M('MULTIPLY_ADD', bn2.outputs['Fac'], bval=0.55, c=0.0)
# connect addend
# redo properly
mixn = nt.nodes.new('ShaderNodeMath'); mixn.operation='MULTIPLY_ADD'
nt.links.new(bn2.outputs['Fac'], mixn.inputs[0])
mixn.inputs[1].default_value = 0.55
nt.links.new(M('MULTIPLY', bn.outputs['Fac'], bval=0.7).outputs[0], mixn.inputs[2])

er = M('SUBTRACT', mixn.outputs[0], bval=0.42).outputs[0]
er = M('MAXIMUM', er, bval=0.0).outputs[0]
er = M('MULTIPLY', er, bval=3.2).outputs[0]
er = M('MINIMUM', er, bval=1.0).outputs[0]

dens = M('MULTIPLY', sh, er).outputs[0]
near = M('MULTIPLY_ADD', awp, bval=-0.08, c=2.2).outputs[0]
near = M('MAXIMUM', near, bval=0.55).outputs[0]
dens = M('MULTIPLY', dens, near).outputs[0]
dens = M('MULTIPLY', dens, bval=9.0).outputs[0]
nt.links.new(dens, vol.inputs['Density'])

# box edge fade using object coords distance to boundary
# |coord| < 0.42
for axis, sock in (('x', sep.outputs['X']), ('y', sep.outputs['Y']), ('z', sep.outputs['Z'])):
    pass

bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v10.blend')
sc.render.resolution_percentage = 45
sc.cycles.samples = 40
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t10_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE t10')

