use godot::prelude::*;
use sim::attacks::{self, AttackId};
use sim::combat::{Defence, GUARD_MAX};
use sim::food::Eaten;
use sim::food::recipes;
use sim::inventory::{ItemId, POUCH_CAPACITY, item};
use sim::party::GiveError;
use sim::quest::Event;
use sim::rest::{INN_BED, Interrupt, RestOutcome, RestPlan};
use sim::temperature::WARMTH_MAX;
use sim::{ActorId, ActorKind, HitOutcome, PlayerCharacter, Sim};

struct Dotterel;

#[gdextension]
unsafe impl ExtensionLibrary for Dotterel {}

const TICK_S: f64 = 0.1;

/// The single authoritative sim. Scenes read and poke it; they never hold game state themselves.
#[derive(GodotClass)]
#[class(base=Node)]
pub struct SimWorld {
    sim: Sim,
    accumulator: f64,
    /// How many of the sim's quest warnings have been printed.
    warned: usize,
    base: Base<Node>,
}

#[godot_api]
impl INode for SimWorld {
    fn init(base: Base<Node>) -> Self {
        Self {
            sim: Sim::default(),
            accumulator: 0.0,
            warned: 0,
            base,
        }
    }

    fn process(&mut self, delta: f64) {
        self.accumulator += delta;
        while self.accumulator >= TICK_S {
            self.sim.tick(TICK_S);
            self.accumulator -= TICK_S;
        }
        for warning in self.sim.quest_warnings.iter().skip(self.warned) {
            godot_warn!("{warning}");
        }
        self.warned = self.sim.quest_warnings.len();
    }
}

fn id(raw: i64) -> ActorId {
    ActorId::try_from(raw).unwrap_or(0)
}

fn rest_result(o: RestOutcome) -> PackedInt32Array {
    let stopped = match o.interrupted {
        None => 0,
        Some(Interrupt::Ambush) => 1,
        Some(Interrupt::Enemy) => 2,
        Some(Interrupt::Cold) => 3,
    };
    [o.hours as i32, stopped].into_iter().collect()
}

fn v3(p: [f32; 3]) -> Vector3 {
    Vector3::new(p[0], p[1], p[2])
}

fn outcome_str(o: Option<HitOutcome>) -> GString {
    match o {
        None => GString::new(),
        Some(o) if o.dead => GString::from(&format!("{}+dead", o.reaction.as_str())),
        Some(o) => o.reaction.as_str().into(),
    }
}

fn eaten_text(eaten: Option<Eaten>) -> GString {
    match eaten {
        None => GString::new(),
        Some(e) if e.sick => GString::from(&format!("{}+sick", e.freshness.as_str())),
        Some(e) => e.freshness.as_str().into(),
    }
}

fn item_id(name: &GString) -> Option<ItemId> {
    let parsed = ItemId::parse(&name.to_string());
    if parsed.is_none() {
        godot_error!("unknown item {name}");
    }
    parsed
}

fn attack_id(name: &GString) -> Option<AttackId> {
    let parsed = AttackId::parse(&name.to_string());
    if parsed.is_none() {
        godot_error!("unknown attack {name}");
    }
    parsed
}

impl SimWorld {
    fn p1(&self) -> i64 {
        self.sim.players[0].actor.into()
    }

    fn character(&self, player: i64) -> Option<&PlayerCharacter> {
        self.sim.character(id(player))
    }
}

/// The `*_for` methods take a player's actor id, as returned by `spawn("player")` for P1 and by
/// `add_player` for the others. The same name without `_for` means P1. An id that is no player's
/// gets an empty or false answer.
#[godot_api]
impl SimWorld {
    /// Adds another player and returns their actor id. After a load, this brings back the saved
    /// character with their kit, body and position; otherwise they get a starting kit.
    #[func]
    fn add_player(&mut self, name: GString) -> i64 {
        self.sim.add_player(&name.to_string()).into()
    }

    /// Takes a partner out of play, keeping their character for `add_player`.
    #[func]
    fn remove_player(&mut self, player: i64) -> bool {
        self.sim.remove_player(id(player))
    }

    /// The actor id of a partner who has left or was loaded from a save and has not rejoined, or 0.
    #[func]
    fn waiting_player(&self) -> i64 {
        self.sim.waiting_player().map_or(0, i64::from)
    }

    #[func]
    fn player_name(&self, player: i64) -> GString {
        self.character(player)
            .map_or_else(GString::new, |c| GString::from(c.name.as_str()))
    }

