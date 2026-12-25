//! What two players do with each other: handing things over, and agreeing to rest.

use crate::inventory::{ItemId, distance};
use crate::rest::{MAX_REST_HOURS, RestOutcome, RestPlan};
use crate::{ActorId, Sim};

/// How close the partner has to stand to be handed something.
pub const GIVE_RANGE: f32 = 3.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GiveError {
    /// The other is not in the game, is down, or is the giver.
    NoPartner,
    TooFar,
    /// The giver no longer holds that many there.
    NotHeld,
    /// The other cannot take even one.
    NoRoom,
}

/// A rest one player has asked for and the other has not answered. It is not saved.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RestOffer {
    pub by: ActorId,
    pub with: ActorId,
    pub plan: RestPlan,
    pub danger: f64,
}

impl Sim {
    /// Whether this player is in the game and on their feet.
    fn is_standing(&self, actor: ActorId) -> bool {
        self.standing().any(|i| self.players[i].actor == actor)
    }

    /// The other player, if both are in the game and on their feet.
    pub fn partner_of(&self, actor: ActorId) -> Option<ActorId> {
        if !self.is_standing(actor) {
            return None;
        }
        self.standing()
            .map(|i| self.players[i].actor)
            .find(|other| *other != actor)
    }

    /// Hands up to `n` of an item from the pouch or the worn pack to the partner, oldest first,
    /// and returns how many went. What they cannot carry stays where it was.
    pub fn give(
        &mut self,
        from: ActorId,
        to: ActorId,
        from_pack: bool,
        id: ItemId,
        n: u32,
    ) -> Result<u32, GiveError> {
        if from == to || !self.is_standing(from) || !self.is_standing(to) {
            return Err(GiveError::NoPartner);
        }
        let apart = distance(self.character_position(from), self.character_position(to));
        if apart > GIVE_RANGE {
            return Err(GiveError::TooFar);
        }
        let (Some(i), Some(j)) = (self.index_of(from), self.index_of(to)) else {
            return Err(GiveError::NoPartner);
        };
        let inventory = &self.players[i].inventory;
        let container = if from_pack {
            inventory.worn().map(|p| &p.contents)
        } else {
            Some(&inventory.pouch)
        };
        let units = container.map_or_else(Vec::new, |c| c.units(id));
        if n == 0 || units.len() < n as usize {
            return Err(GiveError::NotHeld);
        }
        let mut moved = 0;
        for made in units.into_iter().take(n as usize) {
            if !self.players[j].inventory.add_at(id, 1, made) {
                break;
            }
            self.players[i].inventory.take_unit(id, made, from_pack);
            moved += 1;
        }
        if moved == 0 {
            return Err(GiveError::NoRoom);
        }
        Ok(moved)
    }

    pub fn rest_offer(&self) -> Option<RestOffer> {
        self.rest_offer
    }

    /// Asks the partner to rest. False, with nothing asked, if there is no partner to ask (rest
    /// at once with `rest`), the plan is no good, an enemy is close or a question is open.
    pub fn propose_rest(&mut self, by: ActorId, plan: RestPlan, danger: f64) -> bool {
        let Some(with) = self.partner_of(by) else {
            return false;
        };
        if self.rest_offer.is_some()
            || plan.total() == 0
            || plan.total() > MAX_REST_HOURS
            || self.enemy_near()
        {
            return false;
        }
        self.rest_offer = Some(RestOffer {
            by,
            with,
            plan,
            danger,
        });
        true
    }

    /// False once the open question can no longer be agreed to: one of the two has fallen or
    /// left, or an enemy has come close.
    pub fn rest_offer_holds(&self) -> bool {
        self.rest_offer
            .is_some_and(|o| self.partner_of(o.by) == Some(o.with) && !self.enemy_near())
    }

    /// The asked player agrees, and the rest runs. None, with no time passed, if `actor` is not
    /// the one asked or the question no longer holds (which also closes it).
    pub fn accept_rest(&mut self, actor: ActorId) -> Option<RestOutcome> {
        let offer = self.rest_offer.filter(|o| o.with == actor)?;
        let holds = self.rest_offer_holds();
        self.rest_offer = None;
        holds.then(|| self.rest(offer.plan, offer.danger))
    }

