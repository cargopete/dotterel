use std::f32::consts::TAU;

use crate::clock::{DAY, HOUR, WorldClock};

pub const BASE_C: f32 = 10.0;
pub const DAILY_SWING_C: f32 = 9.0;
/// Exaggerated lapse rate so a 15 m hill is noticeably colder at night.
pub const LAPSE_C_PER_M: f32 = 0.3;
pub const FIRE_WARMTH_C: f32 = 15.0;
/// Warmer than this is `Hot`.
pub const HOT_C: f32 = 28.0;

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

pub fn felt(ambient: f32, near_fire: bool) -> f32 {
    if near_fire {
        ambient + FIRE_WARMTH_C
    } else {
        ambient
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
            thermal(felt(ambient(&at(3), 10.0), true)),
            Thermal::Comfortable
        );
    }
}
