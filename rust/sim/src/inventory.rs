use std::collections::BTreeMap;
use std::sync::LazyLock;

use serde::{Deserialize, Serialize};

use crate::food::{Effect, Freshness, freshness};

pub const POUCH_CAPACITY: f32 = 5.0;
pub const PICKUP_RANGE: f32 = 2.0;
// Weights are sums of f32s such as 0.1 and 0.2, so limits are compared with a little give.
const WEIGHT_SLACK: f32 = 0.001;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ItemId {
    Ration,
    Water,
    Firewood,
    Herbs,
    Berries,
    Waterskin,
    RawMeat,
    CookedMeat,
    Bread,
    Stew,
    Bedroll,
    TallyBook,
}

impl ItemId {
    pub const ALL: [ItemId; 12] = [
        ItemId::Ration,
        ItemId::Water,
        ItemId::Firewood,
        ItemId::Herbs,
        ItemId::Berries,
        ItemId::Waterskin,
        ItemId::RawMeat,
        ItemId::CookedMeat,
        ItemId::Bread,
        ItemId::Stew,
        ItemId::Bedroll,
        ItemId::TallyBook,
    ];

    pub fn parse(s: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|id| item(*id).name == s)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
pub enum Category {
    Food,
    Drink,
    Medicine,
    Material,
    Gear,
    /// Belongs to a quest, so no robber wants it: it stays with you through a defeat.
    Quest,
}

impl Category {
    pub fn as_str(self) -> &'static str {
        match self {
            Category::Food => "food",
            Category::Drink => "drink",
            Category::Medicine => "medicine",
            Category::Material => "material",
            Category::Gear => "gear",
            Category::Quest => "quest",
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct ItemDef {
    pub id: ItemId,
    pub name: String,
    pub weight: f32,
    /// Most of this item that one inventory row holds.
    pub stack: u32,
    pub category: Category,
    pub food: f32,
    pub drink: f32,
    pub heal: f32,
    /// Game hours until it spoils; 0 keeps for ever.
    #[serde(default)]
    pub keeps_h: u32,
    /// Buff from eating it fresh, and how many game hours it lasts.
    #[serde(default)]
    pub effect: Option<(Effect, u32)>,
}

impl ItemDef {
    pub fn usable(&self) -> bool {
        self.food > 0.0 || self.drink > 0.0 || self.heal > 0.0
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PackId {
    Nomad,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
pub enum DodgePenalty {
    Free,
    Slowed,
    NoIFrames,
}

#[derive(Debug, Deserialize)]
pub struct PackDef {
    pub id: PackId,
    pub name: String,
    pub capacity: f32,
    pub dodge: DodgePenalty,
    pub move_speed: f32,
    pub stamina_regen: f32,
}

// Validated by `tests::every_id_has_one_def`; a bad file fails the build's tests, not the player.
static ITEMS: LazyLock<Vec<ItemDef>> =
    LazyLock::new(|| ron::from_str(include_str!("../data/items.ron")).expect("data/items.ron"));
static PACKS: LazyLock<Vec<PackDef>> =
    LazyLock::new(|| ron::from_str(include_str!("../data/packs.ron")).expect("data/packs.ron"));

pub fn item(id: ItemId) -> &'static ItemDef {
    ITEMS.iter().find(|d| d.id == id).expect("item def")
}

pub fn pack(id: PackId) -> &'static PackDef {
    PACKS.iter().find(|d| d.id == id).expect("pack def")
}

/// The most the player can ever bear: the pouch and the largest pack.
pub fn max_capacity() -> f32 {
    POUCH_CAPACITY + PACKS.iter().map(|p| p.capacity).fold(0.0, f32::max)
}

pub fn distance(a: [f32; 3], b: [f32; 3]) -> f32 {
    a.iter()
        .zip(b)
        .map(|(x, y)| (x - y) * (x - y))
        .sum::<f32>()
        .sqrt()
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Container {
    pub items: BTreeMap<ItemId, u32>,
    /// When each unit of a perishable item was made, in clock seconds, oldest first.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub made: BTreeMap<ItemId, Vec<u64>>,
}

impl Container {
    pub fn weight(&self) -> f32 {
        self.items
            .iter()
            .map(|(id, n)| item(*id).weight * *n as f32)
            // Not `sum()`: an empty float sum is -0.0, which prints as "-0.0 kg".
            .fold(0.0, |total, w| total + w)
    }

    pub fn count(&self, id: ItemId) -> u32 {
        self.items.get(&id).copied().unwrap_or(0)
    }

    /// The contents as inventory rows, none larger than the item's stack size.
    pub fn stacks(&self) -> Vec<(ItemId, u32)> {
        let mut rows = Vec::new();
        for (&id, &count) in &self.items {
            let size = item(id).stack;
            let mut left = count;
            while left > 0 {
                rows.push((id, left.min(size)));
                left -= left.min(size);
            }
        }
        rows
    }

    /// For things that do not spoil; a perishable added this way dates from the first second.
    pub(crate) fn add(&mut self, id: ItemId, n: u32) {
        for _ in 0..n {
            self.add_made(id, 0);
        }
    }

    pub(crate) fn add_made(&mut self, id: ItemId, made: u64) {
        *self.items.entry(id).or_default() += 1;
        if item(id).keeps_h > 0 {
            let units = self.made.entry(id).or_default();
            units.insert(units.partition_point(|m| *m <= made), made);
        }
    }

    /// When each unit was made, oldest first. Zero for things that keep, and for any unit
    /// saved without a date.
    pub fn units(&self, id: ItemId) -> Vec<u64> {
        let dated = self.made.get(&id).map_or(&[][..], Vec::as_slice);
        let mut units = vec![0; (self.count(id) as usize).saturating_sub(dated.len())];
        units.extend_from_slice(dated);
        units
    }

    /// Takes the `n` oldest and returns when they were made.
    pub(crate) fn take(&mut self, id: ItemId, n: u32) -> Vec<u64> {
        let taken = self.units(id).into_iter().take(n as usize).collect();
        for _ in 0..n {
            let oldest = self.units(id)[0];
            self.take_unit(id, oldest);
        }
        taken
    }

    pub(crate) fn take_unit(&mut self, id: ItemId, made: u64) {
        if let Some(units) = self.made.get_mut(&id) {
            if let Some(i) = units.iter().position(|m| *m == made) {
                units.remove(i);
            }
            if units.is_empty() {
                self.made.remove(&id);
            }
        }
        let left = self.count(id) - 1;
        if left == 0 {
            self.items.remove(&id);
        } else {
            self.items.insert(id, left);
        }
    }

    pub fn spoiled(&self, now: u64) -> u32 {
        self.made
            .iter()
            .flat_map(|(id, units)| units.iter().map(|m| freshness(*id, *m, now)))
            .filter(|f| *f == Freshness::Spoiled)
            .count() as u32
    }

    /// "2 stale, 1 spoiled", or nothing while it is all fresh.
    pub fn state(&self, id: ItemId, now: u64) -> String {
        let units = self.units(id);
        [(Freshness::Stale, "stale"), (Freshness::Spoiled, "spoiled")]
            .into_iter()
            .filter_map(|(state, name)| {
                let n = units
                    .iter()
                    .filter(|m| freshness(id, **m, now) == state)
                    .count();
                (n > 0).then(|| format!("{n} {name}"))
            })
            .collect::<Vec<_>>()
            .join(", ")
    }

    fn summary(&self) -> String {
        let parts: Vec<String> = self
            .items
            .iter()
            .map(|(id, n)| format!("{n} {}", item(*id).name))
            .collect();
        if parts.is_empty() {
            "empty".into()
        } else {
            parts.join(", ")
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum PackPlace {
    Worn,
    Dropped([f32; 3]),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Backpack {
    pub id: PackId,
    pub contents: Container,
    pub place: PackPlace,
}

/// Loose items lying in the world: a dead bandit's things, or what the player threw down.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LootBag {
    pub position: [f32; 3],
    pub contents: Container,
    /// Absent from bags without any, and from older saves.
    #[serde(default, skip_serializing_if = "no_coin")]
    pub coin: u32,
}

fn no_coin(coin: &u32) -> bool {
    *coin == 0
}

impl LootBag {
    pub fn is_empty(&self) -> bool {
        self.contents.items.is_empty() && self.coin == 0
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Inventory {
    pub pouch: Container,
    pub pack: Option<Backpack>,
}

impl Inventory {
    pub fn starting() -> Self {
        let mut pouch = Container::default();
        pouch.add(ItemId::Water, 1);
        pouch.add(ItemId::Ration, 2);
        let mut contents = Container::default();
        contents.add(ItemId::Water, 2);
        contents.add(ItemId::Ration, 2);
        contents.add(ItemId::Firewood, 4);
        contents.add(ItemId::Bedroll, 1);
        Self {
            pouch,
            pack: Some(Backpack {
                id: PackId::Nomad,
                contents,
                place: PackPlace::Worn,
            }),
        }
    }

    pub fn worn(&self) -> Option<&Backpack> {
        self.pack.as_ref().filter(|p| p.place == PackPlace::Worn)
    }

    fn worn_mut(&mut self) -> Option<&mut Backpack> {
        self.pack.as_mut().filter(|p| p.place == PackPlace::Worn)
    }

    pub fn dropped_at(&self) -> Option<[f32; 3]> {
        match self.pack.as_ref()?.place {
            PackPlace::Dropped(at) => Some(at),
            PackPlace::Worn => None,
        }
    }

    /// What the player can reach: the pouch and a worn pack, never a dropped one.
    pub fn count(&self, id: ItemId) -> u32 {
        self.pouch.count(id) + self.worn().map_or(0, |p| p.contents.count(id))
    }

    /// Weight on the player: the pouch and a worn pack.
    pub fn weight(&self) -> f32 {
        self.pouch.weight() + self.worn().map_or(0.0, |p| p.contents.weight())
    }

    pub fn capacity(&self) -> f32 {
        POUCH_CAPACITY + self.worn().map_or(0.0, |p| pack(p.id).capacity)
    }

    pub fn overloaded(&self) -> bool {
        self.weight() > self.capacity() + WEIGHT_SLACK
    }

    /// Fills the pouch, then the pack. While the total is under capacity, one last load may go
    /// over the limit (see `overloaded`); at or over it nothing more can be taken.
    pub fn add(&mut self, id: ItemId, n: u32) -> bool {
        self.add_at(id, n, 0)
    }

    /// `add` for food, dated `made` in clock seconds.
    pub fn add_at(&mut self, id: ItemId, n: u32, made: u64) -> bool {
        if self.weight() + WEIGHT_SLACK >= self.capacity() {
            return false;
        }
        let w = item(id).weight * n as f32;
        let pouch_fits = self.pouch.weight() + w <= POUCH_CAPACITY + WEIGHT_SLACK;
        let into = match self.pack.as_mut() {
            Some(p) if !pouch_fits && p.place == PackPlace::Worn => &mut p.contents,
            _ => &mut self.pouch,
        };
        for _ in 0..n {
            into.add_made(id, made);
        }
        true
    }

    /// Takes from one container only, for throwing things away from the inventory panel.
    /// Returns when each was made.
    pub fn remove_from(&mut self, from_pack: bool, id: ItemId, n: u32) -> Option<Vec<u64>> {
        let container = if from_pack {
            self.worn_mut().map(|p| &mut p.contents)
        } else {
            Some(&mut self.pouch)
        };
        container
            .filter(|c| c.count(id) >= n)
            .map(|c| c.take(id, n))
    }

    /// Every unit within reach, as (when made, whether it is in the pack).
    pub fn units(&self, id: ItemId) -> Vec<(u64, bool)> {
        let pouch = self.pouch.units(id).into_iter().map(|m| (m, false));
        let pack = self.worn().map_or_else(Vec::new, |p| p.contents.units(id));
        pouch.chain(pack.into_iter().map(|m| (m, true))).collect()
    }

    pub(crate) fn take_unit(&mut self, id: ItemId, made: u64, from_pack: bool) {
        if !from_pack {
            self.pouch.take_unit(id, made);
        } else if let Some(p) = self.worn_mut() {
            p.contents.take_unit(id, made);
        }
    }

    /// Spoiled units in the pouch and the pack, wherever the pack lies.
    pub fn spoiled(&self, now: u64) -> u32 {
        self.pouch.spoiled(now) + self.pack.as_ref().map_or(0, |p| p.contents.spoiled(now))
    }

    pub fn take(&mut self, id: ItemId, n: u32) -> bool {
        if self.count(id) < n {
            return false;
        }
        let from_pouch = self.pouch.count(id).min(n);
        self.pouch.take(id, from_pouch);
        if let Some(p) = self.worn_mut() {
            p.contents.take(id, n - from_pouch);
        }
        true
    }

    pub fn drop_pack(&mut self, at: [f32; 3]) -> bool {
        match self.worn_mut() {
            Some(p) => {
                p.place = PackPlace::Dropped(at);
                true
            }
            None => false,
        }
    }

    pub fn pick_up_pack(&mut self, from: [f32; 3]) -> bool {
        match self.pack.as_mut() {
            Some(p) if matches!(p.place, PackPlace::Dropped(at) if distance(at, from) <= PICKUP_RANGE) =>
            {
                p.place = PackPlace::Worn;
                true
            }
            _ => false,
        }
    }

    pub fn load_fraction(&self) -> f32 {
        self.worn()
            .map_or(0.0, |p| p.contents.weight() / pack(p.id).capacity)
    }

    /// Removes every quest item, from the pouch and from the pack wherever it lies.
    pub(crate) fn surrender_quest_items(&mut self) -> Vec<(ItemId, u32)> {
        let mut out = Vec::new();
        let pack = self.pack.as_mut().map(|p| &mut p.contents);
        for container in [Some(&mut self.pouch), pack].into_iter().flatten() {
            let quest: Vec<(ItemId, u32)> = container
                .stacks()
                .into_iter()
                .filter(|(id, _)| item(*id).category == Category::Quest)
                .collect();
            for (id, _) in quest {
                let n = container.count(id);
                if n > 0 {
                    container.take(id, n);
                    out.push((id, n));
                }
            }
        }
        out
    }

    /// Empties the pouch of everything but quest items and a bedroll: there is no other to be had.
    pub fn rob_pouch(&mut self) {
        let kept = |id: &ItemId| *id == ItemId::Bedroll || item(*id).category == Category::Quest;
        self.pouch.items.retain(|id, _| kept(id));
        self.pouch.made.retain(|id, _| kept(id));
    }

    pub fn summary(&self) -> String {
        let mut s = format!(
            "Pouch {:.1}/{POUCH_CAPACITY} kg: {}",
            self.pouch.weight(),
            self.pouch.summary()
        );
        if let Some(p) = &self.pack {
            let def = pack(p.id);
            let place = if p.place == PackPlace::Worn {
                "worn"
            } else {
                "DROPPED"
            };
            s += &format!(
                "\n{} ({place}) {:.1}/{} kg: {}",
                def.name,
                p.contents.weight(),
                def.capacity,
                p.contents.summary()
            );
        }
        s
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_id_has_one_def() {
        for id in ItemId::ALL {
            assert_eq!(ITEMS.iter().filter(|d| d.id == id).count(), 1, "{id:?}");
            assert_eq!(ItemId::parse(&item(id).name), Some(id));
        }
        assert_eq!(ITEMS.len(), ItemId::ALL.len());
        assert!(pack(PackId::Nomad).capacity > POUCH_CAPACITY);
    }

    #[test]
    fn overflow_goes_to_the_pack_and_takes_span_both() {
        let mut inv = Inventory::starting();
        assert_eq!(inv.count(ItemId::Firewood), 4);
        for _ in 0..3 {
            assert!(inv.add(ItemId::Firewood, 1));
        }
        assert_eq!(inv.pouch.count(ItemId::Firewood), 3);
        assert!(inv.add(ItemId::Firewood, 1));
        assert_eq!(inv.pouch.count(ItemId::Firewood), 3, "pouch full at 5 kg");
        assert!(inv.take(ItemId::Firewood, 5));
        assert_eq!(inv.count(ItemId::Firewood), 3);
    }

    #[test]
    fn robbers_leave_quest_items() {
        let mut inv = Inventory::starting();
        assert!(inv.add(ItemId::TallyBook, 1));
        assert!(inv.add(ItemId::Bread, 1));
        inv.rob_pouch();
        assert_eq!(inv.pouch.items, BTreeMap::from([(ItemId::TallyBook, 1)]));
        assert!(inv.pouch.made.is_empty());
    }

    #[test]
    fn dropped_pack_is_out_of_reach() {
        let mut inv = Inventory::starting();
        assert!(inv.drop_pack([0.0, 0.0, 0.0]));
        assert_eq!(inv.count(ItemId::Firewood), 0);
        assert!(!inv.take(ItemId::Firewood, 1));
        assert!(!inv.pick_up_pack([5.0, 0.0, 0.0]));
        assert!(inv.pick_up_pack([1.0, 0.0, 1.0]));
        assert_eq!(inv.count(ItemId::Firewood), 4);
    }

    #[test]
    fn full_pouch_without_pack_refuses() {
        let mut inv = Inventory::starting();
        inv.drop_pack([0.0; 3]);
        assert!(inv.add(ItemId::Water, 3));
        assert!(!inv.add(ItemId::Water, 1), "pouch is at its 5 kg");
    }

    #[test]
    fn the_last_load_may_overload_then_nothing_more_fits() {
        let mut inv = Inventory::starting();
        inv.drop_pack([0.0; 3]);
        assert_eq!((inv.weight(), inv.capacity()), (2.0, POUCH_CAPACITY));
        assert!(inv.add(ItemId::Waterskin, 1));
        assert!(!inv.overloaded());
        assert!(inv.add(ItemId::Water, 1), "4.5 kg still leaves room");
        assert!(inv.add(ItemId::Waterskin, 1), "one over the limit");
        assert!(inv.overloaded());
        assert!(!inv.add(ItemId::Herbs, 1), "nothing more once over");
        assert!(inv.pick_up_pack([0.0; 3]));
        assert!(!inv.overloaded(), "the pack's capacity counts again");
    }

    #[test]
    fn many_light_items_fill_exactly() {
        let mut inv = Inventory::starting();
        inv.drop_pack([0.0; 3]);
        inv.pouch = Container::default();
        for _ in 0..50 {
            assert!(inv.add(ItemId::Herbs, 1));
        }
        assert!(!inv.overloaded());
        assert!(!inv.add(ItemId::Herbs, 1));
    }

    #[test]
    fn rows_split_at_the_stack_size() {
        let mut c = Container::default();
        let size = item(ItemId::Ration).stack;
        c.add(ItemId::Ration, size + 2);
        assert_eq!(c.stacks(), [(ItemId::Ration, size), (ItemId::Ration, 2)]);
    }

    #[test]
    fn an_overloaded_player_takes_nothing_into_a_half_empty_pouch() {
        let mut inv = Inventory::starting();
        while inv.add(ItemId::Waterskin, 1) {}
        assert!(inv.overloaded());
        inv.pouch = Container::default();
        inv.pack.as_mut().unwrap().contents.add(ItemId::Water, 5);
        assert!(inv.weight() >= inv.capacity());
        assert!(!inv.add(ItemId::Herbs, 1));
    }
}
