//! Unit tests: representation invariants (DW-00 section 4, I1–I8), fixtures and refusal arms.
//! Parity against an independent reference over seeded corpora lives in `tests/parity.rs`.

use crate::{
    Automaton, Budget, BuildError, Completion, Control, Limits, Match, Pattern, Scratch,
    StopReason, BLOCK_SLOTS, CHILD, NONE, ROOT,
};

fn p(bytes: &[u8], id: u32) -> Pattern<'_> {
    Pattern { bytes, id }
}

fn build(patterns: &[Pattern<'_>]) -> Automaton {
    Automaton::build(patterns, Limits::ENVELOPE).expect("build")
}

/// Walks the exact trie path of every pattern through the slot representation (no failure links) and
/// checks each invariant that does not need the text.
fn check_invariants(a: &Automaton, patterns: &[Pattern<'_>]) {
    let slots = &a.slots;
    assert!(!slots.is_empty());
    assert_eq!(slots.len() % BLOCK_SLOTS, 0, "I8: whole blocks");
    assert_eq!(slots[ROOT as usize].flags, 0, "I5: root is not a child");

    // I4: occupancy. Every non-root state is one CHILD slot; every other slot is vacant.
    let children = slots.iter().filter(|s| s.flags == CHILD).count();
    assert_eq!(children, a.states - 1, "I4: child slots equal states - 1");
    assert!(slots.iter().all(|s| s.flags == 0 || s.flags == CHILD));

    // I1: bases of internal states are unique, and never fall in block 0.
    let mut bases: Vec<u32> = slots
        .iter()
        .filter(|s| s.base != 0)
        .map(|s| s.base)
        .collect();
    bases.sort_unstable();
    assert!(
        bases.iter().all(|&b| b as usize >= BLOCK_SLOTS),
        "I1: no base in block 0"
    );
    assert!(
        bases.windows(2).all(|w| w[0] != w[1]),
        "I1: bases are unique"
    );

    // I8: every child slot is reachable from its parent's base (checked below per pattern), and every
    // base stays inside the physical array.
    for s in slots {
        assert!(
            (s.base as usize) < slots.len() || s.base == 0,
            "I8: base in range"
        );
    }

    // I2: for every CHILD slot, the parent is the unique state whose base equals `slot ^ check`.
    let base_owner = |b: u32| -> Option<usize> {
        slots
            .iter()
            .enumerate()
            .find(|(_, s)| s.base == b && b != 0)
            .map(|(i, _)| i)
    };
    for (t, s) in slots.iter().enumerate() {
        if s.flags == CHILD {
            let parent = base_owner(t as u32 ^ u32::from(s.check)).expect("I2: parent exists");
            assert_ne!(parent, t);
            assert!(slots[parent].flags == CHILD || parent == ROOT as usize);
        }
    }

    // I2 on the patterns: every trie path is exactly represented by base ^ label.
    for pat in patterns {
        let mut state = ROOT;
        for &c in pat.bytes {
            let t = slots[state as usize].base ^ u32::from(c);
            let cand = slots[t as usize];
            assert_eq!(cand.flags, CHILD, "I2: pattern edge present");
            assert_eq!(cand.check, c, "I2: label matches");
            state = t;
        }
        // The terminal state's head is the pattern itself (depth equals its length).
        let head = slots[state as usize].head;
        assert_ne!(head, NONE, "terminal has a head");
        assert_eq!(
            a.pid[head as usize], pat.id,
            "terminal head identifies the pattern"
        );
        assert_eq!(slots[state as usize].depth as usize, pat.bytes.len());
    }
}

#[test]
fn ushers_and_outputs_in_contract_order() {
    let pats = [p(b"he", 1), p(b"she", 2), p(b"his", 3), p(b"hers", 4)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let every = a.collect_overlapping(b"ushers").unwrap();
    assert_eq!(
        every,
        vec![
            Match {
                start: 1,
                end: 4,
                id: 2
            },
            Match {
                start: 2,
                end: 4,
                id: 1
            },
            Match {
                start: 2,
                end: 6,
                id: 4
            },
        ]
    );
}

#[test]
fn historical_families_and_leftmost() {
    let pats = [p(b"a", 1), p(b"aa", 2), p(b"aaa", 3), p(b"aaaa", 4)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let mut scratch = Scratch::new();
    let mut got = Vec::new();
    let report = a
        .leftmost_longest(b"aaaaaaaaa", &mut scratch, Budget::UNLIMITED, |m| {
            got.push(m);
            Control::Continue
        })
        .unwrap();
    assert_eq!(report.completion, Completion::Complete);
    // Nine bytes: two aaaa matches, then the ninth byte is the single-byte pattern.
    assert_eq!(
        got,
        vec![
            Match {
                start: 0,
                end: 4,
                id: 4
            },
            Match {
                start: 4,
                end: 8,
                id: 4
            },
            Match {
                start: 8,
                end: 9,
                id: 1
            },
        ]
    );
}

#[test]
fn leftmost_prefers_earliest_start_over_earlier_end() {
    let pats = [p(b"bcd", 1), p(b"abc", 2)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let got = a.collect_leftmost(b"abcd").unwrap();
    assert_eq!(
        got,
        vec![Match {
            start: 0,
            end: 3,
            id: 2
        }]
    );
}

#[test]
fn leftmost_resumes_after_the_chosen_match() {
    let pats = [p(b"ann", 1), p(b"ann smith", 2), p(b"smith", 3)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let got = a.collect_leftmost(b"ann smith ann").unwrap();
    assert_eq!(
        got,
        vec![
            Match {
                start: 0,
                end: 9,
                id: 2
            },
            Match {
                start: 10,
                end: 13,
                id: 1
            },
        ]
    );
}

#[test]
fn byte_zero_and_byte_255_and_full_alphabet() {
    let singles: Vec<[u8; 1]> = (0..=255u8).map(|b| [b]).collect();
    let pats: Vec<Pattern<'_>> = singles
        .iter()
        .enumerate()
        .map(|(i, s)| p(s, i as u32 + 1))
        .collect();
    let a = build(&pats);
    check_invariants(&a, &pats);
    let text: Vec<u8> = (0..=255u8).collect();
    let got = a.collect_overlapping(&text).unwrap();
    assert_eq!(got.len(), 256);
    for (i, m) in got.iter().enumerate() {
        assert_eq!((m.start as usize, m.end as usize), (i, i + 1));
        assert_eq!(m.id, i as u32 + 1);
    }
    assert_eq!(a.stats().blocks, a.stats().slots / BLOCK_SLOTS);
}

#[test]
fn shared_prefixes_and_long_repeats() {
    let long = vec![b'a'; 256];
    let pats = [p(b"ab", 1), p(b"abc", 2), p(b"abcd", 3), p(&long, 4)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let text = vec![b'a'; 300];
    let got = a.collect_leftmost(&text).unwrap();
    assert_eq!(got.len(), 1);
    assert_eq!(
        got[0],
        Match {
            start: 0,
            end: 256,
            id: 4
        }
    );
}

#[test]
fn utf8_byte_spans_are_exact() {
    let pats = [p("é".as_bytes(), 1), p("日本".as_bytes(), 2)];
    let a = build(&pats);
    check_invariants(&a, &pats);
    let text = "x日本é".as_bytes();
    let got = a.collect_leftmost(text).unwrap();
    assert_eq!(
        got,
        vec![
            Match {
                start: 1,
                end: 7,
                id: 2
            },
            Match {
                start: 7,
                end: 9,
                id: 1
            },
        ]
    );
}

#[test]
fn empty_inventory_and_empty_input() {
    let a = build(&[]);
    assert_eq!(a.stats().outputs, 0);
    assert!(a.collect_overlapping(b"abc").unwrap().is_empty());
    assert!(a.collect_leftmost(b"abc").unwrap().is_empty());
    let b = build(&[p(b"x", 1)]);
    assert!(b.collect_leftmost(b"").unwrap().is_empty());
    assert!(b.collect_overlapping(b"").unwrap().is_empty());
}

#[test]
fn refusal_of_empty_duplicate_reserved_and_oversized() {
    assert_eq!(
        Automaton::build(&[p(b"a", 1), p(b"", 2)], Limits::ENVELOPE).unwrap_err(),
        BuildError::EmptyPattern { index: 1 }
    );
    assert_eq!(
        Automaton::build(&[p(b"a", 1), p(b"b", 2), p(b"a", 3)], Limits::ENVELOPE).unwrap_err(),
        BuildError::DuplicatePattern { index: 2, first: 0 }
    );
    assert_eq!(
        Automaton::build(&[p(b"a", NONE)], Limits::ENVELOPE).unwrap_err(),
        BuildError::IdentifierReserved { index: 0 }
    );
    let long = vec![b'z'; 257];
    assert_eq!(
        Automaton::build(&[p(&long, 1)], Limits::ENVELOPE).unwrap_err(),
        BuildError::PatternTooLong {
            index: 0,
            len: 257,
            max: 256
        }
    );
}

#[test]
fn limits_are_enforced_with_typed_errors() {
    let small = Limits {
        max_patterns: 1,
        ..Limits::ENVELOPE
    };
    assert_eq!(
        Automaton::build(&[p(b"a", 1), p(b"b", 2)], small).unwrap_err(),
        BuildError::TooManyPatterns { count: 2, max: 1 }
    );
    let total = Limits {
        max_total_pattern_bytes: 3,
        ..Limits::ENVELOPE
    };
    assert_eq!(
        Automaton::build(&[p(b"ab", 1), p(b"cd", 2)], total).unwrap_err(),
        BuildError::TotalPatternBytesExceeded { total: 4, max: 3 }
    );
    let states = Limits {
        max_states: 4,
        ..Limits::ENVELOPE
    };
    assert_eq!(
        Automaton::build(&[p(b"abcd", 1)], states).unwrap_err(),
        BuildError::StateLimitExceeded { max: 4 }
    );
}

#[test]
fn budget_and_cancellation_are_reported_not_hidden() {
    let pats = [p(b"a", 1)];
    let a = build(&pats);
    let mut scratch = Scratch::new();
    let r = a
        .leftmost_longest(b"aaaa", &mut scratch, Budget { max_matches: 2 }, |_| {
            Control::Continue
        })
        .unwrap();
    assert_eq!(r.matches, 2);
    assert_eq!(
        r.completion,
        Completion::Incomplete(StopReason::MatchBudget)
    );
    let r = a
        .overlapping(b"aaaa", Budget { max_matches: 3 }, |_| Control::Continue)
        .unwrap();
    assert_eq!(
        r.completion,
        Completion::Incomplete(StopReason::MatchBudget)
    );
    let mut seen = 0;
    let r = a
        .overlapping(b"aaaa", Budget::UNLIMITED, |_| {
            seen += 1;
            if seen == 2 {
                Control::Stop
            } else {
                Control::Continue
            }
        })
        .unwrap();
    assert_eq!(r.completion, Completion::Incomplete(StopReason::Cancelled));
    assert_eq!(r.matches, 2);
}

#[test]
fn construction_is_deterministic_and_send_sync() {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<Automaton>();
    let pats = [p(b"alpha", 1), p(b"alp", 2), p(b"beta", 3), p(b"gamma", 4)];
    let a = build(&pats);
    let b = build(&pats);
    assert_eq!(a.slots, b.slots);
    assert_eq!(a.pnext, b.pnext);
    assert_eq!(a.stats().slots, b.stats().slots);
}

#[test]
fn stats_account_for_every_array() {
    // Trie: root, a-l-p-h-a and b-e-t-a share only the root: 1 + 5 + 4 = 10 states.
    let pats = [p(b"alpha", 1), p(b"beta", 2)];
    let a = build(&pats);
    let s = a.stats();
    assert_eq!(s.states, 10);
    assert_eq!(s.transitions, 9);
    assert_eq!(s.outputs, 2);
    assert_eq!(s.occupied, 10);
    assert_eq!(s.slots, s.blocks * BLOCK_SLOTS);
    assert!(s.retained_bytes >= s.slots * 16);
}

#[test]
fn xor_permutation_matches_the_direct_definition() {
    let mut seed = 0x1234_5678_9ABC_DEF1u64;
    for _ in 0..200 {
        let mut words = [0u64; 4];
        for word in words.iter_mut() {
            seed = seed
                .wrapping_mul(6364136223846793005)
                .wrapping_add(1442695040888963407);
            *word = seed;
        }
        for c in 0..=255u8 {
            let permuted = crate::build::xor_permute(words, c);
            for x in 0..256usize {
                let bit = |w: [u64; 4], i: usize| (w[i / 64] >> (i % 64)) & 1;
                assert_eq!(
                    bit(permuted, x),
                    bit(words, x ^ usize::from(c)),
                    "xor_permute(c={c}) at {x}"
                );
            }
        }
    }
}

#[test]
fn placement_refuses_beyond_the_block_bound() {
    // Only the reserved block is allowed, so no child can be placed.
    let mut placer = crate::build::Placer::new(1);
    let err = placer.place(&[1, 2], 0).unwrap_err();
    assert_eq!(
        err,
        BuildError::PackingExhausted {
            blocks: 2,
            max_blocks: 1
        }
    );
}

#[test]
fn placement_fills_a_block_and_keeps_bases_unique() {
    let mut placer = crate::build::Placer::new(8);
    let all: Vec<u8> = (0..=255u8).collect();
    let b1 = placer.place(&all, 0).expect("full block");
    assert_eq!(b1 as usize / BLOCK_SLOTS, 1);
    // Block 1 is now full, so the next state opens block 2 and its base is new.
    let b2 = placer.place(&[7], 0).expect("next block");
    assert_eq!(b2 as usize / BLOCK_SLOTS, 2);
    assert_ne!(b1, b2);
    // Two labels of one state never share a slot.
    let b3 = placer.place(&[3, 200], 0).expect("pair");
    let s3 = (b3 ^ 3) as usize;
    let s200 = (b3 ^ 200) as usize;
    assert_ne!(s3, s200);
    assert!(s3 / BLOCK_SLOTS >= 2 && s200 / BLOCK_SLOTS >= 2);
}
