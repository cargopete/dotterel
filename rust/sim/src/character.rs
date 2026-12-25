//! What each player owns for themselves. The world (clock, fires, pickups, loot, journal) stays on
//! `Sim` and is shared.

use std::collections::BTreeMap;
use std::ops::{Deref, DerefMut};

use serde::{Deserialize, Serialize};

use crate::downed::Downed;
use crate::food::Effect;
use crate::inventory::{Inventory, ItemId};
use crate::needs::Needs;
use crate::rest::Shelter;
use crate::temperature::WARMTH_MAX;
use crate::world::{ActorId, ActorKind, Sim, WEAPON_MAX};

/// Which of the character appearances a player wears.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct PlayerLook(pub u8);

#[derive(Debug, Clone)]
pub struct PlayerCharacter {
    /// The actor this player steers; 0 until P1 has spawned.
    pub actor: ActorId,
    pub needs: Needs,
    pub inventory: Inventory,
    /// Food buffs and sickness, each until a clock second.
    pub effects: BTreeMap<Effect, u64>,
    pub weapon_durability: f32,
    /// Body warmth, 0 to `WARMTH_MAX`.
    pub warmth: f32,
    /// Where the laid-out bedroll is.
    pub bedroll: Option<[f32; 3]>,
    pub look: PlayerLook,
    pub name: String,
    /// Whether the world acts on this character (hunger, cold, rest).
    pub joined: bool,
    /// Set from the moment they are knocked down until they are revived or defeated.
    pub downed: Option<Downed>,
    /// Gone with a lost controller and expected back. Not saved.
    pub(crate) away: bool,
    /// Only set while a sleeping hour passes.
    pub(crate) lying_in: Option<Shelter>,
}

impl PlayerCharacter {
    pub(crate) fn new(actor: ActorId, look: PlayerLook, name: &str) -> Self {
        Self {
            actor,
            needs: Needs::default(),
            inventory: Inventory::starting(),
            effects: BTreeMap::new(),
            weapon_durability: WEAPON_MAX,
            warmth: WARMTH_MAX,
            bedroll: None,
            look,
            name: name.into(),
            joined: true,
            downed: None,
            away: false,
            lying_in: None,
        }
    }
}

/// `sim.needs`, `sim.inventory` and the rest of the per-player fields mean P1's, so solo code reads
/// as before. `players` must never be emptied.
impl Deref for Sim {
    type Target = PlayerCharacter;

    fn deref(&self) -> &PlayerCharacter {
        &self.players[0]
    }
}

impl DerefMut for Sim {
    fn deref_mut(&mut self) -> &mut PlayerCharacter {
        &mut self.players[0]
    }
}

impl Sim {
    /// Brings back a character who is waiting to rejoin, as they were saved. Otherwise adds one
    /// with their own actor and a starting kit. Returns the actor id.
    pub fn add_player(&mut self, name: &str) -> ActorId {
        if let Some(c) = self.players.iter_mut().skip(1).find(|c| !c.joined) {
            c.joined = true;
            c.away = false;
            return c.actor;
        }
        let actor = self.insert_actor(ActorKind::Player);
        let look = PlayerLook(self.players.len() as u8);
        self.players.push(PlayerCharacter::new(actor, look, name));
        actor
    }

    /// Takes a partner out of play. Their character stays in the sim and in saves until
    /// `add_player` brings them back. P1 cannot leave.
    pub fn remove_player(&mut self, actor: ActorId) -> bool {
        if let Some(c) = self.character_mut(actor) {
            c.away = false;
        }
        match self.index_of(actor) {
            Some(i) if i > 0 && self.players[i].joined => {
                self.players[i].joined = false;
                true
            }
            _ => false,
        }
    }

    /// As `remove_player`, for a partner who is expected back: a downed player's bleed-out
    /// holds for them.
    pub fn lose_player(&mut self, actor: ActorId) -> bool {
        let out = self.remove_player(actor);
        if out && let Some(c) = self.character_mut(actor) {
            c.away = true;
        }
        out
    }

    /// The partner `add_player` would bring back, if any.
    pub fn waiting_player(&self) -> Option<ActorId> {
        self.players
            .iter()
            .skip(1)
            .find(|c| !c.joined)
            .map(|c| c.actor)
    }

    pub(crate) fn index_of(&self, actor: ActorId) -> Option<usize> {
        self.players.iter().position(|c| c.actor == actor)
    }

    pub fn character(&self, actor: ActorId) -> Option<&PlayerCharacter> {
        self.players.iter().find(|c| c.actor == actor)
    }

    pub fn character_mut(&mut self, actor: ActorId) -> Option<&mut PlayerCharacter> {
        self.players.iter_mut().find(|c| c.actor == actor)
    }

