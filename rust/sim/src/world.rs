use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::attacks::{AttackId, attack};
use crate::character::{PlayerCharacter, PlayerLook};
use crate::clock::{HOUR, TIME_SCALE, WorldClock};
use crate::combat::{Defence, Guard, PARRY_IMPACT, Reaction, Stability};
use crate::food::{Effect, WARMED_C};
use crate::inventory::{Container, ItemId, LootBag, PICKUP_RANGE, distance};
use crate::loot;
use crate::modifiers::{self, Modifiers};
use crate::party::RestOffer;
use crate::quest::{Event, Journal, QuestBook, QuestError};
use crate::rest::Shelter;
use crate::rng::Rng;
use crate::temperature::{self, Thermal};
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
    /// The `data/loot.ron` table this kind drops from. A new enemy or NPC has to answer here.
    pub fn loot_table(self) -> Option<&'static str> {
        match self {
            Self::Bandit => Some("bandit"),
            // You are robbed rather than looted, and a practice dummy carries nothing.
            Self::Player | Self::Dummy => None,
        }
    }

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
    pub actors: BTreeMap<ActorId, Actor>,
    /// Per-player state; index 0 is P1.
    pub players: Vec<PlayerCharacter>,
    pub fires: Vec<Fire>,
    /// World pickups already collected, so they stay gone across saves.
    pub taken: BTreeSet<u32>,
    /// Bags of loose items on the ground, keyed by an id from the same counter as actors.
    pub loot: BTreeMap<u32, LootBag>,
    /// Quest progress, world flags and coin.
    pub journal: Journal,
    /// Loaded quest definitions; not saved.
    pub quest_book: QuestBook,
    /// What did not fit between saved progress and the loaded quests; not saved.
    pub quest_warnings: Vec<String>,
    /// A rest waiting on the other player's word; not saved.
    pub(crate) rest_offer: Option<RestOffer>,
    pub(crate) rng: Rng,
    pub(crate) next_id: ActorId,
    pub(crate) combat_time: f64,
    pub(crate) clock_carry: f64,
}

impl Default for Sim {
    fn default() -> Self {
        Self {
            clock: WorldClock::starting(),
            actors: BTreeMap::new(),
            players: vec![PlayerCharacter::new(0, PlayerLook::default(), "Player 1")],
            fires: Vec::new(),
            taken: BTreeSet::new(),
            loot: BTreeMap::new(),
            journal: Journal::default(),
            quest_book: QuestBook::default(),
            quest_warnings: Vec::new(),
            rest_offer: None,
            rng: Rng::default(),
            next_id: 1,
            combat_time: 0.0,
            clock_carry: 0.0,
        }
    }
}

impl Sim {
    /// For a new game, which would otherwise repeat the last one's ambushes. Tests keep the
    /// default, and a load brings back the saved dice.
    pub fn seed_rng(&mut self, seed: u64) {
        self.rng = Rng(seed);
    }

    /// Takes an actor out of the world for good, so that it is not saved either.
    pub fn despawn(&mut self, id: ActorId) {
        self.actors.remove(&id);
    }

    pub fn spawn(&mut self, kind: ActorKind) -> ActorId {
        let id = self.insert_actor(kind);
        // The first player actor is P1's.
        if kind == ActorKind::Player && !self.actors.contains_key(&self.players[0].actor) {
            self.players[0].actor = id;
        }
        id
    }

