
import bpy, math, numpy as np

bpy.ops.wm.open_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v7.blend')
sc = bpy.context.scene

# ---------- aurora: soften rays so they are texture inside curtains ----------
wnt = sc.world.node_tree
for n in wnt.nodes:
    if n.type == 'VALTORGB':
        els = n.color_ramp.elements
        if len(els) == 3 and abs(els[0].position - 0.32) < 0.001 and abs(els[2].position - 0.68) < 0.001:
            els[0].color = (0.55, 0.55, 0.55, 1)
            els[1].color = (0.9, 0.9, 0.9, 1)
            els[2].color = (1.25, 1.25, 1.25, 1)
            print('ray soft', n.name)
    if n.type == 'MATH' and n.operation == 'MULTIPLY':
        if not n.inputs[1].is_linked and abs(n.inputs[1].default_value - 0.13) < 1e-4:
            n.inputs[1].default_value = 0.20
            print('fold', n.name)

# ---------- steam: denser, more broken ----------
st = bpy.data.materials['SteamVol'].node_tree
st.nodes['Math.050'].inputs[1].default_value = 4.2
st.nodes['Math.027'].inputs[1].default_value = 3.4
st.nodes['Math.039'].inputs[1].default_value = 0.22
for n in st.nodes:
    if n.type == 'TEX_NOISE':
        n.inputs['Detail'].default_value = min(12.0, n.inputs['Detail'].default_value + 3.0)
        n.inputs['Roughness'].default_value = 0.72

# steam lights: warm from below near chimney, cold from above
for name, energy in (('SteamWarm', 2200), ('SteamMoon', 5000), ('SteamMoon2', 3500)):
    o = bpy.data.objects.get(name)
    if o:
        o.data.energy = energy
        print('light', name, energy)
fw = bpy.data.objects.get('SteamWarm')
if fw:
    fw.location = (0.0, -4.8, 2.2)
    fw.data.color = (1.0, 0.45, 0.16)

# ---------- moon rim from behind and above ----------
moon = bpy.data.objects['Moon2']
moon.data.energy = 3.4
moon.rotation_euler = (math.radians(48), 0, math.radians(160))

# ---------- snow velocity for motion blur ----------
sn = bpy.data.objects['SnowEmitter']
ng = sn.modifiers['Snow'].node_group
for n in ng.nodes:
    if n.bl_idname == 'GeometryNodeDistributePointsInVolume':
        n.inputs['Density'].default_value = 0.42

# ---------- weather loco: snow on upward faces, grime ----------
def add_snow_and_grime(matname, snow_amt=0.55, dark=0.82):
    m = bpy.data.materials.get(matname)
    if not m or not m.use_nodes:
        return
    nt = m.node_tree
    b = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not b:
        return
    geo = nt.nodes.new('ShaderNodeNewGeometry')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(geo.outputs['Normal'], sep.inputs[0])
    up = sep.outputs['Z']
    noise = nt.nodes.new('ShaderNodeTexNoise')
    noise.inputs['Scale'].default_value = 6.0
    noise.inputs['Detail'].default_value = 8.0
    tc = nt.nodes.new('ShaderNodeTexCoord')
    nt.links.new(tc.outputs['Object'], noise.inputs['Vector'])
    # snow mask: upward * noise
    mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'
    nt.links.new(up, mul.inputs[0])
    nt.links.new(noise.outputs['Fac'], mul.inputs[1])
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.elements[0].position = 0.28
    ramp.color_ramp.elements[0].color = (0, 0, 0, 1)
    ramp.color_ramp.elements[1].position = 0.62
    ramp.color_ramp.elements[1].color = (1, 1, 1, 1)
    nt.links.new(mul.outputs[0], ramp.inputs['Fac'])
    amt = nt.nodes.new('ShaderNodeMath'); amt.operation = 'MULTIPLY'
    nt.links.new(ramp.outputs['Color'], amt.inputs[0])
    amt.inputs[1].default_value = snow_amt
    mix = nt.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'
    nt.links.new(amt.outputs[0], mix.inputs[0])
    if b.inputs['Base Color'].is_linked:
        src = b.inputs['Base Color'].links[0].from_socket
        nt.links.new(src, mix.inputs[6])
    else:
        mix.inputs[6].default_value = b.inputs['Base Color'].default_value
    mix.inputs[7].default_value = (0.72, 0.76, 0.82, 1)
    nt.links.new(mix.outputs[2], b.inputs['Base Color'])
    # wet coat
    if 'Coat Weight' in b.inputs and not b.inputs['Coat Weight'].is_linked:
        b.inputs['Coat Weight'].default_value = 0.45
        b.inputs['Coat Roughness'].default_value = 0.12
    print('weathered', matname)

