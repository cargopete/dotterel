use crate::food::Effect;
use crate::inventory::{DodgePenalty, Inventory, pack};
use crate::needs::Needs;
use crate::temperature::Thermal;
use crate::vitals::THIRST_BURN_MULTIPLIER;

const ENCUMBERED_LOAD: f32 = 0.75;
const OVERLOADED_SPEED: f32 = 0.6;

/// Everything the player's statuses do, folded into one place every system reads.
#[derive(Debug, Clone, PartialEq)]
pub struct Modifiers {
    pub stamina_burn: f32,
    pub stamina_regen: f32,
    pub food_drain: f32,
    pub drink_drain: f32,
    pub health_drain_per_s: f32,
    pub move_speed: f32,
    pub dodge_speed: f32,
    pub dodge_iframes: bool,
    pub statuses: Vec<&'static str>,
}

impl Default for Modifiers {
    fn default() -> Self {
        Self {
            stamina_burn: 1.0,
            stamina_regen: 1.0,
            food_drain: 1.0,
            drink_drain: 1.0,
            health_drain_per_s: 0.0,
            move_speed: 1.0,
            dodge_speed: 1.0,
            dodge_iframes: true,
            statuses: Vec::new(),
        }
    }
}

pub fn player(needs: &Needs, thermal: Thermal, inv: &Inventory) -> Modifiers {
    let mut m = Modifiers::default();
    if needs.thirsty() {
        m.stamina_burn *= THIRST_BURN_MULTIPLIER;
        m.statuses.push("Thirsty");
    }
    if needs.hungry() {
        m.stamina_regen *= 0.5;
        m.statuses.push("Hungry");
    }
    if needs.tired() {
        m.stamina_regen *= 0.75;
        m.statuses.push("Tired");
    }
    match thermal {
        Thermal::Comfortable => {}
        Thermal::Cold => {
            m.food_drain *= 1.5;
            m.stamina_regen *= 0.75;
            m.statuses.push("Cold");
        }
        Thermal::Freezing => {
            m.food_drain *= 2.0;
            m.stamina_burn *= 2.0;
            m.health_drain_per_s = 0.3;
            m.statuses.push("Freezing");
        }
        Thermal::Hot => {
            m.drink_drain *= 2.0;
            m.statuses.push("Hot");
        }
    }
    if let Some(p) = inv.worn() {
        let def = pack(p.id);
        m.stamina_regen *= def.stamina_regen;
        m.move_speed *= def.move_speed;
        match def.dodge {
            DodgePenalty::Free => {}
            DodgePenalty::Slowed => m.dodge_speed *= 0.75,
            DodgePenalty::NoIFrames => {
                m.dodge_speed *= 0.75;
                m.dodge_iframes = false;
            }
        }
    }
    if inv.load_fraction() > ENCUMBERED_LOAD {
        m.move_speed *= 0.85;
        m.statuses.push("Encumbered");
    }
    if inv.overloaded() {
        m.move_speed *= OVERLOADED_SPEED;
        m.statuses.push("Overloaded");
    }
    m
}

/// Folds in what the last meals left behind. `Warmed` also raises the felt temperature.
pub fn apply(m: &mut Modifiers, effect: Effect) {
    match effect {
        Effect::Warmed => {}
        Effect::Invigorated => m.stamina_regen *= 1.25,
        Effect::Sick => {
            m.stamina_regen *= 0.5;
            m.food_drain *= 1.5;
            m.drink_drain *= 1.5;
        }
    }
    m.statuses.push(effect.as_str());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pack_costs_your_iframes() {
        let mut inv = Inventory::starting();
        let worn = player(&Needs::default(), Thermal::Comfortable, &inv);
        assert!(!worn.dodge_iframes);
        inv.drop_pack([0.0; 3]);
        let free = player(&Needs::default(), Thermal::Comfortable, &inv);
        assert!(free.dodge_iframes);
        assert!(free.move_speed > worn.move_speed);
        assert!(free.stamina_regen > worn.stamina_regen);
    }

    #[test]
    fn overload_slows_movement() {
        let mut inv = Inventory::starting();
        inv.drop_pack([0.0; 3]);
        let light = player(&Needs::default(), Thermal::Comfortable, &inv);
        while inv.add(crate::inventory::ItemId::Water, 1) && !inv.overloaded() {}
        assert!(!inv.overloaded(), "whole kilos stop exactly at the limit");
        inv.pouch.items.insert(crate::inventory::ItemId::Water, 9);
        let heavy = player(&Needs::default(), Thermal::Comfortable, &inv);
        assert!(heavy.move_speed < light.move_speed);
        assert_eq!(heavy.statuses, ["Overloaded"]);
    }

    #[test]
    fn thirsty_and_freezing_stack() {
        let needs = Needs {
            drink: 0.0,
            ..Needs::default()
        };
        let m = player(&needs, Thermal::Freezing, &Inventory::starting());
        assert_eq!(m.stamina_burn, 6.0);
        assert_eq!(m.statuses, ["Thirsty", "Freezing"]);
    }
}
