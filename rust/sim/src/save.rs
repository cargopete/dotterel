use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::Sim;
use crate::clock::WorldClock;
use crate::food::Effect;
use crate::inventory::{Inventory, LootBag};
use crate::needs::Needs;
use crate::quest::Journal;
use crate::rng::Rng;
use crate::temperature::WARMTH_MAX;
use crate::world::{Actor, ActorId, ActorKind, Fire, WEAPON_MAX};

#[derive(Debug, thiserror::Error)]
pub enum SaveError {
    #[error("encode: {0}")]
    Encode(#[from] ron::Error),
    #[error("decode: {0}")]
    Decode(#[from] ron::error::SpannedError),
}

/// Old variants stay forever and migrate forward on load. A shipped one only ever gains
/// `#[serde(default)]` fields; anything else needs a new variant.
#[derive(Serialize, Deserialize)]
enum SaveFile {
    V1(SaveV1),
    V2(Box<SaveV2>),
}

#[derive(Serialize, Deserialize)]
struct SaveV1 {
    clock: WorldClock,
    needs: Needs,
    actors: BTreeMap<ActorId, Actor>,
    next_id: ActorId,
}

#[derive(Serialize, Deserialize)]
struct SaveV2 {
    clock: WorldClock,
    needs: Needs,
    actors: BTreeMap<ActorId, Actor>,
    next_id: ActorId,
    inventory: Inventory,
    fires: Vec<Fire>,
    taken: BTreeSet<u32>,
    weapon_durability: f32,
    rng: Rng,
    /// Added after V2 shipped, so older V2 saves load warm.
    #[serde(default = "full_warmth")]
    warmth: f32,
    /// Absent from saves made before looting.
    #[serde(default)]
    loot: BTreeMap<u32, LootBag>,
    /// Absent while there is no buff or sickness, and from older saves.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    effects: BTreeMap<Effect, u64>,
    /// Absent while the bedroll is rolled up, and from older saves.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    bedroll: Option<[f32; 3]>,
    #[serde(default)]
    journal: Journal,
}

fn full_warmth() -> f32 {
    WARMTH_MAX
}

impl From<SaveV1> for SaveV2 {
    fn from(v: SaveV1) -> Self {
        Self {
            clock: v.clock,
            needs: v.needs,
            actors: v.actors,
            next_id: v.next_id,
            inventory: Inventory::starting(),
            fires: Vec::new(),
            taken: BTreeSet::new(),
            weapon_durability: WEAPON_MAX,
            rng: Rng::default(),
            warmth: WARMTH_MAX,
            loot: BTreeMap::new(),
            effects: BTreeMap::new(),
            bedroll: None,
            journal: Journal::default(),
        }
    }
}

pub fn to_string(sim: &Sim) -> Result<String, SaveError> {
    let file = SaveFile::V2(Box::new(SaveV2 {
        clock: sim.clock,
        needs: sim.needs,
        // Only P1 is saved until the format carries a second character, so their actor is left
        // out rather than loading back as a stray.
        actors: sim
            .actors
            .iter()
            .filter(|(id, _)| sim.index_of(**id).is_none_or(|i| i == 0))
            .map(|(id, a)| (*id, a.clone()))
            .collect(),
        next_id: sim.next_id,
        inventory: sim.inventory.clone(),
        fires: sim.fires.clone(),
        taken: sim.taken.clone(),
        weapon_durability: sim.weapon_durability,
        rng: sim.rng,
        warmth: sim.warmth,
        loot: sim.loot.clone(),
        effects: sim.effects.clone(),
        bedroll: sim.bedroll,
        journal: sim.journal.clone(),
    }));
    Ok(ron::ser::to_string_pretty(
        &file,
        ron::ser::PrettyConfig::default(),
    )?)
}

pub fn from_str(s: &str) -> Result<Sim, SaveError> {
    let v = match ron::from_str(s)? {
        SaveFile::V1(v1) => Box::new(SaveV2::from(v1)),
        SaveFile::V2(v2) => v2,
    };
    let mut sim = Sim {
        clock: v.clock,
        actors: v.actors,
        next_id: v.next_id,
        fires: v.fires,
        taken: v.taken,
        rng: v.rng,
        loot: v.loot,
        journal: v.journal,
        ..Sim::default()
    };
    let p1 = sim
        .actors
        .iter()
        .find(|(_, a)| a.kind == ActorKind::Player)
        .map_or(0, |(id, _)| *id);
    let c = &mut sim.players[0];
    c.actor = p1;
    c.needs = v.needs;
    c.inventory = v.inventory;
    c.weapon_durability = v.weapon_durability;
    c.warmth = v.warmth;
    c.effects = v.effects;
    c.bedroll = v.bedroll;
    Ok(sim)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ActorKind;
    use crate::attacks::AttackId;
    use crate::inventory::ItemId;

    #[test]
    fn round_trips() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        let d = sim.spawn(ActorKind::Dummy);
        sim.spend_stamina(p, 40.0);
        sim.strike(p, AttackId::PlayerSwing, d, None);
        sim.actor_mut(p).unwrap().position = [1.5, 2.0, -3.25];
        sim.build_fire();
        sim.pick_up(3, ItemId::Firewood);
        sim.inventory.drop_pack([1.0, 2.0, 3.0]);
        sim.rng.next_u64();
        sim.drop_item(false, ItemId::Water, 1);
        for _ in 0..50 {
            sim.tick(0.1);
        }
        let first = to_string(&sim).unwrap();
        let loaded = from_str(&first).unwrap();
        assert_eq!(to_string(&loaded).unwrap(), first);
        assert_eq!(loaded.next_id, sim.next_id);
    }

    #[test]
    fn v1_saves_migrate() {
        let mut old = Sim::default();
        let p = old.spawn(ActorKind::Player);
        old.actor_mut(p).unwrap().position = [4.0, 0.0, 4.0];
        let v1 = SaveFile::V1(SaveV1 {
            clock: old.clock,
            needs: old.needs,
            actors: old.actors.clone(),
            next_id: old.next_id,
        });
        let text = ron::to_string(&v1).unwrap();
        assert!(text.starts_with("V1("));
        let sim = from_str(&text).unwrap();
        assert_eq!(sim.player_position(), [4.0, 0.0, 4.0]);
        assert_eq!(sim.inventory, Inventory::starting());
        assert!(to_string(&sim).unwrap().starts_with("V2("));
    }

    #[test]
    fn warmth_is_saved_and_old_saves_load_warm() {
        let mut sim = Sim::default();
        sim.players[0].warmth = 37.5;
        sim.spawn(ActorKind::Player);
        let text = to_string(&sim).unwrap();
        assert_eq!(from_str(&text).unwrap().warmth, 37.5);
        let old: String = text
            .lines()
            .filter(|l| !l.trim_start().starts_with("warmth:"))
            .collect::<Vec<_>>()
            .join("\n");
        assert_ne!(old, text);
        assert_eq!(from_str(&old).unwrap().warmth, WARMTH_MAX);
    }

    #[test]
    fn saves_from_before_looting_still_load() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        let new = to_string(&sim).unwrap();
        let old = new.replace("    loot: {},\n", "");
        assert_ne!(old, new);
        let loaded = from_str(&old).unwrap();
        assert!(loaded.loot.is_empty());
        assert_eq!(loaded.inventory, sim.inventory);
    }

