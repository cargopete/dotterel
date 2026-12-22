# Dotterel

An Outward-shaped survival RPG, built for its author to play on his Mac. Godot 4.7 with the game
rules in a pure-Rust crate (`rust/sim`) exposed to Godot through gdext (`rust/gd_bridge`).
Taste: Outward, WoW Wrath of the Lich King, Fable 3.

The setting is Hollin Bridge, a town on the North Tyne in Avalon, autumn 2091. Design notes for the
world, quests, professions and progression are in `docs/design/`.

## Layout

- `rust/sim` - the game rules, no engine types: vitals and needs, combat and stability, inventory
  and packs, temperature, rest, clock, RNG, RON saves. Tested with `cargo test -p sim`.
- `rust/gd_bridge` - gdext (`godot` 0.5.6, `api-4-7`) bridge exposing `SimWorld` to GDScript.
- `godot/` - the Godot 4.7 project: `main.tscn`, scripts for the player, bandit, terrain, HUD and
  rest menu, and the headless smoke test in `tests/smoke.gd`.
- `tools/check.sh` - sim tests, bridge build, headless Godot smoke test.
- `docs/plan.md` - stages and the current Stage 1 scope.

## Requirements

- Rust (edition 2024).
- Godot 4.7.x on `PATH` as `godot` (the project targets 4.7; the bridge needs 4.7 or newer).

## Checks

```sh
tools/check.sh
```

## Stage 1 review run

```sh
tools/playthrough.sh               # needs xvfb-run; vistas land in artifacts/vistas/playthrough/
tools/playthrough.sh --no-vistas   # headless, walking checks only
```

A `scripted` run: spawn, walk a village loop and the nearby hills, find the bandit, and print a
PASS/FAIL summary, exiting non-zero on failure. The bandit fight is stubbed (`SKIP`) until #4,
and jumping is skipped until a `jump` input action exists. It is not part of the merge gate.

## Running

```sh
cargo build -p gd_bridge
godot --path godot
```
