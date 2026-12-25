//! Quest progress and world flags, and the state machine that moves them. Everything is ordered
//! maps, so the same calls always give the same result.

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use super::def::{Condition, Mode, Objective, ObjectiveKind, Outcome, Quest, Stage, Transition};
use crate::inventory::ItemId;
use crate::{ActorId, Sim};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum QuestStatus {
    Active,
    Completed,
    Failed,
}

impl QuestStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Completed => "completed",
            Self::Failed => "failed",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Progress {
    pub stage: String,
    pub status: QuestStatus,
    /// Events counted toward the current stage's talk, kill and reach objectives.
    #[serde(default)]
    pub counts: BTreeMap<String, u32>,
}

/// The saved half of the quest system.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Journal {
    pub flags: BTreeSet<String>,
    pub quests: BTreeMap<String, Progress>,
    pub coin: u32,
    /// Reward items that did not fit; handed over as room appears.
    pub owed: BTreeMap<ItemId, u32>,
    /// The quest the player chose to follow; see `Sim::tracked_quest`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tracked: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Event<'a> {
    Talk(&'a str),
    Kill(&'a str, u32),
    Reach(&'a str),
    SetFlag(&'a str, bool),
}

impl<'a> Event<'a> {
    /// `count` is the number of kills; for "flag", zero clears it.
    pub fn parse(kind: &str, id: &'a str, count: u32) -> Option<Self> {
        match kind {
            "talk" => Some(Self::Talk(id)),
            "kill" => Some(Self::Kill(id, count)),
            "reach" => Some(Self::Reach(id)),
            "flag" => Some(Self::SetFlag(id, count > 0)),
            _ => None,
        }
    }

    /// How far this moves an objective.
    fn counts_for(self, kind: &ObjectiveKind) -> u32 {
        match (self, kind) {
            (Self::Talk(a), ObjectiveKind::Talk { npc }) if a == npc => 1,
            (Self::Kill(a, n), ObjectiveKind::Kill { target, .. }) if a == target => n,
            (Self::Reach(a), ObjectiveKind::Reach { place }) if a == place => 1,
            _ => 0,
        }
    }
}

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum StartError {
    #[error("unknown quest '{0}'")]
    Unknown(String),
    #[error("quest '{0}' has already been started")]
    Started(String),
    #[error("quest '{0}' is not available yet")]
    Unavailable(String),
}

/// One objective of an active quest, for the journal screen.
#[derive(Debug, Clone, PartialEq)]
pub struct ObjectiveView {
    pub quest: String,
    pub title: String,
    pub stage: String,
    pub stage_text: String,
    pub id: String,
    pub text: String,
    pub kind: &'static str,
    pub target: String,
    pub have: u32,
    pub need: u32,
    /// Any one of the stage's objectives finishes it, not all of them.
    pub any: bool,
    /// Meeting it can only fail the quest: a warning, not a goal.
    pub fails: bool,
}

/// One started quest, finished or not, for the journal screen.
#[derive(Debug, Clone, PartialEq)]
pub struct QuestView {
    pub id: String,
    pub title: String,
    pub status: QuestStatus,
    /// The journal entry of the current stage, or of the one it ended on.
    pub text: String,
}

fn only_fails(quest: &Quest, stage: &Stage, objective: &str) -> bool {
    let mut outcomes = stage
        .next
        .iter()
        .filter(|t| {
            t.when
                .iter()
                .any(|c| matches!(c, Condition::Done { objective: o } if o == objective))
        })
        .map(|t| quest.stage(&t.to).and_then(|s| s.outcome))
        .peekable();
    outcomes.peek().is_some() && outcomes.all(|o| o == Some(Outcome::Fail))
}

impl Sim {
    fn holds(&self, c: &Condition, stage: Option<(&Stage, &Progress)>) -> bool {
        match c {
            Condition::Flag { flag, value } => self.journal.flags.contains(flag) == *value,
            Condition::Item { item, count } => {
                ItemId::parse(item).is_some_and(|i| self.carried(i) >= *count)
            }
            Condition::Done { objective } => stage.is_some_and(|(s, p)| {
                s.objectives
                    .iter()
                    .any(|o| o.id == *objective && self.met(o, p))
            }),
        }
    }

    fn have(&self, o: &Objective, p: &Progress) -> u32 {
        let n = match &o.kind {
            ObjectiveKind::Collect { item, .. } => {
                ItemId::parse(item).map_or(0, |i| self.carried(i))
            }
            ObjectiveKind::Flag { flag } => u32::from(self.journal.flags.contains(flag)),
            _ => p.counts.get(&o.id).copied().unwrap_or(0),
        };
        n.min(o.kind.needed())
    }

    fn met(&self, o: &Objective, p: &Progress) -> bool {
        self.have(o, p) >= o.kind.needed()
    }

    pub fn start_quest(&mut self, id: &str) -> Result<(), StartError> {
        self.start_quest_by(self.players[0].actor, id)
    }

    /// `start_quest`, asked for by one player; see `update_quests_by`.
    pub fn start_quest_by(&mut self, actor: ActorId, id: &str) -> Result<(), StartError> {
        let quest = self
            .quest_book
            .get(id)
            .ok_or_else(|| StartError::Unknown(id.into()))?;
        if self.journal.quests.contains_key(id) {
            return Err(StartError::Started(id.into()));
        }
        if !quest.requires.iter().all(|c| self.holds(c, None)) {
            return Err(StartError::Unavailable(id.into()));
        }
        let start = quest.start.clone();
        // Keep following what was followed: a quest with an earlier id must not take over.
        self.journal.tracked = self.tracked_quest();
        self.enter_stage(id, &start);
        self.update_quests_by(actor);
        Ok(())
    }

    /// True if a flag changed or an active objective moved. Events only count toward the stage a
    /// quest is in when they happen.
    pub fn report_event(&mut self, event: Event) -> bool {
        self.report_event_by(self.players[0].actor, event)
    }

    /// `report_event`, for something one player did; see `update_quests_by`.
    pub fn report_event_by(&mut self, actor: ActorId, event: Event) -> bool {
        let mut changed = false;
        if let Event::SetFlag(flag, on) = event {
            changed = if on {
                self.journal.flags.insert(flag.into())
            } else {
                self.journal.flags.remove(flag)
            };
        }
        // Decided for every objective before any of them moves.
        let mut moved = Vec::new();
        for (id, p) in &self.journal.quests {
            if p.status != QuestStatus::Active {
                continue;
            }
            let Some(stage) = self.quest_book.get(id).and_then(|q| q.stage(&p.stage)) else {
                continue;
            };
            for o in &stage.objectives {
                let n = event.counts_for(&o.kind);
                let old = p.counts.get(&o.id).copied().unwrap_or(0);
                let new = old.saturating_add(n).min(o.kind.needed());
                let talk = matches!(o.kind, ObjectiveKind::Talk { .. });
                if new > old && (!talk || self.goods_in_hand(stage, p, o)) {
                    moved.push((id.clone(), o.id.clone(), new));
                }
            }
        }
        for (quest, objective, new) in moved {
            if let Some(p) = self.journal.quests.get_mut(&quest) {
                p.counts.insert(objective, new);
                changed = true;
            }
        }
        self.update_quests_by(actor);
        changed
    }

    /// Whether everything a transition takes is within reach.
    fn can_pay(&self, t: &Transition) -> bool {
        t.takes
            .iter()
            .all(|(item, n)| ItemId::parse(item).is_some_and(|i| self.carried(i) >= *n))
    }

    /// A talk is a hand-in when the stage wants items, so one made without them is not
    /// remembered. True if the stage's collect objectives are met (all of them must be, unless any
    /// one objective will do) and a transition this talk can lead to has its items within reach.
    /// Flags are not checked: dialogue may set them after the talk.
    fn goods_in_hand(&self, stage: &Stage, p: &Progress, talk: &Objective) -> bool {
        let collected = stage.mode == Mode::Any
            || stage
                .objectives
                .iter()
                .filter(|o| matches!(o.kind, ObjectiveKind::Collect { .. }))
                .all(|o| self.met(o, p));
        collected
            && stage.next.iter().any(|t| {
                let done: Vec<&Objective> = t
                    .when
                    .iter()
                    .filter_map(|c| match c {
                        Condition::Done { objective } => {
                            stage.objectives.iter().find(|o| o.id == *objective)
                        }
                        _ => None,
                    })
                    .collect();
                // In an `any` stage, a transition for other objectives is not this talk's.
                let ours = stage.mode == Mode::All
                    || done.is_empty()
                    || done.iter().any(|o| o.id == talk.id);
                ours && self.can_pay(t)
                    && done
                        .iter()
                        .all(|o| !matches!(o.kind, ObjectiveKind::Collect { .. }) || self.met(o, p))
                    && t.when
                        .iter()
                        .filter(|c| matches!(c, Condition::Item { .. }))
                        .all(|c| self.holds(c, None))
            })
    }

    /// The transition an active quest takes now, if any.
    fn next_step(&self, id: &str) -> Option<Transition> {
        let p = self.journal.quests.get(id)?;
        if p.status != QuestStatus::Active {
            return None;
        }
        let stage = self.quest_book.get(id)?.stage(&p.stage)?;
        let mut objectives = stage.objectives.iter();
        let finished = match stage.mode {
            Mode::All => objectives.all(|o| self.met(o, p)),
            Mode::Any => objectives.any(|o| self.met(o, p)),
        };
        if !finished {
            return None;
        }
        stage
            .next
            .iter()
            .find(|t| t.when.iter().all(|c| self.holds(c, Some((stage, p)))) && self.can_pay(t))
            .cloned()
    }

    fn enter_stage(&mut self, quest: &str, stage: &str) {
        let Some(s) = self.quest_book.get(quest).and_then(|q| q.stage(stage)) else {
            return;
        };
        let status = match s.outcome {
            None => QuestStatus::Active,
            Some(Outcome::Complete) => QuestStatus::Completed,
            Some(Outcome::Fail) => QuestStatus::Failed,
        };
        let j = &mut self.journal;
        j.coin = j.coin.saturating_add(s.rewards.coin);
        j.flags.extend(s.rewards.flags.iter().cloned());
        for (item, n) in &s.rewards.items {
            if let Some(item) = ItemId::parse(item) {
                let owed = j.owed.entry(item).or_default();
                *owed = owed.saturating_add(*n);
            }
        }
        j.quests.insert(
            quest.into(),
            Progress {
                stage: stage.into(),
                status,
                counts: BTreeMap::new(),
            },
        );
    }

    fn warn_quest(&mut self, message: String) {
        if !self.quest_warnings.contains(&message) {
            self.quest_warnings.push(message);
        }
    }

    /// Fits saved progress to definitions that have changed since. A quest that is gone keeps its
    /// progress, in case it comes back. One whose stage is gone starts over from the first stage,
    /// without that stage's rewards. One whose stage is now final ends there.
    fn reconcile_quests(&mut self) {
        let active: Vec<String> = self
            .journal
            .quests
            .iter()
            .filter(|(_, p)| p.status == QuestStatus::Active)
            .map(|(id, _)| id.clone())
            .collect();
        for id in active {
            let Some(quest) = self.quest_book.get(&id) else {
                self.warn_quest(format!("quest '{id}' is not loaded; its progress is kept"));
                continue;
            };
            let Some(p) = self.journal.quests.get_mut(&id) else {
                continue;
            };
            let mut message = None;
            if quest.stage(&p.stage).is_none() {
                message = Some(format!(
                    "quest '{id}': stage '{}' no longer exists; back to stage '{}'",
                    p.stage, quest.start
                ));
                p.stage.clone_from(&quest.start);
                p.counts.clear();
            }
            let ended = quest.stage(&p.stage).is_some_and(|s| s.outcome.is_some());
            let stage = p.stage.clone();
            if ended {
                self.enter_stage(&id, &stage);
            }
            if let Some(message) = message {
                self.warn_quest(message);
            }
        }
    }

    /// Takes from `actor`'s pockets and pack first, then from the rest of the party's.
    fn pay(&mut self, actor: ActorId, item: ItemId, mut n: u32) {
        for i in self.party_from(actor) {
            let inventory = &mut self.players[i].inventory;
            let part = inventory.count(item).min(n);
            if inventory.take(item, part) {
                n -= part;
            }
        }
    }

    /// A quest item does not leave with a partner: it is owed to those who are still in.
    fn keep_quest_items(&mut self) {
        for c in self.players.iter_mut().filter(|c| !c.joined) {
            for (item, n) in c.inventory.surrender_quest_items() {
                let owed = self.journal.owed.entry(item).or_default();
                *owed = owed.saturating_add(n);
            }
        }
    }

    /// Hands over what is owed, to `actor` while they have room and then to whoever else has. A
    /// fallen player is passed over, as their defeat would rob them of it.
    fn hand_over(&mut self, actor: ActorId) {
        let standing: Vec<usize> = self.standing().collect();
        let mut order = self.party_from(actor);
        order.retain(|i| standing.contains(i));
        if order.is_empty() {
            order.push(0);
        }
        // Perishables are dated on handover, not from the start of the world.
        let made = self.clock.seconds;
        let players = &mut self.players;
        self.journal.owed.retain(|item, n| {
            while *n > 0
                && order
                    .iter()
                    .any(|&i| players[i].inventory.add_at(*item, 1, made))
            {
                *n -= 1;
            }
            *n > 0
        });
    }

    /// Advances every quest as far as it will go and hands over owed items. Runs each tick, which
    /// is how inventory changes reach collect objectives. Ends because stages form a DAG.
    pub fn update_quests(&mut self) {
        self.update_quests_by(self.players[0].actor);
    }

    /// `actor` is whoever brought this about: the one talking, searching or striking. Hand-ins
    /// come out of their pack before a partner's, and rewards go to them while they have room.
    fn update_quests_by(&mut self, actor: ActorId) {
        self.reconcile_quests();
        self.keep_quest_items();
        loop {
            let step = self
                .journal
                .quests
                .keys()
                .find_map(|id| Some((id.clone(), self.next_step(id)?)));
            let Some((quest, step)) = step else { break };
            for (item, n) in &step.takes {
                if let Some(item) = ItemId::parse(item) {
                    self.pay(actor, item, *n);
                }
            }
            self.enter_stage(&quest, &step.to);
        }
        self.hand_over(actor);
    }

    pub fn active_objectives(&self) -> Vec<ObjectiveView> {
        let mut out = Vec::new();
        for (id, p) in &self.journal.quests {
            if p.status != QuestStatus::Active {
                continue;
            }
            let Some(quest) = self.quest_book.get(id) else {
                continue;
            };
            let Some(stage) = quest.stage(&p.stage) else {
                continue;
            };
            out.extend(stage.objectives.iter().map(|o| ObjectiveView {
                quest: id.clone(),
                title: quest.title.clone(),
                stage: stage.id.clone(),
                stage_text: stage.text.clone(),
                id: o.id.clone(),
                text: o.text.clone(),
                kind: o.kind.name(),
                target: o.kind.target().into(),
                have: self.have(o, p),
                need: o.kind.needed(),
                any: stage.mode == Mode::Any,
                fails: only_fails(quest, stage, &o.id),
            }));
        }
        out
    }

    /// Every started quest that is still defined, active ones first.
    pub fn quest_views(&self) -> Vec<QuestView> {
        let mut out: Vec<QuestView> = self
            .journal
            .quests
            .iter()
            .filter_map(|(id, p)| {
                let quest = self.quest_book.get(id)?;
                Some(QuestView {
                    id: id.clone(),
                    title: quest.title.clone(),
                    status: p.status,
                    text: quest.stage(&p.stage)?.text.clone(),
                })
            })
            .collect();
        out.sort_by_key(|q| q.status != QuestStatus::Active);
        out
    }

    /// The chosen quest while it is active, otherwise the first active one.
    pub fn tracked_quest(&self) -> Option<String> {
        let active: Vec<String> = self
            .quest_views()
            .into_iter()
            .filter(|q| q.status == QuestStatus::Active)
            .map(|q| q.id)
            .collect();
        self.journal
            .tracked
            .clone()
            .filter(|id| active.contains(id))
            .or_else(|| active.into_iter().next())
    }

    /// False, and nothing changes, unless `id` is an active quest.
    pub fn track_quest(&mut self, id: &str) -> bool {
        let active = self
            .quest_views()
            .iter()
            .any(|q| q.id == id && q.status == QuestStatus::Active);
        if active {
            self.journal.tracked = Some(id.into());
        }
        active
    }
}