    /// Either of the two calls it off. False if there was nothing of theirs to call off.
    pub fn decline_rest(&mut self, actor: ActorId) -> bool {
        let theirs = self
            .rest_offer
            .is_some_and(|o| o.by == actor || o.with == actor);
        if theirs {
            self.rest_offer = None;
        }
        theirs
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ActorKind;
    use crate::inventory::Container;

    const PLAN: RestPlan = RestPlan {
        sleep: 2,
        guard: 2,
        repair: 0,
    };

    fn pair() -> (Sim, ActorId, ActorId) {
        let mut s = Sim::default();
        let one = s.spawn(ActorKind::Player);
        let two = s.add_player("Elia");
        (s, one, two)
    }

    fn pouch(s: &Sim, a: ActorId) -> &Container {
        &s.character(a).unwrap().inventory.pouch
    }

    fn total(s: &Sim, a: ActorId, id: ItemId) -> u32 {
        s.character(a).unwrap().inventory.count(id)
    }

    #[test]
    fn a_stack_goes_to_a_partner_in_reach_with_its_age() {
        let (mut s, one, two) = pair();
        s.actor_mut(two).unwrap().position = [GIVE_RANGE, 0.0, 0.0];
        let inv = &mut s.character_mut(one).unwrap().inventory;
        inv.pouch.add_made(ItemId::Bread, 7);
        inv.pouch.add_made(ItemId::Bread, 9);
        assert_eq!(s.give(one, two, false, ItemId::Bread, 2), Ok(2));
        assert_eq!(total(&s, one, ItemId::Bread), 0);
        assert_eq!(pouch(&s, two).units(ItemId::Bread), [7, 9]);
    }

    #[test]
    fn nothing_is_given_out_of_reach_or_to_the_fallen_or_gone() {
        let (mut s, one, two) = pair();
        let before = s.players.clone();
        let water = |s: &mut Sim, to| s.give(one, to, false, ItemId::Water, 1);
        assert_eq!(water(&mut s, one), Err(GiveError::NoPartner));
        s.actor_mut(two).unwrap().position = [GIVE_RANGE + 0.1, 0.0, 0.0];
        assert_eq!(water(&mut s, two), Err(GiveError::TooFar));
        s.actor_mut(two).unwrap().position = [0.0; 3];
        s.actor_mut(two).unwrap().vitals.health.drain(1000.0);
        assert_eq!(water(&mut s, two), Err(GiveError::NoPartner));
        s.revive(two);
        s.remove_player(two);
        assert_eq!(water(&mut s, two), Err(GiveError::NoPartner));
        for (a, b) in before.iter().zip(&s.players) {
            assert_eq!(a.inventory, b.inventory);
        }
    }

    #[test]
    fn only_what_is_held_there_can_be_given() {
        let (mut s, one, two) = pair();
        assert_eq!(
            s.give(one, two, false, ItemId::Water, 2),
            Err(GiveError::NotHeld)
        );
        assert_eq!(
            s.give(one, two, false, ItemId::Water, 0),
            Err(GiveError::NotHeld)
        );
        s.character_mut(one).unwrap().inventory.drop_pack([0.0; 3]);
        assert_eq!(
            s.give(one, two, true, ItemId::Firewood, 1),
            Err(GiveError::NotHeld),
            "a pack on the ground gives nothing"
        );
    }

    #[test]
    fn a_full_partner_takes_what_fits_and_the_rest_stays() {
        let (mut s, one, two) = pair();
        s.character_mut(one)
            .unwrap()
            .inventory
            .pouch
            .add(ItemId::Firewood, 300);
        let had = |s: &Sim| total(s, one, ItemId::Firewood) + total(s, two, ItemId::Firewood);
        let before = had(&s);
        let moved = s.give(one, two, false, ItemId::Firewood, 300).unwrap();
        assert!(moved > 0 && moved < 300, "{moved}");
        assert_eq!(had(&s), before, "nothing made or lost");
        assert_eq!(pouch(&s, one).count(ItemId::Firewood), 300 - moved);
        let weight = s.character(one).unwrap().inventory.weight();
        assert_eq!(
            s.give(one, two, false, ItemId::Firewood, 1),
            Err(GiveError::NoRoom)
        );
        assert_eq!(s.character(one).unwrap().inventory.weight(), weight);
    }

    #[test]
    fn rest_waits_for_the_other_and_then_runs_once() {
        let (mut s, one, two) = pair();
        let start = s.clock;
        assert!(s.propose_rest(one, PLAN, 0.0));
        assert!(!s.propose_rest(two, PLAN, 0.0), "one question at a time");
        assert_eq!(s.accept_rest(one), None, "not their own to agree to");
        assert_eq!(s.clock, start);
        assert!(s.rest_offer_holds());
        assert_eq!(s.accept_rest(two).unwrap().hours, 4);
        assert_eq!(s.clock.seconds - start.seconds, 4 * crate::clock::HOUR);
        assert_eq!(s.accept_rest(two), None);
        assert_eq!(s.rest_offer(), None);
    }

    #[test]
    fn either_can_call_it_off() {
        let (mut s, one, two) = pair();
        let start = s.clock;
        for who in [one, two] {
            assert!(s.propose_rest(one, PLAN, 0.0));
            assert!(s.decline_rest(who));
            assert_eq!(s.accept_rest(two), None);
        }
        assert!(!s.decline_rest(one), "nothing open");
        assert_eq!(s.clock, start);
    }

    #[test]
    fn alone_there_is_nobody_to_ask() {
        let (mut s, one, two) = pair();
        s.actor_mut(two).unwrap().vitals.health.drain(1000.0);
        assert!(!s.propose_rest(one, PLAN, 0.0), "the other is down");
        s.revive(two);
        s.remove_player(two);
        assert!(!s.propose_rest(one, PLAN, 0.0), "the other has left");
        assert_eq!(s.partner_of(one), None);
    }

    #[test]
    fn a_question_lapses_when_one_falls_or_leaves_or_an_enemy_comes() {
        type Spoil = fn(&mut Sim, ActorId);
        let spoils: [Spoil; 3] = [
            |s, two| {
                s.actor_mut(two).unwrap().vitals.health.drain(1000.0);
            },
            |s, two| {
                s.remove_player(two);
            },
            |s, _| {
                s.spawn(ActorKind::Bandit);
            },
        ];
        for spoil in spoils {
            let (mut s, one, two) = pair();
            assert!(s.propose_rest(one, PLAN, 0.0));
            spoil(&mut s, two);
            let start = s.clock;
            assert!(!s.rest_offer_holds());
            assert_eq!(s.accept_rest(two), None);
            assert_eq!((s.clock, s.rest_offer()), (start, None));
        }
    }

    #[test]
    fn no_question_for_a_bad_plan() {
        let (mut s, one, _) = pair();
        assert!(!s.propose_rest(one, RestPlan::default(), 0.0));
        let long = RestPlan {
            sleep: MAX_REST_HOURS + 1,
            ..Default::default()
        };
        assert!(!s.propose_rest(one, long, 0.0));
    }
}
