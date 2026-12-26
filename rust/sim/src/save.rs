use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::character::{PlayerCharacter, PlayerLook};
use crate::clock::WorldClock;
use crate::downed::Downed;
use crate::food::Effect;
use crate::inventory::{Inventory, LootBag};
use crate::needs::Needs;
use crate::quest::Journal;
use crate::rng::Rng;
use crate::temperature::WARMTH_MAX;
use crate::world::{Actor, ActorId, ActorKind, Fire, Sim, WEAPON_MAX};

#[derive(Debug, thiserror::Error)]
pub enum SaveError {
    #[error("encode: {0}")]
    Encode(#[from] ron::Error),
    #[error("decode: {0}")]
    Decode(#[from] ron::error::SpannedError),
    #[error("decode: the players do not match the actors")]
    Players,
}

/// Old variants stay forever and migrate forward on load. A shipped one only ever gains
/// `#[serde(default)]` fields; anything else needs a new variant.
#[derive(Serialize, Deserialize)]
enum SaveFile {
    V1(SaveV1),
    V2(Box<SaveV2>),
    /// Written once there is a second character; a solo game stays V2, which older builds read.
    V3(Box<SaveV3>),
}

#[derive(Serialize, Deserialize)]
struct SaveV3 {
    clock: WorldClock,
    actors: BTreeMap<ActorId, Actor>,
    next_id: ActorId,
    /// P1 first. Each one's vitals and position are on their actor.
    players: Vec<PlayerCharacterSave>,
    fires: Vec<Fire>,
    taken: BTreeSet<u32>,
    rng: Rng,
    loot: BTreeMap<u32, LootBag>,
    journal: Journal,
}

#[derive(Serialize, Deserialize)]
struct PlayerCharacterSave {
    actor: ActorId,
    name: String,
    look: PlayerLook,
    needs: Needs,
    inventory: Inventory,
    weapon_durability: f32,
    warmth: f32,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    effects: BTreeMap<Effect, u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    bedroll: Option<[f32; 3]>,
    /// Seconds of bleed-out left to a downed player.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    downed: Option<f32>,
}

impl From<&PlayerCharacter> for PlayerCharacterSave {
    fn from(c: &PlayerCharacter) -> Self {
        Self {
            actor: c.actor,
            name: c.name.clone(),
            look: c.look,
            needs: c.needs,
            inventory: c.inventory.clone(),
            weapon_durability: c.weapon_durability,
            warmth: c.warmth,
            effects: c.effects.clone(),
            bedroll: c.bedroll,
            downed: c.downed.map(|d| d.left),
        }
    }
}

impl PlayerCharacterSave {
    /// Who is at the controls is not saved: only P1 is in the game until the others join again.
    fn restore(self, joined: bool) -> PlayerCharacter {
        PlayerCharacter {
            needs: self.needs,
            inventory: self.inventory,
            weapon_durability: self.weapon_durability,
            warmth: self.warmth,
            effects: self.effects,
            bedroll: self.bedroll,
            downed: self.downed.map(Downed::new),
            joined,
            ..PlayerCharacter::new(self.actor, self.look, &self.name)
        }
    }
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
    let file = if sim.players.len() > 1 {
        SaveFile::V3(Box::new(SaveV3 {
            clock: sim.clock,
            actors: sim.actors.clone(),
            next_id: sim.next_id,
            players: sim.players.iter().map(PlayerCharacterSave::from).collect(),
            fires: sim.fires.clone(),
            taken: sim.taken.clone(),
            rng: sim.rng,
            loot: sim.loot.clone(),
            journal: sim.journal.clone(),
        }))
    } else {
        SaveFile::V2(Box::new(SaveV2 {
            clock: sim.clock,
            needs: sim.needs,
            actors: sim.actors.clone(),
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
        }))
    };
    Ok(ron::ser::to_string_pretty(
        &file,
        ron::ser::PrettyConfig::default(),
    )?)
}

pub fn from_str(s: &str) -> Result<Sim, SaveError> {
    let mut sim = match ron::from_str(s)? {
        SaveFile::V1(v1) => solo(SaveV2::from(v1)),
        SaveFile::V2(v2) => solo(*v2),
        SaveFile::V3(v3) => party(*v3)?,
    };
    sim.ensure_bedroll();
    Ok(sim)
}

fn solo(v: SaveV2) -> Sim {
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
    sim
}

fn party(v: SaveV3) -> Result<Sim, SaveError> {
    // P1 may not have spawned yet; anyone added after has an actor of their own.
    let mut seen = BTreeSet::new();
    let fits = !v.players.is_empty()
        && v.players.iter().enumerate().all(|(i, c)| {
            let spawned = v
                .actors
                .get(&c.actor)
                .is_some_and(|a| a.kind == ActorKind::Player);
            seen.insert(c.actor) && (spawned || (i == 0 && c.actor == 0))
        });
    if !fits {
        return Err(SaveError::Players);
    }
    Ok(Sim {
        clock: v.clock,
        actors: v.actors,
        next_id: v.next_id,
        players: v
            .players
            .into_iter()
            .enumerate()
            .map(|(i, c)| c.restore(i == 0))
            .collect(),
        fires: v.fires,
        taken: v.taken,
        rng: v.rng,
        loot: v.loot,
        journal: v.journal,
        ..Sim::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ActorKind;
    use crate::attacks::AttackId;
    use crate::inventory::{ItemId, POUCH_CAPACITY};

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
    fn a_save_from_before_the_bedroll_gets_one() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        assert!(sim.inventory.take(ItemId::Bedroll, 1));
        let loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.inventory.count(ItemId::Bedroll), 1);

        // A full pouch sends it to the worn pack.
        assert!(sim.inventory.pouch.weight() > 0.0);
        while sim.inventory.pouch.weight() < POUCH_CAPACITY - 0.5 {
            sim.inventory.pouch.add(ItemId::Water, 1);
        }
        let loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert!(loaded.inventory.pouch.weight() <= POUCH_CAPACITY);
        assert_eq!(loaded.inventory.count(ItemId::Bedroll), 1);
    }

    #[test]
    fn a_load_never_makes_a_second_bedroll() {
        let mut laid = Sim::default();
        laid.spawn(ActorKind::Player);
        assert!(laid.lay_bedroll());
        let mut thrown = Sim::default();
        thrown.spawn(ActorKind::Player);
        assert!(thrown.drop_item(true, ItemId::Bedroll, 1));
        let mut left_behind = Sim::default();
        left_behind.spawn(ActorKind::Player);
        left_behind.inventory.drop_pack([9.0, 0.0, 9.0]);
        for sim in [laid, thrown, left_behind] {
            let text = to_string(&sim).unwrap();
            assert_eq!(to_string(&from_str(&text).unwrap()).unwrap(), text);
        }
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
    fn what_p2_picked_up_survives_a_load() {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        let p2 = sim.add_player("Player 2");
        assert!(sim.pick_up_for(p2, 7, ItemId::Berries));
        let loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert!(loaded.taken.contains(&7), "the pickup stays gone");
        let held: u32 = loaded
            .players
            .iter()
            .map(|c| c.inventory.count(ItemId::Berries))
            .sum();
        assert_eq!(held, 1, "so someone must still have it");
    }

    const V1_FIXTURE: &str = include_str!("../fixtures/saves/v1-0ca6270.ron");
    const V2_FIXTURE: &str = include_str!("../fixtures/saves/main-f5fdd79.ron");
    const V3_FIXTURE: &str = include_str!("../fixtures/saves/coop-v3.ron");

    #[test]
    fn the_v1_fixture_loads_solo() {
        let sim = from_str(V1_FIXTURE).unwrap();
        assert_eq!(sim.clock.seconds, 32500);
        assert_eq!(sim.player_position(), [1.5, 0.5, -3.25]);
        assert_eq!(sim.players.len(), 1);
        assert!(to_string(&sim).unwrap().starts_with("V2("));
    }

    #[test]
    fn a_v2_save_from_main_stays_byte_for_byte() {
        let sim = from_str(V2_FIXTURE).unwrap();
        assert_eq!(sim.players.len(), 1);
        assert_eq!(to_string(&sim).unwrap(), V2_FIXTURE);
    }

    #[test]
    fn the_v3_fixture_loads_and_writes_back_unchanged() {
        let sim = from_str(V3_FIXTURE).unwrap();
        assert_eq!(to_string(&sim).unwrap(), V3_FIXTURE);
        let p2 = &sim.players[1];
        assert_eq!((p2.name.as_str(), p2.look), ("Player 2", PlayerLook(1)));
        assert_eq!(p2.inventory.count(ItemId::Berries), 1);
        assert_eq!(p2.inventory.dropped_at(), Some([4.0, 0.5, -3.25]));
    }

    /// P1, and P2 with something changed in every field a character owns.
    fn party_of_two() -> (Sim, ActorId) {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        let p2 = sim.add_player("Elia");
        sim.actor_mut(p2).unwrap().position = [6.0, 1.0, 2.0];
        assert!(sim.lay_bedroll_for(p2));
        assert!(sim.pick_up_for(p2, 7, ItemId::Berries));
        assert!(sim.drop_pack_for(p2));
        sim.apply_hit(p2, 30.0, 0.0);
        let c = &mut sim.players[1];
        c.needs.food = 640.0;
        c.warmth = 61.0;
        c.weapon_durability = 42.0;
        c.effects.insert(Effect::Warmed, 40_000);
        (sim, p2)
    }

    #[test]
    fn p2_rejoins_as_they_were_saved() {
        let (sim, p2) = party_of_two();
        let text = to_string(&sim).unwrap();
        assert!(text.starts_with("V3("));
        let mut loaded = from_str(&text).unwrap();
        assert!(!loaded.players[1].joined, "not in play until they join");
        assert_eq!(to_string(&loaded).unwrap(), text, "kept by a solo session");

        assert_eq!(loaded.add_player("ignored"), p2);
        assert_eq!(loaded.players.len(), 2);
        let (was, is) = (&sim.players[1], &loaded.players[1]);
        assert!(is.joined);
        assert_eq!((&is.name, is.look), (&was.name, was.look));
        assert_eq!(is.inventory, was.inventory);
        assert_eq!(is.needs, was.needs);
        assert_eq!(is.warmth, was.warmth);
        assert_eq!(is.weapon_durability, was.weapon_durability);
        assert_eq!(is.effects, was.effects);
        assert_eq!(is.bedroll, was.bedroll);
        let body = |s: &Sim| {
            let a = s.actor(p2).unwrap();
            let v = &a.vitals;
            (a.position, v.health, v.stamina, v.mana)
        };
        assert_eq!(body(&loaded), body(&sim));
    }

    #[test]
    fn a_load_does_not_revive_p2() {
        let (mut sim, p2) = party_of_two();
        sim.apply_hit(p2, 999.0, 0.0);
        let mut loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.add_player("Elia"), p2);
        assert!(!loaded.actor(p2).unwrap().vitals.alive());
    }

    #[test]
    fn p2_waiting_to_rejoin_is_left_alone() {
        let (sim, _) = party_of_two();
        let mut loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        loaded.wait(crate::clock::HOUR);
        assert_eq!(loaded.players[1].needs, sim.players[1].needs);
        assert_eq!(loaded.players[1].warmth, sim.players[1].warmth);
    }

    #[test]
    fn players_that_do_not_match_the_actors_are_refused() {
        let no_players = {
            let start = V3_FIXTURE.find("    players: [").unwrap();
            let end = V3_FIXTURE.find("    fires:").unwrap();
            format!(
                "{}    players: [],\n{}",
                &V3_FIXTURE[..start],
                &V3_FIXTURE[end..]
            )
        };
        let bad = [
            no_players,
            // No such actor, the dummy, and P1's own.
            V3_FIXTURE.replace("actor: 3,", "actor: 9,"),
            V3_FIXTURE.replace("actor: 3,", "actor: 2,"),
            V3_FIXTURE.replace("actor: 3,", "actor: 1,"),
        ];
        for text in bad {
            assert_ne!(text, V3_FIXTURE);
            assert!(matches!(from_str(&text), Err(SaveError::Players)));
        }
    }

    #[test]
    fn a_co_op_save_keeps_the_shared_world() {
        let (mut sim, _) = party_of_two();
        sim.journal.coin = 7;
        sim.journal.flags.insert("met".into());
        sim.fires.push(crate::world::Fire {
            position: [1.0, 0.0, 1.0],
            out_at: 90_000,
        });
        sim.loot.insert(
            900,
            crate::inventory::LootBag {
                position: [2.0, 0.0, 2.0],
                contents: Default::default(),
                coin: 3,
            },
        );
        let loaded = from_str(&to_string(&sim).unwrap()).unwrap();
        assert_eq!((loaded.journal.coin, loaded.journal.flags.len()), (7, 1));
        assert!(loaded.loot.contains_key(&900), "loot");
        assert_eq!(loaded.fires.len(), sim.fires.len(), "fires");
    }

    #[test]
    fn p1_must_be_a_player() {
        // The dummy's actor, and none at all.
        for other in ["actor: 2,", "actor: 9,"] {
            let text = V3_FIXTURE.replace("actor: 1,", other);
            assert_ne!(text, V3_FIXTURE);
            assert!(
                matches!(from_str(&text), Err(SaveError::Players)),
                "{other}"
            );
        }
    }

    #[test]
    fn rejects_garbage() {
        assert!(from_str("V9(())").is_err());
    }
}
