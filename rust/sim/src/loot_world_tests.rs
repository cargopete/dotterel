//! Loot in the world: the drop on death, picking it up, and saving it.

use crate::attacks::AttackId;
use crate::inventory::{ItemId, LootBag};
use crate::{ActorId, ActorKind, Sim, save};

/// P1 and a dead bandit at the same spot.
fn a_death() -> (Sim, ActorId, u32) {
    let mut sim = Sim::default();
    let p = sim.spawn(ActorKind::Player);
    let bandit = sim.spawn(ActorKind::Bandit);
    sim.apply_hit(bandit, 999.0, 0.0);
    let bag = *sim.loot.keys().next().unwrap();
    (sim, p, bag)
}

#[test]
fn every_death_drops_one_bag_and_a_dummy_none() {
    let mut sim = Sim::default();
    let p = sim.spawn(ActorKind::Player);
    let dummy = sim.spawn(ActorKind::Dummy);
    sim.apply_hit(dummy, 999.0, 0.0);
    assert!(sim.loot.is_empty());
    let bandit = sim.spawn(ActorKind::Bandit);
    for _ in 0..20 {
        sim.strike(p, AttackId::PlayerSwing, bandit, None);
    }
    assert_eq!(sim.loot.len(), 1);
    let bag = sim.loot.values().next().unwrap();
    assert!(
        bag.contents.count(ItemId::Ration) == 2 && bag.coin > 0,
        "{bag:?}"
    );
}

#[test]
fn looting_pays_the_one_who_picks_up() {
    let (mut sim, p1, bag) = a_death();
    let p2 = sim.add_player("Player 2");
    let LootBag { contents, coin, .. } = sim.loot[&bag].clone();
    let had = sim.character(p1).unwrap().inventory.clone();
    let taken = sim.loot_bag_for(p2, bag);
    assert_eq!(taken, contents.items.into_iter().collect::<Vec<_>>());
    assert_eq!(sim.character(p1).unwrap().inventory, had);
    assert_eq!(sim.journal.coin, coin);
    assert!(sim.loot.is_empty());
    assert!(sim.loot_bag_for(p2, bag).is_empty());
    assert_eq!(sim.journal.coin, coin, "coin is paid once");
}

#[test]
fn a_full_pack_leaves_items_in_the_bag_but_takes_the_coin() {
    let (mut sim, p, bag) = a_death();
    while sim.players[0].inventory.add_at(ItemId::Firewood, 1, 0) {}
    let before = sim.loot[&bag].clone();
    assert!(sim.loot_bag_for(p, bag).is_empty());
    assert_eq!(sim.loot[&bag].contents, before.contents);
    assert_eq!(sim.loot[&bag].coin, 0);
    assert_eq!(sim.journal.coin, before.coin);
}

#[test]
fn bags_survive_save_and_load() {
    for party in [false, true] {
        let (mut sim, _, bag) = a_death();
        if party {
            sim.add_player("Player 2");
        }
        let loaded = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
        assert_eq!(loaded.loot, sim.loot);
        assert!(loaded.loot[&bag].coin > 0);
        assert_eq!(loaded.rng, sim.rng);
    }
}

#[test]
fn a_bag_saved_before_coin_loads_with_none() {
    let (sim, _, bag) = a_death();
    let text = save::to_string(&sim).unwrap();
    let old: Vec<_> = text
        .lines()
        .filter(|l| !l.starts_with("            coin:"))
        .collect();
    assert!(old.len() < text.lines().count(), "{text}");
    let loaded = save::from_str(&old.join("\n")).unwrap();
    assert_eq!(loaded.loot[&bag].coin, 0);
    assert_eq!(loaded.loot[&bag].contents, sim.loot[&bag].contents);
}
