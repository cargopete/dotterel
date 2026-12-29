use super::*;
use crate::attacks::AttackId;
use crate::inventory::ItemId;
use crate::{ActorId, ActorKind, Sim, save};

const SAMPLE: &str = include_str!("../../../../godot/data/quests/cold_hearth.json");

/// The sample quest, started and walked up to the branch.
fn at_the_road() -> Sim {
    let mut sim = Sim::default();
    sim.load_quests(SAMPLE).unwrap();
    sim.start_quest("cold_hearth").unwrap();
    assert!(sim.report_event(Event::Talk("reeve")));
    assert_eq!(stage(&sim), "wood");
    assert!(sim.pick_up(1, ItemId::Firewood));
    assert!(sim.pick_up(2, ItemId::Firewood));
    sim.tick(0.1);
    assert_eq!(stage(&sim), "road");
    sim
}

fn stage(sim: &Sim) -> &str {
    &sim.journal.quests["cold_hearth"].stage
}

fn status(sim: &Sim) -> QuestStatus {
    sim.journal.quests["cold_hearth"].status
}

#[test]
fn branches_give_their_own_rewards() {
    let mut slip = at_the_road();
    assert!(slip.report_event(Event::Reach("far_bank")));
    assert_eq!(
        (stage(&slip), status(&slip)),
        ("slipped", QuestStatus::Completed)
    );
    assert_eq!(slip.journal.coin, 5);
    assert!(slip.journal.flags.is_empty());

    let mut fight = at_the_road();
    let rations = fight.inventory.count(ItemId::Ration);
    assert!(fight.report_event(Event::Kill("bandit", 1)));
    assert_eq!(stage(&fight), "cleared");
    assert_eq!(fight.journal.coin, 12);
    assert_eq!(fight.inventory.count(ItemId::Ration), rations + 2);
    assert!(fight.journal.flags.contains("road_clear"));
    assert!(!fight.report_event(Event::Kill("bandit", 1)), "finished");
    assert_eq!(fight.journal.coin, 12, "rewards are paid once");
}

#[test]
fn a_quest_can_fail() {
    let mut sim = at_the_road();
    assert!(sim.report_event(Event::SetFlag("chapel_stove_cold", true)));
    assert_eq!(
        (stage(&sim), status(&sim)),
        ("too_late", QuestStatus::Failed)
    );
    assert!(sim.journal.flags.contains("reeve_disappointed"));
    assert!(sim.active_objectives().is_empty());
}

#[test]
fn a_kill_in_the_sim_counts_by_itself() {
    for guard_break in [false, true] {
        let mut sim = at_the_road();
        let p = sim.spawn(ActorKind::Player);
        let b = sim.spawn(ActorKind::Bandit);
        sim.actor_mut(b).unwrap().vitals.take_damage(109.0);
        let defence = guard_break.then_some(crate::combat::Defence {
            held_s: 1.0,
            rested_s: 9.0,
        });
        if guard_break {
            sim.actor_mut(b).unwrap().guard.value = 0.0;
        }
        let o = sim.strike(p, AttackId::PlayerSwing, b, defence).unwrap();
        assert!(o.dead, "{o:?}");
        assert_eq!(stage(&sim), "cleared", "guard break {guard_break}");
    }
}

#[test]
fn events_count_only_in_the_current_stage() {
    let mut sim = Sim::default();
    sim.load_quests(SAMPLE).unwrap();
    assert!(!sim.report_event(Event::Talk("reeve")), "not started");
    sim.start_quest("cold_hearth").unwrap();
    assert!(!sim.report_event(Event::Kill("bandit", 1)));
    assert_eq!(stage(&sim), "ask");
}

#[test]
fn objectives_report_progress() {
    let mut sim = Sim::default();
    sim.load_quests(SAMPLE).unwrap();
    sim.start_quest("cold_hearth").unwrap();
    sim.report_event(Event::Talk("reeve"));
    let o = &sim.active_objectives()[0];
    assert_eq!(
        (o.kind, o.target.as_str(), o.have, o.need),
        ("collect", "firewood", 4, 6)
    );
}

#[test]
fn counted_kills_and_item_conditions() {
    let mut sim = Sim::default();
    sim.load_quests(
        r#"{"id":"q","title":"Q","start":"a","requires":[{"type":"flag","flag":"open"}],"stages":[
            {"id":"a","objectives":[{"id":"k","type":"kill","target":"bandit","count":3}],
             "next":[{"to":"rich","when":[{"type":"item","item":"firewood","count":9}]},{"to":"poor"}]},
            {"id":"rich","outcome":"fail"},
            {"id":"poor","outcome":"complete"}]}"#,
    )
    .unwrap();
    assert_eq!(
        sim.start_quest("q"),
        Err(StartError::Unavailable("q".into()))
    );
    sim.report_event(Event::SetFlag("open", true));
    sim.start_quest("q").unwrap();
    assert_eq!(sim.start_quest("q"), Err(StartError::Started("q".into())));
    assert_eq!(sim.start_quest("z"), Err(StartError::Unknown("z".into())));
    sim.report_event(Event::Kill("bandit", 2));
    assert_eq!(sim.journal.quests["q"].stage, "a");
    sim.report_event(Event::Kill("bandit", u32::MAX));
    assert_eq!(sim.journal.quests["q"].stage, "poor");
}

