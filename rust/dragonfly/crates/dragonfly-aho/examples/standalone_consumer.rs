//! Standalone consumer of the Dragonfly kernel (directive §66). It uses only the public API of
//! `dragonfly-aho`: no Alex, no Chrysalis, no other crate. Run it with
//! `cargo run --release --example standalone_consumer`.
//!
//! The demonstration returns a transcript. `tests/consumer_transcript.rs` compares that transcript
//! byte for byte with `tests/transcripts/standalone_consumer.transcript`, so the example's behaviour is a
//! tested contract and not a sample that may drift.

use std::fmt::Write as _;

use dragonfly_aho::{
    Automaton, Budget, BuildError, Completion, Control, Limits, Match, Pattern, ScanReport,
    Scratch, StopReason,
};

/// Runs the whole demonstration and returns the transcript.
pub fn run() -> String {
    let mut out = String::new();
    let patterns = [
        Pattern {
            bytes: b"he",
            id: 1,
        },
        Pattern {
            bytes: b"she",
            id: 2,
        },
        Pattern {
            bytes: b"his",
            id: 3,
        },
        Pattern {
            bytes: b"hers",
            id: 4,
        },
    ];

    // 1. Compilation. The identifiers are the caller's; the kernel reports them unchanged.
    let automaton =
        Automaton::build(&patterns, Limits::ENVELOPE).expect("the four patterns compile");
    let stats = automaton.stats();
    writeln!(
        out,
        "compiled: patterns=4 states={} transitions={} outputs={} max_pattern_len={}",
        stats.states, stats.transitions, stats.outputs, stats.max_pattern_len
    )
    .unwrap();

    // 2. Overlapping recognition: every occurrence, in contract order (end ascending, then length
    //    descending).
    let haystack = b"ushers";
    write_matches(
        &mut out,
        "overlapping ushers",
        &automaton.collect_overlapping(haystack).unwrap(),
    );

    // 3. Leftmost-longest recognition: non-overlapping, earliest start first, longest at that start.
    write_matches(
        &mut out,
        "leftmost-longest ushers",
        &automaton.collect_leftmost(haystack).unwrap(),
    );

    // 4. Stable identifiers and order independence. The same patterns in reverse order give the same
    //    matches with the same identifiers, because identifiers belong to patterns, not positions.
    let reversed: Vec<Pattern<'_>> = patterns.iter().rev().copied().collect();
    let reversed_automaton =
        Automaton::build(&reversed, Limits::ENVELOPE).expect("reversed compile");
    let same = automaton.collect_overlapping(haystack).unwrap()
        == reversed_automaton.collect_overlapping(haystack).unwrap();
    writeln!(out, "reverse-order build reports the same matches: {same}").unwrap();

    // 5. Budgets and cancellation. An incomplete report is never presented as complete.
    let mut scratch = Scratch::new();
    let report = automaton
        .overlapping(haystack, Budget { max_matches: 1 }, |_| Control::Continue)
        .unwrap();
    write_report(&mut out, "match budget of 1", report);
    let report = automaton
        .leftmost_longest(haystack, &mut scratch, Budget::UNLIMITED, |_| Control::Stop)
        .unwrap();
    write_report(&mut out, "cancelled after the first match", report);

    // 6. Error handling. Each refusal is typed and names the offending index or the exceeded limit.
    let empty = [Pattern { bytes: b"", id: 1 }];
    write_refusal(
        &mut out,
        "empty pattern",
        Automaton::build(&empty, Limits::ENVELOPE),
    );
    let duplicate = [
        Pattern {
            bytes: b"he",
            id: 1,
        },
        Pattern {
            bytes: b"he",
            id: 2,
        },
    ];
    write_refusal(
        &mut out,
        "duplicate pattern",
        Automaton::build(&duplicate, Limits::ENVELOPE),
    );
    let reserved = [Pattern {
        bytes: b"he",
        id: u32::MAX,
    }];
    write_refusal(
        &mut out,
        "reserved identifier",
        Automaton::build(&reserved, Limits::ENVELOPE),
    );
    write_refusal(
        &mut out,
        "pattern count above the limit",
        Automaton::build(
            &patterns,
            Limits {
                max_patterns: 3,
                ..Limits::ENVELOPE
            },
        ),
    );
    write_refusal(
        &mut out,
        "pattern length above the limit",
        Automaton::build(
            &patterns,
            Limits {
                max_pattern_bytes: 3,
                ..Limits::ENVELOPE
            },
        ),
    );
    write_refusal(
        &mut out,
        "state count above the limit",
        Automaton::build(
            &patterns,
            Limits {
                max_states: 3,
                ..Limits::ENVELOPE
            },
        ),
    );

    out
}

fn write_matches(out: &mut String, title: &str, matches: &[Match]) {
    writeln!(out, "{title}: {} match(es)", matches.len()).unwrap();
    for found in matches {
        writeln!(out, "  [{}, {}) id={}", found.start, found.end, found.id).unwrap();
    }
}

fn write_report(out: &mut String, title: &str, report: ScanReport) {
    let completion = match report.completion {
        Completion::Complete => "complete".to_owned(),
        Completion::Incomplete(StopReason::MatchBudget) => "incomplete: match budget".to_owned(),
        Completion::Incomplete(StopReason::Cancelled) => "incomplete: cancelled".to_owned(),
    };
    writeln!(out, "{title}: delivered={} {completion}", report.matches).unwrap();
}

fn write_refusal(out: &mut String, title: &str, result: Result<Automaton, BuildError>) {
    match result {
        Ok(_) => writeln!(out, "{title}: unexpectedly accepted").unwrap(),
        Err(error) => writeln!(out, "{title}: refused with {error:?}").unwrap(),
    }
}

#[allow(dead_code)]
fn main() {
    print!("{}", run());
}
