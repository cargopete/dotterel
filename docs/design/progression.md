# Progression: XP, levels and the body

Design note, 2026-11-23. First-pass numbers, for the balance sim to correct.

## Summary

1. Keep levels, and keep them few: cap 20 for the full game, 6 in the slice. A level buys a talent point, not raw power.
2. XP earned in the field stays unbanked until you sleep at least 4 hours; defeat loses half of it. The ding happens at the fire, which gives WotLK's levelling beat and keeps Outward's stakes.
3. Talent points are spent at trainers for silver as well (Gothic's learning points), so the trainer economy survives. Three breakthrough sockets are visible from the first minute.
4. The body changes through use, within small caps: endurance, cold and heat hardening, bearing, footing. Each shows on the character model, as Fable's did.
5. Enemies never scale with the player. Most power comes from gear; needs, temperature and burnt stamina are never trained away.

## The tension

Outward has no XP. Skills cost silver at trainers, and each character gets 3 breakthrough points, 500 silver each, that can never be added to ([GameSkinny](https://www.gameskinny.com/tips/outward-complete-skill-locations-guide/), [Twinfinite](https://twinfinite.net/guides/outward-get-skill-points-how/)). Players miss that the points are finite. Outward 2 keeps the 8 trees and 3 breakthroughs but adds strength, agility and willpower, and growth from books and practice ([Worthplaying](https://worthplaying.com/article/2026/1/9/news/148639-outward-2-reveals-more-detailsfeatures-and-influences-from-predecessor-trailer), [Ludo](https://www.ludo.guide/guide/outward-2/skill-trainers)).

Chief's other favourite pulls the other way. In WotLK, quest XP takes you to the cap at 80, and from level 10 one talent point arrives per level, 71 in all ([warcraft.wiki.gg](https://warcraft.wiki.gg/wiki/Talent_point)). Gear then carries the endgame. Fable adds a body that shows its history: melee bulks you up, ranged makes you lean, magic ages you ([Giant Bomb](https://giantbomb.com/wiki/Games/Fable)).

The reconciliation: WotLK's rhythm (a number going up, points, a cap, gear) on Outward's flat power curve. A level is an event; the bandit at the bridge stays dangerous.

## Three candidate models

| | A. Trainer only (Outward) | B. Use-based (Skyrim, KCD, Kenshi) | C. Banked levels, trainer talents, capped conditioning |
|---|---|---|---|
| Feel | Deliberate, but quiet. No ding, no sense of growth between towns | Organic. Every swing counts. Feels like your character | A WotLK ding at the fire; spending at a trainer; a body that changes visibly |
| Tension | Highest. Silver is the bottleneck | Erodes. Players grind safe actions: Skyrim's skill cost grows as level^1.95 ([UESP](https://en.uesp.net/wiki/Skyrim:Leveling)), Kenshi players get themselves beaten to train Toughness ([Kenshi wiki](https://kenshi.fandom.com/wiki/Toughness)) | High if unbanked XP is at risk and enemies are fixed |
| Cost | Lowest. Already in the research brief | High. A counter on every action, plus anti-exploit tuning per skill | Medium. One ledger, one curve, a trainer UI, 4 conditioning tracks |
| Risks | Fails Chief's brief. Breakthrough confusion | Grind loops; Oblivion's trap, where levelling made you weaker against scaled enemies ([UESP](https://en.uesp.net/wiki/Oblivion:Leveling)) | Power creep if levels add stats; XP from kills invites farming |

Recommend **C**. Gothic proves that trainers and levels coexist: each level grants learning points, and trainers turn them into skills ([StrategyWiki](https://strategywiki.org/wiki/Gothic_II%3A_Night_of_the_Raven/Training)).

## The recommended model

### XP sources (per full game, about 9,100 XP to reach 20)

| Source | XP | Share | Notes |
|---|---|---|---|
| Main quest steps | 150-400 | 35% | Paid on the step, not the kill |
| Side quests (about 30) | 80-200 | 25% | Same XP for stealth, talk or force |
| Discovery: landmark, ruin, cave | 40 first time | 15% | About 50 per region |
| Profession milestones | 25-60 | 10% | First craft of each recipe, each profession rank |
| Survival milestones | 30-80 | 10% | First night in a new biome, first blizzard survived, first full pack carried home |
| Kills | 40 first of each archetype, then 5 | 5% | 0 after 5 of an archetype per game day |

Kills pay little: they pay in loot already, and avoiding a fight must never be a loss.

### Banking: the field journal

XP earned away from sleep goes into the journal as unbanked. Sleeping at least 4 hours (camp, tent or inn) banks all of it and applies any level-ups there, with a short write-up screen. Defeat loses 50% of the unbanked XP. A bed at an inn also gives "well rested": +10% XP for the next 12 game hours. WotLK's rested XP, without the logout. The rest menu now asks: push on with 600 XP at risk, or camp here in bandit country?

### Curve

XP to go from level L to L+1 is `80 + 40 L`: 120 to reach 2, 480 at 10, 840 at 19. The total to 20 is 9,120. The slice cap of 6 needs 1,000, reachable in a 60-90 minute slice. About one level per hour of a 15-25 hour game.

### What a level buys

- **1 talent point**, 19 by level 20. Learning a node costs its points plus silver: 50 for tier 1, 150 for tier 2, 400 for tier 3.
- **+2 max health, +2 max stamina.** +38 at 20 on a base of 100, and the only raw stats levels give.
- **Breakthrough sockets at levels 6, 12 and 18.** One socket opens one trainer's tier 3 permanently, and also costs 500 silver.

Each trainer tree holds about 15 points of nodes (tiers cost 1, 2 and 3 points). Four trainers offer about 60 points against 19 earned, so choosing is the build. One respec, via the expensive quest the plan already has.

Talent nodes hook the existing systems rather than adding damage: halve dodge cost with a heavy pack (Outward's Feather Dodge); a fire burns 12 hours not 8; ambush chance −25% while guarding; stability regenerates 20% faster; repair restores 2 durability per hour, not 1.

### Conditioning (use-based, capped, visible)

Four tracks, 10 ranks each. Rank n needs `20 × n` minutes of qualifying exposure, about 18 hours to max.

| Track | Trained by | Per rank | Cap | On the body |
|---|---|---|---|---|
| Endurance | Stamina spent in combat or sprinting while above 50% load | Burn rate −2.5% relative (3% to 2.25% at 10) | −25% | Leaner face, less heaving breath |
| Cold / heat hardening | Time in Cold or Hot status without reaching Freezing or Scorching | Comfort band +0.5 °C | +5 °C each | Weathered, wind-burnt or sun-darkened skin |
| Bearing | Distance walked above 75% load | Encumbrance onset +1 kg | +10 kg | Broader shoulders, pack-strap posture |
| Footing | Impact taken without being knocked down | Impact taken −1.5% | −15% | Scars, steadier idle stance |

Exposure counts only while the related vital is under real strain, so safe loops earn nothing. The visuals are three morph targets and one skin parameter on the single skeleton.

### Keeping danger real

- No enemy scaling. Each region has a fixed danger band (start region about levels 1-7, cold highlands 8-14, marsh 15-20), told by gear, size and rumour, not by coloured level numbers.
- No level-difference modifiers to hit or damage. A level 20 player and a bandit trade the same blows.
- Time-to-kill targets for the balance sim: level 1 in starting gear kills a bandit in about 7 hits and dies to about 5. Level 20 in region-three gear kills one in 3 and dies to about 8; three at once still beat a careless player.
- Survival never trains away. No combination of talents and conditioning reduces hunger, thirst, burn or temperature pressure by more than 25% in total.
- Power split at 20: about 60% gear, 30% talents, 10% levels and conditioning. Gear is the WotLK chase, and it wears, weighs and must be carried.

### Signalling the limits

The character sheet always shows: "Level 7 of 20", "Talent points: 2 unspent, 19 by level 20", three breakthrough sockets drawn from the start (dark, then lit at 6, 12, 18), and each conditioning track as notches out of 10. The trainer's confirm dialogue says "This is your second of three breakthroughs. It cannot be undone." The journal screen shows banked and unbanked XP side by side, so the defeat penalty is never a surprise.

## Integration with existing systems

- **Rest:** banking and level-ups run in sleep resolution; an ambush before 4 hours banks nothing.
- **Defeat scenarios:** add the 50% unbanked loss to the existing robbery and burnt-health outcome.
- **Stamina and burn:** Endurance is one multiplier into the `Modifiers` pipeline; level stamina adds to max before burn caps it.
- **Stability:** Footing scales impact before it reaches the ladder; talents touch regen only, never the flinch/stagger/knockdown thresholds.
- **Carrying:** Bearing shifts the encumbrance curve's onset, never pack capacity.
- **Temperature:** hardening widens the comfort band in the felt-temperature calculation.
- **Quests and professions:** both pay XP through one `GrantXp(source, amount)` call; professions keep their own ranks for recipes (that agent's brief), and only milestones feed character XP.
- **Saves:** next save version adds the ledger, talents, sockets and conditioning, with a migration from the current version.

## What to avoid

- XP per hit, or use-based gains without strain checks: players grind any safe loop.
- Level-scaled enemies or loot; Oblivion's bandits in glass armour.
- Levels that add damage directly; that is what dissolves the tension.
- Hidden finite resources. Every limit is drawn on the sheet before it bites.
- Conditioning that decays; it punishes a holiday from the game.

## The first five things to build

1. `Progression` in the C++ rules: XP ledger with banked and unbanked, the `80 + 40 L` curve, cap, and tests, plus the save migration.
2. Banking at sleep (4-hour minimum) and the 50% defeat loss, wired into the existing rest and defeat code.
3. One trainer with 6 nodes and one breakthrough, and the character sheet showing level, points and three sockets.
4. Endurance and cold hardening, feeding `Modifiers`, with one visible skin change.
5. XP sources for landmarks, the bandit's first kill and one quest step, plus a balance-sim test asserting the time-to-kill bounds above for levels 1, 6 and 20.
