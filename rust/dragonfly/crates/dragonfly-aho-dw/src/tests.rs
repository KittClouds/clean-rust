//! Unit tests: representation invariants (DW-00 section 4, I1–I8), fixtures and refusal arms.
//! Parity against an independent reference over seeded corpora lives in `tests/parity.rs`.

use crate::{
    base_of, check_of, fail_of, is_child, pack, Automaton, Budget, BuildError, Completion, Control,
    Limits, Match, Pattern, Scratch, StopReason, BLOCK_SLOTS, DENSE_DEPTH, FIELD_BITS, FIELD_MASK,
    MAX_BLOCKS, MAX_STATES, NONE, ROOT, ROOT_CHECK, SLOT_LIMIT, START, VACANT, VACANT_WORD,
};

fn p(bytes: &[u8], id: u32) -> Pattern<'_> {
    Pattern { bytes, id }
}

fn build(patterns: &[Pattern<'_>]) -> Automaton {
    let a = Automaton::build(patterns, Limits::ENVELOPE).expect("build");
    check_dense(&a);
    a
}

/// The ordinary double-array failure traversal, on slot addresses only: probe, then follow the decoded
/// failure link, stopping at the root. This is the reference the dense rows must reproduce exactly.
fn ordinary_delta(a: &Automaton, slot: u32, c: u8) -> u32 {
    let mut s = slot;
    loop {
        let w = a.hot[s as usize];
        let t = base_of(w) ^ u32::from(c);
        if is_child(a.hot[t as usize], c) {
            return t;
        }
        if s == ROOT {
            return ROOT;
        }
        s = a.slot_of(fail_of(w));
    }
}

/// C4 checks: the dense population is exactly the states of depth <= DENSE_DEPTH, its metadata agrees with
/// the cold arrays, every row entry equals the ordinary traversal for all 256 bytes, and the production
/// step from every state (shallow or deep) equals it too.
fn check_dense(a: &Automaton) {
    let nd = a.dslot.len();
    assert!(nd >= 1, "the root is dense");
    assert_eq!(a.dslot[0], ROOT, "dense id 0 is the root");
    assert_eq!(a.rows.len(), nd * 256);
    assert_eq!(a.dhead.len(), nd);
    assert_eq!(a.ddepth.len(), nd);
    let mut tag_of_slot = std::collections::HashMap::new();
    for (id, &slot) in a.dslot.iter().enumerate() {
        assert!(occupied(a.hot[slot as usize]), "dense slot is a state");
        assert_eq!(a.ddepth[id], a.depth[slot as usize], "dense depth agrees");
        assert!(a.ddepth[id] <= DENSE_DEPTH);
        assert_eq!(a.dhead[id], a.head_at(slot as usize), "dense head agrees");
        tag_of_slot.insert(slot, SLOT_LIMIT + id as u32);
    }
    let shallow = (0..a.hot.len())
        .filter(|&i| occupied(a.hot[i]) && a.depth[i] <= DENSE_DEPTH)
        .count();
    assert_eq!(shallow, nd, "every shallow state has exactly one row");
    let tag = |slot: u32| *tag_of_slot.get(&slot).unwrap_or(&slot);
    for (id, &slot) in a.dslot.iter().enumerate() {
        for c in 0..=255u8 {
            let entry = a.rows[id * 256 + usize::from(c)];
            let expected = ordinary_delta(a, slot, c);
            assert_eq!(a.slot_of(entry), expected, "row {id} byte {c}");
            assert_eq!(
                entry,
                tag(expected),
                "row entry is tagged exactly when shallow"
            );
        }
    }
    for s in 0..a.hot.len() as u32 {
        if !occupied(a.hot[s as usize]) {
            continue;
        }
        for c in 0..=255u8 {
            let got = a.step(tag(s), c);
            assert_eq!(
                a.slot_of(got),
                ordinary_delta(a, s, c),
                "step from {s} on {c}"
            );
            assert_eq!(
                got,
                tag(a.slot_of(got)),
                "step result is tagged exactly when shallow"
            );
        }
    }
}

fn occupied(word: u64) -> bool {
    fail_of(word) != VACANT
}

/// Walks the exact trie path of every pattern through the packed representation (no failure links) and
/// checks each invariant that does not need the text, plus hot/cold correspondence (amendment A1).
fn check_invariants(a: &Automaton, patterns: &[Pattern<'_>]) {
    let hot = &a.hot;
    assert!(!hot.is_empty());
    assert_eq!(hot.len() % BLOCK_SLOTS, 0, "I8: whole blocks");
    assert!(hot.len() <= SLOT_LIMIT as usize, "slot addresses fit");
    // Hot/cold correspondence: every cold array covers exactly the physical slots.
    assert_eq!(a.head.len(), hot.len(), "cold head per slot");
    assert_eq!(a.depth.len(), hot.len(), "cold depth per slot");
    assert_eq!(a.outbits.len(), hot.len().div_ceil(64), "bitset per slot");

    let root = hot[ROOT as usize];
    assert!(occupied(root), "root is occupied");
    assert_eq!(check_of(root), ROOT_CHECK);
    assert_eq!(fail_of(root), START, "root fails to its own dense tag");
    assert!(!is_child(root, 0), "I5: root is never a child on byte 0");

    // I4: occupancy. Every non-root state is one occupied slot; every other slot is the vacant word.
    let occupied_slots = hot.iter().filter(|&&w| occupied(w)).count();
    assert_eq!(occupied_slots, a.states, "I4: occupied slots equal states");
    for (i, &w) in hot.iter().enumerate() {
        if !occupied(w) {
            assert_eq!(
                w, VACANT_WORD,
                "vacant slot {i} carries the reserved word only"
            );
            assert_eq!(a.head[i], NONE, "vacant slot has no head");
            assert_eq!(a.head_at(i), NONE, "vacant slot has no output bit");
        } else {
            let f = fail_of(w);
            if f >= SLOT_LIMIT {
                assert!(
                    ((f - SLOT_LIMIT) as usize) < a.dslot.len(),
                    "dense tag in range"
                );
            } else {
                assert!((f as usize) < hot.len(), "fail in range");
                assert!(
                    a.depth[f as usize] > DENSE_DEPTH,
                    "slot-encoded fail is deep"
                );
            }
            assert!(occupied(hot[a.slot_of(f) as usize]), "fail names a state");
            // Hot/cold: the output bit is set exactly when the cold head names a pattern.
            assert_eq!(
                a.head_at(i) != NONE,
                a.head[i] != NONE,
                "bitset agrees with head"
            );
        }
    }

    // I1: bases of internal states are unique, and never fall in block 0.
    let mut bases: Vec<u32> = hot
        .iter()
        .filter(|&&w| occupied(w) && base_of(w) != 0)
        .map(|&w| base_of(w))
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
    for &w in hot.iter() {
        assert!(
            (base_of(w) as usize) < hot.len() || base_of(w) == 0,
            "I8: base in range"
        );
    }

    // I2: for every non-root state, the parent is the unique state whose base equals `slot ^ check`.
    let mut owner = std::collections::HashMap::new();
    for (i, &w) in hot.iter().enumerate() {
        if occupied(w) && base_of(w) != 0 {
            owner.insert(base_of(w), i);
        }
    }
    for (t, &w) in hot.iter().enumerate() {
        if occupied(w) && t != ROOT as usize {
            let parent = *owner
                .get(&(t as u32 ^ u32::from(check_of(w))))
                .expect("I2: parent exists");
            assert_ne!(parent, t);
            assert_eq!(
                a.depth[t],
                a.depth[parent] + 1,
                "cold depth is the parent's plus one"
            );
        }
    }

    // I2 on the patterns: every trie path is exactly represented by base ^ label.
    for pat in patterns {
        let mut state = ROOT;
        for &c in pat.bytes {
            let t = base_of(hot[state as usize]) ^ u32::from(c);
            assert!(is_child(hot[t as usize], c), "I2: pattern edge present");
            state = t;
        }
        let head = a.head_at(state as usize);
        assert_ne!(head, NONE, "terminal has a head");
        assert_eq!(
            a.pid[head as usize], pat.id,
            "terminal head identifies the pattern"
        );
        assert_eq!(a.depth[state as usize] as usize, pat.bytes.len());
    }
}

#[test]
fn dense_rows_equal_the_ordinary_traversal_on_seeded_inventories() {
    // Seeded inventories over small, mixed and full alphabets, with shallow and deep patterns. `build`
    // runs check_dense on each, which compares every row entry and every step with the ordinary traversal.
    let mut seed = 0x0DD5_EED5_2026_1206u64;
    let mut next = |m: u64| {
        seed = seed
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        (seed >> 33) % m
    };
    let alphabets: [&[u8]; 3] = [b"ab", b"abcxyz ", &[0, 1, 2, 127, 128, 254, 255]];
    for alphabet in alphabets {
        for _ in 0..40 {
            let count = 1 + next(30) as usize;
            let mut owned: Vec<Vec<u8>> = Vec::new();
            for _ in 0..count {
                let len = 1 + next(7) as usize;
                let w: Vec<u8> = (0..len)
                    .map(|_| alphabet[next(alphabet.len() as u64) as usize])
                    .collect();
                if !owned.contains(&w) {
                    owned.push(w);
                }
            }
            let pats: Vec<Pattern<'_>> = owned
                .iter()
                .enumerate()
                .map(|(i, w)| p(w, i as u32 + 1))
                .collect();
            let a = build(&pats);
            check_invariants(&a, &pats);
        }
    }
}

#[test]
fn dense_tags_fit_below_the_vacant_value() {
    const { assert!((SLOT_LIMIT as u64) + (MAX_STATES as u64) < VACANT as u64) };
    assert_eq!(START, SLOT_LIMIT, "the root is dense id 0");
    let a = build(&[p(b"abc", 1), p(b"bc", 2), p(b"c", 3)]);
    // Depth <= 2 states: root, a, ab, b, bc, c.
    assert_eq!(a.stats().dense_states, 6);
    assert_eq!(a.stats().dense_bytes, 6 * (256 * 4 + 4 + 2 + 4));
}

#[test]
fn address_capacity_fits_the_packed_fields() {
    // A1 section 2: the largest slot address of the envelope is 2^27 + 255, which needs 28 bits.
    assert_eq!(MAX_STATES, 1 << 26);
    assert_eq!(Limits::ENVELOPE.max_states, MAX_STATES);
    assert_eq!(MAX_BLOCKS, (1 << 19) + 1);
    assert_eq!(SLOT_LIMIT as u64, (1u64 << 27) + 256);
    let largest = SLOT_LIMIT - 1;
    assert_eq!(32 - largest.leading_zeros(), FIELD_BITS);
    assert!(u64::from(largest) <= FIELD_MASK);
    // The reserved value is never an address.
    const { assert!(VACANT >= SLOT_LIMIT) };
    assert_eq!(u64::from(VACANT), FIELD_MASK);
}

#[test]
fn packed_word_round_trips_at_the_boundaries() {
    let largest = SLOT_LIMIT - 1;
    let fields = [0, 1, 255, 256, 0x00FF_FFFF, largest - 1, largest];
    for &base in &fields {
        for &fail in &fields {
            for check in [0u8, 1, 127, 128, 254, 255] {
                let w = pack(base, fail, check);
                assert_eq!(base_of(w), base);
                assert_eq!(fail_of(w), fail);
                assert_eq!(check_of(w), check);
                assert!(is_child(w, check));
                assert!(!is_child(w, check.wrapping_add(1)));
            }
        }
    }
    // The reserved FAIL value decodes as itself and never alongside a real field.
    let v = pack(largest, VACANT, 255);
    assert_eq!(fail_of(v), VACANT);
    assert_eq!(base_of(v), largest);
    assert!(!is_child(v, 255));
}

#[test]
fn vacant_word_is_refused_for_every_byte() {
    assert_eq!(base_of(VACANT_WORD), 0);
    assert_eq!(fail_of(VACANT_WORD), VACANT);
    assert_eq!(check_of(VACANT_WORD), 0);
    for c in 0..=255u8 {
        assert!(!is_child(VACANT_WORD, c), "vacant accepted byte {c}");
    }
    // In a built automaton, probing a vacant slot on its own CHECK value refuses too.
    let a = build(&[p(b"ab", 1)]);
    let vacant: Vec<usize> = (0..a.hot.len()).filter(|&i| !occupied(a.hot[i])).collect();
    assert!(!vacant.is_empty());
    for &i in &vacant {
        for c in 0..=255u8 {
            assert!(!is_child(a.hot[i], c));
        }
    }
}

#[test]
fn root_and_leaf_probes_never_reach_a_child_in_block_zero() {
    // Every byte as a leaf: each leaf's base is 0, so its probe lands on slot c in block 0. Only the root
    // is occupied there, and its CHECK (1) differs from the only byte that reaches it (0).
    let singles: Vec<[u8; 1]> = (0..=255u8).map(|b| [b]).collect();
    let pats: Vec<Pattern<'_>> = singles
        .iter()
        .enumerate()
        .map(|(i, s)| p(s, i as u32 + 1))
        .collect();
    let a = build(&pats);
    check_invariants(&a, &pats);
    for (i, &w) in a.hot[..BLOCK_SLOTS].iter().enumerate() {
        if i == ROOT as usize {
            continue;
        }
        assert_eq!(w, VACANT_WORD, "block 0 holds only the root");
    }
    for c in 0..=255u8 {
        let leaf = base_of(a.hot[ROOT as usize]) ^ u32::from(c);
        assert_eq!(base_of(a.hot[leaf as usize]), 0, "leaf base is 0");
        assert!(!is_child(a.hot[c as usize], c), "leaf probe on {c} refused");
    }
}

#[test]
fn state_limit_above_the_bound_is_clamped_to_the_declared_bound() {
    // A1 section 2: a caller limit above 2^26 is reduced to the declared bound, not silently widened.
    let wide = Limits {
        max_states: usize::MAX,
        ..Limits::ENVELOPE
    };
    let a = Automaton::build(&[p(b"abc", 1)], wide).expect("small inventory builds");
    assert_eq!(a.stats().states, 4);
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
    assert_eq!(a.hot, b.hot);
    assert_eq!(a.head, b.head);
    assert_eq!(a.depth, b.depth);
    assert_eq!(a.outbits, b.outbits);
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
    assert_eq!(s.hot_bytes, s.slots * 8);
    assert!(s.cold_bytes >= s.slots * 6);
    assert!(s.retained_bytes >= s.hot_bytes + s.cold_bytes);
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