#[test]
fn reward_items_wait_for_room() {
    let mut sim = at_the_road();
    sim.inventory.drop_pack([0.0; 3]);
    while sim.inventory.add(ItemId::Water, 1) {}
    while sim.inventory.add(ItemId::Ration, 1) {}
    sim.report_event(Event::Kill("bandit", 1));
    assert_eq!(sim.journal.owed.get(&ItemId::Ration), Some(&2));
    let had = sim.inventory.count(ItemId::Ration);
    assert!(sim.inventory.pick_up_pack([0.0; 3]));
    sim.tick(0.1);
    assert!(sim.journal.owed.is_empty());
    assert_eq!(
        sim.inventory.count(ItemId::Ration),
        had + 2 + 2,
        "pack held 2"
    );
}

#[test]
fn progress_survives_a_save() {
    let mut sim = Sim::default();
    sim.load_quests(SAMPLE).unwrap();
    sim.start_quest("cold_hearth").unwrap();
    sim.report_event(Event::Talk("reeve"));
    sim.report_event(Event::SetFlag("met", true));
    sim.journal.coin = 7;
    sim.journal.owed.insert(ItemId::Water, 1);
    let text = save::to_string(&sim).unwrap();
    let mut loaded = save::from_str(&text).unwrap();
    assert_eq!(loaded.journal, sim.journal);
    loaded.quest_book = sim.quest_book.clone();
    assert_eq!(loaded.active_objectives(), sim.active_objectives());

    let mut road = at_the_road();
    road.report_event(Event::Reach("far_bank"));
    let loaded = save::from_str(&save::to_string(&road).unwrap()).unwrap();
    assert_eq!(loaded.journal, road.journal);
}

#[test]
fn saves_without_a_journal_still_load() {
    let mut text = save::to_string(&Sim::default()).unwrap();
    let from = text.find("    journal:").unwrap();
    let to = text.rfind("))").unwrap();
    text.replace_range(from..to, "");
    assert!(!text.contains("journal"));
    assert_eq!(save::from_str(&text).unwrap().journal, Journal::default());
}

fn problems(json: &str) -> String {
    let mut book = QuestBook::default();
    let e = book.load(json).expect_err("should be rejected");
    assert!(book.is_empty());
    e.problems().join("\n")
}

fn quest(stages: &str) -> String {
    format!(r#"{{"id":"q","title":"Q","start":"a","stages":[{stages}]}}"#)
}

const TALK: &str = r#""objectives":[{"id":"t","type":"talk","npc":"n"}]"#;

#[test]
fn rejects_bad_graphs() {
    let cycle = quest(&format!(
        r#"{{"id":"a",{TALK},"next":[{{"to":"b"}}]}},{{"id":"b",{TALK},"next":[{{"to":"a"}},{{"to":"c"}}]}},
           {{"id":"c","outcome":"complete"}},{{"id":"d","outcome":"fail"}}"#
    ));
    let p = problems(&cycle);
    assert!(p.contains("cycle a -> b -> a"), "{p}");
    assert!(p.contains("stage 'd': unreachable"), "{p}");

    let p = problems(&quest(&format!(
        r#"{{"id":"a",{TALK},"next":[{{"to":"nowhere"}}]}}"#
    )));
    assert!(p.contains("unknown stage 'nowhere'"), "{p}");
}

#[test]
fn rejects_bad_stages() {
    let p = problems(&quest(
        r#"{"id":"a","next":[{"to":"b","when":[{"type":"done","objective":"zz"}]}]},
           {"id":"b"},{"id":"b","outcome":"complete"}"#,
    ));
    for want in [
        "missing objectives",
        "unknown objective 'zz'",
        "dead end",
        "duplicate stage id 'b'",
    ] {
        assert!(p.contains(want), "{want}: {p}");
    }
}

#[test]
fn rejects_unknown_ids_and_fields() {
    let p = problems(&quest(
        r#"{"id":"a","objectives":[
              {"id":"k","type":"kill","target":"dragon"},
              {"id":"c","type":"collect","item":"gold","count":0},
              {"id":"c","type":"talk","npc":"n","cuont":2}],
            "next":[{"to":"b"}]},
           {"id":"b","outcome":"complete","rewards":{"items":{"gem":1}}}"#,
    ));
    for want in [
        "unknown enemy 'dragon'",
        "unknown item 'gold'",
        "unknown item 'gem'",
        "count must be at least 1",
        "duplicate objective id 'c'",
        "unknown field 'cuont'",
    ] {
        assert!(p.contains(want), "{want}: {p}");
    }
    let p = problems(r#"{"id":"q","title":"Q","start":"a","stagez":[]}"#);
    assert!(p.contains("stagez") && p.contains("line 1"), "{p}");
}

#[test]
fn rejects_duplicate_quest_ids() {
    let mut book = QuestBook::default();
    book.load(SAMPLE).unwrap();
    assert!(book.load(SAMPLE).is_err());
    assert!(problems(&format!("[{SAMPLE},{SAMPLE}]")).contains("duplicate quest id"));
    assert_eq!(book.len(), 1);
}

