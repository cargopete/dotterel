
import bpy
sc = bpy.context.scene
sc.render.resolution_percentage = 50
sc.cycles.samples = 16
sc.cycles.use_denoising = True
sc.render.use_motion_blur = True
sc.render.motion_blur_shutter = 0.5
sc.render.image_settings.file_format = 'PNG'
sc.render.filepath = '/Users/pepe/src/aurora-blender2/guide/g_'
sc.frame_start = 1
sc.frame_end = 168
bpy.ops.render.render(animation=True)
print('GUIDE DONE')

