# Tranquil roaming

Research note, 2026-11-23. Theme: what makes walking through dotterel calm, absorbing and worth doing.

## Summary

1. Outward's walks were called empty and tedious because the space between places held nothing to notice, not because they were long.
2. Calm comes from sound, light and small findings at a steady rhythm, with music kept rare so it means something.
3. Danger should live in known places and hours, so the player can choose calm (roads, daylight, camp) and choose tension (wilds, night).
4. The fire is the emotional centre: arriving at one should be a ritual with a reward, as Valheim's Rested is.
5. The taste references are WotLK's northern zones (Grizzly Hills, Howling Fjord, Borean Tundra) for mood and music, and Fable's warm, funny, lived-in towns for the places you walk between.

## Mechanics and content rules

**1. Silence first, music as an event.** Default to ambience. Play a short piece only on discovering a landmark, reaching a summit, first sight of a town, or a dawn spent at camp, with a long cooldown (20+ real minutes). BotW's field music is solo piano fragments placed in space, with the world carried mostly by environmental sound ([Nintendo Everything](https://nintendoeverything.com/breath-of-the-wild-composers-on-changing-up-zeldas-music-formula-and-more/), [Zelda Dungeon](https://www.zeldadungeon.net/musical-musings-listening-closely-to-the-emptiness-of-breath-of-the-wilds-hyrule-field-day/)). Death Stranding holds its Low Roar songs back for chosen moments ([The Escapist](https://escapistmagazine.com/?p=27457), [GamesRadar](https://www.gamesradar.com/games/action/hideo-kojima-put-low-roar-in-the-death-stranding-games-because-he-thinks-gamers-need-more-culture-in-their-lives-i-believe-that-is-the-role-entertainment-is-meant-to-play/)). For the northern regions, aim at Grizzly Hills: fiddle and folk strings over pine forest, which players still cite as the zone's identity ([MMOBomb](https://www.mmobomb.com/game-design-spotlight-2-why-grizzly-hills-wilderness-scenery-tender-music-so-beloved-by-world-of-warcraft-players)). **S** for the system, music itself is the cost. Hooks: trigger volumes, the clock, rest end.

**2. A layered ambience bed.** MetaSounds graph per biome with four layers: wind (scaled by altitude), wildlife (dawn chorus, daytime insects, night owls and wolves), water (proximity), weather. Rockstar used wildlife to set each region's tone in Red Dead Redemption ([Designing Sound](https://designingsound.org/2010/08/20/red-dead-redemption-exclusive-interview-with-audio-director-jeffrey-whitcher/)). **M**. Hooks: the clock and altitude already feed temperature; feed the same values to the audio parameters.

**3. Combat music only on commitment.** No music when a bandit merely notices you. Start a combat sting only when he winds up his first strike, and fade out within seconds of him fleeing. Skyrim's combat music firing while the player was just walking is a standing complaint ([Kotaku](https://kotaku.com/the-best-game-music-of-2011-skyrim-5870290)). **S**. Hooks: the bandit's existing chase/wind-up states.

**4. Landmark sight-lines.** Every 200-300 m of the region, a tall, distinct silhouette is visible from somewhere (a ruined tower, a dead giant tree, a fire lookout). Hills hide and reveal them, so cresting one is a small event. Nintendo's triangle rule used peaks to draw the eye and gave the choice of over or around ([Nintendo Life](https://www.nintendolife.com/news/2017/10/zelda_breath_of_the_wilds_ingenious_design_is_all_about_triangles_apparently), [CEDEC translation](https://gist.github.com/idbrii/e39fe96279aa1670319bfa521d907399)). **M**, mostly greyboxing. Hooks: landmark discovery feeds the map and rule 1.

**5. A hand-drawn map with no position dot.** The map starts as a sketch; discovered landmarks are inked in, and the player is shown only at the last landmark passed. KCD's hardcore mode makes players read church spires and rivers ([Deep Silver](https://www.deepsilver.com/games/kingdom-come-deliverance-ii/news/this-is-hardcore-adventuring-inside-a-brutal-new-bohemia)), but keep a plain compass for north: KCD II players got lost for hours without one. **S-M**. Hooks: already planned "last seen" notes for the dropped pack.

**6. The 90-second rule.** On any likely path, something worth noticing within 60-90 seconds of walking: a view, a cairn, an herb patch, a shrine, a dead traveller with a note, a deer at a stream. Most are not loot. This answers the "empty and lifeless" criticism directly ([Windows Central](https://www.windowscentral.com/outward-xbox-one-review-groundbreaking-yet-flawed-open-world-rpg), [Prima Games](https://primagames.com/featured/outward-review-walking-in-a-fantasy-land)). **M**, ongoing content. Hooks: firewood pickups are the first instance; reuse the persistent-pickup save path.

**7. Danger bands.** Each region tile has a danger value by day and night. Roads and the town fringe are low; deep woods and passes are high; night raises everything. Ambush chance in rest and roaming spawns both read it. The player learns where calm is and chooses to leave it. **S**. Hooks: the plan already has ambush `f(..., region danger, campfire, tent)`; promote that value to a map layer.

**8. The camp ritual.** Sitting at a lit fire for 20 seconds grants "Settled": slower stamina burn and slightly faster needs recovery for a while after leaving, longer with shelter and a cooked meal. The camera eases back, ambience softens, the fire crackles forward in the mix. Valheim's Rested, earned from fire and shelter, makes stopping a reward rather than a chore ([PC Gamer](https://www.pcgamer.com/increase-valheim-comfort-level-max), [Game8](https://game8.co/games/Valheim/archives/320726)). **S**. Hooks: fire warmth radius, the burn pipeline in `Modifiers`, the rest menu.

**9. A colour script by hour.** Author sky, fog colour and fog density as curves over the day per region: blue-grey dawns, warm long evenings, deep blue nights with a moon. Firewatch let the sky carry most of the colour, layered fog for depth, and simplified distant trees, which kept a small team and modest hardware viable ([Thumbsticks](https://www.thumbsticks.com/gdc-2015-the-art-of-firewatch), [PC Gamer](https://www.pcgamer.com/uk/why-less-is-more-when-it-comes-to-firewatchs-beautiful-trees/)). Cheaper on the laptop than Lumen-heavy realism. **S-M**. Hooks: sun, sky and ambient already follow the clock.

**10. Weather with beauty, not only penalty.** Region-weighted Markov weather (already planned), with each state having a pleasant side: rain on leaves and a smell-of-wet-earth audio layer, fog that lifts by mid-morning, clear cold nights with aurora above a set altitude in the northern region, a Borean or Howling Fjord nod. Cold should be dangerous and lovely at once. **M**. Hooks: temperature, altitude, ambience layer.

**11. Wildlife that ignores you.** Birds that lift from the path, deer that watch then bolt, crows over a corpse as a soft warning. Few species, cheap animation; birds can be particle-and-flipbook. RDR2's animals are a large part of why its walks feel inhabited ([Audubon](https://www.audubon.org/news/experience-birding-its-1899-inside-blockbuster-american-west-video-game)). **M**. Hooks: crows mark danger bands and bandit camps.

**12. Towns that keep hours and a sense of humour.** Each townsperson has a daily routine (work, eat, tavern, bed) interrupted by weather and resumed after, as Gothic's NPCs did ([Inside Gothic](https://ataulien.github.io/Inside-Gothic/DailyRoutine), [RPG Codex](https://rpgcodex.net/article.php?id=7745)). Add Fable's warmth: short written barks that react to the player's state ("You smell of woodsmoke and poor decisions") and to the weather, a chicken that will not be caught. Lionhead built villager reactions on a bank of mood-dependent responses ([Wireframe](https://wireframe.raspberrypi.com/articles/leaving-albion-the-epic-making-of-fable)). No voice, per the caps. **M-L**. Hooks: the clock, needs and burnt state as bark inputs.

**13. A carter's road instead of a flight path.** WotLK's flight paths were loved partly as a view: you sat and watched the zone pass. Without breaking "no fast travel", offer a paid cart between towns that runs in real time along the road, camera free, needs still ticking, interruptible by a rare roadside ambush. It is travel you watch rather than skip. **M**. Hooks: the clock, needs, the bandit.

**14. Walking feel.** Surface footsteps, breath clouds below 5 °C, the pack's creak and clink scaled by weight, a small slowdown on slopes. The body in the world is the constant companion. **S**. Hooks: temperature, pack weight.

## What to avoid

- Question-mark clutter, collectible counters and percentage-complete screens. They turn a walk into a checklist.
- Needs that drain so fast that every walk is a ration sum. Tune food and drink so a calm half-day costs one meal.
- Enemy density that never lets the player stop listening for footsteps. Calm needs guaranteed-safe stretches.
- Looping music on a timer, and combat music on detection.
- Unforced timers while roaming. Outward's silently failing quests are the model of what not to do.
- Photoreal foliage and Lumen at high settings: the laptop overheats, and a hot fan is not tranquil.
- Filler content placed to meet a density target. A good view counts; a tenth identical chest does not.

## Build first

1. **Ambience bed plus silence-first music (2, 1, 3).** Biggest change to feel for the least work, and it reuses the clock and altitude.
2. **Camp ritual "Settled" (8).** Extends the fire, `Modifiers` and rest you already have, and gives the loop a reason to stop.
3. **Danger bands (7).** One value already in the ambush formula, and it lets calm and tension alternate by the player's choice.
4. **Colour script by hour (9).** Cheap, laptop-friendly, and makes the existing day/night clock visible as mood.
5. **Landmark sight-lines and the 90-second rule (4, 6) in the stage 1 greybox map.** That map is the next job anyway; lay it out with these rules from the start rather than retrofitting.
