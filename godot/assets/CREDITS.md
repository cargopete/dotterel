# Asset credits

Every visible asset in this project is artist-made and released under CC0 1.0 (public domain
dedication, https://creativecommons.org/publicdomain/zero/1.0/). No attribution is required;
it is given here anyway. Each source URL was fetched and its license checked on the page before use.

Only the pieces the game uses are committed, not whole packs. Textures are 1K (the sky is a 2K
HDRI); some were re-encoded from PNG to JPEG and the glTF files re-pointed at them.

| Folder | What | Author | License | Source |
| --- | --- | --- | --- | --- |
| `medieval_village/` | Medieval Village MegaKit (Standard): wall, window, door, shutter, corner, roof, gable, chimney and fence pieces used to assemble the cottages | Quaternius | CC0 | https://opengameart.org/content/medieval-village-megakit (also https://quaternius.com/packs/medievalvillagemegakit.html) |
| `nature/` | Stylized Nature MegaKit (Standard): common trees, pines, bushes, rocks, grass, ferns, flowers | Quaternius | CC0 | https://opengameart.org/content/stylized-nature-megakit |
| `characters/` (`Monk*`, `monk_body.res`) | RPG Characters (Nov 2020): Monk (training dummy) | Quaternius | CC0 | https://opengameart.org/content/lowpoly-rpg-characters |
| `characters/` (`Knight*`, `Rogue_Hooded*`, `sword_1handed.*`, `axe_1handed.*`, `knight_texture.png`, `barbarian_texture.png`) | KayKit Character Pack: Adventurers 1.0: rigged Knight (player) and hooded Rogue (bandit) with their animation clips, one-handed sword and axe | Kay Lousberg | CC0 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0 |
| `characters/` (`Mage*`, `Barbarian*`, `Rogue.glb`, `Rogue_rogue*`) | KayKit Character Pack: Adventurers 1.0: Mage, Barbarian and unhooded Rogue as the villagers of Hollin Bridge, with their `Idle` and `Interact` clips | Kay Lousberg | CC0 1.0 | https://github.com/KayKit-Game-Assets/KayKit-Character-Pack-Adventures-1.0 (commit 672074b) |
| `landmarks/` | Stone bridge (one arch module, tiled three times) | JamesWhite | CC0 | https://opengameart.org/content/stone-bridge-0 |
| `props/` (barrel, crate, wheelbarrow, `Wood.jpg`) | Medieval Props Pack 1 | Daniel Andersson (uploaded by hreikin) | CC0 | https://opengameart.org/content/medieval-props-pack-1 |
| `props/` (bench, wagon) | Medieval Props Pack 2 | Daniel Andersson (uploaded by hreikin) | CC0 | https://opengameart.org/content/medieval-props-pack-2 |
| `props/` (pile of logs) | Medieval Props Pack 3 | Daniel Andersson (uploaded by hreikin) | CC0 | https://opengameart.org/content/medieval-props-pack-3 |
| `props/` (hanging street lamp) | Medieval street lamp | PolygonDan | CC0 | https://opengameart.org/content/medieval-street-lamp |
| `terrain/leafy_grass_*` | Leafy Grass PBR texture | Charlotte Baglioni (Poly Haven) | CC0 | https://polyhaven.com/a/leafy_grass |
| `terrain/cobblestone_floor_01_*` | Cobblestone Floor 01 PBR texture | Rob Tuytel (Poly Haven) | CC0 | https://polyhaven.com/a/cobblestone_floor_01 |
| `terrain/aerial_rocks_02_*` | Aerial Rocks 02 PBR texture | Rob Tuytel (Poly Haven) | CC0 | https://polyhaven.com/a/aerial_rocks_02 |
| `terrain/river_small_rocks_*` | River Small Rocks PBR texture | Rob Tuytel and Rico Cilliers (Poly Haven) | CC0 | https://polyhaven.com/a/river_small_rocks |
| `sky/evening_road_01_puresky_2k.hdr` | Evening Road 01 (Pure Sky) HDRI | Jarod Guest and Sergej Majboroda (Poly Haven) | CC0 | https://polyhaven.com/a/evening_road_01_puresky |

## Processing

- KayKit: used as shipped. `Knight_knight_texture.png` and `Rogue_Hooded_rogue_texture.png` are
  the textures Godot extracts from the `.glb` files on import. The villagers have their weapons
  removed and the Mage and Barbarian their hats hidden at run time (`scripts/villager.gd`).
- Quaternius kits: used as shipped, textures downscaled to at most 1024 px, normal maps taken from
  the pack's own `Normals Godot-Unity` folder.
- Props and the street lamp were exported from the authors' `.blend`/`.obj` files to `.glb` with
  Blender, unchanged apart from the scale of the lamp. Their materials were not packed in the
  source files, so `Wood.jpg` from the same props packs is applied in `dev/build_scenes.gd`.
- `dev/build_scenes.gd` only places and wires these models into scenes; it generates no
  scenery geometry.