    /// Actor ids of the players in the game, P1 first. A saved character who has not rejoined is
    /// left out.
    #[func]
    fn players(&self) -> PackedInt64Array {
        self.sim
            .players
            .iter()
            .filter(|c| c.joined)
            .map(|c| i64::from(c.actor))
            .collect()
    }

    #[func]
    fn spawn(&mut self, kind: GString) -> i64 {
        match ActorKind::parse(&kind.to_string()) {
            Some(k) => self.sim.spawn(k).into(),
            None => {
                godot_error!("unknown actor kind {kind}");
                0
            }
        }
    }

    #[func]
    fn despawn(&mut self, actor: i64) {
        self.sim.despawn(id(actor));
    }

    #[func]
    fn seed_rng(&mut self, seed: i64) {
        self.sim.seed_rng(seed.cast_unsigned());
    }

    #[func]
    fn spend_stamina(&mut self, actor: i64, amount: f32) -> bool {
        self.sim.spend_stamina(id(actor), amount)
    }

    /// One step of sprinting; false means walk until stamina has recovered.
    #[func]
    fn sprint(&mut self, actor: i64, amount: f32) -> bool {
        self.sim.sprint(id(actor), amount)
    }

    /// Returns "flinch", "stagger", "knockdown", the same with "+dead", or "" if nothing happened.
    #[func]
    fn apply_hit(&mut self, actor: i64, damage: f32, impact: f32) -> GString {
        outcome_str(self.sim.apply_hit(id(actor), damage, impact))
    }

    /// Pays the stamina for an attack; false means too winded to start it.
    #[func]
    fn begin_attack(&mut self, attacker: i64, attack: GString) -> bool {
        attack_id(&attack).is_some_and(|a| self.sim.begin_attack(id(attacker), a))
    }

    /// One attack landing. `guarding` means the target's guard is up and facing the blow; the two
    /// times are how long it has been up and how long it was down before. Adds "block",
    /// "guard_break", "parry" and "parry+knockdown" (the attacker falls) to `apply_hit`'s results.
    #[func]
    fn strike(
        &mut self,
        attacker: i64,
        attack: GString,
        target: i64,
        guarding: bool,
        held_s: f32,
        rested_s: f32,
    ) -> GString {
        let defence = guarding.then_some(Defence { held_s, rested_s });
        outcome_str(
            attack_id(&attack).and_then(|a| self.sim.strike(id(attacker), a, id(target), defence)),
        )
    }

    /// [windup, active, recover] in seconds; empty for an unknown attack.
    #[func]
    fn attack_timing(&self, attack: GString) -> PackedFloat32Array {
        attack_id(&attack).map_or_else(PackedFloat32Array::new, |a| {
            let d = attacks::attack(a);
            [d.windup, d.active, d.recover].into_iter().collect()
        })
    }

    #[func]
    fn is_alive(&self, actor: i64) -> bool {
        self.sim.actor(id(actor)).is_some_and(|a| a.vitals.alive())
    }

    #[func]
    fn actors_of_kind(&self, kind: GString) -> PackedInt64Array {
        let kind = ActorKind::parse(&kind.to_string());
        self.sim
            .actors
            .iter()
            .filter(|(_, a)| Some(a.kind) == kind)
            .map(|(i, _)| i64::from(*i))
            .collect()
    }

    /// Eats or drinks one. Returns "" if there was none, else "fresh", "stale" or "spoiled",
    /// with "+sick" if it turned the stomach.
    #[func]
    fn eat(&mut self, item: GString) -> GString {
        self.eat_for(self.p1(), item)
    }

    #[func]
    fn eat_for(&mut self, player: i64, item: GString) -> GString {
        eaten_text(item_id(&item).and_then(|i| self.sim.eat_for(id(player), i)))
    }

    /// `eat` from the pockets or the worn pack only, for P1's inventory panel.
    #[func]
    fn eat_from(&mut self, from_pack: bool, item: GString) -> GString {
        eaten_text(item_id(&item).and_then(|i| self.sim.eat_from(from_pack, i)))
    }

    /// `eat_from` for whoever's inventory panel it is.
    #[func]
    fn eat_from_for(&mut self, player: i64, from_pack: bool, item: GString) -> GString {
        eaten_text(item_id(&item).and_then(|i| self.sim.eat_where(id(player), i, Some(from_pack))))
    }

    /// The best thing to eat that has not spoiled, or "".
    #[func]
    fn best_food(&self) -> GString {
        self.best_food_for(self.p1())
    }

