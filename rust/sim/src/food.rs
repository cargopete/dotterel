//! Freshness, the buffs and sickness food leaves behind, and campfire recipes.

use std::sync::LazyLock;

use serde::{Deserialize, Serialize};

use crate::clock::HOUR;
use crate::inventory::{ItemId, item};
use crate::needs::NEED_MAX;
use crate::{ActorId, Sim};

pub const WARMED_C: f32 = 6.0;
const SICK_HOURS: u64 = 4;
const SICK_CHANCE: f64 = 0.75;
/// What "eat" reaches for, best first. Raw meat is only eaten on purpose.
const MEALS: [ItemId; 5] = [
    ItemId::Stew,
    ItemId::CookedMeat,
    ItemId::Bread,
    ItemId::Berries,
    ItemId::Ration,
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Freshness {
    Fresh,
    Stale,
    Spoiled,
}

impl Freshness {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Fresh => "fresh",
            Self::Stale => "stale",
            Self::Spoiled => "spoiled",
        }
    }

    /// The part of an item's food, drink and healing it still gives.
    fn share(self) -> f32 {
        match self {
            Self::Fresh => 1.0,
            Self::Stale => 0.75,
            Self::Spoiled => 0.25,
        }
    }
}

/// Stale from half its shelf life, spoiled at the end of it.
pub fn freshness(id: ItemId, made: u64, now: u64) -> Freshness {
    let keeps = u64::from(item(id).keeps_h) * HOUR;
    let age = now.saturating_sub(made);
    if keeps == 0 || age < keeps / 2 {
        Freshness::Fresh
    } else if age < keeps {
        Freshness::Stale
    } else {
        Freshness::Spoiled
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Effect {
    Warmed,
    Invigorated,
    Sick,
}

impl Effect {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Warmed => "Warmed",
            Self::Invigorated => "Invigorated",
            Self::Sick => "Sick",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Eaten {
    pub freshness: Freshness,
    pub sick: bool,
}

#[derive(Debug, Deserialize)]
pub struct Recipe {
    pub output: ItemId,
    pub inputs: Vec<(ItemId, u32)>,
    /// Game time at the fire.
    pub minutes: u64,
}

static RECIPES: LazyLock<Vec<Recipe>> =
    LazyLock::new(|| ron::from_str(include_str!("../data/recipes.ron")).expect("data/recipes.ron"));

pub fn recipes() -> &'static [Recipe] {
    &RECIPES
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum CookError {
    #[error("You need a lit fire.")]
    NoFire,
    #[error("You cannot cook with enemies about.")]
    Enemies,
    #[error("There is no such recipe.")]
    Unknown,
    #[error("You lack the ingredients.")]
    Missing,
    #[error("No room for it.")]
    NoRoom,
}

impl Sim {
    /// Units within reach that are still fit to cook or to eat without thinking.
    pub fn sound_count(&self, id: ItemId) -> u32 {
        self.sound_count_for(self.players[0].actor, id)
    }

    pub fn sound_count_for(&self, actor: ActorId, id: ItemId) -> u32 {
        let now = self.clock.seconds;
        self.character(actor).map_or(0, |c| {
            c.inventory
                .units(id)
                .into_iter()
                .filter(|(made, _)| freshness(id, *made, now) != Freshness::Spoiled)
                .count() as u32
        })
    }

    pub fn has_ingredients(&self, recipe: &Recipe) -> bool {
        self.has_ingredients_for(self.players[0].actor, recipe)
    }

    pub fn has_ingredients_for(&self, actor: ActorId, recipe: &Recipe) -> bool {
        recipe
            .inputs
            .iter()
            .all(|(id, n)| self.sound_count_for(actor, *id) >= *n)
    }

    /// Cooks one of `output` at a lit fire, oldest ingredients first, and passes the time it
    /// takes. Nothing is used up unless it succeeds.
    pub fn cook(&mut self, output: ItemId) -> Result<(), CookError> {
        self.cook_for(self.players[0].actor, output)
    }

    /// An actor that is no player has no fire to cook at.
    pub fn cook_for(&mut self, actor: ActorId, output: ItemId) -> Result<(), CookError> {
        let Some(i) = self.index_of(actor).filter(|_| self.near_fire_for(actor)) else {
            return Err(CookError::NoFire);
        };
        if self.enemy_near() {
            return Err(CookError::Enemies);
        }
        let recipe = recipes()
            .iter()
            .find(|r| r.output == output)
            .ok_or(CookError::Unknown)?;
        if !self.has_ingredients_for(actor, recipe) {
            return Err(CookError::Missing);
        }
        let now = self.clock.seconds;
        let mut inventory = self.players[i].inventory.clone();
        for &(id, n) in &recipe.inputs {
            let mut units = inventory.units(id);
            units.retain(|(made, _)| freshness(id, *made, now) != Freshness::Spoiled);
            units.sort_unstable();
            for &(made, from_pack) in units.iter().take(n as usize) {
                inventory.take_unit(id, made, from_pack);
            }
        }
        let seconds = recipe.minutes * 60;
        if !inventory.add_at(output, 1, now + seconds) {
            return Err(CookError::NoRoom);
        }
        self.players[i].inventory = inventory;
        self.wait(seconds);
        Ok(())
    }

    /// Eats or drinks the oldest unit that has not spoiled, or failing that a spoiled one.
    pub fn eat(&mut self, id: ItemId) -> Option<Eaten> {
        self.eat_for(self.players[0].actor, id)
    }

    pub fn eat_for(&mut self, actor: ActorId, id: ItemId) -> Option<Eaten> {
        self.eat_where(actor, id, None)
    }

    /// `eat` from P1's pockets or worn pack only, for a row of the inventory panel.
    pub fn eat_from(&mut self, from_pack: bool, id: ItemId) -> Option<Eaten> {
        self.eat_where(self.players[0].actor, id, Some(from_pack))
    }

    pub fn eat_where(&mut self, actor: ActorId, id: ItemId, only: Option<bool>) -> Option<Eaten> {
        let i = self.index_of(actor)?;
        let def = item(id);
        if !def.usable() {
            return None;
        }
        let now = self.clock.seconds;
        let (made, from_pack) = self.players[i]
            .inventory
            .units(id)
            .into_iter()
            .filter(|(_, in_pack)| only.is_none_or(|from_pack| *in_pack == from_pack))
            .min_by_key(|(made, _)| (freshness(id, *made, now) == Freshness::Spoiled, *made))?;
        self.players[i].inventory.take_unit(id, made, from_pack);
        let freshness = freshness(id, made, now);
        let share = freshness.share();
        if def.heal > 0.0
            && let Some(p) = self.actors.get_mut(&actor)
        {
            p.vitals.health.restore(def.heal * share);
        }
        let needs = &mut self.players[i].needs;
        needs.food = (needs.food + def.food * share).min(NEED_MAX);
        needs.drink = (needs.drink + def.drink * share).min(NEED_MAX);
        if freshness == Freshness::Fresh
            && let Some((effect, hours)) = def.effect
        {
            self.add_effect(i, effect, u64::from(hours));
        }
        let sick = freshness == Freshness::Spoiled && self.rng.chance(SICK_CHANCE);
        if sick {
            self.add_effect(i, Effect::Sick, SICK_HOURS);
        }
        Some(Eaten { freshness, sick })
    }

    fn add_effect(&mut self, player: usize, effect: Effect, hours: u64) {
        let until = self.clock.seconds + hours * HOUR;
        let slot = self.players[player].effects.entry(effect).or_default();
        *slot = (*slot).max(until);
    }

    pub fn best_food(&self) -> Option<ItemId> {
        self.best_food_for(self.players[0].actor)
    }

    pub fn best_food_for(&self, actor: ActorId) -> Option<ItemId> {
        MEALS
            .into_iter()
            .find(|id| self.sound_count_for(actor, *id) > 0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ActorKind;

    fn camp() -> Sim {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        assert!(sim.build_fire());
        sim
    }

    fn give(sim: &mut Sim, id: ItemId, n: u32) {
        let now = sim.clock.seconds;
        assert!(sim.inventory.add_at(id, n, now));
    }

    #[test]
    fn cooking_needs_a_lit_fire() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        give(&mut sim, ItemId::RawMeat, 1);
        assert_eq!(sim.cook(ItemId::CookedMeat), Err(CookError::NoFire));
        assert!(sim.build_fire());
        sim.pass_time(9 * HOUR);
        assert_eq!(sim.cook(ItemId::CookedMeat), Err(CookError::NoFire));
        assert_eq!(sim.inventory.count(ItemId::RawMeat), 1);
    }

    #[test]
    fn cooking_consumes_ingredients_and_takes_time() {
        let mut sim = camp();
        give(&mut sim, ItemId::RawMeat, 1);
        give(&mut sim, ItemId::Berries, 2);
        let water = sim.inventory.count(ItemId::Water);
        let before = sim.clock.seconds;
        assert_eq!(sim.cook(ItemId::Stew), Ok(()));
        assert_eq!(sim.clock.seconds, before + HOUR);
        assert_eq!(sim.inventory.count(ItemId::Stew), 1);
        assert_eq!(sim.inventory.count(ItemId::RawMeat), 0);
        assert_eq!(sim.inventory.count(ItemId::Berries), 0);
        assert_eq!(sim.inventory.count(ItemId::Water), water - 1);
        assert_eq!(sim.cook(ItemId::Stew), Err(CookError::Missing));
        assert_eq!(sim.cook(ItemId::Bread), Err(CookError::Unknown));
    }

    #[test]
    fn a_dying_fire_does_not_warm_the_whole_dish() {
        let mut sim = camp();
        sim.clock.seconds = 27 * HOUR;
        sim.fires[0].out_at = sim.clock.seconds + 60;
        sim.warmth = 10.0;
        give(&mut sim, ItemId::RawMeat, 1);
        give(&mut sim, ItemId::Berries, 2);
        sim.cook(ItemId::Stew).unwrap();
        assert!(sim.warmth < 20.0, "warmth {}", sim.warmth);
    }

    #[test]
    fn raw_spoils_before_cooked_and_spoiled_will_not_cook() {
        let mut sim = camp();
        give(&mut sim, ItemId::RawMeat, 2);
        sim.cook(ItemId::CookedMeat).unwrap();
        let state = |sim: &Sim, id| {
            let (made, _) = sim.inventory.units(id)[0];
            freshness(id, made, sim.clock.seconds)
        };
        sim.pass_time(12 * HOUR);
        assert_eq!(state(&sim, ItemId::RawMeat), Freshness::Stale);
        assert_eq!(state(&sim, ItemId::CookedMeat), Freshness::Fresh);
        sim.pass_time(12 * HOUR);
        assert_eq!(state(&sim, ItemId::RawMeat), Freshness::Spoiled);
        assert_eq!(state(&sim, ItemId::CookedMeat), Freshness::Fresh);
        assert_eq!(sim.inventory.spoiled(sim.clock.seconds), 1);
        assert!(sim.build_fire());
        assert_eq!(sim.cook(ItemId::CookedMeat), Err(CookError::Missing));
    }

    #[test]
    fn fresh_food_buffs_and_the_buff_wears_off() {
        let mut sim = camp();
        sim.needs.food = 100.0;
        give(&mut sim, ItemId::CookedMeat, 1);
        assert_eq!(sim.best_food(), Some(ItemId::CookedMeat));
        assert!(!sim.eat(ItemId::CookedMeat).unwrap().sick);
        assert_eq!(sim.needs.food, 450.0);
        assert_eq!(
            sim.felt_c(),
            crate::temperature::HOT_C,
            "25 by the fire, capped"
        );
        assert!(sim.modifiers().statuses.contains(&"Warmed"));
        sim.pass_time(HOUR);
        assert!(sim.effects.is_empty());
        sim.fires.clear();
        let cold = sim.felt_c();
        give(&mut sim, ItemId::CookedMeat, 1);
        sim.eat(ItemId::CookedMeat);
        assert_eq!(sim.felt_c(), cold + WARMED_C);
    }

    #[test]
    fn a_warm_meal_by_the_fire_does_not_overheat() {
        let mut sim = camp();
        assert!(sim.felt_c() + WARMED_C > crate::temperature::HOT_C);
        give(&mut sim, ItemId::Stew, 1);
        sim.eat(ItemId::Stew);
        assert!(!sim.modifiers().statuses.contains(&"Hot"));
    }

    #[test]
    fn spoiled_food_is_worse_and_can_sicken() {
        let mut sim = Sim::default();
        give(&mut sim, ItemId::RawMeat, 8);
        sim.pass_time(24 * HOUR);
        assert_eq!(sim.best_food(), Some(ItemId::Ration));
        let mut sick = false;
        for _ in 0..8 {
            sim.needs.food = 0.0;
            let eaten = sim.eat(ItemId::RawMeat).unwrap();
            assert_eq!(eaten.freshness, Freshness::Spoiled);
            assert_eq!(sim.needs.food, 25.0);
            sick |= eaten.sick;
        }
        assert!(sick);
        assert!(sim.modifiers().statuses.contains(&"Sick"));
    }

    #[test]
    fn the_oldest_sound_unit_is_eaten_first_from_either_container() {
        let mut sim = Sim::default();
        give(&mut sim, ItemId::Berries, 1);
        sim.pass_time(48 * HOUR);
        let now = sim.clock.seconds;
        assert!(sim.inventory.add_at(ItemId::Berries, 1, now));
        assert_eq!(
            sim.eat(ItemId::Berries).unwrap().freshness,
            Freshness::Fresh
        );
        assert_eq!(
            sim.eat(ItemId::Berries).unwrap().freshness,
            Freshness::Spoiled
        );
        assert_eq!(sim.eat(ItemId::Berries), None);
    }

    #[test]
    fn eating_from_one_container_leaves_the_other() {
        let mut sim = Sim::default();
        sim.inventory
            .pack
            .as_mut()
            .unwrap()
            .contents
            .add_made(ItemId::Berries, 0);
        sim.pass_time(HOUR);
        let now = sim.clock.seconds;
        sim.inventory.pouch.add_made(ItemId::Berries, now);
        assert!(sim.eat_from(false, ItemId::Berries).is_some());
        assert_eq!(sim.inventory.pouch.count(ItemId::Berries), 0);
        assert_eq!(sim.eat_from(false, ItemId::Berries), None);
        assert!(sim.eat_from(true, ItemId::Berries).is_some());
        assert_eq!(sim.inventory.count(ItemId::Berries), 0);
    }

    #[test]
    fn dates_travel_with_thrown_and_recovered_food() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        give(&mut sim, ItemId::Bread, 1);
        let dated = sim.inventory.units(ItemId::Bread);
        assert!(sim.drop_item(false, ItemId::Bread, 1));
        sim.pass_time(HOUR);
        let bag = *sim.loot.keys().next().unwrap();
        sim.loot_bag(bag);
        assert_eq!(sim.inventory.units(ItemId::Bread), dated);
    }

    #[test]
    fn dates_and_buffs_are_saved() {
        let mut sim = camp();
        give(&mut sim, ItemId::Stew, 1);
        give(&mut sim, ItemId::Bread, 1);
        sim.eat(ItemId::Bread);
        let loaded = crate::save::from_str(&crate::save::to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.inventory, sim.inventory);
        assert_eq!(loaded.effects, sim.effects);
        assert!(!loaded.effects.is_empty());
    }
}
