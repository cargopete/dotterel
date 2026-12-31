# Aurora Express: Blender motion and hybrid finish

A 7 second, 24 fps shot of a steam locomotive crossing a snowy viaduct at night under the aurora.
Blender 5.3.1 (Cycles, Metal) renders a motion guide. Selected guide frames are converted to
photoreal keyframes, and those keyframes anchor the generated video. ffmpeg adds the final grade and sound.

## Rebuild the scene

The scripts use the working directory `/Users/pepe/src/aurora-blender2`. Change that path, or create
a link there, to run them elsewhere. The folder needs `models/`, `tex/`, `stills/` and `guide/`.

`build2.py` appends the viaduct and track from `../aurora-blender/aurora_v13.blend`, a scene from the
previous Aurora Express Blender work. Place these models in `models/`:

- `vinish-northern-4-8-4-locomotive.glb`
- `vinish-trains-passenger-coach.glb`

Place rock and snow textures in `tex/` (`rock_face`, `snow_02`, `aerial_rocks_02`, each with
`_diff`, `_rough`, `_nor_gl` and `_disp`).

Run each script from the working directory with `blender -b -P <script>`. Most scripts also render a
preview after saving the scene.

1. `build2.py`: initial scene, animation and environment (output can be chosen with `-- --out`).
2. `look3.py`, `look4.py`, `look5.py`, `look6.py`: successive lighting, camera and atmosphere passes from v2 to v6.
3. `look7.py` through `look13.py`: darker night grade, aurora curtains, snow, steam and materials, up to `aurora_b2_v13.blend`.

## Motion guide

```sh
blender -b aurora_b2_v13.blend -P guide.py
ffmpeg -framerate 24 -start_number 1 -i guide/g_%04d.png -frames:v 168 -c:v libx264 -crf 18 -pix_fmt yuv420p -movflags +faststart guide/aurora_motion_guide.mp4
```

The guide is 168 frames at 960x540, 16 Cycles samples with denoising, motion blur shutter 0.5.
It took about 55 minutes on an Apple M5 Pro.

## Realism pass and finish

Guide frames 1, 84, 120 and 168 were edited into photoreal 16:9 keyframes with reference-guided image
generation. The selected video was generated at 720p from those keyframes: frame 1 at the start,
frame 84 at 3.46 s, frame 120 at 4.96 s and frame 168 at the end, 7 seconds long. The prompt asked for
continuously rotating driving wheels, cycling rods and pistons, a rigid locomotive, steam rolling back
over the train, and a low tracking camera.

Two other variants were compared and discarded: one anchored only at the start and on frame 84, which
drifted too close to the train, and one guided by untimed reference images, which still looked like CG.

Sound effects for the steam chuff, winter wind and distant whistle were made with ElevenLabs Sound Effects v3.

```sh
bash finish_hybrid.sh variant_b.mp4 sfx_chuff.mp3 sfx_wind.mp3 sfx_whistle.mp3 aurora_express_hybrid.mp4
```

The finish scales to 1920x1080, applies a blue-black night grade, subtle bloom, vignette and grain,
mixes the three sound tracks and writes 168 frames at 24 fps.


## Longer cut

A 34.125 second, 24 fps cut at 1920x1080 that keeps the approved 7 second opening and adds four shots.

1. Opening wide shot, 0 to 7 s, the approved hybrid clip.
2. Low tracking shot of the driving wheels and rods, 7 to 15.04 s, two chained segments.
3. Steam and aurora sky, 15.04 to 23.08 s, two chained segments.
4. Train approaching and passing the camera, 23.08 to 28.08 s.
5. Wide departure under the aurora, 28.08 to 34.125 s.

`long_keys.py` renders the new camera angles from `aurora_b2_v13.blend` at 1920x1080 and 64 samples:
a low tracking camera on the wheels with extra cold rim and fill lights parented to the locomotive,
a low angle on the boiler top and sky, a static camera ahead of the train, and a wide static departure camera.
Those frames were converted to photoreal keyframes with the approved opening as the look reference.
Each continuation segment starts on the previous segment's last frame.

The first pass-by generation let the locomotive pass and then brought a second locomotive back into frame.
The cut uses only the first 5 seconds of that segment, which ends as the locomotive passes, and drops the failed continuation.

`finish_long.sh` concatenates the segments, applies the same night grade, bloom, vignette and grain as the opening,
and extends the ElevenLabs steam chuff and wind by looping them, with whistle calls at the start, before the pass-by and before the departure.

```sh
bash finish_long.sh aurora_express_long.mp4
```

## Credits

- "Northern 4-8-4 Locomotive" by vinish.dev (https://vinish.dev/free-3d-models/), licensed under
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modified: animated, materials changed.
- Passenger coach model by vinish.dev (https://vinish.dev/free-3d-models/premium-trains), licensed under
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modified: animated and darkened.

Models, textures and rendered files are not stored in this repository.
