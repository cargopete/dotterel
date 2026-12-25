//! JSON loading and validation. A bad file is rejected whole, with every problem listed.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::Value;

use super::def::{Condition, Mode, ObjectiveKind, Quest, Stage, Transition};
use crate::ActorKind;
use crate::inventory::{self, ItemId};

/// Problems listed before the rest are only counted.
const MOST_PROBLEMS: usize = 50;
/// Stages of a cycle named before its middle is left out.
const MOST_NAMED: usize = 8;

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
            if problems.len() > MOST_PROBLEMS {
                let more = problems.len() - MOST_PROBLEMS;
                problems.truncate(MOST_PROBLEMS);
                problems.push(format!("and {more} more problems"));
            }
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
    check_possible(
        &q.requires,
        BTreeMap::new(),
        &format!("{at} requires"),
        problems,
    );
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
    check_transitions(s, at, problems);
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

/// Raises what has to be held of `item` to at least `n`.
fn need(held: &mut BTreeMap<ItemId, u32>, item: &str, n: u32) {
    if let Some(item) = ItemId::parse(item) {
        let most = held.entry(item).or_default();
        *most = (*most).max(n);
    }
}

/// Whether `conditions` can all hold at once, while also holding `held`.
fn check_possible(
    conditions: &[Condition],
    mut held: BTreeMap<ItemId, u32>,
    at: &str,
    problems: &mut Vec<String>,
) {
    let mut flags = BTreeMap::new();
    for c in conditions {
        match c {
            Condition::Flag { flag, value } => {
                if flags.insert(flag, value).is_some_and(|v| v != value) {
                    problems.push(format!("{at}: flag '{flag}' must be both set and unset"));
                }
            }
            Condition::Item { item, count } => need(&mut held, item, *count),
            Condition::Done { .. } => {}
        }
    }
    let weights = held.keys().map(|i| inventory::item(*i).weight);
    let heaviest = weights.fold(0.0, f32::max);
    let total: f32 = held
        .iter()
        .map(|(i, n)| inventory::item(*i).weight * *n as f32)
        .sum();
    // Items are taken one at a time and the last may go over, so it does not count.
    if total - heaviest >= inventory::max_capacity() {
        problems.push(format!("{at}: needs more than can be carried ({total} kg)"));
    }
}

/// True if `c` holds whenever `t` is taken.
fn implied(c: &Condition, t: &Transition, mode: Mode) -> bool {
    let paid = |item: &str, count: u32| t.takes.get(item).is_some_and(|n| *n >= count);
    match c {
        // Every objective of an `all` stage is done by the time it is left.
        Condition::Done { .. } if mode == Mode::All => true,
        Condition::Item { item, count } if paid(item, *count) => true,
        _ => t.when.iter().any(|d| match (c, d) {
            (Condition::Flag { flag, value }, Condition::Flag { flag: f, value: v }) => {
                flag == f && value == v
            }
            (Condition::Item { item, count }, Condition::Item { item: i, count: n }) => {
                item == i && n >= count
            }
            (Condition::Done { objective }, Condition::Done { objective: o }) => objective == o,
            _ => false,
        }),
    }
}

/// Transitions nothing can satisfy, and ones an earlier transition always beats.
fn check_transitions(s: &Stage, at: &str, problems: &mut Vec<String>) {
    let collect = |held: &mut BTreeMap<ItemId, u32>, id: Option<&str>| {
        for o in &s.objectives {
            if let ObjectiveKind::Collect { item, count } = &o.kind
                && id.is_none_or(|id| id == o.id)
            {
                need(held, item, *count);
            }
        }
    };
    // What the objectives alone ask for: all of them together, or any one by itself.
    match s.mode {
        Mode::All => {
            let mut held = BTreeMap::new();
            collect(&mut held, None);
            check_possible(&[], held, at, problems);
        }
        Mode::Any => {
            for o in &s.objectives {
                let mut held = BTreeMap::new();
                collect(&mut held, Some(&o.id));
                check_possible(&[], held, at, problems);
            }
        }
    }
    for (i, t) in s.next.iter().enumerate() {
        let at = format!("{at} next '{}'", t.to);
        let mut held = BTreeMap::new();
        if s.mode == Mode::All {
            collect(&mut held, None);
        }
        for c in &t.when {
            if let Condition::Done { objective } = c {
                collect(&mut held, Some(objective));
            }
        }
        for (item, n) in &t.takes {
            need(&mut held, item, *n);
        }
        check_possible(&t.when, held, &at, problems);
        let beaten = s.next[..i].iter().any(|first| {
            first.when.iter().all(|c| implied(c, t, s.mode))
                && first
                    .takes
                    .iter()
                    .all(|(item, n)| t.takes.get(item).is_some_and(|m| m >= n))
        });
        if beaten {
            problems.push(format!("{at}: never taken, an earlier transition wins"));
        }
    }
}

/// Depth first from `root`, noting a cycle for each transition back into the path.
fn walk<'a>(
    stages: &BTreeMap<&'a str, &'a Stage>,
    root: &str,
    done: &mut BTreeSet<&'a str>,
    cycles: &mut Vec<String>,
) {
    let Some((&root, &first)) = stages.get_key_value(root) else {
        return;
    };
    if !done.insert(root) {
        return;
    }
    // Each stage on the path with the transition to try next, and where it is on the path.
    let mut path = vec![(root, first, 0)];
    let mut on_path = BTreeMap::from([(root, 0)]);
    while let Some((id, stage, tried)) = path.last_mut() {
        let Some(t) = stage.next.get(*tried) else {
            on_path.remove(id);
            path.pop();
            continue;
        };
        *tried += 1;
        let to = t.to.as_str();
        if let Some(&i) = on_path.get(to) {
            let names = |from: &[(&str, &Stage, usize)]| {
                let ids: Vec<&str> = from.iter().map(|(id, ..)| *id).collect();
                ids.join(" -> ")
            };
            let cycle = &path[i..];
            let named = if cycle.len() <= MOST_NAMED {
                names(cycle)
            } else {
                let half = MOST_NAMED / 2;
                format!(
                    "{} -> ({} more) -> {}",
                    names(&cycle[..half]),
                    cycle.len() - MOST_NAMED,
                    names(&cycle[cycle.len() - half..])
                )
            };
            cycles.push(format!("{named} -> {to}"));
        } else if let Some((&to, &next)) = stages.get_key_value(to)
            && done.insert(to)
        {
            on_path.insert(to, path.len());
            path.push((to, next, 0));
        }
    }
}

/// Cycles anywhere, and stages the start cannot reach. Walks with its own stack: a long chain
/// would overflow the thread's.
fn check_graph(q: &Quest, at: &str, problems: &mut Vec<String>) {
    // The first of a repeated id, as `Quest::stage` finds it.
    let mut stages = BTreeMap::new();
    for s in &q.stages {
        stages.entry(s.id.as_str()).or_insert(s);
    }

    let (mut done, mut cycles) = (BTreeSet::new(), Vec::new());
    walk(&stages, &q.start, &mut done, &mut cycles);
    if stages.contains_key(q.start.as_str()) {
        for s in &q.stages {
            if !done.contains(s.id.as_str()) {
                problems.push(format!("{at} stage '{}': unreachable from start", s.id));
            }
        }
    }
    for s in &q.stages {
        walk(&stages, &s.id, &mut done, &mut cycles);
    }
    problems.extend(cycles.into_iter().map(|c| format!("{at}: cycle {c}")));
}
