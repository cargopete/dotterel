use std::f32::consts::TAU;

use crate::clock::{DAY, HOUR, WorldClock};

pub const BASE_C: f32 = 10.0;
pub const DAILY_SWING_C: f32 = 9.0;
/// Exaggerated lapse rate so a 15 m hill is noticeably colder at night.
pub const LAPSE_C_PER_M: f32 = 0.3;
pub const FIRE_WARMTH_C: f32 = 15.0;
/// A fire gives its full heat this close, fading to nothing at `FIRE_RANGE`.
pub const FIRE_FULL_RANGE: f32 = 2.0;
pub const FIRE_RANGE: f32 = 4.0;

/// Warmer than this is `Hot`.
pub const HOT_C: f32 = 28.0;

pub const WARMTH_MAX: f32 = 100.0;
// Warmth per game hour.
const COLD_LOSS: f32 = 15.0;
const FREEZING_LOSS: f32 = 40.0;
const RECOVERY: f32 = 30.0;
const FIRE_RECOVERY: f32 = 120.0;

/// Degrees added by one lit fire `distance` metres away.
pub fn fire_heat(distance: f32) -> f32 {
    let share = (FIRE_RANGE - distance) / (FIRE_RANGE - FIRE_FULL_RANGE);
    FIRE_WARMTH_C * share.clamp(0.0, 1.0)
}

/// The body's warmth after `game_seconds` in these conditions. It drains while cold and comes
/// back when comfortable, much faster by a fire.
pub fn warm(warmth: f32, thermal: Thermal, fire_heat: f32, game_seconds: f32) -> f32 {
    let per_hour = match thermal {
        Thermal::Freezing => -FREEZING_LOSS,
        Thermal::Cold => -COLD_LOSS,
        Thermal::Comfortable | Thermal::Hot => {
            RECOVERY + (FIRE_RECOVERY - RECOVERY) * fire_heat / FIRE_WARMTH_C
        }
    };
    (warmth + per_hour * game_seconds / HOUR as f32).clamp(0.0, WARMTH_MAX)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Thermal {
    Freezing,
    Cold,
    Comfortable,
    Hot,
}

/// Warmest at 15:00, coldest at 03:00.
pub fn ambient(clock: &WorldClock, altitude: f32) -> f32 {
    let hour = (clock.seconds % DAY) as f32 / HOUR as f32;
    let phase = (hour - 9.0) / 24.0 * TAU;
    BASE_C + DAILY_SWING_C * phase.sin() - LAPSE_C_PER_M * altitude.max(0.0)
}

pub fn felt(ambient: f32, fire_heat: f32) -> f32 {
    ambient + fire_heat
}

impl Thermal {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Freezing => "Freezing",
            Self::Cold => "Cold",
            Self::Comfortable => "Comfortable",
            Self::Hot => "Hot",
        }
    }
}

pub fn thermal(felt: f32) -> Thermal {
    match felt {
        t if t < 0.0 => Thermal::Freezing,
        t if t < 6.0 => Thermal::Cold,
        t if t > HOT_C => Thermal::Hot,
        _ => Thermal::Comfortable,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(hour: u64) -> WorldClock {
        WorldClock {
            seconds: hour * HOUR,
        }
    }

    #[test]
    fn nights_are_cold_and_hills_colder() {
        assert!((ambient(&at(15), 0.0) - 19.0).abs() < 0.01);
        assert!((ambient(&at(3), 0.0) - 1.0).abs() < 0.01);
        assert_eq!(thermal(ambient(&at(3), 10.0)), Thermal::Freezing);
        assert_eq!(
            thermal(felt(ambient(&at(3), 10.0), fire_heat(0.0))),
            Thermal::Comfortable
        );
    }

    #[test]
    fn fire_heat_falls_off_with_distance() {
        assert_eq!(fire_heat(0.0), FIRE_WARMTH_C);
        assert_eq!(fire_heat(FIRE_FULL_RANGE), FIRE_WARMTH_C);
        assert_eq!(fire_heat(3.0), FIRE_WARMTH_C * 0.5);
        assert_eq!(fire_heat(FIRE_RANGE), 0.0);
        assert_eq!(fire_heat(50.0), 0.0);
    }

    #[test]
    fn warmth_drains_in_the_cold_and_returns_fastest_by_a_fire() {
        let hour = HOUR as f32;
        assert_eq!(warm(100.0, Thermal::Cold, 0.0, hour), 85.0);
        assert_eq!(warm(100.0, Thermal::Freezing, 0.0, hour), 60.0);
        assert_eq!(warm(10.0, Thermal::Comfortable, 0.0, hour), 40.0);
        assert_eq!(
            warm(10.0, Thermal::Comfortable, FIRE_WARMTH_C, 0.5 * hour),
            70.0
        );
        assert_eq!(warm(5.0, Thermal::Freezing, 0.0, hour), 0.0);
        assert_eq!(warm(95.0, Thermal::Hot, 0.0, hour), WARMTH_MAX);
    }
}
