# Design

North star, principles and an index. The detail lives in the linked files.

## Design north star

The four pillars, dated 2026-12-24, are the core design north star. They guide every design call
and Stage 4 onwards:

- **Outward**: grounded survival and preparation (warmth, backpack, camping, cooking, earning every
  expedition).
- **WoW: WotLK**: unforgettable zone atmosphere, tactile combat feel, satisfying progression and
  loot, memorable quest hubs and landmarks.
- **It Takes Two**: playful, varied mechanics and set-piece surprises so every area introduces a
  fresh delight instead of repetitive fetch loops.
- **The Witcher 3**: grounded, human, morally interesting quests and characters where even a small
  Hollin Bridge contract feels consequential.

When a note or an issue does not settle a design question, decide toward these pillars.

## Architecture

Godot 4.7 with the rules in `rust/sim` and a thin gdext bridge ([why](plan.md)). It is cheap to
iterate on unattended: scenes are text, builds are quick, headless tests run on Linux.

- **Rules go in `rust/sim`**, with no engine types, tested by `cargo test`. GDScript presents them
  and reports events; new rules do not go there. Older exceptions: movement and its stamina costs
  in `player.gd`, and the bandit's behaviour and odds, with its own RNG, in `bandit.gd`.
- **`rust/gd_bridge` stays thin**: conversion and `SimWorld` methods, no rules.
- **The world ticks in the sim**, including vitals, needs, temperature, rest, clock and its RNG.
- **Content is data where the sim or a loader can validate it**: `rust/sim/data/*.ron`,
  `godot/data/quests/`, `godot/data/dialogue/`. A bad quest or dialogue file is refused with reasons.
- **Saves are versioned RON** (`rust/sim/src/save.rs`). Old variants stay and migrate forward. A
  shipped variant only gains `#[serde(default)]` fields; anything else needs a new variant.
- **Scenes are modular** (`godot/scenes/`), rebuilt from CC0 assets by
  `godot/dev/build_scenes.gd`. It places and wires models; it generates no scenery geometry.

## Testing

- Scripted headless tests in `godot/tests/`; a fixed frame rate makes timed ones repeatable.
- Fight numbers are checked by scripted policies (`godot/tests/fight.gd`, see the README).
- Looks are checked by looking at rendered stills, not only by a passing test.

## Index

| File | What it is |
|---|---|
| [plan.md](plan.md) | Stages, scope, engine decision. Current. |
| [quests.md](quests.md) | Quest file format and behaviour. Current. |
| [dialogue.md](dialogue.md) | Dialogue file format. Current. |
| [design/avalon-world.md](design/avalon-world.md) | World brief and visual direction. |
| [design/quests-and-lore.md](design/quests-and-lore.md) | Quest, conversation and lore proposals. |
| [design/progression.md](design/progression.md) | XP and levels proposal. |
| [design/professions-and-economy.md](design/professions-and-economy.md) | Crafting and economy proposal. |
| [design/tranquil-roaming.md](design/tranquil-roaming.md) | Sound, pacing and exploration. |
| [research-2026-11-23.md](research-2026-11-23.md) | The research brief behind the plan. |

The `design/` notes and the research brief predate the engine decision in `plan.md`: ignore their
Unreal and C++ specifics. The "Haar" setting in `quests-and-lore.md` is not the game's; Hollin
Bridge is. Where a note and the code disagree, the code and `plan.md` win.
