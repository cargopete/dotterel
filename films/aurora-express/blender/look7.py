
import bpy, math, numpy as np

bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v6.blend')
sc = bpy.context.scene

# ---------------- world: dark sky, stars, folded aurora curtains ----------------
w = sc.world
nt = w.node_tree
for n in list(nt.nodes):
    nt.nodes.remove(n)

def N(kind, **kw):
    n = nt.nodes.new(kind)
    for k, v in kw.items():
        setattr(n, k, v)
    return n

def M(op, a=None, b=None, c=None, clamp=False):
    n = N('ShaderNodeMath', operation=op, use_clamp=clamp)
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

def MIX(fac, c1, c2, blend='MIX'):
    n = N('ShaderNodeMix', data_type='RGBA', blend_type=blend)
    if isinstance(fac, (int, float)):
        n.inputs[0].default_value = fac
    else:
        nt.links.new(fac, n.inputs[0])
    for idx, val in ((6, c1), (7, c2)):
        if isinstance(val, tuple):
            n.inputs[idx].default_value = val
        else:
            nt.links.new(val, n.inputs[idx])
    return n.outputs[2]

def RAMP(fac, stops, interp=None):
    n = N('ShaderNodeValToRGB')
    if interp:
        n.color_ramp.interpolation = interp
    els = n.color_ramp.elements
    while len(els) > 1:
        els.remove(els[-1])
    els[0].position = stops[0][0]
    els[0].color = stops[0][1]
    for p, c in stops[1:]:
        e = els.new(p)
        e.color = c
    if isinstance(fac, (int, float)):
        n.inputs['Fac'].default_value = fac
    else:
        nt.links.new(fac, n.inputs['Fac'])
    return n.outputs['Color']