    pub(crate) fn insert_actor(&mut self, kind: ActorKind) -> ActorId {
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

    /// Degrees the warmest lit fire adds at `p`. Fires do not stack.
    fn fire_heat_at(&self, p: [f32; 3]) -> f32 {
        self.fires
            .iter()
            .filter(|f| f.out_at > self.clock.seconds)
            .map(|f| temperature::fire_heat(distance(f.position, p)))
            .fold(0.0, f32::max)
    }

    pub(crate) fn heat_of(&self, c: &PlayerCharacter) -> f32 {
        self.fire_heat_at(self.character_position(c.actor))
    }

    fn ambient_of(&self, c: &PlayerCharacter) -> f32 {
        temperature::ambient(&self.clock, self.character_position(c.actor)[1])
    }

    fn felt_of(&self, c: &PlayerCharacter) -> f32 {
        self.felt_under(c, c.lying_in)
    }

    fn felt_under(&self, c: &PlayerCharacter, cover: Option<Shelter>) -> f32 {
        let felt = temperature::felt(self.ambient_of(c), self.heat_of(c));
        let felt = cover.map_or(felt, |s| s.felt(felt));
        if c.effects.contains_key(&Effect::Warmed) {
            // A warm meal takes the chill off; it never makes anyone too hot.
            (felt + WARMED_C).min(felt.max(temperature::HOT_C))
        } else {
            felt
        }
    }

    pub(crate) fn thermal_of(&self, c: &PlayerCharacter) -> Thermal {
        temperature::thermal(self.felt_of(c))
    }

    /// What P1 lying down here would feel, under the bed or bedroll in reach.
    pub fn sleep_thermal(&self) -> Thermal {
        temperature::thermal(self.felt_under(&self.players[0], Some(self.shelter())))
    }

    /// `sleep_thermal` for any player.
    pub fn sleep_thermal_for(&self, actor: ActorId) -> Option<Thermal> {
        let c = self.character(actor)?;
        Some(temperature::thermal(
            self.felt_under(c, self.shelter_for(actor)),
        ))
    }

    fn modifiers_of(&self, c: &PlayerCharacter) -> Modifiers {
        let mut m = modifiers::player(&c.needs, self.thermal_of(c), &c.inventory);
        for &effect in c.effects.keys() {
            modifiers::apply(&mut m, effect);
        }
        m
    }

    pub fn fire_heat(&self) -> f32 {
        self.heat_of(&self.players[0])
    }

    pub fn near_fire(&self) -> bool {
        self.near_fire_for(self.players[0].actor)
    }

    pub fn near_fire_for(&self, actor: ActorId) -> bool {
        self.character(actor).is_some_and(|c| self.heat_of(c) > 0.0)
    }

    pub fn ambient_c(&self) -> f32 {
        self.ambient_of(&self.players[0])
    }

    pub fn ambient_c_for(&self, actor: ActorId) -> Option<f32> {
        self.character(actor).map(|c| self.ambient_of(c))
    }

    pub fn felt_c(&self) -> f32 {
        self.felt_of(&self.players[0])
    }

    pub fn felt_c_for(&self, actor: ActorId) -> Option<f32> {
        self.character(actor).map(|c| self.felt_of(c))
    }

    pub fn thermal(&self) -> Thermal {
        self.thermal_of(&self.players[0])
    }

    pub fn thermal_for(&self, actor: ActorId) -> Option<Thermal> {
        self.character(actor).map(|c| self.thermal_of(c))
    }

    pub fn modifiers(&self) -> Modifiers {
        self.modifiers_of(&self.players[0])
    }

    pub fn modifiers_for(&self, actor: ActorId) -> Option<Modifiers> {
        self.character(actor).map(|c| self.modifiers_of(c))
    }

    pub fn spend_stamina(&mut self, id: ActorId, amount: f32) -> bool {
        let mult = self.burn_multiplier(id);
        self.actors
            .get_mut(&id)
            .is_some_and(|a| a.vitals.spend_stamina(amount, mult))
    }

    /// One step of sprinting; false means walk, because stamina ran out and has not come back.
    pub fn sprint(&mut self, id: ActorId, amount: f32) -> bool {
        let mult = self.burn_multiplier(id);
        self.actors
            .get_mut(&id)
            .is_some_and(|a| a.vitals.sprint(amount, mult))
    }

    fn burn_multiplier(&self, id: ActorId) -> f32 {
        if self.actor(id).is_some_and(|a| a.kind == ActorKind::Player) {
            let c = self.character(id).unwrap_or(&self.players[0]);
            self.modifiers_of(c).stamina_burn
        } else {
            1.0
        }
    }

    pub fn apply_hit(&mut self, id: ActorId, damage: f32, impact: f32) -> Option<HitOutcome> {
        self.apply_hit_by(self.players[0].actor, id, damage, impact)
    }

    /// `attacker` gets the first claim on what a kill wins for a quest.
    fn apply_hit_by(
        &mut self,
        attacker: ActorId,
        id: ActorId,
        damage: f32,
        impact: f32,
    ) -> Option<HitOutcome> {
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
            self.count_kill(id, attacker);
        }
        Some(HitOutcome { reaction, dead })
    }

    /// Called once, as an actor dies.
    fn drop_loot(&mut self, id: ActorId) {
        let Some(a) = self.actors.get(&id) else {
            return;
        };
        if let Some(t) = a.kind.loot_table().and_then(loot::table) {
            let position = a.position;
            // Drawn from the saved generator, so a reload cannot reroll the same death.
            let (contents, coin) = t.roll(self.rng.next_u64(), self.clock.seconds);
            self.add_bag(LootBag {
                position,
                contents,
                coin,
            });
        }
    }

