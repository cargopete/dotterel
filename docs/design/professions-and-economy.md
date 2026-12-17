# Professions, crafting, gathering and the economy

Research note, 2026-11-23. Taste anchors: Outward, WotLK, Fable 3.

## Summary

1. Use WotLK's shape: everyone gets three secondary trades (cooking, fishing, field dressing), and the player chooses two of three primaries (hunting, herbalism and alchemy, smithing) from trainers in towns.
2. Ranks are bought from trainers with silver, and recipes are found by reading and by experimenting. Repetition never earns anything, so there is no grind to optimise.
3. Cold, weight and freshness bind the trades together. Fresh food is light on silver and short-lived, preserved food travels, and frost slows decay.
4. Each town has its own supply levels per tag, a finite purse that refills weekly, and a wide buy/sell spread. Fable-style property and jobs give steady income, capped and collected in person.
5. Build first: the tag recipe engine with cooking, freshness, merchants, hunting, and the blacksmith job.

## Sources and what each teaches

- **WotLK**: two primaries and unlimited secondaries; secondaries cannot be dropped ([warcraft.wiki.gg](https://warcraft.wiki.gg/wiki/Secondary_profession), [primary](https://warcraft.wiki.gg/wiki/Primary_profession)). The cap gives the choice weight. Pairing a gathering trade with a crafting trade gives it a purpose.
- **Fable 3**: almost any shop or home can be bought, and it pays on a timer once rented. The jobs (Blacksmith, Pie Maker, Lute Hero) are rhythm minigames that pay similar money ([Wikipedia](https://en.wikipedia.com/wiki/Fable_3), [games wiki](https://thegameswiki.com/fable/wiki/jobs-and-professions)). The lesson is to make property feel good to own while keeping its yield from replacing play. Fable's property ran away with the economy.
- **Outward**: ingredients slot in by tag, so "any meat" will do. You can cook unknown combinations at a fire or a pot ([outward.wiki.gg](https://outward.wiki.gg/wiki/Ingredients), [Supercheats](https://www.supercheats.com/outward-walkthrough-guide/food-crafting-guide)).
- **Kingdom Come**: alchemy is a physical sequence read out of a book, and following the steps exactly raises the quality tier ([bo3.gg](https://bo3.gg/articles/kingdom-come-deliverance-2-alchemy-guide), [Dot Esports](https://dotesports.com/kingdom-come/guides/all-alchemy-potion-recipes-in-kingdom-come-deliverance-2)). It is loved by some players and called tedious by others ([PC Gamer](https://pcgamer.com/games/rpg/after-75-hours-i-finally-cracked-what-i-was-doing-wrong-in-kingdom-come-deliverance-2s-terribly-explained-alchemy-system)). Use the minigame once per recipe, then let the player batch.
- **Red Dead 2**: pelt quality comes from studying the animal and making a clean kill with the right weapon, and a whole carcass is worth more than its parts ([GamesRadar](https://gamesradar.com/red-dead-redemption-2-perfect-pelts-how-to-get), [Red Dead Wiki](https://reddead.fandom.com/wiki/Animal_Products_in_Redemption_2)). Quality is earned by skill in the act itself, not by clicking more.
- **Mount & Blade**: prices come from supply and demand per category per town, regions are rich in some goods, and player sales depress prices that then recover ([GameBanshee dev blog](https://gamebanshee.com/k4cr3), [PCGamesN](https://www.pcgamesn.com/mount-blade-ii-bannerlord/economy-trade-system)).
- **Albion**: the economy survives because goods are destroyed and fees remove money ([GDC](https://gdcvault.com/play/1024070/Balancing-the-Economy-for-Albion), [Sportskeeda](https://www.sportskeeda.com/mmo/gold-markets-albion-online-purchase-fees-trading)). In a single-player game the sinks are decay, repair, food and training.
- **Valheim**: station upgrades and recipes unlock as you find a region's materials ([4Netplayers](https://www.4netplayers.com/en/blog/valheim/valheim-crafting-workstations-upgrades/), [GamesRadar](https://gamesradar.com/valheim-crafting-progression-guide)). Discovering a material should be what unlocks the recipes that use it.
- **Stardew**: quality stars multiply sale value, and a processed good is worth more than its raw input ([wiki](https://stardewvalleywiki.com/Artisan_Goods)).
- **Gothic and Kenshi** (from memory, unsourced): copy Gothic's hands-on forge taught by a named smith. Kenshi's outpost management is beyond solo scope.

## The professions

### Secondary (everyone can learn all three)

**Cooking** (S, since rations and campfires exist)
- Loop: gather, then cook at a fire or a pot, then eat or preserve.
- Inputs: anything tagged `Meat`, `Fish`, `Veg`, `Grain`, `Salt` or `Water`. Outputs: meals that restore needs plus a timed buff such as warmth or stamina regen, and preserved goods (jerky, smoked fish).
- Systems: needs, temperature (hot meals add felt warmth for a set time), freshness. A fire becomes the place where you plan the next day.

**Fishing** (M)
- Loop: cut a hole in the ice or cast from a shore, wait, and land the fish with a short tension minigame.
- Outputs: fish (light, perishable), and occasionally junk or a lost item.
- Systems: world clock, since fish bite at dawn and dusk. Standing on ice uses the cold system, so waiting costs warmth.

**Field dressing**, the WotLK first-aid slot (S)
- Loop: linen or herbs become bandages, splints and frostbite salve.
- Systems: a status pipeline (`Bleeding`, `Frostbite` and `Sprain` modifiers). It gives cold injuries a fix other than sleep.

### Primary (choose two, changing costs a quest)

**Hunting and skinning** (M)
- Loop: track and study the animal, kill it cleanly, then butcher it for meat, pelt, bone and fat. Quality from 1 to 3 stars depends on the weapon used and where the animal was hit.
- Outputs: pelts for sale or for the tanner; meat and fat for cooking; at higher rank, leather for straps, backpack upgrades and cold gear.
- Systems: a carcass is very heavy (a deer around 40 kg), which forces a choice between dragging it and taking only the pelt. Meat freezes in the cold. Insulation feeds into temperature.

**Herbalism and alchemy** (M)
- Loop: forage plants that grow by biome, season and time of day, then brew at an alchemy kit, by a fire or in a town lab.
- Inputs: tags such as `Herb.Warming`, `Herb.Bitter`, `Mineral`, `Water.Clean`. Outputs: tonics (cold resistance, burnt-stat recovery, antidote), and later, coatings for weapons.
- Systems: the modifier pipeline, the rest menu, and the burnt stats of the mana sacrifice. Use the KCD minigame the first time a recipe is brewed by hand, then allow batching.

**Smithing** (M, repair already exists)
- Loop: buy or scavenge ore and scrap, then use the forge: heat, strike to a rhythm, quench. The results are repairs that lift the durability cap, sharpening, nails, tools and weapon upgrades.
- This is Fable's blacksmith job. In any town forge the player can work shifts for silver before learning the profession, which is the way in and the trainer's audition.
- Systems: weapon durability (a smith's repair at camp restores more per hour), weight (ore is heavy and is best refined where it is found).

**Carpentry and camp-building** (L, defer to alpha)
- Lean-tos, a sledge for drag-hauling extra weight, snowshoes, a cache box. Each is valuable, but placement, collision and saving cost too much for the slice.

### Property, the Fable slot (M, after the slice)

Buy a hut, a stall or a share in a smokehouse. A hut gives a stash, a bed with no ambush, and a fixed spawn after defeat. A stall or a share pays rent per in-game week into a strongbox at the property, so you only get the money by going there. Cap each property's strongbox at four weeks of rent. Upkeep is charged weekly, and a cold snap or a bandit raid quest can cut the yield. Rent should cover about a quarter of a careful player's living costs, never all of them.

### Where professions feed progression

Hand this over to the XP agent. Training ranks (Apprentice, Journeyman, Expert) are paid with silver at a trainer, as WotLK did, and each rank needs a minimum character level and one recipe found in the world. XP comes from first discoveries only: a new recipe, a first perfect pelt, a first brew of a new potion. Repetition earns nothing. Breakthrough-style perks (Outward's finite points) can belong to professions as well as combat.

## Economy rules

**Sources**: bounties and quest rewards, loot sales, the forge job (small, steady, tiring because it burns stamina), rent, trade arbitrage, and found caches.

**Sinks**: training (the largest), trainer recipes, smith repair, inn beds, food and water when you cannot forage, property purchase and upkeep, tolls at the cold pass, the opening debt, and gear that wears out because durability decay is real.

**Prices**: `price = base × town_mod[tag] × supply_factor × quality_mult × freshness_mult`.
- `town_mod`: each town is cheap for what it produces and dear for what it lacks. The coast has cheap fish and dear pelts; the mining camp is the reverse.
- `supply_factor`: per tag, between 0.5 and 1.6. Each unit the player sells drops it about 4%, and it recovers toward 1.0 at about 10% a day of world time.
- A merchant buys at 40% of price and sells at 100%. The spread is the main brake on inflation. Silver dupes from buying and selling back become impossible.
- Each merchant has a purse (say 300 to 800 silver) that refills weekly. Once it runs out they will only barter, so selling a pile of loot means visiting more than one town.

**Merchant behaviour**: stock is drawn from a per-town table at restock, with one rare item and a few useful local ones. Merchants pay more for goods marked `Demand` by a town notice, which is a cheap quest hook ("the garrison wants furs before the frost"). Walking time between towns is what keeps arbitrage fair.

**Freshness as trade law**: fresh meat and fish lose their value within one or two days, so they cannot be carried far for profit. Smoked, salted and dried goods last for weeks and travel well. Freshness decays at `rate × container_preservation × temp_factor`, where temp_factor is 0.3 below 0 °C. Winter and frost become the hunter's ally, and that ties the cold to the economy.

## Crafting data model (Unreal)

- Use `FGameplayTagContainer` for item tags. A hierarchy (`Food.Meat.Venison`) matches parent queries for free, and it avoids the problem of matching on strings.
- `FItemDef` in a DataTable: `Id, Tags, WeightKg, BaseValue, FreshHours (0 = never spoils), StackMax, PreservedForm (optional ItemId)`.
- `FItemInstance` (saved): `DefId, Quality (0 to 3), Freshness (0 to 1), Durability`.
- `FRecipeDef`: `StationTag (Station.Fire, Station.Pot, Station.Forge, Station.AlchemyKit), Inputs [{Tag or Id, Count, MinQuality}], Outputs [{Id, Count}], Profession, Rank, Hours, bDiscoverable`.
- Matching: sort candidates by how specific they are (an Id beats a leaf tag, which beats a parent tag), and take the first recipe that fits. Unmatched combinations at a fire give "Grim Stew" so that an experiment is never wasted. A match on a recipe the player does not know teaches it and grants first-discovery XP.
- Output quality = the lowest input quality, raised by one at Expert rank or by a perfect minigame result.
- A Rust-style validation test, run from `core/check.sh`, checks that every recipe is reachable from gatherable or buyable inputs and that no recipe's output is worth more than 1.6 times its inputs at the buy price.

## What to avoid

- XP for repetition. WoW-style grinding through cheap recipes is the thing to beat.
- Rare nodes with drop rates below 5%. Use time, season and place to decide where something is found, not dice.
- Minigames on every craft. Play it once to learn, then batch.
- Rent or crafting profit that pays for everything. The survival pressure is the game.
- Hidden price formulas. Show the supply factor as "glutted" or "wanted".
- Mining as a fifth gathering trade in the slice. Use scrap and purchased ore.
- Inventory spreadsheets. Tags and specific-first matching keep the recipe count to about 25 for the slice.

## Build first

1. **Tag recipe engine plus cooking** at the fire and pot, including free experimentation (S).
2. **Freshness and preservation**, with cold slowing decay and smoked or salted forms (S).
3. **Merchants** with town modifiers, supply recovery, finite purses and the spread (M).
4. **Hunting and skinning**: study, clean-kill quality, carcass weight (M).
5. **Forge job**, the Fable blacksmith, as the entry to smithing and early silver income (M).

Herbalism and alchemy come next, then fishing, then property after the slice.
