# Dotterel

An Outward-shaped survival RPG, built for its author to play on his Mac: Godot 4.7, with the game
rules in pure Rust. This file is the worker brief. [README.md](README.md) covers layout,
requirements and running.

## Read first

- [docs/PRODUCT.md](docs/PRODUCT.md): what the game is for and how to make product calls.
- [docs/DESIGN.md](docs/DESIGN.md): architecture rules and an index of the design notes.
- [docs/SECURITY.md](docs/SECURITY.md): saves, assets, dependencies, CI.
- [verify.md](verify.md): **run it end to end before you open or update a pull request.**
- [docs/plan.md](docs/plan.md): stages and their scope. Check open issues and PRs too.

## Layout

- `rust/sim`: the rules and their tests. No engine types.
- `rust/gd_bridge`: the gdext bridge (`SimWorld`).
- `godot/`: scenes, scripts, data (`data/quests`, `data/dialogue`), assets and headless tests.
- `tools/`: `check.sh`, `playthrough.sh`, `gate.sh`.

## Working rules

- **Gray-box first:** spend $0. Prove pivots, collision, camera, movement and hitboxes on plain
  gray-box geometry or procedural Blender placeholders before adding finished art or audio.
- **One corner before the whole village:** make one small stretch of Hollin Bridge the quality
  floor before building out the rest.
- **Two-take proof:** a gameplay change must show that different inputs give different outcomes.
  Label every screenshot or clip `playable` or `scripted`.
- **Debug on the mannequin first:** isolate movement, camera or melee faults on the gray-box or
  mannequin before touching art or regenerating meshes.
- **Same-camera A/B with rollback:** keep the last playable version intact, compare from the same
  camera and scripted inputs, and revert if the new take is worse.

## Traps

- A new `godot/tests/*.gd` runs only if `tools/check.sh` (or `tools/gate.sh`) lists it.
- A GDScript error does not fail Godot's exit code. Read the output, not just the status.
- A test must not write `user://camp.ron`, the player's real save (see docs/SECURITY.md).
- Pickup ids are saved, so `BRIDGE_PICKUPS` in `godot/scripts/main.gd` is append-only.
- A new or moved collider can break movement tests and the bandit's path; run the full gate.
