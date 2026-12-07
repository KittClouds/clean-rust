//! Scan paths: the production transition, overlapping delivery and leftmost-longest arbitration.

use crate::{
    fault, Automaton, Budget, Completion, Control, Match, ScanError, ScanReport, StopReason,
};
use crate::{CHILD, NONE, ROOT};

/// The production transition. From state `s` on byte `c`: probe `base(s) ^ c`, accept when that slot is a
/// child labelled `c`, otherwise follow failure links. Leaves have `base = 0`, and block 0 holds no children,
/// so their probe fails without a branch.
#[inline(always)]
pub(crate) fn step(a: &Automaton, mut s: u32, c: u8, fault: u8) -> u32 {
    // Verification builds bound the failure walk: a corrupted record can form a cycle, and the fault
    // suite must report that as a detection rather than hang. Production builds carry no counter.
    #[cfg(feature = "fault-injection")]
    let mut hops = 0usize;
    loop {
        #[cfg(feature = "fault-injection")]
        {
            hops += 1;
            if hops > a.slots.len() + 2 {
                panic!("failure walk exceeded the slot count");
            }
        }
        let rec = a.slots[s as usize];
        let t = rec.base ^ u32::from(c);
        let cand = a.slots[t as usize];
        let hit = if fault == 2 {
            cand.flags == CHILD
        } else {
            cand.flags == CHILD && cand.check == c
        };
        if hit {
            return t;
        }
        if s == ROOT {
            return ROOT;
        }
        s = rec.fail;
    }
}

/// Applies the verification-only output faults (mode 8 and 9). Mode 0 returns the match unchanged.
#[inline(always)]
fn adjust(mut m: Match, fault: u8) -> Match {
    match fault {
        8 => m.id = m.id.wrapping_add(1),
        9 => m.end = m.end.wrapping_add(1),
        _ => {}
    }
    m
}

/// Builds the overlapping match for pattern `p` ending at `end`.
#[inline(always)]
pub(crate) fn emit_overlap(a: &Automaton, p: u32, end: u32, fault: u8) -> Match {
    let pi = p as usize;
    let len = u32::from(a.plen[pi]);
    adjust(
        Match {
            start: end - len,
            end,
            id: a.pid[pi],
        },
        fault,
    )
}

/// A pending leftmost candidate. It carries the pattern index, not the id, so a candidate that loses
/// arbitration never touches the id table.
#[derive(Clone, Copy)]
struct Cand {
    start: u32,
    end: u32,
    pat: u32,
}

/// Resolves a delivered candidate into a match. The id is read here and only here.
#[inline(always)]
fn deliver(a: &Automaton, c: Cand, fault: u8) -> Match {
    adjust(
        Match {
            start: c.start,
            end: c.end,
            id: a.pid[c.pat as usize],
        },
        fault,
    )
}

/// Leftmost-longest, non-overlapping delivery with head-restart arbitration.
pub(crate) fn leftmost<F>(
    a: &Automaton,
    haystack: &[u8],
    budget: Budget,
    mut on_match: F,
) -> Result<ScanReport, ScanError>
where
    F: FnMut(Match) -> Control,
{
    let fault = fault::mode();
    if a.max_pattern_len == 0 {
        return Ok(ScanReport {
            matches: 0,
            completion: Completion::Complete,
        });
    }
    let n = haystack.len();
    let mut matches = 0u64;
    let mut restart = 0usize;
    while restart < n {
        let mut state = ROOT;
        let mut best: Option<Cand> = None;
        let mut position = restart;
        let mut emitted = false;
        while position < n {
            state = step(a, state, haystack[position], fault);
            position += 1;
            let rec = a.slots[state as usize];
            if rec.head != NONE {
                let p = rec.head;
                let start = (position - usize::from(a.plen[p as usize])) as u32;
                let candidate = Cand {
                    start,
                    end: position as u32,
                    pat: p,
                };
                match best {
                    Some(b) if start > b.start => {}
                    Some(b) if start == b.start => {
                        // Mode 7 keeps the shorter candidate for the same start.
                        if fault != 7 {
                            best = Some(candidate);
                        }
                    }
                    _ => best = Some(candidate),
                }
            }
            if let Some(b) = best {
                if position - usize::from(rec.depth) > b.start as usize {
                    if matches >= budget.max_matches {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::MatchBudget),
                        });
                    }
                    matches += 1;
                    if on_match(deliver(a, b, fault)) == Control::Stop {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::Cancelled),
                        });
                    }
                    restart = b.end as usize;
                    emitted = true;
                    break;
                }
            }
        }
        if !emitted {
            // End of input: every pending candidate is final.
            match best {
                Some(b) => {
                    if matches >= budget.max_matches {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::MatchBudget),
                        });
                    }
                    matches += 1;
                    if on_match(deliver(a, b, fault)) == Control::Stop {
                        return Ok(ScanReport {
                            matches,
                            completion: Completion::Incomplete(StopReason::Cancelled),
                        });
                    }
                    restart = b.end as usize;
                }
                None => break,
            }
        }
    }
    Ok(ScanReport {
        matches,
        completion: Completion::Complete,
    })
}