#[test]
fn reward_food_is_fresh_when_handed_over() {
    let mut sim = Sim::default();
    sim.load_quests(
        r#"{ "id": "q", "title": "Q", "start": "a", "stages": [
            { "id": "a", "objectives": [{ "id": "t", "type": "talk", "npc": "baker" }],
              "next": [{ "to": "b" }] },
            { "id": "b", "outcome": "complete", "rewards": { "items": { "bread": 1 } } }
        ] }"#,
    )
    .unwrap();
    // Longer than bread keeps.
    sim.clock.advance(200 * crate::clock::HOUR);
    sim.start_quest("q").unwrap();
    sim.report_event(Event::Talk("baker"));
    assert_eq!(sim.inventory.count(ItemId::Bread), 1);
    assert_eq!(sim.inventory.spoiled(sim.clock.seconds), 0);
}

#[test]
fn the_journal_lists_quests_and_the_tracked_choice_is_saved() {
    let mut sim = at_the_road();
    let other = SAMPLE
        .replace("cold_hearth", "other_hearth")
        .replace("A Cold Hearth", "Another");
    sim.load_quests(&other).unwrap();
    assert_eq!(sim.tracked_quest().as_deref(), Some("cold_hearth"));
    assert!(!sim.track_quest("other_hearth"), "not started");
    sim.start_quest("other_hearth").unwrap();
    assert!(sim.track_quest("other_hearth"));

    let mut loaded = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
    loaded.quest_book = std::mem::take(&mut sim.quest_book);
    assert_eq!(loaded.tracked_quest().as_deref(), Some("other_hearth"));

    let warnings: Vec<_> = loaded
        .active_objectives()
        .into_iter()
        .filter(|o| o.quest == "cold_hearth")
        .map(|o| (o.id, o.any, o.fails))
        .collect();
    assert_eq!(
        warnings,
        [
            ("fight".into(), true, false),
            ("slip".into(), true, false),
            ("late".into(), true, true)
        ]
    );

    assert!(loaded.report_event(Event::Reach("far_bank")));
    // The second quest still waits for its talk, so it is listed ahead of the finished one.
    let views: Vec<_> = loaded
        .quest_views()
        .into_iter()
        .map(|q| (q.id, q.status))
        .collect();
    assert_eq!(
        views,
        [
            ("other_hearth".into(), QuestStatus::Active),
            ("cold_hearth".into(), QuestStatus::Completed)
        ]
    );
    assert!(!loaded.track_quest("cold_hearth"), "finished");
    assert!(loaded.report_event(Event::Talk("reeve")));
    assert_eq!(loaded.tracked_quest().as_deref(), Some("other_hearth"));
}

#[test]
fn starting_a_quest_does_not_move_the_tracker() {
    let mut sim = at_the_road();
    let earlier = SAMPLE
        .replace("cold_hearth", "a_hearth")
        .replace("A Cold Hearth", "Another");
    sim.load_quests(&earlier).unwrap();
    sim.start_quest("a_hearth").unwrap();
    assert_eq!(sim.tracked_quest().as_deref(), Some("cold_hearth"));
}

const DELIVERY: &str = r#"{ "id": "q", "title": "Q", "start": "a", "stages": [
    { "id": "a", "objectives": [{ "id": "t", "type": "flag", "flag": "hand_over" }],
      "next": [{ "to": "b", "takes": { "firewood": 3 } }] },
    { "id": "b", "outcome": "complete", "rewards": { "coin": 4 } }
] }"#;

#[test]
fn a_transition_takes_what_it_names_once() {
    let mut sim = Sim::default();
    sim.load_quests(DELIVERY).unwrap();
    let wood = sim.inventory.count(ItemId::Firewood);
    sim.start_quest("q").unwrap();
    sim.report_event(Event::SetFlag("hand_over", true));
    assert_eq!(sim.journal.quests["q"].status, QuestStatus::Completed);
    assert_eq!(sim.inventory.count(ItemId::Firewood), wood - 3);
    sim.tick(0.1);
    assert_eq!(sim.inventory.count(ItemId::Firewood), wood - 3);
    assert_eq!(sim.journal.coin, 4);
}

#[test]
fn a_transition_waits_until_it_can_be_paid() {
    let mut sim = Sim::default();
    sim.load_quests(DELIVERY).unwrap();
    assert!(sim.inventory.take(ItemId::Firewood, 2));
    sim.start_quest("q").unwrap();
    sim.report_event(Event::SetFlag("hand_over", true));
    assert_eq!(sim.journal.quests["q"].stage, "a");
    assert_eq!(
        sim.inventory.count(ItemId::Firewood),
        2,
        "nothing is part paid"
    );
    assert_eq!(sim.journal.coin, 0);
    assert!(sim.pick_up(1, ItemId::Firewood));
    sim.tick(0.1);
    assert_eq!(sim.journal.quests["q"].stage, "b");
    assert_eq!(sim.inventory.count(ItemId::Firewood), 0);
}

#[test]
fn rejects_bad_takes() {
    let p = problems(&quest(&format!(
        r#"{{"id":"a",{TALK},"next":[{{"to":"b","takes":{{"gem":1,"water":0}}}}]}},
           {{"id":"b","outcome":"complete"}}"#
    )));
    assert!(p.contains("unknown item 'gem'"), "{p}");
    assert!(p.contains("takes zero 'water'"), "{p}");
}

const TALLY: &str = include_str!("../../../../godot/data/quests/reeves_tally.json");