    #[test]
    fn every_survival_field_survives_a_load() {
        let mut sim = Sim::default();
        let p = sim.spawn(ActorKind::Player);
        let b = sim.spawn(ActorKind::Bandit);
        sim.apply_hit(b, 999.0, 0.0);
        let now = sim.clock.seconds;
        sim.inventory.add_at(ItemId::RawMeat, 1, now);
        sim.pick_up(3, ItemId::Berries);
        sim.build_fire();
        sim.actor_mut(p).unwrap().position = [1.0, 0.0, 1.0];
        assert!(sim.lay_bedroll());
        sim.effects.insert(Effect::Warmed, now + 60);
        sim.warmth = 41.0;
        sim.needs.rest = 123.0;

        let loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.clock, sim.clock);
        assert_eq!(loaded.needs, sim.needs);
        assert_eq!(loaded.warmth, sim.warmth);
        assert_eq!(loaded.inventory, sim.inventory);
        assert_eq!(loaded.loot, sim.loot);
        assert_eq!(loaded.taken, sim.taken);
        assert_eq!(loaded.effects, sim.effects);
        assert_eq!(loaded.fires, sim.fires);
        assert_eq!(loaded.bedroll, Some([1.0, 0.0, 1.0]));
    }

    #[test]
    fn rejects_garbage() {
        assert!(from_str("V9(())").is_err());
    }
}
