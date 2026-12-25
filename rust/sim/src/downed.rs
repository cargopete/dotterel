//! Co-op: a player at no health goes down instead of being defeated, for as long as a partner is
//! standing to get them up. A downed player's actor has no health, so blows, rest and bandits
//! already pass them by. Solo never gets here.

use crate::combat::{Guard, Stability};
use crate::inventory::distance;
use crate::world::{ActorId, Sim};

pub const BLEED_OUT_S: f32 = 45.0;
pub const REVIVE_S: f32 = 3.0;
pub const REVIVE_RANGE: f32 = 2.0;
/// The share of full health someone gets up with.
pub const REVIVE_HEALTH: f32 = 0.3;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Downed {
    /// Real seconds before defeat. At 0 they have bled out and wait for `defeat_for`.
    pub left: f32,
    /// Seconds the partner has held on. Not saved.
    pub held: f32,
}

impl Downed {
    pub(crate) fn new(left: f32) -> Self {
        Self { left, held: 0.0 }
    }
}

impl Sim {
    /// Knocks down a player who has no health left, if a partner is standing. With none, the
    /// party has fallen: this one and anyone already down are out of time, and the caller
    /// defeats them all. A fall is judged once, so a partner who wakes first changes nothing.
    pub fn go_down(&mut self, actor: ActorId) -> bool {
        let Some(i) = self.index_of(actor) else {
            return false;
        };
        let dead = self.actor(actor).is_some_and(|a| !a.vitals.alive());
        if !dead || !self.players[i].joined || self.players[i].downed.is_some() {
            return false;
        }
        if self.standing().next().is_none() {
            // A partner who has left is no part of this fight and keeps their time.
            let party = self.players.iter_mut().filter(|c| c.joined || c.away);
            for d in party.filter_map(|c| c.downed.as_mut()) {
                d.left = 0.0;
            }
            self.players[i].downed = Some(Downed::new(0.0));
            return false;
        }
        self.players[i].downed = Some(Downed::new(BLEED_OUT_S));
        true
    }

    pub fn is_downed(&self, actor: ActorId) -> bool {
        self.bleed_left(actor) > 0.0
    }

    pub fn bleed_left(&self, actor: ActorId) -> f32 {
        self.character(actor)
            .and_then(|c| c.downed)
            .map_or(0.0, |d| d.left)
    }

    pub fn revive_progress(&self, actor: ActorId) -> f32 {
        self.character(actor)
            .and_then(|c| c.downed)
            .map_or(0.0, |d| (d.held / REVIVE_S).min(1.0))
    }

    /// Runs the bleed-out. With nobody standing it ends at once, unless a partner who lost their
    /// controller is expected back, and then it holds. A downed player who has left holds too.
    pub fn bleed(&mut self, dt: f32) {
        let standing = self.standing().next().is_some();
        let expected = self.players.iter().any(|c| c.away);
        for c in self.players.iter_mut().filter(|c| c.joined) {
            let Some(d) = c.downed.as_mut() else {
                continue;
            };
            if standing {
                d.left = (d.left - dt).max(0.0);
            } else if !expected {
                d.left = 0.0;
            }
        }
    }

    /// Whether `by` is standing close enough to a downed `fallen` to get them up.
    pub fn can_revive(&self, by: ActorId, fallen: ActorId) -> bool {
        let joined = |actor| self.character(actor).is_some_and(|c| c.joined);
        by != fallen
            && joined(by)
            && joined(fallen)
            && self.is_downed(fallen)
            && self.actor(by).is_some_and(|a| a.vitals.alive())
            && distance(self.character_position(by), self.character_position(fallen))
                <= REVIVE_RANGE
    }

