use crate::Sim;
use crate::clock::HOUR;
use crate::world::WEAPON_MAX;

pub const MAX_REST_HOURS: u32 = 12;
const AMBUSH_PER_HOUR: f64 = 0.12;
const SLEEP_HEALS_BURNT_STAMINA: f32 = 0.125;
const SLEEP_HEALS_BURNT_HEALTH: f32 = 0.05;
const SLEEP_RESTORES_HEALTH: f32 = 0.10;
const SLEEP_BURNS_MANA: f32 = 0.05;
const MANA_BURN_LIMIT: f32 = 0.5;
const REPAIR_PER_HOUR: f32 = 25.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct RestPlan {
    pub sleep: u32,
    pub guard: u32,
    pub repair: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RestOutcome {
    pub hours: u32,
    pub ambushed: bool,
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
    pub fn rest(&mut self, plan: RestPlan, danger: f64) -> RestOutcome {
        let mut outcome = RestOutcome {
            hours: 0,
            ambushed: false,
        };
        if plan.total() == 0 || plan.total() > MAX_REST_HOURS {
            return outcome;
        }
        let p = plan.ambush_chance(danger, self.near_fire());
        let hours = std::iter::repeat_n(Activity::Sleep, plan.sleep as usize)
            .chain(std::iter::repeat_n(Activity::Repair, plan.repair as usize))
            .chain(std::iter::repeat_n(Activity::Guard, plan.guard as usize));
        for activity in hours {
            self.rest_hour(activity);
            outcome.hours += 1;
            if activity != Activity::Guard && self.rng.chance(p) {
                outcome.ambushed = true;
                break;
            }
        }
        if let Some(pl) = self.player_mut() {
            pl.vitals.stamina.fill();
            pl.vitals.mana.fill();
        }
        outcome
    }

    fn rest_hour(&mut self, activity: Activity) {
        self.pass_time(HOUR);
        match activity {
            Activity::Sleep => {
                self.needs.sleep_hour();
                if let Some(p) = self.player_mut() {
                    let v = &mut p.vitals;
                    v.stamina
                        .heal_burn(v.stamina.max * SLEEP_HEALS_BURNT_STAMINA);
                    v.health.heal_burn(v.health.max * SLEEP_HEALS_BURNT_HEALTH);
                    v.health.restore(v.health.max * SLEEP_RESTORES_HEALTH);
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
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ActorKind;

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
                    ambushed: false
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
                .ambushed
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
}
