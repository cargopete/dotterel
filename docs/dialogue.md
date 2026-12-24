# Dialogue files

One file per villager in `godot/data/dialogue/`, read by `godot/scripts/dialogue.gd`. Where each
villager stands and what they look like is `VILLAGERS` in `godot/scripts/main.gd`. Each has a day
spot and an evening spot, and walks between them when the village lamps come on and go out.

```json
{
  "id": "reeve",
  "name": "The Reeve",
  "entries": [{ "when": [{ "flag": "refused_reeve" }], "node": "again" }, { "node": "greet" }],
  "nodes": {
    "greet": {
      "line": "What they say.",
      "choices": [{ "text": "Your reply", "when": [], "do": [], "to": "another_node" }]
    }
  }
}
```

- `id` is also the `npc` name that quest `talk` objectives use. Opening a conversation reports it.
- `entries`: the first whose conditions all hold opens the conversation, so put the most specific
  first. The last has no `when`.
- A choice without `to` ends the conversation. Every node needs one choice without `when`.
- Conditions: `{"flag": f}`, `{"flag": f, "value": false}`, `{"quest": id, "state": s}` (`""`,
  `"active"`, `"completed"`, `"failed"`), `{"quest": id, "stage": s}`, `{"item": name}` (carried in the
  pockets or a worn pack).
- Actions in `do`: `{"set_flag": f}` and `{"start_quest": id}`. Starting a quest also counts as
  talking to that villager.

A villager's file is refused, with the reasons in the log, if a node or field is wrong, and that
villager is then left out. `tests/dialogue.gd` expects all three.