def NOISE(vec, scale, detail=6.0, rough=0.55, distortion=0.0):
    n = N('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = scale
    n.inputs['Detail'].default_value = detail
    n.inputs['Roughness'].default_value = rough
    n.inputs['Distortion'].default_value = distortion
    nt.links.new(vec, n.inputs['Vector'])
    return n.outputs['Fac']

def COMB(x, y, z):
    n = N('ShaderNodeCombineXYZ')
    for idx, val in enumerate((x, y, z)):
        if isinstance(val, (int, float)):
            n.inputs[idx].default_value = val
        else:
            nt.links.new(val, n.inputs[idx])
    return n.outputs[0]

out = N('ShaderNodeOutputWorld')
bg = N('ShaderNodeBackground')
nt.links.new(bg.outputs[0], out.inputs['Surface'])
tc = N('ShaderNodeTexCoord')
d = tc.outputs['Generated']
sep = N('ShaderNodeSeparateXYZ')
nt.links.new(d, sep.inputs[0])
dx, dy, dz = sep.outputs['X'], sep.outputs['Y'], sep.outputs['Z']

# time
tv = N('ShaderNodeValue')
tv.name = 'SkyTime'
tv.label = 'SkyTime'
drv = tv.outputs[0].driver_add('default_value')
drv.driver.type = 'SCRIPTED'
drv.driver.expression = 'frame/24.0'

t = tv.outputs[0]
elev = dz
phi = M('ARCTAN2', dy, dx)

# dark night gradient
grad = RAMP(elev, [(-0.05, (0.004, 0.007, 0.016, 1)), (0.15, (0.0025, 0.0045, 0.011, 1)), (0.6, (0.0008, 0.0016, 0.005, 1)), (1.0, (0.0004, 0.0008, 0.003, 1))])

# stars
vor = N('ShaderNodeTexVoronoi', feature='F1')
vor.inputs['Scale'].default_value = 620.0
nt.links.new(d, vor.inputs['Vector'])
sd = RAMP(vor.outputs['Distance'], [(0.0, (1, 1, 1, 1)), (0.035, (0, 0, 0, 1))])
sp = RAMP(vor.outputs['Color'], [(0.0, (0, 0, 0, 1)), (0.955, (0, 0, 0, 1)), (0.956, (1, 1, 1, 1))])
stars = MIX(1.0, sd, sp, 'MULTIPLY')
star_above = RAMP(elev, [(0.0, (0, 0, 0, 1)), (0.1, (1, 1, 1, 1))])
stars = MIX(1.0, stars, star_above, 'MULTIPLY')
stars = MIX(1.0, stars, (1.4, 1.5, 1.8, 1), 'MULTIPLY')

def curtain(freq, phase, base, height, warp, speed, rayfreq, strength, hue_shift):
    p = M('ADD', phi, M('MULTIPLY', t, 0.004))
    a = M('ADD', M('MULTIPLY', p, freq), phase)
    a = M('ADD', a, M('MULTIPLY', t, speed))
    fold = M('SINE', a)
    fold2 = M('SINE', M('MULTIPLY_ADD', a, 0.53, 1.7))
    fold3 = M('SINE', M('MULTIPLY_ADD', a, 1.9, 0.4))
    centre = M('MULTIPLY', fold, 0.13)
    centre = M('ADD', centre, M('MULTIPLY', fold2, 0.06))
    centre = M('ADD', centre, M('MULTIPLY', fold3, 0.025))
    wv = COMB(p, M('MULTIPLY', t, 0.02), 0.0)
    wn = NOISE(wv, warp, 5.0, 0.6, 0.3)
    centre = M('ADD', centre, M('MULTIPLY_ADD', wn, 0.10, -0.05))
    centre = M('ADD', centre, base)
    h = M('SUBTRACT', elev, centre)
    u = M('DIVIDE', h, height)
    # soft bottom fade, bright just above base, long fade upward
    prof = RAMP(u, [(-0.10, (0, 0, 0, 1)), (0.0, (0.55, 0.55, 0.55, 1)), (0.05, (1, 1, 1, 1)), (0.22, (0.62, 0.62, 0.62, 1)), (0.55, (0.22, 0.22, 0.22, 1)), (1.0, (0, 0, 0, 1))])
    # rays inside curtain: stretched vertically, fine
    rv = COMB(M('ADD', p, M('MULTIPLY', t, 0.003)), M('MULTIPLY', elev, 0.035), M('MULTIPLY', t, 0.015))
    r1 = NOISE(rv, rayfreq, 4.0, 0.55)
    r2 = NOISE(rv, rayfreq * 2.7, 3.0, 0.5)
    rays = M('ADD', M('MULTIPLY', r1, 0.6), M('MULTIPLY', r2, 0.4))
    rays = RAMP(rays, [(0.32, (0.25, 0.25, 0.25, 1)), (0.5, (0.8, 0.8, 0.8, 1)), (0.68, (1.5, 1.5, 1.5, 1))])
    # brightness variation along curtain, with gaps
    bm = NOISE(wv, 0.9, 3.0)
    bm = RAMP(bm, [(0.32, (0.0, 0.0, 0.0, 1)), (0.5, (0.7, 0.7, 0.7, 1)), (0.72, (1.4, 1.4, 1.4, 1))])
    inten = M('MULTIPLY', prof, rays)
    inten = M('MULTIPLY', inten, bm)
    inten = M('MULTIPLY', inten, RAMP(elev, [(-0.02, (0, 0, 0, 1)), (0.06, (1, 1, 1, 1))]))
    inten = M('MULTIPLY', inten, strength)
    # colour: green base, violet/magenta top
    if hue_shift < 0.5:
        col = RAMP(u, [(0.0, (0.10, 1.0, 0.42, 1)), (0.18, (0.05, 0.95, 0.45, 1)), (0.45, (0.25, 0.55, 0.75, 1)), (0.75, (0.55, 0.18, 0.85, 1)), (1.0, (0.75, 0.12, 0.65, 1))])
    else:
        col = RAMP(u, [(0.0, (0.15, 0.95, 0.55, 1)), (0.3, (0.35, 0.45, 0.95, 1)), (0.7, (0.7, 0.15, 0.8, 1)), (1.0, (0.8, 0.1, 0.55, 1))])
    return MIX(1.0, col, inten, 'MULTIPLY'), inten

layers = [
    (1.4, 0.4, 0.16, 0.55, 1.6, 0.010, 55.0, 1.6, 0.0),
    (2.2, 2.4, 0.24, 0.62, 2.1, -0.008, 75.0, 1.0, 1.0),
    (0.9, 4.2, 0.12, 0.48, 1.2, 0.006, 42.0, 0.8, 0.0),
]
acc = None
acc_i = None
for spec in layers:
    col, inten = curtain(*spec)
    if acc is None:
        acc = col
        acc_i = inten
    else:
        acc = MIX(1.0, acc, col, 'ADD')
        acc_i = M('ADD', acc_i, inten)

# stars dimmed where aurora is bright
star_mask = M('SUBTRACT', 1.0, M('MULTIPLY', acc_i, 0.8), clamp=True)
stars = MIX(1.0, stars, star_mask, 'MULTIPLY')
base = MIX(1.0, grad, stars, 'ADD')
total = MIX(1.0, base, acc, 'ADD')
nt.links.new(total, bg.inputs['Color'])
bg.inputs['Strength'].default_value = 1.0

# ---------------- night grade ----------------
sc.view_settings.view_transform = 'AgX'
try:
    sc.view_settings.look = 'AgX - Medium High Contrast'
except Exception as e:
    print('look', e)
sc.view_settings.exposure = -1.15
sc.render.use_motion_blur = True
sc.render.motion_blur_shutter = 0.5

# lights
moon = bpy.data.objects['Moon2']
moon.data.energy = 2.2
moon.data.color = (0.55, 0.70, 1.0)
# rim from behind / far side, fairly low
moon.rotation_euler = (math.radians(68), 0, math.radians(205))
bpy.data.objects['AuroraFill2'].data.energy = 0.12

# snow: fewer, and DOF so near flakes defocus
ng = bpy.data.objects['SnowEmitter'].modifiers['Snow'].node_group
for n in ng.nodes:
    if n.bl_idname == 'GeometryNodeDistributePointsInVolume':
        n.inputs['Density'].default_value = 0.55
    if n.bl_idname == 'GeometryNodeMeshIcoSphere':
        n.inputs['Radius'].default_value = 0.016
sc.camera.data.dof.aperture_fstop = 2.4

# beam a bit stronger
bm = bpy.data.materials['BeamVol']
for n in bm.node_tree.nodes:
    if n.type == 'MATH' and n.operation == 'MULTIPLY' and not n.inputs[1].is_linked:
        if abs(n.inputs[1].default_value - 0.028) < 1e-4:
            n.inputs[1].default_value = 0.07
            print('beam density up')

bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v7.blend')
sc.render.resolution_percentage = 50
sc.cycles.samples = 48
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t7_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE t7')