    fn add_bag(&mut self, bag: LootBag) {
        self.loot.insert(self.next_id, bag);
        self.next_id += 1;
    }

    /// Takes everything the player can carry from a bag within reach and returns what was taken.
    /// An emptied bag is removed.
    pub fn loot_bag(&mut self, bag: u32) -> Vec<(ItemId, u32)> {
        self.loot_bag_for(self.players[0].actor, bag)
    }

    pub fn loot_bag_for(&mut self, actor: ActorId, bag: u32) -> Vec<(ItemId, u32)> {
        let Some(i) = self.index_of(actor) else {
            return Vec::new();
        };
        let from = self.character_position(actor);
        let Some(b) = self.loot.get_mut(&bag) else {
            return Vec::new();
        };
        if distance(b.position, from) > PICKUP_RANGE {
            return Vec::new();
        }
        let mut taken = Container::default();
        for (id, _) in b.contents.items.clone() {
            for made in b.contents.units(id) {
                if !self.players[i].inventory.add_at(id, 1, made) {
                    break;
                }
                b.contents.take_unit(id, made);
                taken.add(id, 1);
            }
        }
        // Coin weighs nothing and goes to the shared purse.
        self.journal.coin = self
            .journal
            .coin
            .saturating_add(std::mem::take(&mut b.coin));
        if b.is_empty() {
            self.loot.remove(&bag);
        }
        taken.items.into_iter().collect()
    }

    /// Throws `n` of an item on the ground, into a bag already at the player's feet if any.
    pub fn drop_item(&mut self, from_pack: bool, id: ItemId, n: u32) -> bool {
        self.drop_item_for(self.players[0].actor, from_pack, id, n)
    }

