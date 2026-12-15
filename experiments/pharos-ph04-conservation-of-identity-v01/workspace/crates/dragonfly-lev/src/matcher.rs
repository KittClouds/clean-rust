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

const NO_LAST: u32 = u32::MAX;
const FLAG_ALIVE: u8 = 0x80;
const FLAG_VIABLE: u8 = 0x40;
const ACCEPT_MASK: u8 = 0x0F;
const ACCEPT_NONE: u8 = 0x0F;

/// Query array padded with 2 leading and 2 trailing `NO_LAST` sentinels so `q[2 + j - 1]` and
/// `q[2 + j - 2]` never require bounds checks inside unrolled DP steps.
const QUERY_PAD_LEFT: usize = 2;
const QUERY_BUF_LEN: usize = MAX_QUERY_SCALARS + 4;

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

/// An opaque, `Copy` edit state (16 bytes, no heap data).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct EditState {
    last: u32,
    consumed: u8,
    flags: u8,
    cur: [u8; BAND_WIDTH],
    prev: [u8; BAND_WIDTH],
}

impl EditState {
    pub(crate) const DEAD_STATE: EditState = EditState {
        last: NO_LAST,
        consumed: 0,
        flags: ACCEPT_NONE,
        cur: [3; BAND_WIDTH],
        prev: [3; BAND_WIDTH],
    };

    #[inline(always)]
    fn pack_flags(alive: bool, viable: bool, accept: Option<u8>) -> u8 {
        let mut f = accept.unwrap_or(ACCEPT_NONE) & ACCEPT_MASK;
        if alive {
            f |= FLAG_ALIVE;
        }
        if viable {
            f |= FLAG_VIABLE;
        }
        f
    }

    #[inline(always)]
    pub(crate) fn is_alive(&self) -> bool {
        (self.flags & FLAG_ALIVE) != 0
    }

    #[inline(always)]
    pub(crate) fn is_viable(&self) -> bool {
        (self.flags & FLAG_VIABLE) != 0
    }

    #[inline(always)]
    pub(crate) fn verdict_inline(&self) -> Verdict {
        let a = self.flags & ACCEPT_MASK;
        Verdict {
            accept: if a == ACCEPT_NONE { None } else { Some(a) },
            viable: (self.flags & FLAG_VIABLE) != 0,
        }
    }
}

/// A prepared query with its policy and radius. Cheap to copy, immutable, shareable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Matcher {
    /// `query[QUERY_PAD_LEFT + j]` is the `j`-th query scalar (`0 <= j < len`).
    query: [u32; QUERY_BUF_LEN],
    len: u8,
    policy: Policy,
    radius: u8,
}

