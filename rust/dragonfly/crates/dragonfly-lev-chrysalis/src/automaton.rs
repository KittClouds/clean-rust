//! The budgeted byte automaton that drives Chrysalis traversal (DL-00 section 10).
//!
//! The work budget is counted in automaton `accept` calls and is shared between clones
//! through `Rc<Cell<_>>`. When it is exhausted, `accept` returns a dead state, `can_match`
//! then prunes the branch, and the refusal is recorded so that the result reports
//! `Incomplete(Work)`. `start` is not charged.

use std::cell::Cell;
use std::rc::Rc;

use dragonfly_lev::{ByteMatcher, ByteState};
use incremental_fst::fst::Automaton;

/// The execution budget of one query. Clones of the automaton share it.
#[derive(Debug)]
pub(crate) struct Budget {
    remaining: Cell<u64>,
    refused: Cell<bool>,
}

impl Budget {
    /// A budget of `work` automaton `accept` calls.
    pub(crate) fn new(work: u64) -> Rc<Self> {
        Rc::new(Self {
            remaining: Cell::new(work),
            refused: Cell::new(false),
        })
    }

    /// Whether any transition was refused for lack of budget.
    pub(crate) fn refused(&self) -> bool {
        self.refused.get()
    }

    /// Charges one transition. Returns `false` and records the refusal when none is left.
    fn charge(&self) -> bool {
        let left = self.remaining.get();
        if left == 0 {
            self.refused.set(true);
            return false;
        }
        self.remaining.set(left - 1);
        true
    }
}

/// The edit automaton, budgeted. Pruning uses the conservative viability of the kernel.
#[derive(Clone, Debug)]
pub(crate) struct BudgetedAutomaton {
    matcher: ByteMatcher,
    budget: Rc<Budget>,
}

impl BudgetedAutomaton {
    /// Pairs a prepared byte matcher with a budget.
    pub(crate) fn new(matcher: ByteMatcher, budget: Rc<Budget>) -> Self {
        Self { matcher, budget }
    }
}

impl Automaton for BudgetedAutomaton {
    type State = ByteState;

    fn start(&self) -> ByteState {
        self.matcher.start()
    }

    fn is_match(&self, state: &ByteState) -> bool {
        self.matcher.verdict(state).accept.is_some()
    }

    fn can_match(&self, state: &ByteState) -> bool {
        self.matcher.verdict(state).viable
    }

    fn accept(&self, state: &ByteState, byte: u8) -> ByteState {
        if self.budget.charge() {
            self.matcher.step(state, byte)
        } else {
            self.matcher.dead()
        }
    }
}