    /// The indices of the players who have joined and are not dead. A dead one waits for their
    /// defeat: no rest, and no say in anyone else's.
    pub(crate) fn standing(&self) -> impl Iterator<Item = usize> + '_ {
        self.players
            .iter()
            .enumerate()
            .filter(|(_, c)| c.joined && self.actor(c.actor).is_none_or(|a| a.vitals.alive()))
            .map(|(i, _)| i)
    }

    /// How many of an item those in the game carry between them. Quests ask the party, not one
    /// player; a partner who is away has nothing to offer.
    pub fn carried(&self, id: ItemId) -> u32 {
        self.players
            .iter()
            .filter(|c| c.joined)
            .map(|c| c.inventory.count(id))
            .sum()
    }

    /// The indices of those in the game, `first` ahead of the rest if that is one of them.
    pub(crate) fn party_from(&self, first: ActorId) -> Vec<usize> {
        let mut out: Vec<usize> = (0..self.players.len())
            .filter(|i| self.players[*i].joined)
            .collect();
        out.sort_by_key(|i| self.players[*i].actor != first);
        out
    }

    /// The origin if the actor does not exist.
    pub fn character_position(&self, actor: ActorId) -> [f32; 3] {
        self.actor(actor).map_or([0.0; 3], |a| a.position)
    }

    /// P1's position.
    pub fn player_position(&self) -> [f32; 3] {
        self.character_position(self.players[0].actor)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::attacks::AttackId;
    use crate::clock::{HOUR, WorldClock};
    use crate::inventory::ItemId;
    use crate::rest::{INN_BED, RestPlan, Shelter};
    use crate::save;
    use crate::temperature::Thermal;

    const P2_AT: [f32; 3] = [40.0, 1.0, 0.0];

    fn pair() -> (Sim, ActorId, ActorId) {
        let mut sim = Sim::default();
        let p1 = sim.spawn(ActorKind::Player);
        let p2 = sim.add_player("Player 2");
        sim.actor_mut(p2).unwrap().position = P2_AT;
        (sim, p1, p2)
    }

    fn of(sim: &Sim, actor: ActorId) -> &PlayerCharacter {
        sim.character(actor).unwrap()
    }

    #[test]
    fn p1_is_the_first_player_actor() {
        let (sim, p1, p2) = pair();
        assert_eq!((sim.players[0].actor, sim.players[1].actor), (p1, p2));
        assert_ne!(sim.players[0].look, sim.players[1].look);

        let mut sim = Sim::default();
        let p2 = sim.add_player("Player 2");
        let p1 = sim.spawn(ActorKind::Player);
        assert_eq!((sim.players[0].actor, sim.players[1].actor), (p1, p2));
    }

    #[test]
    fn inventory_and_pack_are_separate() {
        let (mut sim, p1, p2) = pair();
        assert!(sim.drop_item_for(p2, false, ItemId::Ration, 2));
        assert_eq!(of(&sim, p1).inventory, Inventory::starting());
        assert_eq!(of(&sim, p2).inventory.pouch.count(ItemId::Ration), 0);

        assert!(sim.drop_pack_for(p2));
        assert_eq!(of(&sim, p2).inventory.dropped_at(), Some(P2_AT));
        assert!(of(&sim, p1).inventory.worn().is_some());
        assert!(!sim.pick_up_pack_for(p1), "not P1's pack");
        assert!(sim.drop_pack_for(p1));
        assert_eq!(of(&sim, p1).inventory.dropped_at(), Some([0.0; 3]));
        assert!(sim.pick_up_pack_for(p2));
        assert!(of(&sim, p1).inventory.worn().is_none());
    }

    #[test]
    fn eating_feeds_and_buffs_only_the_eater() {
        let (mut sim, p1, p2) = pair();
        for c in &mut sim.players {
            c.needs.food = 100.0;
        }
        sim.players[1]
            .inventory
            .add_at(ItemId::CookedMeat, 1, sim.clock.seconds);
        sim.apply_hit(p1, 30.0, 0.0);
        sim.apply_hit(p2, 30.0, 0.0);
        assert!(sim.eat_for(p1, ItemId::CookedMeat).is_none(), "P2 has it");
        assert!(sim.eat_for(p2, ItemId::CookedMeat).is_some());
        assert_eq!(of(&sim, p1).needs.food, 100.0);
        assert!(of(&sim, p2).needs.food > 100.0);
        assert!(of(&sim, p1).effects.is_empty());
        assert!(!of(&sim, p2).effects.is_empty());
        let health = |id| sim.actor(id).unwrap().vitals.health.current;
        assert_eq!(health(p1), 70.0);
        assert!(health(p2) >= 70.0);
    }

    #[test]
    fn warmth_and_durability_are_separate() {
        let (mut sim, p1, p2) = pair();
        sim.clock = WorldClock { seconds: 27 * HOUR };
        sim.actor_mut(p1).unwrap().position = [0.0, 1.0, 0.0];
        assert!(sim.build_fire_for(p1));
        sim.pass_time(HOUR);
        assert!(sim.near_fire_for(p1) && !sim.near_fire_for(p2));
        assert_eq!(of(&sim, p1).warmth, WARMTH_MAX);
        assert!(of(&sim, p2).warmth < WARMTH_MAX);

        let bandit = sim.spawn(ActorKind::Bandit);
        sim.strike(p2, AttackId::PlayerSwing, bandit, None);
        assert_eq!(of(&sim, p1).weapon_durability, WEAPON_MAX);
        assert_eq!(of(&sim, p2).weapon_durability, WEAPON_MAX - 1.0);
    }

    #[test]
    fn a_bedroll_belongs_to_whoever_laid_it() {
        let (mut sim, p1, p2) = pair();
        assert!(sim.lay_bedroll_for(p2));
        assert_eq!(of(&sim, p2).bedroll, Some(P2_AT));
        assert_eq!(of(&sim, p1).bedroll, None);
        assert_eq!(sim.shelter_for(p2), Some(Shelter::Bedroll));
        sim.actor_mut(p1).unwrap().position = P2_AT;
        assert_eq!(sim.shelter_for(p1), Some(Shelter::Ground));
        assert!(!sim.roll_up_bedroll_for(p1));
        assert!(sim.roll_up_bedroll_for(p2));
    }

    #[test]
    fn clock_fires_pickups_and_loot_are_shared() {
        let (mut sim, p1, p2) = pair();
        assert!(sim.pick_up_for(p2, 7, ItemId::Berries));
        assert!(!sim.pick_up_for(p1, 7, ItemId::Berries));
        assert_eq!(of(&sim, p1).inventory.count(ItemId::Berries), 0);

        assert!(sim.build_fire_for(p2));
        sim.actor_mut(p1).unwrap().position = P2_AT;
        assert!(sim.near_fire_for(p1), "either may warm at it");

        assert!(sim.drop_item_for(p2, false, ItemId::Ration, 1));
        let bag = *sim.loot.keys().next().unwrap();
        assert_eq!(sim.loot_bag_for(p1, bag), [(ItemId::Ration, 1)]);
        assert!(sim.loot.is_empty());

        // One person cooking takes time for both.
        let food = of(&sim, p2).needs.food;
        sim.players[0].inventory.add(ItemId::RawMeat, 1);
        let before = sim.clock.seconds;
        assert_eq!(sim.cook_for(p1, ItemId::CookedMeat), Ok(()));
        assert!(sim.clock.seconds > before);
        assert!(of(&sim, p2).needs.food < food);
    }

    #[test]
    fn a_rest_passes_once_and_restores_both() {
        let (mut sim, _, p2) = pair();
        for c in &mut sim.players {
            c.needs.rest = 100.0;
        }
        sim.actor_mut(p2).unwrap().vitals.stamina.current = 1.0;
        let before = sim.clock.seconds;
        let plan = RestPlan {
            sleep: 2,
            guard: 2,
            repair: 0,
        };
        assert_eq!(sim.rest(plan, 0.0).hours, 4);
        assert_eq!(sim.clock.seconds, before + 4 * HOUR);
        assert!(sim.players.iter().all(|c| c.needs.rest > 100.0));
        assert_eq!(sim.actor(p2).unwrap().vitals.stamina.current, 100.0);
    }

    #[test]
    fn defeat_acts_on_the_one_who_fell() {
        let (mut sim, p1, p2) = pair();
        sim.apply_hit(p2, 999.0, 0.0);
        let health = sim.actor(p1).unwrap().vitals.health;
        assert!(sim.defeat_for(p2));
        assert_eq!(of(&sim, p1).inventory, Inventory::starting());
        assert_eq!(of(&sim, p2).inventory.pouch.weight(), 0.0);
        assert_eq!(of(&sim, p2).inventory.dropped_at(), Some(P2_AT));
        assert_eq!(sim.actor(p1).unwrap().vitals.health, health);
        assert!(sim.actor(p2).unwrap().vitals.alive());
    }

    /// 03:00, high enough up to be freezing.
    fn freeze(sim: &mut Sim, actor: ActorId) {
        sim.clock = WorldClock { seconds: 27 * HOUR };
        sim.actor_mut(actor).unwrap().position = [0.0, 20.0, 0.0];
        assert_eq!(sim.thermal_for(actor), Some(Thermal::Freezing));
    }

    fn health(sim: &Sim, actor: ActorId) -> f32 {
        sim.actor(actor).unwrap().vitals.health.current
    }

    #[test]
    fn one_defeat_skips_no_time_while_a_partner_stands() {
        let (mut sim, p1, p2) = pair();
        freeze(&mut sim, p1);
        sim.apply_hit(p2, 999.0, 0.0);
        let before = sim.clock.seconds;
        assert!(sim.defeat_for(p2));
        assert_eq!(sim.clock.seconds, before);
        assert_eq!(health(&sim, p1), 100.0);
        assert!(health(&sim, p2) > 0.0);
    }

    #[test]
    fn a_defeat_of_the_whole_party_skips_six_hours_once() {
        let (mut sim, p1, p2) = pair();
        sim.apply_hit(p1, 999.0, 0.0);
        sim.apply_hit(p2, 999.0, 0.0);
        let before = sim.clock.seconds;
        assert!(sim.defeat_for(p1));
        assert!(sim.defeat_for(p2));
        assert_eq!(sim.clock.seconds, before + 6 * HOUR);
    }

    #[test]
    fn a_rest_leaves_the_dead_for_their_defeat() {
        let (mut sim, p1, p2) = pair();
        sim.apply_hit(p2, 999.0, 0.0);
        sim.players[1].needs.rest = 100.0;
        let plan = RestPlan {
            sleep: 1,
            guard: 0,
            repair: 0,
        };
        assert_eq!(sim.rest(plan, 0.0).hours, 1);
        assert_eq!(health(&sim, p2), 0.0);
        assert!(sim.players[1].needs.rest <= 100.0, "no sleep for the dead");
        assert!(sim.actor(p1).unwrap().vitals.alive());
    }

    #[test]
    fn the_dead_do_not_disturb_a_rest() {
        let (mut sim, p1, p2) = pair();
        freeze(&mut sim, p2);
        sim.apply_hit(p2, 999.0, 0.0);
        sim.actor_mut(p1).unwrap().position = INN_BED;
        let bandit = sim.spawn(ActorKind::Bandit);
        sim.actor_mut(bandit).unwrap().position = [0.0, 20.0, 0.0];
        let plan = RestPlan {
            sleep: 4,
            guard: 0,
            repair: 0,
        };
        assert!(!sim.enemy_near());
        assert_eq!(sim.ambush_chance(plan, 1.0), 0.0);
        let outcome = sim.rest(plan, 1.0);
        assert_eq!((outcome.hours, outcome.interrupted), (4, None));
    }

    #[test]
    fn someone_not_joined_is_left_alone() {
        let (mut sim, _, p2) = pair();
        sim.character_mut(p2).unwrap().joined = false;
        let food = of(&sim, p2).needs.food;
        sim.wait(HOUR);
        assert_eq!(of(&sim, p2).needs.food, food);
        assert!(sim.needs.food < food);
    }

    #[test]
    fn an_unknown_actor_touches_nothing() {
        let (mut sim, ..) = pair();
        let bandit = sim.spawn(ActorKind::Bandit);
        assert!(!sim.build_fire_for(bandit));
        assert!(!sim.drop_pack_for(bandit));
        assert!(!sim.defeat_for(bandit));
        assert!(sim.eat_for(bandit, ItemId::Water).is_none());
        assert_eq!(sim.modifiers_for(bandit).map(|m| m.move_speed), None);
    }

    #[test]
    fn a_save_holds_both_players_and_the_shared_world() {
        let (mut sim, p1, p2) = pair();
        sim.players[1].needs.food = 1.0;
        sim.pick_up_for(p2, 7, ItemId::Berries);
        let loaded = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.players.len(), 2);
        assert_eq!((loaded.players[0].actor, loaded.players[1].actor), (p1, p2));
        assert!(loaded.players[0].joined && !loaded.players[1].joined);
        assert_eq!(loaded.character_position(p2), P2_AT);
        assert_eq!(loaded.players[1].needs.food, 1.0);
        assert_eq!(loaded.needs, sim.players[0].needs);
        assert!(loaded.taken.contains(&7));
    }

    #[test]
    fn a_partner_who_leaves_waits_with_their_kit_and_comes_back() {
        let mut sim = Sim::default();
        let p1 = sim.spawn(ActorKind::Player);
        let p2 = sim.add_player("Elia");
        assert!(!sim.remove_player(p1));
        assert_eq!(sim.waiting_player(), None);
        assert!(sim.remove_player(p2));
        assert!(!sim.remove_player(p2));
        assert_eq!(sim.waiting_player(), Some(p2));
        assert_eq!(sim.add_player("Someone else"), p2);
        assert_eq!(sim.character(p2).unwrap().name, "Elia");
        assert_eq!(sim.waiting_player(), None);
    }
}