    pub fn drop_item_for(&mut self, actor: ActorId, from_pack: bool, id: ItemId, n: u32) -> bool {
        let Some(i) = self.index_of(actor) else {
            return false;
        };
        if n == 0 {
            return false;
        }
        let Some(made) = self.players[i].inventory.remove_from(from_pack, id, n) else {
            return false;
        };
        let at = self.character_position(actor);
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
                    coin: 0,
                });
            }
        }
        true
    }

    /// Every death in the sim counts toward kill objectives, so scenes must not report it again.
    fn count_kill(&mut self, id: ActorId, by: ActorId) {
        let name = match self.actor(id).map(|a| a.kind) {
            Some(ActorKind::Bandit) => "bandit",
            Some(ActorKind::Dummy) => "dummy",
            Some(ActorKind::Player) | None => return,
        };
        self.report_event_by(by, Event::Kill(name, 1));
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
            let i = self.index_of(attacker).unwrap_or(0);
            let blade = &mut self.players[i].weapon_durability;
            if *blade <= 0.0 {
                damage *= 0.5;
            }
            *blade = (*blade - 1.0).max(0.0);
        }
        let Some(defence) = defence else {
            return self.apply_hit_by(attacker, target, damage, def.impact);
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
            self.count_kill(target, attacker);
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
        self.pick_up_for(self.players[0].actor, pickup, id)
    }

    /// World pickups are shared: once one player has it, it is gone for both.
    pub fn pick_up_for(&mut self, actor: ActorId, pickup: u32, id: ItemId) -> bool {
        let Some(i) = self.index_of(actor) else {
            return false;
        };
        let now = self.clock.seconds;
        if self.taken.contains(&pickup) || !self.players[i].inventory.add_at(id, 1, now) {
            return false;
        }
        self.taken.insert(pickup);
        true
    }

    /// Every one of an item the party still has a claim on: carried, in a dropped pack, or
    /// lying in a bag. A partner's counts, as they can put it down for the other, but not while
    /// they are away.
    pub fn owned(&self, id: ItemId) -> u32 {
        let carried: u32 = self
            .players
            .iter()
            .filter(|c| c.joined)
            .map(|c| {
                let pack = c.inventory.pack.as_ref();
                c.inventory.pouch.count(id) + pack.map_or(0, |p| p.contents.count(id))
            })
            .sum();
        let bags: u32 = self.loot.values().map(|b| b.contents.count(id)).sum();
        carried + bags
    }

    /// Puts a collected world pickup back where it lay.
    pub fn restore_pickup(&mut self, pickup: u32) {
        self.taken.remove(&pickup);
    }

    pub fn build_fire(&mut self) -> bool {
        self.build_fire_for(self.players[0].actor)
    }

    pub fn build_fire_for(&mut self, actor: ActorId) -> bool {
        let Some(i) = self.index_of(actor) else {
            return false;
        };
        if !self.players[i].inventory.take(ItemId::Firewood, FIRE_WOOD) {
            return false;
        }
        let out_at = self.clock.seconds + FIRE_HOURS * HOUR;
        self.fires.push(Fire {
            position: self.character_position(actor),
            out_at,
        });
        true
    }

    pub fn drop_pack(&mut self) -> bool {
        self.drop_pack_for(self.players[0].actor)
    }

    pub fn drop_pack_for(&mut self, actor: ActorId) -> bool {
        let at = self.character_position(actor);
        self.character_mut(actor)
            .is_some_and(|c| c.inventory.drop_pack(at))
    }

    pub fn pick_up_pack(&mut self) -> bool {
        self.pick_up_pack_for(self.players[0].actor)
    }

    /// Only ever this player's own pack.
    pub fn pick_up_pack_for(&mut self, actor: ActorId) -> bool {
        let at = self.character_position(actor);
        self.character_mut(actor)
            .is_some_and(|c| c.inventory.pick_up_pack(at))
    }

    pub fn defeat(&mut self) {
        self.defeat_for(self.players[0].actor);
    }

    /// Robbed of the pouch, pack left where you fell, a quarter of health burnt (up to
    /// `DEFEAT_BURN_LIMIT`), six hours gone. While a partner is still standing no time passes: the
    /// clock is shared, and they would live through those hours without having played them.
    pub fn defeat_for(&mut self, actor: ActorId) -> bool {
        let Some(i) = self.index_of(actor) else {
            return false;
        };
        let at = self.character_position(actor);
        if self.standing().all(|other| other == i) {
            // The chill is charged on the temperature when the blow fell, and nobody blacked
            // out can act on it, so the lost hours burn no stamina. Nobody else is standing.
            let burnt: Vec<(ActorId, f32)> = self
                .players
                .iter()
                .filter_map(|c| Some((c.actor, self.actors.get(&c.actor)?.vitals.stamina.burnt)))
                .collect();
            self.pass_time(6 * HOUR);
            for (id, burnt) in burnt {
                if let Some(a) = self.actors.get_mut(&id) {
                    a.vitals.stamina.burnt = burnt;
                }
            }
        }
        let c = &mut self.players[i];
        c.downed = None;
        c.inventory.rob_pouch();
        c.inventory.drop_pack(at);
        c.warmth = c.warmth.max(DEFEAT_WARMTH);
        if let Some(p) = self.actors.get_mut(&actor) {
            let h = &mut p.vitals.health;
            let room = h.max * DEFEAT_BURN_LIMIT - h.burnt;
            h.burn((h.max * DEFEAT_BURNS_HEALTH).min(room.max(0.0)));
            h.current = h.cap() * 0.5;
            p.vitals.stamina.fill();
            p.stability = Stability::default();
            p.guard = Guard::default();
        }
        true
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
        // Everyone's conditions are read before the clock moves.
        let before: Vec<_> = self
            .players
            .iter()
            .enumerate()
            .filter(|(_, c)| c.joined)
            .map(|(i, c)| (i, self.modifiers_of(c), self.thermal_of(c), self.heat_of(c)))
            .collect();
        self.clock.advance(game_seconds);
        let now = self.clock.seconds;
        for (i, m, thermal, heat) in before {
            let c = &mut self.players[i];
            c.warmth = temperature::warm(c.warmth, thermal, heat, game_seconds as f32);
            let chilled = c.warmth <= 0.0 && matches!(thermal, Thermal::Cold | Thermal::Freezing);
            c.needs
                .tick(game_seconds as f32, m.food_drain, m.drink_drain);
            c.effects.retain(|_, until| *until > now);
            let Some(p) = self.actors.get_mut(&c.actor) else {
                continue;
            };
            let drain = m.health_drain_per_s * game_seconds as f32 / TIME_SCALE as f32;
            if drain > 0.0 {
                p.vitals.take_damage(drain);
            }
            if chilled {
                let s = &mut p.vitals.stamina;
                let room = s.max * CHILL_BURN_LIMIT - s.burnt;
                let burn = CHILL_BURN_PER_HOUR * game_seconds as f32 / HOUR as f32;
                s.burn(burn.min(room.max(0.0)));
            }
        }
        self.fires.retain(|f| f.out_at > now);
    }

    /// `dt` is real seconds; the world clock runs `TIME_SCALE` faster.
    pub fn tick(&mut self, dt: f64) {
        self.combat_time += dt;
        self.clock_carry += dt * TIME_SCALE;
        let whole = self.clock_carry.floor();
        self.clock_carry -= whole;
        let p1_regen = self.modifiers().stamina_regen;
        let regen: BTreeMap<ActorId, f32> = self
            .players
            .iter()
            .map(|c| (c.actor, self.modifiers_of(c).stamina_regen))
            .collect();
        self.pass_time(whole as u64);
        self.bleed(dt as f32);
        for (id, a) in &mut self.actors {
            let mult = if a.kind == ActorKind::Player {
                regen.get(id).copied().unwrap_or(p1_regen)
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
    use crate::inventory::Inventory;
    use crate::needs::Needs;
    use crate::temperature::FIRE_RANGE;
    use crate::temperature::WARMTH_MAX;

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
    fn each_player_has_their_own_sleeping_warmth() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        let second = sim.add_player("Elia");
        sim.actors.get_mut(&second).unwrap().position = crate::rest::INN_BED;
        assert_eq!(
            sim.sleep_thermal_for(sim.players[0].actor),
            Some(sim.sleep_thermal())
        );
        assert_eq!(
            sim.sleep_thermal_for(second),
            Some(temperature::thermal(sim.felt_under(
                sim.character(second).unwrap(),
                Some(Shelter::Bed)
            )))
        );
        let nobody = sim.spawn(ActorKind::Bandit);
        assert_eq!(sim.sleep_thermal_for(nobody), None);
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
        let mut sim = Sim::default();
        sim.players[0].needs = Needs {
            food: 100.0,
            drink: 100.0,
            rest: 100.0,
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
    fn owned_counts_a_dropped_pack_and_bags() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        sim.inventory = Inventory::starting();
        assert!(sim.drop_item(true, ItemId::Firewood, 1));
        assert!(sim.inventory.drop_pack([50.0, 0.0, 0.0]));
        assert_eq!(sim.inventory.count(ItemId::Firewood), 0);
        assert_eq!(sim.owned(ItemId::Firewood), 4);
    }

    #[test]
    fn a_restored_pickup_can_be_taken_again() {
        let mut sim = Sim::default();
        assert!(sim.pick_up(7, ItemId::Firewood));
        sim.restore_pickup(7);
        assert!(sim.pick_up(7, ItemId::Firewood));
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
        let summary = sim.inventory.summary();
        assert!(summary.starts_with("Pouch 0.0/5 kg: empty"), "{summary}");
        assert_eq!(sim.inventory.dropped_at(), Some([3.0, 0.0, 4.0]));
        let h = sim.actor(p).unwrap().vitals.health;
        assert_eq!((h.burnt, h.current), (25.0, 37.5));
    }

    #[test]
    fn defeat_leaves_the_only_bedroll_in_the_pouch() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        assert!(sim.lay_bedroll());
        assert!(sim.roll_up_bedroll());
        let pouch = sim.inventory.pouch.count(ItemId::Bedroll);
        let carried = sim.inventory.count(ItemId::Bedroll);
        assert_eq!((pouch, carried), (1, 1), "rolled up into the pouch");
        sim.defeat();
        assert_eq!(sim.inventory.count(ItemId::Bedroll), 1);
        assert_eq!(
            sim.inventory.pouch.weight(),
            crate::inventory::item(ItemId::Bedroll).weight
        );
    }

    #[test]
    fn a_night_defeat_burns_no_stamina() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        sim.clock = WorldClock { seconds: 23 * HOUR };
        sim.warmth = 60.0;
        sim.actor_mut(p).unwrap().vitals.stamina.burn(10.0);
        sim.defeat();
        assert_eq!(sim.actor(p).unwrap().vitals.stamina.burnt, 10.0);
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
        let dropped = sim.loot[&bag].contents.clone();
        let taken = sim.loot_bag(bag);
        assert_eq!(taken, dropped.items.clone().into_iter().collect::<Vec<_>>());
        assert!((sim.inventory.weight() - before - dropped.weight()).abs() < 1e-4);
        assert!(sim.loot.is_empty());
    }

    #[test]
    fn a_full_player_leaves_the_rest_in_the_bag() {
        let (mut sim, _, b) = duel();
        sim.inventory.drop_pack([0.0; 3]);
        sim.apply_hit(b, 999.0, 0.0);
        let bag = *sim.loot.keys().next().unwrap();
        while sim.inventory.add(ItemId::Water, 1) {}
        let dropped = sim.loot[&bag].contents.clone();
        assert!(sim.loot_bag(bag).is_empty());
        assert_eq!(sim.loot[&bag].contents, dropped);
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
