use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::attacks::{AttackId, attack};
use crate::clock::{HOUR, TIME_SCALE, WorldClock};
use crate::combat::{Defence, Guard, PARRY_IMPACT, Reaction, Stability};
use crate::food::{Effect, WARMED_C};
use crate::inventory::{Container, Inventory, ItemId, LootBag, PICKUP_RANGE, distance};
use crate::modifiers::{self, Modifiers};
use crate::needs::Needs;
use crate::quest::{Event, Journal, QuestBook, QuestError};
use crate::rest::Shelter;
use crate::rng::Rng;
use crate::temperature::{self, Thermal, WARMTH_MAX};
use crate::vitals::Vitals;

pub type ActorId = u32;

const FIRE_HOURS: u64 = 8;
const FIRE_WOOD: u32 = 2;
pub const WEAPON_MAX: f32 = 100.0;
/// With no warmth left, the cold burns this much stamina cap per game hour, up to the limit.
const CHILL_BURN_PER_HOUR: f32 = 10.0;
const CHILL_BURN_LIMIT: f32 = 0.5;
/// Someone always comes to after a defeat at least this warm.
const DEFEAT_WARMTH: f32 = 50.0;
const WAIT_STEP_S: u64 = 60;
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
    /// Not saved: a fight never spans a load.
    #[serde(skip)]
    pub guard: Guard,
    pub position: [f32; 3],
}