/// Saves, loads into a fresh sim and loads the definitions again, as a restarted game does.
fn reload(sim: &Sim) -> Sim {
    let mut loaded = save::from_str(&save::to_string(sim).unwrap()).unwrap();
    loaded.load_quests(TALLY).unwrap();
    assert_eq!(loaded.journal, sim.journal);
    assert_eq!(loaded.inventory, sim.inventory);
    assert_eq!(loaded.active_objectives(), sim.active_objectives());
    loaded
}

fn tally_stage(sim: &Sim) -> &str {
    &sim.journal.quests["reeves_tally"].stage
}

/// Checks the stage, then optionally loses a fight there, and goes through a save either way.
fn arrive(mut sim: Sim, stage: &str, defeated: bool) -> Sim {
    assert_eq!(tally_stage(&sim), stage);
    if defeated {
        sim.defeat();
        sim.tick(0.1);
        assert_eq!(tally_stage(&sim), stage, "a defeat moves nothing on");
        assert!(sim.inventory.pick_up_pack([0.0; 3]));
    }
    let mut sim = reload(&sim);
    sim.tick(0.1);
    assert_eq!(tally_stage(&sim), stage);
    sim
}

fn kill_a_bandit(sim: &mut Sim) {
    let b = sim.spawn(ActorKind::Bandit);
    sim.apply_hit(b, 1000.0, 0.0).unwrap();
}

/// The whole chain, saved and loaded at every stage.
fn play_tally(fight: bool, keep: bool, defeated: bool) {
    let mut sim = Sim::default();
    sim.spawn(ActorKind::Player);
    sim.load_quests(TALLY).unwrap();
    sim.start_quest("reeves_tally").unwrap();
    let mut sim = arrive(sim, "ask", defeated);
    sim.report_event(Event::Talk("innkeeper"));
    let mut sim = arrive(sim, "search", defeated);
    sim.report_event(Event::Reach("bandit_camp"));
    let mut sim = arrive(sim, "camp", defeated);
    if fight {
        kill_a_bandit(&mut sim);
    } else {
        sim.report_event(Event::Reach("bandit_chest"));
    }
    let mut sim = arrive(sim, "found", defeated);
    assert_eq!(sim.inventory.count(ItemId::TallyBook), 1);
    let stew = sim.inventory.count(ItemId::Stew);
    let choice = if keep {
        "tally_keep"
    } else {
        "tally_give_reeve"
    };
    sim.report_event(Event::SetFlag(choice, true));
    let end = if keep { "kept" } else { "returned" };
    let sim = arrive(sim, end, defeated);

    let j = &sim.journal;
    assert_eq!(j.quests["reeves_tally"].status, QuestStatus::Completed);
    assert_eq!(j.flags.contains("tally_kept"), keep);
    assert_eq!(j.flags.contains("tally_returned"), !keep);
    assert_eq!(j.coin, if keep { 0 } else { 15 });
    assert_eq!(sim.inventory.count(ItemId::TallyBook), u32::from(keep));
    if keep && !defeated {
        assert_eq!(sim.inventory.count(ItemId::Stew), stew + 2);
        assert!(j.owed.is_empty());
    }
}

#[test]
fn the_tally_plays_through_both_branches() {
    for fight in [false, true] {
        for keep in [false, true] {
            play_tally(fight, keep, false);
        }
    }
}

#[test]
fn the_tally_survives_a_defeat_at_every_stage() {
    for fight in [false, true] {
        for keep in [false, true] {
            play_tally(fight, keep, true);
        }
    }
}

/// With the pouch full the book goes in the pack, which a defeat leaves on the ground.
#[test]
fn a_book_in_a_dropped_pack_waits_for_the_pack() {
    for (choice, end) in [("tally_give_reeve", "returned"), ("tally_keep", "kept")] {
        let mut sim = Sim::default();
        sim.spawn(ActorKind::Player);
        sim.load_quests(TALLY).unwrap();
        // 2 kg of starting pouch and three bundles fill its 5 kg.
        for pickup in 0..3 {
            assert!(sim.pick_up(pickup, ItemId::Firewood));
        }
        sim.start_quest("reeves_tally").unwrap();
        sim.report_event(Event::Talk("innkeeper"));
        sim.report_event(Event::Reach("bandit_camp"));
        sim.report_event(Event::Reach("bandit_chest"));
        assert_eq!(sim.inventory.pouch.count(ItemId::TallyBook), 0);
        sim.defeat();
        sim.report_event(Event::SetFlag(choice, true));
        let mut sim = reload(&sim);
        sim.tick(0.1);
        assert_eq!(tally_stage(&sim), "found", "{choice}: out of reach");
        assert!(sim.inventory.pick_up_pack([0.0; 3]));
        sim.tick(0.1);
        assert_eq!(tally_stage(&sim), end);
    }
}

/// A started quest "q" whose first stage is `a`, ending in a stage "end".
fn started(a: &str) -> Sim {
    let mut sim = Sim::default();
    sim.load_quests(&quest(&format!(
        r#"{a},{{"id":"end","outcome":"complete"}}"#
    )))
    .unwrap();
    sim.start_quest("q").unwrap();
    sim
}

fn drop_wood(sim: &mut Sim) {
    let n = sim.inventory.count(ItemId::Firewood);
    assert!(sim.inventory.take(ItemId::Firewood, n));
}