    #[func]
    fn best_food_for(&self, player: i64) -> GString {
        self.sim
            .best_food_for(id(player))
            .map_or_else(GString::new, |i| item(i).name.as_str().into())
    }

    #[func]
    fn near_fire(&self) -> bool {
        self.sim.near_fire()
    }

    #[func]
    fn near_fire_for(&self, player: i64) -> bool {
        self.sim.near_fire_for(id(player))
    }

    /// Campfire recipes as {name, needs, minutes, ready}.
    #[func]
    fn recipes(&self) -> Array<VarDictionary> {
        self.recipes_for(self.p1())
    }

    #[func]
    fn recipes_for(&self, player: i64) -> Array<VarDictionary> {
        let actor = id(player);
        if self.character(player).is_none() {
            return Array::new();
        }
        recipes()
            .iter()
            .map(|r| {
                let needs: Vec<String> = r
                    .inputs
                    .iter()
                    .map(|&(i, n)| {
                        let have = self.sim.sound_count_for(actor, i);
                        format!("{n} {} (have {have})", item(i).name)
                    })
                    .collect();
                vdict! {
                    "name" => item(r.output).name.as_str(),
                    "needs" => needs.join(", "),
                    "minutes" => r.minutes as i64,
                    "ready" => self.sim.has_ingredients_for(actor, r),
                }
            })
            .collect()
    }

    /// Returns "" on success, else why not.
    #[func]
    fn cook(&mut self, output: GString) -> GString {
        self.cook_for(self.p1(), output)
    }

    #[func]
    fn cook_for(&mut self, player: i64, output: GString) -> GString {
        match item_id(&output).map(|i| self.sim.cook_for(id(player), i)) {
            Some(Err(e)) => GString::from(&e.to_string()),
            Some(Ok(())) => GString::new(),
            None => "There is no such recipe.".into(),
        }
    }

    /// Spoiled units in the pouch and pack.
    #[func]
    fn spoiled(&self) -> i64 {
        self.spoiled_for(self.p1())
    }

    #[func]
    fn spoiled_for(&self, player: i64) -> i64 {
        let now = self.sim.clock.seconds;
        self.character(player)
            .map_or(0, |c| c.inventory.spoiled(now).into())
    }

    /// Active buffs and sickness as {name, minutes}.
    #[func]
    fn effects(&self) -> Array<VarDictionary> {
        self.effects_for(self.p1())
    }

    #[func]
    fn effects_for(&self, player: i64) -> Array<VarDictionary> {
        let now = self.sim.clock.seconds;
        self.character(player)
            .into_iter()
            .flat_map(|c| &c.effects)
            .map(|(e, until)| {
                vdict! {
                    "name" => e.as_str(),
                    "minutes" => until.saturating_sub(now).div_ceil(60) as i64,
                }
            })
            .collect()
    }

    /// Takes what can be carried from a bag within reach, as "2 ration" strings.
    #[func]
    fn loot(&mut self, bag: i64) -> PackedStringArray {
        self.loot_for(self.p1(), bag)
    }

    #[func]
    fn loot_for(&mut self, player: i64, bag: i64) -> PackedStringArray {
        let Ok(bag) = u32::try_from(bag) else {
            return PackedStringArray::new();
        };
        let purse = self.sim.journal.coin;
        let mut names: Vec<GString> = self
            .sim
            .loot_bag_for(id(player), bag)
            .into_iter()
            .map(|(i, n)| GString::from(&format!("{n} {}", item(i).name)))
            .collect();
        let coin = self.sim.journal.coin.saturating_sub(purse);
        if coin > 0 {
            names.push(GString::from(&format!("{coin} coin")));
        }
        names.into_iter().collect()
    }

    #[func]
    fn bag_ids(&self) -> PackedInt64Array {
        self.sim.loot.keys().map(|i| i64::from(*i)).collect()
    }

    /// Coin in a bag. It weighs nothing, so even a full player can take it.
    #[func]
    fn bag_coin(&self, bag: i64) -> i64 {
        u32::try_from(bag)
            .ok()
            .and_then(|bag| self.sim.loot.get(&bag))
            .map_or(0, |b| b.coin.into())
    }

    #[func]
    fn bag_position(&self, bag: i64) -> Vector3 {
        u32::try_from(bag)
            .ok()
            .and_then(|b| self.sim.loot.get(&b))
            .map_or(Vector3::ZERO, |b| v3(b.position))
    }

