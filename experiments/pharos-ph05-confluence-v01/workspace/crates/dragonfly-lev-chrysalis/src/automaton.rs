//! The budgeted byte automaton that drives Chrysalis traversal (DL-00 section 10).
//!
//! Specialized into 5 monomorphic `fst::Automaton` wrappers (exact, Lev-1, OSA-1, Lev-2, OSA-2)
//! so `IncrementalFstMap::search` compiles a branch-free inner loop per `(Policy, Radius)` with
//! zero runtime policy/radius dispatch on FST edges.

use std::cell::Cell;
use std::rc::Rc;

use dragonfly_lev::{ByteMatcher, ByteState, Policy};
use incremental_fst::fst::Automaton;
use incremental_fst::{IncrementalFstError, IncrementalFstMap};

/// The execution budget of one query. Clones of the automaton share it.
#[derive(Debug)]
pub(crate) struct Budget {
    remaining: Cell<u64>,
    refused: Cell<bool>,
}

impl Budget {
    /// A budget of `work` automaton `accept` calls.
    #[inline]
    pub(crate) fn new(work: u64) -> Rc<Self> {
        Rc::new(Self {
            remaining: Cell::new(work),
            refused: Cell::new(false),
        })
    }

    /// Whether any transition was refused for lack of budget.
    #[inline]
    pub(crate) fn refused(&self) -> bool {
        self.refused.get()
    }

    /// Charges one transition. Returns `false` and records the refusal when none is left.
    #[inline(always)]
    fn charge(&self) -> bool {
        let left = self.remaining.get();
        if left != 0 {
            self.remaining.set(left - 1);
            true
        } else {
            self.refused.set(true);
            false
        }
    }
}

macro_rules! define_budgeted_automaton {
    ($name:ident, $step_fn:ident) => {
        #[derive(Clone, Debug)]
        struct $name {
            matcher: ByteMatcher,
            budget: Rc<Budget>,
        }

        impl Automaton for $name {
            type State = ByteState;

            #[inline(always)]
            fn start(&self) -> ByteState {
                self.matcher.start()
            }

            #[inline(always)]
            fn is_match(&self, state: &ByteState) -> bool {
                self.matcher.verdict(state).accept.is_some()
            }

            #[inline(always)]
            fn can_match(&self, state: &ByteState) -> bool {
                self.matcher.verdict(state).viable
            }

            #[inline(always)]
            fn accept(&self, state: &ByteState, byte: u8) -> ByteState {
                if self.budget.charge() {
                    self.matcher.$step_fn(state, byte)
                } else {
                    self.matcher.dead()
                }
            }
        }
    };
}

define_budgeted_automaton!(ExactAutomaton, step_r0);
define_budgeted_automaton!(Lev1Automaton, step_r1_lev);
define_budgeted_automaton!(Osa1Automaton, step_r1_osa);
define_budgeted_automaton!(Lev2Automaton, step_r2_lev);
define_budgeted_automaton!(Osa2Automaton, step_r2_osa);

/// Dispatches once on `(Policy, Radius)` to run `map.search` with a monomorphized automaton.
pub(crate) fn search_monomorphic(
    map: &IncrementalFstMap,
    matcher: ByteMatcher,
    budget: Rc<Budget>,
) -> Result<Vec<(Vec<u8>, u64)>, IncrementalFstError> {
    let m = matcher.matcher();
    match (m.policy(), m.radius()) {
        (_, 0) => map.search(ExactAutomaton { matcher, budget }),
        (Policy::Levenshtein, 1) => map.search(Lev1Automaton { matcher, budget }),
        (Policy::Osa, 1) => map.search(Osa1Automaton { matcher, budget }),
        (Policy::Levenshtein, _) => map.search(Lev2Automaton { matcher, budget }),
        (Policy::Osa, _) => map.search(Osa2Automaton { matcher, budget }),
        _ => map.search(Osa2Automaton { matcher, budget }),
    }
}
