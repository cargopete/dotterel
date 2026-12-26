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

## Stage 3: quests and villagers (done)

- A Witcher-style JSON quest engine in `rust/sim` (#22)
- Rigged villagers and branching dialogue in Hollin Bridge (#23)
- A quest journal and active objective tracker (#24)
- The first Hollin Bridge quest chain, the Reeve's Tally, with branching outcomes and a Stage 3
  playthrough gate (#25)

## Co-op: split-screen couch play

Two players on two DualSense pads, on one screen.

Done on `main`:

- Per-player input, DualSense bindings and glyphs (#41)
- Split-screen viewport rig (#42)
- Per-player character state in `rust/sim` and `rust/gd_bridge` (#43)
- Save V3 with a P2 character slot (#44)
- P2 character, drop-in and drop-out (#45)
- Split-safe HUD and panels, zero mouse (#46)
- Co-op rules: shared dialogue view, shared rest, downed and revive, give item (#47)

Still open:

- Co-op soak, gate and couch packaging (#48)
- Mac couch acceptance (#49)
- Character customisation for P1 and P2 (#51)

## Stage 4: combat, loot and exploration (issues #34 to #37)

Built to the four pillars in [DESIGN.md](DESIGN.md): Outward preparation, WoW: WotLK atmosphere
and combat feel, It Takes Two set-pieces, and The Witcher 3 consequential choices. Open:

- Equipable gear, tactile combat feel and meaningful loot (#34)
- A second enemy archetype with telegraphed tactics (#35)
- A nearby ruin or camp landmark with zone atmosphere and a set-piece mechanic (#36)
- A consequential Hollin Bridge contract and a Stage 4 expedition gate (#37)

## Later

More regions and enemies, still toward the design north star in [DESIGN.md](DESIGN.md).
