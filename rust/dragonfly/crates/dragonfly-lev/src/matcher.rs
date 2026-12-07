//! Lazy deterministic edit-state transitions over Unicode scalar values.
//!
//! State after consuming `i` scalars holds the clipped dynamic-programming row for the
//! diagonal band of columns `j = i + t - k`, `t in 0..2k+1`. Values are saturated at
//! `k + 1`. For OSA the previous row band and the last consumed scalar are retained.
//! See DL-00 sections 4 and 5 for the recurrence and the viability argument.
//!
//! The verdict is computed once, when a state is built. Reading a verdict, including the
//! viability test that an automaton consults on every traversal step, is then a field read.

use crate::policy::{LevError, Policy, Radius, BAND_WIDTH, MAX_QUERY_SCALARS};
use crate::verify::{injected, Fault};

/// The verdict of one state.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Verdict {
    /// The distance of the consumed text, if it is accepted now.
    pub accept: Option<u8>,
    /// Whether some non-empty continuation can still accept. Conservative: `true` may be a
    /// false positive, never a false negative.
    pub viable: bool,
}

impl Verdict {
    /// A verdict that neither accepts nor continues.
    pub const DEAD: Verdict = Verdict {
        accept: None,
        viable: false,
    };
}

/// An opaque, `Copy` edit state. It holds no heap data.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct EditState {
    consumed: u8,
    cur: [u8; BAND_WIDTH],
    prev: [u8; BAND_WIDTH],
    last: Option<char>,
    alive: bool,
    verdict: Verdict,
}

/// A prepared query with its policy and radius. Cheap to copy, immutable, shareable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Matcher {
    query: [char; MAX_QUERY_SCALARS],
    len: u8,
    policy: Policy,
    radius: u8,
}

impl Matcher {
    /// Prepares `query` for the given policy and radius.
    ///
    /// The query must not exceed [`MAX_QUERY_SCALARS`] scalar values. It is used as given:
    /// no normalization is applied.
    pub fn new(query: &str, policy: Policy, radius: Radius) -> Result<Self, LevError> {
        let count = query.chars().count();
        if count > MAX_QUERY_SCALARS {
            return Err(LevError::QueryTooLong {
                scalars: count,
                limit: MAX_QUERY_SCALARS,
            });
        }
        let mut chars = ['\0'; MAX_QUERY_SCALARS];
        for (slot, c) in chars.iter_mut().zip(query.chars()) {
            *slot = c;
        }
        Ok(Self {
            query: chars,
            len: count as u8,
            policy,
            radius: radius.get(),
        })
    }

    /// The policy this matcher computes.
    pub fn policy(&self) -> Policy {
        self.policy
    }

    /// The radius this matcher admits.
    pub fn radius(&self) -> u8 {
        self.radius
    }

    /// The query length in scalar values.
    pub fn query_len(&self) -> usize {
        usize::from(self.len)
    }

    fn n(&self) -> usize {
        usize::from(self.len)
    }

    fn k(&self) -> usize {
        usize::from(self.radius)
    }

    fn width(&self) -> usize {
        2 * self.k() + 1
    }

    /// The saturation sentinel `k + 1`.
    fn sat(&self) -> u8 {
        self.radius + 1
    }

    fn dead(&self) -> EditState {
        let sat = self.sat();
        EditState {
            consumed: 0,
            cur: [sat; BAND_WIDTH],
            prev: [sat; BAND_WIDTH],
            last: None,
            alive: false,
            verdict: Verdict::DEAD,
        }
    }

    /// The state before any scalar is consumed.
    pub fn start(&self) -> EditState {
        let n = self.n() as i64;
        let k = self.k() as i64;
        let sat = self.sat();
        let mut cur = [sat; BAND_WIDTH];
        for (t, slot) in cur.iter_mut().enumerate().take(self.width()) {
            let j = t as i64 - k;
            *slot = if (0..=n).contains(&j) {
                (j as u8).min(sat)
            } else {
                sat
            };
        }
        let mut state = EditState {
            consumed: 0,
            cur,
            prev: [sat; BAND_WIDTH],
            last: None,
            alive: true,
            verdict: Verdict::DEAD,
        };
        state.verdict = self.compute_verdict(&state);
        state
    }