    #[func]
    fn drop_item(&mut self, from_pack: bool, item: GString, count: i64) -> bool {
        self.drop_item_for(self.p1(), from_pack, item, count)
    }

    #[func]
    fn drop_item_for(&mut self, player: i64, from_pack: bool, item: GString, count: i64) -> bool {
        let Ok(count) = u32::try_from(count) else {
            return false;
        };
        item_id(&item).is_some_and(|i| self.sim.drop_item_for(id(player), from_pack, i, count))
    }

    /// Inventory rows of the pouch, or of the pack if it is worn.
    #[func]
    fn stacks(&self, from_pack: bool) -> Array<VarDictionary> {
        self.stacks_for(self.p1(), from_pack)
    }

    #[func]
    fn stacks_for(&self, player: i64, from_pack: bool) -> Array<VarDictionary> {
        let Some(c) = self.character(player) else {
            return Array::new();
        };
        let inv = &c.inventory;
        let container = if from_pack {
            inv.worn().map(|p| &p.contents)
        } else {
            Some(&inv.pouch)
        };
        container
            .map(|c| c.stacks())
            .unwrap_or_default()
            .into_iter()
            .map(|(i, n)| {
                let def = item(i);
                let state =
                    container.map_or_else(String::new, |c| c.state(i, self.sim.clock.seconds));
                vdict! {
                    "state" => state.as_str(),
                    "name" => def.name.as_str(),
                    "count" => n,
                    "weight" => def.weight * n as f32,
                    "category" => def.category.as_str(),
                    "usable" => def.usable(),
                }
            })
            .collect()
    }

    /// [weight carried, capacity]
    #[func]
    fn carry(&self) -> PackedFloat32Array {
        self.carry_for(self.p1())
    }

    #[func]
    fn carry_for(&self, player: i64) -> PackedFloat32Array {
        self.character(player)
            .into_iter()
            .flat_map(|c| [c.inventory.weight(), c.inventory.capacity()])
            .collect()
    }

    /// [weight, capacity] of the pouch, or of the pack if it is worn (zeros if not).
    #[func]
    fn container_carry(&self, from_pack: bool) -> PackedFloat32Array {
        self.container_carry_for(self.p1(), from_pack)
    }

    #[func]
    fn container_carry_for(&self, player: i64, from_pack: bool) -> PackedFloat32Array {
        let Some(who) = self.sim.character(id(player)) else {
            return [0.0, 0.0].into_iter().collect();
        };
        let inv = &who.inventory;
        let (weight, capacity) = if from_pack {
            inv.worn().map_or((0.0, 0.0), |p| {
                (p.contents.weight(), inv.capacity() - POUCH_CAPACITY)
            })
        } else {
            (inv.pouch.weight(), POUCH_CAPACITY)
        };
        [weight, capacity].into_iter().collect()
    }

    #[func]
    fn pick_up(&mut self, pickup: i64, item: GString) -> bool {
        self.pick_up_for(self.p1(), pickup, item)
    }

    #[func]
    fn pick_up_for(&mut self, player: i64, pickup: i64, item: GString) -> bool {
        let Ok(pickup) = u32::try_from(pickup) else {
            return false;
        };
        item_id(&item).is_some_and(|i| self.sim.pick_up_for(id(player), pickup, i))
    }

    #[func]
    fn is_taken(&self, pickup: i64) -> bool {
        u32::try_from(pickup).is_ok_and(|p| self.sim.taken.contains(&p))
    }

    /// Carried, in a dropped pack, or lying in a bag.
    #[func]
    fn owned(&self, item: GString) -> i64 {
        item_id(&item).map_or(0, |i| i64::from(self.sim.owned(i)))
    }

    #[func]
    fn restore_pickup(&mut self, pickup: i64) {
        if let Ok(pickup) = u32::try_from(pickup) {
            self.sim.restore_pickup(pickup);
        }
    }

    #[func]
    fn build_fire(&mut self) -> bool {
        self.sim.build_fire()
    }

    #[func]
    fn build_fire_for(&mut self, player: i64) -> bool {
        self.sim.build_fire_for(id(player))
    }

    #[func]
    fn fires(&self) -> PackedVector3Array {
        self.sim.fires.iter().map(|f| v3(f.position)).collect()
    }

    #[func]
    fn drop_pack(&mut self) -> bool {
        self.sim.drop_pack()
    }

    #[func]
    fn drop_pack_for(&mut self, player: i64) -> bool {
        self.sim.drop_pack_for(id(player))
    }

    #[func]
    fn pick_up_pack(&mut self) -> bool {
        self.sim.pick_up_pack()
    }

