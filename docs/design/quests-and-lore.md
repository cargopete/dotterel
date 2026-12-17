# Quests, world interaction and lore

Research note, 2026-11-23. Roaming, professions and progression are covered elsewhere.

## Summary

1. Each region is a WotLK-style zone: one hub, 10-14 quests that build to a set-piece climax which visibly changes the place.
2. Quests are data: stages, flag conditions and actions in DataTables, with Gameplay Tags as flags and a few integer "qualities".
3. Conversation is text-only, chosen by flag salience, short and allowed to be funny, after Fable and Gothic, not Disco Elysium's novel.
4. Lore rides on what the player already handles: item text, journal directions, the ruins they shelter in. No codex dumps.
5. Deadlines exist, but are always visible, warned twice, and fail into another quest, never into nothing.

## Principles

- **The world changes, and you can see it.** WotLK used phasing to change zones as quest lines progressed ([wiki](https://warcraft.wiki.gg/wiki/Phasing); [Engadget](https://www.engadget.com/2010/06/10/wrath-retrospective-lore-and-the-art-of-storytelling/)). Single-player makes it trivial: a flag swaps an actor set. Fable III was criticised because most choices had "limited, essentially gameplay-neutral" effects ([PCWorld](https://www.pcworld.com/article/504379/fable_iii_bad_or_good_whats_the_difference.html)). Each choice should change something you can walk past.
- **Survival is the quest verb.** Cold, spoilage, weight and night are the obstacles. A delivery that has to stay fresh, or a trek that needs a fire every few hours, is content the systems already pay for.
- **Directions, not markers.** Morrowind's journal worked when its directions were right and failed when nobody checked them ([PC Gamer](https://www.pcgamer.com/games/the-elder-scrolls/very-few-people-would-play-a-morrowind-style-rpg-with-no-compass-no-map-and-a-reliance-on-quest-text-says-eso-director-which-is-kind-of-sad)). So every direction gets tested by a bot walk.
- **Failure branches, it does not delete.** Outward's timers drew complaints because players failed quests they never knew were timed ([Steam](https://steamcommunity.com/app/794260/discussions/0/1768134097427823818/?ctp=5); [wiki](https://outward.wiki.gg/wiki/Quests)). Kingdom Come shows that consequence without reloads can be the fun part ([PC Gamer](https://www.pcgamer.com/au/kingdom-come-deliverances-save-system-shows-you-just-how-fun-failure-can-be)).
- **Hand-written beats generated.** Bethesda found players wanted only so many radiant job quests and "ended up doing many more custom pieces" ([GamesBeat](https://gamesbeat.com/bethesdas-nesmith-reflects-on-the-difficult-birth-of-skyrims-radiant-story-system/)); experts cite visible templates and no impact as the cause of hollowness ([Game Developer](https://www.gamedeveloper.com/design/procedural-quest-generation-current-and-future-industry-outlook)).
- **Charm is cheap.** A dry line costs what a dull one does.

## Archetypes and systems

**1. Zone arc (WotLK hub).** A hub town, three or four short chains that each reveal part of one local problem, converging on a climax that rewrites the zone, as Dragonblight's chains converge on the Wrathgate ([wiki](https://warcraft.wiki.gg/wiki/Angrathar_the_Wrathgate)). *Example:* in the fishing camp, missing nets, a drowned man in the wrong coat and a lighthouse gone dark all point at wreckers. The climax is a night raid on the lighthouse; afterwards it burns again and boats return. *Cost:* L per region, though it is most of the region's content. *Data:* quest chain defs, a `zone_state` tag per region, actor sets keyed to it.

**2. Journal of directions.** Each stage writes a sentence in the giver's voice: "past the split pine, keep the river on your left until you smell the tannery." An optional "ask again" repeats it more plainly. No marker. *Cost:* S. *Data:* a direction string per stage, landmark ids for the bot walk to check against.

**3. Visible crisis deadline.** Used twice: the opening debt and one crisis per region. The deadline is a world-clock timestamp printed in the journal, the giver mentions it, and a warning appears at half time and with one day left. Failure fires a different stage: the debt sells your pack to the collector, and buying it back becomes a quest. *Cost:* M. *Data:* `deadline`, `on_fail_stage`, warning thresholds.

**4. Visible choice (Fable).** Two or three a region, each with a lasting, walkable result and no morality meter. Avoid Fable III's trap of choices that were just "tyrant or benefactor" with a price on them ([GamesRadar](https://gamesradar.com/fable-3s-conclusion-isnt-bad-and-its-one-big-reason-well-miss-lionhead)). *Example:* hand the caught wrecker to the reeve (a gibbet on the headland, safer roads, the widow will not trade with you) or let the camp keep him as a net-mender (he is there afterwards, telling bad jokes, and one night he steals a boat). *Cost:* M. *Data:* choice tag, actor set per outcome, dialogue lines conditioned on it.

**5. Storylet board.** Instead of radiant quests, a notice board or innkeeper draws from a pool of short hand-written storylets gated by qualities, Failbetter's model ([Failbetter](https://www.failbettergames.com/news/storynexus-developer-diary-2-fewer-spreadsheets-less-swearing); [Emily Short](https://emshort.blog/2016/04/12/beyond-branching-quality-based-and-salience-based-narrative-structures/)). Each fires once, about 30 across the game. *Cost:* S engine, then S each. *Data:* preconditions, text, rewards, tag changes.

**6. Knowledge gate (Outer Wilds).** Some paths open because the player learned something, not because they hold a key; Mobius designed around collecting only knowledge ([GamesRadar](https://www.gamesradar.com/uk/the-making-of-outer-wilds)). *Example:* a ferryman's log says the tidal causeway is dry for an hour after the second bell. Nothing stops you trying otherwise, except the sea. One or two per region. *Cost:* M, mostly level design. *Data:* a `knows_*` tag from reading, used only to unlock a journal line.

**7. Defeat as story.** Already half-built. Being robbed names the robbers' camp in the journal and puts your pouch's contents in their chest; Kenshi shows defeat can be the story ([Game Analytics](https://gameanalytics.com/?p=8874)). *Cost:* S. *Data:* loot transfer to a named container, a recovery quest def per region.

**8. Survival errand.** A quest whose difficulty is the climate. *Example:* carry hot broth to a shepherd's hut on the fell before it freezes; an insulated pot gives more time. *Cost:* S. *Data:* item freshness or temperature on the instance, a condition reading it.

**9. Two camps (Gothic).** At most two factions, mutually exclusive, joined in act 2, each with its own chain and its own view of you. NPCs remember. *Cost:* L. *Data:* faction tag, reputation integer, gated dialogue and quests.

**10. Recurring character.** One comic, slightly untrustworthy pedlar met in every region whose lines track your deeds. *Cost:* S. *Data:* a salience-ranked line table.

**11. Found vignette.** A camp abandoned mid-meal, a letter in a dead man's pack, a door barred from outside. No quest attached, sometimes an item description that completes it. *Cost:* S each. *Data:* none beyond placement.

## NPC conversation

Text only, a few voiced grunts and hums at most. Each NPC has a line table; on talk, the line whose conditions match the most current tags wins, so specific beats general (salience-based dialogue, as above). Lines are two sentences at most. Topics are a short list of one to four questions, not a tree. Gothic's lesson is behavioural rather than verbal: NPCs with schedules who react to a drawn blade or someone in their hut say more than a page of text. Disco Elysium's inner voices work in miniature: a rare line from Cold, Hunger or Fear when a vital crosses a threshold.

## How lore is delivered

1. **Item descriptions.** Players read them to learn what an item does, so lore there is absorbed for free ([Game Developer](https://gamedeveloper.com/design/narrative-design-in-dark-souls)). Three lines: function, origin, one strange detail.
2. **Places.** Ruins you shelter in, cairns, frozen bodies, carvings. The player spends nights in these, so they are read.
3. **Short documents.** Logs, ledgers, letters, never more than a page.
4. **People.** Gossip that differs by town and is sometimes wrong.
5. **Climaxes.** The zone arc's end is the one place for a scripted set piece: in-engine, no cutscene, the player keeps control.

## Setting

**Pitch: The Haar.** A cold northern coast where a sea-fog came in forty years ago and has not lifted inland. Inside it the winter does not end, sound carries wrong and the dead walk out of the sea at low tide. The old kingdom pulled back behind a wall and left fishing camps, salt-works and a monastery to cope. You arrive owing money to the salt-reeve, and must pay or lose the pack and everything in it. The regions run from the fog's edge (temperate start, tannery town) to the frozen fells (the cold, high second) to the drowned marsh where the fog began (the third, and the truth of it). The tone is WotLK's Howling Fjord and Grizzly Hills: grief, a slow undead menace, northern stoicism, with Fable's comic locals keeping it bearable. Dotterels breed on high fells and are famously tame; the locals call newcomers that, and it is not a compliment.

**Alternative A: The Salt Road.** A dying trade road across a frozen inland sea, the empire that built it gone. Caravan towns, ice pirates, an order that keeps the waystations. Looser and less climactic.

**Alternative B: The Long Lent.** A high pilgrimage valley whose shrines keep a perpetual winter at bay, one by one going out. Sharper choices (which shrine to save), smaller scale.

## What to avoid

- Hidden timers, and any failure that ends a line silently.
- Radiant fetch quests as volume.
- Morality meters and good-or-evil binaries.
- Choices whose results live only in dialogue.
- Codex screens, prologue lore dumps, proper nouns in the first hour.
- Dialogue trees deeper than one layer.
- Directions nobody has walked.

## Build first

1. **Quest data model and runtime:** tags, qualities, stages, conditions, actions, deadlines, saved in `USaveGame`, with a reachability test. Everything else is content on top.
2. **Journal of directions**, checked by a bot walk.
3. **Salience-ranked line tables** for NPCs, with the pedlar as the first customer.
4. **The debt hook as the first visible deadline**, failing into the buy-back quest.
5. **Defeat as story:** the robbery leading to a named camp, since the defeat code already exists.

The first zone arc, the slice's quest line, follows once these hold.
