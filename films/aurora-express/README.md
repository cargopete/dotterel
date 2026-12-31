# Aurora Express

A 7 second, 24 fps, 1080p Bloodshot film: a steam train crosses a stone viaduct over a frozen
lake under the northern lights. One Blood file, no external assets.

- `aurora_express.blood` - the film (`namespace bloodshot.aurora_express`)
- `render.sh` - copies the film into a Bloodshot checkout, verifies it, writes stills, renders

## Run

Bloodshot 0.1.x films have to live inside the Bloodshot source checkout, so the script copies
the file to `src/examples/flagship/` there.

```sh
git clone https://github.com/anomalyco/bloodshot ~/src/bloodshot   # once
BLOODSHOT_DIR=~/src/bloodshot ./render.sh stills    # five 1080p stills in ./out
BLOODSHOT_DIR=~/src/bloodshot ./render.sh render    # ./out/aurora_express.mp4
```

Written and checked against Bloodshot commit `c524d08d907b` (Blood 0.0.23).

## Controls

```sh
./target/aurora_express --params --json
./target/aurora_express --still out.png --at f150 --set exposure=8 --set haze=0.5 --set snow=0.5
```

| Param | Default | What it does |
|---|---|---|
| `exposure` | 6.0 | linear plate exposure |
| `haze` | 1.0 | air scattering that shows the headlamp beam (0 turns it off) |
| `snow` | 1.0 | share of the 1,400 falling flakes drawn |

`BLOODSHOT_SPP` overrides the 96 samples per pixel in the file.

## What is in the shot

- Valley terrain, forest, viaduct, rails and the train are built in code from `Mesh3D` builders.
- The sky is an 8192x4096 dome baked at start-up: night gradient, stars, three aurora curtains.
  The dome rotates slowly with `t`, so the aurora drifts during the shot.
- Lights: two weak directional moon lights, a headlamp `Spot3D` that scatters in `Air3D`,
  a firebox point light, point lights along the carriages, emissive windows.
- Snow is 1,400 small spheres in a box that follows the camera, blurred by the real lens.
- Camera: 36 to 32 mm at f/2.8 beside the track, focus pulled on the engine's nose.

## Status

Rendered on a Mac (Apple M5 Pro) with Metal at 1080p, as stills and as the full clip.
`verify` is CLEAN (168 frames, 0 findings).

- Chimney steam: a trail of mist puffs leaves the stack, is swept back over the cab and
  carriages, rises slowly, swells and thins out. Each puff is placed from its birth time,
  so the trail depends only on `t`.
- The sky dome turns slowly (`rotation: 0.02 * t`), so the aurora and stars drift during
  the shot.
- The camera-side moon fill is stronger, so the stone coursing and the engine flank read.
- Coursed ashlar blocks on the camera-side parapet and spandrel walls.
- Locomotive detail: sand dome, whistle and safety valves, washout plugs, smoke deflectors,
  lamp brackets, smokebox door hinges and dart, wheel rims, hubs and spokes.

There is no sound yet.
