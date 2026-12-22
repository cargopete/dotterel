use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::clock::{HOUR, TIME_SCALE, WorldClock};
use crate::combat::{Reaction, Stability};
use crate::inventory::{Inventory, ItemId, distance, item};
use crate::modifiers::{self, Modifiers};
use crate::needs::{NEED_MAX, Needs};
use crate::rng::Rng;
use crate::temperature::{self, Thermal};
use crate::vitals::Vitals;

pub type ActorId = u32;

pub const FIRE_RANGE: f32 = 4.0;
const FIRE_HOURS: u64 = 8;
const FIRE_WOOD: u32 = 2;
pub const WEAPON_MAX: f32 = 100.0;
const DEFEAT_BURNS_HEALTH: f32 = 0.25;
/// However often you lose without sleeping, this much of your health stays usable.
const DEFEAT_BURN_LIMIT: f32 = 0.75;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ActorKind {
    Player,
    Dummy,
    Bandit,
}

impl ActorKind {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "player" => Some(Self::Player),
            "dummy" => Some(Self::Dummy),
            "bandit" => Some(Self::Bandit),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Actor {
    pub kind: ActorKind,
    pub vitals: Vitals,
    pub stability: Stability,
    pub position: [f32; 3],
}

impl Actor {
    fn new(kind: ActorKind) -> Self {
        let vitals = match kind {
            ActorKind::Player => Vitals::new(100.0, 100.0, 0.0),
            ActorKind::Dummy => Vitals::new(100.0, 0.0, 0.0),
            ActorKind::Bandit => Vitals::new(60.0, 100.0, 0.0),
        };
        Self {
            kind,
            vitals,
            stability: Stability::default(),
            position: [0.0; 3],
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Fire {
    pub position: [f32; 3],
    pub out_at: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HitOutcome {
    pub reaction: Reaction,
    pub dead: bool,
}

#[derive(Debug, Clone)]
pub struct Sim {
    pub clock: WorldClock,
    pub needs: Needs,
    pub actors: BTreeMap<ActorId, Actor>,
    pub inventory: Inventory,
    pub fires: Vec<Fire>,
    /// World pickups already collected, so they stay gone across saves.
    pub taken: BTreeSet<u32>,
    pub weapon_durability: f32,
    pub(crate) rng: Rng,
    pub(crate) next_id: ActorId,
    pub(crate) combat_time: f64,
    pub(crate) clock_carry: f64,
}

impl Default for Sim {
    fn default() -> Self {
        Self {
            clock: WorldClock::starting(),
            needs: Needs::default(),
            actors: BTreeMap::new(),
            inventory: Inventory::starting(),
            fires: Vec::new(),
            taken: BTreeSet::new(),
            weapon_durability: WEAPON_MAX,
            rng: Rng::default(),
            next_id: 1,
            combat_time: 0.0,
            clock_carry: 0.0,
        }
    }
}

impl Sim {
    pub fn spawn(&mut self, kind: ActorKind) -> ActorId {
        let id = self.next_id;
        self.next_id += 1;
        self.actors.insert(id, Actor::new(kind));
        id
    }

    pub fn actor(&self, id: ActorId) -> Option<&Actor> {
        self.actors.get(&id)
    }

    pub fn actor_mut(&mut self, id: ActorId) -> Option<&mut Actor> {
        self.actors.get_mut(&id)
    }

    pub(crate) fn player_mut(&mut self) -> Option<&mut Actor> {
        self.actors
            .values_mut()
            .find(|a| a.kind == ActorKind::Player)
    }

    pub fn player_position(&self) -> [f32; 3] {
        self.actors
            .values()
            .find(|a| a.kind == ActorKind::Player)
            .map_or([0.0; 3], |a| a.position)
    }

    pub fn near_fire(&self) -> bool {
        let p = self.player_position();
        self.fires
            .iter()
            .any(|f| f.out_at > self.clock.seconds && distance(f.position, p) <= FIRE_RANGE)
    }

    pub fn ambient_c(&self) -> f32 {
        temperature::ambient(&self.clock, self.player_position()[1])
    }

    pub fn felt_c(&self) -> f32 {
        temperature::felt(self.ambient_c(), self.near_fire())
    }

    pub fn thermal(&self) -> Thermal {
        temperature::thermal(self.felt_c())
    }

    pub fn modifiers(&self) -> Modifiers {
        modifiers::player(&self.needs, self.thermal(), &self.inventory)
    }

    pub fn spend_stamina(&mut self, id: ActorId, amount: f32) -> bool {
        let Some(kind) = self.actor(id).map(|a| a.kind) else {
            return false;
        };
        let mult = if kind == ActorKind::Player {
            self.modifiers().stamina_burn
        } else {
            1.0
        };
        self.actors
            .get_mut(&id)
            .is_some_and(|a| a.vitals.spend_stamina(amount, mult))
    }

    pub fn apply_hit(&mut self, id: ActorId, damage: f32, impact: f32) -> Option<HitOutcome> {
        let now = self.combat_time;
        let actor = self.actors.get_mut(&id)?;
        if !actor.vitals.alive() {
            return None;
        }
        actor.vitals.take_damage(damage);
        let counts = actor.kind != ActorKind::Player;
        let reaction = actor.stability.take_impact(impact, now, counts);
        Some(HitOutcome {
            reaction,
            dead: !actor.vitals.alive(),
        })
    }

    /// The player's own swing: a blunt blade does half damage, and every hit dulls it.
    pub fn player_strike(
        &mut self,
        target: ActorId,
        damage: f32,
        impact: f32,
    ) -> Option<HitOutcome> {
        let damage = if self.weapon_durability > 0.0 {
            damage
        } else {
            damage * 0.5
        };
        let outcome = self.apply_hit(target, damage, impact)?;
        self.weapon_durability = (self.weapon_durability - 1.0).max(0.0);
        Some(outcome)
    }

    pub fn revive(&mut self, id: ActorId) {
        if let Some(a) = self.actors.get_mut(&id) {
            let position = a.position;
            *a = Actor {
                position,
                ..Actor::new(a.kind)
            };
        }
    }

    pub fn consume(&mut self, id: ItemId) -> bool {
        let def = item(id);
        if (def.food <= 0.0 && def.drink <= 0.0) || !self.inventory.take(id, 1) {
            return false;
        }
        self.needs.food = (self.needs.food + def.food).min(NEED_MAX);
        self.needs.drink = (self.needs.drink + def.drink).min(NEED_MAX);
        true
    }

    pub fn pick_up(&mut self, pickup: u32, id: ItemId) -> bool {
        if self.taken.contains(&pickup) || !self.inventory.add(id, 1) {
            return false;
        }
        self.taken.insert(pickup);
        true
    }

    pub fn build_fire(&mut self) -> bool {
        if !self.inventory.take(ItemId::Firewood, FIRE_WOOD) {
            return false;
        }
        let out_at = self.clock.seconds + FIRE_HOURS * HOUR;
        self.fires.push(Fire {
            position: self.player_position(),
            out_at,
        });
        true
    }

    /// Robbed of the pouch, pack left where you fell, a quarter of health burnt (up to
    /// `DEFEAT_BURN_LIMIT`), six hours gone.
    pub fn defeat(&mut self) {
        let at = self.player_position();
        self.pass_time(6 * HOUR);
        self.inventory.rob_pouch();
        self.inventory.drop_pack(at);
        if let Some(p) = self.player_mut() {
            let h = &mut p.vitals.health;
            let room = h.max * DEFEAT_BURN_LIMIT - h.burnt;
            h.burn((h.max * DEFEAT_BURNS_HEALTH).min(room.max(0.0)));
            h.current = h.cap() * 0.5;
            p.vitals.stamina.fill();
            p.stability = Stability::default();
        }
    }

    pub(crate) fn pass_time(&mut self, game_seconds: u64) {
        let m = self.modifiers();
        self.clock.advance(game_seconds);
        self.needs
            .tick(game_seconds as f32, m.food_drain, m.drink_drain);
        let drain = m.health_drain_per_s * game_seconds as f32 / TIME_SCALE as f32;
        if drain > 0.0
            && let Some(p) = self.player_mut()
        {
            p.vitals.take_damage(drain);
        }
        let now = self.clock.seconds;
        self.fires.retain(|f| f.out_at > now);
    }

    /// `dt` is real seconds; the world clock runs `TIME_SCALE` faster.
    pub fn tick(&mut self, dt: f64) {
        self.combat_time += dt;
        self.clock_carry += dt * TIME_SCALE;
        let whole = self.clock_carry.floor();
        self.clock_carry -= whole;
        let regen = self.modifiers().stamina_regen;
        self.pass_time(whole as u64);
        for a in self.actors.values_mut() {
            let mult = if a.kind == ActorKind::Player {
                regen
            } else {
                1.0
            };
            a.vitals.tick(dt as f32, mult);
            a.stability.tick(dt as f32);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clock_keeps_fractional_seconds() {
        let mut sim = Sim::default();
        for _ in 0..30 {
            sim.tick(1.0 / 60.0);
        }
        assert_eq!(sim.clock.seconds, WorldClock::starting().seconds + 10);
    }

    #[test]
    fn dead_actors_take_no_hits() {
        let mut sim = Sim::default();
        let d = sim.spawn(ActorKind::Dummy);
        assert!(sim.apply_hit(d, 150.0, 0.0).unwrap().dead);
        assert!(sim.apply_hit(d, 1.0, 1.0).is_none());
        sim.revive(d);
        assert!(sim.apply_hit(d, 1.0, 1.0).is_some());
    }

    #[test]
    fn thirsty_player_burns_faster() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.needs.drink = 0.0;
        sim.spend_stamina(p, 10.0);
        assert!((sim.actor(p).unwrap().vitals.stamina.burnt - 0.9).abs() < 1e-5);
    }

    #[test]
    fn eating_and_drinking() {
        let mut sim = Sim {
            needs: Needs {
                food: 100.0,
                drink: 100.0,
                rest: 100.0,
            },
            ..Default::default()
        };
        assert!(sim.consume(ItemId::Water));
        assert!(sim.consume(ItemId::Ration));
        assert_eq!((sim.needs.food, sim.needs.drink), (450.0, 500.0));
        assert!(!sim.consume(ItemId::Firewood));
    }

    #[test]
    fn fire_warms_then_goes_out() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        let cold = sim.felt_c();
        assert!(sim.build_fire());
        assert_eq!(sim.felt_c(), cold + temperature::FIRE_WARMTH_C);
        sim.pass_time(FIRE_HOURS * HOUR);
        assert!(sim.fires.is_empty());
        assert!(sim.build_fire());
        assert!(!sim.build_fire(), "four firewood make two fires");
    }

    #[test]
    fn pickups_are_taken_once() {
        let mut sim = Sim::default();
        assert!(sim.pick_up(7, ItemId::Firewood));
        assert!(!sim.pick_up(7, ItemId::Firewood));
    }

    #[test]
    fn freezing_kills_slowly() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.clock = WorldClock { seconds: 27 * HOUR };
        sim.actor_mut(p).unwrap().position[1] = 12.0;
        assert_eq!(sim.thermal(), Thermal::Freezing);
        sim.pass_time(HOUR);
        let h = sim.actor(p).unwrap().vitals.health.current;
        assert!((h - 46.0).abs() < 0.01, "{h}");
    }

    #[test]
    fn defeat_robs_and_drops_the_pack() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.actor_mut(p).unwrap().position = [3.0, 0.0, 4.0];
        sim.defeat();
        assert_eq!(sim.inventory.pouch.weight(), 0.0);
        assert_eq!(sim.inventory.dropped_at(), Some([3.0, 0.0, 4.0]));
        let h = sim.actor(p).unwrap().vitals.health;
        assert_eq!((h.burnt, h.current), (25.0, 37.5));
    }

    #[test]
    fn repeated_defeats_leave_the_player_alive_and_hittable() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        for n in 1..=10 {
            assert!(sim.apply_hit(p, 999.0, 0.0).unwrap().dead);
            sim.defeat();
            let v = &sim.actor(p).unwrap().vitals;
            assert!(v.alive(), "defeat {n}: {:?}", v.health);
        }
        assert_eq!(sim.actor(p).unwrap().vitals.health.burnt, 75.0);
    }
}