    #[func]
    fn pick_up_pack_for(&mut self, player: i64) -> bool {
        self.sim.pick_up_pack_for(id(player))
    }

    /// Empty unless the pack is lying somewhere.
    #[func]
    fn dropped_pack(&self) -> PackedVector3Array {
        self.dropped_pack_for(self.p1())
    }

    #[func]
    fn dropped_pack_for(&self, player: i64) -> PackedVector3Array {
        self.character(player)
            .and_then(|c| c.inventory.dropped_at())
            .map(v3)
            .into_iter()
            .collect()
    }

    #[func]
    fn inventory_text(&self) -> GString {
        self.inventory_text_for(self.p1())
    }

    #[func]
    fn inventory_text_for(&self, player: i64) -> GString {
        self.character(player)
            .map_or_else(GString::new, |c| GString::from(&c.inventory.summary()))
    }

    #[func]
    fn weapon_durability(&self) -> f32 {
        self.weapon_durability_for(self.p1())
    }

    #[func]
    fn weapon_durability_for(&self, player: i64) -> f32 {
        self.character(player).map_or(0.0, |c| c.weapon_durability)
    }

    /// [move_speed, dodge_speed, dodge_iframes as 0 or 1]
    #[func]
    fn modifiers(&self) -> PackedFloat32Array {
        self.modifiers_for(self.p1())
    }

    #[func]
    fn modifiers_for(&self, player: i64) -> PackedFloat32Array {
        self.sim
            .modifiers_for(id(player))
            .into_iter()
            .flat_map(|m| {
                [
                    m.move_speed,
                    m.dodge_speed,
                    if m.dodge_iframes { 1.0 } else { 0.0 },
                ]
            })
            .collect()
    }

    #[func]
    fn statuses(&self) -> PackedStringArray {
        self.statuses_for(self.p1())
    }

    #[func]
    fn statuses_for(&self, player: i64) -> PackedStringArray {
        self.sim
            .modifiers_for(id(player))
            .into_iter()
            .flat_map(|m| m.statuses)
            .map(GString::from)
            .collect()
    }

    /// [ambient, felt] in Celsius.
    #[func]
    fn temperature(&self) -> PackedFloat32Array {
        self.temperature_for(self.p1())
    }

    #[func]
    fn temperature_for(&self, player: i64) -> PackedFloat32Array {
        let actor = id(player);
        [self.sim.ambient_c_for(actor), self.sim.felt_c_for(actor)]
            .into_iter()
            .flatten()
            .collect()
    }

    #[func]
    fn ambush_chance(&self, sleep: i64, guard: i64, repair: i64, danger: f64) -> f64 {
        self.sim.ambush_chance(plan(sleep, guard, repair), danger)
    }

    /// [hours rested, what stopped it: 0 nothing, 1 an ambush, 2 an enemy close by, 3 the cold]
    #[func]
    fn rest(&mut self, sleep: i64, guard: i64, repair: i64, danger: f64) -> PackedInt32Array {
        rest_result(self.sim.rest(plan(sleep, guard, repair), danger))
    }

    /// The other player, if both are in the game and on their feet, else 0.
    #[func]
    fn partner_of(&self, player: i64) -> i64 {
        self.sim.partner_of(id(player)).map_or(0, i64::from)
    }

    /// How many went to the partner; 0 if they have no room, -1 if they are too far off, -2 if
    /// there is nobody to give to or nothing there to give.
    #[func]
    fn give(&mut self, from: i64, to: i64, from_pack: bool, item: GString, count: i64) -> i64 {
        let (Some(item), Ok(count)) = (item_id(&item), u32::try_from(count)) else {
            return -2;
        };
        match self.sim.give(id(from), id(to), from_pack, item, count) {
            Ok(moved) => moved.into(),
            Err(GiveError::NoRoom) => 0,
            Err(GiveError::TooFar) => -1,
            Err(GiveError::NoPartner | GiveError::NotHeld) => -2,
        }
    }

    #[func]
    fn propose_rest(
        &mut self,
        player: i64,
        sleep: i64,
        guard: i64,
        repair: i64,
        danger: f64,
    ) -> bool {
        self.sim
            .propose_rest(id(player), plan(sleep, guard, repair), danger)
    }

    #[func]
    fn rest_offer_holds(&self) -> bool {
        self.sim.rest_offer_holds()
    }

