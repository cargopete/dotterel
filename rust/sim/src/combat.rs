use serde::{Deserialize, Serialize};

pub const STABILITY_MAX: f32 = 100.0;
pub const STAGGER_BELOW: f32 = 50.0;
const REGEN_DELAY_S: f32 = 2.0;
const REGEN_PER_S: f32 = 15.0;
const STAGGER_WINDOW_S: f64 = 8.0;
const STAGGERS_FOR_KNOCKDOWN: usize = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reaction {
    Flinch,
    Stagger,
    Knockdown,
}

impl Reaction {
    pub fn as_str(self) -> &'static str {
        match self {
            Reaction::Flinch => "flinch",
            Reaction::Stagger => "stagger",
            Reaction::Knockdown => "knockdown",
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
    fn regen_waits_for_delay() {
        let mut s = Stability::default();
        s.take_impact(40.0, 0.0, true);
        s.tick(1.9);
        assert_eq!(s.value, 60.0);
        s.tick(0.2);
        assert!(s.value > 60.0);
    }
}
