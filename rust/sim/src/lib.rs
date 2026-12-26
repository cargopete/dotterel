//! Game rules with no engine dependency. Godot only ever sees this through `gd_bridge`.

pub mod attacks;
mod character;
pub mod clock;
pub mod combat;
pub mod downed;
pub mod food;
pub mod inventory;
pub mod loot;
#[cfg(test)]
mod loot_world_tests;
pub mod modifiers;
pub mod needs;
pub mod party;
pub mod quest;
pub mod rest;
pub mod rng;
pub mod save;
pub mod savefile;
pub mod temperature;
pub mod vitals;
mod world;

pub use character::{PlayerCharacter, PlayerLook};
pub use world::{Actor, ActorId, ActorKind, Fire, HitOutcome, Sim, WEAPON_MAX};
