use serde::{Deserialize, Serialize};

/// Fraction of every stamina spend that burns, lowering the cap until rest.
pub const STAMINA_BURN_FRACTION: f32 = 0.03;
pub const THIRST_BURN_MULTIPLIER: f32 = 3.0;
const STAMINA_REGEN_PER_S: f32 = 20.0;
const STAMINA_REGEN_DELAY_S: f32 = 0.8;
/// Once stamina is emptied, sprinting is refused until this fraction of the cap is back.
pub const SPRINT_RECOVER_FRACTION: f32 = 0.25;

/// A resource whose usable maximum is `max - burnt`.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Pool {
    pub current: f32,
    pub burnt: f32,
    pub max: f32,
}

impl Pool {
    pub fn full(max: f32) -> Self {
        Self {
            current: max,
            burnt: 0.0,
            max,
        }
    }

    pub fn cap(&self) -> f32 {
        (self.max - self.burnt).max(0.0)
    }

    pub fn burn(&mut self, amount: f32) {
        self.burnt = (self.burnt + amount).clamp(0.0, self.max);
        self.current = self.current.min(self.cap());
    }

    pub fn heal_burn(&mut self, amount: f32) {
        self.burnt = (self.burnt - amount).max(0.0);
    }

    pub fn restore(&mut self, amount: f32) {
        self.current = (self.current + amount).min(self.cap());
    }

    pub fn drain(&mut self, amount: f32) {
        self.current = (self.current - amount).max(0.0);
    }

    pub fn fill(&mut self) {
        self.current = self.cap();
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Vitals {
    pub health: Pool,
    pub stamina: Pool,
    pub mana: Pool,
    #[serde(skip)]
    since_spend: f32,
    /// Not saved: a load at empty stamina is winded again on the first sprint.
    #[serde(skip)]
    winded: bool,
}

impl Vitals {
    pub fn new(health: f32, stamina: f32, mana: f32) -> Self {
        Self {
            health: Pool::full(health),
            stamina: Pool::full(stamina),
            mana: Pool::full(mana),
            since_spend: STAMINA_REGEN_DELAY_S,
            winded: false,
        }
    }

    /// Any stamina left permits the action, so the last swing can overdraw to zero.
    pub fn spend_stamina(&mut self, amount: f32, burn_multiplier: f32) -> bool {
        if self.stamina.current <= 0.0 {
            return false;
        }
        self.stamina.drain(amount);
        self.stamina
            .burn(amount * STAMINA_BURN_FRACTION * burn_multiplier);
        self.since_spend = 0.0;
        self.winded |= self.stamina.current <= 0.0;
        true
    }

    /// Sprinting, unlike a single blow or dodge, stays refused for a while after exhaustion.
    /// Without that, a held sprint key flickers between running and walking as stamina trickles back.
    pub fn sprint(&mut self, amount: f32, burn_multiplier: f32) -> bool {
        self.winded |= self.stamina.current <= 0.0;
        !self.winded && self.spend_stamina(amount, burn_multiplier)
    }

    pub fn take_damage(&mut self, amount: f32) {
        self.health.drain(amount);
    }

    pub fn alive(&self) -> bool {
        self.health.current > 0.0
    }

    pub fn tick(&mut self, dt: f32, regen_mult: f32) {
        self.since_spend += dt;
        if self.since_spend >= STAMINA_REGEN_DELAY_S {
            self.stamina.restore(STAMINA_REGEN_PER_S * regen_mult * dt);
        }
        if self.stamina.current >= self.stamina.cap() * SPRINT_RECOVER_FRACTION {
            self.winded = false;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use proptest::prelude::*;

    #[test]
    fn spending_burns_three_percent() {
        let mut v = Vitals::new(100.0, 100.0, 0.0);
        assert!(v.spend_stamina(50.0, 1.0));
        assert!((v.stamina.burnt - 1.5).abs() < 1e-5);
        assert!((v.stamina.cap() - 98.5).abs() < 1e-5);
    }

    #[test]
    fn thirst_triples_the_burn() {
        let mut v = Vitals::new(100.0, 100.0, 0.0);
        v.spend_stamina(50.0, THIRST_BURN_MULTIPLIER);
        assert!((v.stamina.burnt - 4.5).abs() < 1e-5);
    }

    #[test]
    fn regen_waits_then_stops_at_cap() {
        let mut v = Vitals::new(100.0, 100.0, 0.0);
        v.spend_stamina(50.0, 1.0);
        v.tick(0.5, 1.0);
        assert_eq!(v.stamina.current, 50.0);
        for _ in 0..100 {
            v.tick(0.1, 1.0);
        }
        assert_eq!(v.stamina.current, v.stamina.cap());
    }

    #[test]
    fn empty_stamina_refuses() {
        let mut v = Vitals::new(100.0, 10.0, 0.0);
        assert!(v.spend_stamina(25.0, 1.0));
        assert!(!v.spend_stamina(1.0, 1.0));
    }

    #[test]
    fn exhaustion_locks_sprint_until_a_quarter_is_back() {
        let mut v = Vitals::new(100.0, 10.0, 0.0);
        assert!(v.sprint(25.0, 1.0));
        assert!(!v.sprint(0.1, 1.0));
        v.tick(0.9, 1.0 / 18.0);
        // A trickle is back: enough for a blow, not for running.
        assert!(v.stamina.current > 0.0 && v.stamina.current < v.stamina.cap() * 0.25);
        assert!(!v.sprint(0.1, 1.0));
        v.tick(0.5, 1.0);
        assert!(v.sprint(0.1, 1.0));
    }

    #[test]
    fn any_spend_that_empties_stamina_winds() {
        let mut v = Vitals::new(100.0, 10.0, 0.0);
        assert!(v.spend_stamina(25.0, 1.0));
        v.tick(0.9, 1.0 / 18.0);
        assert!(!v.sprint(0.1, 1.0));
        assert!(v.spend_stamina(0.1, 1.0), "only sprinting is locked");
    }

    proptest! {
        #[test]
        fn pool_invariants(ops in prop::collection::vec((0u8..5, 0.0f32..200.0), 0..64)) {
            let mut p = Pool::full(100.0);
            for (op, x) in ops {
                match op {
                    0 => p.burn(x),
                    1 => p.heal_burn(x),
                    2 => p.restore(x),
                    3 => p.drain(x),
                    _ => p.fill(),
                }
                prop_assert!(p.burnt >= 0.0 && p.burnt <= p.max);
                prop_assert!(p.current >= 0.0 && p.current <= p.cap());
            }
        }
    }
}