#[inline(always)]
fn any_fault_active() -> bool {
    #[cfg(test)]
    {
        injected(Fault::AcceptDistance)
            || injected(Fault::PrematurePrune)
            || injected(Fault::Saturation)
            || injected(Fault::BandBoundary)
            || injected(Fault::MissingDeletion)
            || injected(Fault::MissingInsertion)
            || injected(Fault::SubstitutionCost)
            || injected(Fault::MissingTransposition)
    }
    #[cfg(not(test))]
    {
        false
    }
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
        let mut chars = [NO_LAST; QUERY_BUF_LEN];
        for (slot, c) in chars[QUERY_PAD_LEFT..].iter_mut().zip(query.chars()) {
            *slot = c as u32;
        }
        Ok(Self {
            query: chars,
            len: count as u8,
            policy,
            radius: radius.get(),
        })
    }

    /// The policy this matcher computes.
    #[inline(always)]
    pub fn policy(&self) -> Policy {
        self.policy
    }

    /// The radius this matcher admits.
    #[inline(always)]
    pub fn radius(&self) -> u8 {
        self.radius
    }

    /// The query length in scalar values.
    #[inline(always)]
    pub fn query_len(&self) -> usize {
        usize::from(self.len)
    }

    #[inline(always)]
    fn n(&self) -> usize {
        usize::from(self.len)
    }

    #[inline(always)]
    fn k(&self) -> usize {
        usize::from(self.radius)
    }

    #[inline(always)]
    fn width(&self) -> usize {
        2 * self.k() + 1
    }

    #[inline(always)]
    fn sat(&self) -> u8 {
        self.radius + 1
    }

    #[inline(always)]
    fn dead(&self) -> EditState {
        EditState::DEAD_STATE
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
            last: NO_LAST,
            consumed: 0,
            flags: FLAG_ALIVE | ACCEPT_NONE,
            cur,
            prev: [sat; BAND_WIDTH],
        };
        let v = self.compute_verdict(&state);
        state.flags = EditState::pack_flags(true, v.viable, v.accept);
        state
    }

    /// The verdict of a state. A field read: the verdict was computed when the state was built.
    #[inline(always)]
    pub fn verdict(&self, state: &EditState) -> Verdict {
        state.verdict_inline()
    }

    /// The verdict of a freshly built live state. Pure and allocation-free.
    fn compute_verdict(&self, state: &EditState) -> Verdict {
        if !state.is_alive() {
            return Verdict::DEAD;
        }
        let n = self.n() as i32;
        let k = self.k() as i32;
        let w = self.width();
        let i = i32::from(state.consumed);

        let accept = {
            let t = n - i + k;
            if t >= 0 && (t as usize) < w {
                let d = state.cur[t as usize];
                let d = if injected(Fault::AcceptDistance) {
                    d.saturating_add(1)
                } else {
                    d
                };
                if i32::from(d) <= k {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        };

        let mut viable = false;
        if i < n + k {
            if injected(Fault::PrematurePrune) {
                let mut floor = state.cur[..w].iter().copied().min().unwrap_or(u8::MAX);
                if self.policy == Policy::Osa {
                    let previous = state.prev[..w].iter().copied().min().unwrap_or(u8::MAX);
                    floor = floor.min(previous);
                }
                viable = i32::from(floor) < k;
            } else {
                let k_u8 = self.radius;
                for t in 0..w {
                    let j = i + t as i32 - k;
                    if j >= 0 && j <= n {
                        let d = state.cur[t];
                        if d < k_u8 || (d == k_u8 && j < n) {
                            viable = true;
                            break;
                        }
                    }
                }
                if !viable && self.policy == Policy::Osa && i >= 1 {
                    let k_u8 = self.radius;
                    for t in 0..w {
                        let j_next = i + 1 + t as i32 - k;
                        if j_next >= 2
                            && j_next <= n
                            && state.prev[t] < k_u8
                            && state.last == self.query[QUERY_PAD_LEFT + j_next as usize - 1]
                        {
                            viable = true;
                            break;
                        }
                    }
                }
            }
        }

        Verdict { accept, viable }
    }

    /// Consumes one scalar. A state that can no longer accept becomes dead.
    #[inline(always)]
    pub fn step(&self, state: &EditState, c: char) -> EditState {
        if !state.is_viable() {
            return EditState::DEAD_STATE;
        }
        if any_fault_active() {
            return self.step_general(state, c);
        }
        let cu = c as u32;
        match (self.policy, self.radius) {
            (_, 0) => self.step_r0(state, cu),
            (Policy::Levenshtein, 1) => self.step_r1_lev(state, cu),
            (Policy::Osa, 1) => self.step_r1_osa(state, cu),
            (Policy::Levenshtein, _) => self.step_r2_lev(state, cu),
            (Policy::Osa, _) => self.step_r2_osa(state, cu),
        }
    }

    /// Specialized `radius == 0` (exact match).
    #[inline(always)]
    pub(crate) fn step_r0(&self, state: &EditState, c: u32) -> EditState {
        let i = usize::from(state.consumed);
        let n = usize::from(self.len);
        if i >= n || self.query[QUERY_PAD_LEFT + i] != c {
            return EditState::DEAD_STATE;
        }
        let i_new = state.consumed + 1;
        let done = usize::from(i_new) == n;
        EditState {
            last: c,
            consumed: i_new,
            flags: EditState::pack_flags(true, !done, if done { Some(0) } else { None }),
            cur: [0, 1, 1, 1, 1],
            prev: state.cur,
        }
    }

    /// Monomorphic unrolled DP: Levenshtein, `radius == 1` (zero OSA branches, zero `prev` reads).
    #[inline(always)]
    pub(crate) fn step_r1_lev(&self, state: &EditState, c: u32) -> EditState {
        let n = usize::from(self.len);
        let i_new = usize::from(state.consumed) + 1;
        let cur = state.cur;
        let q = &self.query;

        // j0 = i_new - 1 => q[2 + j0 - 1] = q[i_new]
        let n0 = if i_new == 1 {
            1u8
        } else if i_new - 1 <= n {
            (cur[1] + 1).min(cur[0] + u8::from(q[i_new] != c)).min(2)
        } else {
            2u8
        };

        // j1 = i_new => q[2 + j1 - 1] = q[i_new + 1]
        let n1 = if i_new <= n {
            (cur[2] + 1)
                .min(n0 + 1)
                .min(cur[1] + u8::from(q[i_new + 1] != c))
                .min(2)
        } else {
            2u8
        };

        // j2 = i_new + 1 => q[2 + j2 - 1] = q[i_new + 2]
        let n2 = if i_new < n {
            (n1 + 1).min(cur[2] + u8::from(q[i_new + 2] != c)).min(2)
        } else {
            2u8
        };

        let accept = if n + 1 >= i_new {
            let t = n + 1 - i_new;
            if t < 3 {
                let d = match t {
                    0 => n0,
                    1 => n1,
                    _ => n2,
                };
                if d <= 1 {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        };

        let viable = i_new < n + 1
            && ((i_new - 1 <= n && (n0 == 0 || (n0 == 1 && i_new - 1 < n)))
                || (i_new <= n && (n1 == 0 || (n1 == 1 && i_new < n)))
                || (i_new < n && (n2 == 0 || (n2 == 1 && i_new + 1 < n))));

        if viable || accept.is_some() {
            EditState {
                last: NO_LAST,
                consumed: i_new as u8,
                flags: EditState::pack_flags(true, viable, accept),
                cur: [n0, n1, n2, 2, 2],
                prev: cur,
            }
        } else {
            EditState::DEAD_STATE
        }
    }

    /// Monomorphic unrolled DP: OSA, `radius == 1` with exact `c == query[j_next - 1]` pruning.
    #[inline(always)]
    pub(crate) fn step_r1_osa(&self, state: &EditState, c: u32) -> EditState {
        let n = usize::from(self.len);
        let i_new = usize::from(state.consumed) + 1;
        let last = state.last;
        let cur = state.cur;
        let prev = state.prev;
        let q = &self.query;

        // j0 = i_new - 1 => q[j0-1]=q[i_new], q[j0-2]=q[i_new-1]
        let n0 = if i_new == 1 {
            1u8
        } else if i_new - 1 <= n {
            let mut best = (cur[1] + 1).min(cur[0] + u8::from(q[i_new] != c));
            if c == q[i_new - 1] && last == q[i_new] {
                best = best.min(prev[0] + 1);
            }
            best.min(2)
        } else {
            2u8
        };

        // j1 = i_new => q[j1-1]=q[i_new+1], q[j1-2]=q[i_new]
        let n1 = if i_new <= n {
            let mut best = (cur[2] + 1)
                .min(n0 + 1)
                .min(cur[1] + u8::from(q[i_new + 1] != c));
            if i_new >= 2 && c == q[i_new] && last == q[i_new + 1] {
                best = best.min(prev[1] + 1);
            }
            best.min(2)
        } else {
            2u8
        };

        // j2 = i_new + 1 => q[j2-1]=q[i_new+2], q[j2-2]=q[i_new+1]
        let n2 = if i_new < n {
            let mut best = (n1 + 1).min(cur[2] + u8::from(q[i_new + 2] != c));
            if i_new >= 2 && c == q[i_new + 1] && last == q[i_new + 2] {
                best = best.min(prev[2] + 1);
            }
            best.min(2)
        } else {
            2u8
        };

        let accept = if n + 1 >= i_new {
            let t = n + 1 - i_new;
            if t < 3 {
                let d = match t {
                    0 => n0,
                    1 => n1,
                    _ => n2,
                };
                if d <= 1 {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        };

        let viable = i_new < n + 1
            && ((i_new - 1 <= n && (n0 == 0 || (n0 == 1 && i_new - 1 < n)))
                || (i_new <= n && (n1 == 0 || (n1 == 1 && i_new < n)))
                || (i_new < n && (n2 == 0 || (n2 == 1 && i_new + 1 < n)))
                // Exact OSA next-step transposition lookahead: requires `c == q[2 + j_next - 1]`
                // where `j_next = i_new + t` => `q[i_new + t + 1]`.
                || (i_new >= 2 && i_new <= n && cur[0] == 0 && c == q[i_new + 1])
                || (i_new < n && cur[1] == 0 && c == q[i_new + 2])
                || (i_new + 2 <= n && cur[2] == 0 && c == q[i_new + 3]));

        if viable || accept.is_some() {
            EditState {
                last: c,
                consumed: i_new as u8,
                flags: EditState::pack_flags(true, viable, accept),
                cur: [n0, n1, n2, 2, 2],
                prev: cur,
            }
        } else {
            EditState::DEAD_STATE
        }
    }

    /// Monomorphic unrolled DP: Levenshtein, `radius == 2` (zero OSA branches, zero `prev` reads).
    #[inline(always)]
    pub(crate) fn step_r2_lev(&self, state: &EditState, c: u32) -> EditState {
        let n = usize::from(self.len);
        let i_new = usize::from(state.consumed) + 1;
        let cur = state.cur;
        let q = &self.query;

        // j0 = i_new - 2 => q[2 + j0 - 1] = q[i_new - 1]
        let n0 = if i_new < 2 {
            3u8
        } else if i_new == 2 {
            2u8
        } else if i_new - 2 <= n {
            (cur[1] + 1)
                .min(cur[0] + u8::from(q[i_new - 1] != c))
                .min(3)
        } else {
            3u8
        };

        // j1 = i_new - 1 => q[2 + j1 - 1] = q[i_new]
        let n1 = if i_new == 1 {
            1u8
        } else if i_new - 1 <= n {
            (cur[2] + 1)
                .min(n0 + 1)
                .min(cur[1] + u8::from(q[i_new] != c))
                .min(3)
        } else {
            3u8
        };

        // j2 = i_new => q[2 + j2 - 1] = q[i_new + 1]
        let n2 = if i_new <= n {
            (cur[3] + 1)
                .min(n1 + 1)
                .min(cur[2] + u8::from(q[i_new + 1] != c))
                .min(3)
        } else {
            3u8
        };

        // j3 = i_new + 1 => q[2 + j3 - 1] = q[i_new + 2]
        let n3 = if i_new < n {
            (cur[4] + 1)
                .min(n2 + 1)
                .min(cur[3] + u8::from(q[i_new + 2] != c))
                .min(3)
        } else {
            3u8
        };

        // j4 = i_new + 2 => q[2 + j4 - 1] = q[i_new + 3]
        let n4 = if i_new + 2 <= n {
            (n3 + 1).min(cur[4] + u8::from(q[i_new + 3] != c)).min(3)
        } else {
            3u8
        };

        let accept = if n + 2 >= i_new {
            let t = n + 2 - i_new;
            if t < 5 {
                let d = match t {
                    0 => n0,
                    1 => n1,
                    2 => n2,
                    3 => n3,
                    _ => n4,
                };
                if d <= 2 {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        };

        let viable = i_new < n + 2
            && ((i_new >= 2 && i_new - 2 <= n && (n0 < 2 || (n0 == 2 && i_new - 2 < n)))
                || (i_new - 1 <= n && (n1 < 2 || (n1 == 2 && i_new - 1 < n)))
                || (i_new <= n && (n2 < 2 || (n2 == 2 && i_new < n)))
                || (i_new < n && (n3 < 2 || (n3 == 2 && i_new + 1 < n)))
                || (i_new + 2 <= n && (n4 < 2 || (n4 == 2 && i_new + 2 < n))));

        if viable || accept.is_some() {
            EditState {
                last: NO_LAST,
                consumed: i_new as u8,
                flags: EditState::pack_flags(true, viable, accept),
                cur: [n0, n1, n2, n3, n4],
                prev: cur,
            }
        } else {
            EditState::DEAD_STATE
        }
    }

    /// Monomorphic unrolled DP: OSA, `radius == 2` with exact `c == query[j_next - 1]` pruning.
    #[inline(always)]
    pub(crate) fn step_r2_osa(&self, state: &EditState, c: u32) -> EditState {
        let n = usize::from(self.len);
        let i_new = usize::from(state.consumed) + 1;
        let last = state.last;
        let cur = state.cur;
        let prev = state.prev;
        let q = &self.query;

        // j0 = i_new - 2 => q[j0-1]=q[i_new-1], q[j0-2]=q[i_new-2]
        let n0 = if i_new < 2 {
            3u8
        } else if i_new == 2 {
            2u8
        } else if i_new - 2 <= n {
            let mut best = (cur[1] + 1).min(cur[0] + u8::from(q[i_new - 1] != c));
            if c == q[i_new - 2] && last == q[i_new - 1] {
                best = best.min(prev[0] + 1);
            }
            best.min(3)
        } else {
            3u8
        };

        // j1 = i_new - 1 => q[j1-1]=q[i_new], q[j1-2]=q[i_new-1]
        let n1 = if i_new == 1 {
            1u8
        } else if i_new - 1 <= n {
            let mut best = (cur[2] + 1)
                .min(n0 + 1)
                .min(cur[1] + u8::from(q[i_new] != c));
            if c == q[i_new - 1] && last == q[i_new] {
                best = best.min(prev[1] + 1);
            }
            best.min(3)
        } else {
            3u8
        };

        // j2 = i_new => q[j2-1]=q[i_new+1], q[j2-2]=q[i_new]
        let n2 = if i_new <= n {
            let mut best = (cur[3] + 1)
                .min(n1 + 1)
                .min(cur[2] + u8::from(q[i_new + 1] != c));
            if i_new >= 2 && c == q[i_new] && last == q[i_new + 1] {
                best = best.min(prev[2] + 1);
            }
            best.min(3)
        } else {
            3u8
        };

        // j3 = i_new + 1 => q[j3-1]=q[i_new+2], q[j3-2]=q[i_new+1]
        let n3 = if i_new < n {
            let mut best = (cur[4] + 1)
                .min(n2 + 1)
                .min(cur[3] + u8::from(q[i_new + 2] != c));
            if i_new >= 2 && c == q[i_new + 1] && last == q[i_new + 2] {
                best = best.min(prev[3] + 1);
            }
            best.min(3)
        } else {
            3u8
        };

        // j4 = i_new + 2 => q[j4-1]=q[i_new+3], q[j4-2]=q[i_new+2]
        let n4 = if i_new + 2 <= n {
            let mut best = (n3 + 1).min(cur[4] + u8::from(q[i_new + 3] != c));
            if i_new >= 2 && c == q[i_new + 2] && last == q[i_new + 3] {
                best = best.min(prev[4] + 1);
            }
            best.min(3)
        } else {
            3u8
        };

        let accept = if n + 2 >= i_new {
            let t = n + 2 - i_new;
            if t < 5 {
                let d = match t {
                    0 => n0,
                    1 => n1,
                    2 => n2,
                    3 => n3,
                    _ => n4,
                };
                if d <= 2 {
                    Some(d)
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        };

        let viable = i_new < n + 2
            && ((i_new >= 2 && i_new - 2 <= n && (n0 < 2 || (n0 == 2 && i_new - 2 < n)))
                || (i_new - 1 <= n && (n1 < 2 || (n1 == 2 && i_new - 1 < n)))
                || (i_new <= n && (n2 < 2 || (n2 == 2 && i_new < n)))
                || (i_new < n && (n3 < 2 || (n3 == 2 && i_new + 1 < n)))
                || (i_new + 2 <= n && (n4 < 2 || (n4 == 2 && i_new + 2 < n)))
                // Exact OSA next-step transposition lookahead: `j_next = i_new + t - 1`,
                // requires `c == q[2 + j_next - 1] = q[i_new + t]`.
                || (i_new >= 3 && i_new - 1 <= n && cur[0] < 2 && c == q[i_new])
                || (i_new >= 2 && i_new <= n && cur[1] < 2 && c == q[i_new + 1])
                || (i_new < n && cur[2] < 2 && c == q[i_new + 2])
                || (i_new + 2 <= n && cur[3] < 2 && c == q[i_new + 3])
                || (i_new + 3 <= n && cur[4] < 2 && c == q[i_new + 4]));

        if viable || accept.is_some() {
            EditState {
                last: c,
                consumed: i_new as u8,
                flags: EditState::pack_flags(true, viable, accept),
                cur: [n0, n1, n2, n3, n4],
                prev: cur,
            }
        } else {
            EditState::DEAD_STATE
        }
    }

    /// Fault-injectable general step (only reached under `#[cfg(test)]` with an active fault).
    #[cold]
    #[allow(clippy::needless_range_loop)]
    fn step_general(&self, state: &EditState, c: char) -> EditState {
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
        let cu = c as u32;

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

                if !injected(Fault::MissingDeletion) {
                    let del = if t + 1 < w {
                        state.cur[t + 1].saturating_add(1)
                    } else {
                        sat.saturating_add(1)
                    };
                    best = best.min(del);
                }

                if !injected(Fault::MissingInsertion) {
                    let ins = if t >= 1 {
                        next[t - 1].saturating_add(1)
                    } else {
                        sat.saturating_add(1)
                    };
                    best = best.min(ins);
                }

                let cost = if injected(Fault::SubstitutionCost) {
                    1
                } else if self.query[QUERY_PAD_LEFT + j - 1] == cu {
                    0
                } else {
                    1
                };
                best = best.min(state.cur[t].saturating_add(cost));

                if self.policy == Policy::Osa
                    && !injected(Fault::MissingTransposition)
                    && i_new >= 2
                    && j >= 2
                    && cu == self.query[QUERY_PAD_LEFT + j - 2]
                    && state.last == self.query[QUERY_PAD_LEFT + j - 1]
                {
                    best = best.min(state.prev[t].saturating_add(1));
                }

                best.min(clip)
            };
        }

        let mut candidate = EditState {
            last: cu,
            consumed: i_new,
            flags: FLAG_ALIVE | ACCEPT_NONE,
            cur: next,
            prev: state.cur,
        };
        let v = self.compute_verdict(&candidate);
        if v.viable || v.accept.is_some() {
            candidate.flags = EditState::pack_flags(true, v.viable, v.accept);
            candidate
        } else {
            self.dead()
        }
    }

    /// The distance of `text` if it is admitted, using the full scalar sequence.
    #[inline]
    pub fn distance(&self, text: &str) -> Option<u8> {
        let mut state = self.start();
        if text.is_ascii() && !any_fault_active() {
            let bytes = text.as_bytes();
            match (self.policy, self.radius) {
                (_, 0) => {
                    for &b in bytes {
                        if !state.is_viable() {
                            return None;
                        }
                        state = self.step_r0(&state, u32::from(b));
                    }
                }
                (Policy::Levenshtein, 1) => {
                    for &b in bytes {
                        if !state.is_viable() {
                            return None;
                        }
                        state = self.step_r1_lev(&state, u32::from(b));
                    }
                }
                (Policy::Osa, 1) => {
                    for &b in bytes {
                        if !state.is_viable() {
                            return None;
                        }
                        state = self.step_r1_osa(&state, u32::from(b));
                    }
                }
                (Policy::Levenshtein, _) => {
                    for &b in bytes {
                        if !state.is_viable() {
                            return None;
                        }
                        state = self.step_r2_lev(&state, u32::from(b));
                    }
                }
                (Policy::Osa, _) => {
                    for &b in bytes {
                        if !state.is_viable() {
                            return None;
                        }
                        state = self.step_r2_osa(&state, u32::from(b));
                    }
                }
            }
            return state.verdict_inline().accept;
        }
        for c in text.chars() {
            state = self.step(&state, c);
            if !state.is_alive() {
                return None;
            }
        }
        state.verdict_inline().accept
    }

    /// Whether `text` is admitted.
    #[inline]
    pub fn accepts(&self, text: &str) -> bool {
        self.distance(text).is_some()
    }
}
