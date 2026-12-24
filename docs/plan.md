# Plan

## Engine (decided 2026-12-17)

Godot 4.7 with the pure-Rust `rust/sim` rules and a thin gdext bridge. Chosen because it is light
to build and cheap to iterate on unattended: scenes and resources are text, builds take seconds,
and headless tests run on Linux. Graphics fidelity is not a goal; feel and a steady pace are.
The earlier Unreal work stays in the original repository and is a source of rules and data only.

## Stage 0: foundation (done)

The parked Godot + gdext prototype: the Rust sim ticks inside Godot, a heightfield terrain with a
matching collider, a third-person controller with walk, sprint, dodge and a swing with a hit
window, the stability ladder, packs, fires, rest, a bandit, save/load, and a headless smoke test.

## Stage 1: first village, movement and one fight (done)

Scope, kept small on purpose:

- The first village, Hollin Bridge, and the terrain and area around it, with basic visuals.
- Walking, sprinting, jumping, and a third-person camera, with stamina and vitals from `rust/sim`.
- One melee fight against one bandit.
- A minimal merge gate: `cargo test`, clippy, fmt, the bridge build, the Godot headless smoke
  test, and vista screenshots.

Exit: the gate is green and a headless playthrough script spawns in the village, walks and jumps
around, defeats the bandit, and saves vista PNGs for review.

Out of scope for Stage 1: quests, talents, weather, spoilage and cooking, co-op, saving changes
beyond what the prototype already has.

## Working rules

- **Gray-box first:** keep spending at $0 and prove pivots, collision, camera, movement and hitboxes on plain gray-box geometry or procedural Blender placeholders before replacing anything with finished art or audio.
- **One corner before the whole village:** lock one small stretch of Hollin Bridge (a few buildings, terrain and lighting) as the quality floor before building out the rest of the area.
- **Two-take proof:** gameplay changes must prove that different inputs produce different outcomes (for example walking past the bandit versus fighting and defeating it). Label every screenshot or clip as `playable` or `scripted`.
- **Debug on the mannequin first:** when movement, camera or melee looks off, isolate the cause on the gray-box or mannequin before touching art or regenerating meshes.
- **Same-camera A/B with rollback:** keep the last playable version intact, compare visual or feel changes from the exact same camera and scripted inputs, and revert if the new take is worse.

## Stage 2: Outward survival loop (done)

- Day, night, warmth and campfire heat (#18)
- Inventory, backpack and looting (#19)
- Cooking and spoilage (#20)
- Rest, sleep and the survival playthrough gate (#21)

Sleep is better by a fire and worse in the cold; a bedroll keeps some of the cold out, and the inn
bed in Hollin Bridge keeps out all of it and is safe from ambush.

## Stage 3: quests and villagers

- A Witcher-style JSON quest engine in `rust/sim`
- Rigged NPCs with dialogue in Hollin Bridge
- A quest log and the first quest chain

## Stage 4: combat and exploration

- Equipable gear
- A second enemy type
- A nearby ruin or camp

## Later

More regions and enemies.
