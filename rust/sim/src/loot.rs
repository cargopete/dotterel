//! Loot tables: what falls from whoever dies. The data is `data/loot.ron`.

use std::sync::LazyLock;

use serde::Deserialize;

use crate::inventory::{Container, ItemId};
use crate::rng::Rng;

#[derive(Debug, Deserialize)]
pub struct LootTable {
    pub archetype: String,
    pub coin: CoinDrop,
    pub drops: Vec<Drop>,
}

#[derive(Debug, Deserialize)]
pub struct CoinDrop {
    pub chance: f64,
    pub min: u32,
    pub max: u32,
}

#[derive(Debug, Deserialize)]
pub struct Drop {
    pub item: ItemId,
    pub chance: f64,
    pub min: u32,
    pub max: u32,
}

// Validated by `tests::tables_are_sound`.
static TABLES: LazyLock<Vec<LootTable>> =
    LazyLock::new(|| ron::from_str(include_str!("../data/loot.ron")).expect("data/loot.ron"));

pub fn table(archetype: &str) -> Option<&'static LootTable> {
    TABLES.iter().find(|t| t.archetype == archetype)
}

fn between(rng: &mut Rng, min: u32, max: u32) -> u32 {
    min + (rng.next_u64() % u64::from(max - min + 1)) as u32
}

impl LootTable {
    /// The same seed always gives the same items and coin. Perishables are dated `now`.
    pub fn roll(&self, seed: u64, now: u64) -> (Container, u32) {
        let mut rng = Rng(seed);
        let mut contents = Container::default();
        for d in &self.drops {
            if rng.chance(d.chance) {
                for _ in 0..between(&mut rng, d.min, d.max) {
                    contents.add_made(d.item, now);
                }
            }
        }
        let c = &self.coin;
        let coin = if rng.chance(c.chance) {
            between(&mut rng, c.min, c.max)
        } else {
            0
        };
        (contents, coin)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::inventory::{Category, item};

    #[test]
    fn tables_are_sound() {
        for t in TABLES.iter() {
            assert!(
                t.drops.iter().any(|d| d.chance >= 1.0 && d.min > 0),
                "{t:?}"
            );
            assert!(t.coin.min <= t.coin.max);
            for d in &t.drops {
                assert!(d.min >= 1 && d.min <= d.max, "{d:?}");
                assert!((0.0..=1.0).contains(&d.chance), "{d:?}");
                // A quest item that must be had is never left to the dice.
                assert!(item(d.item).category != Category::Quest || d.chance >= 1.0);
            }
        }
    }

    #[test]
    fn a_seed_repeats_and_seeds_differ() {
        let t = table("bandit").unwrap();
        assert_eq!(t.roll(7, 100), t.roll(7, 100));
        assert!((0..50).any(|s| t.roll(s, 100) != t.roll(7, 100)));
    }

    #[test]
    fn rolls_keep_to_the_table() {
        let t = table("bandit").unwrap();
        let mut bread = 0;
        for seed in 0..2000 {
            let (c, coin) = t.roll(seed, 100);
            assert_eq!(c.count(ItemId::Ration), 2);
            assert_eq!(c.count(ItemId::Water), 1);
            assert_eq!(c.count(ItemId::Herbs), 2);
            assert!((1..=4).contains(&coin));
            assert!(matches!(c.count(ItemId::Berries), 0 | 2..=4));
            assert!(c.count(ItemId::Firewood) <= 2);
            if c.count(ItemId::Bread) == 1 {
                assert_eq!(c.units(ItemId::Bread), [100]);
                bread += 1;
            }
        }
        assert!((600..800).contains(&bread), "{bread}");
    }
}