impl Actor {
    fn new(kind: ActorKind) -> Self {
        let vitals = match kind {
            ActorKind::Player => Vitals::new(100.0, 100.0, 0.0),
            ActorKind::Dummy => Vitals::new(100.0, 0.0, 0.0),
            ActorKind::Bandit => Vitals::new(110.0, 100.0, 0.0),
        };
        Self {
            kind,
            vitals,
            stability: Stability::default(),
            guard: Guard::default(),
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
    /// Bags of loose items on the ground, keyed by an id from the same counter as actors.
    pub loot: BTreeMap<u32, LootBag>,
    /// Food buffs and sickness, each until a clock second.
    pub effects: BTreeMap<Effect, u64>,
    pub weapon_durability: f32,
    /// The player's body warmth, 0 to `WARMTH_MAX`.
    pub warmth: f32,
    /// Where the laid-out bedroll is.
    pub bedroll: Option<[f32; 3]>,
    /// Only set while a sleeping hour passes.
    pub(crate) lying_in: Option<Shelter>,
    /// Quest progress, world flags and coin.
    pub journal: Journal,
    /// Loaded quest definitions; not saved.
    pub quest_book: QuestBook,
    /// What did not fit between saved progress and the loaded quests; not saved.
    pub quest_warnings: Vec<String>,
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
            loot: BTreeMap::new(),
            effects: BTreeMap::new(),
            weapon_durability: WEAPON_MAX,
            warmth: WARMTH_MAX,
            bedroll: None,
            lying_in: None,
            journal: Journal::default(),
            quest_book: QuestBook::default(),
            quest_warnings: Vec::new(),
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

    /// Degrees the warmest lit fire adds where the player stands. Fires do not stack.
    pub fn fire_heat(&self) -> f32 {
        let p = self.player_position();
        self.fires
            .iter()
            .filter(|f| f.out_at > self.clock.seconds)
            .map(|f| temperature::fire_heat(distance(f.position, p)))
            .fold(0.0, f32::max)
    }

    pub fn near_fire(&self) -> bool {
        self.fire_heat() > 0.0
    }

    pub fn ambient_c(&self) -> f32 {
        temperature::ambient(&self.clock, self.player_position()[1])
    }

    pub fn felt_c(&self) -> f32 {
        let felt = temperature::felt(self.ambient_c(), self.fire_heat());
        let felt = self.lying_in.map_or(felt, |s| s.felt(felt));
        if self.effects.contains_key(&Effect::Warmed) {
            // A warm meal takes the chill off; it never makes anyone too hot.
            (felt + WARMED_C).min(felt.max(temperature::HOT_C))
        } else {
            felt
        }
    }

    pub fn thermal(&self) -> Thermal {
        temperature::thermal(self.felt_c())
    }

    pub fn modifiers(&self) -> Modifiers {
        let mut m = modifiers::player(&self.needs, self.thermal(), &self.inventory);
        for &effect in self.effects.keys() {
            modifiers::apply(&mut m, effect);
        }
        m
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
        let dead = !actor.vitals.alive();
        if dead {
            self.drop_loot(id);
            self.count_kill(id);
        }
        Some(HitOutcome { reaction, dead })
    }

    /// Called once, as an actor dies.
    fn drop_loot(&mut self, id: ActorId) {
        if let Some(a) = self.actors.get(&id)
            && a.kind == ActorKind::Bandit
        {
            let bag = LootBag::bandit(a.position);
            self.add_bag(bag);
        }
    }

    fn add_bag(&mut self, bag: LootBag) {
        self.loot.insert(self.next_id, bag);
        self.next_id += 1;
    }

    /// Takes everything the player can carry from a bag within reach and returns what was taken.
    /// An emptied bag is removed.
    pub fn loot_bag(&mut self, bag: u32) -> Vec<(ItemId, u32)> {
        let from = self.player_position();
        let Some(b) = self.loot.get_mut(&bag) else {
            return Vec::new();
        };
        if distance(b.position, from) > PICKUP_RANGE {
            return Vec::new();
        }
        let mut taken = Container::default();
        for (id, _) in b.contents.items.clone() {
            for made in b.contents.units(id) {
                if !self.inventory.add_at(id, 1, made) {
                    break;
                }
                b.contents.take_unit(id, made);
                taken.add(id, 1);
            }
        }
        if b.contents.items.is_empty() {
            self.loot.remove(&bag);
        }
        taken.items.into_iter().collect()
    }

    /// Throws `n` of an item on the ground, into a bag already at the player's feet if any.
    pub fn drop_item(&mut self, from_pack: bool, id: ItemId, n: u32) -> bool {
        if n == 0 {
            return false;
        }
        let Some(made) = self.inventory.remove_from(from_pack, id, n) else {
            return false;
        };
        let at = self.player_position();
        match self
            .loot
            .values_mut()
            .find(|b| distance(b.position, at) <= PICKUP_RANGE)
        {
            Some(b) => made.into_iter().for_each(|m| b.contents.add_made(id, m)),
            None => {
                let mut contents = Container::default();
                made.into_iter().for_each(|m| contents.add_made(id, m));
                self.add_bag(LootBag {
                    position: at,
                    contents,
                });
            }
        }
        true
    }

    /// Every death in the sim counts toward kill objectives, so scenes must not report it again.
    fn count_kill(&mut self, id: ActorId) {
        let name = match self.actor(id).map(|a| a.kind) {
            Some(ActorKind::Bandit) => "bandit",
            Some(ActorKind::Dummy) => "dummy",
            Some(ActorKind::Player) | None => return,
        };
        self.report_event(Event::Kill(name, 1));
    }

    pub fn load_quests(&mut self, json: &str) -> Result<(), QuestError> {
        self.quest_book.load(json)
    }

    /// Pays for an attack. False means too winded to start it.
    pub fn begin_attack(&mut self, attacker: ActorId, id: AttackId) -> bool {
        self.spend_stamina(attacker, attack(id).stamina)
    }

    /// One attack landing on one target. `defence` is the target's guard if it is up and facing
    /// the blow. Only the player parries. The player's blade dulls with every contact, and a
    /// blunt one does half damage.
    pub fn strike(
        &mut self,
        attacker: ActorId,
        id: AttackId,
        target: ActorId,
        defence: Option<Defence>,
    ) -> Option<HitOutcome> {
        let def = attack(id);
        let target_kind = self.actor(target).filter(|a| a.vitals.alive())?.kind;
        let mut damage = def.damage;
        if self.actor(attacker)?.kind == ActorKind::Player {
            if self.weapon_durability <= 0.0 {
                damage *= 0.5;
            }
            self.weapon_durability = (self.weapon_durability - 1.0).max(0.0);
        }
        let Some(defence) = defence else {
            return self.apply_hit(target, damage, def.impact);
        };
        let reaction = if target_kind == ActorKind::Player && defence.parries() {
            match self.apply_hit(attacker, 0.0, PARRY_IMPACT)?.reaction {
                Reaction::Knockdown => Reaction::ParryKnockdown,
                _ => Reaction::Parry,
            }
        } else {
            let target = self.actor_mut(target)?;
            let reaction = target.guard.soak(def.impact);
            if reaction == Reaction::GuardBreak {
                target.vitals.take_damage(damage);
            }
            reaction
        };
        let dead = !self.actor(target)?.vitals.alive();
        // A broken guard hurts without going through `apply_hit`; a parry's attacker takes none.
        if dead && reaction == Reaction::GuardBreak {
            self.drop_loot(target);
            self.count_kill(target);
        }
        Some(HitOutcome { reaction, dead })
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
        self.eat(id).is_some()
    }

    pub fn pick_up(&mut self, pickup: u32, id: ItemId) -> bool {
        if self.taken.contains(&pickup) || !self.inventory.add_at(id, 1, self.clock.seconds) {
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
            p.guard = Guard::default();
        }
        self.warmth = self.warmth.max(DEFEAT_WARMTH);
    }

    /// Lets the world run on with the player standing still, in steps short enough that the
    /// temperature follows the clock.
    pub fn wait(&mut self, game_seconds: u64) {
        let mut left = game_seconds;
        while left > 0 {
            let step = left.min(WAIT_STEP_S);
            self.pass_time(step);
            left -= step;
        }
    }

    pub(crate) fn pass_time(&mut self, game_seconds: u64) {
        let m = self.modifiers();
        let (thermal, heat) = (self.thermal(), self.fire_heat());
        self.warmth = temperature::warm(self.warmth, thermal, heat, game_seconds as f32);
        let chilled = self.warmth <= 0.0 && matches!(thermal, Thermal::Cold | Thermal::Freezing);
        self.clock.advance(game_seconds);
        self.needs
            .tick(game_seconds as f32, m.food_drain, m.drink_drain);
        let drain = m.health_drain_per_s * game_seconds as f32 / TIME_SCALE as f32;
        if drain > 0.0
            && let Some(p) = self.player_mut()
        {
            p.vitals.take_damage(drain);
        }
        if chilled && let Some(p) = self.player_mut() {
            let s = &mut p.vitals.stamina;
            let room = s.max * CHILL_BURN_LIMIT - s.burnt;
            let burn = CHILL_BURN_PER_HOUR * game_seconds as f32 / HOUR as f32;
            s.burn(burn.min(room.max(0.0)));
        }
        let now = self.clock.seconds;
        self.fires.retain(|f| f.out_at > now);
        self.effects.retain(|_, until| *until > now);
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
            a.guard.tick(dt as f32);
        }
        self.update_quests();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::temperature::FIRE_RANGE;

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

    fn duel() -> (Sim, ActorId, ActorId) {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        let b = sim.spawn(ActorKind::Bandit);
        (sim, p, b)
    }

    const FRESH: Option<Defence> = Some(Defence {
        held_s: 0.1,
        rested_s: 9.0,
    });
    const HELD: Option<Defence> = Some(Defence {
        held_s: 1.0,
        rested_s: 9.0,
    });

    #[test]
    fn open_blocked_and_parried_swings_differ() {
        let reaction = |defence| {
            let (mut sim, p, b) = duel();
            let o = sim.strike(b, AttackId::BanditSwing, p, defence).unwrap();
            let hp = sim.actor(p).unwrap().vitals.health.current;
            (o.reaction, hp, sim.actor(b).unwrap().stability.value)
        };
        assert_eq!(reaction(None), (Reaction::Flinch, 80.0, 100.0));
        assert_eq!(reaction(HELD), (Reaction::Block, 100.0, 100.0));
        assert_eq!(reaction(FRESH), (Reaction::Parry, 100.0, 40.0));
    }

    #[test]
    fn overhead_breaks_a_held_guard_but_can_be_parried() {
        let (mut sim, p, b) = duel();
        let mut hit = |d| sim.strike(b, AttackId::BanditOverhead, p, d).unwrap();
        assert_eq!(hit(HELD).reaction, Reaction::GuardBreak);
        assert_eq!(hit(HELD).reaction, Reaction::GuardBreak, "still broken");
        assert_eq!(hit(FRESH).reaction, Reaction::Parry);
        assert_eq!(hit(FRESH).reaction, Reaction::ParryKnockdown);
        let hp = sim.actor(p).unwrap().vitals.health.current;
        assert_eq!(hp, 100.0 - 2.0 * 32.0, "breaks go through, parries do not");
    }

    #[test]
    fn bandits_block_but_never_parry() {
        let (mut sim, p, b) = duel();
        let o = sim.strike(p, AttackId::PlayerSwing, b, FRESH).unwrap();
        assert_eq!(o.reaction, Reaction::Block);
        assert_eq!(sim.actor(p).unwrap().stability.value, 100.0);
        assert_eq!(sim.weapon_durability, WEAPON_MAX - 1.0);
    }

    #[test]
    fn a_blunt_blade_does_half_damage() {
        let (mut sim, p, b) = duel();
        sim.weapon_durability = 0.0;
        let before = sim.actor(b).unwrap().vitals.health.current;
        sim.strike(p, AttackId::PlayerSwing, b, None).unwrap();
        let after = sim.actor(b).unwrap().vitals.health.current;
        assert_eq!(before - after, attack(AttackId::PlayerSwing).damage * 0.5);
    }

    #[test]
    fn strikes_on_the_dead_do_nothing() {
        let (mut sim, p, b) = duel();
        sim.apply_hit(b, 999.0, 0.0);
        assert!(sim.strike(p, AttackId::PlayerSwing, b, None).is_none());
        assert_eq!(sim.weapon_durability, WEAPON_MAX);
    }

    #[test]
    fn an_attack_costs_its_stamina() {
        let (mut sim, p, _) = duel();
        assert!(sim.begin_attack(p, AttackId::PlayerSwing));
        assert_eq!(sim.actor(p).unwrap().vitals.stamina.current, 88.0);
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
    fn a_fire_warms_by_distance() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        let cold = sim.felt_c();
        assert!(sim.build_fire());
        sim.actor_mut(p).unwrap().position[0] = 3.0;
        assert_eq!(sim.felt_c(), cold + temperature::FIRE_WARMTH_C * 0.5);
        sim.actor_mut(p).unwrap().position[0] = FIRE_RANGE + 0.1;
        assert_eq!(sim.felt_c(), cold);
    }

    #[test]
    fn a_night_in_the_open_chills_and_a_fire_restores() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.actor_mut(p).unwrap().position[1] = 1.0;
        sim.wait(3 * HOUR);
        assert_eq!((sim.clock.hour(), sim.warmth), (12, WARMTH_MAX));
        sim.wait(15 * HOUR);
        assert_eq!((sim.clock.hour(), sim.thermal()), (3, Thermal::Cold));
        let night = sim.warmth;
        assert!(night < 40.0, "{night}");
        assert!(sim.build_fire());
        assert_eq!(sim.thermal(), Thermal::Comfortable);
        sim.wait(HOUR);
        assert_eq!(sim.warmth, WARMTH_MAX);
    }

    #[test]
    fn spent_warmth_burns_stamina_but_only_so_far() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.clock = WorldClock { seconds: 27 * HOUR };
        sim.actor_mut(p).unwrap().position[1] = 1.0;
        assert_eq!(sim.thermal(), Thermal::Cold);
        let burnt = |sim: &Sim| sim.actor(p).unwrap().vitals.stamina.burnt;
        sim.pass_time(60);
        assert_eq!(burnt(&sim), 0.0, "warmth is a buffer");
        sim.warmth = 0.0;
        sim.pass_time(HOUR / 2);
        assert_eq!(burnt(&sim), 5.0);
        for _ in 0..20 {
            sim.clock = WorldClock { seconds: 27 * HOUR };
            sim.pass_time(HOUR);
        }
        assert_eq!(burnt(&sim), 50.0);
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

    #[test]
    fn a_dead_bandit_leaves_loot_that_weighs_something() {
        let (mut sim, p, b) = duel();
        sim.actor_mut(b).unwrap().position = [1.0, 0.0, 0.0];
        sim.apply_hit(b, 999.0, 0.0);
        assert_eq!(sim.loot.len(), 1);
        let bag = *sim.loot.keys().next().unwrap();
        sim.actor_mut(p).unwrap().position = [9.0, 0.0, 0.0];
        assert!(sim.loot_bag(bag).is_empty(), "out of reach");
        sim.actor_mut(p).unwrap().position = [0.0; 3];
        let before = sim.inventory.weight();
        let taken = sim.loot_bag(bag);
        assert_eq!(
            taken,
            [(ItemId::Ration, 2), (ItemId::Water, 1), (ItemId::Herbs, 2)]
        );
        assert!((sim.inventory.weight() - before - 2.2).abs() < 1e-4);
        assert!(sim.loot.is_empty());
    }

    #[test]
    fn a_full_player_leaves_the_rest_in_the_bag() {
        let (mut sim, _, b) = duel();
        sim.inventory.drop_pack([0.0; 3]);
        sim.apply_hit(b, 999.0, 0.0);
        let bag = *sim.loot.keys().next().unwrap();
        while sim.inventory.add(ItemId::Water, 1) {}
        assert!(sim.loot_bag(bag).is_empty());
        assert_eq!(sim.loot[&bag], LootBag::bandit([0.0; 3]));
    }

    #[test]
    fn a_guard_broken_to_death_leaves_loot_too() {
        let (mut sim, p, b) = duel();
        sim.actor_mut(b).unwrap().vitals.health.current = 1.0;
        sim.actor_mut(b).unwrap().guard.value = 0.0;
        let o = sim.strike(p, AttackId::PlayerSwing, b, HELD).unwrap();
        assert_eq!((o.reaction, o.dead), (Reaction::GuardBreak, true));
        assert_eq!(sim.loot.len(), 1);
    }

    #[test]
    fn thrown_items_share_a_bag_and_can_be_taken_back() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        assert!(sim.drop_item(true, ItemId::Firewood, 2));
        assert!(sim.drop_item(false, ItemId::Ration, 1));
        assert!(
            !sim.drop_item(false, ItemId::Firewood, 1),
            "none in the pouch"
        );
        assert_eq!(sim.loot.len(), 1);
        let bag = *sim.loot.keys().next().unwrap();
        assert_eq!(sim.loot_bag(bag).len(), 2);
        assert_eq!(sim.inventory.count(ItemId::Firewood), 4);
    }

    #[test]
    fn herbs_heal() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.inventory.add(ItemId::Herbs, 1);
        sim.apply_hit(p, 30.0, 0.0);
        assert!(sim.consume(ItemId::Herbs));
        assert_eq!(sim.actor(p).unwrap().vitals.health.current, 82.0);
    }
}
