//! Quests as data: a DAG of stages, each with objectives and ordered transitions. `def` is what a
//! JSON file holds, `load` parses and validates it, `journal` is the saved progress.

mod def;
mod journal;
mod load;

pub use def::{
    Condition, Mode, Objective, ObjectiveKind, Outcome, Quest, Rewards, Stage, Transition,
};
pub use journal::{Event, Journal, ObjectiveView, Progress, QuestStatus, QuestView, StartError};
pub use load::{QuestBook, QuestError};

#[cfg(test)]
mod tests;