    /// As `rest`, once the asked player agrees; empty if nothing was rested.
    #[func]
    fn accept_rest(&mut self, player: i64) -> PackedInt32Array {
        self.sim
            .accept_rest(id(player))
            .map_or_else(PackedInt32Array::new, rest_result)
    }

    #[func]
    fn decline_rest(&mut self, player: i64) -> bool {
        self.sim.decline_rest(id(player))
    }

    #[func]
    fn enemy_near(&self) -> bool {
        self.sim.enemy_near()
    }

    /// "ground", "bedroll" or "bed": what a rest started here would be on.
    #[func]
    fn shelter(&self) -> GString {
        self.shelter_for(self.p1())
    }

    #[func]
    fn shelter_for(&self, player: i64) -> GString {
        self.sim
            .shelter_for(id(player))
            .map_or_else(GString::new, |s| s.as_str().into())
    }

    #[func]
    fn inn_bed(&self) -> Vector3 {
        v3(INN_BED)
    }

    /// Empty unless the bedroll is laid out.
    #[func]
    fn bedroll(&self) -> PackedVector3Array {
        self.bedroll_for(self.p1())
    }

    #[func]
    fn bedroll_for(&self, player: i64) -> PackedVector3Array {
        self.character(player)
            .and_then(|c| c.bedroll)
            .map(v3)
            .into_iter()
            .collect()
    }

    #[func]
    fn lay_bedroll(&mut self) -> bool {
        self.sim.lay_bedroll()
    }

    #[func]
    fn lay_bedroll_for(&mut self, player: i64) -> bool {
        self.sim.lay_bedroll_for(id(player))
    }

    #[func]
    fn roll_up_bedroll(&mut self) -> bool {
        self.sim.roll_up_bedroll()
    }

    #[func]
    fn roll_up_bedroll_for(&mut self, player: i64) -> bool {
        self.sim.roll_up_bedroll_for(id(player))
    }

    #[func]
    fn defeat(&mut self) {
        self.sim.defeat();
    }

    #[func]
    fn defeat_for(&mut self, player: i64) -> bool {
        self.sim.defeat_for(id(player))
    }

    /// Knocks a player at no health down, if a partner is standing to get them up.
    #[func]
    fn go_down(&mut self, player: i64) -> bool {
        self.sim.go_down(id(player))
    }

    #[func]
    fn is_downed(&self, player: i64) -> bool {
        self.sim.is_downed(id(player))
    }

    /// Seconds before a downed player is defeated, 0 if not downed.
    #[func]
    fn bleed_left(&self, player: i64) -> f64 {
        self.sim.bleed_left(id(player)).into()
    }

    /// Runs the bleed-out on by `seconds`, for tests; `process` does this as time passes.
    #[func]
    fn bleed(&mut self, seconds: f64) {
        self.sim.bleed(seconds as f32);
    }

    #[func]
    fn can_revive(&self, by: i64, fallen: i64) -> bool {
        self.sim.can_revive(id(by), id(fallen))
    }

    /// One step of `by` holding, or not, the revive button. True as `fallen` gets up.
    #[func]
    fn hold_revive(&mut self, by: i64, fallen: i64, holding: bool, dt: f64) -> bool {
        self.sim.hold_revive(id(by), id(fallen), holding, dt as f32)
    }

    /// How far a revive has got, 0 to 1.
    #[func]
    fn revive_progress(&self, fallen: i64) -> f64 {
        self.sim.revive_progress(id(fallen)).into()
    }

    /// A partner whose controller was lost: out of play, and expected back.
    #[func]
    fn lose_player(&mut self, player: i64) -> bool {
        self.sim.lose_player(id(player))
    }

    #[func]
    fn revive(&mut self, actor: i64) {
        self.sim.revive(id(actor));
    }

    /// [health, health_burnt, health_max, stamina, stamina_burnt, stamina_max, stability]
    #[func]
    fn vitals(&self, actor: i64) -> PackedFloat32Array {
        let Some(a) = self.sim.actor(id(actor)) else {
            return PackedFloat32Array::new();
        };
        let (h, s) = (a.vitals.health, a.vitals.stamina);
        [
            h.current,
            h.burnt,
            h.max,
            s.current,
            s.burnt,
            s.max,
            a.stability.value,
        ]
        .into_iter()
        .collect()
    }

    /// How much of the guard is left, 0.0 to 1.0.
    #[func]
    fn guard_fraction(&self, actor: i64) -> f32 {
        self.sim
            .actor(id(actor))
            .map_or(0.0, |a| a.guard.value / GUARD_MAX)
    }

