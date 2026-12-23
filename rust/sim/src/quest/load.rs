//! JSON loading and validation. A bad file is rejected whole, with every problem listed.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::Value;

use super::def::{Condition, ObjectiveKind, Quest, Stage};
use crate::ActorKind;
use crate::inventory::ItemId;

#[derive(Debug, thiserror::Error)]
pub enum QuestError {
    #[error("bad quest JSON: {0}")]
    Json(#[from] serde_json::Error),
    #[error("invalid quests:\n{}", .0.join("\n"))]
    Invalid(Vec<String>),
}

impl QuestError {
    /// One line per problem.
    pub fn problems(&self) -> Vec<String> {
        match self {
            Self::Json(_) => vec![self.to_string()],
            Self::Invalid(p) => p.clone(),
        }
    }
}

/// The loaded definitions. Content, not state: saves never hold it.
#[derive(Debug, Clone, Default)]
pub struct QuestBook {
    quests: BTreeMap<String, Quest>,
}

impl QuestBook {
    pub fn get(&self, id: &str) -> Option<&Quest> {
        self.quests.get(id)
    }

    pub fn len(&self) -> usize {
        self.quests.len()
    }

    pub fn is_empty(&self) -> bool {
        self.quests.is_empty()
    }

    /// Adds one quest object, or an array of them. All or nothing.
    pub fn load(&mut self, json: &str) -> Result<(), QuestError> {
        // Parsed straight into the types first, so that errors carry a line and column.
        let quests: Vec<Quest> = if json.trim_start().starts_with('[') {
            serde_json::from_str(json)?
        } else {
            vec![serde_json::from_str(json)?]
        };
        let mut problems = unknown_objective_keys(&serde_json::from_str(json)?);
        let mut seen = BTreeSet::new();
        for q in &quests {
            if self.quests.contains_key(&q.id) || !seen.insert(&q.id) {
                problems.push(format!("quest '{}': duplicate quest id", q.id));
            }
            validate(q, &mut problems);
        }
        if !problems.is_empty() {
            return Err(QuestError::Invalid(problems));
        }
        self.quests
            .extend(quests.into_iter().map(|q| (q.id.clone(), q)));
        Ok(())
    }
}

fn unknown_objective_keys(json: &Value) -> Vec<String> {
    let list = |v: &Value, key: &str| v[key].as_array().cloned().unwrap_or_default();
    let quests = json.as_array().cloned().unwrap_or(vec![json.clone()]);
    let mut problems = Vec::new();
    for q in &quests {
        for s in list(q, "stages") {
            for o in list(&s, "objectives") {
                let extra: &[&str] = match o["type"].as_str() {
                    Some("talk") => &["npc"],
                    Some("kill") => &["target", "count"],
                    Some("collect") => &["item", "count"],
                    Some("reach") => &["place"],
                    Some("flag") => &["flag"],
                    _ => &[],
                };
                for key in o.as_object().into_iter().flat_map(|m| m.keys()) {
                    if !["id", "text", "type"].contains(&key.as_str())
                        && !extra.contains(&key.as_str())
                    {
                        problems.push(format!(
                            "quest {} stage {} objective {}: unknown field '{key}'",
                            q["id"], s["id"], o["id"]
                        ));
                    }
                }
            }
        }
    }
    problems
}

fn validate(q: &Quest, problems: &mut Vec<String>) {
    let at = format!("quest '{}'", q.id);
    if q.id.is_empty() {
        problems.push(format!("{at}: empty quest id"));
    }
    let mut ids = BTreeSet::new();
    for s in &q.stages {
        if s.id.is_empty() || !ids.insert(s.id.as_str()) {
            problems.push(format!("{at}: empty or duplicate stage id '{}'", s.id));
        }
    }
    if !ids.contains(q.start.as_str()) {
        problems.push(format!("{at}: unknown start stage '{}'", q.start));
    }
    for c in &q.requires {
        check_condition(c, None, &format!("{at} requires"), problems);
    }
    for s in &q.stages {
        validate_stage(s, &ids, &format!("{at} stage '{}'", s.id), problems);
    }
    check_graph(q, &at, problems);
}

fn validate_stage(s: &Stage, stages: &BTreeSet<&str>, at: &str, problems: &mut Vec<String>) {
    if s.outcome.is_some() {
        if !s.objectives.is_empty() || !s.next.is_empty() {
            problems.push(format!("{at}: a final stage takes no objectives or next"));
        }
    } else {
        if s.objectives.is_empty() {
            problems.push(format!("{at}: missing objectives (or an outcome)"));
        }
        if s.next.is_empty() {
            problems.push(format!("{at}: dead end, needs next or an outcome"));
        }
    }
    let mut ids = BTreeSet::new();
    for o in &s.objectives {
        if o.id.is_empty() || !ids.insert(o.id.as_str()) {
            problems.push(format!("{at}: empty or duplicate objective id '{}'", o.id));
        }
        let at = format!("{at} objective '{}'", o.id);
        if o.kind.target().is_empty() {
            problems.push(format!("{at}: empty {} target", o.kind.name()));
        }
        if o.kind.needed() == 0 {
            problems.push(format!("{at}: count must be at least 1"));
        }
        match &o.kind {
            ObjectiveKind::Collect { item, .. } => check_item(item, &at, problems),
            ObjectiveKind::Kill { target, .. }
                if matches!(ActorKind::parse(target), None | Some(ActorKind::Player)) =>
            {
                problems.push(format!("{at}: unknown enemy '{target}'"));
            }
            _ => {}
        }
    }
    for t in &s.next {
        if !stages.contains(t.to.as_str()) {
            problems.push(format!("{at}: next points at unknown stage '{}'", t.to));
        }
        for c in &t.when {
            check_condition(c, Some(&ids), at, problems);
        }
        for (item, n) in &t.takes {
            check_item(item, at, problems);
            if *n == 0 {
                problems.push(format!("{at}: takes zero '{item}'"));
            }
        }
    }
    for (item, n) in &s.rewards.items {
        check_item(item, at, problems);
        if *n == 0 {
            problems.push(format!("{at}: reward of zero '{item}'"));
        }
    }
    if s.rewards.flags.iter().any(String::is_empty) {
        problems.push(format!("{at}: empty reward flag"));
    }
}

fn check_item(item: &str, at: &str, problems: &mut Vec<String>) {
    if ItemId::parse(item).is_none() {
        problems.push(format!("{at}: unknown item '{item}'"));
    }
}

/// `objectives` is `None` where there is no stage for `done` to refer to.
fn check_condition(
    c: &Condition,
    objectives: Option<&BTreeSet<&str>>,
    at: &str,
    problems: &mut Vec<String>,
) {
    match c {
        Condition::Flag { flag, .. } if flag.is_empty() => {
            problems.push(format!("{at}: empty flag name"));
        }
        Condition::Flag { .. } => {}
        Condition::Item { item, count } => {
            check_item(item, at, problems);
            if *count == 0 {
                problems.push(format!("{at}: count must be at least 1"));
            }
        }
        Condition::Done { objective } => {
            if !objectives.is_some_and(|ids| ids.contains(objective.as_str())) {
                problems.push(format!("{at}: unknown objective '{objective}'"));
            }
        }
    }
}

/// Cycles anywhere, and stages the start cannot reach.
fn check_graph(q: &Quest, at: &str, problems: &mut Vec<String>) {
    fn visit<'a>(
        q: &'a Quest,
        id: &'a str,
        path: &mut Vec<&'a str>,
        done: &mut BTreeSet<&'a str>,
        cycles: &mut Vec<String>,
    ) {
        if let Some(i) = path.iter().position(|p| *p == id) {
            cycles.push(format!("{} -> {id}", path[i..].join(" -> ")));
            return;
        }
        let Some(stage) = q.stage(id) else { return };
        if !done.insert(id) {
            return;
        }
        path.push(id);
        for t in &stage.next {
            visit(q, &t.to, path, done, cycles);
        }
        path.pop();
    }

    let (mut done, mut cycles) = (BTreeSet::new(), Vec::new());
    visit(q, &q.start, &mut Vec::new(), &mut done, &mut cycles);
    let reachable = done.clone();
    if q.stage(&q.start).is_some() {
        for s in &q.stages {
            if !reachable.contains(s.id.as_str()) {
                problems.push(format!("{at} stage '{}': unreachable from start", s.id));
            }
        }
    }
    for s in &q.stages {
        visit(q, &s.id, &mut Vec::new(), &mut done, &mut cycles);
    }
    problems.extend(cycles.into_iter().map(|c| format!("{at}: cycle {c}")));
}
