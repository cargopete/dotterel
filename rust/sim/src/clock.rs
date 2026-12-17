use serde::{Deserialize, Serialize};

/// Game seconds per real second: one day is 72 real minutes.
pub const TIME_SCALE: f64 = 20.0;
pub const DAY: u64 = 86_400;
pub const HOUR: u64 = 3_600;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct WorldClock {
    pub seconds: u64,
}

impl WorldClock {
    pub fn starting() -> Self {
        Self { seconds: 9 * HOUR }
    }

    pub fn advance(&mut self, game_seconds: u64) {
        self.seconds += game_seconds;
    }

    pub fn day(&self) -> u64 {
        self.seconds / DAY + 1
    }

    pub fn hour(&self) -> u64 {
        self.seconds % DAY / HOUR
    }

    pub fn minute(&self) -> u64 {
        self.seconds % HOUR / 60
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rolls_over_midnight() {
        let mut c = WorldClock::starting();
        c.advance(15 * HOUR + 30 * 60);
        assert_eq!((c.day(), c.hour(), c.minute()), (2, 0, 30));
    }
}