    /// [food, drink, rest]
    #[func]
    fn needs(&self) -> PackedFloat32Array {
        self.needs_for(self.p1())
    }

    #[func]
    fn needs_for(&self, player: i64) -> PackedFloat32Array {
        self.character(player)
            .into_iter()
            .flat_map(|c| [c.needs.food, c.needs.drink, c.needs.rest])
            .collect()
    }

    /// "Freezing", "Cold", "Comfortable" or "Hot".
    #[func]
    fn thermal(&self) -> GString {
        self.thermal_for(self.p1())
    }

    #[func]
    fn thermal_for(&self, player: i64) -> GString {
        self.sim
            .thermal_for(id(player))
            .map_or_else(GString::new, |t| t.as_str().into())
    }

    #[func]
    fn sleep_thermal(&self) -> GString {
        self.sim.sleep_thermal().as_str().into()
    }

    #[func]
    fn sleep_thermal_for(&self, player: i64) -> GString {
        self.sim
            .sleep_thermal_for(id(player))
            .map_or_else(GString::new, |t| t.as_str().into())
    }

    /// Body warmth, 0.0 to 1.0.
    #[func]
    fn warmth(&self) -> f32 {
        self.warmth_for(self.p1())
    }

    #[func]
    fn warmth_for(&self, player: i64) -> f32 {
        self.character(player)
            .map_or(0.0, |c| c.warmth / WARMTH_MAX)
    }

    /// Runs the world on by this many game seconds with everyone standing still.
    #[func]
    fn wait(&mut self, game_seconds: i64) {
        self.sim.wait(u64::try_from(game_seconds).unwrap_or(0));
    }

    /// 0.0 to 24.0.
    #[func]
    fn hour_of_day(&self) -> f32 {
        (self.sim.clock.seconds % sim::clock::DAY) as f32 / sim::clock::HOUR as f32
    }

    #[func]
    fn clock_text(&self) -> GString {
        let c = self.sim.clock;
        GString::from(&format!(
            "Day {}  {:02}:{:02}",
            c.day(),
            c.hour(),
            c.minute()
        ))
    }

    #[func]
    fn set_position(&mut self, actor: i64, p: Vector3) {
        if let Some(a) = self.sim.actor_mut(id(actor)) {
            a.position = [p.x, p.y, p.z];
        }
    }

    #[func]
    fn position(&self, actor: i64) -> Vector3 {
        self.sim
            .actor(id(actor))
            .map_or(Vector3::ZERO, |a| v3(a.position))
    }

    /// Takes the text of a quest file (one quest or an array). Returns the problems; empty means
    /// loaded. Read `res://` files in GDScript with `FileAccess.get_file_as_string`.
    #[func]
    fn load_quests(&mut self, json: GString) -> PackedStringArray {
        match self.sim.load_quests(&json.to_string()) {
            Ok(()) => PackedStringArray::new(),
            Err(e) => {
                godot_warn!("{e}");
                e.problems().iter().map(GString::from).collect()
            }
        }
    }

    /// False if unknown, already started or its requirements are not met.
    #[func]
    fn start_quest(&mut self, quest: GString) -> bool {
        self.sim.start_quest(&quest.to_string()).is_ok()
    }

    /// `start_quest` for the player who asked, who has first claim on what it pays.
    #[func]
    fn start_quest_for(&mut self, player: i64, quest: GString) -> bool {
        self.sim
            .start_quest_by(id(player), &quest.to_string())
            .is_ok()
    }

    /// `report_event` for something one player did: hand-ins come out of their pack before the
    /// partner's, and rewards go to them while they have room.
    #[func]
    fn report_event_for(
        &mut self,
        player: i64,
        kind: GString,
        target: GString,
        count: i64,
    ) -> bool {
        let count = u32::try_from(count).unwrap_or(0);
        let (name, target) = (kind.to_string(), target.to_string());
        match Event::parse(&name, &target, count) {
            Some(e) => self.sim.report_event_by(id(player), e),
            None => {
                godot_error!("unknown quest event {kind}");
                false
            }
        }
    }

    /// How many of an item those in the game carry between them.
    #[func]
    fn carried(&self, item: GString) -> i64 {
        item_id(&item).map_or(0, |i| self.sim.carried(i).into())
    }