    /// The verdict of a state. A field read: the verdict was computed when the state was built.
    pub fn verdict(&self, state: &EditState) -> Verdict {
        state.verdict
    }

    /// The verdict of a freshly built live state. Pure and allocation-free.
    fn compute_verdict(&self, state: &EditState) -> Verdict {
        if !state.alive {
            return Verdict::DEAD;
        }
        let n = self.n();
        let k = self.k();
        let w = self.width();

        let accept = {
            let t = n as i64 - i64::from(state.consumed) + k as i64;
            if (0..w as i64).contains(&t) {
                let d = state.cur[t as usize];
                let d = if injected(Fault::AcceptDistance) {
                    d.saturating_add(1)
                } else {
                    d
                };
                if usize::from(d) <= k {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        };

        let mut floor = state.cur[..w].iter().copied().min().unwrap_or(u8::MAX);
        if self.policy == Policy::Osa {
            let previous = state.prev[..w].iter().copied().min().unwrap_or(u8::MAX);
            floor = floor.min(previous);
        }
        let within_radius = if injected(Fault::PrematurePrune) {
            usize::from(floor) < k
        } else {
            usize::from(floor) <= k
        };
        let viable = usize::from(state.consumed) < n + k && within_radius;

        Verdict { accept, viable }
    }

    /// Consumes one scalar. A state that can no longer accept becomes dead.
    pub fn step(&self, state: &EditState, c: char) -> EditState {
        if !state.verdict.viable {
            return self.dead();
        }
        let n = self.n();
        let k = self.k();
        let w = self.width();
        let sat = self.sat();
        let clip = if injected(Fault::Saturation) {
            self.radius
        } else {
            sat
        };
        let i_new = state.consumed + 1;

        let mut next = [sat; BAND_WIDTH];
        for t in 0..w {
            let j = i64::from(i_new) + t as i64 - k as i64;
            next[t] = if j < 0 || j > n as i64 {
                sat
            } else if j == 0 {
                let boundary = if injected(Fault::BandBoundary) {
                    i_new.saturating_sub(1)
                } else {
                    i_new
                };
                boundary.min(clip)
            } else {
                let j = j as usize;
                let mut best = u8::MAX;

                // Deletion: the old row at column j.
                if !injected(Fault::MissingDeletion) {
                    let del = if t + 1 < w {
                        state.cur[t + 1].saturating_add(1)
                    } else {
                        sat.saturating_add(1)
                    };
                    best = best.min(del);
                }

                // Insertion: the new row at column j - 1.
                if !injected(Fault::MissingInsertion) {
                    let ins = if t >= 1 {
                        next[t - 1].saturating_add(1)
                    } else {
                        sat.saturating_add(1)
                    };
                    best = best.min(ins);
                }

                // Substitution or match: the old row at column j - 1.
                let cost = if injected(Fault::SubstitutionCost) {
                    1
                } else if self.query[j - 1] == c {
                    0
                } else {
                    1
                };
                best = best.min(state.cur[t].saturating_add(cost));

                // Restricted adjacent transposition: the row before the old one, at j - 2.
                if self.policy == Policy::Osa
                    && !injected(Fault::MissingTransposition)
                    && i_new >= 2
                    && j >= 2
                    && c == self.query[j - 2]
                    && state.last == Some(self.query[j - 1])
                {
                    best = best.min(state.prev[t].saturating_add(1));
                }

                best.min(clip)
            };
        }

        let mut candidate = EditState {
            consumed: i_new,
            cur: next,
            prev: state.cur,
            last: Some(c),
            alive: true,
            verdict: Verdict::DEAD,
        };
        candidate.verdict = self.compute_verdict(&candidate);
        if candidate.verdict.viable || candidate.verdict.accept.is_some() {
            candidate
        } else {
            self.dead()
        }
    }

    /// The distance of `text` if it is admitted, using the full scalar sequence.
    pub fn distance(&self, text: &str) -> Option<u8> {
        let mut state = self.start();
        for c in text.chars() {
            state = self.step(&state, c);
            if !state.alive {
                return None;
            }
        }
        self.verdict(&state).accept
    }

    /// Whether `text` is admitted.
    pub fn accepts(&self, text: &str) -> bool {
        self.distance(text).is_some()
    }
}