#[test]
fn a_talk_without_the_goods_does_not_count_later() {
    let talk = r#"{"id":"t","type":"talk","npc":"reeve"}"#;
    let wood = r#"{"id":"c","type":"collect","item":"firewood","count":6}"#;
    let cond = r#"[{"type":"item","item":"firewood","count":6}]"#;
    let stages = [
        format!(r#"{{"id":"a","objectives":[{wood},{talk}],"next":[{{"to":"end"}}]}}"#),
        format!(r#"{{"id":"a","objectives":[{talk}],"next":[{{"to":"end","when":{cond}}}]}}"#),
        format!(
            r#"{{"id":"a","objectives":[{talk}],"next":[{{"to":"end","takes":{{"firewood":6}}}}]}}"#
        ),
        format!(
            r#"{{"id":"a","mode":"any","objectives":[{talk},{{"id":"f","type":"flag","flag":"other"}}],
                "next":[{{"to":"end","when":[{{"type":"done","objective":"t"}}],"takes":{{"firewood":6}}}},
                        {{"to":"end","when":[{{"type":"done","objective":"f"}}]}}]}}"#
        ),
    ];
    for stage in stages {
        let mut sim = started(&stage);
        drop_wood(&mut sim);
        assert!(!sim.report_event(Event::Talk("reeve")), "{stage}");
        assert!(sim.inventory.add(ItemId::Firewood, 6));
        sim.tick(0.1); // nowhere near the reeve
        assert_eq!(sim.journal.quests["q"].stage, "a", "{stage}");
        assert!(sim.report_event(Event::Talk("reeve")), "{stage}");
        assert_eq!(sim.journal.quests["q"].stage, "end", "{stage}");
    }
}

#[test]
fn two_talks_with_the_goods_in_hand_both_count() {
    let mut sim = started(
        r#"{"id":"a","objectives":[{"id":"x","type":"talk","npc":"x"},{"id":"y","type":"talk","npc":"y"}],
            "next":[{"to":"end","takes":{"firewood":1}}]}"#,
    );
    assert!(sim.report_event(Event::Talk("x")));
    assert!(sim.report_event(Event::Talk("y")));
    assert_eq!(sim.journal.quests["q"].stage, "end");
}

#[test]
fn an_any_stage_can_still_ask_for_two_talks() {
    let mut sim = started(
        r#"{"id":"a","mode":"any",
            "objectives":[{"id":"x","type":"talk","npc":"x"},{"id":"y","type":"talk","npc":"y"}],
            "next":[{"to":"end","when":[{"type":"done","objective":"x"},{"type":"done","objective":"y"}]}]}"#,
    );
    assert!(sim.report_event(Event::Talk("x")));
    assert!(sim.report_event(Event::Talk("y")));
    assert_eq!(sim.journal.quests["q"].stage, "end");
}

const WAITING: &str = r#"{"id":"q","title":"Q","start":"a","stages":[
    {"id":"a","rewards":{"coin":2},"objectives":[{"id":"t","type":"talk","npc":"n"}],"next":[{"to":"b"}]},
    {"id":"b","objectives":[{"id":"u","type":"talk","npc":"m"}],"next":[{"to":"end"}]},
    {"id":"end","outcome":"complete"}]}"#;

/// Waiting in stage "b" of `WAITING`, then saved and loaded with `json` as the definitions.
fn reloaded_with(json: &str) -> Sim {
    let mut sim = Sim::default();
    sim.load_quests(WAITING).unwrap();
    sim.start_quest("q").unwrap();
    sim.report_event(Event::Talk("n"));
    let mut loaded = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
    loaded.load_quests(json).unwrap();
    loaded.tick(0.1);
    loaded.tick(0.1);
    loaded
}

