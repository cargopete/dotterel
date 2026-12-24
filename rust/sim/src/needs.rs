use serde::{Deserialize, Serialize};

pub const NEED_MAX: f32 = 1000.0;
const LOW: f32 = 250.0;
// Game hours from full to empty.
const FOOD_HOURS: f32 = 72.0;
const DRINK_HOURS: f32 = 48.0;
const REST_HOURS: f32 = 40.0;

/// 1000 is sated, 0 is starving, parched or exhausted.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Needs {
    pub food: f32,
    pub drink: f32,
    pub rest: f32,
}

impl Default for Needs {
    fn default() -> Self {
        Self {
            food: NEED_MAX,
            drink: NEED_MAX,
            rest: NEED_MAX,
        }
    }
}

impl Needs {
    pub fn tick(&mut self, game_seconds: f32, food_mult: f32, drink_mult: f32) {
        let hours = game_seconds / 3600.0;
        let drop = |v: &mut f32, span: f32| *v = (*v - NEED_MAX / span * hours).max(0.0);
        drop(&mut self.food, FOOD_HOURS / food_mult);
        drop(&mut self.drink, DRINK_HOURS / drink_mult);
        drop(&mut self.rest, REST_HOURS);
    }

    /// Eight good hours of sleep from empty is a full night. `quality` is 1.0 for a good hour.
    pub fn sleep_hour(&mut self, quality: f32) {
        self.rest = (self.rest + NEED_MAX / 8.0 * quality).min(NEED_MAX);
    }

    pub fn hungry(&self) -> bool {
        self.food < LOW
    }

    pub fn thirsty(&self) -> bool {
        self.drink < LOW
    }

    pub fn tired(&self) -> bool {
        self.rest < LOW
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thirst_arrives_before_hunger() {
        let mut n = Needs::default();
        n.tick(37.0 * 3600.0, 1.0, 1.0);
        assert!(n.thirsty());
        assert!(!n.hungry());
    }
}
