use std::sync::LazyLock;

use serde::Deserialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
pub enum AttackId {
    PlayerSwing,
    BanditSwing,
    BanditOverhead,
}

impl AttackId {
    pub const ALL: [AttackId; 3] = [
        AttackId::PlayerSwing,
        AttackId::BanditSwing,
        AttackId::BanditOverhead,
    ];

    pub fn parse(s: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|id| attack(*id).name == s)
    }
}

/// Times are seconds. The hit window opens at `windup` and stays open for `active`.
#[derive(Debug, Deserialize)]
pub struct AttackDef {
    pub id: AttackId,
    pub name: String,
    pub damage: f32,
    pub impact: f32,
    pub stamina: f32,
    pub windup: f32,
    pub active: f32,
    pub recover: f32,
}

// Validated by `tests::every_attack_has_one_def`, like the item data.
static ATTACKS: LazyLock<Vec<AttackDef>> =
    LazyLock::new(|| ron::from_str(include_str!("../data/attacks.ron")).expect("data/attacks.ron"));

pub fn attack(id: AttackId) -> &'static AttackDef {
    ATTACKS.iter().find(|d| d.id == id).expect("attack def")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::combat::GUARD_MAX;

    #[test]
    fn every_attack_has_one_def() {
        for id in AttackId::ALL {
            assert_eq!(ATTACKS.iter().filter(|d| d.id == id).count(), 1, "{id:?}");
            assert_eq!(AttackId::parse(&attack(id).name), Some(id));
        }
        assert_eq!(ATTACKS.len(), AttackId::ALL.len());
        assert_eq!(AttackId::parse("headbutt"), None);
    }

    #[test]
    fn a_guard_holds_a_swing_but_not_an_overhead() {
        assert!(attack(AttackId::BanditSwing).impact < GUARD_MAX);
        assert!(attack(AttackId::BanditOverhead).impact >= GUARD_MAX);
    }
}