    /// One step of `by` holding, or not, the revive button by `fallen`. Letting go, stepping
    /// away or falling starts it again. True as `fallen` gets up.
    pub fn hold_revive(&mut self, by: ActorId, fallen: ActorId, holding: bool, dt: f32) -> bool {
        let holding = holding && self.can_revive(by, fallen);
        let Some(d) = self.character_mut(fallen).and_then(|c| c.downed.as_mut()) else {
            return false;
        };
        d.held = if holding { d.held + dt } else { 0.0 };
        // A little short, so that sixtieths of a second add up to three.
        if d.held < REVIVE_S - 0.001 {
            return false;
        }
        if let Some(c) = self.character_mut(fallen) {
            c.downed = None;
        }
        if let Some(a) = self.actor_mut(fallen) {
            let health = &mut a.vitals.health;
            health.current = (health.max * REVIVE_HEALTH).min(health.cap());
            a.stability = Stability::default();
            a.guard = Guard::default();
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ActorKind, save};

    fn pair() -> (Sim, ActorId, ActorId) {
        let mut sim = Sim::default();
        let p1 = sim.spawn(ActorKind::Player);
        let p2 = sim.add_player("Player 2");
        sim.actor_mut(p2).unwrap().position = [1.5, 0.0, 0.0];
        (sim, p1, p2)
    }

    fn kill(sim: &mut Sim, actor: ActorId) {
        sim.apply_hit(actor, 999.0, 0.0);
    }

    /// P2 down beside a standing P1.
    fn down() -> (Sim, ActorId, ActorId) {
        let (mut sim, p1, p2) = pair();
        kill(&mut sim, p2);
        assert!(sim.go_down(p2));
        (sim, p1, p2)
    }

    fn health(sim: &Sim, actor: ActorId) -> f32 {
        sim.actor(actor).unwrap().vitals.health.current
    }

    #[test]
    fn alone_nobody_goes_down() {
        let mut sim = Sim::default();
        let p1 = sim.spawn(ActorKind::Player);
        kill(&mut sim, p1);
        assert!(!sim.go_down(p1));
        assert!(!sim.is_downed(p1));
    }

    #[test]
    fn only_the_fallen_in_play_go_down() {
        let (mut sim, _, p2) = pair();
        assert!(!sim.go_down(p2), "still on their feet");
        sim.remove_player(p2);
        kill(&mut sim, p2);
        assert!(!sim.go_down(p2), "not in the game");
    }

    #[test]
    fn a_partner_revives_at_thirty_percent_with_nothing_lost() {
        let (mut sim, p1, p2) = down();
        let before = sim.character(p2).unwrap().inventory.clone();
        let clock = sim.clock.seconds;
        for _ in 0..179 {
            assert!(!sim.hold_revive(p1, p2, true, 1.0 / 60.0));
        }
        assert!(sim.hold_revive(p1, p2, true, 1.0 / 60.0), "three seconds");
        assert!((health(&sim, p2) - 30.0).abs() < 0.001);
        assert!(!sim.is_downed(p2));
        assert_eq!(sim.character(p2).unwrap().inventory, before);
        assert_eq!(sim.clock.seconds, clock);
        kill(&mut sim, p2);
        assert!(sim.go_down(p2), "and can fall again, with the full time");
        assert_eq!(sim.bleed_left(p2), BLEED_OUT_S);
    }

    #[test]
    fn letting_go_or_stepping_away_starts_the_revive_again() {
        let (mut sim, p1, p2) = down();
        assert!(!sim.hold_revive(p1, p2, true, 2.0));
        assert!(sim.revive_progress(p2) > 0.6);
        assert!(!sim.hold_revive(p1, p2, false, 0.1));
        assert_eq!(sim.revive_progress(p2), 0.0);
        assert!(!sim.hold_revive(p1, p2, true, 2.0));
        sim.actor_mut(p1).unwrap().position = [4.0, 0.0, 0.0];
        assert!(!sim.can_revive(p1, p2));
        assert!(!sim.hold_revive(p1, p2, true, 2.0));
        assert_eq!(sim.revive_progress(p2), 0.0);
        assert!(
            !sim.hold_revive(p2, p2, true, 9.0),
            "nobody gets themselves up"
        );
    }

    #[test]
    fn the_downed_take_no_blows_and_no_part_in_a_fight() {
        let (mut sim, _, p2) = down();
        assert_eq!(sim.apply_hit(p2, 10.0, 0.0), None);
        let bandit = sim.spawn(ActorKind::Bandit);
        sim.actor_mut(bandit).unwrap().position = [30.0, 0.0, 0.0];
        sim.actor_mut(p2).unwrap().position = [30.0, 0.0, 0.0];
        assert!(!sim.enemy_near());
    }

    #[test]
    fn forty_five_seconds_then_defeat() {
        let (mut sim, p1, p2) = down();
        for _ in 0..449 {
            sim.tick(0.1);
        }
        assert!(sim.is_downed(p2));
        sim.tick(0.2);
        assert!(!sim.is_downed(p2));
        assert!(!sim.go_down(p2), "one fall, one bleed-out");
        assert!(!sim.hold_revive(p1, p2, true, 9.0), "too late");
        let clock = sim.clock.seconds;
        assert!(sim.defeat_for(p2));
        assert_eq!(sim.clock.seconds, clock, "the partner is still standing");
        assert_eq!(sim.character(p2).unwrap().downed, None);
        assert!(health(&sim, p2) > 0.0);
        assert!(sim.character(p2).unwrap().inventory.dropped_at().is_some());
    }

    #[test]
    fn both_down_is_the_defeat_of_both() {
        let (mut sim, p1, p2) = down();
        let clock = sim.clock.seconds;
        kill(&mut sim, p1);
        assert!(!sim.go_down(p1));
        assert!(!sim.is_downed(p2), "at once");
        assert!(sim.defeat_for(p2));
        assert!(!sim.go_down(p1), "their waking first changes nothing");
        assert!(sim.defeat_for(p1));
        assert_eq!(sim.clock.seconds, clock + 6 * crate::clock::HOUR);
    }

    #[test]
    fn a_partner_who_leaves_ends_it_and_a_lost_controller_holds_it() {
        let (mut sim, p1, p2) = pair();
        kill(&mut sim, p1);
        assert!(sim.go_down(p1));
        assert!(sim.lose_player(p2));
        sim.bleed(100.0);
        assert_eq!(sim.bleed_left(p1), BLEED_OUT_S);
        sim.add_player("Player 2");
        sim.bleed(5.0);
        assert_eq!(sim.bleed_left(p1), BLEED_OUT_S - 5.0);
        assert!(sim.lose_player(p2));
        sim.remove_player(p2);
        sim.bleed(0.1);
        assert!(!sim.is_downed(p1), "given up on");
    }

    #[test]
    fn a_downed_partner_who_is_away_keeps_their_time() {
        let (mut sim, p1, p2) = down();
        sim.bleed(5.0);
        sim.lose_player(p2);
        sim.bleed(100.0);
        assert!(!sim.can_revive(p1, p2));
        sim.add_player("Player 2");
        assert_eq!(sim.bleed_left(p2), BLEED_OUT_S - 5.0);
    }

    #[test]
    fn p1_falling_alone_does_not_run_out_a_partner_who_has_left() {
        let (mut sim, p1, p2) = down();
        sim.bleed(10.0);
        sim.remove_player(p2);
        kill(&mut sim, p1);
        assert!(!sim.go_down(p1));
        assert!(sim.defeat_for(p1));
        sim.add_player("Player 2");
        assert_eq!(sim.bleed_left(p2), BLEED_OUT_S - 10.0);
    }

    #[test]
    fn p1_falling_with_a_downed_partner_away_is_the_defeat_of_both() {
        let (mut sim, p1, p2) = down();
        sim.lose_player(p2);
        kill(&mut sim, p1);
        assert!(!sim.go_down(p1));
        assert_eq!(sim.bleed_left(p2), 0.0);
    }

    #[test]
    fn a_save_keeps_who_is_down_and_for_how_long() {
        let (mut sim, p1, p2) = down();
        sim.bleed(12.0);
        sim.hold_revive(p1, p2, true, 1.0);
        let mut back = save::from_str(&save::to_string(&sim).unwrap()).unwrap();
        assert_eq!(back.bleed_left(p2), BLEED_OUT_S - 12.0);
        assert_eq!(back.revive_progress(p2), 0.0);
        assert_eq!(health(&back, p2), 0.0);
        back.bleed(1.0);
        assert_eq!(back.bleed_left(p2), BLEED_OUT_S - 12.0, "not yet rejoined");
        back.add_player("Player 2");
        back.bleed(1.0);
        assert_eq!(back.bleed_left(p2), BLEED_OUT_S - 13.0);
    }

    #[test]
    fn a_save_with_nobody_down_says_nothing_of_it() {
        let (sim, ..) = pair();
        assert!(!save::to_string(&sim).unwrap().contains("downed"));
    }
}