    /// `kind` is "talk", "kill", "reach" or "flag" (`count` 0 clears a flag). Deaths through
    /// `apply_hit` and `strike` are counted already. True if anything moved.
    #[func]
    fn report_event(&mut self, kind: GString, target: GString, count: i64) -> bool {
        let count = u32::try_from(count).unwrap_or(0);
        let (name, target) = (kind.to_string(), target.to_string());
        match Event::parse(&name, &target, count) {
            Some(e) => self.sim.report_event(e),
            None => {
                godot_error!("unknown quest event {kind}");
                false
            }
        }
    }

    /// One dictionary per objective of every active quest: quest, title, stage, stage_text, id,
    /// text, type, target, have, need, any, fails.
    #[func]
    fn active_objectives(&self) -> Array<VarDictionary> {
        self.sim
            .active_objectives()
            .iter()
            .map(|o| {
                let mut d = VarDictionary::new();
                for (key, value) in [
                    ("quest", &o.quest),
                    ("title", &o.title),
                    ("stage", &o.stage),
                    ("stage_text", &o.stage_text),
                    ("id", &o.id),
                    ("text", &o.text),
                    ("target", &o.target),
                ] {
                    d.set(key, value.as_str());
                }
                d.set("type", o.kind);
                d.set("have", o.have);
                d.set("need", o.need);
                d.set("any", o.any);
                d.set("fails", o.fails);
                d
            })
            .collect()
    }

    /// One dictionary per started quest, active ones first: id, title, status, text.
    #[func]
    fn quests(&self) -> Array<VarDictionary> {
        self.sim
            .quest_views()
            .iter()
            .map(|q| {
                let mut d = VarDictionary::new();
                d.set("id", q.id.as_str());
                d.set("title", q.title.as_str());
                d.set("status", q.status.as_str());
                d.set("text", q.text.as_str());
                d
            })
            .collect()
    }

    /// The quest the HUD follows, "" when none is active.
    #[func]
    fn tracked_quest(&self) -> GString {
        GString::from(&self.sim.tracked_quest().unwrap_or_default())
    }

    /// False unless `quest` is active.
    #[func]
    fn track_quest(&mut self, quest: GString) -> bool {
        self.sim.track_quest(&quest.to_string())
    }

    /// "active", "completed", "failed", or "" if never started.
    #[func]
    fn quest_state(&self, quest: GString) -> GString {
        self.sim
            .journal
            .quests
            .get(&quest.to_string())
            .map_or_else(GString::new, |p| p.status.as_str().into())
    }

    /// The stage id a quest is in (or ended on), "" if never started.
    #[func]
    fn quest_stage(&self, quest: GString) -> GString {
        self.sim
            .journal
            .quests
            .get(&quest.to_string())
            .map_or_else(GString::new, |p| GString::from(&p.stage))
    }

    /// Where a save and the loaded quests did not fit, and what was done about it.
    #[func]
    fn quest_warnings(&self) -> PackedStringArray {
        self.sim.quest_warnings.iter().map(GString::from).collect()
    }

    #[func]
    fn flags(&self) -> PackedStringArray {
        self.sim.journal.flags.iter().map(GString::from).collect()
    }

    #[func]
    fn coin(&self) -> i64 {
        self.sim.journal.coin.into()
    }

    #[func]
    fn save_string(&self) -> GString {
        let s = sim::save::to_string(&self.sim).unwrap_or_else(|e| {
            godot_error!("{e}");
            String::new()
        });
        GString::from(&s)
    }

    /// `path` must be absolute; globalise `user://` paths in GDScript first.
    #[func]
    fn save_to(&self, path: GString) -> bool {
        let result = sim::save::to_string(&self.sim)
            .map_err(|e| e.to_string())
            .and_then(|s| {
                sim::savefile::write(std::path::Path::new(&path.to_string()), &s)
                    .map_err(|e| e.to_string())
            });
        result.map_err(|e| godot_error!("save failed: {e}")).is_ok()
    }

    #[func]
    fn load_from(&mut self, path: GString) -> bool {
        let result = std::fs::read_to_string(path.to_string())
            .map_err(|e| e.to_string())
            .and_then(|s| sim::save::from_str(&s).map_err(|e| e.to_string()));
        match result {
            Ok(mut sim) => {
                sim.quest_book = std::mem::take(&mut self.sim.quest_book);
                self.sim = sim;
                self.warned = 0;
                true
            }
            Err(e) => {
                godot_error!("load failed: {e}");
                false
            }
        }
    }
}

fn plan(sleep: i64, guard: i64, repair: i64) -> RestPlan {
    let h = |x: i64| u32::try_from(x).unwrap_or(0);
    RestPlan {
        sleep: h(sleep),
        guard: h(guard),
        repair: h(repair),
    }
}
