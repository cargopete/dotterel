use crate::clock::HOUR;
use crate::inventory::{ItemId, PICKUP_RANGE, distance};
use crate::temperature::{HOT_C, Thermal};
use crate::world::WEAPON_MAX;
use crate::{ActorKind, Sim};

pub const MAX_REST_HOURS: u32 = 12;
const AMBUSH_PER_HOUR: f64 = 0.12;
const SLEEP_HEALS_BURNT_STAMINA: f32 = 0.125;
const SLEEP_HEALS_BURNT_HEALTH: f32 = 0.05;
const SLEEP_RESTORES_HEALTH: f32 = 0.10;
const SLEEP_BURNS_MANA: f32 = 0.05;
const MANA_BURN_LIMIT: f32 = 0.5;
const REPAIR_PER_HOUR: f32 = 25.0;
/// The bed under the eaves of the inn at Hollin Bridge, on the south side of the square.
pub const INN_BED: [f32; 3] = [12.5, 0.0, 2.8];
/// Nobody lies down with a living bandit this close.
pub const ENEMY_RANGE: f32 = 20.0;
/// Degrees a bedroll keeps in.
pub const BEDROLL_C: f32 = 6.0;
/// What an inn bed under blankets feels like on the coldest night.
pub const BED_C: f32 = 15.0;
// How much good an hour of sleep does.
const COLD_SLEEP: f32 = 0.5;
const FREEZING_SLEEP: f32 = 0.25;
const FIRESIDE_SLEEP: f32 = 1.25;
/// Freezing with less than this share of health left wakes the sleeper before the cold kills.
const WAKE_HEALTH: f32 = 0.25;

/// Where the player is lying down.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Shelter {
    Ground,
    Bedroll,
    Bed,
}