#[test]
fn a_vanished_stage_goes_back_to_the_start_and_says_so() {
    let sim = reloaded_with(&WAITING.replace(r#""b""#, r#""b2""#));
    let p = &sim.journal.quests["q"];
    assert_eq!((p.stage.as_str(), p.status), ("a", QuestStatus::Active));
    assert_eq!(sim.active_objectives()[0].id, "t");
    assert_eq!(sim.journal.coin, 2, "the start reward is not paid twice");
    assert_eq!(sim.quest_warnings.len(), 1, "{:?}", sim.quest_warnings);
    assert!(sim.quest_warnings[0].contains("stage 'b'"));
}

#[test]
fn a_removed_quest_keeps_its_progress_and_says_so() {
    let mut sim = reloaded_with(&WAITING.replace(r#""id":"q""#, r#""id":"other""#));
    let p = &sim.journal.quests["q"];
    assert_eq!((p.stage.as_str(), p.status), ("b", QuestStatus::Active));
    assert_eq!(sim.quest_warnings.len(), 1, "{:?}", sim.quest_warnings);
    assert!(sim.quest_warnings[0].contains("'q'"));
    sim.load_quests(WAITING).unwrap();
    sim.report_event(Event::Talk("m"));
    assert_eq!(sim.journal.quests["q"].status, QuestStatus::Completed);
}

#[test]
fn a_stage_that_became_final_is_settled() {
    let sim = reloaded_with(
        r#"{"id":"q","title":"Q","start":"b","stages":[
            {"id":"b","outcome":"complete","rewards":{"coin":9}}]}"#,
    );
    assert_eq!(sim.journal.quests["q"].status, QuestStatus::Completed);
    assert_eq!(sim.journal.coin, 2 + 9, "paid once");
}

/// Problems with a quest whose stage "a" is `a`, followed by final stages "b" and "c".
fn stage_problems(a: &str) -> String {
    let q = quest(&format!(
        r#"{a},{{"id":"b","outcome":"complete"}},{{"id":"c","outcome":"fail"}}"#
    ));
    let mut book = QuestBook::default();
    book.load(&q)
        .err()
        .map_or_else(String::new, |e| e.problems().join("\n"))
}

#[test]
fn rejects_more_than_can_be_carried() {
    let collect = |items: &str| {
        stage_problems(&format!(
            r#"{{"id":"a","objectives":[{items}],"next":[{{"to":"b"}},{{"to":"c","when":[{{"type":"flag","flag":"x"}}]}}]}}"#
        ))
    };
    let wood = |n| format!(r#"{{"id":"w","type":"collect","item":"firewood","count":{n}}}"#);
    let water = r#"{"id":"h","type":"collect","item":"water","count":30}"#;
    // 5 kg of pouch and 50 of pack, and one last load may go over.
    assert!(!collect(&wood(55)).contains("carried"));
    assert!(collect(&wood(56)).contains("carried"));
    assert!(collect(&format!("{},{water}", wood(30))).contains("carried"));
    for t in [
        r#""takes":{"firewood":1000}"#,
        r#""when":[{"type":"item","item":"firewood","count":1000}]"#,
    ] {
        let p = stage_problems(&format!(
            r#"{{"id":"a",{TALK},"next":[{{"to":"b",{t}}},{{"to":"c"}}]}}"#
        ));
        assert!(p.contains("carried"), "{t}: {p}");
    }
}

#[test]
fn rejects_contradictory_conditions() {
    let p = stage_problems(&format!(
        r#"{{"id":"a",{TALK},"next":[{{"to":"b","when":[{{"type":"flag","flag":"x"}},{{"type":"flag","flag":"x","value":false}}]}},{{"to":"c"}}]}}"#
    ));
    assert!(p.contains("both set and unset"), "{p}");
}

#[test]
fn rejects_a_transition_that_an_earlier_one_always_beats() {
    let two = |mode: &str, first: &str, second: &str| {
        stage_problems(&format!(
            r#"{{"id":"a","mode":"{mode}",{TALK},"next":[{{"to":"b"{first}}},{{"to":"c"{second}}}]}}"#
        ))
    };
    let flag = r#","when":[{"type":"flag","flag":"x"}]"#;
    let done = r#","when":[{"type":"done","objective":"t"}]"#;
    let few = r#","when":[{"type":"item","item":"firewood","count":2}]"#;
    let many = r#","when":[{"type":"item","item":"firewood","count":3}]"#;
    let pay = r#","takes":{"firewood":3}"#;
    for (mode, a, b) in [
        ("all", "", flag),
        ("any", "", done),
        ("all", done, flag),
        ("all", flag, flag),
        ("all", few, many),
        ("all", few, pay),
    ] {
        let p = two(mode, a, b);
        assert!(p.contains("never taken"), "{mode} {a} {b}: {p}");
    }
    for (mode, a, b) in [
        ("all", flag, ""),
        ("any", done, flag),
        ("all", many, few),
        ("all", pay, ""),
        ("all", pay, few),
    ] {
        assert_eq!(two(mode, a, b), "", "{mode} {a} {b}");
    }
}

/// A chain of `n` stages. `back` adds a second transition from every stage to the first.
fn chain(n: usize, back: bool) -> String {
    let mut stages: Vec<String> = (0..n)
        .map(|i| {
            let id = if i == 0 { "a".into() } else { format!("s{i}") };
            let next = format!("s{}", i + 1);
            let back = if back {
                r#"{"to":"a","when":[{"type":"flag","flag":"x"}]},"#
            } else {
                ""
            };
            format!(r#"{{"id":"{id}",{TALK},"next":[{back}{{"to":"{next}"}}]}}"#)
        })
        .collect();
    stages.push(format!(r#"{{"id":"s{n}","outcome":"complete"}}"#));
    quest(&stages.join(","))
}

/// A recursive walk aborts the process here on a test thread's small stack.
#[test]
fn a_very_long_chain_loads() {
    QuestBook::default().load(&chain(40_000, false)).unwrap();
}

#[test]
fn the_error_for_a_very_broken_file_stays_short() {
    let mut book = QuestBook::default();
    let e = book.load(&chain(5_000, true)).unwrap_err();
    let text = e.to_string();
    assert!(text.len() < 10_000, "{} bytes", text.len());
    assert!(text.contains("cycle a -> a"), "{text}");
    assert!(text.contains("more problems"), "{text}");
    assert!(
        text.contains("more) ->"),
        "a long cycle names its ends: {text}"
    );
    assert!(e.problems().len() <= 51);
}

const TOLL: &str = r#"{ "id": "toll", "title": "t", "start": "pay", "stages": [
    { "id": "pay", "text": "t",
      "objectives": [{ "id": "nod", "type": "flag", "flag": "paid", "text": "t" }],
      "next": [{ "to": "done", "takes": { "firewood": 6 } }] },
    { "id": "done", "text": "t", "outcome": "complete",
      "rewards": { "items": { "stew": 2 } } }
] }"#;

/// Two players, each with the four firewood of a starting kit.
fn two_at_the_toll() -> (Sim, ActorId, ActorId) {
    let mut sim = Sim::default();
    sim.load_quests(TOLL).unwrap();
    let one = sim.spawn(ActorKind::Player);
    sim.players[0].actor = one;
    let two = sim.add_player("Elia");
    sim.start_quest("toll").unwrap();
    (sim, one, two)
}

fn wood(sim: &Sim, actor: ActorId) -> u32 {
    sim.character(actor)
        .unwrap()
        .inventory
        .count(ItemId::Firewood)
}

#[test]
fn a_hand_in_takes_from_the_one_who_made_it_then_the_partner() {
    for talker in [0, 1] {
        let (mut sim, one, two) = two_at_the_toll();
        let (me, other) = if talker == 0 { (one, two) } else { (two, one) };
        assert!(sim.report_event_by(me, Event::SetFlag("paid", true)));
        assert_eq!((wood(&sim, me), wood(&sim, other)), (0, 2));
        let stew = |a| sim.character(a).unwrap().inventory.count(ItemId::Stew);
        assert_eq!((stew(me), stew(other)), (2, 0));
    }
}

#[test]
fn a_partner_who_is_away_cannot_pay_and_leaves_quest_items_behind() {
    let (mut sim, one, two) = two_at_the_toll();
    let inventory = &mut sim.character_mut(two).unwrap().inventory;
    assert!(inventory.add(ItemId::TallyBook, 1));
    // Even from a pack left lying, which only its owner could pick up again.
    let pack = inventory.pack.as_mut().unwrap();
    pack.contents.add(ItemId::TallyBook, 1);
    assert!(sim.drop_pack_for(two));
    assert!(sim.remove_player(two));
    sim.report_event_by(one, Event::SetFlag("paid", true));
    sim.update_quests();
    assert_eq!(sim.quest_views()[0].status, QuestStatus::Active);
    let mut sim = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
    sim.load_quests(TOLL).unwrap();
    sim.update_quests();
    assert_eq!(sim.owned(ItemId::TallyBook), 2);
    assert_eq!(sim.carried(ItemId::TallyBook), 2);
    assert_eq!(sim.add_player("Elia"), two);
    sim.update_quests();
    let books = |a| sim.character(a).unwrap().inventory.count(ItemId::TallyBook);
    assert_eq!((books(one), books(two)), (2, 0));
}

#[test]
fn what_a_partner_who_is_away_carries_is_not_counted_or_taken() {
    let (mut sim, one, two) = two_at_the_toll();
    assert!(sim.remove_player(two));
    assert_eq!(sim.carried(ItemId::Firewood), 4);
    sim.report_event_by(one, Event::SetFlag("paid", true));
    assert_eq!(sim.quest_views()[0].status, QuestStatus::Active);
    assert_eq!((wood(&sim, one), wood(&sim, two)), (4, 4));
    // Enough in hand now: it all comes from there, even if the absent one is named.
    let inventory = &mut sim.character_mut(one).unwrap().inventory;
    assert!(inventory.add(ItemId::Firewood, 2));
    sim.report_event_by(two, Event::SetFlag("paid", true));
    assert_eq!(sim.quest_views()[0].status, QuestStatus::Completed);
    assert_eq!((wood(&sim, one), wood(&sim, two)), (0, 4));
}

#[test]
fn starting_a_quest_gives_the_asker_first_claim() {
    let (mut sim, one, two) = two_at_the_toll();
    // Met before it is asked for, so the hand-in happens in the asking.
    sim.load_quests(&TOLL.replace("\"toll\"", "\"again\""))
        .unwrap();
    sim.journal.flags.insert("paid".into());
    sim.start_quest_by(two, "again").unwrap();
    assert_eq!((wood(&sim, one), wood(&sim, two)), (2, 0));
}

#[test]
fn a_second_players_guard_break_wins_them_the_reward() {
    let mut sim = at_the_road();
    let one = sim.spawn(ActorKind::Player);
    sim.players[0].actor = one;
    let two = sim.add_player("Elia");
    let bandit = sim.spawn(ActorKind::Bandit);
    sim.actor_mut(bandit).unwrap().vitals.take_damage(109.0);
    sim.actor_mut(bandit).unwrap().guard.value = 0.0;
    let rations = |sim: &Sim, a| sim.character(a).unwrap().inventory.count(ItemId::Ration);
    let before = (rations(&sim, one), rations(&sim, two));
    let defence = crate::combat::Defence {
        held_s: 1.0,
        rested_s: 9.0,
    };
    let hit = sim.strike(two, AttackId::PlayerSwing, bandit, Some(defence));
    assert!(hit.unwrap().dead);
    assert_eq!(stage(&sim), "cleared");
    assert_eq!(
        (rations(&sim, one), rations(&sim, two)),
        (before.0, before.1 + 2)
    );
}

#[test]
fn a_reward_waits_rather_than_go_to_a_fallen_partner() {
    let mut sim = at_the_road();
    let one = sim.spawn(ActorKind::Player);
    sim.players[0].actor = one;
    let two = sim.add_player("Elia");
    let rations = |sim: &Sim, a| sim.character(a).unwrap().inventory.count(ItemId::Ration);
    while sim
        .character_mut(one)
        .unwrap()
        .inventory
        .add(ItemId::Herbs, 1)
    {}
    let before = (rations(&sim, one), rations(&sim, two));
    sim.apply_hit(two, 1000.0, 0.0).unwrap();
    sim.report_event_by(one, Event::Kill("bandit", 1));
    assert_eq!(stage(&sim), "cleared");
    assert_eq!((rations(&sim, one), rations(&sim, two)), before);
    // Robbed of nothing they were never given, and up again with room.
    assert!(sim.defeat_for(two));
    sim.update_quests();
    // The pouch was emptied and the pack dropped: these two are the reward.
    assert_eq!(rations(&sim, two), 2);
    assert!(sim.journal.owed.is_empty());
}

#[test]
fn a_reward_the_one_who_earned_it_cannot_hold_goes_to_the_partner() {
    let mut sim = at_the_road();
    let one = sim.spawn(ActorKind::Player);
    sim.players[0].actor = one;
    let two = sim.add_player("Elia");
    let rations = |sim: &Sim, a| sim.character(a).unwrap().inventory.count(ItemId::Ration);
    let full = sim.character_mut(one).unwrap();
    full.inventory.drop_pack([0.0; 3]);
    while full.inventory.add(ItemId::Herbs, 1) {}
    let before = (rations(&sim, one), rations(&sim, two));
    sim.report_event_by(one, Event::Kill("bandit", 1));
    assert_eq!(
        (rations(&sim, one), rations(&sim, two)),
        (before.0, before.1 + 2)
    );
    assert!(sim.journal.owed.is_empty());
}

#[test]
fn cold_hearth_wood_fits_with_the_pack_and_needs_it_when_dropped() {
    // Solo, pack worn: starts with 4 firewood in the worn pack; 2 pickups finish the wood stage,
    // and all 15 world firewood pickups fit (3 in pouch, 12 overflowing into the pack).
    let mut sim = Sim::default();
    sim.spawn(ActorKind::Player);
    sim.load_quests(SAMPLE).unwrap();
    sim.start_quest("cold_hearth").unwrap();
    assert!(sim.report_event(Event::Talk("reeve")));
    assert_eq!(stage(&sim), "wood");
    assert_eq!(sim.carried(ItemId::Firewood), 4);
    for pickup in [0, 1] {
        assert!(sim.pick_up(pickup, ItemId::Firewood));
    }
    sim.tick(0.1);
    assert_eq!(sim.carried(ItemId::Firewood), 6);
    assert_eq!(stage(&sim), "road");
    // Remaining 12 scattered logs plus the bridge firewood (pickup id 16).
    for pickup in (2..14).chain(std::iter::once(16)) {
        assert!(
            sim.pick_up(pickup, ItemId::Firewood),
            "pickup {pickup} fits"
        );
    }
    assert_eq!(sim.inventory.pouch.count(ItemId::Firewood), 3);
    assert_eq!(sim.carried(ItemId::Firewood), 19);

    // Solo, pack dropped: starting pouch (2 kg used of 5 kg) holds only 3 firewood; an empty pouch
    // after defeat holds at most 5 firewood, so picking up the 6th fails until the pack is worn.
    let mut dropped = Sim::default();
    dropped.spawn(ActorKind::Player);
    dropped.load_quests(SAMPLE).unwrap();
    dropped.start_quest("cold_hearth").unwrap();
    assert!(dropped.report_event(Event::Talk("reeve")));
    assert!(dropped.drop_pack());
    assert_eq!(dropped.carried(ItemId::Firewood), 0);
    for pickup in 0..3 {
        assert!(dropped.pick_up(pickup, ItemId::Firewood));
    }
    assert!(!dropped.pick_up(3, ItemId::Firewood), "pouch full at 5 kg");
    dropped.defeat();
    assert_eq!(dropped.inventory.pouch.weight(), 0.0);
    for pickup in 3..8 {
        assert!(dropped.pick_up(pickup, ItemId::Firewood));
    }
    assert!(
        !dropped.pick_up(8, ItemId::Firewood),
        "empty 5 kg pouch caps at 5 firewood"
    );
    dropped.tick(0.1);
    assert_eq!(stage(&dropped), "wood");
    assert!(dropped.pick_up_pack());
    dropped.tick(0.1);
    assert_eq!(dropped.carried(ItemId::Firewood), 9);
    assert_eq!(stage(&dropped), "road");
}

#[test]
fn cold_hearth_wood_completes_in_coop_even_with_one_pack_dropped() {
    let mut sim = Sim::default();
    let one = sim.spawn(ActorKind::Player);
    let two = sim.add_player("Elia");
    sim.load_quests(SAMPLE).unwrap();
    assert!(sim.drop_pack_for(one));
    sim.start_quest_by(one, "cold_hearth").unwrap();
    assert!(sim.report_event_by(one, Event::Talk("reeve")));
    assert_eq!(stage(&sim), "wood");
    assert_eq!(sim.carried(ItemId::Firewood), 4);
    assert!(sim.pick_up_for(one, 0, ItemId::Firewood));
    assert!(sim.pick_up_for(one, 1, ItemId::Firewood));
    sim.tick(0.1);
    assert_eq!(sim.carried(ItemId::Firewood), 6);
    assert_eq!(stage(&sim), "road");
    let _ = two;
}
