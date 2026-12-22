use serde::{Deserialize, Serialize};

pub const STABILITY_MAX: f32 = 100.0;
pub const STAGGER_BELOW: f32 = 50.0;
const REGEN_DELAY_S: f32 = 2.0;
const REGEN_PER_S: f32 = 15.0;
const STAGGER_WINDOW_S: f64 = 8.0;
const STAGGERS_FOR_KNOCKDOWN: usize = 3;

pub const GUARD_MAX: f32 = 50.0;
const GUARD_REGEN_DELAY_S: f32 = 2.0;
const GUARD_REGEN_PER_S: f32 = 25.0;
/// A guard raised this recently turns the blow aside instead of soaking it.
pub const PARRY_WINDOW_S: f32 = 0.2;
/// The guard has to have been down this long first, so tapping it is not a defence.
pub const PARRY_REST_S: f32 = 0.5;
/// What a parry does to the attacker's stability: enough to stagger from full.
pub const PARRY_IMPACT: f32 = 60.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reaction {
    Flinch,
    Stagger,
    Knockdown,
    /// Soaked by the guard, no health lost.
    Block,
    /// The guard gives way: the blow goes through and the defender reels.
    GuardBreak,
    /// Turned aside at the last moment; the attacker staggers.
    Parry,
    /// As `Parry`, and the attacker goes down.
    ParryKnockdown,
}

impl Reaction {
    pub fn as_str(self) -> &'static str {
        match self {
            Reaction::Flinch => "flinch",
            Reaction::Stagger => "stagger",
            Reaction::Knockdown => "knockdown",
            Reaction::Block => "block",
            Reaction::GuardBreak => "guard_break",
            Reaction::Parry => "parry",
            Reaction::ParryKnockdown => "parry+knockdown",
        }
    }
}

/// A raised guard facing the blow, timed by the engine because the sim only ticks at 10 Hz.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Defence {
    /// Seconds the guard has been up.
    pub held_s: f32,
    /// Seconds it was down before that.
    pub rested_s: f32,
}

impl Defence {
    pub fn parries(&self) -> bool {
        self.held_s <= PARRY_WINDOW_S && self.rested_s >= PARRY_REST_S
    }
}

/// Blocked impact drains this instead of stability. A broken guard stays empty until it has had
/// time to recover, so holding it up forever is not a defence.
#[derive(Debug, Clone, PartialEq)]
pub struct Guard {
    pub value: f32,
    since_hit: f32,
}

impl Default for Guard {
    fn default() -> Self {
        Self {
            value: GUARD_MAX,
            since_hit: GUARD_REGEN_DELAY_S,
        }
    }
}

impl Guard {
    pub fn soak(&mut self, impact: f32) -> Reaction {
        self.since_hit = 0.0;
        self.value -= impact;
        if self.value <= 0.0 {
            self.value = 0.0;
            return Reaction::GuardBreak;
        }
        Reaction::Block
    }

    pub fn tick(&mut self, dt: f32) {
        self.since_hit += dt;
        if self.since_hit >= GUARD_REGEN_DELAY_S {
            self.value = (self.value + GUARD_REGEN_PER_S * dt).min(GUARD_MAX);
        }
    }
}

/// Impact drains this; a knockdown refills it, so skilled play holds a target between 1 and 50.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Stability {
    pub value: f32,
    #[serde(skip)]
    since_hit: f32,
    #[serde(skip)]
    staggers: Vec<f64>,
}

impl Default for Stability {
    fn default() -> Self {
        Self {
            value: STABILITY_MAX,
            since_hit: REGEN_DELAY_S,
            staggers: Vec::new(),
        }
    }
}

impl Stability {
    /// `counts_staggers` is the enemy-only rule: three staggers inside the window knock down.
    pub fn take_impact(&mut self, impact: f32, now: f64, counts_staggers: bool) -> Reaction {
        self.since_hit = 0.0;
        self.value -= impact;
        if self.value <= 0.0 {
            return self.knockdown();
        }
        if self.value >= STAGGER_BELOW {
            return Reaction::Flinch;
        }
        if counts_staggers {
            self.staggers.retain(|t| now - t < STAGGER_WINDOW_S);
            self.staggers.push(now);
            if self.staggers.len() >= STAGGERS_FOR_KNOCKDOWN {
                return self.knockdown();
            }
        }
        Reaction::Stagger
    }

    fn knockdown(&mut self) -> Reaction {
        self.value = STABILITY_MAX;
        self.staggers.clear();
        Reaction::Knockdown
    }

    pub fn tick(&mut self, dt: f32) {
        self.since_hit += dt;
        if self.since_hit >= REGEN_DELAY_S {
            self.value = (self.value + REGEN_PER_S * dt).min(STABILITY_MAX);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use Reaction::*;

    fn hits(s: &mut Stability, impacts: &[(f32, f64)], counts: bool) -> Vec<Reaction> {
        impacts
            .iter()
            .map(|&(i, t)| s.take_impact(i, t, counts))
            .collect()
    }

    #[test]
    fn drains_to_knockdown_and_refills() {
        let mut s = Stability::default();
        let r = hits(
            &mut s,
            &[(30.0, 0.0), (30.0, 1.0), (30.0, 2.0), (30.0, 3.0)],
            false,
        );
        assert_eq!(r, [Flinch, Stagger, Stagger, Knockdown]);
        assert_eq!(s.value, STABILITY_MAX);
    }

    #[test]
    fn three_staggers_in_window_knock_down_enemies_only() {
        let light = [(55.0, 0.0), (5.0, 1.0), (5.0, 2.0)];
        assert_eq!(
            hits(&mut Stability::default(), &light, true),
            [Stagger, Stagger, Knockdown]
        );
        assert_eq!(
            hits(&mut Stability::default(), &light, false),
            [Stagger, Stagger, Stagger]
        );
    }

    #[test]
    fn staggers_outside_window_do_not_count() {
        let spaced = [(55.0, 0.0), (1.0, 5.0), (1.0, 9.0)];
        assert_eq!(
            hits(&mut Stability::default(), &spaced, true),
            [Stagger, Stagger, Stagger]
        );
    }

    #[test]
    fn guard_soaks_then_breaks_and_stays_broken() {
        let mut g = Guard::default();
        assert_eq!(g.soak(35.0), Block);
        assert_eq!(g.value, 15.0);
        assert_eq!(g.soak(35.0), GuardBreak);
        assert_eq!(g.soak(1.0), GuardBreak);
        for _ in 0..50 {
            g.tick(0.1);
        }
        assert_eq!(g.value, GUARD_MAX);
    }

    #[test]
    fn guard_regen_waits_for_delay() {
        let mut g = Guard::default();
        g.soak(35.0);
        g.tick(1.9);
        assert_eq!(g.value, 15.0);
        g.tick(0.2);
        assert_eq!(g.value, 20.0);
    }

    #[test]
    fn only_a_fresh_rested_guard_parries() {
        let parries = |held_s, rested_s| Defence { held_s, rested_s }.parries();
        assert!(parries(0.1, 5.0));
        assert!(!parries(0.3, 5.0), "too early is a plain block");
        assert!(!parries(0.1, 0.1), "tapping is not a parry");
    }

    #[test]
    fn regen_waits_for_delay() {
        let mut s = Stability::default();
        s.take_impact(40.0, 0.0, true);
        s.tick(1.9);
        assert_eq!(s.value, 60.0);
        s.tick(0.2);
        assert!(s.value > 60.0);
    }
}