impl Shelter {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ground => "ground",
            Self::Bedroll => "bedroll",
            Self::Bed => "bed",
        }
    }

    /// The felt temperature under this cover.
    pub(crate) fn felt(self, open: f32) -> f32 {
        match self {
            Self::Ground => open,
            // Like a warm meal, a bedroll never makes anyone too hot.
            Self::Bedroll => (open + BEDROLL_C).min(open.max(HOT_C)),
            Self::Bed => open.max(BED_C),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct RestPlan {
    pub sleep: u32,
    pub guard: u32,
    pub repair: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RestOutcome {
    /// Whole hours rested.
    pub hours: u32,
    pub interrupted: Option<Interrupt>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Interrupt {
    /// Attackers came in the night.
    Ambush,
    /// An enemy was already close, so the rest never began.
    Enemy,
    /// The cold woke the sleeper.
    Cold,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Activity {
    Sleep,
    Repair,
    Guard,
}

impl RestPlan {
    pub fn total(&self) -> u32 {
        self.sleep + self.guard + self.repair
    }

    /// Per sleeping or repairing hour. Zero while guard hours cover them; a fire halves it.
    pub fn ambush_chance(&self, danger: f64, near_fire: bool) -> f64 {
        let exposed = self.sleep + self.repair;
        if exposed == 0 || self.guard >= exposed {
            return 0.0;
        }
        let uncovered = f64::from(exposed - self.guard) / f64::from(exposed);
        AMBUSH_PER_HOUR * danger * uncovered * if near_fire { 0.5 } else { 1.0 }
    }
}

impl Sim {
    /// Where a rest started here would be taken: the inn bed or the bedroll if in reach.
    pub fn shelter(&self) -> Shelter {
        let p = self.player_position();
        // The bed stands on ground of its own height, so only the distance across counts.
        if distance([p[0], INN_BED[1], p[2]], INN_BED) <= PICKUP_RANGE {
            Shelter::Bed
        } else if self.bedroll_in_reach() {
            Shelter::Bedroll
        } else {
            Shelter::Ground
        }
    }

    fn bedroll_in_reach(&self) -> bool {
        let p = self.player_position();
        self.bedroll.is_some_and(|b| distance(b, p) <= PICKUP_RANGE)
    }

    /// Unrolls the bedroll carried in the pouch or the worn pack where the player stands.
    pub fn lay_bedroll(&mut self) -> bool {
        if self.bedroll.is_some() || !self.inventory.take(ItemId::Bedroll, 1) {
            return false;
        }
        self.bedroll = Some(self.player_position());
        true
    }

    /// Takes the bedroll up again, if it is in reach and there is room for it.
    pub fn roll_up_bedroll(&mut self) -> bool {
        if !self.bedroll_in_reach() || !self.inventory.add(ItemId::Bedroll, 1) {
            return false;
        }
        self.bedroll = None;
        true
    }

    pub fn enemy_near(&self) -> bool {
        let p = self.player_position();
        self.actors.values().any(|a| {
            a.kind == ActorKind::Bandit
                && a.vitals.alive()
                && distance(a.position, p) <= ENEMY_RANGE
        })
    }

    /// Per sleeping or repairing hour for this plan, here. The inn is safe.
    pub fn ambush_chance(&self, plan: RestPlan, danger: f64) -> f64 {
        match self.shelter() {
            Shelter::Bed => 0.0,
            _ => plan.ambush_chance(danger, self.near_fire()),
        }
    }

    pub fn rest(&mut self, plan: RestPlan, danger: f64) -> RestOutcome {
        let mut outcome = RestOutcome {
            hours: 0,
            interrupted: None,
        };
        if plan.total() == 0 || plan.total() > MAX_REST_HOURS {
            return outcome;
        }
        if self.enemy_near() {
            outcome.interrupted = Some(Interrupt::Enemy);
            return outcome;
        }
        let p = self.ambush_chance(plan, danger);
        let shelter = self.shelter();
        let hours = std::iter::repeat_n(Activity::Sleep, plan.sleep as usize)
            .chain(std::iter::repeat_n(Activity::Repair, plan.repair as usize))
            .chain(std::iter::repeat_n(Activity::Guard, plan.guard as usize));
        for activity in hours {
            if !self.rest_hour(activity, shelter) {
                outcome.interrupted = Some(Interrupt::Cold);
                break;
            }
            outcome.hours += 1;
            if activity != Activity::Guard && self.rng.chance(p) {
                outcome.interrupted = Some(Interrupt::Ambush);
                break;
            }
        }
        if let Some(pl) = self.player_mut() {
            pl.vitals.stamina.fill();
            pl.vitals.mana.fill();
        }
        outcome
    }

    /// False if the cold cut the hour short.
    fn rest_hour(&mut self, activity: Activity, shelter: Shelter) -> bool {
        // Only a sleeper is under the covers.
        if activity == Activity::Sleep {
            self.lying_in = Some(shelter);
        }
        let mut quality = 0.0;
        let mut woke = false;
        for _ in 0..60 {
            quality += self.sleep_quality();
            self.pass_time(HOUR / 60);
            if self.freezing_to_death() {
                woke = true;
                break;
            }
        }
        self.lying_in = None;
        quality /= 60.0;
        if woke {
            return false;
        }
        match activity {
            Activity::Sleep => {
                self.needs.sleep_hour(quality);
                if let Some(p) = self.player_mut() {
                    let v = &mut p.vitals;
                    v.stamina
                        .heal_burn(v.stamina.max * SLEEP_HEALS_BURNT_STAMINA * quality);
                    v.health
                        .heal_burn(v.health.max * SLEEP_HEALS_BURNT_HEALTH * quality);
                    v.health
                        .restore(v.health.max * SLEEP_RESTORES_HEALTH * quality);
                    let room = v.mana.max * MANA_BURN_LIMIT - v.mana.burnt;
                    v.mana
                        .burn((v.mana.max * SLEEP_BURNS_MANA).min(room.max(0.0)));
                }
            }
            Activity::Repair => {
                self.weapon_durability = (self.weapon_durability + REPAIR_PER_HOUR).min(WEAPON_MAX);
            }
            Activity::Guard => {}
        }
        true
    }

    fn sleep_quality(&self) -> f32 {
        match self.thermal() {
            Thermal::Freezing => FREEZING_SLEEP,
            Thermal::Cold => COLD_SLEEP,
            _ if self.near_fire() => FIRESIDE_SLEEP,
            _ => 1.0,
        }
    }

    fn freezing_to_death(&self) -> bool {
        self.thermal() == Thermal::Freezing
            && self.actors.values().any(|a| {
                a.kind == ActorKind::Player
                    && a.vitals.health.current < a.vitals.health.max * WAKE_HEALTH
            })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clock::WorldClock;

    fn sim() -> (Sim, crate::ActorId) {
        let mut s = Sim::default();
        let p = s.spawn(ActorKind::Player);
        (s, p)
    }

    #[test]
    fn guarded_rest_is_never_ambushed() {
        let (mut s, _) = sim();
        for _ in 0..200 {
            let o = s.rest(
                RestPlan {
                    sleep: 4,
                    guard: 4,
                    repair: 0,
                },
                10.0,
            );
            assert_eq!(
                o,
                RestOutcome {
                    hours: 8,
                    interrupted: None
                }
            );
        }
    }

    #[test]
    fn unguarded_sleep_gets_ambushed_eventually() {
        let (mut s, _) = sim();
        let ambushed = (0..200)
            .filter(|_| {
                s.rest(
                    RestPlan {
                        sleep: 8,
                        ..Default::default()
                    },
                    1.0,
                )
                .interrupted
                    == Some(Interrupt::Ambush)
            })
            .count();
        // 1 - 0.88^8 is about 64%.
        assert!((100..160).contains(&ambushed), "{ambushed}");
    }

    #[test]
    fn sleep_heals_burn_and_rest_need() {
        let (mut s, p) = sim();
        s.needs.rest = 0.0;
        s.actor_mut(p).unwrap().vitals.stamina.burn(40.0);
        s.actor_mut(p).unwrap().vitals.mana = crate::vitals::Pool::full(100.0);
        s.rest(
            RestPlan {
                sleep: 2,
                guard: 2,
                repair: 0,
            },
            1.0,
        );
        let v = &s.actor(p).unwrap().vitals;
        assert_eq!(v.stamina.burnt, 15.0);
        assert_eq!(v.stamina.current, v.stamina.cap());
        assert_eq!(v.mana.burnt, 10.0);
        // 125 after the first hour (drain clamps at empty), 225 after the second, less 50 on guard.
        assert!((s.needs.rest - 175.0).abs() < 0.01, "{}", s.needs.rest);
        assert_eq!(s.clock.hour(), 13);
    }

    #[test]
    fn repair_restores_the_blade() {
        let (mut s, _) = sim();
        s.weapon_durability = 10.0;
        s.rest(
            RestPlan {
                repair: 2,
                guard: 2,
                ..Default::default()
            },
            1.0,
        );
        assert_eq!(s.weapon_durability, 60.0);
    }

    #[test]
    fn rejects_empty_and_oversized_plans() {
        let (mut s, _) = sim();
        assert_eq!(s.rest(RestPlan::default(), 1.0).hours, 0);
        assert_eq!(
            s.rest(
                RestPlan {
                    sleep: 13,
                    ..Default::default()
                },
                1.0
            )
            .hours,
            0
        );
    }

    const NIGHT: RestPlan = RestPlan {
        sleep: 6,
        guard: 0,
        repair: 0,
    };

    /// Tired, hurt and lying down at 22:00, `height` metres up.
    fn at_night(height: f32) -> (Sim, crate::ActorId) {
        let (mut s, p) = sim();
        s.clock = WorldClock { seconds: 22 * HOUR };
        s.needs.rest = 100.0;
        let a = s.actor_mut(p).unwrap();
        a.position[1] = height;
        a.vitals.health.drain(60.0);
        (s, p)
    }

    fn health(s: &Sim, p: crate::ActorId) -> f32 {
        s.actor(p).unwrap().vitals.health.current
    }

    #[test]
    fn a_cold_night_rests_less_than_one_by_a_fire() {
        let (mut open, a) = at_night(2.0);
        let (mut fire, b) = at_night(2.0);
        assert!(fire.build_fire());
        open.rest(NIGHT, 0.0);
        fire.rest(NIGHT, 0.0);
        assert!(health(&fire, b) > health(&open, a) + 20.0);
        assert!(fire.needs.rest > open.needs.rest + 200.0);
        assert!(fire.warmth > open.warmth);
    }

    #[test]
    fn a_bedroll_keeps_out_some_of_the_cold_and_the_inn_all_of_it() {
        let (mut ground, _) = at_night(2.0);
        let (mut roll, _) = at_night(2.0);
        assert!(roll.lay_bedroll());
        assert_eq!(roll.shelter(), Shelter::Bedroll);
        let (mut bed, p) = at_night(0.0);
        bed.actor_mut(p).unwrap().position = INN_BED;
        assert_eq!(bed.shelter(), Shelter::Bed);
        assert_eq!(bed.ambush_chance(NIGHT, 5.0), 0.0);
        for s in [&mut ground, &mut roll, &mut bed] {
            s.rest(NIGHT, 0.0);
        }
        assert!(roll.needs.rest > ground.needs.rest);
        assert_eq!(bed.warmth, crate::temperature::WARMTH_MAX);
        assert!(bed.needs.rest >= roll.needs.rest);
        assert_eq!(bed.lying_in, None, "up again afterwards");
    }

    #[test]
    fn sleeping_costs_food_and_water() {
        let (mut s, _) = at_night(0.0);
        s.rest(NIGHT, 0.0);
        assert!(s.needs.food < crate::needs::NEED_MAX);
        assert!(s.needs.drink < s.needs.food);
    }

    #[test]
    fn freezing_wakes_the_sleeper_alive() {
        let (mut s, p) = at_night(30.0);
        let o = s.rest(NIGHT, 0.0);
        assert_eq!(o.interrupted, Some(Interrupt::Cold));
        assert!(o.hours < NIGHT.sleep);
        assert!(health(&s, p) > 20.0, "{}", health(&s, p));
    }

    #[test]
    fn no_rest_with_a_living_bandit_close() {
        let (mut s, _) = at_night(0.0);
        let b = s.spawn(ActorKind::Bandit);
        s.actor_mut(b).unwrap().position = [ENEMY_RANGE - 1.0, 0.0, 0.0];
        let before = (s.clock, s.needs);
        let o = s.rest(NIGHT, 0.0);
        assert_eq!((o.hours, o.interrupted), (0, Some(Interrupt::Enemy)));
        assert_eq!((s.clock, s.needs), before);
        s.apply_hit(b, 999.0, 0.0);
        assert_eq!(s.rest(NIGHT, 0.0).hours, 6, "the dead are no trouble");
    }

    #[test]
    fn the_bedroll_is_laid_once_and_taken_up_in_reach() {
        let (mut s, p) = sim();
        let weight = s.inventory.weight();
        assert!(s.lay_bedroll());
        assert!(!s.lay_bedroll());
        assert_eq!(s.inventory.count(ItemId::Bedroll), 0);
        assert!(s.inventory.weight() < weight);
        s.actor_mut(p).unwrap().position = [9.0, 0.0, 0.0];
        assert!(!s.roll_up_bedroll(), "out of reach");
        s.actor_mut(p).unwrap().position = [0.0; 3];
        assert!(s.roll_up_bedroll());
        assert_eq!(s.bedroll, None);
        assert_eq!(s.inventory.weight(), weight);
    }
}
