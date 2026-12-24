# Quest files

A quest is a set of **stages** joined into a graph with no cycles. The player is in one stage of an
active quest at a time. Rules live in `rust/sim/src/quest/`; quest files go in `godot/data/quests/`
(sample: `cold_hearth.json`). A file holds one quest object or an array of them. Unknown fields are
errors.

## Schema

**Quest**

| field | type | |
|---|---|---|
| `id` | string | unique across all loaded files |
| `title` | string | |
| `requires` | condition[] | optional; all must hold to start. `done` is not allowed here |
| `start` | string | stage id |
| `stages` | stage[] | |

**Stage**

| field | type | |
|---|---|---|
| `id` | string | unique in the quest |
| `text` | string | optional journal entry |
| `mode` | `"all"` (default) or `"any"` | how many objectives finish the stage |
| `objectives` | objective[] | required unless `outcome` is set |
| `next` | `{ "to": stage id, "when": condition[], "takes": {name: n} }`[] | required unless `outcome` is set |
| `outcome` | `"complete"` or `"fail"` | marks a final stage; no objectives or `next` |
| `rewards` | `{ "items": {name: n}, "coin": n, "flags": [name] }` | optional; granted on entering the stage |

**Objective**: `id`, optional `text`, `type`, and the fields for that type.

| `type` | fields | met by |
|---|---|---|
| `talk` | `npc` | a `talk` event |
| `kill` | `target` (`bandit`, `dummy`), `count` (default 1) | deaths in the sim, or a `kill` event |
| `collect` | `item` (any name in `rust/sim/data/items.ron`), `count` (default 1) | holding that many in the pouch and worn pack |
| `reach` | `place` | a `reach` event |
| `flag` | `flag` | the world flag being set |

`npc` and `place` names belong to the scenes, so the loader cannot check them.

**Condition**

| `type` | fields | holds when |
|---|---|---|
| `flag` | `flag`, `value` (default `true`) | the flag is set, or with `false`, unset |
| `item` | `item`, `count` (default 1) | that many are within reach |
| `done` | `objective` | that objective of the stage being left is met |

## Behaviour

- Once a stage's objectives are met, the first transition in `next` whose conditions all hold is
  taken. If none holds, the quest waits. For branching, use `"mode": "any"` with `done` conditions.
- Talk, kill and reach events count only toward the stage the quest is in when they happen.
  A kill made before that stage does not count, so give such a stage another way out.
- A talk in a stage that wants items counts only if they are within reach when it happens: every
  `collect` objective met (unless `mode` is `any`), and the `item` conditions and `takes` of a
  transition the talk can lead to. Otherwise it is forgotten and the player has to talk again. Show
  the dialogue for that in the scene: `report_event` returns false.
- `collect` and `flag` are checked live and do not latch. Collecting does not remove anything.
- A transition with `takes` is passed over unless all of it is within reach (pouch and worn pack),
  and removes it when followed. This is the only way a quest takes an item.
- A save can outlive its quest files. A quest that is no longer loaded keeps its progress and
  resumes if it returns. If its stage is gone it goes back to the start stage, without that stage's
  rewards; later stages pay theirs again when re-entered. If its stage is now final, it ends there
  and is paid. `sim.quest_warnings()` lists the first two, and they are printed as warnings.
- The loader rejects what can never happen: more than the pouch and the largest pack could ever
  carry (`collect`, `item` conditions and `takes`), a flag wanted both set and unset, and a
  transition that an earlier one in the list always beats.
- A quest is started once. To fail one from outside, give a stage a `flag` objective leading to a
  `fail` stage.
- Reward items that do not fit are held back and handed over when there is room.
- Items in the `Quest` category, such as `tally book`, stay in the pouch through a defeat.

## From GDScript (`SimWorld`)

```gdscript
var problems := sim.load_quests(FileAccess.get_file_as_string("res://data/quests/cold_hearth.json"))
sim.start_quest("cold_hearth")
sim.report_event("talk", "reeve", 1)     # "talk", "kill", "reach" or "flag" (count 0 clears)
sim.active_objectives()                  # [{quest, title, stage, stage_text, id, text, type, target, have, need, any, fails}]
sim.quest_state("cold_hearth")           # "", "active", "completed" or "failed"
sim.quests()                             # [{id, title, status, text}], active first
sim.tracked_quest()                      # id or ""; sim.track_quest(id) picks one
sim.quest_stage("cold_hearth")
sim.quest_warnings()                     # saved quests that did not fit the loaded files
sim.flags()
sim.coin()
```

`apply_hit` and `strike` report deaths themselves; do not report those kills again. Inventory changes
are noticed on the next sim tick (0.1 s).

Saves hold progress, flags, coin and held-back rewards, not the definitions, so call `load_quests` at
startup. `load_from` keeps what is already loaded. Saves from before quests load with none started.

An exported build needs `data/quests/*.json` in the export preset's include filter.

## Journal and tracker

`J` opens the journal (`godot/scripts/journal_panel.gd`): active quests with their stage text and
objectives, then finished ones. One line under the clock follows one quest; it is the first active
one unless "Track" picked another, and that choice is saved. Both read the sim (`quests()`,
`active_objectives()`, `tracked_quest()`), so a quest file needs nothing extra.

- In a `mode: any` stage the tracker shows every way on, joined by "or".
- An objective whose only transitions lead to a `fail` stage is a warning: the journal marks it
  "Mind:" and the tracker leaves it out.
