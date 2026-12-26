# Dotterel

An Outward-shaped survival RPG, built for its author to play on his Mac. Godot 4.7 with the game
rules in a pure-Rust crate (`rust/sim`) exposed to Godot through gdext (`rust/gd_bridge`).
Taste: Outward, WoW Wrath of the Lich King, Fable 3.

The setting is Hollin Bridge, a town on the North Tyne in Avalon, autumn 2091. Design notes for the
world, quests, professions and progression are in `docs/design/`.

## Layout

- `rust/sim` - the game rules, no engine types: vitals and needs, combat and stability, inventory
  and packs, temperature, rest, clock, RNG, quests (`docs/quests.md`), RON saves. Tested with `cargo test -p sim`.
- `rust/gd_bridge` - gdext (`godot` 0.5.6, `api-4-7`) bridge exposing `SimWorld` to GDScript.
- `godot/` - the Godot 4.7 project: `main.tscn`, scripts for the player, bandit, terrain, HUD and
  rest menu, villagers and their dialogue (`docs/dialogue.md`), and the headless tests: `tests/smoke.gd`,
  `tests/quests.gd`, `tests/dialogue.gd`, `tests/movement.gd`,
  `tests/steering.gd` (the bandit gets round props, fences and houses,
  on his beat and fleeing too) and `tests/fight.gd`, where
  scripted players fight him.
- `godot/assets/` - CC0 art (Quaternius, KayKit, Poly Haven, OpenGameArt) with `CREDITS.md`; `godot/scenes/`
  holds the modular scenes (buildings, props, landmarks, terrain, village) that `main.tscn`
  instances. `godot/dev/build_scenes.gd` rebuilds them from the assets
  (`godot --headless --import && godot --headless -s res://dev/build_scenes.gd`, run in `godot/`
  after `cargo build -p gd_bridge`). The bandit plans his way round solid things on a baked
  navigation mesh: after moving or adding anything solid, also run `-s res://dev/bake_navmesh.gd`
  (`tests/steering.gd` fails while the mesh is out of date).
- `tools/check.sh` - sim tests, bridge build, headless Godot smoke, quest, dialogue, fight, steering, movement,
  day/night, loot, cooking, state, ambusher, inn, desktop, save-file and split-screen tests.
- `tools/playthrough.sh` - scripted playthrough: walk past the bandit, beat him, and lose to him.
- `tools/gate.sh` - the Linux merge gate: all of the above plus fmt, clippy, the Stage 2 survival playthrough
  (`godot/tests/survival.gd`) and rendered stills
  (`artifacts/vistas/`: `main.png`, `village_square.png`, `stone_bridge.png`, `overlook.png`).
- `docs/plan.md` - stages and their scope.

## Requirements

- Rust (edition 2024).
- Godot 4.7.x on `PATH` as `godot` (the project targets 4.7; the bridge needs 4.7 or newer).

## Checks

Before a pull request, follow [verify.md](verify.md).

```sh
tools/check.sh
tools/playthrough.sh             # headless, a few seconds; run check.sh first
tools/playthrough.sh some/dir    # Linux with Xvfb: real mouse clicks, and a still of each take
```

After changing a number in `rust/sim/data/attacks.ron` or the bandit's behaviour, see what it does to
the fight. The policies are `passive`, `mash`, `turtle`, `parry`, `dodge` and `dodge_with_pack`:

```sh
godot --headless --path godot --fixed-fps 60 -s res://tests/fight.gd -- parry 20
```

## Running

```sh
cargo build -p gd_bridge
godot --headless --path godot --import   # once after cloning, and after assets or classes change
godot --path godot
godot --path godot -- --split-debug    # split screen with a stand-in second player
```

Without the import a fresh clone has no imported assets or extension list, and the game does not start.
P or F5 saves, L or F9 loads and X quits; L and X ask for a second press. There is no autosave.

All builds share one save, `user://camp.ron`. Saving keeps the save it replaces as `camp.ron.bak`.
A save this build cannot read, or would not write back unchanged (usually another build's), is
kept as `camp.ron.kept-1`, `-2` and so on, and never written over. The backup from before it is
kept that way too. So is a two-player backup before a one-player save pushes it out (an old build
writing over `camp.ron` leaves it as the only copy), and a backup found with no `camp.ron` beside
it. To go back to one, quit,
rename `camp.ron` so it is not lost, then copy the one you want to `camp.ron`. A kept save from
another build loads only in that build.

### Couch co-op

Two players on one screen with two DualSense controllers: `tools/couch.sh`, and
[docs/COUCH.md](docs/COUCH.md).

### macOS

Not yet tried on a Mac.

- Needs the Xcode command line tools (`xcode-select --install`), Rust from rustup with an
  `aarch64-apple-darwin` host on Apple Silicon (`rustc -vV`), and Godot 4.7.x. Without a `godot` on
  `PATH`, use `/Applications/Godot.app/Contents/MacOS/Godot` in the commands above.
  Homebrew's `godot` cask may be newer than 4.7; the project has not been tried with that.
- `tools/playthrough.sh` uses GNU `timeout`;
  `brew install coreutils` provides it in `$(brew --prefix coreutils)/libexec/gnubin`.
  `tools/gate.sh` is for Linux only.
- F1, F5 and F9 need Fn unless the top row is set to act as function keys; the letters do not.
- Esc releases the mouse and a click takes it back. Cmd+Q or the close button quits at once.
- The window opens maximised. If the frame rate suffers, remove the `window/size/mode.macos` line
  from `godot/project.godot`.
