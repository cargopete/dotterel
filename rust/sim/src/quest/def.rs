//! The shape of a quest file. Items and kill targets stay strings here so that the validator can
//! name a bad one along with its quest and stage.

use std::collections::BTreeMap;

use serde::Deserialize;

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Quest {
    pub id: String,
    pub title: String,
    /// All must hold before the quest can be started.
    #[serde(default)]
    pub requires: Vec<Condition>,
    pub start: String,
    pub stages: Vec<Stage>,
}

impl Quest {
    pub fn stage(&self, id: &str) -> Option<&Stage> {
        self.stages.iter().find(|s| s.id == id)
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Stage {
    pub id: String,
    /// Journal entry.
    #[serde(default)]
    pub text: String,
    #[serde(default)]
    pub mode: Mode,
    #[serde(default)]
    pub objectives: Vec<Objective>,
    /// Tried in order once the objectives are met; the first whose conditions hold is taken.
    #[serde(default)]
    pub next: Vec<Transition>,
    /// Set on a final stage only.
    #[serde(default)]
    pub outcome: Option<Outcome>,
    /// Granted on entering the stage.
    #[serde(default)]
    pub rewards: Rewards,
}

/// How many of a stage's objectives it takes to finish it.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Mode {
    #[default]
    All,
    Any,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Complete,
    Fail,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Objective {
    pub id: String,
    #[serde(default)]
    pub text: String,
    #[serde(flatten)]
    pub kind: ObjectiveKind,
}

/// `deny_unknown_fields` cannot be combined with `flatten`, so the loader checks objective keys.
#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ObjectiveKind {
    Talk {
        npc: String,
    },
    Kill {
        target: String,
        #[serde(default = "one")]
        count: u32,
    },
    Collect {
        item: String,
        #[serde(default = "one")]
        count: u32,
    },
    Reach {
        place: String,
    },
    Flag {
        flag: String,
    },
}

impl ObjectiveKind {
    pub fn name(&self) -> &'static str {
        match self {
            Self::Talk { .. } => "talk",
            Self::Kill { .. } => "kill",
            Self::Collect { .. } => "collect",
            Self::Reach { .. } => "reach",
            Self::Flag { .. } => "flag",
        }
    }

    /// The npc, enemy, item, place or flag it is about.
    pub fn target(&self) -> &str {
        match self {
            Self::Talk { npc } => npc,
            Self::Kill { target, .. } => target,
            Self::Collect { item, .. } => item,
            Self::Reach { place } => place,
            Self::Flag { flag } => flag,
        }
    }

    pub fn needed(&self) -> u32 {
        match self {
            Self::Kill { count, .. } | Self::Collect { count, .. } => *count,
            _ => 1,
        }
    }
}

fn one() -> u32 {
    1
}

fn yes() -> bool {
    true
}

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case", deny_unknown_fields)]
pub enum Condition {
    Flag {
        flag: String,
        #[serde(default = "yes")]
        value: bool,
    },
    /// At least this many within reach: the pouch and a worn pack.
    Item {
        item: String,
        #[serde(default = "one")]
        count: u32,
    },
    /// An objective of the stage being left has been met.
    Done { objective: String },
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Transition {
    pub to: String,
    #[serde(default)]
    pub when: Vec<Condition>,
    /// Handed over on taking this transition, which waits until all of it is within reach.
    #[serde(default)]
    pub takes: BTreeMap<String, u32>,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Rewards {
    pub items: BTreeMap<String, u32>,
    pub coin: u32,
    pub flags: Vec<String>,
}