for mn, amt in (('Boiler', 0.7), ('Smokebox', 0.45), ('Paint_Black', 0.55), ('Cab_Roof', 0.8), ('Roof', 0.6)):
    add_snow_and_grime(mn, amt)

# darken viaduct granite and vary
g = bpy.data.materials['GraniteSnow']
gb = next(n for n in g.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
if gb.inputs['Base Color'].is_linked:
    src = gb.inputs['Base Color'].links[0].from_socket
    mix = g.node_tree.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'
    mix.inputs[0].default_value = 1.0
    g.node_tree.links.new(src, mix.inputs[6])
    mix.inputs[7].default_value = (0.42, 0.46, 0.55, 1)
    g.node_tree.links.new(mix.outputs[2], gb.inputs['Base Color'])
    print('darkened granite')

# ---------- mountains: sharper ridges ----------
terr = bpy.data.objects['Terrain']
me = terr.data
nv = len(me.vertices)
co = np.empty(nv * 3, dtype=np.float32)
me.vertices.foreach_get('co', co)
co = co.reshape(-1, 3)
X, Y, Z = co[:, 0].copy(), co[:, 1].copy(), co[:, 2].copy()

def ridged(x, y, octaves, seed):
    v = np.zeros_like(x)
    a = 1.0
    f = 1.0
    norm = 0.0
    w = np.ones_like(x)
    for o in range(octaves):
        n = np.sin(f * (x * 0.9 + seed) + 1.9 * np.cos(f * y * 0.8 + seed)) * np.cos(f * (y * 0.85 - seed * 0.5) + 1.1 * np.sin(f * x))
        n = 1.0 - np.abs(n)
        n = n * n
        n *= w
        w = np.clip(n * 1.8, 0, 1)
        v += a * n
        norm += a
        a *= 0.5
        f *= 2.15
    return v / norm

d = np.abs(Y)
t = np.clip((d - 60.0) / 420.0, 0, 1)
t = t * t * (3 - 2 * t)
ridge = ridged(X * 0.009, Y * 0.009, 6, 3.3)
sharp = np.power(np.clip(ridge, 0, 1), 1.6)
detail = (sharp - 0.35) * 55.0
detail += (ridged(X * 0.03, Y * 0.03, 5, 11.0) - 0.4) * 16.0
# break right-side flat slope: extra outcrops where Y is negative? camera sees both
co[:, 2] = Z + t * detail
me.vertices.foreach_set('co', co.astype(np.float32).ravel())
me.update()
print('terrain', float(co[:, 2].min()), float(co[:, 2].max()))

# fog a bit denser for depth
fog = bpy.data.materials['Fog']
for n in fog.node_tree.nodes:
    if n.type == 'MATH' and n.operation == 'MULTIPLY' and not n.inputs[1].is_linked:
        print('fog mul', n.name, n.inputs[1].default_value)
        n.inputs[1].default_value = n.inputs[1].default_value * 1.8

sc.view_settings.exposure = -0.95
bpy.ops.wm.save_as_mainfile(filepath='/Users/pepe/src/aurora-blender2/aurora_b2_v8.blend')
sc.render.resolution_percentage = 50
sc.cycles.samples = 48
sc.frame_set(84)
sc.render.filepath = '/Users/pepe/src/aurora-blender2/stills/t8_f0084.png'
bpy.ops.render.render(write_still=True)
print('DONE t8')

